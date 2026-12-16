pragma Singleton

import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

// 3D carousel workspace switcher (SUPER + TAB → `qs ipc call carousel toggle`).
// Panels sit on a ring around the viewer; each shows a REAL capture of its
// workspace, curved by shaders/carousel.frag. Quickshell is a client, so —
// like the overview — grim can only photograph what is currently on screen.
// Two capture paths cover that:
//
//   1. open() grabs the focused monitor BEFORE this surface maps (grim
//      includes any overlay already up — measured in Overview.qml), and only
//      reveals once the frame lands (600 ms fallback, never a stale frame).
//   2. every time a workspace becomes focused (and no overlay is up) its
//      frame is cached to $XDG_RUNTIME_DIR/selah-carousel/ws-<id>.png, so
//      each card shows that workspace as you last saw it. Cards with no
//      cached frame yet fall back to the schematic drawn over them.
//
// The workspace/window model is shared with the overview — one geometry
// truth (Overview.workspaces), two presentations. This singleton owns state
// and capture; Carousel.qml only draws it.
Singleton {
    id: root

    property bool open: false
    property string ownerScreen: ""
    // Idle snapshot cache is only worth its per-switch grim+encode
    // until the carousel has actually been opened this session;
    // before that, cards draw the schematic fallback anyway.
    property bool cacheArmed: false

    // ---- screenshot cache ----
    // wsId -> { path, seq } — seq bumps so the Image decode cache busts
    property var shots: ({})
    property string captureMonitor: ""
    property int captureWs: -1       // workspace the in-flight open-capture belongs to

    function cacheDir() {
        const dir = Quickshell.env("XDG_RUNTIME_DIR")
        const base = dir && dir !== "" ? dir : "/tmp"
        return base + "/selah-carousel"
    }

    function shotPath(wsId) {
        return root.cacheDir() + "/ws-" + wsId + ".png"
    }

    function bumpShot(wsId, path) {
        const next = Object.assign({}, root.shots)
        next[wsId] = { path: path, seq: (root.shots[wsId]?.seq ?? 0) + 1 }
        root.shots = next
    }

    // ---- seed from disk ----
    // `shots` is in-memory, so it comes back EMPTY after every reload: every
    // card would draw the flat schematic fallback until you had re-visited
    // that workspace, even though its PNG is already sitting in the cache
    // dir. One listing at startup republishes what was captured before; a
    // file that has since vanished simply fails the Image and falls back
    // exactly as it would with no entry at all.
    Process {
        id: seedProc
        running: true
        command: ["sh", "-c",
            "ls -1 '" + root.cacheDir() + "'/" + "ws-*.png 2>/dev/null; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const next = Object.assign({}, root.shots)
                for (const line of text.split("\n")) {
                    const p = line.trim()
                    const m = p.match(/ws-(\d+)\.png$/)
                    if (m && !(m[1] in next))
                        next[m[1]] = { path: p, seq: 0 }
                }
                if (Object.keys(next).length > Object.keys(root.shots).length)
                    root.shots = next
            }
        }
    }

    // The workspace model: the overview already computes every non-special
    // workspace with its monitor bounds, windows and focused flag, kept
    // fresh by its own socket2 listeners. Sorted by id = stable ring order.
    readonly property var workspaces: Overview.workspaces
    readonly property int count: workspaces?.length ?? 0

    property int sel: 0              // ring index of the centred card

    function focusedIndex() {
        const i = root.workspaces.findIndex(w => w.focused)
        return i >= 0 ? i : 0
    }

    // ---- ring navigation: ← → step, wrapping at both ends ----
    function turn(d) {
        const n = root.count
        if (n < 2) return
        root.sel = ((root.sel + d) % n + n) % n
    }

    function select(i) {
        if (i < 0 || i >= root.count) return
        root.sel = i
    }

    // Enter: land on the centred workspace and close.
    function activate() {
        const ws = root.workspaces[root.sel]
        root.close()
        if (ws) Compositor.viewTag(ws.id)
    }

    // ---- capture pipeline ----

    // Open: refresh windows, cache a fresh frame of the focused workspace
    // BEFORE mapping the surface (see header), reveal on grim's exit.
    function beginOpen() {
        if (root.open) return
        if (Compositor.isMango) { Mango.dispatch("toggleoverview"); return }
        // the saver or the session lock owns the screen — don't stack over it
        if (Screensaver.active || Screensaver.sessionLocked) return
        if (Overview.open) Overview.close()   // one overlay at a time (SUPER+SHIFT+TAB takes over)
        Hyprland.refreshToplevels()

        const fm = Compositor.monitor
        const mon = fm ? fm.name
            : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")
        root.ownerScreen = mon
        root.captureMonitor = mon
        const ws = root.workspaces[Hyprland.focusedWorkspace ? root.focusedIndex() : 0]
        root.captureWs = ws ? ws.id : -1

        root.sel = root.focusedIndex()
        openProc.command = ["sh", "-c",
            "mkdir -p '" + root.cacheDir() + "' && grim -o '" + mon +
            "' '" + root.shotPath(root.captureWs) + "'"]
        openFallback.restart()
        openProc.running = true
    }

    function reveal() {
        openFallback.stop()
        cacheArmed = true
        open = true
    }

    function toggle() {
        root.open ? close() : beginOpen()
    }

    function close() {
        openFallback.stop()
        if (openProc.running) openProc.running = false
        if (idleProc.running) idleProc.running = false
        if (open) open = false
    }

    // grim exit for the open-capture: publish the frame so the centred
    // card's Image can fade it in, then reveal either way.
    Process {
        id: openProc
        onExited: (code) => {
            if (code === 0 && root.captureWs >= 0)
                root.bumpShot(root.captureWs, root.shotPath(root.captureWs))
            root.reveal()
        }
    }

    // never wedge the switcher shut if grim hangs (e.g. mid-GPU-reset)
    Timer {
        id: openFallback
        interval: 600
        onTriggered: root.reveal()
    }

    // ---- idle cache: snapshot each workspace as you visit it ----
    // Debounced so a burst of switches costs one grim; skipped while any
    // overlay is up (we'd photograph the overlay itself) or fullscreen
    // (the frame would be one app, not the workspace).
    property int pendingWs: -1

    function scheduleCache() {
        // skipped while any overlay owns the screen — we'd photograph the
        // overlay (or the lock screen) instead of the workspace — or
        // fullscreen (the frame would be one app, not the workspace).
        // Also skipped until the carousel has been opened once this
        // session (cacheArmed): no point grim+encoding on every switch
        // for a surface nobody has summoned yet.
        if (!root.cacheArmed || root.open || Overview.open || Screensaver.active
            || Screensaver.sessionLocked || Compositor.hasFullscreen) return
        const w = Hyprland.focusedWorkspace
        if (!w || String(w.name ?? "").startsWith("special:")) return
        root.pendingWs = w.id
        idleDelay.restart()
    }

    Timer {
        id: idleDelay
        interval: 450
        onTriggered: {
            if (root.open || Overview.open || Screensaver.active
                || Screensaver.sessionLocked || root.pendingWs < 0) return
            const fm = Compositor.monitor
            const mon = fm ? fm.name : ""
            if (mon === "") return
            idleProc.command = ["sh", "-c",
                "mkdir -p '" + root.cacheDir() + "' && grim -o '" + mon +
                "' '" + root.shotPath(root.pendingWs) + "'"]
            idleProc.running = true
        }
    }

    Process {
        id: idleProc
        onExited: (code) => {
            if (code === 0 && root.pendingWs >= 0)
                root.bumpShot(root.pendingWs, root.shotPath(root.pendingWs))
            root.pendingWs = -1
        }
    }

    // cache the workspace you land on after switching
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() { root.scheduleCache() }
    }

    // window geometry changes mean the cached frame is stale — refresh it
    Timer {
        id: refresh
        interval: 250
        onTriggered: Hyprland.refreshToplevels()
    }

    Connections {
        target: Hyprland.toplevels
        function onValuesChanged() { refresh.restart() }
    }

    IpcHandler {
        target: "carousel"
        function toggle(): void { root.toggle() }
        function status(): bool { return root.open }
        // handy for binds/scripts: qs ipc call carousel turn 1 / -1
        function turn(dir: int): void { root.turn(dir) }
        // and: qs ipc call carousel activate — enter the centred workspace
        function activate(): void { root.activate() }
    }
}
