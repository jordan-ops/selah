pragma Singleton
import Quickshell
import Quickshell.Hyprland
import QtQuick
import Quickshell.Io

Singleton {
    id: root
    property bool open: false
    // Multi-monitor: overlay state is shared, but every screen has its own
    // bar. The bar that opens this overlay records itself here and only it
    // reacts — without an owner, every bar showed the panel AND armed its
    // own HyprlandFocusGrab; the duplicate grabs fought over keyboard focus
    // and cleared each other the instant they activated, so no panel ever
    // appeared once a second display was connected.
    property string ownerScreen: ""
    onOpenChanged: {
        if (open) {
            const fm = Compositor.monitor
            ownerScreen = fm ? fm.name
                : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")
        }
    }


    function toggle() { open = !open }
    function close() { open = false }

    // tasks deep-link: opens the card straight on the tasks view for
    // `key` ("YYYY-MM-DD", default today). The popup listens for the
    // nonce bump (property-change connections only fire on value
    // change, so a repeated identical key still re-triggers).
    property string tasksKey: ""
    property int tasksNonce: 0
    function openTasks(key) {
        const d = new Date()
        const pad = n => (n < 10 ? "0" : "") + n
        root.tasksKey = key && key !== ""
            ? key
            : d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate())
        root.tasksNonce++
        root.open = true
    }

    // same IPC pattern as ControlCenter/PowerMenu
    IpcHandler {
        target: "clockcard"
        function toggle() { root.toggle() }
        function tasks(key: string): void { root.openTasks(key) }
    }
}
