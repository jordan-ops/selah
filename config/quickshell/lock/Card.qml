import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// Style "card" — the prompt boxed into one frosted panel in the middle
// of the screen, revamped: the panel springs in (scale + fade, the
// pill-morph language) while its contents stagger up inside it.
// Panel fill is Colors.panel (themed background at the "Panel
// transparency" alpha), so the blurred wallpaper reads through it.
Item {
    id: style
    anchors.fill: parent

    property var lock: null
    property bool interactive: true
    readonly property string exitMode: "fade"

    function focusField() { field.forceFocus() }

    readonly property date nowDate: lock && lock.now ? lock.now : new Date()
    readonly property string greeting: {
        const h = nowDate.getHours()
        return h < 5 ? "Good night"
            : h < 12 ? "Good morning"
            : h < 18 ? "Good afternoon" : "Good evening"
    }

    // card entrance: spring on `enter` drives scale+opacity; inner
    // elements stagger off the same 0→1 ramp
    property real enter: 0
    Component.onCompleted: enterAnim.start()
    SpringAnimation {
        id: enterAnim
        target: style
        property: "enter"
        to: 1
        spring: Services.Motion.spatialFastSpring
        damping: Services.Motion.spatialFastDamping
    }
    function stag(delay) { return Math.min(1, Math.max(0, style.enter * 2.4 - delay)) }

    LockBackdrop {
        lock: style.lock
        interactive: style.interactive
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: 560
        height: content.height + 76
        radius: 28
        color: Services.Colors.panel
        border.width: 1
        border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
        scale: 0.94 + 0.06 * style.enter
        opacity: style.enter

        Column {
            id: content
            anchors.centerIn: parent
            width: 460
            spacing: 12

            Text {
                font.family: Services.Fonts.family
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDateTime(style.nowDate, "HH:mm")
                font.pixelSize: 76
                font.weight: Font.ExtraBold
                color: Services.Colors.text
                opacity: style.stag(0.15)
                transform: Translate { y: (1 - style.stag(0.15)) * 12 }
            }

            Text {
                font.family: Services.Fonts.family
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDateTime(style.nowDate, "dddd, MMMM d").toUpperCase()
                font.pixelSize: 12
                font.letterSpacing: 3
                font.bold: true
                color: Services.Colors.textMuted
                opacity: style.stag(0.4)
                transform: Translate { y: (1 - style.stag(0.4)) * 12 }
            }

            Item { width: 1; height: 10 }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64
                height: 64
                radius: 32
                color: Services.Colors.accent
                opacity: style.stag(0.6)
                transform: Translate { y: (1 - style.stag(0.6)) * 12 }

                Text {
                    anchors.centerIn: parent
                    font.family: Services.Fonts.family
                    text: style.lock && style.lock.userName
                        ? style.lock.userName.charAt(0).toUpperCase() : "?"
                    font.pixelSize: 26
                    font.weight: Font.Bold
                    color: Services.Colors.primaryText
                }
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 1
                opacity: style.stag(0.75)
                transform: Translate { y: (1 - style.stag(0.75)) * 12 }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Services.Fonts.family
                    text: style.lock ? style.lock.userName : ""
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Services.Colors.text
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Services.Fonts.family
                    text: style.greeting
                    font.pixelSize: 11
                    color: Services.Colors.textMuted
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                opacity: style.stag(0.95)
                transform: Translate { y: (1 - style.stag(0.95)) * 12 }

                AuthField {
                    id: field
                    lock: style.lock
                    interactive: style.interactive
                    fieldWidth: 340
                    fieldRadius: 24
                }

                Rectangle {
                    width: 48; height: 48; radius: 24
                    color: Services.Colors.surfaceContainerHighest
                    scale: submitMa.pressed ? 0.92 : 1

                    Behavior on scale {
                        SpringAnimation {
                            spring: Services.Motion.popSpring
                            damping: Services.Motion.popDamping
                        }
                    }

                    Widgets.MaterialIconSymbol {
                        anchors.centerIn: parent
                        content: "arrow_forward"
                        iconSize: 20
                        customColor: Services.Colors.text
                    }

                    MouseArea {
                        id: submitMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: field.submitCurrent()
                    }
                }
            }

            AuthStatus {
                lock: style.lock
                anchors.horizontalCenter: parent.horizontalCenter
                statusWidth: 398
                opacity: style.stag(0.95)
            }
        }
    }
}
