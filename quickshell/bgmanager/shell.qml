pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Widgets

ShellRoot {
    id: shellRoot

    readonly property string appDir: Quickshell.env("HOME") + "/.config/quickshell/bgmanager"
    readonly property string btopScript: Quickshell.env("HOME") + "/.config/hypr/scripts/toggle-btop.sh"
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

        WlrLayershell.namespace: "modal_bgmanager"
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

        // ── Dynamic CyberArch Palette (synced from shell_colors.lua) ─────────
        property color colAccent: "#ff2020"
        property color colAccent2: "#ff5555"
        property color colBar: "#1b0505"
        property string paletteName: "BLOODMOON"

        readonly property color colBg: "#07090d"
        readonly property color colSurface: "#0d1017"
        readonly property color colSurfaceHi: "#161b26"
        readonly property color colCyan: "#4dd2ff"
        readonly property color colGreen: "#39ff88"
        readonly property color colGold: "#f5c542"
        readonly property color colError: "#ff3355"
        readonly property color colText: "#eef2f7"
        readonly property color colMuted: "#8490a3"

        readonly property string fontTitle: "Quantico"
        readonly property string fontUi: "Tektur"
        readonly property string fontMono: "JetBrains Mono"
        readonly property string fontIcon: "Symbols Nerd Font"

        function tint(c, a) {
            return Qt.rgba(c.r, c.g, c.b, a);
        }

        readonly property real uiScale: Math.max(0.80, Math.min(1.12, (win.height > 0 ? win.height : 1080) / 1080.0))
        function s(v) { return Math.round(v * uiScale); }

        function fmtMem(mb) {
            if (mb >= 1024) return (mb / 1024.0).toFixed(2) + " GB";
            return Math.round(mb) + " MB";
        }

        // ── State ────────────────────────────────────────────────────────────
        property string activeTab: "tray"   // "tray" | "apps" | "procs"
        property string sortBy: "mem"       // "mem" | "cpu"
        property string searchQuery: ""
        property real reveal: 0.0
        property bool isClosing: false
        property bool audioArmed: false
        property string statusText: ""
        property bool statusIsError: false

        // Telemetry
        property real cpuPct: 0.0
        property real memUsedGb: 0.0
        property real memTotalGb: 0.0
        property real memPct: 0.0
        property var allApps: []
        property var allProcs: []

        // Inline Tray DBusMenu state
        property var menuItemRef: null
        property string menuTitle: ""
        property var menuStack: [] // stack of QsMenuHandle for nested submenus

        readonly property var trayList: {
            let src = SystemTray.items ? SystemTray.items.values : [];
            let q = win.searchQuery.trim().toLowerCase();
            let out = [];
            for (let i = 0; i < src.length; i++) {
                let it = src[i];
                if (!it) continue;
                let hay = ((it.title || "") + " " + (it.id || "") + " " + (it.tooltipTitle || "") + " " + (it.tooltipDescription || "")).toLowerCase();
                if (!q || hay.indexOf(q) !== -1) out.push(it);
            }
            return out;
        }

        readonly property var filteredApps: {
            let q = win.searchQuery.trim().toLowerCase();
            let out = [];
            for (let i = 0; i < win.allApps.length; i++) {
                let a = win.allApps[i];
                let hay = ((a.name || "") + " " + (a.winTitle || "") + " " + (a.key || "")).toLowerCase();
                if (!q || hay.indexOf(q) !== -1) out.push(a);
            }
            out.sort(function(a, b) {
                if (win.sortBy === "cpu") {
                    if (b.cpu !== a.cpu) return b.cpu - a.cpu;
                    return b.memMb - a.memMb;
                }
                if (b.memMb !== a.memMb) return b.memMb - a.memMb;
                return b.cpu - a.cpu;
            });
            return out;
        }

        readonly property var filteredProcs: {
            let q = win.searchQuery.trim().toLowerCase();
            let out = [];
            for (let i = 0; i < win.allProcs.length; i++) {
                let p = win.allProcs[i];
                let hay = ((p.comm || "") + " " + (p.args || "") + " " + String(p.pid)).toLowerCase();
                if (!q || hay.indexOf(q) !== -1) out.push(p);
            }
            out.sort(function(a, b) {
                if (win.sortBy === "cpu") {
                    if (b.cpu !== a.cpu) return b.cpu - a.cpu;
                    return b.memMb - a.memMb;
                }
                if (b.memMb !== a.memMb) return b.memMb - a.memMb;
                return b.cpu - a.cpu;
            });
            return out;
        }

        // ── Audio feedback ───────────────────────────────────────────────────
        Timer { id: soundCooldown; interval: 55 }
        Timer { id: armAudioTimer; interval: 180; onTriggered: win.audioArmed = true }

        function playTick() {
            if (!win.audioArmed || soundCooldown.running) return;
            soundCooldown.start();
            Quickshell.execDetached(["pw-play", "--volume=0.55", shellRoot.audioDir + "/drawer_hover.ogg"]);
        }

        function playConfirm() {
            if (!win.audioArmed) return;
            Quickshell.execDetached(["pw-play", "--volume=0.50", shellRoot.audioDir + "/kiroshi_on.ogg"]);
        }

        function showStatus(msg, isErr) {
            win.statusText = msg;
            win.statusIsError = !!isErr;
            statusClearTimer.restart();
        }

        Timer { id: statusClearTimer; interval: 2600; onTriggered: win.statusText = "" }

        function closeOverlay() {
            if (win.isClosing) return;
            win.isClosing = true;
            win.audioArmed = false;
            win.reveal = 0.0;
            quitTimer.start();
        }

        Timer { id: quitTimer; interval: 155; onTriggered: Qt.quit() }

        function openBtop() {
            playConfirm();
            Quickshell.execDetached(["bash", shellRoot.btopScript]);
            closeOverlay();
        }

        function openTrayMenu(item) {
            if (!item || !item.hasMenu || !item.menu) {
                showStatus("Esta app no expone menú contextual", true);
                return;
            }
            playTick();
            win.menuItemRef = item;
            win.menuTitle = (item.title || item.id || "MENÚ").toUpperCase();
            win.menuStack = [item.menu];
        }

        function closeTrayMenu() {
            win.menuStack = [];
            win.menuItemRef = null;
            win.menuTitle = "";
        }

        function focusWindow(addr, name) {
            if (!addr) return;
            playConfirm();
            Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + addr]);
            closeOverlay();
        }

        function sendSignalPids(pids, sig, label) {
            if (!pids || pids.length === 0) return;
            playConfirm();
            let args = ["kill", "-" + sig];
            for (let i = 0; i < pids.length; i++) args.push(String(pids[i]));
            Quickshell.execDetached(args);
            showStatus((sig === "KILL" ? "Forzado (SIGKILL): " : "Cerrando (SIGTERM): ") + label, sig === "KILL");
            quickRefreshTimer.restart();
        }

        function closeAppGroup(app) {
            if (app.hasWindow && app.winAddr) {
                playConfirm();
                Quickshell.execDetached(["hyprctl", "dispatch", "closewindow", "address:" + app.winAddr]);
                showStatus("Cerrando ventana: " + app.name, false);
                quickRefreshTimer.restart();
            } else {
                sendSignalPids(app.pids, "TERM", app.name);
            }
        }

        // ── Native DBusMenu Opener for selected Tray item ────────────────────
        QsMenuOpener {
            id: trayMenuOpener
            menu: win.menuStack.length > 0 ? win.menuStack[win.menuStack.length - 1] : null
        }

        // ── Background state poller (fast ~15ms python snapshot) ─────────────
        Process {
            id: stateProc
            command: ["python3", shellRoot.appDir + "/state.py"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        let d = JSON.parse(this.text);
                        if (d.accent) win.colAccent = d.accent;
                        if (d.accent2) win.colAccent2 = d.accent2;
                        if (d.bar) win.colBar = d.bar;
                        if (d.palette) win.paletteName = d.palette;
                        if (typeof d.cpuPct === "number") win.cpuPct = d.cpuPct;
                        if (d.mem) {
                            win.memUsedGb = d.mem.usedGb || 0;
                            win.memTotalGb = d.mem.totalGb || 0;
                            win.memPct = d.mem.pct || 0;
                        }
                        win.allApps = d.apps || [];
                        win.allProcs = d.procs || [];
                    } catch (e) {
                        // ignore transient JSON parse issues
                    }
                }
            }
        }

        function triggerRefresh() {
            if (!stateProc.running) stateProc.running = true;
        }

        Timer {
            id: pollTimer
            interval: 2500
            repeat: true
            running: true
            onTriggered: win.triggerRefresh()
        }

        Timer {
            id: quickRefreshTimer
            interval: 450
            repeat: false
            onTriggered: win.triggerRefresh()
        }

        Component.onCompleted: {
            reveal = 1.0;
            triggerRefresh();
            armAudioTimer.start();
            // If tray has 0 items after initial sync, user can still switch tabs freely
        }

        // ── Reusable CyberArch Chamfered HUD Panel (paints once on resize/theme) ─
        component HudPanel : Item {
            id: hudRoot
            property real cut: win.s(11)
            property color accentColor: win.colAccent
            property color barColor: win.colBar
            property color borderColor: win.tint(accentColor, 0.46)
            property real bgAlpha: 0.92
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
                    let w = width, h = height;
                    if (w <= 2 || h <= 2) return;
                    ctx.clearRect(0, 0, w, h);

                    let c1 = Math.min(hudRoot.cut, h * 0.38);
                    let c2 = Math.max(4, Math.round(c1 * 0.55));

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

                    let grad = ctx.createLinearGradient(0, 0, 0, h);
                    grad.addColorStop(0.0, Qt.rgba(
                        0.03 + hudRoot.barColor.r * 0.34,
                        0.035 + hudRoot.barColor.g * 0.34,
                        0.05 + hudRoot.barColor.b * 0.34,
                        hudRoot.bgAlpha
                    ));
                    grad.addColorStop(1.0, Qt.rgba(0.025, 0.03, 0.048, Math.min(0.97, hudRoot.bgAlpha + 0.04)));

                    traceChamfer(0.5);
                    ctx.fillStyle = grad;
                    ctx.fill();

                    ctx.lineWidth = 1.2;
                    ctx.strokeStyle = hudRoot.borderColor;
                    ctx.stroke();

                    // Top subtle specular hairline
                    ctx.beginPath();
                    ctx.moveTo(c1 + 4, 1.5);
                    ctx.lineTo(w - c2 - 4, 1.5);
                    ctx.lineWidth = 1.0;
                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.09);
                    ctx.stroke();

                    // Tactical accent corner bevels
                    ctx.beginPath();
                    ctx.moveTo(0.8, c1 + 10);
                    ctx.lineTo(0.8, c1);
                    ctx.lineTo(c1, 0.8);
                    ctx.lineTo(c1 + 18, 0.8);
                    ctx.lineWidth = 1.8;
                    ctx.strokeStyle = Qt.rgba(hudRoot.accentColor.r, hudRoot.accentColor.g, hudRoot.accentColor.b, 0.90);
                    ctx.stroke();

                    ctx.beginPath();
                    ctx.moveTo(w - 0.8, h - c1 - 10);
                    ctx.lineTo(w - 0.8, h - c1);
                    ctx.lineTo(w - c1, h - 0.8);
                    ctx.lineTo(w - c1 - 18, h - 0.8);
                    ctx.stroke();

                    if (hudRoot.showEndTicks && h >= 40) {
                        let tickH = Math.min(64, Math.round(h * 0.14));
                        let ty = Math.round((h - tickH) / 2);
                        ctx.fillStyle = Qt.rgba(hudRoot.accentColor.r, hudRoot.accentColor.g, hudRoot.accentColor.b, 0.72);
                        ctx.fillRect(1, ty, 2, tickH);
                        ctx.fillRect(w - 3, ty, 2, tickH);
                    }
                }
            }
        }

        // ── Reusable CyberArch Action Button ─────────────────────────────────
        component CyberBtn : Rectangle {
            id: btnRoot
            property string label: ""
            property string iconText: ""
            property color tintCol: win.colAccent
            property bool active: false
            property bool compact: false
            signal clicked()

            implicitHeight: compact ? win.s(26) : win.s(30)
            implicitWidth: btnRow.implicitWidth + win.s(compact ? 16 : 20)
            radius: win.s(4)
            color: btnArea.pressed
                ? win.tint(tintCol, 0.34)
                : (active ? win.tint(tintCol, 0.24) : (btnArea.containsMouse ? win.tint(tintCol, 0.18) : win.tint(win.colSurfaceHi, 0.75)))
            border.width: 1
            border.color: (active || btnArea.containsMouse) ? win.tint(tintCol, 0.88) : win.tint(tintCol, 0.28)
            Behavior on color { ColorAnimation { duration: 120 } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            Row {
                id: btnRow
                anchors.centerIn: parent
                spacing: win.s(6)
                Text {
                    visible: btnRoot.iconText !== ""
                    text: btnRoot.iconText
                    font.family: win.fontIcon
                    font.pixelSize: win.s(btnRoot.compact ? 12 : 13)
                    color: (btnRoot.active || btnArea.containsMouse) ? btnRoot.tintCol : win.colText
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    visible: btnRoot.label !== ""
                    text: btnRoot.label
                    font.family: win.fontTitle
                    font.pixelSize: win.s(btnRoot.compact ? 10 : 11)
                    font.bold: btnRoot.active
                    color: (btnRoot.active || btnArea.containsMouse) ? win.colText : win.tint(win.colText, 0.84)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: btnArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: btnRoot.clicked()
            }
        }

        // ── Dimmed Click-Away Backdrop ───────────────────────────────────────
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.015, 0.02, 0.032, 0.56 * win.reveal)
            Behavior on color { ColorAnimation { duration: 150 } }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    if (win.menuStack.length > 0) win.closeTrayMenu();
                    else win.closeOverlay();
                }
            }
        }

        // ── Keyboard Controller ──────────────────────────────────────────────
        Item {
            id: keyHandler
            anchors.fill: parent
            focus: true
            Keys.onPressed: (ev) => {
                if (ev.key === Qt.Key_Escape) {
                    if (win.menuStack.length > 1) {
                        win.menuStack = win.menuStack.slice(0, win.menuStack.length - 1);
                    } else if (win.menuStack.length === 1) {
                        win.closeTrayMenu();
                    } else if (searchInput.activeFocus) {
                        searchInput.focus = false;
                        keyHandler.focus = true;
                    } else if (win.searchQuery !== "") {
                        win.searchQuery = "";
                    } else {
                        win.closeOverlay();
                    }
                    ev.accepted = true;
                    return;
                }
                if (searchInput.activeFocus) return;

                if (ev.key === Qt.Key_1) { win.activeTab = "tray"; win.closeTrayMenu(); win.playTick(); ev.accepted = true; }
                else if (ev.key === Qt.Key_2) { win.activeTab = "apps"; win.closeTrayMenu(); win.playTick(); ev.accepted = true; }
                else if (ev.key === Qt.Key_3) { win.activeTab = "procs"; win.closeTrayMenu(); win.playTick(); ev.accepted = true; }
                else if (ev.key === Qt.Key_Tab) {
                    let order = ["tray", "apps", "procs"];
                    let next = (order.indexOf(win.activeTab) + 1) % order.length;
                    win.activeTab = order[next];
                    win.closeTrayMenu();
                    win.playTick();
                    ev.accepted = true;
                }
                else if (ev.key === Qt.Key_Slash) { searchInput.forceActiveFocus(); ev.accepted = true; }
                else if (ev.key === Qt.Key_B) { win.openBtop(); ev.accepted = true; }
                else if (ev.key === Qt.Key_R) { win.triggerRefresh(); win.showStatus("Actualizado", false); ev.accepted = true; }
            }
        }

        // ── Main Centered CyberArch HUD Container ────────────────────────────
        Item {
            id: shellBox
            width: Math.min(win.width - win.s(80), win.s(920))
            height: Math.min(win.height - win.s(90), win.s(660))
            anchors.centerIn: parent
            opacity: win.reveal
            scale: 0.96 + 0.04 * win.reveal
            Behavior on opacity { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 185; easing.type: Easing.OutCubic } }

            // Block backdrop click from firing inside panel
            MouseArea { anchors.fill: parent }

            HudPanel {
                anchors.fill: parent
                cut: win.s(13)
                bgAlpha: 0.93
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: win.s(18)
                spacing: win.s(12)

                // ── HEADER BAR ───────────────────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: win.s(12)

                    // Left title block
                    Row {
                        spacing: win.s(10)
                        Rectangle {
                            width: win.s(4); height: win.s(30); radius: 1
                            color: win.colAccent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Column {
                            spacing: win.s(1)
                            Text {
                                text: "CYBERDECK // BACKGROUND MANAGER"
                                font.family: win.fontTitle
                                font.pixelSize: win.s(15)
                                font.bold: true
                                color: win.colText
                            }
                            Row {
                                spacing: win.s(8)
                                Text {
                                    text: "PALETTE: " + win.paletteName
                                    font.family: win.fontMono
                                    font.pixelSize: win.s(10)
                                    color: win.colAccent2
                                }
                                Text {
                                    text: "•"
                                    font.pixelSize: win.s(10)
                                    color: win.colMuted
                                }
                                Text {
                                    text: win.trayList.length + " BANDEJA  ·  " + win.allApps.length + " APPS  ·  " + win.allProcs.length + " PROCS"
                                    font.family: win.fontMono
                                    font.pixelSize: win.s(10)
                                    color: win.colMuted
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Mini CPU & RAM telemetry pills
                    Row {
                        spacing: win.s(8)

                        // CPU Pill
                        Rectangle {
                            width: win.s(118); height: win.s(30); radius: win.s(4)
                            color: win.tint(win.colSurfaceHi, 0.85)
                            border.width: 1
                            border.color: win.tint(win.colAccent, 0.25)
                            Column {
                                anchors.fill: parent
                                anchors.margins: win.s(5)
                                spacing: win.s(3)
                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: "CPU"
                                        font.family: win.fontMono; font.pixelSize: win.s(9); font.bold: true
                                        color: win.colMuted
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(win.cpuPct) + "%"
                                        font.family: win.fontMono; font.pixelSize: win.s(10); font.bold: true
                                        color: win.cpuPct > 80 ? win.colError : win.colText
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: win.s(3); radius: 1
                                    color: win.tint(win.colText, 0.10)
                                    Rectangle {
                                        width: Math.max(2, parent.width * Math.min(1, win.cpuPct / 100.0))
                                        height: parent.height; radius: 1
                                        color: win.cpuPct > 80 ? win.colError : win.colAccent
                                        Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }
                        }

                        // RAM Pill
                        Rectangle {
                            width: win.s(140); height: win.s(30); radius: win.s(4)
                            color: win.tint(win.colSurfaceHi, 0.85)
                            border.width: 1
                            border.color: win.tint(win.colAccent, 0.25)
                            Column {
                                anchors.fill: parent
                                anchors.margins: win.s(5)
                                spacing: win.s(3)
                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: "RAM"
                                        font.family: win.fontMono; font.pixelSize: win.s(9); font.bold: true
                                        color: win.colMuted
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: win.memUsedGb.toFixed(1) + "/" + win.memTotalGb.toFixed(0) + "G"
                                        font.family: win.fontMono; font.pixelSize: win.s(10); font.bold: true
                                        color: win.memPct > 85 ? win.colError : win.colText
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: win.s(3); radius: 1
                                    color: win.tint(win.colText, 0.10)
                                    Rectangle {
                                        width: Math.max(2, parent.width * Math.min(1, win.memPct / 100.0))
                                        height: parent.height; radius: 1
                                        color: win.memPct > 85 ? win.colError : win.colAccent2
                                        Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }
                        }
                    }

                    // Launch BTOP button
                    CyberBtn {
                        iconText: "󰍛"
                        label: "BTOP"
                        tintCol: win.colAccent
                        active: true
                        onClicked: win.openBtop()
                    }

                    // Close button
                    CyberBtn {
                        iconText: "✕"
                        tintCol: win.colMuted
                        onClicked: win.closeOverlay()
                    }
                }

                // Hairline divider
                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: win.tint(win.colAccent, 0.22)
                }

                // ── TABS + SORT + SEARCH BAR ─────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: win.s(8)

                    CyberBtn {
                        iconText: "󰀻"
                        label: "BANDEJA (" + (SystemTray.items ? SystemTray.items.values.length : 0) + ")"
                        active: win.activeTab === "tray"
                        onClicked: { win.activeTab = "tray"; win.closeTrayMenu(); win.playTick(); }
                    }
                    CyberBtn {
                        iconText: "󰖯"
                        label: "APPS (" + win.allApps.length + ")"
                        active: win.activeTab === "apps"
                        onClicked: { win.activeTab = "apps"; win.closeTrayMenu(); win.playTick(); }
                    }
                    CyberBtn {
                        iconText: "󰒓"
                        label: "PROCESOS (" + win.allProcs.length + ")"
                        active: win.activeTab === "procs"
                        onClicked: { win.activeTab = "procs"; win.closeTrayMenu(); win.playTick(); }
                    }

                    Item { Layout.fillWidth: true }

                    // Sort toggle for Apps / Procs
                    CyberBtn {
                        visible: win.activeTab !== "tray"
                        iconText: "󰒺"
                        label: win.sortBy === "mem" ? "ORDEN: RAM" : "ORDEN: CPU"
                        compact: true
                        tintCol: win.colAccent2
                        onClicked: {
                            win.sortBy = win.sortBy === "mem" ? "cpu" : "mem";
                            win.playTick();
                        }
                    }

                    // Search box
                    Rectangle {
                        Layout.preferredWidth: win.s(220)
                        height: win.s(30)
                        radius: win.s(4)
                        color: win.tint(win.colSurface, 0.92)
                        border.width: 1
                        border.color: searchInput.activeFocus ? win.colAccent : win.tint(win.colAccent, 0.28)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: win.s(9)
                            anchors.rightMargin: win.s(7)
                            spacing: win.s(6)

                            Text {
                                text: ""
                                font.family: win.fontIcon
                                font.pixelSize: win.s(11)
                                color: searchInput.activeFocus ? win.colAccent : win.colMuted
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                text: win.searchQuery
                                color: win.colText
                                font.family: win.fontUi
                                font.pixelSize: win.s(12)
                                selectionColor: win.tint(win.colAccent, 0.45)
                                clip: true
                                onTextChanged: win.searchQuery = text

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text === ""
                                    text: "Filtrar ( / )..."
                                    font.family: win.fontUi
                                    font.pixelSize: win.s(11)
                                    color: win.colMuted
                                }
                            }

                            Text {
                                visible: win.searchQuery !== ""
                                text: "✕"
                                font.pixelSize: win.s(11)
                                color: win.colMuted
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { win.searchQuery = ""; searchInput.text = ""; }
                                }
                            }
                        }
                    }
                }

                // ── MAIN CONTENT AREA (LIST + OPTIONAL INLINE TRAY MENU) ─────
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: win.s(12)

                    // Left/Main scrollable container
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // ── TAB 1: SYSTEM TRAY ───────────────────────────────
                        ListView {
                            id: trayView
                            anchors.fill: parent
                            visible: win.activeTab === "tray"
                            clip: true
                            spacing: win.s(7)
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.trayList

                            delegate: Rectangle {
                                id: trayCard
                                required property var modelData
                                required property int index

                                width: trayView.width - win.s(4)
                                height: win.s(58)
                                radius: win.s(5)
                                readonly property bool isMenuOpen: win.menuItemRef === modelData
                                color: isMenuOpen
                                    ? win.tint(win.colAccent, 0.16)
                                    : (trayHover.containsMouse ? win.tint(win.colSurfaceHi, 0.94) : win.tint(win.colSurface, 0.84))
                                border.width: 1
                                border.color: isMenuOpen
                                    ? win.colAccent
                                    : (trayHover.containsMouse ? win.tint(win.colAccent, 0.60) : win.tint(win.colAccent, 0.20))
                                Behavior on color { ColorAnimation { duration: 110 } }
                                Behavior on border.color { ColorAnimation { duration: 110 } }

                                MouseArea {
                                    id: trayHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            win.openTrayMenu(trayCard.modelData);
                                        } else {
                                            if (trayCard.modelData.onlyMenu) {
                                                win.openTrayMenu(trayCard.modelData);
                                            } else {
                                                win.playConfirm();
                                                trayCard.modelData.activate();
                                                win.showStatus("Activado: " + (trayCard.modelData.title || trayCard.modelData.id), false);
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: win.s(12)
                                    anchors.rightMargin: win.s(12)
                                    spacing: win.s(12)

                                    // Icon badge
                                    Rectangle {
                                        Layout.preferredWidth: win.s(38)
                                        Layout.preferredHeight: win.s(38)
                                        radius: win.s(5)
                                        color: win.tint(win.colBg, 0.78)
                                        border.width: 1
                                        border.color: win.tint(win.colAccent, 0.28)

                                        IconImage {
                                            anchors.centerIn: parent
                                            implicitSize: win.s(24)
                                            source: trayCard.modelData.icon || ""
                                            visible: status === Image.Ready || source !== ""
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !(trayCard.modelData.icon && trayCard.modelData.icon !== "")
                                            text: "󰀻"
                                            font.family: win.fontIcon
                                            font.pixelSize: win.s(18)
                                            color: win.colAccent2
                                        }
                                    }

                                    // Name & subtitle
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: win.s(2)
                                        RowLayout {
                                            spacing: win.s(8)
                                            Text {
                                                text: trayCard.modelData.title || trayCard.modelData.id || "App"
                                                font.family: win.fontTitle
                                                font.pixelSize: win.s(13)
                                                font.bold: true
                                                color: win.colText
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: win.s(340)
                                            }
                                            Rectangle {
                                                width: statusLbl.implicitWidth + win.s(10)
                                                height: win.s(16)
                                                radius: win.s(3)
                                                readonly property bool attn: trayCard.modelData.status === Status.NeedsAttention
                                                color: win.tint(attn ? win.colGold : win.colGreen, 0.16)
                                                border.width: 1
                                                border.color: win.tint(attn ? win.colGold : win.colGreen, 0.55)
                                                Text {
                                                    id: statusLbl
                                                    anchors.centerIn: parent
                                                    text: parent.attn ? "ATENCIÓN" : "ACTIVA"
                                                    font.family: win.fontMono
                                                    font.pixelSize: win.s(8)
                                                    font.bold: true
                                                    color: parent.attn ? win.colGold : win.colGreen
                                                }
                                            }
                                        }
                                        Text {
                                            text: trayCard.modelData.tooltipDescription || trayCard.modelData.tooltipTitle || trayCard.modelData.id || ""
                                            font.family: win.fontMono
                                            font.pixelSize: win.s(10)
                                            color: win.colMuted
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // Quick buttons
                                    Row {
                                        spacing: win.s(6)
                                        CyberBtn {
                                            visible: !trayCard.modelData.onlyMenu
                                            compact: true
                                            iconText: "󰏌"
                                            label: "ABRIR"
                                            tintCol: win.colCyan
                                            onClicked: {
                                                win.playConfirm();
                                                trayCard.modelData.activate();
                                                win.showStatus("Activado: " + (trayCard.modelData.title || trayCard.modelData.id), false);
                                            }
                                        }
                                        CyberBtn {
                                            visible: trayCard.modelData.hasMenu
                                            compact: true
                                            iconText: "󰍜"
                                            label: "MENÚ"
                                            tintCol: win.colAccent
                                            active: trayCard.isMenuOpen
                                            onClicked: {
                                                if (trayCard.isMenuOpen) win.closeTrayMenu();
                                                else win.openTrayMenu(trayCard.modelData);
                                            }
                                        }
                                    }
                                }
                            }

                            // Empty state
                            Column {
                                anchors.centerIn: parent
                                visible: trayView.count === 0
                                spacing: win.s(6)
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "󰀻"
                                    font.family: win.fontIcon
                                    font.pixelSize: win.s(30)
                                    color: win.tint(win.colAccent, 0.55)
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "SIN APLICACIONES EN LA BANDEJA"
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(12)
                                    color: win.colMuted
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Usa la pestaña APPS para ver ventanas y procesos en segundo plano"
                                    font.family: win.fontUi
                                    font.pixelSize: win.s(11)
                                    color: win.tint(win.colMuted, 0.72)
                                }
                            }
                        }

                        // ── TAB 2: GROUPED APPS (WINDOWS + BACKGROUND) ───────
                        ListView {
                            id: appsView
                            anchors.fill: parent
                            visible: win.activeTab === "apps"
                            clip: true
                            spacing: win.s(6)
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.filteredApps

                            delegate: Rectangle {
                                id: appCard
                                required property var modelData
                                required property int index

                                width: appsView.width - win.s(4)
                                height: win.s(56)
                                radius: win.s(5)
                                color: appHover.containsMouse ? win.tint(win.colSurfaceHi, 0.94) : win.tint(win.colSurface, 0.84)
                                border.width: 1
                                border.color: appHover.containsMouse ? win.tint(win.colAccent, 0.62) : win.tint(win.colAccent, 0.18)
                                Behavior on color { ColorAnimation { duration: 110 } }

                                MouseArea {
                                    id: appHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onDoubleClicked: {
                                        if (appCard.modelData.hasWindow && appCard.modelData.winAddr)
                                            win.focusWindow(appCard.modelData.winAddr, appCard.modelData.name);
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: win.s(12)
                                    anchors.rightMargin: win.s(12)
                                    spacing: win.s(10)

                                    // State indicator stripe
                                    Rectangle {
                                        Layout.preferredWidth: win.s(3)
                                        Layout.preferredHeight: win.s(32)
                                        radius: 1
                                        color: appCard.modelData.state === "active"
                                            ? win.colGreen
                                            : (appCard.modelData.state === "hidden" ? win.colGold : win.colAccent2)
                                    }

                                    // App Name + Badges
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: win.s(2)
                                        RowLayout {
                                            spacing: win.s(7)
                                            Text {
                                                text: appCard.modelData.name
                                                font.family: win.fontTitle
                                                font.pixelSize: win.s(13)
                                                font.bold: true
                                                color: win.colText
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                width: stLbl.implicitWidth + win.s(10)
                                                height: win.s(16)
                                                radius: win.s(3)
                                                readonly property color stCol: appCard.modelData.state === "active"
                                                    ? win.colGreen
                                                    : (appCard.modelData.state === "hidden" ? win.colGold : win.colCyan)
                                                color: win.tint(stCol, 0.14)
                                                border.width: 1
                                                border.color: win.tint(stCol, 0.45)
                                                Text {
                                                    id: stLbl
                                                    anchors.centerIn: parent
                                                    text: appCard.modelData.state === "active"
                                                        ? ("WS " + (appCard.modelData.workspace || "ACTIVA"))
                                                        : (appCard.modelData.state === "hidden" ? "OCULTA" : "2º PLANO")
                                                    font.family: win.fontMono
                                                    font.pixelSize: win.s(8)
                                                    font.bold: true
                                                    color: parent.stCol
                                                }
                                            }
                                            Text {
                                                visible: appCard.modelData.procCount > 1
                                                text: "×" + appCard.modelData.procCount
                                                font.family: win.fontMono
                                                font.pixelSize: win.s(10)
                                                color: win.colMuted
                                            }
                                        }
                                        Text {
                                            text: appCard.modelData.winTitle !== ""
                                                ? appCard.modelData.winTitle
                                                : ("PID " + appCard.modelData.mainPid + " · " + appCard.modelData.procCount + " proceso(s)")
                                            font.family: win.fontMono
                                            font.pixelSize: win.s(10)
                                            color: win.colMuted
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // CPU + RAM metrics
                                    Column {
                                        Layout.preferredWidth: win.s(132)
                                        spacing: win.s(3)
                                        RowLayout {
                                            width: parent.width
                                            Text {
                                                text: appCard.modelData.cpu.toFixed(1) + "% CPU"
                                                font.family: win.fontMono
                                                font.pixelSize: win.s(10)
                                                color: appCard.modelData.cpu > 25 ? win.colError : win.colMuted
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: win.fmtMem(appCard.modelData.memMb)
                                                font.family: win.fontMono
                                                font.pixelSize: win.s(10)
                                                font.bold: true
                                                color: win.colText
                                            }
                                        }
                                        Rectangle {
                                            width: parent.width
                                            height: win.s(3)
                                            radius: 1
                                            color: win.tint(win.colText, 0.10)
                                            Rectangle {
                                                readonly property real ratio: win.memTotalGb > 0
                                                    ? Math.min(1.0, (appCard.modelData.memMb / 1024.0) / win.memTotalGb * 3.0)
                                                    : 0.1
                                                width: Math.max(3, parent.width * ratio)
                                                height: parent.height
                                                radius: 1
                                                color: appCard.modelData.cpu > 25 ? win.colError : win.colAccent
                                            }
                                        }
                                    }

                                    // Action buttons
                                    Row {
                                        spacing: win.s(5)
                                        CyberBtn {
                                            visible: appCard.modelData.hasWindow && appCard.modelData.winAddr !== ""
                                            compact: true
                                            iconText: "󰖲"
                                            label: "IR"
                                            tintCol: win.colCyan
                                            onClicked: win.focusWindow(appCard.modelData.winAddr, appCard.modelData.name)
                                        }
                                        CyberBtn {
                                            compact: true
                                            iconText: "󰅖"
                                            label: "CERRAR"
                                            tintCol: win.colGold
                                            onClicked: win.closeAppGroup(appCard.modelData)
                                        }
                                        CyberBtn {
                                            compact: true
                                            iconText: "󰯈"
                                            tintCol: win.colError
                                            onClicked: win.sendSignalPids(appCard.modelData.pids, "KILL", appCard.modelData.name)
                                        }
                                    }
                                }
                            }
                        }

                        // ── TAB 3: INDIVIDUAL USER PROCESSES ─────────────────
                        ListView {
                            id: procsView
                            anchors.fill: parent
                            visible: win.activeTab === "procs"
                            clip: true
                            spacing: win.s(4)
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.filteredProcs

                            delegate: Rectangle {
                                id: procCard
                                required property var modelData
                                required property int index

                                width: procsView.width - win.s(4)
                                height: win.s(42)
                                radius: win.s(4)
                                color: procHover.containsMouse ? win.tint(win.colSurfaceHi, 0.94) : win.tint(win.colSurface, 0.80)
                                border.width: 1
                                border.color: procHover.containsMouse ? win.tint(win.colAccent, 0.55) : win.tint(win.colAccent, 0.14)

                                MouseArea { id: procHover; anchors.fill: parent; hoverEnabled: true }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: win.s(10)
                                    anchors.rightMargin: win.s(10)
                                    spacing: win.s(10)

                                    Text {
                                        Layout.preferredWidth: win.s(56)
                                        text: String(procCard.modelData.pid)
                                        font.family: win.fontMono
                                        font.pixelSize: win.s(10)
                                        color: win.colAccent2
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: procCard.modelData.comm
                                            font.family: win.fontTitle
                                            font.pixelSize: win.s(11)
                                            font.bold: true
                                            color: win.colText
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: procCard.modelData.args
                                            font.family: win.fontMono
                                            font.pixelSize: win.s(9)
                                            color: win.colMuted
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Text {
                                        Layout.preferredWidth: win.s(58)
                                        horizontalAlignment: Text.AlignRight
                                        text: procCard.modelData.cpu.toFixed(1) + "%"
                                        font.family: win.fontMono
                                        font.pixelSize: win.s(10)
                                        color: procCard.modelData.cpu > 25 ? win.colError : win.colMuted
                                    }

                                    Text {
                                        Layout.preferredWidth: win.s(74)
                                        horizontalAlignment: Text.AlignRight
                                        text: win.fmtMem(procCard.modelData.memMb)
                                        font.family: win.fontMono
                                        font.pixelSize: win.s(10)
                                        font.bold: true
                                        color: win.colText
                                    }

                                    Row {
                                        spacing: win.s(4)
                                        CyberBtn {
                                            compact: true
                                            label: "TERM"
                                            tintCol: win.colGold
                                            onClicked: win.sendSignalPids([procCard.modelData.pid], "TERM", procCard.modelData.comm)
                                        }
                                        CyberBtn {
                                            compact: true
                                            label: "KILL"
                                            tintCol: win.colError
                                            onClicked: win.sendSignalPids([procCard.modelData.pid], "KILL", procCard.modelData.comm)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── INLINE CYBERARCH TRAY SUBMENU DRAWER ─────────────────
                    Rectangle {
                        id: trayMenuDrawer
                        visible: win.activeTab === "tray" && win.menuStack.length > 0
                        Layout.preferredWidth: win.s(280)
                        Layout.fillHeight: true
                        radius: win.s(5)
                        color: win.tint(win.colBg, 0.90)
                        border.width: 1
                        border.color: win.tint(win.colAccent, 0.55)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: win.s(10)
                            spacing: win.s(8)

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: win.s(6)
                                CyberBtn {
                                    visible: win.menuStack.length > 1
                                    compact: true
                                    iconText: "󰁍"
                                    tintCol: win.colAccent2
                                    onClicked: {
                                        win.menuStack = win.menuStack.slice(0, win.menuStack.length - 1);
                                        win.playTick();
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "// " + win.menuTitle
                                    font.family: win.fontTitle
                                    font.pixelSize: win.s(11)
                                    font.bold: true
                                    color: win.colAccent2
                                    elide: Text.ElideRight
                                }
                                CyberBtn {
                                    compact: true
                                    iconText: "✕"
                                    tintCol: win.colMuted
                                    onClicked: win.closeTrayMenu()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 1
                                color: win.tint(win.colAccent, 0.28)
                            }

                            ListView {
                                id: menuList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: win.s(3)
                                model: trayMenuOpener.children

                                delegate: Item {
                                    id: menuEntryItem
                                    required property var modelData
                                    width: menuList.width
                                    height: modelData.isSeparator ? win.s(9) : win.s(30)

                                    Rectangle {
                                        visible: menuEntryItem.modelData.isSeparator
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width
                                        height: 1
                                        color: win.tint(win.colAccent, 0.22)
                                    }

                                    Rectangle {
                                        visible: !menuEntryItem.modelData.isSeparator
                                        anchors.fill: parent
                                        radius: win.s(4)
                                        color: menuMa.containsMouse && menuEntryItem.modelData.enabled
                                            ? win.tint(win.colAccent, 0.22)
                                            : "transparent"
                                        border.width: menuMa.containsMouse && menuEntryItem.modelData.enabled ? 1 : 0
                                        border.color: win.tint(win.colAccent, 0.65)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: win.s(8)
                                            anchors.rightMargin: win.s(8)
                                            spacing: win.s(7)

                                            Text {
                                                visible: menuEntryItem.modelData.buttonType !== QsMenuButtonType.None
                                                text: menuEntryItem.modelData.checkState === Qt.Checked ? "󰄬" : "󰄱"
                                                font.family: win.fontIcon
                                                font.pixelSize: win.s(12)
                                                color: menuEntryItem.modelData.checkState === Qt.Checked ? win.colAccent : win.colMuted
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: (menuEntryItem.modelData.text || "").replace(/&/g, "")
                                                font.family: win.fontUi
                                                font.pixelSize: win.s(11)
                                                color: menuEntryItem.modelData.enabled ? win.colText : win.tint(win.colMuted, 0.55)
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                visible: menuEntryItem.modelData.hasChildren
                                                text: "▸"
                                                font.pixelSize: win.s(11)
                                                color: win.colAccent2
                                            }
                                        }

                                        MouseArea {
                                            id: menuMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: menuEntryItem.modelData.enabled
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (menuEntryItem.modelData.hasChildren) {
                                                    let nextStack = win.menuStack.slice();
                                                    nextStack.push(menuEntryItem.modelData);
                                                    win.menuStack = nextStack;
                                                    win.playTick();
                                                } else {
                                                    win.playConfirm();
                                                    menuEntryItem.modelData.triggered();
                                                    win.showStatus("Acción: " + (menuEntryItem.modelData.text || "").replace(/&/g, ""), false);
                                                    win.closeTrayMenu();
                                                    quickRefreshTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── FOOTER STATUS & SHORTCUTS BAR ────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: win.s(10)

                    Text {
                        visible: win.statusText !== ""
                        text: "▸ " + win.statusText
                        font.family: win.fontMono
                        font.pixelSize: win.s(10)
                        font.bold: true
                        color: win.statusIsError ? win.colError : win.colGreen
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: "[1/2/3] PESTAÑAS   [TAB] CAMBIAR   [/] BUSCAR   [B] BTOP   [R] ACTUALIZAR   [ESC] CERRAR"
                        font.family: win.fontMono
                        font.pixelSize: win.s(9)
                        color: win.colMuted
                    }
                }
            }
        }
    }
}
