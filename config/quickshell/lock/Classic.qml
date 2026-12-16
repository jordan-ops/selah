import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// Style "classic" — the original centered column, revamped: oversized
// clock + letterspaced date over a centred user row and the pill
// field. Elements stagger up into place on lock engage (the style
// component is recreated by the surface Loader every cycle).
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

    // entrance clock for the stagger (0→1, emphasized decelerate)
    property real enter: 0
    Component.onCompleted: enterAnim.start()
    NumberAnimation {
        id: enterAnim
        target: style
        property: "enter"
        to: 1
        duration: Services.Motion.emphasizedEnter
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Services.Motion.emphasizedDecelerate
    }
    function stag(delay) { return Math.min(1, Math.max(0, style.enter * 2.4 - delay)) }

    LockBackdrop {
        lock: style.lock
        interactive: style.interactive
    }

    Column {
        anchors.centerIn: parent
        width: 460
        spacing: 12

        Text {
            font.family: Services.Fonts.family
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(style.nowDate, "HH:mm")
            font.pixelSize: 150
            font.weight: Font.ExtraBold
            color: Services.Colors.text
            opacity: style.stag(0)
            transform: Translate { y: (1 - style.stag(0)) * 16 }
        }

        Text {
            font.family: Services.Fonts.family
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(style.nowDate, "dddd, MMMM d").toUpperCase()
            font.pixelSize: 13
            font.letterSpacing: 3
            font.bold: true
            color: Services.Colors.textMuted
            opacity: style.stag(0.3)
            transform: Translate { y: (1 - style.stag(0.3)) * 14 }
        }

        Item { width: 1; height: 30 }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            opacity: style.stag(0.55)
            transform: Translate { y: (1 - style.stag(0.55)) * 14 }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 36; height: 36; radius: 18
                color: Services.Colors.surfaceContainerHighest

                Text {
                    anchors.centerIn: parent
                    font.family: Services.Fonts.family
                    text: style.lock && style.lock.userName
                        ? style.lock.userName.charAt(0).toUpperCase() : "?"
                    font.pixelSize: 15
                    font.bold: true
                    color: Services.Colors.accent
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    font.family: Services.Fonts.family
                    text: style.lock ? style.lock.userName : ""
                    font.pixelSize: 14
                    font.bold: true
                    color: Services.Colors.text
                }

                Text {
                    font.family: Services.Fonts.family
                    text: style.greeting
                    font.pixelSize: 11
                    color: Services.Colors.textMuted
                }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            opacity: style.stag(0.8)
            transform: Translate { y: (1 - style.stag(0.8)) * 14 }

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
            opacity: style.stag(0.8)
        }
    }
}
