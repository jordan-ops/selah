import QtQuick
import QtQuick.Effects
import Quickshell
import "../services" as Services
import "../widgets" as Widgets
import "../widgets/shapes" as MaterialShapes
import "../widgets/shapes/material-shapes.js" as MaterialShapeFn

// Style "minimal" → STACKED (replaced by request, 2026-12): giant
// stacked HH/MM digits in a 2×2 block on the left — diagonal digits in
// the theme text colour, the other diagonal in accent — letterspaced
// date, user row, and a pill password field with a separate arrow
// submit pill. The live wallpaper rides sharp inside a scalloped
// Material "cookie" blob on the right, over the shared blurred
// backdrop. Top corners carry a live status cluster (left) and the
// now-playing pill (right).
//
// The settings preview instantiates this same component scaled down
// from the real screen size, binding the mock lock (userName/now/…),
// so what the preview shows is what the lock draws.
Item {
    id: style
    anchors.fill: parent

    property var lock: null
    property bool interactive: true
    readonly property string exitMode: "fade"

    function focusField() { field.forceFocus() }

    // gentle rise/fade entrance (LockScreen plays the reverse on
    // unlock via exitMode "fade"); staggered across the clusters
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

    readonly property date nowDate: lock && lock.now ? lock.now : new Date()
    readonly property string hhmm: Qt.formatDateTime(nowDate, "HHmm")
    readonly property string greeting: {
        const h = nowDate.getHours()
        return h < 5 ? "Good night"
            : h < 12 ? "Good morning"
            : h < 18 ? "Good afternoon" : "Good evening"
    }
    readonly property string dateLine:
        Qt.formatDateTime(nowDate, "dddd, MMMM d").toUpperCase()

    function fileUrl(path) {
        if (path === "") return ""
        return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
    }

    LockBackdrop {
        lock: style.lock
        interactive: style.interactive
    }

    // ——————— top-left status cluster ———————
    Row {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 48
        anchors.topMargin: 30
        spacing: 16
        opacity: style.stag(0)
        transform: Translate { y: (1 - style.stag(0)) * 10 }

        Text {
            visible: Services.Weather.ok
            font.family: Services.Fonts.family
            anchors.verticalCenter: parent.verticalCenter
            text: Math.round(Services.Weather.tempNum) + "°"
            font.pixelSize: 12
            color: Services.Colors.textMuted
        }

        Row {
            visible: Services.Battery.hasBattery
            spacing: 5
            Widgets.MaterialIconSymbol {
                anchors.verticalCenter: parent.verticalCenter
                content: "battery_full"
                iconSize: 16
                customColor: Services.Colors.textMuted
            }
            Text {
                font.family: Services.Fonts.family
                anchors.verticalCenter: parent.verticalCenter
                text: Services.Battery.percent + "%"
                font.pixelSize: 12
                color: Services.Colors.textMuted
            }
        }

        Row {
            spacing: 5
            Widgets.MaterialIconSymbol {
                anchors.verticalCenter: parent.verticalCenter
                content: Services.Network.iconName
                iconSize: 15
                customColor: Services.Colors.textMuted
            }
            Text {
                font.family: Services.Fonts.family
                anchors.verticalCenter: parent.verticalCenter
                text: Services.Network.connected ? Services.Network.name : "Offline"
                font.pixelSize: 12
                color: Services.Colors.textMuted
                elide: Text.ElideRight
                width: Math.min(implicitWidth, 180)
            }
        }

        Row {
            visible: Services.Notifications.history.length > 0
            spacing: 5
            Widgets.MaterialIconSymbol {
                anchors.verticalCenter: parent.verticalCenter
                content: "notifications"
                iconSize: 15
                customColor: Services.Colors.textMuted
            }
            Text {
                font.family: Services.Fonts.family
                anchors.verticalCenter: parent.verticalCenter
                text: Services.Notifications.history.length
                font.pixelSize: 12
                color: Services.Colors.textMuted
            }
        }
    }

    // ——————— top-right cluster: now-playing pill + power circles ———————
    Row {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 48
        anchors.topMargin: 24
        spacing: 10
        opacity: style.stag(0.15)
        transform: Translate { y: (1 - style.stag(0.15)) * 10 }

    Rectangle {
        visible: Services.Media.hasPlayer
        width: npRow.implicitWidth + 20
        height: 44
        radius: 22
        color: Services.Colors.surfaceContainerHighest

        Row {
            id: npRow
            anchors.centerIn: parent
            spacing: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 28; height: 28; radius: 14
                color: Services.Colors.surfaceContainer
                clip: true

                Image {
                    anchors.fill: parent
                    source: Services.Media.artUrl
                    visible: Services.Media.artUrl !== ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                }
                Widgets.MaterialIconSymbol {
                    anchors.centerIn: parent
                    visible: Services.Media.artUrl === ""
                    content: "music_note"
                    iconSize: 16
                    customColor: Services.Colors.accent
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Text {
                    font.family: Services.Fonts.family
                    text: Services.Media.title
                    font.pixelSize: 11
                    font.bold: true
                    color: Services.Colors.text
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 170)
                }
                Text {
                    font.family: Services.Fonts.family
                    text: Services.Media.artist
                    font.pixelSize: 9
                    color: Services.Colors.textMuted
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 170)
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 30; height: 30; radius: 15
                color: Services.Colors.accent
                scale: npMa.pressed ? 0.9 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Widgets.MaterialIconSymbol {
                    anchors.centerIn: parent
                    content: Services.Media.playing ? "pause" : "play_arrow"
                    iconSize: 18
                    fill: 1
                    customColor: Services.Colors.primaryText
                }

                MouseArea {
                    id: npMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.Media.togglePlay()
                }
            }
        }
    }

    // power circles — suspend / reboot / power off, the reference
    // lockscreen's top-right cluster; logind handles them for the
    // local session, and suspend lands back on this very screen
    Repeater {
        model: [
            { icon: "bedtime",            cmd: "suspend" },
            { icon: "restart_alt",        cmd: "reboot" },
            { icon: "power_settings_new", cmd: "poweroff" }
        ]

        delegate: Rectangle {
            required property var modelData
            width: 44
            height: 44
            radius: 22
            color: Services.Colors.surfaceContainerHighest
            scale: pwrMa.pressed ? 0.92 : 1

            Behavior on scale {
                SpringAnimation {
                    spring: Services.Motion.popSpring
                    damping: Services.Motion.popDamping
                }
            }

            Widgets.MaterialIconSymbol {
                anchors.centerIn: parent
                content: modelData.icon
                iconSize: 20
                customColor: Services.Colors.text
            }

            MouseArea {
                id: pwrMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached(["systemctl", modelData.cmd])
            }
        }
    }
    }

    // ——————— scalloped wallpaper blob (right) ———————
    Item {
        id: blob
        anchors.right: parent.right
        anchors.rightMargin: 72
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(660, parent.height * 0.62)
        height: width
        opacity: style.stag(0.3)
        scale: 0.94 + 0.06 * style.stag(0.3)

        // white cookie-blob copy, rendered to a texture for the mask
        // (the ShapeWidget pattern) — the photo is clipped by it
        Item {
            id: blobMaskItem
            anchors.fill: parent
            visible: false

            MaterialShapes.ShapeCanvas {
                anchors.fill: parent
                roundedPolygon: MaterialShapeFn.getCookie12Sided()
                color: "white"
            }
        }

        ShaderEffectSource {
            id: blobMaskTex
            width: blob.width
            height: blob.height
            textureSize: Qt.size(Math.ceil(blob.width), Math.ceil(blob.height))
            sourceItem: blobMaskItem
            hideSource: true
            live: true
        }

        Image {
            anchors.fill: parent
            source: style.fileUrl(Services.Wallpapers.current)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: Math.ceil(blob.width)
            sourceSize.height: Math.ceil(blob.height)

            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: blobMaskTex
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
        }
    }

    // ——————— left column: stacked digits · date · user · prompt ———————
    Column {
        anchors.left: parent.left
        anchors.leftMargin: 64
        anchors.top: parent.top
        anchors.topMargin: 96
        spacing: 18
        opacity: style.stag(0.15)
        transform: Translate { y: (1 - style.stag(0.15)) * 18 }

        // 2×2 digit block — diagonal pairs swap text/accent
        Grid {
            columns: 2
            spacing: 0

            Repeater {
                model: (style.hhmm || "0000").split("")

                delegate: Text {
                    required property string modelData
                    required property int index
                    text: modelData
                    font.family: Services.Fonts.family
                    font.pixelSize: 188
                    font.weight: Font.ExtraBold
                    lineHeight: 0.82
                    color: (index === 0 || index === 3)
                        ? Services.Colors.text : Services.Colors.accent
                }
            }
        }

        Text {
            font.family: Services.Fonts.family
            text: style.dateLine
            font.pixelSize: 15
            font.letterSpacing: 4
            color: Services.Colors.textMuted
        }

        Item { width: 1; height: 26 }

        // user row — initial disc, name, greeting
        Row {
            spacing: 12

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 42; height: 42; radius: 21
                color: Services.Colors.surfaceContainerHighest

                Text {
                    anchors.centerIn: parent
                    font.family: Services.Fonts.family
                    text: style.lock && style.lock.userName
                        ? style.lock.userName.charAt(0).toUpperCase() : "?"
                    font.pixelSize: 17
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

        // pill field + arrow submit
        Row {
            spacing: 10

            AuthField {
                id: field
                lock: style.lock
                interactive: style.interactive
                fieldWidth: 300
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
            statusWidth: 358
            horizontalAlignment: Text.AlignLeft
        }
    }
}
