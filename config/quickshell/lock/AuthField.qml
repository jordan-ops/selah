import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// The password field, shared by every lock style — same one the original
// centered layout drew inline. All auth state lives on `lock` (the
// LockScreen root): this only renders it and hands the typed password
// back. The preview passes interactive=false, which disables the input
// (no focus stealing from the settings window) and drops the click layer.
Rectangle {
    id: field

    property var lock: null
    property bool interactive: true
    property real fieldWidth: 460
    property real fieldRadius: 12

    width: fieldWidth
    height: 48
    radius: fieldRadius
    color: Services.Colors.surface
    border.width: 1
    border.color: (lock && lock.failureMessage.length > 0) ? Services.Colors.critical
                : input.activeFocus ? Services.Colors.accent
                : Services.Colors.low

    Behavior on border.color {
        ColorAnimation {
            duration: Services.Motion.short3
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.standardCurve
        }
    }

    // the print stack timed out / used its scans and handed off —
    // offer a one-tap retry instead of stranding the user on typing
    readonly property bool showRetry: !!(lock && lock.fingerprintAvailable
        && lock.fingerprintExhausted && !lock.authenticatingPassword)

    // what every style's focusField() funnels into
    function forceFocus() {
        if (interactive) input.forceActiveFocus()
    }

    // for styles with an external submit button (the stacked style's
    // arrow pill) — same path as Enter in the field
    function submitCurrent() {
        if (lock && interactive) lock.submitPassword(input.text)
        input.text = ""
    }

    TextInput {
        id: input
        font.family: Services.Fonts.family
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: field.showRetry ? 52 : 16
        verticalAlignment: TextInput.AlignVCenter
        color: Services.Colors.text
        selectionColor: Services.Colors.accent
        selectedTextColor: Services.Colors.background
        font.pixelSize: 15
        echoMode: TextInput.Password
        passwordCharacter: "●"
        enabled: interactive && lock && lock.lockRequested && !lock.authenticatingPassword
        focus: interactive && lock && lock.lockRequested

        onAccepted: {
            if (lock) lock.submitPassword(text)
            text = ""
        }
        Keys.onEscapePressed: {
            text = ""
            // routed through the lock, not written straight to
            // `lock.failureMessage`: that property is a read-only
            // binding onto LockAuth now, and LockAuth decides what may
            // be dismissed (the lockout notice survives Esc).
            if (lock && lock.clearFailure) lock.clearFailure()
        }
    }

    Text {
        font.family: Services.Fonts.family
        visible: input.text.length === 0
                 && !(lock && lock.authenticatingPassword)
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 16
        text: "Password"
        font.pixelSize: 15
        color: Services.Colors.textMuted
    }

    // fingerprint retry — appears only after a timeout/exhaustion
    // hand-off, inside the field's right end
    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 30
        height: 30
        radius: 15
        visible: field.showRetry
        color: retryMa.containsMouse
            ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g,
                      Services.Colors.accent.b, 0.22)
            : Services.Colors.surfaceContainerHighest
        scale: retryMa.pressed ? 0.9 : 1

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

        Widgets.MaterialIconSymbol {
            anchors.centerIn: parent
            content: "fingerprint"
            iconSize: 18
            customColor: retryMa.containsMouse
                ? Services.Colors.accent : Services.Colors.textMuted
        }

        MouseArea {
            id: retryMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: field.interactive
            onClicked: {
                if (lock && lock.retryFingerprint) lock.retryFingerprint()
                input.forceActiveFocus()
            }
        }
    }
}
