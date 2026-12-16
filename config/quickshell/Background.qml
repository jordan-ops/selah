import Quickshell
import Quickshell.Wayland
import QtQuick
import "./services" as Services

// Desktop wallpaper, drawn by quickshell itself — no swww/awww/hyprpaper
// daemon anywhere. Adapted from the original's background plugin
// (plugins/background/Background.qml): one full-screen window per screen
// on the compositor's Background layer, showing whatever path the
// Wallpapers service points at.
//
// State lives in ~/.local/state/quickshell/current-wallpaper (one line,
// absolute path) — written by Wallpapers.apply(), by switch-theme.sh on a
// theme switch, or by any script/`qs ipc call wallpaper set`. The
// service's FileView watches the file, so every writer converges here.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: bgWindow
        required property var modelData
        screen: modelData

        anchors { top: true; bottom: true; left: true; right: true }
        // Opaque: this GL/Wayland path has no window alpha, so a
        // transparent surface composites as black before the image loads.
        color: Services.Colors.background

        // Our hard-won lesson (kept from the original's Background.qml):
        // never park the background layer with updates disabled — the
        // surface can lose its committed buffer and leave a black desktop
        // until the shell restarts. The image is static, so correctness
        // beats the small render-loop saving.
        updatesEnabled: true

        WlrLayershell.namespace: "qs-background"
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        function fileUrl(path) {
            return path !== "" ? "file://" + path : ""
        }

        Image {
            id: baseImage
            anchors.fill: parent
            source: bgWindow.fileUrl(Services.Wallpapers.current)
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: true
            // decode cap: full-res texture is sampled every composite;
            // at or below surface size it's pixel-identical
            sourceSize.width: width
            sourceSize.height: height
        }

        Image {
            anchors.fill: parent
            source: bgWindow.fileUrl(Services.Wallpapers.previous)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            // the previous image was literally on screen a moment ago, so
            // this is a cache hit — no blank flash while base loads
            cache: true
            opacity: Services.Wallpapers.previousOpacity
            visible: source != "" && opacity > 0.001
        }

        // Desktop click ripples — adapted from Nebula (GPL-3.0): the
        // shader refracts the base wallpaper inside each ring and paints
        // an accent-lit crest over it. Hidden entirely while no ripple
        // is alive (services/Ripple.qml owns the slots), so at rest this
        // costs nothing on the GPU. `view` maps the item's UVs onto the
        // PreserveAspectCrop crop of the source texture — same math as
        // the original's viewFor(), with img.x always 0 here.
        ShaderEffect {
            id: rippleFx
            anchors.fill: parent
            visible: Services.Ripple.moving

            // only the screen the ripples were spawned on draws them —
            // the pool is global, its coordinates are per-screen
            function rip(i) {
                return Services.Ripple.monitorName === bgWindow.modelData.name
                    ? Services.Ripple.uniformFor(i)
                    : Qt.vector4d(0, 0, -1, 0)
            }

            readonly property vector2d itemSize: Qt.vector2d(width, height)
            readonly property vector4d r0: rip(0)
            readonly property vector4d r1: rip(1)
            readonly property vector4d r2: rip(2)
            readonly property vector4d r3: rip(3)
            readonly property vector4d r4: rip(4)
            readonly property vector4d r5: rip(5)
            readonly property vector4d r6: rip(6)
            readonly property vector4d r7: rip(7)
            readonly property vector4d r8: rip(8)
            readonly property vector4d r9: rip(9)
            readonly property color tint: Services.Colors.accent
            readonly property real strength: Services.Ripple.strength
            readonly property vector4d view: {
                const img = baseImage
                const nw = img.implicitWidth, nh = img.implicitHeight
                if (nw <= 0 || nh <= 0 || img.width <= 0 || img.height <= 0)
                    return Qt.vector4d(0, 0, 1, 1)
                const s = Math.max(img.width / nw, img.height / nh)
                const cx = img.width / (nw * s), cy = img.height / (nh * s)
                return Qt.vector4d((1 - cx) / 2 - img.x / img.width * cx,
                                   (1 - cy) / 2,
                                   width / img.width * cx,
                                   height / img.height * cy)
            }
            readonly property var source: baseImage
            fragmentShader: Qt.resolvedUrl("shaders/ripple.frag.qsb")
        }

        // Wallpaper-change swipe — a thin accent bar sweeps left→right
        // over the crossfade, so a theme/wallpaper switch reads as one
        // directional move instead of a fade. Declared AFTER both images
        // (and the ripple shader) so it paints on top; it has NO anchors
        // other than y/height — anchors.fill would lock x and kill the
        // sweep. Driven imperatively from Wallpapers.currentChanged
        // (previous !== "" gate skips the first-run bootstrap) over
        // Motion.medium3, the same duration the crossfade runs.
        Rectangle {
            id: swipeRect
            width: 6
            height: parent.height
            y: 0
            x: -width
            visible: opacity > 0.001
            opacity: 0
            color: Services.Colors.accent
        }

        NumberAnimation {
            id: swipeAnim
            target: swipeRect
            property: "x"
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.standardCurve
            onStopped: swipeRect.opacity = 0
        }

        Connections {
            target: Services.Wallpapers
            function onCurrentChanged() {
                if (Services.Wallpapers.previous === "" || !Services.Motion.motionOn)
                    return
                swipeAnim.stop()
                swipeAnim.from = -swipeRect.width
                swipeAnim.to = bgWindow.width
                swipeAnim.duration = Services.Motion.medium3
                swipeRect.opacity = 0.9
                swipeAnim.start()
            }
        }

        // every left-click (and drag) on the bare desktop becomes a
        // ripple. Declared last = on top of the images; it paints
        // nothing. Windows live on higher layers, so clicks over a
        // window never reach this — ripples only ever appear on the
        // true desktop. Gates (motion off / GameMode) live in spawn().
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: mouse =>
                Services.Ripple.spawn(bgWindow.modelData.name, mouse.x, mouse.y, 1)
            onPositionChanged: mouse => {
                if (pressed)
                    Services.Ripple.spawnDrag(bgWindow.modelData.name, mouse.x, mouse.y)
            }
        }

        // ——— desktop clock widget (Settings ▸ Appearance ▸ Desktop clock) ———
        // Declared AFTER the ripple so the widget gets the clicks inside
        // its own box (the ripple would otherwise fire under it), and this
        // click-away layer between the two: it only exists while the
        // widget is in edit mode, covering the whole desktop so a click
        // anywhere else closes edit mode and saves the geometry. Off by
        // default — active: false means no component at all, not a hidden
        // one.
        MouseArea {
            anchors.fill: parent
            enabled: clockLoader.item ? clockLoader.item.editMode : false
            onClicked: clockLoader.item.endEdit()
        }

        Loader {
            id: clockLoader
            anchors.fill: parent
            active: Services.Settings.clockEnabled
            source: "clock/DesktopClock.qml"
        }
    }
}
