// Wi-Fi join QR — small floating surface, opened from the settings app's
// Network page ("Wi-Fi QR code" row) or anywhere via `qs ipc call qrcode`.
//
// The terminal version of this (foot + wifi-qr.py) stays in
// scripts/wifi-qr.py for anyone who wants it; this service is what the
// settings app launches: a native popup that draws the QR itself, is
// exactly big enough for the code and the caption, and floats on the
// Overlay layer so it sits above every other window.
//
// IPC: qs ipc call qrcode toggle / open / close
//
// Data comes from `wifi-qr.py --json`: the SSID, the auth flavour and the
// raw segno matrix, so this file never prints a single escape code.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property bool open: false
    property string ownerScreen: ""
    // [{ssid, auth, matrix: [[0|1,...], ...]}] — [] while loading or on error
    property var qr: null
    property string error: ""
    property bool loading: false

    onOpenChanged: {
        if (!open) return
        const fm = Compositor.monitor
        ownerScreen = fm ? fm.name
            : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")
    }

    readonly property int moduleCount: {
        const m = qr && qr.matrix
        return Array.isArray(m) ? m.length : 0
    }

    function openQr() {
        // Retire the surfaces that fight for exclusive keyboard focus —
        // same list Keybinds.openSheet and Aether.openPicker keep.
        Launcher.closeLauncher()
        Themes.closePicker()
        Wallpapers.closePicker()
        Clipboard.close()
        ControlCenter.close()
        ClockCard.close()
        Aether.closePicker()
        PowerMenu.open = false
        // fresh data every time it opens: the SSID may have changed, the
        // previous open may have errored (no active Wi-Fi) and the matrix
        // simply goes stale otherwise
        reload()
        open = true
    }

    function close() { open = false }
    function toggle() { open ? close() : openQr() }

    function reload() {
        if (qrProc.running) return
        loading = true
        error = ""
        qr = null
        qrProc.running = true
    }

    Process {
        id: qrProc
        running: false
        command: ["python3", Quickshell.shellDir + "/scripts/wifi-qr.py", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                try {
                    const d = JSON.parse(text)
                    if (d && Array.isArray(d.matrix) && d.matrix.length > 0) {
                        root.qr = d
                        root.error = ""
                    } else {
                        root.error = "unexpected output from wifi-qr.py"
                    }
                } catch (e) {
                    // wifi-qr.py exits with a one-line reason on failure
                    // ("No active Wi-Fi connection." etc.) — surface it
                    const first = String(text || "").trim().split("\n")[0]
                    root.error = first !== "" ? first
                        : "could not read the Wi-Fi connection"
                    root.qr = null
                }
            }
        }
        onExited: (code) => {
            root.loading = false
            if (code !== 0 && !root.error)
                root.error = "wifi-qr.py failed"
        }
    }

    IpcHandler {
        target: "qrcode"

        function toggle(): void { root.toggle() }
        function open(): void { root.openQr() }
        function close(): void { root.close() }
    }
}
