import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// Style "center" — the quiet one: blurred wallpaper backdrop, ONE
// huge clock dead-centre, nothing else in view. The password pill only
// materialises once you start typing (the hidden input already holds
// focus, so the first keystroke lands AND reveals it); below the
// clock sits the fingerprint button — pulsing while the reader
// scans, click it to restart the stack after a timeout/exhaustion.
//
// This style is pure centre morph in both directions: on lock the
// whole surface GROWS IN from the screen centre (LockScreen's
// enterAnim, the exact reverse of the exit), and on unlock it shrinks
// back to the centre before the protocol unlock lands.
Item {
    id: style
    anchors.fill: parent

    property var lock: null
    property bool interactive: true
    readonly property string exitMode: "shrink"

    function focusField() { field.forceActiveFocus() }

    readonly property date nowDate: lock && lock.now ? lock.now : new Date()
    // NOTE: authHint deliberately NOT part of revealed — the hint is
    // non-empty whenever the reader scans ("Touch the fingerprint
    // reader"), which popped the field in immediately on every real
    // lock. The pulsing button IS the affordance; the hint text only
    // matters once the field is up.
    readonly property bool revealed: field.text.length > 0
        || !!(lock && (lock.authenticatingPassword
                       || lock.failureMessage.length > 0))

    LockBackdrop {
        lock: style.lock
        interactive: style.interactive
    }

    // resting position is dead-centre — also the shrink/grow pivot
    // (LockScreen scales the surface about its centre)
    Column {
        anchors.centerIn: parent
        spacing: 20

        // ——————— the clock ———————
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                font.family: Services.Fonts.family
                text: Qt.formatDateTime(style.nowDate, "HH:mm")
                font.pixelSize: 172
                font.weight: Font.ExtraBold
                color: Services.Colors.text
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                font.family: Services.Fonts.family
                text: Qt.formatDateTime(style.nowDate, "dddd, MMMM d").toUpperCase()
                font.pixelSize: 15
                font.letterSpacing: 5
                color: Services.Colors.textMuted
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: style.lock && style.lock.userName !== ""
                font.family: Services.Fonts.family
                text: style.lock ? style.lock.userName : ""
                font.pixelSize: 13
                color: Services.Colors.textMuted
                opacity: 0.75
            }
        }

        // ——————— fingerprint button ———————
        // pulsing ring while the reader scans; click (re)starts the
        // stack — idle, after a timeout, or after exhaustion
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 64
            height: 64
            radius: 32
            visible: !!(style.lock && style.lock.fingerprintAvailable)
            color: fpMa.containsMouse
                ? Services.Colors.surfaceContainerHighest
                : Services.Colors.surfaceContainerHigh
            scale: fpMa.pressed ? 0.94 : 1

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

            // scan pulse ring
            Rectangle {
                id: pulseRing
                anchors.fill: parent
                radius: 32
                color: "transparent"
                border.width: 2
                border.color: Services.Colors.accent
                visible: !!(style.lock && style.lock.fingerprintActive)

                ParallelAnimation on scale {
                    loops: Animation.Infinite
                    running: pulseRing.visible && Services.Motion.motionOn
                    NumberAnimation { to: 1.45; duration: Services.Motion.medium3; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                }
                ParallelAnimation on opacity {
                    loops: Animation.Infinite
                    running: pulseRing.visible && Services.Motion.motionOn
                    NumberAnimation { from: 0.7; to: 0; duration: Services.Motion.medium3; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                }
            }

            Widgets.MaterialIconSymbol {
                anchors.centerIn: parent
                content: "fingerprint"
                iconSize: 34
                customColor: style.lock && style.lock.fingerprintActive
                    ? Services.Colors.accent
                    : style.lock && style.lock.fingerprintExhausted
                      ? Services.Colors.textMuted
                      : Services.Colors.text
            }

            MouseArea {
                id: fpMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                enabled: style.interactive
                onClicked: if (style.lock && style.lock.retryFingerprint) style.lock.retryFingerprint()
            }
        }

        // ——————— password pill (revealed by typing) ———————
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            opacity: style.revealed ? 1 : 0
            visible: opacity > 0.01
            scale: style.revealed ? 1 : 0.96

            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effectsFast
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

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 340
                height: 48
                radius: 24
                color: Services.Colors.surfaceContainerHighest
                border.width: field.activeFocus ? 1.5 : 1
                border.color: (style.lock && style.lock.failureMessage.length > 0)
                    ? Services.Colors.critical
                    : field.activeFocus ? Services.Colors.accent
                    : Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
                              Services.Colors.outlineVariant.b, 0.35)

                Behavior on border.color {
                    ColorAnimation {
                        duration: Services.Motion.short3
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.standardCurve
                    }
                }

                TextInput {
                    id: field
                    font.family: Services.Fonts.family
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    verticalAlignment: TextInput.AlignVCenter
                    color: Services.Colors.text
                    selectionColor: Services.Colors.accent
                    selectedTextColor: Services.Colors.primaryText
                    font.pixelSize: 15
                    echoMode: TextInput.Password
                    passwordCharacter: "●"
                    clip: true
                    enabled: style.interactive && style.lock
                        && style.lock.lockRequested && !style.lock.authenticatingPassword
                    onAccepted: {
                        if (style.lock) style.lock.submitPassword(text)
                        text = ""
                    }
                    Keys.onEscapePressed: {
                        text = ""
                        if (style.lock && style.lock.clearFailure) style.lock.clearFailure()
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    visible: field.text.length === 0
                             && !(style.lock && style.lock.authenticatingPassword)
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    text: "Password"
                    font.pixelSize: 15
                    color: Services.Colors.textMuted
                }
            }

            AuthStatus {
                anchors.horizontalCenter: parent.horizontalCenter
                lock: style.lock
                statusWidth: 340
            }
        }
    }
}
