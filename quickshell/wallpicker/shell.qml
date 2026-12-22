pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtMultimedia
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: shellRoot

    readonly property string pickerDir: Quickshell.env("HOME") + "/.config/quickshell/wallpicker"
    readonly property string audioDir: Quickshell.env("HOME") + "/Projects/CyberArch-Shell/assets/audio"

    PanelWindow {
        id: win

        screen: {
            let focused = Hyprland.focusedMonitor;
            if (focused) {
                for (let i = 0; i < Quickshell.screens.length; i++) {
                    if (Quickshell.screens[i].name === focused.name)
                        return Quickshell.screens[i];
                }
            }
            return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
        }

        WlrLayershell.namespace: "modal_wallpicker"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }

        // ── Dynamic CyberArch Theme Palette (synced live from shell_colors.lua) ─
        property color colAccent: "#ff2020"
        property color colAccent2: "#ff5555"
        property color colBar: "#1b0505"
        property string paletteName: "BLOODMOON"

        readonly property color colBg: "#07090d"
        readonly property color colSurface: "#0d1017"
        readonly property color colSurfaceHi: "#161b26"
        readonly property color colGold: "#f5c542"
        readonly property color colError: "#ff3355"
        readonly property color colText: "#eef2f7"
        readonly property color colMuted: "#8490a3"
        readonly property color colBorder: Qt.rgba(colAccent.r, colAccent.g, colAccent.b, 0.28)

        readonly property string fontTitle: "Quantico"
        readonly property string fontUi: "Tektur"
        readonly property string fontIcon: "Symbols Nerd Font"

        function tint(c, a) {
            return Qt.rgba(c.r, c.g, c.b, a);
        }

        readonly property real uiScale: Math.max(0.75, Math.min(1.15, (win.height > 0 ? win.height : 1080) / 1080.0))
        function s(v) { return Math.round(v * uiScale); }

        // ── State ────────────────────────────────────────────────────────────
        property string pickerStyle: "classic" // "classic" | "gallery" | "grid"
        property string typeFilter: "all"      // "all" | "images" | "videos" | "fav"
        property string topBarFocus: "all"     // "all" | "images" | "videos" | "fav" | "search" | "random" | "roll"
        readonly property var topBarSlots: ["all", "images", "videos", "fav", "search", "random", "roll"]
        property string folderFilter: "all"
        property string searchQuery: ""
        property var allItems: []
        property var folders: []
        property string currentWallpaper: ""
        property int currentIndex: 0
        property bool isApplying: false
        property bool isClosing: false
        property bool audioArmed: false
        property string statusText: ""
        property bool statusIsError: false
        property real reveal: 0.0

        // ── Favorites Random Roll State ──────────────────────────────────────
        property bool rollPanelOpen: false
        property bool rollEnabled: false
        property bool rollRunning: false
        property int rollIntervalSec: 900
        property string rollAnimation: "glitch" // "glitch" | "scan" | "shutter" | "pulse"
        property string rollMediaMode: "all"  // "all" | "images"
        property int rollFavAllCount: 0
        property int rollFavImgCount: 0
        property int rollPoolCount: 0
        property double rollNextEpoch: 0
        property string rollCountdownText: ""

        function formatIntervalShort(sec) {
            let s = Math.max(5, Math.round(sec));
            if (s < 60) return s + "s";
            if (s % 3600 === 0) return (s / 3600) + "h";
            if (s % 60 === 0) return (s / 60) + "m";
            let m = Math.floor(s / 60);
            let r = s % 60;
            return m + "m" + r + "s";
        }

        function formatCountdown(sec) {
            let s = Math.max(0, Math.round(sec));
            if (s >= 3600) {
                let h = Math.floor(s / 3600);
                let m = Math.floor((s % 3600) / 60);
                let r = s % 60;
                return h + ":" + (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r;
            }
            let m = Math.floor(s / 60);
            let r = s % 60;
            return m + ":" + (r < 10 ? "0" : "") + r;
        }

        function updateRollCountdown() {
            if (!win.rollRunning || win.rollNextEpoch <= 0) {
                win.rollCountdownText = "";
                return;
            }
            let rem = Math.max(0, Math.round(win.rollNextEpoch - (Date.now() / 1000.0)));
            win.rollCountdownText = win.formatCountdown(rem);
            if (rem === 0 && !rollStatusProc.running) {
                rollPostNextRefresh.restart();
            }
        }

        function recomputeLocalFavCounts() {
            let allC = 0;
            let imgC = 0;
            for (let i = 0; i < win.allItems.length; i++) {
                if (win.allItems[i].isFavorite) {
                    allC++;
                    if (!win.allItems[i].isVideo) imgC++;
                }
            }
            win.rollFavAllCount = allC;
            win.rollFavImgCount = imgC;
            win.rollPoolCount = (win.rollMediaMode === "images") ? imgC : allC;
        }

        function applyRollData(r) {
            if (!r || typeof r !== "object") return;
            if (r.enabled !== undefined) win.rollEnabled = !!r.enabled;
            if (r.running !== undefined) win.rollRunning = !!r.running;
            if (r.intervalSec !== undefined) win.rollIntervalSec = Math.max(5, Number(r.intervalSec));
            if (r.animation) win.rollAnimation = String(r.animation);
            if (r.mediaMode) win.rollMediaMode = String(r.mediaMode);
            if (r.favoritesAllCount !== undefined) win.rollFavAllCount = Number(r.favoritesAllCount);
            if (r.favoritesImgCount !== undefined) win.rollFavImgCount = Number(r.favoritesImgCount);
            if (r.poolCount !== undefined) win.rollPoolCount = Number(r.poolCount);
            if (r.nextChangeEpoch !== undefined) win.rollNextEpoch = Number(r.nextChangeEpoch);
            if (r.lastApplied && r.lastApplied !== "") {
                win.currentWallpaper = String(r.lastApplied);
            }
            win.updateRollCountdown();
        }

        Timer {
            id: rollCountdownTimer
            interval: 1000
            repeat: true
            running: win.rollRunning
            onTriggered: win.updateRollCountdown()
        }

        Timer {
            id: rollPostNextRefresh
            interval: 1850
            onTriggered: {
                if (!rollStatusProc.running) rollStatusProc.running = true;
            }
        }

        // Shared video preview player
        property int playingIndex: -1
        property bool previewPlaying: previewPlayer.playbackState === MediaPlayer.PlayingState

        ListModel { id: displayModel }

        MediaPlayer {
            id: previewPlayer
            loops: MediaPlayer.Infinite
            audioOutput: AudioOutput { muted: true }
        }

        Timer {
            id: soundCooldown
            interval: 55
        }

        Timer {
            id: armAudioTimer
            interval: 220
            onTriggered: win.audioArmed = true
        }

        function playTickSound() {
            if (!win.audioArmed || soundCooldown.running) return;
            soundCooldown.start();
            Quickshell.execDetached(["pw-play", "--volume=0.65", shellRoot.audioDir + "/drawer_hover.ogg"]);
        }

        function playConfirmSound() {
            Quickshell.execDetached(["pw-play", "--volume=0.55", shellRoot.audioDir + "/kiroshi_on.ogg"]);
        }

        function stopPreview() {
            previewPlayer.stop();
            previewPlayer.videoOutput = null;
            previewPlayer.source = "";
            win.playingIndex = -1;
        }

        function toggleVideoPreview(idx, fileUrl, videoOut) {
            if (win.playingIndex === idx && previewPlayer.playbackState === MediaPlayer.PlayingState) {
                stopPreview();
                return;
            }
            stopPreview();
            if (!videoOut || !fileUrl) return;
            win.playingIndex = idx;
            previewPlayer.videoOutput = videoOut;
            previewPlayer.source = fileUrl;
            previewPlayer.play();
        }

        onCurrentIndexChanged: {
            if (win.playingIndex !== -1 && win.playingIndex !== win.currentIndex) {
                stopPreview();
            }
            if (win.currentIndex >= 0) {
                playTickSound();
            }
        }

        function showStatus(msg, isErr) {
            win.statusText = msg;
            win.statusIsError = !!isErr;
            statusClearTimer.restart();
        }

        Timer {
            id: statusClearTimer
            interval: 2800
            onTriggered: win.statusText = ""
        }

        function closePicker() {
            if (win.isClosing) return;
            win.isClosing = true;
            win.audioArmed = false;
            stopPreview();
            win.reveal = 0.0;
            quitTimer.start();
        }

        Timer {
            id: quitTimer
            interval: 165
            onTriggered: Qt.quit()
        }

        Component.onCompleted: {
            reveal = 1.0;
            scanProc.running = true;
        }

        // ── Reusable CyberArch Chamfered HUD Panel (paints once on resize/theme) ─
        component HudPanel : Item {
            id: hudRoot
            property real cut: win.s(9)
            property color accentColor: win.colAccent
            property color barColor: win.colBar
            property color borderColor: win.tint(accentColor, 0.44)
            property real bgAlpha: 0.90
            property bool showEndTicks: true

            onWidthChanged: hudCanvas.requestPaint()
            onHeightChanged: hudCanvas.requestPaint()
            onAccentColorChanged: hudCanvas.requestPaint()
            onBarColorChanged: hudCanvas.requestPaint()
            onBorderColorChanged: hudCanvas.requestPaint()

            Canvas {
                id: hudCanvas
                anchors.fill: parent
                antialiasing: true
                onPaint: {
                    let ctx = getContext("2d");
                    let w = width;
                    let h = height;
                    if (w <= 2 || h <= 2) return;
                    ctx.clearRect(0, 0, w, h);

                    let c1 = Math.min(hudRoot.cut, h * 0.42);
                    let c2 = Math.max(3, Math.round(c1 * 0.52));

                    function traceChamfer(inset) {
                        let x0 = inset, y0 = inset, x1 = w - inset, y1 = h - inset;
                        let a = Math.max(2, c1 - inset * 0.5);
                        let b = Math.max(2, c2 - inset * 0.5);
                        ctx.beginPath();
                        ctx.moveTo(x0 + a, y0);
                        ctx.lineTo(x1 - b, y0);
                        ctx.lineTo(x1, y0 + b);
                        ctx.lineTo(x1, y1 - a);
                        ctx.lineTo(x1 - a, y1);
                        ctx.lineTo(x0 + b, y1);
                        ctx.lineTo(x0, y1 - b);
                        ctx.lineTo(x0, y0 + a);
                        ctx.closePath();
                    }

                    // Deep obsidian glass gradient tinted subtly with CyberArch bar color
                    let grad = ctx.createLinearGradient(0, 0, 0, h);
                    grad.addColorStop(0.0, Qt.rgba(
                        0.03 + hudRoot.barColor.r * 0.36,
                        0.035 + hudRoot.barColor.g * 0.36,
                        0.05 + hudRoot.barColor.b * 0.36,
                        hudRoot.bgAlpha
                    ));
                    grad.addColorStop(1.0, Qt.rgba(0.025, 0.03, 0.048, Math.min(0.96, hudRoot.bgAlpha + 0.04)));

                    traceChamfer(0.5);
                    ctx.fillStyle = grad;
                    ctx.fill();

                    // Outer crisp CyberArch border
                    ctx.lineWidth = 1.1;
                    ctx.strokeStyle = hudRoot.borderColor;
                    ctx.stroke();

                    // Top subtle glass specular hairline
                    ctx.beginPath();
                    ctx.moveTo(c1 + 3, 1.5);
                    ctx.lineTo(w - c2 - 3, 1.5);
                    ctx.lineWidth = 1.0;
                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.09);
                    ctx.stroke();

                    // Accent bevel highlight on top-left & bottom-right chamfers
                    ctx.beginPath();
                    ctx.moveTo(0.8, c1 + 4);
                    ctx.lineTo(0.8, c1);
                    ctx.lineTo(c1, 0.8);
                    ctx.lineTo(c1 + 14, 0.8);
                    ctx.lineWidth = 1.6;
                    ctx.strokeStyle = Qt.rgba(hudRoot.accentColor.r, hudRoot.accentColor.g, hudRoot.accentColor.b, 0.85);
                    ctx.stroke();

                    ctx.beginPath();
                    ctx.moveTo(w - 0.8, h - c1 - 4);
                    ctx.lineTo(w - 0.8, h - c1);
                    ctx.lineTo(w - c1, h - 0.8);
                    ctx.lineTo(w - c1 - 14, h - 0.8);
                    ctx.stroke();

                    // Optional subtle neon side energy ticks
                    if (hudRoot.showEndTicks && h >= 28) {
                        let tickH = Math.round(h * 0.34);
                        let ty = Math.round((h - tickH) / 2);
                        ctx.fillStyle = Qt.rgba(hudRoot.accentColor.r, hudRoot.accentColor.g, hudRoot.accentColor.b, 0.80);
                        ctx.fillRect(1, ty, 2, tickH);
                        ctx.fillRect(w - 3, ty, 2, tickH);
                    }
                }
            }
        }

        // ── Reusable GPU-Accelerated CyberArch Tactical Card Frame ───────────
        component CyberCardFrame : Item {
            id: frameRoot
            property bool selected: false
            property bool hovered: false
            property bool activeDesktop: false
            property real frameRadius: win.s(5)
            property real u: win.uiScale

            readonly property color keyColor: win.colAccent
            readonly property color brightColor: win.colAccent2
            readonly property real bracketLen: Math.round((selected ? 22 : 12) * u)
            readonly property real bracketThick: Math.max(2, Math.round((selected ? 2.5 : 1.8) * u))
            readonly property real bracketInset: selected ? Math.round(-3 * u) : (hovered ? Math.round(-1 * u) : Math.round(5 * u))

            // 1) Multi-layer GPU outer neon aura (only visible on selected or hover)
            Item {
                id: glowGroup
                anchors.fill: parent
                opacity: frameRoot.selected ? 1.0 : (frameRoot.hovered ? 0.38 : 0.0)
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }

                property real pulse: 1.0
                SequentialAnimation on pulse {
                    running: frameRoot.selected
                    loops: Animation.Infinite
                    NumberAnimation { from: 0.72; to: 1.0; duration: 1500; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.72; duration: 1500; easing.type: Easing.InOutSine }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Math.round(-9 * frameRoot.u)
                    radius: frameRoot.frameRadius + Math.round(7 * frameRoot.u)
                    color: "transparent"
                    border.width: Math.max(2, Math.round(5 * frameRoot.u))
                    border.color: win.tint(frameRoot.keyColor, 0.11 * glowGroup.pulse)
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Math.round(-4 * frameRoot.u)
                    radius: frameRoot.frameRadius + Math.round(3 * frameRoot.u)
                    color: "transparent"
                    border.width: Math.max(2, Math.round(3 * frameRoot.u))
                    border.color: win.tint(frameRoot.keyColor, 0.24 * glowGroup.pulse)
                }
            }

            // 2) Crisp main tactical perimeter frame
            Rectangle {
                anchors.fill: parent
                radius: frameRoot.frameRadius
                color: "transparent"
                border.width: frameRoot.selected ? Math.max(2, Math.round(2 * frameRoot.u)) : (frameRoot.hovered ? 1.5 : 1)
                border.color: frameRoot.selected
                    ? frameRoot.keyColor
                    : (frameRoot.hovered ? win.tint(win.colAccent, 0.82) : win.tint(win.colAccent, 0.36))
                Behavior on border.color { ColorAnimation { duration: 170 } }
            }

            // 3) Inner precision HUD hairline
            Rectangle {
                anchors.fill: parent
                anchors.margins: Math.max(3, Math.round(3.5 * frameRoot.u))
                radius: Math.max(1, frameRoot.frameRadius - 2)
                color: "transparent"
                border.width: 1
                border.color: frameRoot.selected
                    ? win.tint(frameRoot.brightColor, 0.34)
                    : (frameRoot.hovered ? win.tint(win.colAccent, 0.18) : "transparent")
                Behavior on border.color { ColorAnimation { duration: 180 } }
            }

            // 4) Kiroshi target-lock corner L-brackets (snap tightly onto active card)
            Item {
                id: bracketsLayer
                anchors.fill: parent
                anchors.margins: frameRoot.bracketInset
                opacity: frameRoot.selected ? 1.0 : (frameRoot.hovered ? 0.65 : 0.0)
                Behavior on anchors.margins { NumberAnimation { duration: 240; easing.type: Easing.OutBack; easing.overshoot: 1.35 } }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Top-Left
                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left
                    width: frameRoot.bracketLen; height: frameRoot.bracketThick
                    color: frameRoot.brightColor
                }
                Rectangle {
                    anchors.top: parent.top; anchors.left: parent.left
                    width: frameRoot.bracketThick; height: frameRoot.bracketLen
                    color: frameRoot.brightColor
                }

                // Top-Right
                Rectangle {
                    anchors.top: parent.top; anchors.right: parent.right
                    width: frameRoot.bracketLen; height: frameRoot.bracketThick
                    color: frameRoot.brightColor
                }
                Rectangle {
                    anchors.top: parent.top; anchors.right: parent.right
                    width: frameRoot.bracketThick; height: frameRoot.bracketLen
                    color: frameRoot.brightColor
                }

                // Bottom-Left
                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left
                    width: frameRoot.bracketLen; height: frameRoot.bracketThick
                    color: frameRoot.brightColor
                }
                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left
                    width: frameRoot.bracketThick; height: frameRoot.bracketLen
                    color: frameRoot.brightColor
                }

                // Bottom-Right
                Rectangle {
                    anchors.bottom: parent.bottom; anchors.right: parent.right
                    width: frameRoot.bracketLen; height: frameRoot.bracketThick
                    color: frameRoot.brightColor
                }
                Rectangle {
                    anchors.bottom: parent.bottom; anchors.right: parent.right
                    width: frameRoot.bracketThick; height: frameRoot.bracketLen
                    color: frameRoot.brightColor
                }
            }

            // 5) Top & bottom center neon accent rails on selected card
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: Math.round(-1 * frameRoot.u)
                anchors.horizontalCenter: parent.horizontalCenter
                width: frameRoot.selected ? Math.min(parent.width * 0.26, Math.round(74 * frameRoot.u)) : 0
                height: Math.max(2, Math.round(2.5 * frameRoot.u))
                color: frameRoot.brightColor
                opacity: frameRoot.selected ? 0.95 : 0.0
                Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
                Behavior on opacity { NumberAnimation { duration: 180 } }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.round(-1 * frameRoot.u)
                anchors.horizontalCenter: parent.horizontalCenter
                width: frameRoot.selected ? Math.min(parent.width * 0.26, Math.round(74 * frameRoot.u)) : 0
                height: Math.max(2, Math.round(2.5 * frameRoot.u))
                color: frameRoot.brightColor
                opacity: frameRoot.selected ? 0.95 : 0.0
                Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
                Behavior on opacity { NumberAnimation { duration: 180 } }
            }
        }

        // ── Processes ────────────────────────────────────────────────────────
        Process {
            id: scanProc
            command: ["python3", shellRoot.pickerDir + "/scan.py"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        let data = JSON.parse(this.text);
                        if (data.accent) win.colAccent = data.accent;
                        if (data.accent2) win.colAccent2 = data.accent2;
                        if (data.bar) win.colBar = data.bar;
                        if (data.palette) win.paletteName = data.palette;
                        win.allItems = data.items || [];
                        win.folders = data.folders || [];
                        win.currentWallpaper = data.current || "";
                        win.recomputeLocalFavCounts();
                        if (data.roll) win.applyRollData(data.roll);
                        win.rebuildModel(true);
                        armAudioTimer.restart();

                        let needsThumbs = false;
                        for (let i = 0; i < win.allItems.length; i++) {
                            if (win.allItems[i].isVideo && !win.allItems[i].posterUrl) {
                                needsThumbs = true;
                                break;
                            }
                        }
                        if (needsThumbs && !thumbProc.running) {
                            thumbProc.running = true;
                        }
                    } catch (e) {
                        win.showStatus("ERROR AL ESCANEAR WALLPAPERS", true);
                    }
                }
            }
        }

        Process {
            id: thumbProc
            command: ["python3", shellRoot.pickerDir + "/scan.py", "thumbs"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        let res = JSON.parse(this.text);
                        if (res.created && res.created > 0) {
                            refreshProc.running = true;
                        }
                    } catch (e) {}
                }
            }
        }

        Process {
            id: refreshProc
            command: ["python3", shellRoot.pickerDir + "/scan.py"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        let data = JSON.parse(this.text);
                        win.allItems = data.items || [];
                        win.folders = data.folders || [];
                        win.rebuildModel(false);
                    } catch (e) {}
                }
            }
        }

        Process {
            id: applyProc
            running: false
            property string pendingPath: ""
            property string pendingName: ""
            onExited: (code) => {
                win.isApplying = false;
                if (code === 0) {
                    win.currentWallpaper = pendingPath;
                    win.showStatus("APLICADO // " + pendingName, false);
                } else {
                    win.showStatus("ERROR AL APLICAR // " + pendingName, true);
                }
            }
        }

        Process {
            id: favProc
            running: false
        }

        Process {
            id: rollStatusProc
            command: ["python3", shellRoot.pickerDir + "/roll.py", "status"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        win.applyRollData(JSON.parse(this.text));
                    } catch (e) {}
                }
            }
        }

        Process {
            id: rollCfgProc
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        win.applyRollData(JSON.parse(this.text));
                    } catch (e) {}
                }
            }
        }

        Process {
            id: rollNextProc
            command: ["python3", shellRoot.pickerDir + "/roll.py", "next"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        let data = JSON.parse(this.text);
                        win.applyRollData(data);
                        if (data.applied && data.applied !== "") {
                            win.currentWallpaper = data.applied;
                            let base = data.applied.split("/").pop();
                            win.showStatus("ROLL // " + base + " (" + win.rollAnimation.toUpperCase() + ")", false);
                        } else if (data.triggered) {
                            win.showStatus("ROLL // SIGUIENTE EN CAMINO (" + win.rollAnimation.toUpperCase() + ")", false);
                            rollPostNextRefresh.restart();
                        } else {
                            win.showStatus("ROLL // SIN FAVORITOS DISPONIBLES", true);
                        }
                    } catch (e) {
                        win.showStatus("ERROR EN ROLL ALEATORIO", true);
                    }
                }
            }
        }

        function configureRoll(opts, statusMsg) {
            let args = ["python3", shellRoot.pickerDir + "/roll.py", "configure"];
            if (opts.enabled !== undefined) {
                if (opts.enabled && win.rollPoolCount === 0) {
                    win.showStatus("MARCA FAVORITOS (SPACE) PARA ACTIVAR EL ROLL", true);
                    return;
                }
                win.rollEnabled = !!opts.enabled;
                args.push("--enabled", opts.enabled ? "true" : "false");
            }
            if (opts.intervalSec !== undefined) {
                let iv = Math.max(5, Math.min(86400, Math.round(opts.intervalSec)));
                win.rollIntervalSec = iv;
                args.push("--interval", String(iv));
            }
            if (opts.animation !== undefined) {
                win.rollAnimation = String(opts.animation);
                args.push("--animation", win.rollAnimation);
            }
            if (opts.mediaMode !== undefined) {
                win.rollMediaMode = String(opts.mediaMode);
                win.rollPoolCount = (win.rollMediaMode === "images") ? win.rollFavImgCount : win.rollFavAllCount;
                args.push("--media", win.rollMediaMode);
            }
            if (rollCfgProc.running) rollCfgProc.running = false;
            rollCfgProc.command = args;
            rollCfgProc.running = true;
            if (statusMsg) win.showStatus(statusMsg, false);
        }

        function stepRollInterval(dir) {
            let cur = win.rollIntervalSec;
            let next = cur;
            if (dir > 0) {
                if (cur < 15) next = Math.min(15, cur + 5);
                else if (cur < 60) next = Math.min(60, cur + 15);
                else if (cur < 600) next = cur + 60;
                else if (cur < 3600) next = cur + 300;
                else next = Math.min(86400, cur + 900);
            } else {
                if (cur <= 15) next = Math.max(5, cur - 5);
                else if (cur <= 60) next = cur - 15;
                else if (cur <= 600) next = cur - 60;
                else if (cur <= 3600) next = cur - 300;
                else next = cur - 900;
            }
            if (next === cur) return;
            playTickSound();
            configureRoll({ intervalSec: next }, "ROLL INTERVALO // " + win.formatIntervalShort(next));
        }

        function triggerRollNext() {
            if (win.rollPoolCount === 0) {
                win.showStatus("SIN FAVORITOS EN EL POOL DE ROLL", true);
                return;
            }
            playConfirmSound();
            win.showStatus("ROLL // CAMBIANDO (" + win.rollAnimation.toUpperCase() + ")...", false);
            if (rollNextProc.running) rollNextProc.running = false;
            rollNextProc.running = true;
        }

        function applyWallpaperAt(idx) {
            if (idx < 0 || idx >= displayModel.count) return;
            let item = displayModel.get(idx);
            if (!item) return;
            win.currentIndex = idx;
            win.isApplying = true;
            playConfirmSound();
            win.showStatus("APLICANDO // " + item.name + "...", false);
            applyProc.pendingPath = item.path;
            applyProc.pendingName = item.name;
            if (applyProc.running) applyProc.running = false;
            applyProc.command = ["bash", shellRoot.pickerDir + "/apply.sh", item.path];
            applyProc.running = true;
        }

        function toggleFavoriteAt(idx) {
            if (idx < 0 || idx >= displayModel.count) return;
            let item = displayModel.get(idx);
            if (!item) return;
            let newFav = !item.isFavorite;
            displayModel.setProperty(idx, "isFavorite", newFav);
            for (let i = 0; i < win.allItems.length; i++) {
                if (win.allItems[i].path === item.path) {
                    win.allItems[i].isFavorite = newFav;
                    break;
                }
            }
            favProc.command = ["python3", shellRoot.pickerDir + "/scan.py", "fav", item.path];
            favProc.running = true;
            win.recomputeLocalFavCounts();
            playTickSound();
            win.showStatus(newFav ? ("FAVORITO // " + item.name) : ("QUITADO DE FAVORITOS"), false);
            if (win.typeFilter === "fav" && !newFav) {
                rebuildModel(false);
            }
        }

        function rebuildModel(focusCurrent) {
            stopPreview();
            let q = win.searchQuery.trim().toLowerCase();
            let prevPath = (!focusCurrent && win.currentIndex >= 0 && win.currentIndex < displayModel.count)
                ? displayModel.get(win.currentIndex).path
                : win.currentWallpaper;

            displayModel.clear();
            let matchIdx = -1;
            for (let i = 0; i < win.allItems.length; i++) {
                let it = win.allItems[i];
                if (win.typeFilter === "videos" && !it.isVideo) continue;
                if (win.typeFilter === "images" && it.isVideo) continue;
                if (win.typeFilter === "fav" && !it.isFavorite) continue;
                if (win.folderFilter !== "all" && it.folder !== win.folderFilter) continue;
                if (q !== "" && it.name.toLowerCase().indexOf(q) === -1 && it.folder.toLowerCase().indexOf(q) === -1) continue;

                if (it.path === prevPath && matchIdx === -1) {
                    matchIdx = displayModel.count;
                }
                displayModel.append(it);
            }

            if (displayModel.count === 0) {
                win.currentIndex = -1;
            } else if (matchIdx >= 0) {
                win.currentIndex = matchIdx;
            } else {
                win.currentIndex = Math.min(Math.max(0, win.currentIndex), displayModel.count - 1);
            }
            snapSignal();
        }

        signal snapSignal()
        signal requestPreviewToggle()
        signal folderScrollSignal(int idx)

        function stepIndex(delta) {
            if (displayModel.count === 0) return;
            if (win.topBarFocus === "random") win.topBarFocus = win.typeFilter;
            let next = win.currentIndex + delta;
            if (next < 0) next = 0;
            if (next >= displayModel.count) next = displayModel.count - 1;
            win.currentIndex = next;
        }

        function stepTopBar(delta) {
            let idx = topBarSlots.indexOf(win.topBarFocus);
            if (idx < 0) idx = topBarSlots.indexOf(win.typeFilter);
            if (idx < 0) idx = 0;
            let next = (idx + delta + topBarSlots.length) % topBarSlots.length;
            let slot = topBarSlots[next];
            win.topBarFocus = slot;
            playTickSound();
            if (slot === "search") {
                searchInput.forceActiveFocus();
                searchInput.selectAll();
                win.showStatus("BUSCAR // ESCRIBE PARA FILTRAR", false);
            } else if (slot === "random") {
                rootCanvas.forceActiveFocus();
                win.jumpRandom();
            } else if (slot === "roll") {
                rootCanvas.forceActiveFocus();
                win.rollPanelOpen = true;
                win.showStatus("ROLL FAVORITOS // O CERRAR · N SIGUIENTE", false);
            } else {
                rootCanvas.forceActiveFocus();
                win.typeFilter = slot;
                win.rebuildModel(false);
                let labels = { "all": "TODOS", "images": "IMÁGENES", "videos": "VIDEOS", "fav": "FAVORITOS" };
                win.showStatus("FILTRO // " + (labels[slot] || slot.toUpperCase()), false);
            }
        }

        function stepFolder(delta) {
            let list = ["all"].concat(win.folders);
            if (list.length <= 1) return;
            let idx = list.indexOf(win.folderFilter);
            if (idx < 0) idx = 0;
            let next = (idx + delta + list.length) % list.length;
            win.folderFilter = list[next];
            playTickSound();
            win.rebuildModel(false);
            win.showStatus("CARPETA // " + (win.folderFilter === "all" ? "TODAS" : win.folderFilter.toUpperCase()), false);
            Qt.callLater(() => folderScrollSignal(next));
        }

        function triggerPreviewToggle() {
            if (win.currentIndex < 0 || win.currentIndex >= displayModel.count) return;
            let it = displayModel.get(win.currentIndex);
            if (!it) return;
            if (!it.isVideo) {
                win.showStatus("SOLO LOS VIDEOS TIENEN PREVIEW", false);
                return;
            }
            let wasPlaying = (win.playingIndex === win.currentIndex && win.previewPlaying);
            win.requestPreviewToggle();
            win.showStatus(wasPlaying ? "PREVIEW PAUSADO" : ("PREVIEW // " + it.name), false);
        }

        function cycleStyle(dir) {
            let styles = ["classic", "gallery", "grid"];
            let idx = styles.indexOf(win.pickerStyle);
            if (idx < 0) idx = 0;
            let step = (dir === -1) ? -1 : 1;
            win.pickerStyle = styles[(idx + step + styles.length) % styles.length];
            playTickSound();
            Qt.callLater(() => snapSignal());
        }

        function jumpRandom() {
            if (displayModel.count === 0) return;
            let idx = Math.floor(Math.random() * displayModel.count);
            if (displayModel.count > 1 && idx === win.currentIndex) {
                idx = (idx + 1) % displayModel.count;
            }
            win.currentIndex = idx;
            let it = displayModel.get(idx);
            if (it) win.showStatus("AZAR // " + it.name + "  (ENTER APLICAR · R OTRO)", false);
        }

        function pickRandom() {
            if (displayModel.count === 0) return;
            let idx = Math.floor(Math.random() * displayModel.count);
            if (displayModel.count > 1 && idx === win.currentIndex) {
                idx = (idx + 1) % displayModel.count;
            }
            win.currentIndex = idx;
            applyWallpaperAt(idx);
        }

        // ── Main Backdrop & Keyboard Handler ─────────────────────────────────
        Item {
            id: rootCanvas
            anchors.fill: parent
            focus: true
            opacity: win.reveal
            scale: 0.96 + 0.04 * win.reveal
            Behavior on opacity { NumberAnimation { duration: 175; easing.type: Easing.OutExpo } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutExpo } }

            Keys.onPressed: (event) => {
                let ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                let shift = (event.modifiers & Qt.ShiftModifier) !== 0;

                if (searchInput.activeFocus) {
                    return;
                }

                if (event.key === Qt.Key_Escape) {
                    win.closePicker();
                    event.accepted = true;
                } else if (ctrl && (event.key === Qt.Key_Left || event.key === Qt.Key_H)) {
                    win.stepTopBar(-1);
                    event.accepted = true;
                } else if (ctrl && (event.key === Qt.Key_Right || event.key === Qt.Key_L)) {
                    win.stepTopBar(1);
                    event.accepted = true;
                } else if (shift && (event.key === Qt.Key_Left || event.key === Qt.Key_H)) {
                    win.stepFolder(-1);
                    event.accepted = true;
                } else if (shift && (event.key === Qt.Key_Right || event.key === Qt.Key_L)) {
                    win.stepFolder(1);
                    event.accepted = true;
                } else if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                    win.triggerPreviewToggle();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                    win.stepIndex(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                    win.stepIndex(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                    if (win.pickerStyle === "grid") win.stepIndex(-gridViewLoader.gridCols);
                    else win.stepIndex(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                    if (win.pickerStyle === "grid") win.stepIndex(gridViewLoader.gridCols);
                    else win.stepIndex(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp) {
                    win.stepIndex(-5);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageDown) {
                    win.stepIndex(5);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Home) {
                    if (displayModel.count > 0) win.currentIndex = 0;
                    event.accepted = true;
                } else if (event.key === Qt.Key_End) {
                    if (displayModel.count > 0) win.currentIndex = displayModel.count - 1;
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    win.applyWallpaperAt(win.currentIndex);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Backtab) {
                    win.cycleStyle(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab) {
                    win.cycleStyle(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Slash) {
                    win.topBarFocus = "search";
                    searchInput.forceActiveFocus();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Space || event.key === Qt.Key_F) {
                    win.toggleFavoriteAt(win.currentIndex);
                    event.accepted = true;
                } else if (event.key === Qt.Key_R) {
                    win.topBarFocus = "random";
                    win.jumpRandom();
                    event.accepted = true;
                } else if (event.key === Qt.Key_O) {
                    win.rollPanelOpen = !win.rollPanelOpen;
                    if (win.rollPanelOpen) {
                        win.topBarFocus = "roll";
                        win.showStatus("ROLL FAVORITOS // " + (win.rollEnabled ? "ACTIVO" : "CONFIGURAR"), false);
                    } else {
                        win.topBarFocus = win.typeFilter;
                    }
                    win.playTickSound();
                    event.accepted = true;
                } else if (event.key === Qt.Key_N && win.rollPanelOpen) {
                    win.triggerRollNext();
                    event.accepted = true;
                }
            }

            // CyberArch obsidian atmospheric backdrop tinted subtly with theme palette
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0.02 + win.colBar.r * 0.25, 0.02 + win.colBar.g * 0.22, 0.03 + win.colBar.b * 0.22, 0.84) }
                    GradientStop { position: 0.5; color: Qt.rgba(0.015, 0.018, 0.028, 0.72) }
                    GradientStop { position: 1.0; color: Qt.rgba(0.02 + win.colBar.r * 0.30, 0.02 + win.colBar.g * 0.25, 0.03 + win.colBar.b * 0.25, 0.88) }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: win.closePicker()
                }
            }

            // Subtle ambient central horizon glow behind the active wallpaper wheel
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: win.s(14)
                width: Math.min(parent.width * 0.72, win.s(980))
                height: win.s(2)
                visible: win.pickerStyle !== "grid"
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.25; color: win.tint(win.colAccent, 0.16) }
                    GradientStop { position: 0.5; color: win.tint(win.colAccent, 0.32) }
                    GradientStop { position: 0.75; color: win.tint(win.colAccent, 0.16) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            // ── Top CyberArch Floating HUD Bars ──────────────────────────────
            Column {
                id: topBars
                anchors.top: parent.top
                anchors.topMargin: win.s(46) - Math.round((1.0 - win.reveal) * win.s(18))
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: win.s(8)
                z: 500
                Behavior on anchors.topMargin { NumberAnimation { duration: 220; easing.type: Easing.OutExpo } }

                // Primary control bar (chamfered CyberArch HUD)
                HudPanel {
                    id: mainToolbar
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: win.s(46)
                    width: toolbarRow.implicitWidth + win.s(28)
                    cut: win.s(11)

                    MouseArea { anchors.fill: parent } // swallow backdrop clicks

                    RowLayout {
                        id: toolbarRow
                        anchors.centerIn: parent
                        spacing: win.s(6)

                        // Brand / Module tag
                        Row {
                            spacing: win.s(6)
                            Layout.rightMargin: win.s(4)
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰸉"
                                font.family: win.fontIcon
                                font.pixelSize: win.s(14)
                                color: win.colAccent
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "WALLS"
                                font.family: win.fontTitle
                                font.pixelSize: win.s(12)
                                font.bold: true
                                font.letterSpacing: 1.2
                                color: win.colText
                            }
                        }

                        // Divider
                        Rectangle { width: 1; height: win.s(20); color: win.tint(win.colAccent, 0.28); Layout.rightMargin: 2 }

                        // Style tabs (Skew | 3D | Grid)
                        Repeater {
                            model: [
                                { id: "classic", icon: "󰟀", label: "SKEW" },
                                { id: "gallery", icon: "󰆟", label: "3D" },
                                { id: "grid",    icon: "󰀻", label: "GRID" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: win.pickerStyle === modelData.id
                                height: win.s(30)
                                implicitWidth: styleContent.implicitWidth + win.s(18)
                                radius: win.s(3)
                                color: active
                                    ? win.colAccent
                                    : (styleMa.containsMouse ? win.tint(win.colAccent, 0.16) : "transparent")
                                border.width: active ? 0 : (styleMa.containsMouse ? 1 : 0)
                                border.color: win.tint(win.colAccent, 0.45)
                                Behavior on color { ColorAnimation { duration: 130 } }

                                Row {
                                    id: styleContent
                                    anchors.centerIn: parent
                                    spacing: win.s(5)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: parent.parent.modelData.icon
                                        font.family: win.fontIcon
                                        font.pixelSize: win.s(12)
                                        color: parent.parent.active ? win.colBg : win.colAccent2
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: parent.parent.modelData.label
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(11)
                                        font.bold: true
                                        font.letterSpacing: 0.6
                                        color: parent.parent.active ? win.colBg : win.colText
                                    }
                                }
                                MouseArea {
                                    id: styleMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.pickerStyle = parent.modelData.id;
                                        win.playTickSound();
                                        Qt.callLater(() => win.snapSignal());
                                    }
                                }
                            }
                        }

                        // Divider
                        Rectangle { width: 1; height: win.s(20); color: win.tint(win.colAccent, 0.28); Layout.leftMargin: 3; Layout.rightMargin: 3 }

                        // Type filters
                        Repeater {
                            model: [
                                { id: "all",    icon: "",   label: "TODOS" },
                                { id: "images", icon: "󰋩", label: "IMG" },
                                { id: "videos", icon: "󰕧", label: "VIDEO" },
                                { id: "fav",    icon: "󰓎", label: "FAV" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: win.typeFilter === modelData.id
                                height: win.s(30)
                                implicitWidth: filterContent.implicitWidth + win.s(16)
                                radius: win.s(3)
                                color: active
                                    ? win.tint(win.colAccent, 0.20)
                                    : (filterMa.containsMouse ? win.tint(win.colAccent, 0.10) : "transparent")
                                border.width: active ? 1 : 0
                                border.color: win.tint(win.colAccent, 0.72)
                                Behavior on color { ColorAnimation { duration: 130 } }

                                // Bottom neon indicator strip on active filter
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 2
                                    visible: parent.active
                                    color: win.colAccent
                                }

                                Row {
                                    id: filterContent
                                    anchors.centerIn: parent
                                    spacing: win.s(4)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: parent.parent.modelData.icon !== ""
                                        text: parent.parent.modelData.icon
                                        font.family: win.fontIcon
                                        font.pixelSize: win.s(11)
                                        color: parent.parent.modelData.id === "fav" && parent.parent.active
                                            ? win.colGold
                                            : (parent.parent.active ? win.colAccent2 : win.colMuted)
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: parent.parent.modelData.label
                                        font.family: win.fontUi
                                        font.pixelSize: win.s(11)
                                        font.bold: parent.parent.active
                                        color: parent.parent.active ? win.colText : win.colMuted
                                    }
                                }
                                MouseArea {
                                    id: filterMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.typeFilter = parent.modelData.id;
                                        win.topBarFocus = parent.modelData.id;
                                        rootCanvas.forceActiveFocus();
                                        win.playTickSound();
                                        win.rebuildModel(false);
                                    }
                                }
                            }
                        }

                        // Divider
                        Rectangle { width: 1; height: win.s(20); color: win.tint(win.colAccent, 0.28); Layout.leftMargin: 3; Layout.rightMargin: 3 }

                        // Search box (sharp tactical HUD input)
                        Rectangle {
                            height: win.s(30)
                            width: win.s(186)
                            radius: win.s(3)
                            color: Qt.rgba(0.025, 0.03, 0.045, 0.94)
                            border.width: 1
                            border.color: searchInput.activeFocus ? win.colAccent : win.tint(win.colAccent, 0.26)
                            Behavior on border.color { ColorAnimation { duration: 140 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: win.s(9)
                                anchors.rightMargin: win.s(8)
                                spacing: win.s(6)

                                Text {
                                    text: "󰍉"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(12)
                                    color: searchInput.activeFocus ? win.colAccent : win.colMuted
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    font.family: win.fontUi
                                    font.pixelSize: win.s(11)
                                    color: win.colText
                                    selectionColor: win.colAccent
                                    selectedTextColor: win.colBg
                                    clip: true
                                    onActiveFocusChanged: {
                                        if (activeFocus) win.topBarFocus = "search";
                                    }
                                    onTextChanged: {
                                        win.searchQuery = text;
                                        searchDebounce.restart();
                                    }
                                    Keys.onPressed: (event) => {
                                        let ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                                        let shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                                        if (ctrl && (event.key === Qt.Key_Left || event.key === Qt.Key_H)) {
                                            win.stepTopBar(-1);
                                            event.accepted = true;
                                        } else if (ctrl && (event.key === Qt.Key_Right || event.key === Qt.Key_L)) {
                                            win.stepTopBar(1);
                                            event.accepted = true;
                                        } else if (shift && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                            win.stepFolder(event.key === Qt.Key_Right ? 1 : -1);
                                            event.accepted = true;
                                        } else if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                                            win.topBarFocus = win.typeFilter;
                                            rootCanvas.forceActiveFocus();
                                            win.triggerPreviewToggle();
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Escape) {
                                            if (win.searchQuery !== "") {
                                                win.searchQuery = "";
                                                searchInput.text = "";
                                                win.rebuildModel(false);
                                            } else {
                                                win.topBarFocus = win.typeFilter;
                                                rootCanvas.forceActiveFocus();
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            win.topBarFocus = win.typeFilter;
                                            rootCanvas.forceActiveFocus();
                                            if (displayModel.count > 0) win.applyWallpaperAt(win.currentIndex);
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                                            win.topBarFocus = win.typeFilter;
                                            rootCanvas.forceActiveFocus();
                                            event.accepted = true;
                                        }
                                    }

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "BUSCAR (/)"
                                        font: searchInput.font
                                        color: win.colMuted
                                        visible: searchInput.text === "" && !searchInput.activeFocus
                                    }
                                }

                                Text {
                                    text: "󰅖"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(11)
                                    color: win.colMuted
                                    visible: searchInput.text !== ""
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchInput.text = "";
                                            win.searchQuery = "";
                                            win.rebuildModel(false);
                                            rootCanvas.forceActiveFocus();
                                        }
                                    }
                                }
                            }

                            Timer {
                                id: searchDebounce
                                interval: 100
                                onTriggered: win.rebuildModel(false)
                            }
                        }

                        // Random button
                        Rectangle {
                            readonly property bool randHi: randMa.containsMouse || win.topBarFocus === "random"
                            height: win.s(30)
                            implicitWidth: randContent.implicitWidth + win.s(16)
                            radius: win.s(3)
                            color: randHi ? win.tint(win.colGold, 0.24) : win.tint(win.colAccent, 0.08)
                            border.width: 1
                            border.color: randHi ? win.colGold : win.tint(win.colAccent, 0.34)
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Behavior on border.color { ColorAnimation { duration: 130 } }

                            Row {
                                id: randContent
                                anchors.centerIn: parent
                                spacing: win.s(5)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰒟"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(12)
                                    color: parent.parent.randHi ? win.colGold : win.colAccent2
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "AZAR"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(11)
                                    font.bold: true
                                    color: parent.parent.randHi ? win.colGold : win.colText
                                }
                            }
                            MouseArea {
                                id: randMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.topBarFocus = "random";
                                    win.pickRandom();
                                }
                            }
                        }

                        // Favorites Roll button
                        Rectangle {
                            readonly property bool rollHi: rollBtnMa.containsMouse || win.rollPanelOpen || win.topBarFocus === "roll"
                            height: win.s(30)
                            implicitWidth: rollBtnContent.implicitWidth + win.s(16)
                            radius: win.s(3)
                            color: win.rollEnabled
                                ? win.tint(win.colAccent, rollHi ? 0.34 : 0.22)
                                : (rollHi ? win.tint(win.colAccent, 0.16) : win.tint(win.colAccent, 0.06))
                            border.width: 1
                            border.color: win.rollEnabled
                                ? win.colAccent
                                : (rollHi ? win.tint(win.colAccent, 0.72) : win.tint(win.colAccent, 0.30))
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Behavior on border.color { ColorAnimation { duration: 130 } }

                            Row {
                                id: rollBtnContent
                                anchors.centerIn: parent
                                spacing: win.s(5)

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: win.rollEnabled
                                    width: win.s(6)
                                    height: win.s(6)
                                    radius: win.s(3)
                                    color: win.colGold

                                    SequentialAnimation on opacity {
                                        running: win.rollEnabled
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 0.45; to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 1.0; to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰑐"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(12)
                                    color: win.rollEnabled ? win.colGold : (parent.parent.rollHi ? win.colAccent2 : win.colMuted)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.rollEnabled ? ("ROLL · " + win.formatIntervalShort(win.rollIntervalSec)) : "ROLL"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(11)
                                    font.bold: true
                                    color: win.rollEnabled ? win.colText : (parent.parent.rollHi ? win.colText : win.colMuted)
                                }
                            }
                            MouseArea {
                                id: rollBtnMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.rollPanelOpen = !win.rollPanelOpen;
                                    win.topBarFocus = win.rollPanelOpen ? "roll" : win.typeFilter;
                                    rootCanvas.forceActiveFocus();
                                    win.playTickSound();
                                }
                            }
                        }
                    }
                }

                // Favorites Random Roll Configurator Drawer (chamfered CyberArch HUD)
                HudPanel {
                    id: rollDrawer
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: win.rollPanelOpen
                    height: rollCol.implicitHeight + win.s(20)
                    width: Math.min(win.width - win.s(80), rollCol.implicitWidth + win.s(30))
                    cut: win.s(10)
                    bgAlpha: 0.92
                    borderColor: win.rollEnabled ? win.tint(win.colAccent, 0.72) : win.tint(win.colAccent, 0.36)

                    MouseArea { anchors.fill: parent }

                    Column {
                        id: rollCol
                        anchors.centerIn: parent
                        spacing: win.s(8)

                        // Row 1: Title, ON/OFF toggle, Next Now, Media Pool, Live Status
                        Row {
                            id: rollRow1
                            spacing: win.s(8)

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: win.s(5)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰓎"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(12)
                                    color: win.colGold
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "ROLL FAVORITOS"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(11)
                                    font.bold: true
                                    font.letterSpacing: 0.8
                                    color: win.colText
                                }
                            }

                            // Master ON/OFF toggle
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: win.s(26)
                                width: rollToggleRow.implicitWidth + win.s(16)
                                radius: win.s(3)
                                color: win.rollEnabled
                                    ? win.colAccent
                                    : (rollToggleMa.containsMouse ? win.tint(win.colAccent, 0.18) : Qt.rgba(0.03, 0.04, 0.06, 0.9))
                                border.width: 1
                                border.color: win.rollEnabled ? win.colAccent2 : win.tint(win.colAccent, 0.42)
                                Behavior on color { ColorAnimation { duration: 130 } }

                                Row {
                                    id: rollToggleRow
                                    anchors.centerIn: parent
                                    spacing: win.s(5)
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: win.s(6); height: win.s(6); radius: win.s(3)
                                        color: win.rollEnabled ? win.colBg : win.colMuted
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.rollEnabled ? "ACTIVO" : "ACTIVAR"
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(10)
                                        font.bold: true
                                        font.letterSpacing: 0.6
                                        color: win.rollEnabled ? win.colBg : win.colText
                                    }
                                }
                                MouseArea {
                                    id: rollToggleMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        let target = !win.rollEnabled;
                                        win.playConfirmSound();
                                        win.configureRoll(
                                            { enabled: target },
                                            target
                                                ? ("ROLL ACTIVO // CADA " + win.formatIntervalShort(win.rollIntervalSec) + " · " + win.rollAnimation.toUpperCase())
                                                : "ROLL DETENIDO"
                                        );
                                    }
                                }
                            }

                            // Next / Test Animation button
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: win.s(26)
                                width: rollNextRow.implicitWidth + win.s(14)
                                radius: win.s(3)
                                color: rollNextMa.containsMouse ? win.tint(win.colGold, 0.22) : win.tint(win.colAccent, 0.10)
                                border.width: 1
                                border.color: rollNextMa.containsMouse ? win.colGold : win.tint(win.colAccent, 0.42)
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Row {
                                    id: rollNextRow
                                    anchors.centerIn: parent
                                    spacing: win.s(5)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰒭"
                                        font.family: win.fontIcon
                                        font.pixelSize: win.s(12)
                                        color: rollNextMa.containsMouse ? win.colGold : win.colAccent2
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "SIGUIENTE (N)"
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(10)
                                        font.bold: true
                                        color: rollNextMa.containsMouse ? win.colGold : win.colText
                                    }
                                }
                                MouseArea {
                                    id: rollNextMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.triggerRollNext()
                                }
                            }

                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: win.s(18); color: win.tint(win.colAccent, 0.25) }

                            // Media scope chips (Todos vs Solo Img)
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: win.s(4)
                                Repeater {
                                    model: [
                                        { id: "all",    label: "TODOS" },
                                        { id: "images", label: "SOLO IMG" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: win.rollMediaMode === modelData.id
                                        height: win.s(24)
                                        width: mChipLbl.implicitWidth + win.s(12)
                                        radius: win.s(2)
                                        color: active
                                            ? win.tint(win.colAccent, 0.24)
                                            : (mChipMa.containsMouse ? win.tint(win.colAccent, 0.10) : "transparent")
                                        border.width: 1
                                        border.color: active ? win.tint(win.colAccent, 0.78) : win.tint(win.colAccent, 0.22)
                                        Text {
                                            id: mChipLbl
                                            anchors.centerIn: parent
                                            text: parent.modelData.label + " (" + (parent.modelData.id === "images" ? win.rollFavImgCount : win.rollFavAllCount) + ")"
                                            font.family: win.fontUi
                                            font.pixelSize: win.s(10)
                                            font.bold: parent.active
                                            color: parent.active ? win.colText : win.colMuted
                                        }
                                        MouseArea {
                                            id: mChipMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.playTickSound();
                                                win.configureRoll(
                                                    { mediaMode: parent.modelData.id },
                                                    "ROLL POOL // " + parent.modelData.label
                                                );
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: win.s(18); color: win.tint(win.colAccent, 0.25) }

                            // Live countdown / pool status badge
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: win.s(24)
                                width: rollStatLbl.implicitWidth + win.s(14)
                                radius: win.s(2)
                                color: Qt.rgba(0.025, 0.03, 0.045, 0.88)
                                border.width: 1
                                border.color: win.rollRunning ? win.tint(win.colGold, 0.65) : win.tint(win.colAccent, 0.25)
                                Text {
                                    id: rollStatLbl
                                    anchors.centerIn: parent
                                    text: win.rollRunning && win.rollCountdownText !== ""
                                        ? ("PRÓXIMO // " + win.rollCountdownText)
                                        : (win.rollPoolCount > 0 ? (win.rollPoolCount + " FAVS LISTOS") : "0 FAVS")
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(10)
                                    font.bold: true
                                    color: win.rollRunning ? win.colGold : (win.rollPoolCount > 0 ? win.colAccent2 : win.colError)
                                }
                            }
                        }

                        // Subtle horizontal hairline divider
                        Rectangle {
                            width: Math.max(rollRow1.implicitWidth, rollRow2.implicitWidth)
                            height: 1
                            color: win.tint(win.colAccent, 0.18)
                        }

                        // Row 2: Interval presets + fine stepper | 4 Transition Animations
                        Row {
                            id: rollRow2
                            spacing: win.s(8)

                            // Interval section
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: win.s(4)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰥔"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(12)
                                    color: win.colAccent2
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "CADA"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(10)
                                    font.bold: true
                                    color: win.colMuted
                                    rightPadding: win.s(2)
                                }

                                Repeater {
                                    model: [
                                        { sec: 5,    label: "5s" },
                                        { sec: 30,   label: "30s" },
                                        { sec: 60,   label: "1m" },
                                        { sec: 300,  label: "5m" },
                                        { sec: 900,  label: "15m" },
                                        { sec: 1800, label: "30m" },
                                        { sec: 3600, label: "1h" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: win.rollIntervalSec === modelData.sec
                                        height: win.s(24)
                                        width: ivLbl.implicitWidth + win.s(12)
                                        radius: win.s(2)
                                        color: active
                                            ? win.tint(win.colAccent, 0.26)
                                            : (ivMa.containsMouse ? win.tint(win.colAccent, 0.12) : Qt.rgba(0.03, 0.035, 0.055, 0.72))
                                        border.width: 1
                                        border.color: active ? win.colAccent : win.tint(win.colAccent, 0.24)
                                        Behavior on color { ColorAnimation { duration: 110 } }

                                        Text {
                                            id: ivLbl
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(10)
                                            font.bold: parent.active
                                            color: parent.active ? win.colText : win.colMuted
                                        }
                                        MouseArea {
                                            id: ivMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.playTickSound();
                                                win.configureRoll(
                                                    { intervalSec: parent.modelData.sec },
                                                    "ROLL INTERVALO // " + parent.modelData.label
                                                );
                                            }
                                        }
                                    }
                                }

                                // Fine interval stepper (- / val / +)
                                Rectangle {
                                    height: win.s(24)
                                    width: win.s(22)
                                    radius: win.s(2)
                                    color: minusMa.containsMouse ? win.tint(win.colAccent, 0.22) : Qt.rgba(0.03, 0.035, 0.055, 0.85)
                                    border.width: 1
                                    border.color: win.tint(win.colAccent, 0.34)
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(12)
                                        font.bold: true
                                        color: win.colText
                                    }
                                    MouseArea {
                                        id: minusMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.stepRollInterval(-1)
                                    }
                                }

                                Rectangle {
                                    height: win.s(24)
                                    width: Math.max(win.s(42), curIvLbl.implicitWidth + win.s(10))
                                    radius: win.s(2)
                                    color: Qt.rgba(0.02, 0.025, 0.04, 0.92)
                                    border.width: 1
                                    border.color: win.tint(win.colAccent, 0.45)
                                    Text {
                                        id: curIvLbl
                                        anchors.centerIn: parent
                                        text: win.formatIntervalShort(win.rollIntervalSec)
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(10)
                                        font.bold: true
                                        color: win.colAccent2
                                    }
                                }

                                Rectangle {
                                    height: win.s(24)
                                    width: win.s(22)
                                    radius: win.s(2)
                                    color: plusMa.containsMouse ? win.tint(win.colAccent, 0.22) : Qt.rgba(0.03, 0.035, 0.055, 0.85)
                                    border.width: 1
                                    border.color: win.tint(win.colAccent, 0.34)
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        font.family: win.fontTitle
                                        font.pixelSize: win.s(12)
                                        font.bold: true
                                        color: win.colText
                                    }
                                    MouseArea {
                                        id: plusMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.stepRollInterval(1)
                                    }
                                }
                            }

                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: win.s(18); color: win.tint(win.colAccent, 0.25) }

                            // 4 Distinct Transition Animations
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: win.s(4)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "ANIM"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(10)
                                    font.bold: true
                                    color: win.colMuted
                                    rightPadding: win.s(2)
                                }

                                Repeater {
                                    model: [
                                        { id: "glitch",  icon: "󱐋", label: "GLITCH" },
                                        { id: "scan",    icon: "󰚀", label: "SCAN" },
                                        { id: "shutter", icon: "󰘔", label: "SHUTTER" },
                                        { id: "pulse",   icon: "󰆞", label: "PULSE" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: win.rollAnimation === modelData.id
                                        height: win.s(24)
                                        width: animContent.implicitWidth + win.s(14)
                                        radius: win.s(2)
                                        color: active
                                            ? win.colAccent
                                            : (animMa.containsMouse ? win.tint(win.colAccent, 0.16) : Qt.rgba(0.03, 0.035, 0.055, 0.72))
                                        border.width: 1
                                        border.color: active ? win.colAccent2 : win.tint(win.colAccent, 0.26)
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        Row {
                                            id: animContent
                                            anchors.centerIn: parent
                                            spacing: win.s(4)
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.parent.modelData.icon
                                                font.family: win.fontIcon
                                                font.pixelSize: win.s(11)
                                                color: parent.parent.active ? win.colBg : win.colAccent2
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.parent.modelData.label
                                                font.family: win.fontTitle
                                                font.pixelSize: win.s(10)
                                                font.bold: true
                                                color: parent.parent.active ? win.colBg : win.colText
                                            }
                                        }
                                        MouseArea {
                                            id: animMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.playTickSound();
                                                win.configureRoll(
                                                    { animation: parent.modelData.id },
                                                    "ANIMACIÓN ROLL // " + parent.modelData.label
                                                );
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Folder filter strip (chamfered secondary CyberArch strip)
                HudPanel {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: win.s(34)
                    width: Math.min(win.width - win.s(80), folderRow.implicitWidth + win.s(26))
                    cut: win.s(8)
                    bgAlpha: 0.84
                    borderColor: win.tint(win.colAccent, 0.28)
                    showEndTicks: false
                    visible: win.folders.length > 0

                    MouseArea { anchors.fill: parent }

                    Flickable {
                        id: folderFlick
                        anchors.fill: parent
                        anchors.leftMargin: win.s(12)
                        anchors.rightMargin: win.s(12)
                        contentWidth: folderRow.implicitWidth
                        contentHeight: height
                        flickableDirection: Flickable.HorizontalFlick
                        clip: true

                        Behavior on contentX { NumberAnimation { duration: 180; easing.type: Easing.OutQuint } }

                        Connections {
                            target: win
                            function onFolderScrollSignal(idx) {
                                let item = folderRepeater.itemAt(idx);
                                if (!item) return;
                                let maxX = Math.max(0, folderFlick.contentWidth - folderFlick.width);
                                let targetX = item.x + item.width / 2 - folderFlick.width / 2;
                                folderFlick.contentX = Math.max(0, Math.min(maxX, targetX));
                            }
                        }

                        Row {
                            id: folderRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: win.s(5)

                            Repeater {
                                id: folderRepeater
                                model: ["all"].concat(win.folders)
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool active: win.folderFilter === modelData
                                    height: win.s(22)
                                    width: fLbl.implicitWidth + win.s(14)
                                    radius: win.s(2)
                                    color: active
                                        ? win.tint(win.colAccent, 0.22)
                                        : (fMa.containsMouse ? win.tint(win.colAccent, 0.11) : "transparent")
                                    border.width: active ? 1 : 0
                                    border.color: win.tint(win.colAccent, 0.78)
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        id: fLbl
                                        anchors.centerIn: parent
                                        text: parent.modelData === "all" ? "TODAS" : parent.modelData.toUpperCase()
                                        font.family: win.fontUi
                                        font.pixelSize: win.s(10)
                                        font.bold: parent.active
                                        color: parent.active ? win.colText : win.colMuted
                                    }
                                    MouseArea {
                                        id: fMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.folderFilter = parent.modelData;
                                            win.playTickSound();
                                            win.rebuildModel(false);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Empty State ──────────────────────────────────────────────────
            Text {
                anchors.centerIn: parent
                visible: displayModel.count === 0
                text: "// SIN WALLPAPERS CON ESTE FILTRO"
                font.family: win.fontTitle
                font.pixelSize: win.s(15)
                font.letterSpacing: 1.4
                color: win.colMuted
            }

            // =================================================================
            // STYLE 1: CYBERARCH SKEW CAROUSEL (PRIMARY WHEEL)
            // =================================================================
            Loader {
                id: classicViewLoader
                anchors.fill: parent
                active: win.pickerStyle === "classic" && displayModel.count > 0
                sourceComponent: Item {
                    id: classicRoot
                    anchors.fill: parent

                    readonly property real itemWidth: win.s(376)
                    readonly property real itemHeight: win.s(418)
                    readonly property real skewFactor: -0.34
                    readonly property real imageW: (itemWidth * 1.56) + ((itemHeight + win.s(44)) * Math.abs(skewFactor)) + win.s(90)
                    readonly property real imageH: itemHeight + win.s(48)

                    Connections {
                        target: win
                        function onSnapSignal() {
                            if (win.currentIndex >= 0) {
                                classicList.forceLayout();
                                classicList.positionViewAtIndex(win.currentIndex, ListView.Center);
                            }
                        }
                    }

                    Timer {
                        id: wheelThrottle
                        interval: 65
                    }

                    ListView {
                        id: classicList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        spacing: win.s(14)
                        model: displayModel
                        currentIndex: win.currentIndex
                        keyNavigationEnabled: false
                        clip: false
                        highlightRangeMode: ListView.StrictlyEnforceRange
                        preferredHighlightBegin: width / 2 - (classicRoot.itemWidth * 1.56) / 2
                        preferredHighlightEnd: width / 2 + (classicRoot.itemWidth * 1.56) / 2
                        highlightMoveDuration: 300
                        cacheBuffer: win.s(960)

                        onCurrentIndexChanged: {
                            if ((dragging || flicking) && currentIndex >= 0 && currentIndex !== win.currentIndex) {
                                win.currentIndex = currentIndex;
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            onWheel: (wheel) => {
                                if (wheelThrottle.running) { wheel.accepted = true; return; }
                                let delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y) ? wheel.angleDelta.x : wheel.angleDelta.y;
                                if (delta !== 0) {
                                    win.stepIndex(delta > 0 ? -1 : 1);
                                    wheelThrottle.start();
                                }
                                wheel.accepted = true;
                            }
                        }

                        delegate: Item {
                            id: cardSlot
                            required property int index
                            required property string name
                            required property string stem
                            required property string path
                            required property string url
                            required property string posterUrl
                            required property string folder
                            required property bool isVideo
                            required property bool isFavorite

                            readonly property bool isSelected: index === win.currentIndex
                            readonly property bool isActiveDesktop: path === win.currentWallpaper
                            readonly property int dist: Math.min(6, Math.abs(index - win.currentIndex))
                            readonly property real sideScale: Math.max(0.54, Math.pow(0.87, Math.max(0, dist - 1)))
                            readonly property real cardW: isSelected ? (classicRoot.itemWidth * 1.56) : (classicRoot.itemWidth * 0.43 * sideScale)
                            readonly property real cardH: isSelected ? (classicRoot.itemHeight + win.s(36)) : (classicRoot.itemHeight * Math.max(0.62, Math.pow(0.89, Math.max(0, dist - 1))))

                            width: cardW
                            height: cardH
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            anchors.verticalCenterOffset: isSelected ? win.s(6) : (cardMa.containsMouse ? win.s(13) : win.s(22))
                            z: isSelected ? 100 : (cardMa.containsMouse ? 80 : Math.max(1, 50 - dist))

                            Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutQuint } }
                            Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutQuint } }
                            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }

                            Connections {
                                target: win
                                function onRequestPreviewToggle() {
                                    if (cardSlot.isSelected && cardSlot.isVideo) {
                                        win.toggleVideoPreview(cardSlot.index, cardSlot.url, skewVideoOut);
                                    }
                                }
                            }

                            Item {
                                id: skewedBox
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: -(classicRoot.skewFactor * height) / 2
                                width: parent.width
                                height: parent.height
                                transform: Matrix4x4 {
                                    property real s: classicRoot.skewFactor
                                    matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                }

                                // Sharp CyberArch angular mask
                                Rectangle {
                                    id: cardMask
                                    anchors.fill: parent
                                    anchors.margins: win.s(2)
                                    radius: cardSlot.isSelected ? win.s(6) : win.s(4)
                                    visible: false
                                    layer.enabled: true
                                }

                                // Obsidian card backing
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: win.s(2)
                                    radius: cardMask.radius
                                    color: win.colSurface
                                }

                                // Masked media layer
                                Item {
                                    anchors.fill: parent
                                    anchors.margins: win.s(2)
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: cardMask
                                    }

                                    Image {
                                        id: skewImg
                                        anchors.centerIn: parent
                                        anchors.horizontalCenterOffset: win.s(-45)
                                        width: classicRoot.imageW
                                        height: classicRoot.imageH
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                        sourceSize.width: Math.round(classicRoot.imageW)
                                        sourceSize.height: Math.round(classicRoot.imageH)
                                        source: cardSlot.isVideo ? cardSlot.posterUrl : cardSlot.url
                                        scale: cardSlot.isSelected ? 1.04 : (cardMa.containsMouse ? 1.02 : 1.0)
                                        opacity: status === Image.Ready ? 1.0 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutQuint } }
                                        transform: Matrix4x4 {
                                            property real s: -classicRoot.skewFactor
                                            matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                        }
                                    }

                                    // Live video preview on active card
                                    VideoOutput {
                                        id: skewVideoOut
                                        anchors.centerIn: parent
                                        anchors.horizontalCenterOffset: win.s(-45)
                                        width: classicRoot.imageW
                                        height: classicRoot.imageH
                                        fillMode: VideoOutput.PreserveAspectCrop
                                        visible: cardSlot.isVideo && win.playingIndex === cardSlot.index && win.previewPlaying
                                        transform: Matrix4x4 {
                                            property real s: -classicRoot.skewFactor
                                            matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                        }
                                    }

                                    // Atmospheric dim on unselected cards (clears on hover/select)
                                    Rectangle {
                                        anchors.fill: parent
                                        color: "#05060a"
                                        opacity: cardSlot.isSelected ? 0.0 : (cardMa.containsMouse ? 0.08 : Math.min(0.56, 0.24 + cardSlot.dist * 0.075))
                                        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                    }

                                    // Bottom cinematic HUD scrim on selected card
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: win.s(86)
                                        opacity: cardSlot.isSelected ? 1.0 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: "transparent" }
                                            GradientStop { position: 0.55; color: Qt.rgba(0.03, 0.035, 0.05, 0.62) }
                                            GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.04, 0.90) }
                                        }
                                    }

                                    // Video fallback label while generating thumbnail
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: win.s(6)
                                        visible: cardSlot.isVideo && skewImg.status !== Image.Ready
                                        transform: Matrix4x4 {
                                            property real s: -classicRoot.skewFactor
                                            matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                        }
                                        Text {
                                            text: "󰕧"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(16)
                                            color: win.colAccent
                                        }
                                        Text {
                                            text: "VIDEO"
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(13)
                                            color: win.colAccent
                                        }
                                    }
                                }

                                // CyberArch Tactical Border + Kiroshi Lock-On Brackets + Neon Glow
                                CyberCardFrame {
                                    anchors.fill: parent
                                    anchors.margins: win.s(2)
                                    selected: cardSlot.isSelected
                                    hovered: cardMa.containsMouse
                                    activeDesktop: cardSlot.isActiveDesktop
                                    frameRadius: cardMask.radius
                                }

                                MouseArea {
                                    id: cardMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (cardSlot.isSelected) {
                                            win.applyWallpaperAt(cardSlot.index);
                                        } else {
                                            win.currentIndex = cardSlot.index;
                                            win.applyWallpaperAt(cardSlot.index);
                                        }
                                    }
                                }

                                // Upright bottom HUD caption inside selected card (counter-skewed)
                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: win.s(26)
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: win.s(16)
                                    spacing: win.s(8)
                                    visible: cardSlot.isSelected
                                    transform: Matrix4x4 {
                                        property real s: -classicRoot.skewFactor
                                        matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                    }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: win.s(3)
                                        height: win.s(26)
                                        color: win.colAccent
                                    }

                                    Column {
                                        spacing: win.s(1)
                                        Text {
                                            text: cardSlot.folder.toUpperCase() + (cardSlot.isVideo ? "  //  VIDEO" : "  //  IMG")
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(10)
                                            font.bold: true
                                            font.letterSpacing: 1.0
                                            color: win.colAccent2
                                        }
                                        Text {
                                            width: Math.min(implicitWidth, classicRoot.itemWidth * 1.15)
                                            text: cardSlot.stem
                                            elide: Text.ElideRight
                                            font.family: win.fontUi
                                            font.pixelSize: win.s(13)
                                            font.bold: true
                                            color: win.colText
                                        }
                                    }
                                }

                                // Upright angular HUD action tags on selected card (counter-skewed)
                                Row {
                                    anchors.top: parent.top
                                    anchors.topMargin: win.s(14)
                                    anchors.right: parent.right
                                    anchors.rightMargin: win.s(24)
                                    spacing: win.s(6)
                                    visible: cardSlot.isSelected
                                    transform: Matrix4x4 {
                                        property real s: -classicRoot.skewFactor
                                        matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                                    }

                                    // Active desktop badge
                                    Rectangle {
                                        visible: cardSlot.isActiveDesktop
                                        height: win.s(24)
                                        width: actLbl.implicitWidth + win.s(14)
                                        radius: win.s(3)
                                        color: win.colGold
                                        Text {
                                            id: actLbl
                                            anchors.centerIn: parent
                                            text: "ACTIVO"
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(10)
                                            font.bold: true
                                            font.letterSpacing: 0.8
                                            color: win.colBg
                                        }
                                    }

                                    // Video play/pause preview tag
                                    Rectangle {
                                        visible: cardSlot.isVideo
                                        height: win.s(24)
                                        width: playRow.implicitWidth + win.s(14)
                                        radius: win.s(3)
                                        color: Qt.rgba(0.03, 0.04, 0.06, 0.88)
                                        border.width: 1
                                        border.color: win.colAccent
                                        Row {
                                            id: playRow
                                            anchors.centerIn: parent
                                            spacing: win.s(5)
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (win.playingIndex === cardSlot.index && win.previewPlaying) ? "󰏤" : "󰐊"
                                                font.family: win.fontIcon
                                                font.pixelSize: win.s(11)
                                                color: win.colAccent2
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (win.playingIndex === cardSlot.index && win.previewPlaying) ? "PAUSA" : "PREVIEW"
                                                font.family: win.fontTitle
                                                font.pixelSize: win.s(10)
                                                font.bold: true
                                                color: win.colText
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => {
                                                m.accepted = true;
                                                win.toggleVideoPreview(cardSlot.index, cardSlot.url, skewVideoOut);
                                            }
                                        }
                                    }

                                    // Favorite toggle button
                                    Rectangle {
                                        height: win.s(24)
                                        width: win.s(28)
                                        radius: win.s(3)
                                        color: Qt.rgba(0.03, 0.04, 0.06, 0.88)
                                        border.width: 1
                                        border.color: cardSlot.isFavorite ? win.colGold : win.tint(win.colAccent, 0.45)
                                        Text {
                                            anchors.centerIn: parent
                                            text: cardSlot.isFavorite ? "󰓎" : "󰓒"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(13)
                                            color: cardSlot.isFavorite ? win.colGold : win.colText
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => {
                                                m.accepted = true;
                                                win.toggleFavoriteAt(cardSlot.index);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // STYLE 2: CYBERARCH 3D COVERFLOW
            // =================================================================
            Loader {
                id: galleryViewLoader
                anchors.fill: parent
                active: win.pickerStyle === "gallery" && displayModel.count > 0
                sourceComponent: Item {
                    id: galRoot
                    anchors.fill: parent

                    readonly property real cardHeight: Math.max(win.s(264), win.height * 0.40)
                    readonly property real cardWidth: cardHeight * 0.72
                    readonly property real centerWidth: cardHeight * 16 / 9
                    readonly property real firstOffset: centerWidth / 2 + cardWidth / 2 + win.s(18)
                    readonly property real pitch: cardWidth * 0.96
                    readonly property real sideStep: 0.48
                    readonly property real slotWidth: pitch * sideStep
                    readonly property real stageY: win.height * 0.525

                    Connections {
                        target: win
                        function onSnapSignal() {
                            if (win.currentIndex >= 0) {
                                galList.forceLayout();
                                galList.positionViewAtIndex(win.currentIndex, ListView.Center);
                            }
                        }
                    }

                    Timer { id: galThrottle; interval: 65 }

                    ListView {
                        id: galList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        model: displayModel
                        currentIndex: win.currentIndex
                        keyNavigationEnabled: false
                        clip: false
                        highlightRangeMode: ListView.StrictlyEnforceRange
                        preferredHighlightBegin: width / 2 - galRoot.slotWidth / 2
                        preferredHighlightEnd: width / 2 + galRoot.slotWidth / 2
                        highlightMoveDuration: 360
                        cacheBuffer: win.s(860)

                        onCurrentIndexChanged: {
                            if ((dragging || flicking) && currentIndex >= 0 && currentIndex !== win.currentIndex) {
                                win.currentIndex = currentIndex;
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            onWheel: (wheel) => {
                                if (galThrottle.running) { wheel.accepted = true; return; }
                                let delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y) ? wheel.angleDelta.x : wheel.angleDelta.y;
                                if (delta !== 0) {
                                    win.stepIndex(delta > 0 ? -1 : 1);
                                    galThrottle.start();
                                }
                                wheel.accepted = true;
                            }
                        }

                        delegate: Item {
                            id: gSlot
                            required property int index
                            required property string name
                            required property string stem
                            required property string folder
                            required property string path
                            required property string url
                            required property string posterUrl
                            required property bool isVideo
                            required property bool isFavorite

                            width: galRoot.slotWidth
                            height: galList.height

                            readonly property real t: (gSlot.x + galRoot.slotWidth / 2 - galList.contentX - galList.width / 2) / galRoot.slotWidth
                            readonly property real absT: Math.abs(t)
                            readonly property real offset: Math.sign(t) * (Math.min(absT, 1) * galRoot.firstOffset + Math.max(absT - 1, 0) * galRoot.sideStep * galRoot.pitch)
                            readonly property bool isSelected: index === win.currentIndex
                            readonly property bool isActiveDesktop: path === win.currentWallpaper

                            z: 100 - Math.round(absT * 10)

                            Item {
                                id: gHost
                                width: galRoot.cardWidth + (galRoot.centerWidth - galRoot.cardWidth) * Math.max(0, 1 - gSlot.absT)
                                height: galRoot.cardHeight
                                x: galList.width / 2 + gSlot.offset - (gSlot.x - galList.contentX) - width / 2
                                y: galRoot.stageY - height / 2 - (gSlot.isSelected ? win.s(10) : (gMa.containsMouse ? win.s(5) : 0))
                                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
                                transform: Rotation {
                                    origin.x: gHost.width / 2
                                    origin.y: gHost.height / 2
                                    axis { x: 0; y: 1; z: 0 }
                                    angle: -Math.sign(gSlot.t) * Math.min(gSlot.absT, 1) * 18
                                }

                                Rectangle {
                                    id: gMask
                                    anchors.fill: parent
                                    radius: win.s(6)
                                    visible: false
                                    layer.enabled: true
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: gMask.radius
                                    color: win.colSurface
                                }

                                Item {
                                    anchors.fill: parent
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: gMask
                                    }

                                    Image {
                                        anchors.fill: parent
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                        sourceSize.width: Math.round(galRoot.centerWidth)
                                        sourceSize.height: Math.round(galRoot.cardHeight)
                                        source: gSlot.isVideo ? gSlot.posterUrl : gSlot.url
                                        scale: gSlot.isSelected ? 1.03 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutQuint } }
                                    }

                                    VideoOutput {
                                        id: galVideoOut
                                        anchors.fill: parent
                                        fillMode: VideoOutput.PreserveAspectCrop
                                        visible: gSlot.isVideo && win.playingIndex === gSlot.index && win.previewPlaying
                                    }

                                    Connections {
                                        target: win
                                        function onRequestPreviewToggle() {
                                            if (gSlot.isSelected && gSlot.isVideo) {
                                                win.toggleVideoPreview(gSlot.index, gSlot.url, galVideoOut);
                                            }
                                        }
                                    }

                                    // Bottom scrim on active 3D card
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: win.s(76)
                                        opacity: gSlot.isSelected ? 1.0 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: 180 } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: "transparent" }
                                            GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.04, 0.88) }
                                        }
                                    }
                                }

                                // 3D depth shading on side cards
                                Rectangle {
                                    anchors.fill: parent
                                    radius: gMask.radius
                                    opacity: Math.min(gSlot.absT, 1) * (gMa.containsMouse ? 0.25 : 0.50)
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: gSlot.t > 0 ? "#040508" : "transparent" }
                                        GradientStop { position: 1.0; color: gSlot.t > 0 ? "transparent" : "#040508" }
                                    }
                                }

                                // CyberArch Tactical Frame + Kiroshi Brackets
                                CyberCardFrame {
                                    anchors.fill: parent
                                    selected: gSlot.isSelected
                                    hovered: gMa.containsMouse
                                    activeDesktop: gSlot.isActiveDesktop
                                    frameRadius: gMask.radius
                                }

                                MouseArea {
                                    id: gMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.currentIndex = gSlot.index;
                                        win.applyWallpaperAt(gSlot.index);
                                    }
                                }

                                // Bottom caption inside active 3D card
                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: win.s(16)
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: win.s(14)
                                    spacing: win.s(8)
                                    visible: gSlot.isSelected

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: win.s(3)
                                        height: win.s(24)
                                        color: win.colAccent
                                    }
                                    Column {
                                        spacing: 1
                                        Text {
                                            text: gSlot.folder.toUpperCase() + (gSlot.isVideo ? "  //  VIDEO" : "  //  IMG")
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(10)
                                            font.bold: true
                                            color: win.colAccent2
                                        }
                                        Text {
                                            width: Math.min(implicitWidth, galRoot.centerWidth * 0.72)
                                            text: gSlot.stem
                                            elide: Text.ElideRight
                                            font.family: win.fontUi
                                            font.pixelSize: win.s(13)
                                            font.bold: true
                                            color: win.colText
                                        }
                                    }
                                }

                                Row {
                                    anchors.top: parent.top
                                    anchors.topMargin: win.s(12)
                                    anchors.right: parent.right
                                    anchors.rightMargin: win.s(12)
                                    spacing: win.s(6)
                                    visible: gSlot.isSelected

                                    Rectangle {
                                        visible: gSlot.isActiveDesktop
                                        height: win.s(24)
                                        width: gActLbl.implicitWidth + win.s(14)
                                        radius: win.s(3)
                                        color: win.colGold
                                        Text {
                                            id: gActLbl
                                            anchors.centerIn: parent
                                            text: "ACTIVO"
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(10)
                                            font.bold: true
                                            color: win.colBg
                                        }
                                    }

                                    Rectangle {
                                        visible: gSlot.isVideo
                                        height: win.s(24)
                                        width: gPlayRow.implicitWidth + win.s(14)
                                        radius: win.s(3)
                                        color: Qt.rgba(0.03, 0.04, 0.06, 0.88)
                                        border.width: 1
                                        border.color: win.colAccent
                                        Row {
                                            id: gPlayRow
                                            anchors.centerIn: parent
                                            spacing: win.s(5)
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (win.playingIndex === gSlot.index && win.previewPlaying) ? "󰏤" : "󰐊"
                                                font.family: win.fontIcon
                                                font.pixelSize: win.s(11)
                                                color: win.colAccent2
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (win.playingIndex === gSlot.index && win.previewPlaying) ? "PAUSA" : "PREVIEW"
                                                font.family: win.fontTitle
                                                font.pixelSize: win.s(10)
                                                font.bold: true
                                                color: win.colText
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => {
                                                m.accepted = true;
                                                win.toggleVideoPreview(gSlot.index, gSlot.url, galVideoOut);
                                            }
                                        }
                                    }

                                    Rectangle {
                                        height: win.s(24)
                                        width: win.s(28)
                                        radius: win.s(3)
                                        color: Qt.rgba(0.03, 0.04, 0.06, 0.88)
                                        border.width: 1
                                        border.color: gSlot.isFavorite ? win.colGold : win.tint(win.colAccent, 0.45)
                                        Text {
                                            anchors.centerIn: parent
                                            text: gSlot.isFavorite ? "󰓎" : "󰓒"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(13)
                                            color: gSlot.isFavorite ? win.colGold : win.colText
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => {
                                                m.accepted = true;
                                                win.toggleFavoriteAt(gSlot.index);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // STYLE 3: CYBERARCH RESPONSIVE GRID
            // =================================================================
            Loader {
                id: gridViewLoader
                readonly property int gridCols: Math.max(3, Math.floor((win.width - win.s(140)) / win.s(310)))
                anchors.top: topBars.bottom
                anchors.topMargin: win.s(20)
                anchors.bottom: bottomBar.top
                anchors.bottomMargin: win.s(18)
                anchors.left: parent.left
                anchors.leftMargin: win.s(66)
                anchors.right: parent.right
                anchors.rightMargin: win.s(66)
                active: win.pickerStyle === "grid" && displayModel.count > 0
                sourceComponent: GridView {
                    id: gridView
                    anchors.fill: parent
                    clip: true
                    model: displayModel
                    currentIndex: win.currentIndex
                    cellWidth: Math.floor(width / gridViewLoader.gridCols)
                    cellHeight: Math.round(cellWidth * 0.60)
                    keyNavigationEnabled: false
                    cacheBuffer: win.s(600)

                    Connections {
                        target: win
                        function onCurrentIndexChanged() {
                            if (win.currentIndex >= 0) {
                                gridView.positionViewAtIndex(win.currentIndex, GridView.Contain);
                            }
                        }
                    }

                    delegate: Item {
                        id: grSlot
                        required property int index
                        required property string name
                        required property string stem
                        required property string path
                        required property string url
                        required property string posterUrl
                        required property bool isVideo
                        required property bool isFavorite

                        readonly property bool isSelected: index === win.currentIndex
                        readonly property bool isActiveDesktop: path === win.currentWallpaper

                        width: gridView.cellWidth
                        height: gridView.cellHeight
                        z: (grSlot.isSelected || grMa.containsMouse) ? 20 : 1

                        Item {
                            anchors.fill: parent
                            anchors.margins: win.s(9)
                            scale: grMa.containsMouse ? 1.03 : (grSlot.isSelected ? 1.015 : 1.0)
                            y: grMa.containsMouse ? win.s(-3) : 0
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutQuint } }
                            Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutQuint } }

                            Rectangle {
                                id: grMask
                                anchors.fill: parent
                                radius: win.s(5)
                                visible: false
                                layer.enabled: true
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: grMask.radius
                                color: win.colSurface
                            }

                            Item {
                                anchors.fill: parent
                                layer.enabled: true
                                layer.effect: MultiEffect {
                                    maskEnabled: true
                                    maskSource: grMask
                                }

                                Image {
                                    anchors.fill: parent
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize.width: Math.round(gridView.cellWidth)
                                    sourceSize.height: Math.round(gridView.cellHeight)
                                    source: grSlot.isVideo ? grSlot.posterUrl : grSlot.url
                                }

                                VideoOutput {
                                    id: grVideoOut
                                    anchors.fill: parent
                                    fillMode: VideoOutput.PreserveAspectCrop
                                    visible: grSlot.isVideo && win.playingIndex === grSlot.index && win.previewPlaying
                                }

                                Connections {
                                    target: win
                                    function onRequestPreviewToggle() {
                                        if (grSlot.isSelected && grSlot.isVideo) {
                                            win.toggleVideoPreview(grSlot.index, grSlot.url, grVideoOut);
                                        }
                                    }
                                }

                                // Bottom caption bar inside clipped mask
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: win.s(28)
                                    color: Qt.rgba(0.025, 0.03, 0.045, 0.84)

                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 1
                                        color: grSlot.isSelected ? win.tint(win.colAccent, 0.55) : win.tint(win.colAccent, 0.18)
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: win.s(8)
                                        anchors.rightMargin: win.s(8)
                                        spacing: win.s(5)

                                        Text {
                                            visible: grSlot.isVideo
                                            text: "󰕧"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(11)
                                            color: win.colAccent2
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: grSlot.stem
                                            elide: Text.ElideRight
                                            font.family: win.fontUi
                                            font.pixelSize: win.s(10)
                                            color: win.colText
                                        }
                                        Text {
                                            visible: grSlot.isFavorite
                                            text: "󰓎"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(11)
                                            color: win.colGold
                                        }
                                    }
                                }
                            }

                            // CyberArch Tactical Frame + Kiroshi Brackets
                            CyberCardFrame {
                                anchors.fill: parent
                                selected: grSlot.isSelected
                                hovered: grMa.containsMouse
                                activeDesktop: grSlot.isActiveDesktop
                                frameRadius: grMask.radius
                            }

                            MouseArea {
                                id: grMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.currentIndex = grSlot.index;
                                    win.applyWallpaperAt(grSlot.index);
                                }
                            }
                        }
                    }
                }
            }

            // ── Bottom CyberArch HUD Info & Status Bar ───────────────────────
            HudPanel {
                id: bottomBar
                anchors.bottom: parent.bottom
                anchors.bottomMargin: win.s(28) - Math.round((1.0 - win.reveal) * win.s(18))
                anchors.horizontalCenter: parent.horizontalCenter
                height: win.s(42)
                width: Math.min(win.width - win.s(76), bottomRow.implicitWidth + win.s(36))
                cut: win.s(10)
                borderColor: win.statusText !== ""
                    ? (win.statusIsError ? win.colError : win.colAccent)
                    : win.tint(win.colAccent, 0.42)
                z: 500
                Behavior on anchors.bottomMargin { NumberAnimation { duration: 220; easing.type: Easing.OutExpo } }

                MouseArea { anchors.fill: parent }

                RowLayout {
                    id: bottomRow
                    anchors.centerIn: parent
                    spacing: win.s(12)

                    // Live status toast
                    Row {
                        visible: win.statusText !== ""
                        spacing: win.s(6)
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: win.s(6); height: win.s(6); radius: win.s(1)
                            color: win.statusIsError ? win.colError : win.colAccent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: win.statusText
                            font.family: win.fontTitle
                            font.pixelSize: win.s(11)
                            font.bold: true
                            color: win.statusIsError ? win.colError : win.colAccent2
                        }
                    }

                    // Active item readout
                    Row {
                        visible: win.statusText === "" && displayModel.count > 0 && win.currentIndex >= 0
                        spacing: win.s(7)

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                if (win.currentIndex < 0 || win.currentIndex >= displayModel.count) return "";
                                return displayModel.get(win.currentIndex).isVideo ? "󰕧" : "󰋩";
                            }
                            font.family: win.fontIcon
                            font.pixelSize: win.s(12)
                            color: win.colAccent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                if (win.currentIndex < 0 || win.currentIndex >= displayModel.count) return "";
                                let it = displayModel.get(win.currentIndex);
                                return it.folder.toUpperCase() + " // " + it.name;
                            }
                            font.family: win.fontUi
                            font.pixelSize: win.s(11)
                            font.bold: true
                            color: win.colText
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: win.s(20)
                            width: idxLbl.implicitWidth + win.s(10)
                            radius: win.s(2)
                            color: win.tint(win.colAccent, 0.18)
                            border.width: 1
                            border.color: win.tint(win.colAccent, 0.50)
                            Text {
                                id: idxLbl
                                anchors.centerIn: parent
                                text: (win.currentIndex + 1) + "/" + displayModel.count
                                font.family: win.fontTitle
                                font.pixelSize: win.s(10)
                                font.bold: true
                                color: win.colAccent2
                            }
                        }
                    }

                    Rectangle { width: 1; height: win.s(18); color: win.tint(win.colAccent, 0.28) }

                    // Live Roll indicator pill when active
                    Rectangle {
                        visible: win.rollEnabled && win.statusText === ""
                        height: win.s(20)
                        implicitWidth: botRollRow.implicitWidth + win.s(12)
                        radius: win.s(2)
                        color: win.tint(win.colGold, 0.16)
                        border.width: 1
                        border.color: win.tint(win.colGold, 0.65)
                        Row {
                            id: botRollRow
                            anchors.centerIn: parent
                            spacing: win.s(5)
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰑐"
                                font.family: win.fontIcon
                                font.pixelSize: win.s(10)
                                color: win.colGold
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "ROLL " + win.formatIntervalShort(win.rollIntervalSec)
                                    + " · " + win.rollAnimation.toUpperCase()
                                    + (win.rollCountdownText !== "" ? (" · " + win.rollCountdownText) : "")
                                font.family: win.fontTitle
                                font.pixelSize: win.s(9)
                                font.bold: true
                                color: win.colGold
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                win.rollPanelOpen = !win.rollPanelOpen;
                                win.playTickSound();
                            }
                        }
                    }

                    // Compact CyberArch mouseless key hints
                    Text {
                        text: "←/→ Nav · Ctrl+←/→ Filtros · Shift+←/→ Carpetas · Space Fav · O Roll · Enter Aplicar · Tab Vista · Esc"
                        font.family: win.fontUi
                        font.pixelSize: win.s(10)
                        color: win.colMuted
                    }
                }
            }
        }
    }
}
