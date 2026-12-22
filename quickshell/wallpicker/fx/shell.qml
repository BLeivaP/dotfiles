pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

ShellRoot {
    id: fxRoot

    readonly property string animType: (Quickshell.env("WP_FX_ANIM") || "glitch").toLowerCase()
    readonly property string oldImgUrl: Quickshell.env("WP_FX_OLD") || ""
    readonly property string newImgUrl: Quickshell.env("WP_FX_NEW") || ""
    readonly property color colAccent: Quickshell.env("WP_FX_ACCENT") || "#00ffc8"
    readonly property color colAccent2: Quickshell.env("WP_FX_ACCENT2") || "#66ffe0"
    readonly property color colBar: Quickshell.env("WP_FX_BAR") || "#081418"
    readonly property string readyFile: Quickshell.env("WP_FX_READY_FILE") || "/tmp/wallpicker-fx-ready"
    readonly property string animDoneFile: Quickshell.env("WP_FX_ANIM_DONE_FILE") || "/tmp/wallpicker-fx-animdone"
    readonly property string exitFile: Quickshell.env("WP_FX_EXIT_FILE") || "/tmp/wallpicker-fx-exit"
    readonly property int durationMs: {
        if (animType === "glitch") return 860;
        if (animType === "scan") return 920;
        if (animType === "shutter") return 940;
        if (animType === "pulse") return 920;
        return 900;
    }

    property bool imagesReady: false
    property bool animStarted: false
    property bool animFinished: false
    property real progress: 0.0

    function tint(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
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
        onExited: (code) => {
            if (code === 0) {
                Qt.quit();
            }
        }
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
            fxRoot.animFinished = true;
            animDoneWriter.running = true;
            exitPollTimer.start();
        }
    }

    // Fallback: start even if one image fails to load within 350ms
    Timer {
        id: forceStartTimer
        interval: 350
        running: true
        onTriggered: fxRoot.markReady()
    }

    // Poll for apply.sh signaling that underlying wallpaper (awww/mpvpaper) is ready
    Timer {
        id: exitPollTimer
        interval: 40
        repeat: true
        running: false
        onTriggered: {
            if (!exitChecker.running) exitChecker.running = true;
        }
    }

    // Hard safety timeout so FX overlay can never get stuck on screen
    Timer {
        id: hardQuitTimer
        interval: 4500
        running: true
        onTriggered: Qt.quit()
    }

    // Hidden preloader images so all screens start in exact lockstep
    Image {
        id: preloadOld
        visible: false
        asynchronous: false
        cache: false
        source: fxRoot.oldImgUrl
        onStatusChanged: fxRoot.checkPreload()
    }
    Image {
        id: preloadNew
        visible: false
        asynchronous: false
        cache: false
        source: fxRoot.newImgUrl
        onStatusChanged: fxRoot.checkPreload()
    }

    function checkPreload() {
        let oldOk = (fxRoot.oldImgUrl === "") || preloadOld.status === Image.Ready || preloadOld.status === Image.Error;
        let newOk = (fxRoot.newImgUrl === "") || preloadNew.status === Image.Ready || preloadNew.status === Image.Error;
        if (oldOk && newOk && !fxRoot.imagesReady) {
            fxRoot.imagesReady = true;
            startDelayTimer.start();
        }
    }

    // Give Wayland 1 frame (~20ms) to composite initial oldImg before animating
    Timer {
        id: startDelayTimer
        interval: 24
        onTriggered: fxRoot.markReady()
    }

    Component.onCompleted: checkPreload()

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

            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            readonly property real p: fxRoot.progress
            readonly property real w: width
            readonly property real h: height

            // =================================================================
            // 1) GLITCH — Netrunner Chromatic Slice & Signal Tear
            // =================================================================
            Loader {
                anchors.fill: parent
                active: fxRoot.animType === "glitch"
                sourceComponent: Item {
                    id: glitchRoot
                    anchors.fill: parent
                    clip: true

                    readonly property real p: stageWin.p
                    readonly property bool swapped: p >= 0.48
                    // Intensity envelope: ramps up sharply to 0.48, snaps down cleanly to 0 at 1.0
                    readonly property real burst: {
                        if (p < 0.48) return Math.pow(p / 0.48, 1.35);
                        return Math.pow(Math.max(0.0, 1.0 - (p - 0.48) / 0.52), 1.65);
                    }
                    // Discrete high-speed frame tick (~28 Hz) for authentic digital glitch stutter
                    readonly property int tick: Math.floor(p * 26)
                    readonly property int slices: 16

                    function hash(a, b) {
                        let v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453;
                        return v - Math.floor(v);
                    }

                    // Base clean backdrop so no gaps ever show between displaced slices
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        source: glitchRoot.swapped ? fxRoot.newImgUrl : fxRoot.oldImgUrl
                    }

                    // Chromatic RGB accent ghost layer (shifts left/right during burst)
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        source: glitchRoot.swapped ? fxRoot.newImgUrl : fxRoot.oldImgUrl
                        x: (glitchRoot.hash(glitchRoot.tick, 3) - 0.5) * 34 * glitchRoot.burst
                        opacity: glitchRoot.burst * 0.42
                        visible: glitchRoot.burst > 0.04
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: fxRoot.colAccent
                        opacity: glitchRoot.burst * 0.14
                        visible: glitchRoot.burst > 0.04
                    }

                    // 16 displaced horizontal signal tear slices
                    Repeater {
                        model: glitchRoot.slices
                        delegate: Item {
                            required property int index
                            readonly property real sliceH: Math.ceil(glitchRoot.height / glitchRoot.slices)
                            readonly property real sliceY: Math.floor(index * glitchRoot.height / glitchRoot.slices)
                            readonly property real r1: glitchRoot.hash(index + 1, glitchRoot.tick + 1)
                            readonly property real r2: glitchRoot.hash(index + 19, glitchRoot.tick + 7)
                            readonly property bool activeSlice: r1 > (0.46 - 0.36 * glitchRoot.burst)
                            readonly property real shiftX: activeSlice
                                ? ((r2 - 0.5) * 190 * glitchRoot.burst)
                                : 0
                            readonly property bool showNew: glitchRoot.swapped
                                ? (r1 > 0.15 * glitchRoot.burst)
                                : (glitchRoot.p > 0.34 && r1 > 0.72)

                            x: 0
                            y: sliceY
                            width: glitchRoot.width
                            height: sliceH + 1
                            clip: true

                            Image {
                                x: parent.shiftX
                                y: -parent.sliceY
                                width: glitchRoot.width
                                height: glitchRoot.height
                                fillMode: Image.PreserveAspectCrop
                                cache: false
                                source: parent.showNew ? fxRoot.newImgUrl : fxRoot.oldImgUrl
                            }

                            // Neon chromatic tear edge on displaced slices
                            Rectangle {
                                visible: parent.activeSlice && glitchRoot.burst > 0.12 && parent.r2 > 0.55
                                x: parent.r1 * glitchRoot.width * 0.7
                                y: 0
                                width: Math.max(40, parent.r2 * glitchRoot.width * 0.35)
                                height: Math.max(2, Math.round(parent.sliceH * 0.18))
                                color: (index % 2 === 0) ? fxRoot.colAccent : fxRoot.colAccent2
                                opacity: glitchRoot.burst * 0.72
                            }
                        }
                    }

                    // Subtle CRT scanline interference
                    Canvas {
                        id: scanCanvas
                        anchors.fill: parent
                        opacity: glitchRoot.burst * 0.38
                        visible: glitchRoot.burst > 0.03
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            let ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.fillStyle = "rgba(0, 0, 0, 0.55)";
                            for (let y = 0; y < height; y += 4) {
                                ctx.fillRect(0, y, width, 2);
                            }
                        }
                    }

                    // Brief Kiroshi peak sync flash right at the swap point
                    Rectangle {
                        anchors.fill: parent
                        color: fxRoot.colAccent2
                        opacity: Math.max(0.0, 1.0 - Math.abs(glitchRoot.p - 0.48) / 0.075) * 0.32
                    }
                }
            }

            // =================================================================
            // 2) SCAN — Kiroshi Optical Laser Sweep
            // =================================================================
            Loader {
                anchors.fill: parent
                active: fxRoot.animType === "scan"
                sourceComponent: Item {
                    id: scanRoot
                    anchors.fill: parent
                    clip: true

                    // Smooth cyberpunk ease-in-out quint curve
                    readonly property real t: {
                        let x = stageWin.p;
                        return x < 0.5 ? 8 * x * x * x * x : 1 - Math.pow(-2 * x + 2, 4) / 2;
                    }
                    readonly property real beamX: Math.round(width * t)
                    readonly property real beamAlpha: {
                        if (stageWin.p < 0.06) return stageWin.p / 0.06;
                        if (stageWin.p > 0.92) return (1.0 - stageWin.p) / 0.08;
                        return 1.0;
                    }

                    // Old wallpaper on the right (unscanned area)
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        source: fxRoot.oldImgUrl
                    }

                    // Subtle cyber telemetry grid just ahead of the laser
                    Item {
                        x: scanRoot.beamX
                        y: 0
                        width: Math.min(scanRoot.width - scanRoot.beamX, 170)
                        height: scanRoot.height
                        clip: true
                        opacity: scanRoot.beamAlpha * 0.45

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: fxRoot.tint(fxRoot.colAccent, 0.34) }
                                GradientStop { position: 0.45; color: fxRoot.tint(fxRoot.colBar, 0.22) }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }

                        Canvas {
                            anchors.fill: parent
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                let ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                ctx.strokeStyle = Qt.rgba(fxRoot.colAccent.r, fxRoot.colAccent.g, fxRoot.colAccent.b, 0.32);
                                ctx.lineWidth = 1;
                                for (let gx = 0; gx < width; gx += 28) {
                                    ctx.beginPath(); ctx.moveTo(gx + 0.5, 0); ctx.lineTo(gx + 0.5, height); ctx.stroke();
                                }
                                for (let gy = 0; gy < height; gy += 28) {
                                    ctx.beginPath(); ctx.moveTo(0, gy + 0.5); ctx.lineTo(width, gy + 0.5); ctx.stroke();
                                }
                            }
                        }
                    }

                    // Clipped container revealing NEW wallpaper behind the laser
                    Item {
                        x: 0
                        y: 0
                        width: Math.max(0, scanRoot.beamX)
                        height: scanRoot.height
                        clip: true

                        Image {
                            x: 0; y: 0
                            width: scanRoot.width
                            height: scanRoot.height
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                            source: fxRoot.newImgUrl
                        }
                    }

                    // Trailing neon glow behind the laser
                    Rectangle {
                        x: scanRoot.beamX - 72
                        y: 0
                        width: 72
                        height: scanRoot.height
                        opacity: scanRoot.beamAlpha
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.65; color: fxRoot.tint(fxRoot.colAccent, 0.24) }
                            GradientStop { position: 1.0; color: fxRoot.tint(fxRoot.colAccent2, 0.68) }
                        }
                    }

                    // Razor-sharp laser core + outer flare
                    Rectangle {
                        x: scanRoot.beamX - 6
                        y: 0
                        width: 12
                        height: scanRoot.height
                        opacity: scanRoot.beamAlpha * 0.72
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.5; color: fxRoot.colAccent2 }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }
                    Rectangle {
                        x: scanRoot.beamX - 1
                        y: 0
                        width: 3
                        height: scanRoot.height
                        color: "#ffffff"
                        opacity: scanRoot.beamAlpha * 0.95
                    }

                    // Moving HUD reticle pips riding the laser beam
                    Repeater {
                        model: 5
                        delegate: Rectangle {
                            required property int index
                            x: scanRoot.beamX - 14
                            y: (scanRoot.height * (0.14 + index * 0.18)) + Math.sin(stageWin.p * 12 + index) * 14
                            width: 28
                            height: 2
                            color: fxRoot.colAccent2
                            opacity: scanRoot.beamAlpha * 0.85
                        }
                    }
                }
            }

            // =================================================================
            // 3) SHUTTER — Cyber Tactical Slats / Armored Blinds
            // =================================================================
            Loader {
                anchors.fill: parent
                active: fxRoot.animType === "shutter"
                sourceComponent: Item {
                    id: shutterRoot
                    anchors.fill: parent
                    clip: true

                    readonly property int slatCount: 10
                    readonly property real p: stageWin.p

                    // New wallpaper sits cleanly underneath as slats retract
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        source: fxRoot.newImgUrl
                    }

                    // 10 staggered vertical cyber slats showing old wallpaper
                    Repeater {
                        model: shutterRoot.slatCount
                        delegate: Item {
                            required property int index
                            readonly property real slatW: Math.ceil(shutterRoot.width / shutterRoot.slatCount)
                            readonly property real slatX: Math.floor(index * shutterRoot.width / shutterRoot.slatCount)
                            readonly property real delay: index * 0.042
                            readonly property real span: 0.58
                            readonly property real localRaw: Math.max(0.0, Math.min(1.0, (shutterRoot.p - delay) / span))
                            // Snappy OutExpo collapse
                            readonly property real localT: localRaw >= 1.0 ? 1.0 : (1.0 - Math.pow(2, -9 * localRaw))
                            readonly property real curW: Math.max(0, Math.round(slatW * (1.0 - localT)))

                            x: slatX + (slatW - curW)
                            y: 0
                            width: curW
                            height: shutterRoot.height
                            clip: true
                            visible: curW > 0

                            Image {
                                x: -parent.x
                                y: 0
                                width: shutterRoot.width
                                height: shutterRoot.height
                                fillMode: Image.PreserveAspectCrop
                                cache: false
                                source: fxRoot.oldImgUrl
                            }

                            // Subtle armored darkening as slat retracts
                            Rectangle {
                                anchors.fill: parent
                                color: "#04060a"
                                opacity: parent.localT * 0.42
                            }

                            // Neon leading cutting edge on the retracting slat
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: 3
                                color: fxRoot.colAccent2
                                opacity: parent.localRaw > 0.01 && parent.localRaw < 0.98 ? 0.95 : 0.0
                            }
                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.min(24, parent.width)
                                opacity: parent.localRaw > 0.01 && parent.localRaw < 0.98 ? 0.55 : 0.0
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: fxRoot.colAccent }
                                    GradientStop { position: 1.0; color: "transparent" }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 4) PULSE — Netrunner EMP / Kiroshi Radial Shockwave
            // =================================================================
            Loader {
                anchors.fill: parent
                active: fxRoot.animType === "pulse"
                sourceComponent: Item {
                    id: pulseRoot
                    anchors.fill: parent
                    clip: true

                    // Snappy cybernetic radial burst curve
                    readonly property real t: {
                        let x = stageWin.p;
                        return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
                    }
                    readonly property real maxR: Math.ceil(Math.sqrt(width * width + height * height) * 0.56)
                    readonly property real curR: Math.max(0, maxR * t)
                    readonly property real ringAlpha: {
                        if (stageWin.p < 0.05) return stageWin.p / 0.05;
                        if (stageWin.p > 0.88) return (1.0 - stageWin.p) / 0.12;
                        return 1.0;
                    }

                    // Old wallpaper underneath outside the EMP ring
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        source: fxRoot.oldImgUrl
                    }

                    // Expanding circular mask for MultiEffect
                    Item {
                        id: circleMaskHost
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        Rectangle {
                            anchors.centerIn: parent
                            width: pulseRoot.curR * 2
                            height: pulseRoot.curR * 2
                            radius: pulseRoot.curR
                            color: "#ffffff"
                        }
                    }

                    // New wallpaper revealed cleanly inside the expanding EMP zone
                    Item {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: circleMaskHost
                        }

                        Image {
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                            source: fxRoot.newImgUrl
                        }
                    }

                    // Multi-layer CyberArch EMP shockwave perimeter rings
                    Rectangle {
                        anchors.centerIn: parent
                        width: pulseRoot.curR * 2 + 24
                        height: pulseRoot.curR * 2 + 24
                        radius: width / 2
                        color: "transparent"
                        border.width: 14
                        border.color: fxRoot.tint(fxRoot.colAccent, 0.24 * pulseRoot.ringAlpha)
                        visible: pulseRoot.curR > 2
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: pulseRoot.curR * 2 + 4
                        height: pulseRoot.curR * 2 + 4
                        radius: width / 2
                        color: "transparent"
                        border.width: 4
                        border.color: fxRoot.tint(fxRoot.colAccent2, 0.85 * pulseRoot.ringAlpha)
                        visible: pulseRoot.curR > 2
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: pulseRoot.curR * 2
                        height: pulseRoot.curR * 2
                        radius: width / 2
                        color: "transparent"
                        border.width: 1.5
                        border.color: Qt.rgba(1, 1, 1, 0.90 * pulseRoot.ringAlpha)
                        visible: pulseRoot.curR > 2
                    }

                    // Secondary trailing inner cyber-wave ring
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.max(0, pulseRoot.curR * 2 - 44)
                        height: Math.max(0, pulseRoot.curR * 2 - 44)
                        radius: width / 2
                        color: "transparent"
                        border.width: 2
                        border.color: fxRoot.tint(fxRoot.colAccent, 0.55 * pulseRoot.ringAlpha)
                        visible: pulseRoot.curR > 26
                    }
                }
            }
        }
    }
}
