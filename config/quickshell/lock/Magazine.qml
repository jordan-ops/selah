import QtQuick
import Quickshell
import "../services" as Services
import "../brand" as Brand
import "../widgets" as Widgets

// Style "magazine" — editorial: the wallpaper stays SHARP and the
// type does the talking. Bottom-left headline block (accent rule,
// letterspaced dateline in accent, giant time, user row, pill field),
// a masthead top-right, and gradient scrims top/bottom so the type
// survives any wallpaper. The block rises/fades in on lock engage.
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

    function fileUrl(path) {
        if (path === "") return ""
        return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
    }

    // entrance: the block rises into place once per lock (the style
    // component is recreated by the surface Loader every cycle)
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

    // ——————— sharp wallpaper + gradient scrims ———————
    Image {
        anchors.fill: parent
        source: style.fileUrl(Services.Wallpapers.current)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize.width: width
        sourceSize.height: height
        onStatusChanged: if (status === Image.Error) source = ""
    }

    Rectangle {   // flatten base so gradients read consistently
        anchors.fill: parent
        color: Services.Colors.background
        opacity: 0.25
    }

    Rectangle {   // bottom scrim — under the headline block
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * 0.62
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
            GradientStop { position: 0.45; color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.35) }
            GradientStop { position: 1.0; color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.62) }
        }
    }

    Rectangle {   // top scrim — under the masthead
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: parent.height * 0.2
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.4) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
        }
    }

    // click-anywhere refocus (same contract as LockBackdrop's layer)
    MouseArea {
        anchors.fill: parent
        enabled: style.interactive
        onClicked: if (style.lock) style.lock.focusPassword()
    }

    // ——————— masthead (top-right) ———————
    Row {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 56
        anchors.topMargin: 34
        spacing: 10
        opacity: style.enter

        Brand.Mark {
            anchors.verticalCenter: parent.verticalCenter
            markSize: 22
            glow: 0.25
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            font.family: Services.Fonts.family
            text: Services.Branding.wordmark
            font.pixelSize: 13
            font.weight: Font.Bold
            font.letterSpacing: 4
            color: Services.Colors.text
        }
    }

    // ——————— headline block (bottom-left) ———————
    Item {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 72
        anchors.bottomMargin: 64
        width: 560
        height: blockCol.implicitHeight
        opacity: style.enter
        transform: Translate { y: (1 - style.enter) * 26 }

        Column {
            id: blockCol
            width: parent.width
            spacing: 14

            Rectangle {
                width: 44
                height: 3
                radius: 1.5
                color: Services.Colors.accent
            }

            Text {
                font.family: Services.Fonts.family
                text: Qt.formatDateTime(style.nowDate, "dddd, MMMM d").toUpperCase()
                font.pixelSize: 15
                font.letterSpacing: 4
                font.bold: true
                color: Services.Colors.accent
            }

            Text {
                font.family: Services.Fonts.family
                text: Qt.formatDateTime(style.nowDate, "HH:mm")
                font.pixelSize: 196
                font.weight: Font.ExtraBold
                lineHeight: 0.9
                color: Services.Colors.text
            }

            // user row — initial disc, name, greeting
            Row {
                spacing: 12

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; radius: 20
                    color: Services.Colors.surfaceContainerHighest

                    Text {
                        anchors.centerIn: parent
                        font.family: Services.Fonts.family
                        text: style.lock && style.lock.userName
                            ? style.lock.userName.charAt(0).toUpperCase() : "?"
                        font.pixelSize: 16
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
                        font.pixelSize: 15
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

            // pill field + arrow submit (Stacked's pairing)
            Row {
                spacing: 10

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
                statusWidth: 398
                horizontalAlignment: Text.AlignLeft
            }
        }
    }
}
