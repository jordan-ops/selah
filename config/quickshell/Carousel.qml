// 3D carousel workspace switcher — SUPER + TAB (`qs ipc call carousel toggle`).
//
// A panoramic row the viewer sits at the centre of: the centred workspace
// faces you full-size with a glowing bezel, its neighbours keep that exact
// size but sit a card-and-a-gap away, so only their inner sliver shows at
// the screen edge — the ring continues past your field of view. Every
// panel carries the same curved-screen warp (shaders/carousel.frag) so flat
// captures read as one continuous panoramic monitor. Screenshots come from Services.Carousel's cache
// (see its header for the grim timing rules); a card with no cached frame
// falls back to the same schematic the overview draws — themed window
// rectangles at their true on-screen positions.
//
// Structure follows the other overlays (Overview/CheatSheet): a Variants over
// Quickshell.screens where only the screen that opened it renders, so exactly
// one surface ever claims WlrKeyboardFocus.Exclusive. Services.Carousel owns
// state and capture; this file only draws it.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "./services" as Services

Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        readonly property bool owns: Services.Carousel.open
            && Services.Carousel.ownerScreen !== ""
            && Services.Carousel.ownerScreen === (modelData ? modelData.name : "")

        property bool windowVisible: false
        visible: windowVisible
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: owns ? WlrKeyboardFocus.Exclusive
                                           : WlrKeyboardFocus.None
        WlrLayershell.namespace: "selah-carousel"

        onOwnsChanged: {
            if (owns) {
                exitTimer.stop()
                windowVisible = true
            } else {
                exitTimer.restart()
            }
        }
        Timer {
            id: exitTimer
            interval: Math.max(Services.Motion.effects, Services.Motion.emphasizedExit) + 60
            onTriggered: if (!win.owns) win.windowVisible = false
        }

        // Panoramic geometry, measured off the reference layout
        // (Pictures/Screenshots/2026-12-02_15-30-53.png): the centred card
        // is 55% of the screen wide, and a clear GAP of ~9% of the screen
        // separates it from each neighbour. stepX = cardW + gap therefore
        // parks a neighbour's inner edge 9% past the centre card, leaving
        // only its inner ~13% on screen — the ring keeps going past your
        // field of view instead of crowding the centre card.
        readonly property real cardH: Math.min(width * 0.55 * 9 / 16, height * 0.57)
        readonly property real cardW: cardH * 16 / 9
        readonly property real gap: width * 0.092
        readonly property real stepX: cardW + gap             // per ring step
        readonly property int n: Services.Carousel.count

        // signed shortest delta from the centred card, in ring steps
        function delta(i) {
            let d = i - Services.Carousel.sel
            const n = win.n
            if (n > 0) {
                if (d > n / 2) d -= n
                if (d < -n / 2) d += n
            }
            return d
        }

        // ---- keyboard: ← → turn, ↵ go, esc back, G grid ----
        Item {
            id: keyHandler
            anchors.fill: parent
            focus: win.owns
            onVisibleChanged: if (visible) forceActiveFocus()

            Keys.onEscapePressed: Services.Carousel.close()
            Keys.onLeftPressed:   Services.Carousel.turn(-1)
            Keys.onRightPressed:  Services.Carousel.turn(1)
            Keys.onReturnPressed: Services.Carousel.activate()
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_G) {
                    e.accepted = true
                    Services.Carousel.close()
                    Services.Overview.toggle()   // G grid — the floor plan
                }
            }
        }

        // ---- scrim: click anywhere off a card dismisses ----
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.62)
            opacity: win.owns ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Services.Carousel.close()
                // wheel turns the ring like ← →
                onWheel: (w) => Services.Carousel.turn(w.angleDelta.y > 0 ? -1 : 1)
            }
        }

        // ---- the ring ----
        Item {
            id: ring
            anchors.fill: parent
            opacity: win.owns ? 1 : 0
            scale: win.owns ? 1 : 0.94
            transformOrigin: Item.Center
            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                }
            }
            Behavior on scale {
                SpringAnimation {
                    spring: Services.Motion.spatialFastSpring
                    damping: Services.Motion.spatialFastDamping
                }
            }

            Repeater {
                model: Services.Carousel.workspaces

                delegate: Item {
                    id: slot
                    required property var modelData
                    required property int index
                    readonly property var ws: modelData
                    readonly property real d: win.delta(slot.index)
                    readonly property bool centred: d === 0
                    readonly property var shot: Services.Carousel.shots[slot.ws.id]

                    width: win.cardW
                    height: win.cardH
                    z: Math.round(100 - Math.abs(d) * 10)   // centre paints last
                    opacity: win.owns
                        ? Math.max(0, 1 - Math.abs(d) * 0.15) : 0
                    // every card is the centred card's size; stepX throws a
                    // neighbour cardW + gap away, so its far half runs off
                    // screen and only the inner sliver stays in view
                    x: ring.width / 2 - width / 2 + slot.d * win.stepX
                    y: ring.height / 2 - height / 2

                    Behavior on x {
                        SpringAnimation {
                            spring: Services.Motion.spatialSpring
                            damping: Services.Motion.spatialDamping
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation {
                            duration: Services.Motion.effects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.emphasizedDecelerate
                        }
                    }

                    // halo: accent glow AROUND the centred frame. It must
                    // live OUTSIDE the warped card below — a layer texture is
                    // item-sized, so a glow inside it would be clipped flat.
                    // (MultiEffect blur — same pattern as GiantClock's halo)
                    Rectangle {
                        id: halo
                        anchors.fill: parent
                        anchors.margins: -7
                        radius: 20
                        color: "transparent"
                        border.width: 7
                        border.color: Services.Colors.accent
                        opacity: slot.centred ? 0.85 : 0
                        layer.enabled: opacity > 0
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            autoPaddingEnabled: true
                            blurEnabled: true
                            blur: 0.7
                            blurMax: 32
                            shadowEnabled: false
                        }
                        Behavior on opacity { NumberAnimation { duration: Services.Motion.effects } }
                    }

                    // ---- bezel: glowing frame on the centred card ----
                    // The layer+shader on the bezel warps BEZEL and screen
                    // content together; the halo above stays outside it so its
                    // glow isn't clipped by the item-sized layer texture.
                    Rectangle {
                        id: bezel
                        anchors.fill: parent
                        radius: 14
                        color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.85)
                        border.width: slot.centred ? 3 : 1
                        border.color: slot.centred
                            ? Services.Colors.accent
                            : Qt.rgba(Services.Colors.low.r, Services.Colors.low.g,
                                      Services.Colors.low.b, 0.55)

                        // curved-screen warp (bezel + content as one texture)
                        layer.enabled: true
                        layer.smooth: true
                        layer.effect: ShaderEffect {
                            property real curvature: 0.30
                            property real focusAmt: 1   // full panoramic bow on every card
                            fragmentShader: Qt.resolvedUrl("shaders/carousel.frag.qsb")
                        }

                        Behavior on border.color {
                            ColorAnimation {
                                duration: Services.Motion.effectsFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.standardCurve
                            }
                        }

                        // ---- screen content ----
                        Item {
                            id: screen
                            anchors.fill: parent
                            anchors.margins: 5
                            clip: true

                            // cached capture — fades in when the frame lands
                            Image {
                                id: shot
                                anchors.fill: parent
                                source: slot.shot
                                    ? "file://" + slot.shot.path
                                      + "?" + slot.shot.seq    // bust decode cache
                                    : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Services.Motion.effects
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                    }
                                }
                            }

                            // fallback: schematic floor-plan of the workspace
                            // (true window positions, themed — same rules as
                            // the overview, scaled to this card)
                            Item {
                                anchors.fill: parent
                                opacity: shot.status === Image.Ready ? 0 : 1
                                Behavior on opacity { NumberAnimation { duration: Services.Motion.effects } }

                                readonly property real k: width
                                    / Math.max(1, slot.ws.stripW)

                                Rectangle {
                                    anchors.fill: parent
                                    color: Services.Colors.surface
                                }
                                Repeater {
                                    model: slot.ws.windows
                                    delegate: Rectangle {
                                        required property var modelData
                                        x: (modelData.x - slot.ws.stripLeft) * screen.k
                                        y: (modelData.y - slot.ws.stripTop) * screen.k
                                        width:  Math.max(16, modelData.w * screen.k)
                                        height: Math.max(12, modelData.h * screen.k)
                                        radius: 6
                                        color: modelData.address === Services.Overview.focusedAddress
                                            ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g,
                                                      Services.Colors.accent.b, 0.85)
                                            : Qt.rgba(Services.Colors.surfaceAlt.r, Services.Colors.surfaceAlt.g,
                                                      Services.Colors.surfaceAlt.b, 0.8)
                                        border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
                                        border.width: 1
                                    }
                                }
                            }

                            // click the centred card → go; a neighbour → centre it
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: slot.centred
                                    ? Services.Carousel.activate()
                                    : Services.Carousel.select(slot.index)
                            }
                        }
                    }
                }
            }

            // ---- caption under the centred card: "1  kitty • here" ----
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.max(70, parent.height * 0.09)
                spacing: 4
                opacity: win.owns && win.n > 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effects } }

                readonly property var ws: win.n > 0
                    ? Services.Carousel.workspaces[
                          ((Services.Carousel.sel % win.n) + win.n) % win.n]
                    : null

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: parent.ws ? String(parent.ws.name ?? parent.ws.id) : ""
                    font.family: Services.Fonts.family
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                    color: Services.Colors.accent
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: win.width * 0.5
                    text: {
                        const ws = parent.ws
                        if (!ws || ws.windows.length === 0) return "empty"
                        const seen = []
                        for (const w of ws.windows)
                            if (w.cls && seen.indexOf(w.cls) < 0) seen.push(w.cls)
                        return seen.slice(0, 3).join("  •  ")
                            + (seen.length > 3 ? "  …" : "")
                    }
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Services.Fonts.family
                    font.pixelSize: 14
                    color: Services.Colors.textMuted
                }
            }

            // ---- hint bar: ← → turn  ↵ go  esc back  G grid ----
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 22
                spacing: 34
                opacity: win.owns ? 0.8 : 0
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effects } }

                Repeater {
                    model: [
                        ["←  →", "turn"],
                        ["↵", "go"],
                        ["esc", "back"],
                        ["G", "grid"]
                    ]
                    delegate: Row {
                        required property var modelData
                        spacing: 7
                        Text {
                            text: modelData[0]
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Services.Colors.text
                        }
                        Text {
                            text: modelData[1]
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            color: Services.Colors.textMuted
                        }
                    }
                }
            }
        }
    }
}
