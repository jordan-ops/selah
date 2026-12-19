pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import "." as Services

// Notification sounds — Selah's own little set, synthesized in the
// shell's accent family and shipped in assets/sounds/:
//   message.wav  soft bell           (general notifications)
//   instant.wav  brighter ping       (WhatsApp / social messages)
//   alert.wav    two-note rise       (critical urgency)
//   call.wav     repeating ring      (incoming calls — looped here
//                                     until answered/dismissed)
// Played through paplay; silenced by `notifications.sound` (default
// on) or by DoNotDisturb. The caller owns policy: Notifications.qml
// picks the sound for a notification, Bar.qml loops call.wav while
// a call card is up — this singleton only knows how to play/stop.

Singleton {
    id: root

    readonly property string dir: Quickshell.env("HOME")
        + "/.local/share/sounds/selah"

    readonly property bool ringing: ringProc.running

    function play(name) {
        if (!Services.Settings.notifSound) return
        if (Services.DoNotDisturb.enabled) return
        Quickshell.execDetached(["paplay", dir + "/" + name + ".wav"])
    }

    function startRing() {
        if (!Services.Settings.notifSound) return
        if (Services.DoNotDisturb.enabled) return
        stopRing()
        ringProc.command = ["bash", "-c",
            "while true; do paplay '" + dir + "/call.wav'; sleep 0.4; done"]
        ringProc.running = true
    }

    function stopRing() { ringProc.running = false }

    Process { id: ringProc }

    Component.onDestruction: stopRing()
}
