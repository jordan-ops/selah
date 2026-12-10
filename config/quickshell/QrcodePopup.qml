// Wi-Fi join QR — a small floating card that stays above everything else.
//
// Opened from the settings app's Network page (the "Wi-Fi QR code" row)
// or straight from `qs ipc call qrcode toggle`. Draws the matrix natively
// — no terminal, no font half-blocks to mis-wrap — on a white plate with
// the standard quiet zone, sized to fit the code and nothing more.
//
// Structure follows the other overlays (CheatSheet / Overview): Variants
// over Quickshell.screens, only the screen that opened it renders, the
// exclusive keyboard grab routes Escape, clicking outside the card
// dismisses it, and the entrance is the same spring pop every surface
// in this shell uses.
import QtQuick
import Quickshell
import Quickshell.Wayland
import "./services" as Services
import "./widgets" as Widgets

Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        readonly property bool owns: Services.Qrcode.open
            && Services.Qrcode.ownerScreen !== ""
            && Services.Qrcode.ownerScreen === (modelData ? modelData.name : "")

        visible: owns
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: owns ? WlrKeyboardFocus.Exclusive
                                           : WlrKeyboardFocus.None
        WlrLayershell.namespace: "selah-qrcode"

        Item {
            id: keyHandler
            anchors.fill: parent
            focus: win.owns
            onVisibleChanged: if (visible) forceActiveFocus()
            Keys.onEscapePressed: Services.Qrcode.close()
        }

        // scrim — click anywhere outside the card to dismiss
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.45)
            opacity: win.owns ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                }
            }
            MouseArea { anchors.fill: parent; onClicked: Services.Qrcode.close() }
        }

        // ---------- the card ----------
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 300
            height: 388
            radius: 18
            clip: true
            color: Services.Colors.background
            border.width: 1
            border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
            opacity: win.owns ? 1 : 0
            scale: win.owns ? 1 : 0.88
            transformOrigin: Item.Center
            // the same spring pop every surface in this shell uses: quick
            // in, nothing bouncy, instantly readable as "a little thing
            // appeared" — exactly what a share code should be
            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                }
            }
            Behavior on scale {
                SpringAnimation {
                    spring: Services.Motion.popSpring
                    damping: Services.Motion.popDamping
                }
            }
            MouseArea { anchors.fill: parent }   // swallow clicks past the scrim

            // anchor pad for the close button
            Rectangle {
                id: closeBtn
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 12
                width: 30; height: 30; radius: 15
                color: closeMouse.containsMouse
                    ? Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                              Services.Colors.text.b, 0.12)
                    : "transparent"
                Widgets.MaterialIconSymbol {
                    anchors.centerIn: parent
                    content: "close"
                    iconSize: 16
                    customColor: Services.Colors.textMuted
                }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.Qrcode.close()
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 0

                // ---------- header: label + SSID + auth ----------
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 26
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Wi-Fi"
                        color: Services.Colors.textMuted
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 1.5
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: authT.implicitWidth + 18; height: 22; radius: 11
                        color: Services.Colors.surfaceAlt
                        Text {
                            id: authT
                            anchors.centerIn: parent
                            text: Services.Qrcode.qr ? Services.Qrcode.qr.auth : ""
                            color: Services.Colors.text
                            font.family: Services.Fonts.family
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 6
                    width: parent.width - 24
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    text: Services.Qrcode.qr ? Services.Qrcode.qr.ssid
                          : (Services.Qrcode.error || "…")
                    color: Services.Colors.text
                    font.family: Services.Fonts.family
                    font.pixelSize: 19
                    font.bold: true
                }

                // ---------- the white plate with the modules ----------
                Item {
                    id: plateWrap
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 14
                    width: 230
                    height: 230

                    Rectangle {
                        id: plate
                        anchors.fill: parent
                        radius: 10
                        color: "#ffffff"

                        readonly property int quiet: 4
                        readonly property int cells:
                            Services.Qrcode.moduleCount + 2 * plate.quiet
                        // rounded down to a whole module width, so the grid
                        // never half-shades a cell
                        readonly property int cellSize: plate.cells > 0
                            ? Math.floor((plate.width - 16) / plate.cells) : 0
                        readonly property int origin:
                            Math.floor((plate.width - plate.cells * plate.cellSize) / 2)

                        Repeater {
                            model: Services.Qrcode.moduleCount > 0
                                ? plate.cells * plate.cells : 0
                            delegate: Rectangle {
                                required property int index
                                readonly property int px: index % plate.cells
                                readonly property int py: Math.floor(index / plate.cells)
                                readonly property int mx: px - plate.quiet
                                readonly property int my: py - plate.quiet
                                readonly property bool dark:
                                    mx >= 0 && my >= 0
                                    && mx < Services.Qrcode.moduleCount
                                    && (Services.Qrcode.qr.matrix[my] || [])[mx] === 1
                                x: plate.origin + px * plate.cellSize
                                y: plate.origin + py * plate.cellSize
                                width: plate.cellSize
                                height: plate.cellSize
                                color: dark ? "#111111" : "#ffffff"
                            }
                        }
                    }

                    Text {
                        visible: Services.Qrcode.loading
                        anchors.centerIn: parent
                        text: "reading the connection …"
                        color: Services.Colors.textMuted
                        font.family: Services.Fonts.family
                        font.pixelSize: 12
                    }
                    Text {
                        visible: !Services.Qrcode.loading && Services.Qrcode.error !== ""
                        anchors.centerIn: parent
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: Services.Qrcode.error
                        color: Services.Colors.textMuted
                        font.family: Services.Fonts.family
                        font.pixelSize: 12
                    }
                }

                // ---------- footer ----------
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 14
                    text: "Scan with your phone to join"
                    color: Services.Colors.textMuted
                    font.family: Services.Fonts.family
                    font.pixelSize: 12
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 2
                    text: "stays on this machine — never sent anywhere"
                    color: Services.Colors.textMuted
                    opacity: 0.55
                    font.family: Services.Fonts.family
                    font.pixelSize: 9
                }
            }
        }
    }
}
