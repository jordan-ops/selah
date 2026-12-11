import QtQuick
import "../services" as Services

Rectangle {
    id: root
    width: 280
    height: 380
    radius: 20  // Nebula port
    // In-pill card now (was a standalone popup window): tonal surface +
    // hairline outline, the mediaCard language — `background` would vanish
    // into the pill, which is exactly the background color.
    color: Services.Colors.surfaceContainerHigh
    border.width: 1
    border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)

    Column {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        Row {
            width: parent.width
            Text {
                font.family: Services.Fonts.family
                text: "Updates"
                font.pixelSize: 14
                font.bold: true
                color: Services.Colors.text
            }
            Item { width: parent.width - 190; height: 1 }
            Text {
                font.family: Services.Fonts.family
                text: "Refresh"
                font.pixelSize: 11
                color: Services.Colors.accent
                scale: refreshMa.pressed ? 0.92 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                MouseArea { id: refreshMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.Updates.refresh() }
            }
        }

        Text {
            font.family: Services.Fonts.family
            text: Services.Updates.count + (Services.Updates.count === 1 ? " update available" : " updates available")
            font.pixelSize: 12
            color: Services.Colors.text_muted
        }

        ListView {
            width: parent.width
            height: parent.height - 110
            clip: true
            spacing: 6
            model: Services.Updates.packages

            Text {
                font.family: Services.Fonts.family
                anchors.centerIn: parent
                visible: Services.Updates.packages.length === 0
                text: "Up to date"
                font.pixelSize: 12
                color: Services.Colors.text_muted
            }

            delegate: Rectangle {
                required property var modelData
                width: parent.width
                height: 44
                radius: 12
                color: Services.Colors.surfaceContainerHighest

                Column {
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    Row {
                        spacing: 6
                        Text { font.family: Services.Fonts.family; text: modelData.name; font.pixelSize: 12; color: Services.Colors.text }
                        Text {
                            font.family: Services.Fonts.family
                            visible: modelData.aur
                            text: "AUR"
                            font.pixelSize: 9
                            color: Services.Colors.accent
                        }
                    }
                    Text {
                        font.family: Services.Fonts.family
                        text: modelData.oldVersion + " → " + modelData.newVersion
                        font.pixelSize: 10
                        color: Services.Colors.text_muted
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 34
            radius: 17
            visible: Services.Updates.count > 0
            color: Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g, Services.Colors.accent.b,
                          updMa.containsMouse ? 0.28 : 0.18)
            scale: updMa.pressed ? 0.94 : 1

            Behavior on color {
                ColorAnimation {
                    duration: Services.Motion.effectsFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.standardCurve
                }
            }
            Behavior on scale {
                SpringAnimation {
                    spring: Services.Motion.popSpring
                    damping: Services.Motion.popDamping
                }
            }

            Text {
                font.family: Services.Fonts.family
                anchors.centerIn: parent
                text: "Update All"
                font.pixelSize: 12
                color: Services.Colors.accent
            }
            MouseArea {
                id: updMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Services.Updates.upgradeAll()
            }
        }
    }
}
