// Ported from Nebula's customComponents/CustomToogle.qml (GPL-3.0) — module
// imports dropped (the kit now lives beside its users in widgets/) and
// answers to widgets/Colors + widgets/SettingsConfig, which speak the ported kit's
// palette/config names from this shell's theme and store.
import Quickshell
import QtQuick

Item {
    id: root

    property bool isToggleOn: false
    property bool showIcons: true
    property bool autoToggle: true
    property color activeTrackColor: Colors.primary
    property color inactiveTrackColor: Colors.surfaceContainerHighest
    property color outlineColor: Colors.outline
    property color activeHandleColor: Colors.primaryText
    property color inactiveHandleColor: Colors.outline
    property color activeIconColor: Colors.primary
    property color inactiveIconColor: Colors.surfaceContainerHighest
    signal toggled(bool state)

    implicitHeight: 32
    implicitWidth: root.height * 52 / 32

    readonly property real _s: root.height / 32

    readonly property real _handleSize: toggleArea.pressed ? 28 * root._s
                                      : root.isToggleOn ? 24 * root._s
                                      : 16 * root._s

    readonly property var _standard: [0.2, 0.0, 0.0, 1.0, 1, 1]

    property real _handleCenter: root.isToggleOn
        ? root.width - 16 * root._s
        : 16 * root._s

    Behavior on _handleCenter {
        NumberAnimation {
            duration: M3Motion.effects.defaultDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root._standard
        }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: root.isToggleOn ? root.activeTrackColor : root.inactiveTrackColor

        border.width: root.isToggleOn ? 0 : 2 * root._s
        border.color: root.outlineColor

        Behavior on color {
            ColorAnimation {
                duration: M3Motion.effects.defaultDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root._standard // Nebula port: one curve for the whole toggle
            }
        }
        Behavior on border.width {
            NumberAnimation {
                duration: M3Motion.effects.defaultDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root._standard // Nebula port: 230ms, same curve
            }
        }

        MouseArea {
            id: toggleArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                const next = !root.isToggleOn
                if (root.autoToggle) root.isToggleOn = next
                root.toggled(next)
            }
        }

        // M3 hover/press state halo around the handle
        Rectangle {
            width: 38 * root._s
            height: 38 * root._s
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: root._handleCenter - width / 2
            color: root.isToggleOn ? root.activeTrackColor : root.outlineColor
            opacity: toggleArea.pressed ? 0.16 : (toggleArea.containsMouse ? 0.10 : 0)
            Behavior on opacity {
                NumberAnimation { duration: M3Motion.effects.fastDuration }
            }
        }

        Rectangle {
            id: handle
            anchors.verticalCenter: parent.verticalCenter
            width: root._handleSize
            height: root._handleSize
            radius: width / 2
            x: root._handleCenter - width / 2
            color: root.isToggleOn ? root.activeHandleColor : root.inactiveHandleColor

            Behavior on width {
                NumberAnimation {
                    duration: M3Motion.effects.defaultDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root._standard
                }
            }
            Behavior on color {
                ColorAnimation {
                    duration: M3Motion.effects.defaultDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M3Motion.effects.curve
                }
            }

            MaterialIconSymbol {
                anchors.centerIn: parent
                visible: root.showIcons
                content: root.isToggleOn ? "check" : "close"
                iconSize: 16 * root._s
                fill: 1
                customColor: root.isToggleOn ? root.activeIconColor
                                             : root.inactiveIconColor
            }
        }
    }
}
