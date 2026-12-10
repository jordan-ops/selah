import QtQuick
import "../services" as Services

// "Touch the fingerprint reader" / "Checking…" / "Authentication failed
// (n)" — shared by every style, so the wording and the fade behave
// identically wherever the field sits.
//
// Order matters: a running password attempt outranks the fingerprint
// hint (the field is dead while it runs, so "Checking…" is the truth),
// and the hint outranks the failure line because during a print attempt
// nothing has failed yet.
Text {
    id: status

    property var lock: null
    property real statusWidth: 460

    font.family: Services.Fonts.family
    width: statusWidth
    height: 18
    horizontalAlignment: Text.AlignHCenter
    font.pixelSize: 13

    // red only when the failure line is actually what's on screen — the
    // fingerprint hint is guidance, not a failure, and must not inherit
    // the critical colour from a line it displaced
    readonly property bool showingFailure: lock && !lock.authenticatingPassword
                                           && !lock.authHint
                                           && lock.failureMessage.length > 0

    text: !lock ? ""
        : lock.authenticatingPassword ? "Checking…"
        : lock.authHint ? lock.authHint
        : lock.failureMessage
    color: showingFailure ? Services.Colors.critical : Services.Colors.textMuted
    opacity: text.length > 0 ? 1 : 0

    Behavior on opacity {
        NumberAnimation {
            duration: Services.Motion.effectsFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Services.Motion.emphasizedDecelerate
        }
    }
}
