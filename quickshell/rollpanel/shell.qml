pragma ComponentBehavior: Bound

// ─────────────────────────────────────────────────────────────────────────────
// CyberArch // ROLL PANEL
// Panel compacto solo para el cambio aleatorio de favoritos (SUPER + ALT + O).
// Usa ~/.config/quickshell/wallpicker/roll.py como backend.
// Se queda abierto mientras pruebas animaciones; Esc lo cierra.
// ─────────────────────────────────────────────────────────────────────────────

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string rollPy: home + "/.config/quickshell/wallpicker/roll.py"
    readonly property string colorsLua: home + "/.config/cyberarch/shell_colors.lua"
    readonly property string audioDir: home + "/Projects/CyberArch-Shell/assets/audio"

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

        WlrLayershell.namespace: "modal_rollpanel"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        anchors {
            bottom: true
        }
        margins {
            bottom: 46
        }

        implicitWidth: 660
        implicitHeight: card.implicitHeight

        // ── Paleta CyberArch (se sincroniza desde shell_colors.lua) ──────────
        property color colAccent: "#ff2020"
        property color colAccent2: "#ff5555"
        property color colBar: "#1b0505"
        readonly property color colBg: "#07090d"
        readonly property color colGold: "#f5c542"
        readonly property color colError: "#ff3355"
        readonly property color colText: "#eef2f7"
        readonly property color colMuted: "#8490a3"
        readonly property string fontTitle: "Quantico"
        readonly property string fontUi: "Tektur"
        readonly property string fontIcon: "Symbols Nerd Font"

        function tint(c, a) {
            return Qt.rgba(c.r, c.g, c.b, a);
        }

        // ── Estado del roll ──────────────────────────────────────────────────
        property bool rollEnabled: false
        property bool rollRunning: false
        property int intervalSec: 900
        property string animation: "glitch"
        property string mediaMode: "all"
        property int favAll: 0
        property int favImg: 0
        property int pool: 0
        property double nextEpoch: 0
        property string lastApplied: ""
        property double nowSec: Date.now() / 1000.0

        property string statusText: "LISTO // ELIGE UNA ANIMACIÓN PARA PROBARLA"
        property bool statusErr: false
        property bool busy: false

        readonly property var anims: [
            { id: "glitch",  name: "GLITCH",  desc: "Señal rota" },
            { id: "scan",    name: "SCAN",    desc: "Láser Kiroshi" },
            { id: "shutter", name: "SHUTTER", desc: "Persianas blindadas" },
            { id: "pulse",   name: "PULSE",   desc: "Onda EMP" }
        ]
        readonly property var presets: [5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200]

        function fmt(sec) {
            sec = Math.max(0, Math.round(sec));
            if (sec < 60) return sec + "s";
            if (sec < 3600) {
                let m = Math.floor(sec / 60), s = sec % 60;
                return s > 0 ? (m + "m " + s + "s") : (m + "m");
            }
            let h = Math.floor(sec / 3600), mm = Math.floor((sec % 3600) / 60);
            return mm > 0 ? (h + "h " + mm + "m") : (h + "h");
        }

        function baseName(p) {
            if (!p) return "";
            return String(p).split("/").pop();
        }

        function showStatus(msg, err) {
            win.statusText = msg;
            win.statusErr = !!err;
        }

        function applyData(r) {
            if (!r) return;
            if (r.enabled !== undefined) win.rollEnabled = !!r.enabled;
            if (r.running !== undefined) win.rollRunning = !!r.running;
            if (r.intervalSec !== undefined) win.intervalSec = Math.max(5, Number(r.intervalSec));
            if (r.animation) win.animation = String(r.animation);
            if (r.mediaMode) win.mediaMode = String(r.mediaMode);
            if (r.favoritesAllCount !== undefined) win.favAll = Number(r.favoritesAllCount);
            if (r.favoritesImgCount !== undefined) win.favImg = Number(r.favoritesImgCount);
            if (r.poolCount !== undefined) win.pool = Number(r.poolCount);
            if (r.nextChangeEpoch !== undefined) win.nextEpoch = Number(r.nextChangeEpoch);
            if (r.lastApplied) win.lastApplied = String(r.lastApplied);
        }

        // ── Sonidos ──────────────────────────────────────────────────────────
        Timer { id: soundCooldown; interval: 55 }
        function tick() {
            if (soundCooldown.running) return;
            soundCooldown.start();
            Quickshell.execDetached(["pw-play", "--volume=0.6", root.audioDir + "/drawer_hover.ogg"]);
        }
        function confirm() {
            Quickshell.execDetached(["pw-play", "--volume=0.5", root.audioDir + "/kiroshi_on.ogg"]);
        }

        // ── Cola de comandos hacia roll.py ───────────────────────────────────
        property var queue: []

        function run(args, kind) {
            let q = win.queue.slice();
            q.push({ args: args, kind: kind });
            win.queue = q;
            win.pump();
        }

        function pump() {
            if (cmdProc.running || win.queue.length === 0) return;
            let q = win.queue.slice();
            let job = q.shift();
            win.queue = q;
            cmdProc.kind = job.kind;
            if (job.kind === "next") win.busy = true;
            cmdProc.command = ["python3", root.rollPy].concat(job.args);
            cmdProc.running = true;
        }

        Process {
            id: cmdProc
            property string kind: ""
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    let kind = cmdProc.kind;
                    try {
                        let data = JSON.parse(this.text);
                        win.applyData(data);
                        if (kind === "next") {
                            if (data.applied) {
                                win.lastApplied = data.applied;
                                win.showStatus("ROLL // " + win.anims.find(a => a.id === win.animation).name
                                               + " → " + win.baseName(data.applied), false);
                            } else if (data.triggered) {
                                win.showStatus("ROLL // SIGUIENTE EN CAMINO (" + win.animation.toUpperCase() + ")", false);
                            } else {
                                win.showStatus("SIN FAVORITOS DISPONIBLES // MÁRCALOS CON SPACE EN EL WALLPICKER", true);
                            }
                        }
                    } catch (e) {
                        if (kind === "next") win.showStatus("ERROR AL EJECUTAR EL ROLL", true);
                    }
                }
            }
            onExited: (code) => {
                if (cmdProc.kind === "next") {
                    win.busy = false;
                    postNext.restart();
                }
                Qt.callLater(win.pump);
            }
        }

        Timer {
            id: postNext
            interval: 900
            onTriggered: if (!statusProc.running) statusProc.running = true
        }

        Process {
            id: statusProc
            command: ["python3", root.rollPy, "status"]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    try { win.applyData(JSON.parse(this.text)); } catch (e) {}
                }
            }
        }

        Process {
            id: colorsProc
            command: ["cat", root.colorsLua]
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    let t = this.text;
                    let grab = (key) => {
                        let m = t.match(new RegExp("\\b" + key + "\\s*=\\s*\"([0-9a-fA-F]{6})\""));
                        return m ? ("#" + m[1]) : "";
                    };
                    let a = grab("accent"), a2 = grab("accent2"), b = grab("bar");
                    if (a) win.colAccent = a;
                    if (a2) win.colAccent2 = a2;
                    if (b) win.colBar = b;
                }
            }
        }

        Timer {
            interval: 1000
            repeat: true
            running: true
            onTriggered: {
                win.nowSec = Date.now() / 1000.0;
                if (win.rollRunning && win.nextEpoch > 0 && win.nextEpoch - win.nowSec <= 0
                        && !statusProc.running) {
                    postNext.restart();
                }
            }
        }

        Timer {
            interval: 4000
            repeat: true
            running: true
            onTriggered: if (!statusProc.running && !cmdProc.running) statusProc.running = true
        }

        Component.onCompleted: {
            colorsProc.running = true;
            statusProc.running = true;
        }

        // ── Acciones ─────────────────────────────────────────────────────────
        function preview(animId) {
            if (win.busy) {
                win.showStatus("ESPERA // TRANSICIÓN EN CURSO", true);
                return;
            }
            if (win.pool === 0) {
                win.showStatus("SIN FAVORITOS DISPONIBLES // MÁRCALOS CON SPACE EN EL WALLPICKER", true);
                return;
            }
            win.confirm();
            if (animId && animId !== win.animation) {
                win.animation = animId;
                win.run(["configure", "--animation", animId], "cfg");
            }
            win.showStatus("PROBANDO // " + win.animation.toUpperCase() + " …", false);
            win.run(["next"], "next");
        }

        function selectOnly(animId) {
            win.tick();
            win.animation = animId;
            win.run(["configure", "--animation", animId], "cfg");
            win.showStatus("ANIMACIÓN // " + animId.toUpperCase() + " (SIN PROBAR)", false);
        }

        function stepInterval(dir) {
            win.tick();
            let cur = win.intervalSec;
            let idx = 0;
            for (let i = 0; i < win.presets.length; i++) {
                if (win.presets[i] <= cur) idx = i;
            }
            if (dir > 0) {
                idx = (win.presets[idx] < cur) ? idx + 1 : Math.min(win.presets.length - 1, idx + 1);
            } else {
                idx = Math.max(0, (win.presets[idx] < cur) ? idx : idx - 1);
            }
            idx = Math.max(0, Math.min(win.presets.length - 1, idx));
            win.intervalSec = win.presets[idx];
            win.run(["configure", "--interval", String(win.intervalSec)], "cfg");
            win.showStatus("INTERVALO // " + win.fmt(win.intervalSec), false);
        }

        function toggleMedia() {
            win.tick();
            win.mediaMode = (win.mediaMode === "images") ? "all" : "images";
            win.pool = (win.mediaMode === "images") ? win.favImg : win.favAll;
            win.run(["configure", "--media", win.mediaMode], "cfg");
            win.showStatus("FUENTE // " + (win.mediaMode === "images" ? "SOLO IMÁGENES" : "IMÁGENES + VIDEOS"), false);
        }

        function toggleEnabled() {
            if (!win.rollEnabled && win.pool === 0) {
                win.showStatus("SIN FAVORITOS // NO SE PUEDE ACTIVAR", true);
                return;
            }
            win.confirm();
            win.rollEnabled = !win.rollEnabled;
            win.run(["configure", "--enabled", win.rollEnabled ? "true" : "false"], "cfg");
            win.showStatus(win.rollEnabled
                           ? ("ROLL AUTOMÁTICO ACTIVO // CADA " + win.fmt(win.intervalSec))
                           : "ROLL AUTOMÁTICO DETENIDO", false);
        }

        readonly property string countdownText: {
            if (!win.rollRunning || win.nextEpoch <= 0) return "";
            return win.fmt(win.nextEpoch - win.nowSec);
        }

        // ── Teclado ──────────────────────────────────────────────────────────
        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onPressed: (event) => {
                let k = event.key;
                let shift = (event.modifiers & Qt.ShiftModifier);
                if (k === Qt.Key_Escape || k === Qt.Key_Q) {
                    Qt.quit();
                } else if (k >= Qt.Key_1 && k <= Qt.Key_4) {
                    let a = win.anims[k - Qt.Key_1].id;
                    if (shift) win.selectOnly(a); else win.preview(a);
                } else if (k === Qt.Key_N || k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                    win.preview("");
                } else if (k === Qt.Key_Left || k === Qt.Key_Minus) {
                    win.stepInterval(-1);
                } else if (k === Qt.Key_Right || k === Qt.Key_Plus || k === Qt.Key_Equal) {
                    win.stepInterval(1);
                } else if (k === Qt.Key_M) {
                    win.toggleMedia();
                } else if (k === Qt.Key_A) {
                    win.toggleEnabled();
                } else {
                    return;
                }
                event.accepted = true;
            }
        }

        // ── Componentes ──────────────────────────────────────────────────────
        component CyberButton: Rectangle {
            id: btn
            property string label: ""
            property string icon: ""
            property string hint: ""
            property bool active: false
            property bool danger: false
            signal clicked()

            implicitHeight: 34
            implicitWidth: btnRow.implicitWidth + 22
            radius: 2
            color: btn.active
                   ? win.tint(win.colAccent, 0.22)
                   : (btnMa.containsMouse ? win.tint(win.colAccent, 0.10) : Qt.rgba(1, 1, 1, 0.035))
            border.width: 1
            border.color: btn.active ? win.colAccent : win.tint(win.colAccent, btnMa.containsMouse ? 0.55 : 0.26)
            Behavior on color { ColorAnimation { duration: 120 } }

            Row {
                id: btnRow
                anchors.centerIn: parent
                spacing: 7
                Text {
                    visible: btn.icon !== ""
                    text: btn.icon
                    font.family: win.fontIcon
                    font.pixelSize: 13
                    color: btn.active ? win.colAccent2 : win.colText
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: btn.label
                    font.family: win.fontUi
                    font.pixelSize: 12
                    font.letterSpacing: 1.2
                    color: btn.active ? win.colText : win.tint(win.colText, 0.85)
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    visible: btn.hint !== ""
                    text: btn.hint
                    font.family: win.fontUi
                    font.pixelSize: 10
                    color: win.colGold
                    opacity: 0.85
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: btnMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: btn.clicked()
            }
        }

        // ── Tarjeta principal ────────────────────────────────────────────────
        Rectangle {
            id: card
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            implicitHeight: content.implicitHeight + 30
            radius: 3
            color: Qt.rgba(0.02 + win.colBar.r * 0.25, 0.02 + win.colBar.g * 0.22, 0.03 + win.colBar.b * 0.22, 0.90)
            border.width: 1
            border.color: win.tint(win.colAccent, 0.42)

            // Esquinas tácticas
            Rectangle { x: -1; y: -1; width: 26; height: 2; color: win.colAccent }
            Rectangle { x: -1; y: -1; width: 2; height: 26; color: win.colAccent }
            Rectangle { x: parent.width - 25; y: parent.height - 1; width: 26; height: 2; color: win.colAccent }
            Rectangle { x: parent.width - 1; y: parent.height - 25; width: 2; height: 26; color: win.colAccent }

            // Líneas de escaneo sutiles
            Canvas {
                anchors.fill: parent
                opacity: 0.18
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    let ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.fillStyle = "rgba(0,0,0,0.6)";
                    for (let y = 0; y < height; y += 3) ctx.fillRect(0, y, width, 1);
                }
            }

            ColumnLayout {
                id: content
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 15
                spacing: 11

                // Cabecera
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 4
                        Layout.preferredHeight: 22
                        color: win.colAccent
                    }
                    Text {
                        text: "ROLL // FAVORITOS"
                        font.family: win.fontTitle
                        font.pixelSize: 17
                        font.letterSpacing: 2.5
                        font.bold: true
                        color: win.colText
                    }
                    Text {
                        text: win.pool + " EN POOL"
                        font.family: win.fontUi
                        font.pixelSize: 11
                        font.letterSpacing: 1
                        color: win.colMuted
                        Layout.alignment: Qt.AlignBottom
                        bottomPadding: 2
                    }
                    Item { Layout.fillWidth: true }

                    // Indicador de transición
                    Text {
                        visible: win.busy
                        text: "◢ TRANSICIÓN"
                        font.family: win.fontUi
                        font.pixelSize: 11
                        font.letterSpacing: 1.5
                        color: win.colGold
                        SequentialAnimation on opacity {
                            running: win.busy
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.25; duration: 260 }
                            NumberAnimation { to: 1.0; duration: 260 }
                        }
                    }

                    // Estado auto
                    Rectangle {
                        implicitHeight: 22
                        implicitWidth: stateText.implicitWidth + 18
                        radius: 2
                        color: win.rollRunning ? win.tint(win.colAccent, 0.24) : Qt.rgba(1, 1, 1, 0.04)
                        border.width: 1
                        border.color: win.rollRunning ? win.colAccent : win.tint(win.colMuted, 0.5)
                        Text {
                            id: stateText
                            anchors.centerIn: parent
                            text: win.rollRunning
                                  ? ("AUTO ● " + (win.countdownText !== "" ? win.countdownText : "…"))
                                  : "AUTO ○ OFF"
                            font.family: win.fontUi
                            font.pixelSize: 11
                            font.letterSpacing: 1.2
                            color: win.rollRunning ? win.colText : win.colMuted
                        }
                    }
                }

                // Animaciones
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: win.anims
                        delegate: Rectangle {
                            id: chip
                            required property var modelData
                            required property int index
                            readonly property bool sel: win.animation === chip.modelData.id

                            Layout.fillWidth: true
                            Layout.preferredHeight: 60
                            radius: 2
                            color: chip.sel
                                   ? win.tint(win.colAccent, 0.20)
                                   : (chipMa.containsMouse ? win.tint(win.colAccent, 0.09) : Qt.rgba(1, 1, 1, 0.03))
                            border.width: chip.sel ? 2 : 1
                            border.color: chip.sel ? win.colAccent : win.tint(win.colAccent, chipMa.containsMouse ? 0.55 : 0.24)
                            Behavior on color { ColorAnimation { duration: 120 } }

                            // Barra inferior de selección
                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: chip.sel ? parent.width * 0.4 : 0
                                height: 2
                                color: win.colAccent2
                                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
                            }

                            Text {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 5
                                text: (chip.index + 1)
                                font.family: win.fontUi
                                font.pixelSize: 10
                                color: win.colGold
                                opacity: 0.85
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 3
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: chip.modelData.name
                                    font.family: win.fontTitle
                                    font.pixelSize: 14
                                    font.letterSpacing: 2
                                    font.bold: true
                                    color: chip.sel ? win.colText : win.tint(win.colText, 0.82)
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: chip.modelData.desc
                                    font.family: win.fontUi
                                    font.pixelSize: 10
                                    color: chip.sel ? win.colAccent2 : win.colMuted
                                }
                            }

                            MouseArea {
                                id: chipMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) win.selectOnly(chip.modelData.id);
                                    else win.preview(chip.modelData.id);
                                }
                            }
                        }
                    }
                }

                // Controles
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    CyberButton {
                        icon: "\uf04b"
                        label: "PROBAR"
                        hint: "N"
                        active: true
                        onClicked: win.preview("")
                    }

                    Item { Layout.preferredWidth: 4 }

                    Text {
                        text: "INTERVALO"
                        font.family: win.fontUi
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                        color: win.colMuted
                    }
                    CyberButton {
                        label: "−"
                        implicitWidth: 30
                        onClicked: win.stepInterval(-1)
                    }
                    Text {
                        Layout.preferredWidth: 54
                        horizontalAlignment: Text.AlignHCenter
                        text: win.fmt(win.intervalSec)
                        font.family: win.fontTitle
                        font.pixelSize: 14
                        font.bold: true
                        color: win.colText
                    }
                    CyberButton {
                        label: "+"
                        implicitWidth: 30
                        onClicked: win.stepInterval(1)
                    }

                    Item { Layout.fillWidth: true }

                    CyberButton {
                        label: win.mediaMode === "images" ? "SOLO IMG" : "IMG + VID"
                        hint: "M"
                        onClicked: win.toggleMedia()
                    }
                    CyberButton {
                        icon: win.rollEnabled ? "\uf04c" : "\uf021"
                        label: win.rollEnabled ? "DETENER" : "AUTO"
                        hint: "A"
                        active: win.rollEnabled
                        onClicked: win.toggleEnabled()
                    }
                }

                // Línea de estado
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: win.tint(win.colAccent, 0.22)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        text: win.statusText
                        elide: Text.ElideRight
                        font.family: win.fontUi
                        font.pixelSize: 11
                        font.letterSpacing: 0.8
                        color: win.statusErr ? win.colError : win.tint(win.colText, 0.85)
                    }
                    Text {
                        text: "1-4 probar · ⇧/clic der. solo elegir · ←→ intervalo · Esc cerrar"
                        font.family: win.fontUi
                        font.pixelSize: 10
                        color: win.colMuted
                        opacity: 0.8
                    }
                }
            }
        }
    }
}
