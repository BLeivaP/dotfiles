pragma ComponentBehavior: Bound

// ─────────────────────────────────────────────────────────────────────────────
// CyberArch Wallpicker FX — transiciones por GPU (ShaderEffect)
// Cada imagen se decodifica UNA vez; la GPU compone cada frame.
// Shaders fuente en ./shaders/*.frag  →  compilar con:
//   /usr/lib/qt6/bin/qsb --qt6 -o X.frag.qsb X.frag
// Protocolo con apply.sh: WP_FX_READY_FILE / WP_FX_ANIM_DONE_FILE / WP_FX_EXIT_FILE
// ─────────────────────────────────────────────────────────────────────────────

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

ShellRoot {
    id: fxRoot

    readonly property string animType: {
        let a = (Quickshell.env("WP_FX_ANIM") || "glitch").toLowerCase();
        return ["glitch", "scan", "shutter", "pulse"].indexOf(a) >= 0 ? a : "glitch";
    }
    readonly property string oldImgUrl: Quickshell.env("WP_FX_OLD") || ""
    readonly property string newImgUrl: Quickshell.env("WP_FX_NEW") || ""
    readonly property color colAccent: Quickshell.env("WP_FX_ACCENT") || "#00ffc8"
    readonly property color colAccent2: Quickshell.env("WP_FX_ACCENT2") || "#66ffe0"
    readonly property color colBar: Quickshell.env("WP_FX_BAR") || "#081418"
    readonly property string readyFile: Quickshell.env("WP_FX_READY_FILE") || "/tmp/wallpicker-fx-ready"
    readonly property string animDoneFile: Quickshell.env("WP_FX_ANIM_DONE_FILE") || "/tmp/wallpicker-fx-animdone"
    readonly property string exitFile: Quickshell.env("WP_FX_EXIT_FILE") || "/tmp/wallpicker-fx-exit"
    readonly property int holdMs: parseInt(Quickshell.env("WP_FX_HOLD_MS") || "4500") || 4500

    readonly property int durationMs: {
        if (animType === "glitch") return 950;
        if (animType === "scan") return 980;
        if (animType === "shutter") return 1200;
        if (animType === "pulse") return 980;
        return 950;
    }

    readonly property real seed: Math.random() * 97.0

    property int readyScreens: 0
    property bool animStarted: false
    property real progress: 0.0

    function screenReady() {
        fxRoot.readyScreens += 1;
        if (fxRoot.readyScreens >= Quickshell.screens.length) startDelayTimer.start();
    }

    function markReady() {
        if (fxRoot.animStarted) return;
        fxRoot.animStarted = true;
        readyWriter.running = true;
        mainAnim.start();
    }

    Process {
        id: readyWriter
        command: ["sh", "-c", "touch \"$1\"", "--", fxRoot.readyFile]
        running: false
    }
    Process {
        id: animDoneWriter
        command: ["sh", "-c", "touch \"$1\"", "--", fxRoot.animDoneFile]
        running: false
    }
    Process {
        id: exitChecker
        command: ["test", "-f", fxRoot.exitFile]
        running: false
        onExited: (code) => { if (code === 0) Qt.quit(); }
    }

    NumberAnimation {
        id: mainAnim
        target: fxRoot
        property: "progress"
        from: 0.0
        to: 1.0
        duration: fxRoot.durationMs
        easing.type: Easing.Linear
        onFinished: {
            animDoneWriter.running = true;
            exitPollTimer.start();
        }
    }

    // Un frame para que Wayland componga el primer cuadro antes de animar
    Timer { id: startDelayTimer; interval: 20; onTriggered: fxRoot.markReady() }
    // Respaldo: si una imagen no carga, arrancar igual
    Timer { interval: 900; running: true; onTriggered: fxRoot.markReady() }
    Timer {
        id: exitPollTimer
        interval: 40
        repeat: true
        onTriggered: if (!exitChecker.running) exitChecker.running = true
    }
    // Seguro: el overlay nunca queda pegado
    Timer { interval: fxRoot.holdMs; running: true; onTriggered: Qt.quit() }

    function coverScale(iw, ih, w, h) {
        if (iw <= 0 || ih <= 0 || w <= 0 || h <= 0) return Qt.vector2d(1, 1);
        let ia = iw / ih, sa = w / h;
        return ia > sa ? Qt.vector2d(sa / ia, 1) : Qt.vector2d(1, ia / sa);
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: stageWin
            required property var modelData
            screen: modelData

            WlrLayershell.namespace: "wallpicker_fx"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}

            anchors { left: true; right: true; top: true; bottom: true }

            property bool reported: false
            function checkImages() {
                if (stageWin.reported || width <= 0) return;
                let ok = (s) => s === Image.Ready || s === Image.Error;
                if (ok(oldImg.status) && ok(newImg.status)) {
                    stageWin.reported = true;
                    fxRoot.screenReady();
                }
            }

            Image {
                id: oldImg
                visible: false
                asynchronous: true
                cache: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(stageWin.width, stageWin.height)
                source: stageWin.width > 0 ? (fxRoot.oldImgUrl !== "" ? fxRoot.oldImgUrl : fxRoot.newImgUrl) : ""
                onStatusChanged: stageWin.checkImages()
            }
            Image {
                id: newImg
                visible: false
                asynchronous: true
                cache: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(stageWin.width, stageWin.height)
                source: stageWin.width > 0 ? fxRoot.newImgUrl : ""
                onStatusChanged: stageWin.checkImages()
            }

            ShaderEffect {
                anchors.fill: parent
                visible: fxRoot.animStarted
                blending: false

                property var oldTex: oldImg
                property var newTex: newImg
                property real progress: fxRoot.progress
                property real aspect: height > 0 ? width / height : 1.0
                property real seed: fxRoot.seed
                property vector2d res: Qt.vector2d(width, height)
                property vector2d oldScale: fxRoot.coverScale(oldImg.implicitWidth, oldImg.implicitHeight, width, height)
                property vector2d newScale: fxRoot.coverScale(newImg.implicitWidth, newImg.implicitHeight, width, height)
                property color accent: fxRoot.colAccent
                property color accent2: fxRoot.colAccent2
                property color barCol: fxRoot.colBar

                fragmentShader: Qt.resolvedUrl("shaders/" + fxRoot.animType + ".frag.qsb")
            }
        }
    }
}
