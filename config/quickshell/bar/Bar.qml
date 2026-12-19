import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Effects
import Quickshell.Services.Notifications
import Quickshell.Io
import "../modules"
import "../services" as Services
import "../brand" as Brand
import "../settings"   // SettingsWindow + SettingsFrostSlider live in settings/
import "../widgets" as Widgets   // M3WavyProgressBar + MaterialIconSymbol (M3E kit)
// import "./services/Colors"
Variants {
    id: barRoot
    model: Quickshell.screens

    // Bar visibility flag, bound to shell.qml's barVisible (SUPER+H /
    // `qs ipc call bar toggle`) — one shared flag for every screen's bar.
    property bool barVisible: true

    // Requested when a panel is asked for while the bar is hidden (keybind
    // / IPC): shell.qml flips barVisible back on. An in-file assignment to
    // barVisible from here would clobber the binding shell pushes in.
    signal unhideRequested()

    // Forces services/Screensaver.qml to instantiate with the shell — its
    // IdleMonitor must be alive from startup for the 150 s idle trigger to
    // fire, and nothing else in the UI references that singleton.
    readonly property var screensaver: {
        const s = Services.Screensaver
        // the member access is what actually instantiates the singleton —
        // a bare type reference on its own stays a lazy component
        return s.idleSeconds >= 0 ? s : null
    }

    PanelWindow{
        id: toplevel
        required property var modelData
        screen: modelData
        // shell.qml's barVisible (SUPER+H / `qs ipc call bar toggle`),
        // gated on Screensaver.active (runner reports + the flip clock).
        // false unmaps the layer surface entirely — Hyprland releases the
        // exclusive zone with it, so windows reflow into the freed strip.
        // The gate exists because layer-shell surfaces paint above normal
        // windows: without it the bar draws straight over the fullscreen
        // saver terminal, and unmapping is the only way to get it off.
        visible: barRoot.barVisible && !Services.Screensaver.active

        // Hiding the bar also closes whatever the pill had open: an
        // unmapped card can't receive its click-away or Escape, and the
        // remaining focus grabs would clear on unmap anyway — closing some
        // panels but not the media/updates/recording cards. Explicit and
        // uniform instead of grab-dependent. Polkit is deliberately left
        // up: a pending auth prompt is modal (dismissPanels won't touch it
        // either) and should still be there to answer after the bar
        // returns.
        Connections {
            target: barRoot
            function onBarVisibleChanged() {
                if (!barRoot.barVisible) {
                    pill.trayOpen = false   // in-window card: close it with the bar
                    let guard = 0
                    while (!Services.Polkit.open && toplevel.panelOpen && guard++ < 16)
                        toplevel.dismissPanels()
                }
            }
        }

        // Asking for a panel while the bar is hidden (keybind/IPC): the
        // pill is the only surface that can show it, so bring the bar back
        // rather than leaving the panel open-but-invisible. Transient pill
        // modes (osd/notif) aren't in panelOpen — they clear themselves and
        // don't get to pop the bar back up.
        onPanelOpenChanged: if (panelOpen && !barRoot.barVisible) barRoot.unhideRequested()
        WlrLayershell.layer: (pill.osdVisible || pill.notifVisible || Services.Launcher.open || Services.Themes.open || Services.Wallpapers.open || Services.ControlCenter.open || Services.ClockCard.open || Services.Clipboard.open || Services.PowerMenu.open || Services.SettingsApp.open || Services.Polkit.open || Services.Media.open || Services.Updates.open || Services.ScreenRecording.open || Services.Overview.open) ? WlrLayer.Overlay : WlrLayer.Top
        anchors{ top: true; left:true; right:true}

        // FIXED window height = the tallest size any pill mode can reach
        // (the old dynamic `surfaceHeight` bound made the surface resize on
        // EVERY spring frame — hyprctl measured 54 -> 346 -> 54 frame by
        // frame during a launcher open — and a per-frame surface resize is
        // precisely what made morphs choppy: Qt/compositor scales the
        // in-flight frame to the new size, which is where the visible
        // "text and icons stretch" came from). The pill now springs inside
        // a static surface: nothing resizes, nothing gets scaled.
        implicitHeight: 560
        // True while one of the pill's modal panels owns the screen. The
        // pill's modes are exclusive (each panel's openPanel() closes the
        // others), so at most one is ever set — this just means "a panel is
        // up". SettingsApp is deliberately absent: it is its own window with
        // its own mask, not a pill mode.
        readonly property bool panelOpen: toplevel.ownsOverlay(Services.Launcher) || toplevel.ownsOverlay(Services.Themes)
            || toplevel.ownsOverlay(Services.Wallpapers) || toplevel.ownsOverlay(Services.ControlCenter)
            || toplevel.ownsOverlay(Services.ClockCard) || toplevel.ownsOverlay(Services.Clipboard)
            || toplevel.ownsOverlay(Services.PowerMenu) || toplevel.ownsOverlay(Services.Polkit)
            || toplevel.ownsOverlay(Services.Media) || toplevel.ownsOverlay(Services.Updates)
            || toplevel.ownsOverlay(Services.ScreenRecording)
            || toplevel.ownsOverlay(Services.Overview)

        // Multi-monitor overlay ownership: services hold ONE shared `open`
        // flag, but each screen has its own bar instance. Services record the
        // screen that opened them (ownerScreen, captured at open time from
        // Hyprland's focused monitor = where the cursor is), and only that
        // bar reacts. Before this, every bar morphed AND armed its own
        // HyprlandFocusGrab; the duplicate grabs fought over the keyboard,
        // cleared each other instantly, and no panel ever appeared.
        function ownsOverlay(svc) {
            return svc.open && toplevel.screen && svc.ownerScreen === toplevel.screen.name
        }

        // Click-away dismissal. The mask confines input to the pill + the
        // activity chips, so a panel sitting over the desktop never receives
        // a click outside itself and could not be dismissed by clicking away.
        // outsideCatcher is that missing half — declared BEFORE the pill so
        // the pill's own MouseAreas stay above it and a click inside the
        // panel still lands on the panel, never on the catcher. `enabled`
        // (not `visible`) is what gates it: enabled:false reliably removes an
        // item from hit-testing, whereas the input mask is driven by the
        // Region below, not by this item's visibility.
        MouseArea {
            id: outsideCatcher
            anchors.fill: parent
            enabled: toplevel.panelOpen
            onClicked: toplevel.dismissPanels()
        }

        function dismissPanels() {
            if (Services.Overview.open)     { Services.Overview.close(); return }
            if (Services.Clipboard.open)    { Services.Clipboard.close(); return }
            if (Services.Launcher.open)     { Services.Launcher.closeLauncher(); return }
            if (Services.Themes.open)       { Services.Themes.closePicker(); return }
            if (Services.Wallpapers.open)   { Services.Wallpapers.closePicker(); return }
            if (Services.ControlCenter.open){ Services.ControlCenter.close(); return }
            if (Services.ClockCard.open)    { Services.ClockCard.close(); return }
            if (Services.Media.open)        { Services.Media.close(); return }
            if (Services.Updates.open)        { Services.Updates.close(); return }
            if (Services.ScreenRecording.open){ Services.ScreenRecording.close(); return }
            if (Services.PowerMenu.open)    { Services.PowerMenu.open = false; return }
        }

        mask: Region {
            item: pill
            Region { item: activityRow }
            // Full-surface catch for click-away dismissal.
            //
            // Region has NO `when` property — its documented properties are
            // only item, shape, x, y, width, height, the four *Radius ones,
            // regions and intersection — so a `when:` binding here would be a
            // runtime "non-existent property" warning and would also fail the
            // zero-warning gate. The gate is therefore done by SIZING: a
            // zero-size region contributes no input, which is what keeps the
            // resting bar passing every click through to the windows below.
            // (The original's shell/Ui/KeyboardPanel.qml uses the same
            // trick for its full-screen dismissal region.)
            Region {
                x: 0
                y: 0
                width: toplevel.panelOpen ? toplevel.width : 0
                height: toplevel.panelOpen ? toplevel.height : 0
            }
            // The tray card renders INSIDE this surface (PopupWindow is a
            // ProxyPopupWindow — its pixels composite into the bar's own
            // surface, hyprctl layers shows no popup surface at all), so
            // without its own region here the mask let every click on the
            // card fall through to the window behind the bar. That — not
            // the click logic — is why single/double clicks on the tray
            // rows did NOTHING: the pixels showed, the input never
            // arrived. Same size-gating as the catch above: zero-sized
            // while closed, so a hidden card is never a dead click zone.
            Region {
                x: pill.trayOpen ? trayPopup.x : 0
                y: pill.trayOpen ? trayPopup.y : 0
                width: pill.trayOpen ? trayCard.width : 0
                height: pill.trayOpen ? trayCard.height : 0
            }
        }

        // Decouple "how tall the window visually is" from "how much space
        // Hyprland reserves for it" — exact fix for the launcher clipping.
        // Auto (the default) ties exclusion zone to the window's real size,
        // which is why bumping implicitHeight earlier pushed the whole
        // workspace down. Normal + a fixed exclusiveZone keeps the reserved
        // strip pinned at the rest-state bar height no matter how tall the
        // pill grows for notif/launcher/etc.
        // Suspended-pill variant (Settings ▸ Bar ▸ Floating pill): the
        // capsule hovers FLOAT_GAP px below the screen edge instead of
        // sitting flush on it. One number lives here so the pill's offset
        // and the reserved strip can never disagree — the zone has to
        // cover the gap too, or windows slide up under the capsule and
        // show through the strip above it.
        readonly property bool pillFloating: Services.Settings.barFloating
        readonly property real floatGap: pillFloating ? Services.Settings.barFloatGap : 0
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 35 + floatGap

        // Transparent: the floating pill shows the wallpaper both in the
        // gap above the capsule and around its sides (the pill is a
        // centred capsule, narrower than the screen), so an opaque
        // background-colour fill here paints that away — the fill IS the
        // lost floating look. Unpainted pixels only ever cover the strip
        // the pill + panels occupy (surfaceHeight above).
        //
        // Nov-2 made this opaque after tracing XRGB8888 (no alpha) from
        // Qt's GL/dmabuf path — "transparent composites black". But the
        // transparent selah bar rendered the wallpaper correctly on this
        // very machine on Nov-5, so the format evidently comes out ARGB
        // at least sometimes (the trace pointed at a first-map ordering
        // race). Verified live after this change; if a black slab ever
        // reappears, re-check with `grim` before re-opaquing.
        color: "transparent"
        // Clipboard.open was missing here, so the paste window sat at
        // WlrKeyboardFocus.None: its search field could never take focus and
        // Escape could not be delivered at all. Everything with a text field
        // needs this — an unfocusable field means no keyboard input and no
        // Escape, because a layershell surface with no focus never sees keys.
        // ClockCard (taskInput) and SettingsApp (search / password / editors)
        // were later found missing here too — same bug class. ClockCard keeps
        // its entry but must NOT also arm a HyprlandFocusGrab: grab +
        // Exclusive on one surface made Hyprland finish the seat grab the
        // moment the exclusive commit landed, so the popup closed itself
        // right after opening (see the note where its grab used to be).
        // SettingsApp deliberately NOT in this predicate: the settings
        // window is settingsPopup (its own xdg_popup), not the pill —
        // adding it here made the BAR surface Exclusive while the settings
        // HyprlandFocusGrab whitelists only [settingsPopup], so keyboard
        // landed outside the grab set, the grab cleared instantly, and
        // onCleared hid the window the moment it opened ("settings closes
        // itself"). Settings keyboard comes from that grab alone (Sep 24
        // behavior). ClockCard stays because its grab IS [toplevel].
        // Polkit joins for the same reason ClockCard is here: the password
        // field lives in the pill (bar surface) now, so the bar must be
        // Exclusive while an auth request is pending or the field can
        // never receive keys — same recipe as the launcher's search field.
        // Updates + recording join for the media card's reason: no text
        // field, but the pill still needs Exclusive so its Keys handler
        // receives Escape — their FocusGrabs are gone (grab + Exclusive
        // on one surface is the fight described above).
        WlrLayershell.keyboardFocus: (Services.Launcher.open || Services.Themes.open || Services.Wallpapers.open || Services.Clipboard.open || Services.ClockCard.open || Services.Polkit.open || Services.Media.open || Services.Updates.open || Services.ScreenRecording.open || Services.Overview.open || pill.replyVisible) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // EdgeLight (the notification glow around the pill) and its
        // BarMetrics publish hooks stay removed — the glow itself was
        // dropped along with its component. The pill flash remains.

        Rectangle{
            id: pill
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            // Floating variant: the strip of wallpaper the capsule hovers
            // over. Anchored (not margin-ed by hand elsewhere) so the
            // tray dropdown, activity chips and EdgeLight's published
            // pill rect all ride along — they hang off the pill, not the
            // window edge.
            anchors.topMargin: toplevel.floatGap
            // always clip: the tray chip lives INSIDE the pill now (its
            // room is carved out of both rest widths via pill.traySlot),
            // so nothing is meant to hang past the edge — clipping also
            // keeps any spring overshoot from peeking out.
            clip: true

            // same idea as Pill.qml's restCorner/openCorner: full pill-shaped
            // corners for short/fixed-height modes, a normal rounded-rect
            // corner for anything that can genuinely grow tall — height/2 on
            // a 200-300px pill (launcher, theme, a long notification) looks
            // like a stretched oval, not a pill. Listed by mode, not by an
            // arbitrary height threshold, so it's obvious which is which.
            // "power" joined this list once its swatches grew from 36px
            // circles to 64px squares — tall enough now to have the same
            // problem. "controlcenter" joins for the same reason — 440px tall.
            readonly property bool tallMode: mode === "launcher" || mode === "theme" || mode === "notif" || mode === "power" || mode === "controlcenter" || mode === "wallpaper" || mode === "clock" || mode === "clipboard" || mode === "polkit" || mode === "media" || mode === "updates" || mode === "recording" || mode === "overview"
            readonly property real morphRadius: tallMode ? 18 : height / 2
            bottomLeftRadius: morphRadius
	    bottomRightRadius: morphRadius
            // Flush on the edge, the top corners are cropped by the screen
            // and stay square. Suspended, the same radius goes on top too
            // or the capsule reads as a pill sliced in half.
            topLeftRadius: toplevel.pillFloating ? morphRadius : 0
            topRightRadius: toplevel.pillFloating ? morphRadius : 0
            // color:"#282828"
            // panel = same colour, alpha from appearance.transparency —
            // this rectangle is the surface for EVERY pill mode, so it
            // is the one that must let the wallpaper through
            color: Services.Colors.panel

            // ——— Nebula port: bar drop shadow ——— Nebula's bar carries a
            // shadow preset (float: strength 40 · offset 8 · alpha ≈0.3)
            // so the capsule lifts off the wallpaper. quickshell 0.3.2
            // ships no RectangularShadow, so this uses the shell's own
            // ClockLift recipe: render the pill ONCE into a layer and let
            // MultiEffect draw the drop shadow beneath it — one pass, so
            // the translucent `panel` colour never double-stacks over a
            // separate shadow source, and autoPadding makes room outside
            // the item bounds. Geometry (mask Region item: pill) reads the
            // item, not the layer, so input is unaffected.
            // gated on rest: during a morph the whole subtree re-renders
            // into the layer FBO every frame — at rest it's one shadow
            // pass; mid-morph it would double the render cost for nothing
            layer.enabled: mode === "rest"
            layer.smooth: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(Services.Colors.shadow.r, Services.Colors.shadow.g, Services.Colors.shadow.b, 0.30)
                shadowBlur: 0.6
                shadowVerticalOffset: 8
                shadowScale: 1.0
                autoPaddingEnabled: true
            }

            // ——— one transient slot for every flash the pill shows ———
            // volume/brightness, the track that just changed and the
            // charger state all share it. osdPriority is the pecking
            // order (0 level · 1 track · 2 charge) so scrubbing volume
            // can't stomp an alert the user still needs to read — the
            // same rule NibrasShell's CapsuleManager uses.
            property bool osdVisible: false
            property string osdType: "volume"   // volume | brightness | track | charge
            property real osdValue: 0
            property int osdPriority: 0

            // OSD scrub state — while the level slider is held the
            // handle rides the pointer's own value (osdScrubV) instead
            // of the service echo, so hardware quantisation can't yank
            // it mid-drag; the settle timer hands it back to the real
            // level once the write has landed.
            property bool osdScrub: false
            property real osdScrubV: 0

            // charger flap state — see chargeFlip()/chargeAnnounce() below
            property var chargeStamps: []
            property bool chargeState: false
            property real chargeLastAt: 0
            property real chimeLastAt: 0

            // compact rest capsule: expands on hover (or click) into the
            // full segmented row. Collapse waits for the grace timer, so a
            // fast cursor crossing never flickers it — the minimal style
            // waits out the longer minimalCollapse (1s) instead — popup
            // modes are unaffected (each has its own target size).
            property bool restExpanded: false

            // Escape closes the paste window even when focus is not sitting
            // in its search field (e.g. after clicking around the list).
            // Keys handlers fire on the focused item and then bubble up the
            // parent chain, so this catches whatever the children did not
            // already accept. The search field handles Escape first — first
            // press clears the query, second closes — and marks it accepted,
            // so the two never fight.
            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Escape && Services.Clipboard.open) {
                    Services.Clipboard.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.ClockCard.open) {
                    // tasks view goes back to the calendar first — Esc
                    // closes only from the calendar home view
                    if (clockCardView.view === "tasks")
                        clockCardView.goBack()
                    else
                        Services.ClockCard.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.ControlCenter.open) {
                    // plain in-pill CC — the advanced popup has its own
                    // handler in ControlCenterAdvanced.qml (different
                    // window, its keys never reach this one)
                    Services.ControlCenter.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.Media.open) {
                    // in-pill media card — same recipe as the clock card
                    Services.Media.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.Overview.open) {
                    // in-pill overview — close drops any in-flight cycle
                    Services.Overview.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.ScreenRecording.open) {
                    // in-pill recording card — same recipe as the media card
                    Services.ScreenRecording.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && Services.Updates.open) {
                    // in-pill updates card — same recipe as the media card
                    Services.Updates.close()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape && pill.callVisible) {
                    // decline rings the same as pressing the red button
                    pill.declineCall()
                    event.accepted = true
                }
            }

            // Tray popup visibility. This used to be "trayHover" and it used
            // to be set by hoverArea — i.e. mousing ANYWHERE across the pill
            // expanded the tray inline. It is now "is the drop-down tray popup
            // showing", armed only by the arrow itself (trayChip) and by the
            // popup's own hover, which is what a down-chevron next to the
            // status module actually promises.
            property bool trayOpen: false

            // tray.hidden in settings.json — an array of StatusNotifier ids
            // (`qs ipc call tray ids` prints the ones currently registered,
            // `qs ipc call settings set tray.hidden '["id1","id2"]'` hides
            // them). Listed icons never render: not in the popup row, not
            // in its width, and the row reads empty if every icon is hidden.
            readonly property var trayHidden: {
                const v = Services.Settings.values["tray.hidden"]
                return Array.isArray(v)
                    ? v.map(x => String(x).trim().toLowerCase()) : []
            }
            readonly property var trayItems: SystemTray.items.values
                .filter(it => !trayHidden.includes(String(it.id).trim().toLowerCase()))

            // Hover never closes on its own — it only opens and (re)arms
            // trayIdle. Dismissal is the timer's job, and that is what buys
            // the pointer time to travel DOWN from the arrow into the popup:
            // leaving the arrow immediately enters the popup, and if
            // hover-out closed, the popup would vanish mid-gesture.
            function trayTouch() {
                // No hasIcons guard any more: the arrow stays put and always
                // answers the hover, so an empty tray says "No tray apps"
                // rather than the chevron simply dead-ending. trayIdle still
                // retires it on its own like any other hover.
                trayOpen = true
                trayIdle.restart()
            }

            // Kill a tray app's process: "search the process id and pkill
            // it". Scans /proc/*/exe for a basename that NORMALIZES to the
            // app's SNI id — lowercased, punctuation stripped — so
            // TelegramDesktop ≡ telegram-desktop and qBittorrent ≡
            // qbittorrent (an exact pkill -x can never bridge that). The id
            // is handed to a STATIC script as "$1" (sanitized to [a-z0-9],
            // length ≥ 3) rather than interpolated, so this can't become a
            // shell-injection surface; the script skips itself and its
            // parent, so no id can ever take qs down. SIGTERM, not SIGKILL:
            // "please exit". Every caller — the double-click and the tray
            // IPC's quit() — runs exactly this, so there is one kill path
            // to reason about.
            function pkillTrayApp(id) {
                const n = String(id ?? "").trim()
                    .toLowerCase().replace(/[^a-z0-9]/g, "")
                if (n.length < 3) return false
                trayKillProc.command = ["sh", "-c",
                    'n="$1"; for p in /proc/[0-9]*; do ' +
                    'pid=${p##*/}; ' +
                    '[ "$pid" = "$$" ] && continue; ' +
                    '[ "$pid" = "$PPID" ] && continue; ' +
                    'e=$(readlink "$p/exe" 2>/dev/null) || continue; ' +
                    'm=$(printf %s "${e##*/}" | tr "A-Z" "a-z" | tr -cd "a-z0-9"); ' +
                    '[ "$m" = "$n" ] && kill -TERM "$pid" 2>/dev/null; ' +
                    'done',
                    "tray-quit", n]
                // `running = true`, NOT start(): QuickShell's Process has
                // no start() method — calling one threw "Property 'start'
                // ... is not a function", which is why the old ✕ clicked
                // through and closed NOTHING.
                trayKillProc.running = true
                console.log("[tray] pkill", n)
                return true
            }

            MouseArea {
                id: hoverArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                // minimal rest style: the clock-only capsule that hover-
                // expands back to the full row (shared by the hover and
                // click handlers below so they can't drift apart)
                readonly property bool minimalRest: Services.Settings.barRestStyle === "minimal"

                onContainsMouseChanged: {
                    // In minimal mode, hovering expands the pill back to
                    // the full rest content. Leaving does NOT collapse it
                    // on the spot — every leave path arms a grace timer
                    // (minimalCollapse below for the minimal style, the
                    // short collapseTimer otherwise), so a cursor merely
                    // crossing the bar never yanks the row down mid-gesture.
                    if (minimalRest && containsMouse && pill.mode === "minimal") {
                        pill.restExpanded = true
                        minimalCollapse.stop()
                        collapseTimer.stop()
                        return
                    }
                    // hover does NOT morph the pill into the full segmented
                    // row any more, and it no longer touches the tray — the
                    // arrow owns that now. restExpanded stays click-only.
                    if (containsMouse) {
                        collapseTimer.stop()
                        minimalCollapse.stop()
                    } else if (minimalRest) {
                        minimalCollapse.restart()
                    } else {
                        collapseTimer.start()
                    }
                }
                onClicked: {
                    // clicking empty capsule area pins the full segmented row
                    // while the pointer is here; content children keep their
                    // own clicks
                    pill.restExpanded = true
                    if (minimalRest) minimalCollapse.restart()
                    else collapseTimer.restart()
                }
            }

            Timer {
                id: collapseTimer
                interval: 350
                // guard: a click restarts this while the pointer is still on
                // the bar — don't collapse the pinned row under a live hover
                onTriggered: {
                    if (!hoverArea.containsMouse) {
                        pill.restExpanded = false
                    }
                }
            }

            Timer {
                id: minimalCollapse
                // minimal pill's own collapse grace: the hover-expand is a
                // hover-only affordance, so give the pointer a full second
                // to come back (or act) before the row minimizes — 350ms
                // here read as "collapses the instant I leave".
                interval: 2500
                onTriggered: {
                    if (!hoverArea.containsMouse) {
                        pill.restExpanded = false
                    }
                }
            }

            Timer {
                id: trayIdle
                // The popup's entire dismissal policy: "disappears after a few
                // seconds if hover isn't detected". Hovering the arrow or the
                // popup restarts it, so it can only fire once the pointer has
                // genuinely stopped hovering — and 2.6s is also the travel
                // budget from the arrow down to the popup.
                interval: 2600
                onTriggered: pill.trayOpen = false
            }

            property bool notifVisible: false
            property var currentNotification: null
            // inline reply mode — Reply chip/field morphs the pill here
            // with a focused input; Esc cancels, Enter sends
            property bool replyVisible: false

            // incoming-call card (WhatsApp etc.) — a call notification
            // morphs the pill here instead of the plain notif banner,
            // rings until answered/declined/30s timeout
            property bool callVisible: false
            property var currentCall: null
            property var waWindow: null

            // How tall the results list should be: capped at 6 visible rows
            // (44px each) so a huge app list doesn't grow the pill past the
            // screen — it scrolls past that instead. Both the pill's target
            // height (below) and the actual ListView height read this same
            // function, so they can't drift apart like width/height used to.
            function pinnedGridHeight() {
                const n = Services.Launcher.pinnedResults.length
                if (n === 0) return 0
                const perRow = Math.max(1, Math.floor((pill.width - 24) / 68))
                const rows = Math.ceil(n / perRow)
                return rows * 56 + (rows - 1) * 12
            }

            function launcherListHeight() {
                const n = Math.min(Services.Launcher.results.length, 6)
                return n > 0 ? n * 44 : 40   // 40 = height of the "No results" line
            }

            // The delete dialog renders OVER the list, so on a short search
            // (one result → 44px list) its box overflowed the pill's target
            // height and got cropped by the pill background. While the dialog
            // is up the pill reserves at least the box + 8px breathing top
            // and bottom; the list itself keeps its natural height, so tall
            // lists look exactly as before and only short ones grow.
            function confirmOverlayHeight() {
                const natural = launcherListHeight()
                if (!Services.Launcher.confirmDelete) return natural
                return Math.max(natural, deleteBody.implicitHeight + 42)
            }

            // Theme strip is a single horizontal row (5 visible, scrolls
            // sideways past that). Height comes from Services.Themes.geom —
            // grows with the1/2/3 picker size.
            function themeGridHeight() {
                return Services.Themes.geom.listH
            }

            // Power swatches are 64px square with 14px gaps + 12px side
            // margins. Computed from the actual action count instead of a
            // hardcoded width, same reasoning as launcherListHeight — if you
            // add a 5th or 6th power action later, this doesn't need touching.
            function powerRowWidth() {
                const n = Services.PowerMenu.actions.length
                const swatch = 64, spacing = 14, margin = 24
                return n * swatch + Math.max(0, n - 1) * spacing + margin
            }

            // Wallpaper strip = the same M3 hero carousel as the theme
            // picker (PillWallpaperContent) — height comes from
            // Services.Themes.geom so one setSize switch (1/2/3) keeps
            // both pills identical: hero + two vertical-rect peeks + label.
            // +22 for the category chip row, but only when the theme's
            // backgrounds folder actually HAS subfolders to chip — flat
            // dirs keep the old height to the pixel.
            function wallpaperStripHeight() {
                return Services.Themes.geom.listH
                    + (Services.Wallpapers.categories.length > 0 ? 22 : 0)
            }

            // restStyle "compact" AND not hover-expanded = the tiny capsule
            // "minimal" restStyle always uses the compact capsule path
            // (the mode property routes it to "minimal" mode separately)
            function compactAtRest() {
                const rs = Services.Settings.barRestStyle
                return (rs === "compact" || rs === "minimal") && !restExpanded
            }

            // Room reserved for the system-tray chip at the pill's right
            // edge (chip width + 8px breathing space). Feeds BOTH rest
            // widths so the chip is always fully inside the bar — nothing
            // straddles the edge any more.
            readonly property real traySlot: statusBar.trayChip.visible ? statusBar.trayChip.width + 14 : 0

            // content-hug widths: the capsule/row IS the measure, so the
            // pill grows when content does (starting a media player widens
            // the bar!) instead of floating in a fixed 620 box. All values
            // are implicit sizes, independent of pill width — no feedback
            // loop with modes.rest.
            function compactBarWidth() {
                return statusBar.compactRow.implicitWidth + 32 + traySlot
            }
            function fullBarWidth() {
                // Guaranteed breathing room around the dead-centre dots:
                // each side declares its own need (edge margin + its own
                // cluster + GAP + half the dots) and the pill takes TWICE
                // the larger need — so both gaps clear GAP no matter how
                // wide the left chip, status group or tray grow. The old
                // fixed slack gave the two gaps a combined 32px to share,
                // and a wider SSID or one more tray icon pushed them into
                // each other ("cramped, things overlapping" at full row).
                const gap = 20
                const half = statusBar.workspacesItem.implicitWidth / 2
                const leftNeed = 12 + statusBar.leftRow.implicitWidth + 24 + gap + half
                const rightNeed = 12 + traySlot + statusBar.rightGroup.implicitWidth
                    + gap + half
                return 2 * Math.max(leftNeed, rightNeed)
            }

            // one word describes what the pill is currently showing —
            // same idea as Pill.qml's `mode`. Order matters: first match wins.
            // Polkit leads: an auth request is modal and preempts everything
            // (it also closes the keyboard-grab panels itself — see the
            // Services.Polkit Connections near the launcher's).
            readonly property string mode: toplevel.ownsOverlay(Services.Polkit) ? "polkit"
                : toplevel.ownsOverlay(Services.Launcher) ? "launcher"
                : toplevel.ownsOverlay(Services.Themes) ? "theme"
                : toplevel.ownsOverlay(Services.Wallpapers) ? "wallpaper"
                : toplevel.ownsOverlay(Services.ControlCenter) ? "controlcenter"
                : toplevel.ownsOverlay(Services.ClockCard) ? "clock"
                : toplevel.ownsOverlay(Services.Clipboard) ? "clipboard"
                : toplevel.ownsOverlay(Services.Media) ? "media"
                : toplevel.ownsOverlay(Services.Overview) ? "overview"
                : toplevel.ownsOverlay(Services.ScreenRecording) ? "recording"
                : toplevel.ownsOverlay(Services.Updates) ? "updates"
                : pill.replyVisible ? "reply"
                : pill.osdVisible ? "osd"
                : pill.callVisible ? "call"
                : pill.notifVisible ? "notif"
                : toplevel.ownsOverlay(Services.PowerMenu) ? "power"
                : Services.Settings.barRestStyle === "minimal" && !restExpanded ? "minimal"
                : "rest"

            // lookup table: mode -> target size. Adding a new pill state
            // (like Pill.qml's `surfaces`) is one entry here, not a new
            // branch in a width ternary and a separate one in a height ternary.
            // Thunks (functions), not plain values, because "notif", "launcher"
            // and "theme" need to read live content sizes each time they're asked.
            readonly property var modes: ({
                rest:         () => pill.compactAtRest()
                    ? Qt.size(pill.compactBarWidth(), 30)
                    : Qt.size(pill.fullBarWidth(), 35),
                // auth prompt: 400 wide like the old dialog card, height
                // follows the content column (+20px margins top/bottom) —
                // same live-content-size trick as "notif"
                polkit:       () => Qt.size(400, polkitCol.implicitHeight + 40),
                launcher:     () => {
                    const gridH = pill.pinnedGridHeight()
                    const gridGap = gridH > 0 ? 8 : 0
                    return Qt.size(480, 12 + 48 + 8 + gridH + gridGap + pill.confirmOverlayHeight() + 12)
                },
                theme:        () => Qt.size(Services.Themes.geom.pillW, 24 + pill.themeGridHeight()),
                wallpaper:    () => Qt.size(760, 24 + pill.wallpaperStripHeight()),
                controlcenter:() => Qt.size(760, 500),
                clock:        () => Qt.size(620, 520),
                // the transient slot is shared by four flashes — a level
                // glance and a plug event keep the compact bar, a track
                // swap grows the pill for art + two lines; volume and
                // brightness get the taller pill for the scrubbable
                // frost slider (30px control + 7px breathing room)
                osd:          () => pill.osdType === "track"
                                    ? Qt.size(430, 56)
                                    : pill.osdType === "charge"
                                    ? Qt.size(220, 35)
                                    : Qt.size(240, 44),
                notif:        () => Qt.size(420, Math.max(35, notificationContent.implicitHeight + 22)),
                reply:        () => Qt.size(460, 64),
                call:         () => Qt.size(360, 92),
                power:        () => Qt.size(pill.powerRowWidth(), 24 + 64),
                clipboard:    () => Qt.size(430, 12 + 30 + 8 + clipboardContent.listH + 12),
                media:        () => Qt.size(528, 240),
                overview:     () => Qt.size(Math.min(1560, (toplevel.screen ? toplevel.screen.width : 1920) - 72), 620),
                // cards are 260x340 / 280x380; pill = card + 24px each
                // side + 20px top/bottom (the media card's margins).
                // recording: 340 tall for the added Compress section.
                recording:    () => Qt.size(308, 380),
                updates:      () => Qt.size(328, 420),
                minimal:    () => Qt.size(statusBar.minimalClock.implicitWidth + 32, 30),
            })

            readonly property size targetSize: (modes[mode] || modes.rest)()

            width: targetSize.width
            height: targetSize.height

            // M3 Expressive: the pill morph runs on the spatial spring —
            // velocity carries across retargets, so flipping modes mid-morph
            // keeps momentum instead of restarting from zero
            Behavior on width {
                SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping }
            }

            Behavior on height {
                SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping }
            }

            // Priority gate first, then arm the hold. A LOWER-priority
            // event never takes the slot from a higher one still on
            // screen; equal or higher always may, so scrubbing volume
            // keeps answering every step while the level is what the
            // user is doing. Hold length follows what has to be read:
            // a level glance vs a track vs a plug event.
            function showOsd(type, value, priority) {
                const p = priority || 0
                if (pill.osdVisible && p < pill.osdPriority) return
                pill.osdType = type
                pill.osdValue = value
                pill.osdPriority = p
                pill.osdVisible = true
                osdTimer.interval = type === "track" ? 4000
                    : type === "charge" ? 3200 : 1800
                osdTimer.restart()
            }

            Timer {
                id: osdTimer
                interval: 1800
                onTriggered: pill.osdVisible = false
            }

            // write the level the OSD slider reports + re-arm the hold.
            // Volume goes straight to pipewire; brightness converts the
            // slider's 0..100 into the 0..1 setLevel speaks. Raising a
            // muted sink clears the mute first — the standard
            // grab-the-slider behaviour, so the scrub is audible.
            function osdApply(v) {
                if (pill.osdType === "volume") {
                    if (v > 0 && Services.Volume.muted) Services.Volume.toggleMute()
                    Services.Volume.setVolume(v / 100)
                } else if (pill.osdType === "brightness") {
                    Services.Brightness.setLevel(v / 100)
                }
                // equal-priority refresh: keeps the OSD alive under the
                // pointer even when a service echo is still in flight
                // (brightnessctl runs through one shared Process) and
                // re-syncs osdValue to what was just requested
                pill.showOsd(pill.osdType, v / 100)
            }

            Timer {
                id: osdScrubSettle
                interval: 220
                // brightnessctl writes ride a single shared Process — a
                // commit that races an in-flight set gets dropped, so
                // re-apply the final value once the process is certainly
                // free, then hand the handle back to the service echo
                // (the real, quantised level).
                onTriggered: {
                    if (pill.osdScrub) pill.osdApply(pill.osdScrubV)
                    pill.osdScrub = false
                }
            }

            // ——— charger state, with flap handling ———
            // This machine's jack reconnects at random (loose cable, worn
            // connector), so a naive onChargingChanged → flash would
            // strobe the pill and chime every few seconds. Three gates,
            // cheapest first:
            //   1. settle   — every flip RESTARTS a 3 s timer, so a blip
            //                shorter than that never reaches the pill at
            //                all (this is what catches the real flapping);
            //   2. unstable — ≥6 flips inside 60 s means the supply is
            //                bouncing, not changing: stay quiet and leave
            //                the stamps to age out;
            //   3. cooldown — the same state is never announced twice
            //                inside 90 s, and no chime inside 5 min.
            function chargeFlip() {
                const now = Date.now()
                const kept = pill.chargeStamps.filter(t => now - t < 60000)
                kept.push(now)
                pill.chargeStamps = kept
                chargeSettle.restart()
            }

            function chargeAnnounce() {
                const now = Date.now()
                const flips = pill.chargeStamps.filter(t => now - t < 60000).length
                if (flips >= 6) return
                const s = Services.Battery.charging
                if (s === pill.chargeState && now - pill.chargeLastAt < 90000) return
                pill.chargeState = s
                pill.chargeLastAt = now
                pill.chargeStamps = []
                pill.showOsd("charge", Services.Battery.percent, 2)
                if (s && now - pill.chimeLastAt > 300000) {
                    pill.chimeLastAt = now
                    pill.chime("power-plug")
                }
            }

            Timer {
                id: chargeSettle
                interval: 3000
                onTriggered: pill.chargeAnnounce()
            }

            // Alert tone for the top-priority event — freedesktop's own
            // event sound (no asset shipped in the repo), one per plug
            // direction, silenced by the effects.tone switch.
            Process { id: chimeProc }

            function chime(name) {
                if (!Services.Settings.effectsTone) return
                chimeProc.command = ["canberra-gtk-play", "-i", name]
                chimeProc.running = true
            }

            // ——— incoming call ————————————————————————————————————
            // Answer: focus the WhatsApp webapp window if it's already
            // open (the call UI lives there — accepting happens in the
            // app itself), otherwise launch it via the usual webapp
            // script. Decline: dismiss the notification (WhatsApp
            // reads the dismiss as missed) and stop the ring.
            function showCall(notification) {
                pill.currentCall = notification
                pill.callVisible = true
                callTimer.interval = 30000
                callTimer.restart()
                Services.NotifySounds.startRing()
            }

            function endCall() {
                callTimer.stop()
                Services.NotifySounds.stopRing()
                pill.callVisible = false
                pill.currentCall = null
            }

            function declineCall() {
                const n = pill.currentCall
                endCall()
                if (n) Services.Notifications.dismissNotification(n)
            }

            function findWaWindow() {
                for (const t of Hyprland.toplevels.values) {
                    const cls = String(t.lastIpcObject?.class ?? t.class ?? "")
                    const tit = String(t.lastIpcObject?.title ?? t.title ?? "")
                    if (cls.indexOf("whatsapp") >= 0 || cls.indexOf("chromium") >= 0
                        || tit.indexOf("WhatsApp") >= 0)
                        return t
                }
                return null
            }

            function answerCall() {
                const w = pill.findWaWindow()
                endCall()
                if (w) {
                    const addr = w.lastIpcObject?.address ?? w.address
                    if (addr) Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + addr])
                } else {
                    Quickshell.execDetached(["bash",
                        Quickshell.env("HOME") + "/.config/quickshell/scripts/webapp-launch.sh",
                        "https://web.whatsapp.com/"])
                }
            }

            Timer {
                id: callTimer
                interval: 30000
                onTriggered: pill.endCall()
            }

            // ——— inline reply ————————————————————————————————————
            // freedesktop actions carry no text (Quickshell invoke()
            // is parameterless), so sending means invoking the app's
            // own Reply action — but the pill still collects the text
            // first: clicking Reply / the reply row morphs here with
            // a focused input that takes real keystrokes. Enter =
            // invoke + close, Esc = cancel. Typing also banks/pause
            // the notif timer so the banner can't vanish mid-sentence.
            function openReply() {
                if (!pill.currentNotification) return
                pill.replyVisible = true
                notifTimer.stop()
                Qt.callLater(() => replyInput.forceActiveFocus())
            }

            function closeReply() {
                replyInput.text = ""
                replyInput.focus = false
                pill.replyVisible = false
                pill.notifVisible = false
            }

            function sendReply() {
                const acts = Services.Notifications.chipsFor(pill.currentNotification)
                const rep = acts.find(a => /reply/i.test(a.text || ""))
                if (rep) rep.invoke()
                closeReply()
            }

            // same shape as showOsd()/osdTimer above — morph in, hold, morph
            // back. notifT0 anchors the hover bank (see the MouseArea below).
            function showNotification(notification) {
                pill.currentNotification = notification
                pill.notifVisible = true
                notifTimer.interval = 4000
                pill.notifT0 = Date.now()
                notifTimer.restart()
            }

            property real notifT0: Date.now()

            Timer {
                id: notifTimer
                interval: 4000
                onTriggered: pill.notifVisible = false
            }

            Connections {
                target: Services.Volume
                function onVolumeChanged() { pill.showOsd("volume", Services.Volume.volume) }
                function onMutedChanged() { pill.showOsd("volume", Services.Volume.volume) }
            }

            Connections {
                target: Services.Brightness
                // seeded guards the start-up read: level starts at 1.0
                // in the service, so the first real value would otherwise
                // announce itself as if the user had pressed a key
                function onLevelChanged() {
                    if (!Services.Brightness.seeded) return
                    pill.showOsd("brightness", Services.Brightness.level)
                }
            }

            // charger — ALWAYS through chargeFlip(), never straight to
            // showOsd: the flap gates above are the whole point
            Connections {
                target: Services.Battery
                function onChargingChanged() { pill.chargeFlip() }
            }

            // track change — `title` is the discriminator: position
            // heartbeats and metadata refreshes never touch it. Empty
            // title = player went away → reset the guard so the same
            // track playing again counts as new.
            Connections {
                id: mediaWatch
                target: Services.Media
                property string lastTrack: ""

                function onTitleChanged() {
                    const t = Services.Media.title
                    if (t === "") { mediaWatch.lastTrack = ""; return }
                    if (t === mediaWatch.lastTrack) return
                    mediaWatch.lastTrack = t
                    // the media card is already open — it IS the feedback
                    if (Services.Media.open || !Services.Media.hasPlayer) return
                    pill.showOsd("track", 0, 1)
                }
                function onHasPlayerChanged() {
                    if (!Services.Media.hasPlayer) mediaWatch.lastTrack = ""
                }
            }

            Connections {
                target: Services.Notifications
                function onNewNotification(notification) {
                    if (Services.Notifications.isCall(notification)) pill.showCall(notification)
                    else pill.showNotification(notification)
                }
                // the pill's copy is about to be freed — null it (and
                // morph back) before quickshell deletes the object, or
                // the click handler below would invoke a dead
                // notification and segfault the shell
                function onNotificationClosed(notification) {
                    if (pill.currentCall === notification) pill.endCall()
                    if (pill.currentNotification !== notification) return
                    pill.currentNotification = null
                    pill.notifVisible = false
                    pill.replyVisible = false
                    notifTimer.stop()
                }
            }

            // drives keyboard focus into the search field the moment the launcher opens,
            // and clears the field the moment it closes — same idea as osdTimer resetting osdVisible
            Connections {
                target: Services.Launcher
                function onOpenChanged() {
                    if (Services.Launcher.open) {
                        // only the owning bar's searchField may take focus —
                        // a second display means a second searchField
                        if (toplevel.ownsOverlay(Services.Launcher))
                            searchField.forceActiveFocus()
                    } else {
                        searchField.text = ""
                    }
                }
            }

            // Polkit: focus the password field the moment a request lands —
            // the bar surface is keyboard-Exclusive while
            // Services.Polkit.open (toplevel predicate), so this is exactly
            // the launcher recipe that already types every day.
            //
            // The request must also CLEAR panels whose focus grabs would
            // starve the field: a HyprlandFocusGrab confines keyboard to
            // its own surface list, so an open control center (advanced
            // popup) or settings window would swallow every
            // keystroke meant for this prompt. The old full-screen dialog
            // never needed this — its scrim covered the whole screen.
            Connections {
                target: Services.Polkit
                function onOpenChanged() {
                    if (Services.Polkit.open) {
                        if (Services.ControlCenter.open) Services.ControlCenter.close()
                        if (Services.SettingsApp.open) Services.SettingsApp.hide()
                        if (Services.Updates.open) Services.Updates.close()
                        // only the owning bar's field may take focus —
                        // a second display means a second field
                        if (toplevel.ownsOverlay(Services.Polkit)) {
                            polkitField.text = ""
                            Qt.callLater(() => polkitField.forceActiveFocus())
                        }
                    } else {
                        polkitField.text = ""
                    }
                }
            }

            // Clock: type-the-task-the-moment-it-opens, exactly like the
            // launcher's search field — the bar is Exclusive while
            // ClockCard.open, so focus lands on taskInput and keys flow.
            // Only the owning bar focuses (second display = second card).
            Connections {
                target: Services.ClockCard
                function onOpenChanged() {
                    if (Services.ClockCard.open) {
                        if (toplevel.ownsOverlay(Services.ClockCard))
                            Qt.callLater(() => clockCardView.focusTaskInput())
                    } else {
                        clockCardView.clearTaskInput()
                    }
                }
            }

            // The media card has no text field, but the pill's Keys
            // handler still needs an activeFocusItem to receive Escape —
            // same reason the CC open path forces focus onto the pill.
            Connections {
                target: Services.Media
                function onOpenChanged() {
                    if (Services.Media.open && toplevel.ownsOverlay(Services.Media))
                        Qt.callLater(() => pill.forceActiveFocus())
                }
            }

            // Same as media: no text field, but the pill needs an
            // activeFocusItem so its Keys handler receives Escape.
            Connections {
                target: Services.ScreenRecording
                function onOpenChanged() {
                    if (Services.ScreenRecording.open && toplevel.ownsOverlay(Services.ScreenRecording))
                        Qt.callLater(() => pill.forceActiveFocus())
                }
            }

            Connections {
                target: Services.Updates
                function onOpenChanged() {
                    if (Services.Updates.open && toplevel.ownsOverlay(Services.Updates))
                        Qt.callLater(() => pill.forceActiveFocus())
                }
            }

            StatusBar {
                id: statusBar
                pill: pill
            }

            Row {
                id: osdContent
                anchors.centerIn: parent
                spacing: 10
                opacity: pill.mode === "osd"
                    && (pill.osdType === "volume" || pill.osdType === "brightness") ? 1 : 0
                visible: (pill.mode === "osd") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Text {
                    font.family: Services.Fonts.family
                    anchors.verticalCenter: parent.verticalCenter
                    color: Services.Colors.text
                    font.pixelSize: 16
                    text: {
                        if (pill.osdType === "volume") return Services.Volume.muted ? "󰝟" : "󰕾"
                        return "󰃟"
                    }
                }

                // scrubbable level control — the same frost slider the
                // settings rows and widget studio use (M3 track/handle).
                // showValueLabel is off: the floating bubble would clip
                // on the panel window's top edge (floatGap is 8, the
                // bubble needs ~32 above the handle) — the readout on
                // the right carries the number instead, always-on
                // instead of press-only.
                SettingsFrostSlider {
                    id: osdSlider
                    width: 140
                    height: 30
                    from: 0
                    to: 100
                    step: 1
                    suffix: "%"
                    showValueLabel: false
                    // held = the pointer owns the value; at rest the
                    // real level (clamped: pipewire sinks can be
                    // amplified past 1.0)
                    value: pill.osdScrub ? pill.osdScrubV
                        : Math.min(100, pill.osdValue * 100)

                    onMoved: v => {
                        pill.osdScrubSettle.stop()
                        pill.osdScrub = true
                        pill.osdScrubV = v
                        pill.osdApply(v)
                    }
                    onCommitted: v => {
                        pill.osdScrubV = v
                        pill.osdApply(v)
                        pill.osdScrubSettle.restart()
                    }
                    // a press-and-hold without motion must not let
                    // osdTimer drop the OSD out from under the pointer
                    onPressedChanged: {
                        if (osdSlider.pressed) osdTimer.stop()
                        else if (!osdHover.hovered) osdTimer.restart()
                    }
                    // hovering the OSD holds it open too — travelling
                    // from the volume key to the slider shouldn't race
                    // the 1.8s hide; leaving (unpressed) arms it again
                    HoverHandler {
                        id: osdHover
                        onHoveredChanged: {
                            if (osdHover.hovered) osdTimer.stop()
                            else if (!osdSlider.pressed) osdTimer.restart()
                        }
                    }
                    Accessible.name: pill.osdType === "volume" ? "Volume" : "Brightness"
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Services.Fonts.family
                    font.pixelSize: 13
                    font.bold: true
                    color: Services.Colors.text
                    text: Math.round(pill.osdScrub ? pill.osdScrubV
                        : Math.min(100, pill.osdValue * 100)) + "%"
                }
            }

            // charger flash — shares the osd slot with the level glance
            // (same compact 220×35 bar), state word beside the percentage
            // so it reads at a glance without counting icon segments
            Row {
                id: chargeContent
                anchors.centerIn: parent
                spacing: 8
                opacity: pill.mode === "osd" && pill.osdType === "charge" ? 1 : 0
                visible: (pill.mode === "osd") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Widgets.MaterialIconSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 20
                    customColor: Services.Battery.charging ? Services.Colors.accent
                                                     : Services.Colors.textMuted
                    content: Services.Battery.charging ? "battery_charging_full" : "battery_full"
                }

                Text {
                    font.family: Services.Fonts.family
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 13
                    font.bold: true
                    color: Services.Colors.text
                    text: pill.osdValue + "%"
                }

                Text {
                    font.family: Services.Fonts.family
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    color: Services.Colors.textMuted
                    text: Services.Battery.charging ? "Charging" : "On battery"
                }
            }

            // track swap — art + two lines, the capsule's tallest flash.
            // Clicking it opens the media card (same surface, no new
            // window), which also pre-empts the flash: mode "media" wins
            // the chain over "osd".
            Item {
                id: trackContent
                anchors.centerIn: parent
                width: trackRow.width
                height: trackRow.height
                opacity: pill.mode === "osd" && pill.osdType === "track" ? 1 : 0
                visible: (pill.mode === "osd") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                // Wrapper, not a bare Row: a Row refuses fill/centerIn anchors
                // on its children (it would stop laying out), so the click
                // layer lives on this Item and the Row only positions pixels.
                // The Item takes its size from the Row, never the other way
                // round — no binding loop.
                Row {
                    id: trackRow
                    spacing: 10

                    Rectangle {
                        width: 40
                        height: 40
                        radius: 12  // Nebula: thumb radius
                        color: Services.Colors.surfaceAlt
                        clip: true
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            anchors.fill: parent
                            source: Services.Media.artUrl
                            visible: Services.Media.artUrl !== ""
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                            cache: true
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.centerIn: parent
                            visible: Services.Media.artUrl === ""
                            text: "\uf385"
                            font.pixelSize: 18
                            color: Services.Colors.textMuted
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 350
                        spacing: 2

                        Text {
                            width: parent.width
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                            color: Services.Colors.text
                            text: Services.Media.title
                        }

                        Text {
                            width: parent.width
                            font.family: Services.Fonts.family
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            color: Services.Colors.textMuted
                            text: Services.Media.artist
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.Media.toggle()
                }
            }

            // pill morphs to show the latest notification for a few seconds, then
            // fades back to normalContent — identical mechanism to osdContent above,
            // just triggered by Services.Notifications instead of Volume/Brightness.
            // Column instead of Row so a long body wraps downward and pill.height
            // (bound to notificationContent.implicitHeight above) grows to fit it,
            // instead of eliding to one line.
            Column {
                id: notificationContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 4
                opacity: pill.mode === "notif" ? 1 : 0
                visible: (pill.mode === "notif") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Row {
                    width: parent.width
                    spacing: 8

                    Widgets.MaterialIconSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 18
                        customColor: {
                            if (!pill.currentNotification) return Services.Colors.text
                            if (pill.currentNotification.urgency === NotificationUrgency.Critical) return Services.Colors.critical
                            if (pill.currentNotification.urgency === NotificationUrgency.Low) return Services.Colors.low
                            return Services.Colors.accent
                        }
                        content: "notifications"
                    }

                    Text {
                        font.family: Services.Fonts.family
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 26
                        font.pixelSize: 13
                        font.bold: true
                        elide: Text.ElideRight
                        color: Services.Colors.text
                        text: pill.currentNotification ? pill.currentNotification.summary : ""
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    width: parent.width
                    visible: text.length > 0
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    color: Services.Colors.accent
                    text: pill.currentNotification ? pill.currentNotification.body : ""
                }

                // action chips — one per labelled action on the notification
                // (e.g. "Reply", "Mark read"). Clicking a chip runs that
                // action and morphs the pill back; the row itself already
                // runs the default action, so chips are the extras.
                Row {
                    width: parent.width
                    spacing: 6
                    z: 2   // above the click overlay below — chips must win hit-testing
                    visible: pill.currentNotification && Services.Notifications.chipsFor(pill.currentNotification).length > 0
                    Repeater {
                        model: Services.Notifications.chipsFor(pill.currentNotification)
                        delegate: Text {
                            font.family: Services.Fonts.family
                            font.pixelSize: 11
                            font.bold: true
                            color: Services.Colors.accent
                            text: modelData.text
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    // Reply opens the focused reply
                                    // mode instead of invoking blind —
                                    // every other chip invokes directly
                                    if (/reply/i.test(modelData.text || "")) {
                                        pill.openReply()
                                    } else {
                                        modelData.invoke()
                                        pill.notifVisible = false
                                    }
                                }
                            }
                        }
                    }
                }

                // reply affordance row — clicking morphs into the
                // dedicated reply mode below (focused input, real
                // keystrokes). This row itself is just the door.
                Row {
                    width: parent.width
                    spacing: 6
                    z: 2   // above the click overlay — clicking through to reply mode must win
                    visible: pill.currentNotification
                        && Services.Notifications.chipsFor(pill.currentNotification).some(a => /reply/i.test(a.text || ""))
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 40; height: 30; radius: 15
                        color: Services.Colors.surfaceContainerHighest
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            font.family: Services.Fonts.family
                            font.pixelSize: 12
                            color: Services.Colors.textMuted
                            text: "Reply…"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.TextCursor
                            onClicked: pill.openReply()
                        }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34; height: 30; radius: 15
                        color: Services.Colors.surfaceContainerHigh
                        Widgets.MaterialIconSymbol {
                            anchors.centerIn: parent
                            content: "send"; iconSize: 15
                            customColor: Services.Colors.accent
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pill.openReply()
                        }
                    }
                }
            }

            // ——— reply mode ——————————————————————————————————————
            // Dedicated focused input: sender line + field + send.
            // Mode "reply" outranks osd/call/notif while up. The field
            // takes real keystrokes (keyboard grab via the bar
            // surface's focus handling — same path as the launcher
            // search field); Enter sends via the app's Reply action,
            // Esc cancels back to rest.
            Column {
                id: replyContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 4
                opacity: pill.mode === "reply" ? 1 : 0
                visible: (pill.mode === "reply") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Row {
                    width: parent.width
                    spacing: 6
                    Widgets.MaterialIconSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        iconSize: 14
                        customColor: Services.Colors.accent
                        content: "reply"
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                        font.bold: true
                        color: Services.Colors.textMuted
                        elide: Text.ElideRight
                        width: parent.width - 26
                        text: pill.currentNotification
                            ? "Reply to " + pill.currentNotification.summary : "Reply"
                    }
                }

                Row {
                    width: parent.width
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 44; height: 36; radius: 18
                        color: Services.Colors.surfaceContainerHighest
                        border.width: replyInput.activeFocus ? 1.5 : 1
                        border.color: replyInput.activeFocus ? Services.Colors.accent
                            : Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
                                      Services.Colors.outlineVariant.b, 0.35)
                        TextInput {
                            id: replyInput
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            color: Services.Colors.text
                            selectionColor: Services.Colors.accent
                            selectedTextColor: Services.Colors.primaryText
                            clip: true
                            Keys.onReturnPressed: pill.sendReply()
                            Keys.onEscapePressed: pill.closeReply()
                            onActiveFocusChanged: {
                                if (activeFocus) { pill.replyVisible = true; notifTimer.stop() }
                            }
                        }
                        Text {
                            visible: replyInput.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            color: Services.Colors.textMuted
                            text: "Type a reply…"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.IBeamCursor
                            onClicked: replyInput.forceActiveFocus()
                        }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38; height: 36; radius: 18
                        color: Services.Colors.accent
                        scale: replySendMa.pressed ? 0.92 : 1
                        Behavior on scale { NumberAnimation { duration: Services.Motion.short2; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }
                        Widgets.MaterialIconSymbol {
                            anchors.centerIn: parent
                            content: "send"; iconSize: 16
                            customColor: Services.Colors.primaryText
                        }
                        MouseArea {
                            id: replySendMa
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pill.sendReply()
                        }
                    }
                }
            }

            // ——— incoming call card ————————————————————————————————
            // Avatar ring + caller + Answer/Decline. Shown instead of
            // notificationContent for call notifications (mode "call"
            // outranks "notif"); rings via NotifySounds while up.
            Row {
                id: callContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12
                opacity: pill.mode === "call" ? 1 : 0
                visible: (pill.mode === "call") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                // avatar ring — pulsing while it waits for an answer
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 56; height: 56
                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        color: "transparent"
                        border.width: 2
                        border.color: Services.Colors.accent
                        opacity: 0.5
                        scale: 1
                        SequentialAnimation on scale {
                            loops: Animation.Infinite
                            running: pill.callVisible && Services.Motion.motionOn
                            NumberAnimation { to: 1.18; duration: Services.Motion.medium3; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                            NumberAnimation { to: 1; duration: Services.Motion.medium3; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                        }
                        SequentialAnimation on opacity {
                            loops: Animation.Infinite
                            running: pill.callVisible && Services.Motion.motionOn
                            NumberAnimation { to: 0.9; duration: Services.Motion.medium3 }
                            NumberAnimation { to: 0.35; duration: Services.Motion.medium3 }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        color: Services.Colors.surfaceContainerHighest
                        Text {
                            anchors.centerIn: parent
                            font.family: Services.Fonts.family
                            font.pixelSize: 20
                            font.bold: true
                            color: Services.Colors.accent
                            text: {
                                const s = pill.currentCall ? (pill.currentCall.summary || "") : ""
                                return s.length > 0 ? s.charAt(0).toUpperCase() : "?"
                            }
                        }
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    width: 150

                    Text {
                        width: parent.width
                        font.family: Services.Fonts.family
                        font.pixelSize: 14
                        font.bold: true
                        elide: Text.ElideRight
                        color: Services.Colors.text
                        text: pill.currentCall ? pill.currentCall.summary : ""
                    }
                    Text {
                        width: parent.width
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        color: Services.Colors.textMuted
                        text: pill.currentCall ? pill.currentCall.body : ""
                    }
                }

                // decline
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: 44; radius: 22
                    color: Services.Colors.critical
                    scale: declineMa.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: Services.Motion.short2; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }
                    Widgets.MaterialIconSymbol {
                        anchors.centerIn: parent
                        content: "call_end"; iconSize: 20
                        customColor: Services.Colors.primaryText
                    }
                    MouseArea {
                        id: declineMa
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pill.declineCall()
                    }
                }

                // answer — green, with a readiness pulse
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 52; height: 44; radius: 22
                    color: Services.Colors.accent
                    scale: answerMa.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: Services.Motion.short2; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }
                    Widgets.MaterialIconSymbol {
                        anchors.centerIn: parent
                        content: "call"; iconSize: 20
                        customColor: Services.Colors.primaryText
                    }
                    MouseArea {
                        id: answerMa
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pill.answerCall()
                    }
                }
            }

            // clicking the notification message runs its default action —
            // e.g. "Screenshot taken" → opens the shot in tensaku;
            // right-click dismisses it now instead of waiting out
            // notifTimer. Hovering banks the 4s clock the same way the
            // popup card does — leave and it resumes with time left.
            // Sibling overlay on notificationContent, disabled whenever
            // the pill has morphed back so it can't eat clicks in other
            // pill modes.
            MouseArea {
                anchors.fill: notificationContent
                enabled: pill.mode === "notif"
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                    if (notifTimer.running)
                        notifTimer.interval = Math.max(500, notifTimer.interval - (Date.now() - pill.notifT0))
                    notifTimer.stop()
                }
                onExited: {
                    pill.notifT0 = Date.now()
                    notifTimer.restart()
                }
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        Services.Notifications.dismissNotification(pill.currentNotification)
                        pill.notifVisible = false   // morph back immediately
                    } else {
                        Services.Notifications.invokeDefault(pill.currentNotification)
                    }
                }
            }

            // the REAL search input AND results list now live here, in the same
            // window as toplevel — one bar, many functions. Used to be just the
            // input, with results in a separate PopupWindow underneath (see git
            // history / launcherPopup, now removed); folded together so the pill
            // itself grows to show results, same idea as notificationContent.
            Column {
                id: launcherContent
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 12
                spacing: 8
                opacity: pill.mode === "launcher" ? 1 : 0
                visible: (pill.mode === "launcher") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                // M3 search bar — tonal pill, accent ring while typing,
                // clear button once there's text
                Rectangle {
                    width: parent.width
                    height: 48
                    radius: 24
                    color: Services.Colors.surfaceContainerHighest
                    border.width: 1.5
                    border.color: searchField.activeFocus
                        ? Services.Colors.accent : "transparent"

                    Behavior on border.color {
                        ColorAnimation {
                            duration: Services.Motion.effectsFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.standardCurve
                        }
                    }

                    Row {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 10
                    spacing: 10

                    Widgets.MaterialIconSymbol {
                        content: "search"
                        iconSize: 20
                        customColor: searchField.activeFocus
                            ? Services.Colors.accent : Services.Colors.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TextInput {
                        font.family: Services.Fonts.family
                        id: searchField
                        width: parent.width - 86
                        color: Services.Colors.text
                        font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                        onTextChanged: Services.Launcher.query = text

                        // placeholder: TextInput has no placeholderText of
                        // its own, so it's a zero-hit child painted over the
                        // text origin — clicks fall through to the input.
                        // Spells out the query languages: plain text is
                        // apps only, ">" switches to the settings catalog,
                        // ":" to the emoji list, and a math expression gets
                        // an answer row on top. width+elide so the hint
                        // truncates instead of running under the clip.
                        Text {
                            font.family: Services.Fonts.family
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: searchField.width
                            elide: Text.ElideRight
                            visible: searchField.text === ""
                            text: "apps — \">\" settings — \":\" emoji — math"
                            color: Services.Colors.text
                            opacity: 0.45
                            font.pixelSize: 14
                        }

                        Keys.onPressed: (event) => {
                            // The delete confirm is modal: while it is up,
                            // every key belongs to it — typing included, so
                            // the query cannot change under the dialog.
                            if (Services.Launcher.confirmDelete) {
                                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Delete) {
                                    Services.Launcher.confirmCancel()
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    Services.Launcher.confirmAccept()
                                } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up
                                        || event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                                    // two buttons: any arrow flips the pick
                                    Services.Launcher.confirmChoice = Services.Launcher.confirmChoice === 0 ? 1 : 0
                                }
                                event.accepted = true
                            } else if (event.key === Qt.Key_Delete) {
                                // Delete on a selected row opens the confirm;
                                // swallow it only when a dialog actually opened
                                // (settings rows have nothing to uninstall)
                                Services.Launcher.requestDelete()
                                event.accepted = Services.Launcher.confirmDelete
                            } else if (event.key === Qt.Key_Escape) {
                                Services.Launcher.closeLauncher()
                                event.accepted = true
                            } else if (event.key === Qt.Key_Down) {
                                Services.Launcher.moveSelection(1)
                                resultsList.positionViewAtIndex(Services.Launcher.selectedIndex, ListView.Contain)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Up) {
                                Services.Launcher.moveSelection(-1)
                                resultsList.positionViewAtIndex(Services.Launcher.selectedIndex, ListView.Contain)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                Services.Launcher.launchSelected()
                                event.accepted = true
                            }
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 28; height: 28; radius: 14
                        visible: searchField.text.length > 0
                        color: clearMa.containsMouse
                            ? Services.Colors.surfaceContainerHighest : "transparent"
                        scale: clearMa.pressed ? 0.9 : 1

                        Behavior on scale {
                            SpringAnimation {
                                spring: Services.Motion.popSpring
                                damping: Services.Motion.popDamping
                            }
                        }

                        Widgets.MaterialIconSymbol {
                            anchors.centerIn: parent
                            content: "close"
                            iconSize: 16
                            customColor: Services.Colors.textMuted
                        }

                        MouseArea {
                            id: clearMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                searchField.text = ""
                                searchField.forceActiveFocus()
                            }
                        }
                    }
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    visible: Services.Launcher.results.length === 0
                    width: parent.width
                    height: 40
                    verticalAlignment: Text.AlignVCenter
                    color: Services.Colors.text
                    opacity: 0.6
                    font.pixelSize: 12
                    // each prefix has exactly one haystack — name the one
                    // that was actually searched
                    text: Services.Launcher.query.trim().startsWith(">")
                        ? "No settings match"
                        : Services.Launcher.query.trim().startsWith(":")
                        ? "No emoji match"
                        : "No apps match"
                }

                // Pinned favorites + recent — icon-only grid, no text.
                // Shows only when the query is empty; the regular results
                // list below carries the full app list.
                Flow {
                    id: pinnedGrid
                    width: parent.width
                    visible: Services.Launcher.pinnedResults.length > 0
                    spacing: 12

                    Repeater {
                        model: Services.Launcher.pinnedResults

                        delegate: Item {
                            width: 56
                            height: 56

                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: pinnedArea.containsMouse
                                    ? Services.Colors.surfaceContainerHighest
                                    : Services.Colors.surfaceContainerHigh
                                scale: pinnedArea.pressed ? 0.93 : 1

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

                                IconImage {
                                    anchors.centerIn: parent
                                    implicitSize: 32
                                    source: modelData.icon !== ""
                                        ? Quickshell.iconPath(modelData.icon, true) : ""
                                }
                            }

                            MouseArea {
                                id: pinnedArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    modelData.execute()
                                    Services.Launcher.closeLauncher()
                                }
                            }

                            // tooltip on hover
                            Rectangle {
                                anchors.top: parent.bottom
                                anchors.topMargin: 4
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: tipText.implicitWidth + 12
                                height: 22
                                radius: 10  // Nebula: CustomToolTip radius
                                color: Services.Colors.surfaceAlt
                                visible: pinnedArea.containsMouse

                                Text {
                                    id: tipText
                                    anchors.centerIn: parent
                                    font.family: Services.Fonts.family
                                    font.pixelSize: 11
                                    color: Services.Colors.text
                                    text: modelData.name
                                }
                            }
                        }
                    }
                }

                ListView {
                    id: resultsList
                    width: parent.width
                    height: pill.launcherListHeight()
                    visible: Services.Launcher.results.length > 0
                    clip: true
                    model: Services.Launcher.results
                    currentIndex: Services.Launcher.selectedIndex

                    // same spring as the pill's own width/height Behaviors —
                    // list and container move in lockstep instead of the list
                    // snapping to its new size while the pill smoothly grows toward it
                    Behavior on height { SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping } }

                    delegate: Rectangle {
                        width: resultsList.width
                        height: 44
                        radius: 12  // Nebula: medium
                        // the selection is painted once by selPill below, not
                        // per row — two rows crossfading (old design) read as
                        // nothing on an all-dark theme; one moving block reads
                        // as the selection pouring from row to row. Hover
                        // paints a translucent tonal layer INSIDE the row —
                        // opaque would cover selPill.
                        color: "transparent"
                        readonly property bool current: index === Services.Launcher.selectedIndex

                        Rectangle {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            radius: 22
                            color: Qt.rgba(Services.Colors.surfaceContainerHighest.r,
                                           Services.Colors.surfaceContainerHighest.g,
                                           Services.Colors.surfaceContainerHighest.b, 0.45)
                            opacity: (rowMa.containsMouse && !current) ? 1 : 0
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Services.Motion.effectsFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.standardCurve
                                }
                            }
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10

                            IconImage {
                                implicitSize: 28
                                visible: !modelData.glyph
                                source: modelData.icon !== "" ? Quickshell.iconPath(modelData.icon, true) : ""
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            // ":" emoji rows carry the character itself —
                            // painted in the color emoji font, since no
                            // theme icon exists for it
                            Text {
                                visible: !!modelData.glyph
                                anchors.verticalCenter: parent.verticalCenter
                                font.family: "Noto Color Emoji"
                                font.pixelSize: 20
                                text: modelData.glyph || ""
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0
                                width: resultsList.width - 76

                                Text {
                                    font.family: Services.Fonts.family
                                    // on the accentSurface selection block the
                                    // theme text colour is the WCAG-guaranteed
                                    // ink (accentSurface floors exactly that pair)
                                    color: Services.Colors.text
                                    font.pixelSize: 13
                                    font.bold: current
                                    elide: Text.ElideRight
                                    width: parent.width
                                    text: modelData.name
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    visible: !modelData.glyph
                                        && !!(modelData.comment && modelData.comment !== "")
                                    color: current ? Services.Colors.text
                                                   : Services.Colors.textMuted
                                    opacity: current ? 0.7 : 1
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    width: parent.width
                                    text: modelData.comment || ""
                                }
                            }
                        }

                        MouseArea {
                            id: rowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Services.Launcher.launch(modelData)
                                Services.Launcher.closeLauncher()
                            }
                        }
                    }

                    // One accent block for the whole list — it lives in
                    // content coordinates (parent = contentItem) so it rides
                    // every scroll for free and always sits under currentItem.
                    // The bounce spring is Motion.qml's own M3E slot for
                    // "indicator slides", and springs retarget with velocity:
                    // holding an arrow key pours continuously instead of
                    // restarting per row (this is the "colour pours from one
                    // selected to the other" behaviour). accentSurface keeps
                    // the block on-theme but floors the label-on-pill
                    // contrast — kanagawa derives primary == on_background,
                    // which used to paint the app names in the pill's own
                    // colour.
                    Rectangle {
                        id: selPill
                        parent: resultsList.contentItem
                        z: -1
                        // 10px side margins keep the pill's rounded caps clear
                        // of the position rail (listRail sits at width-6): a
                        // full-width pill put the thumb's straight edge right
                        // through the cap curve, painting a notch/tab on the
                        // selected row's right end.
                        x: 10
                        y: resultsList.currentItem ? resultsList.currentItem.y : 0
                        width: resultsList.width - 20
                        height: 44
                        radius: 22  // Nebula: selection pill = h/2
                        visible: resultsList.currentItem != null
                        color: Services.Colors.accentSurface

                        Behavior on y {
                            SpringAnimation {
                                spring: Services.Motion.bounceSpring
                                damping: Services.Motion.bounceDamping
                            }
                        }
                    }

                    // slim position rail — the list caps at 6 rows, so this
                    // is how you can see there is more below; it hides the
                    // moment everything fits. Same content-coords parent as
                    // selPill: y adds contentY back so the thumb stays pinned
                    // to the viewport while scrolling happens underneath it.
                    Rectangle {
                        id: listRail
                        parent: resultsList.contentItem
                        z: 1
                        readonly property bool scrollable: resultsList.contentHeight > resultsList.height
                        readonly property real trackH: resultsList.height - 8
                        readonly property real thumbH: Math.min(trackH, Math.max(20, resultsList.height * resultsList.height / Math.max(1, resultsList.contentHeight)))

                        x: resultsList.width - 6
                        y: resultsList.contentY + 4 + (scrollable
                            ? (resultsList.contentY / (resultsList.contentHeight - resultsList.height)) * (trackH - thumbH)
                            : 0)
                        width: 4
                        height: scrollable ? thumbH : 0
                        radius: 2
                        visible: scrollable
                        color: Services.Colors.accent
                        opacity: 0.55
                    }
                }
            }

            // Delete confirmation — sits OVER the list area instead of
            // swapping content, so the row that opened it stays visible
            // behind. confirmOverlayHeight() makes the overlay (and with it
            // the pill) at least as tall as the dialog box, so a short
            // search result can't crop it. Modal by construction: the
            // MouseArea swallows clicks (rows behind must not launch mid-
            // dialog) and searchField's key handler routes every key here
            // while visible.
            Rectangle {
                id: deleteConfirm
                visible: Services.Launcher.confirmDelete && pill.mode === "launcher"
                x: launcherContent.x
                y: launcherContent.y + 56    // search bar (48) + Column spacing (8)
                width: launcherContent.width
                height: pill.confirmOverlayHeight()
                color: "transparent"
                z: 10

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onPressed: (mouse) => mouse.accepted = true
                }

                Rectangle {   // the dialog box
                    anchors.centerIn: parent
                    width: parent.width - 16
                    height: deleteBody.implicitHeight + 26
                    radius: 20  // Nebula: dialog card = extraLarge
                    color: Services.Colors.surface
                    border.width: 1
                    border.color: Services.Colors.accent

                    Column {
                        id: deleteBody
                        anchors.centerIn: parent
                        width: parent.width - 24
                        spacing: 12

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 10

                            IconImage {
                                implicitSize: 26
                                anchors.verticalCenter: parent.verticalCenter
                                source: Services.Launcher.confirmEntry && Services.Launcher.confirmEntry.icon !== ""
                                    ? Quickshell.iconPath(Services.Launcher.confirmEntry.icon, true) : ""
                            }

                            Column {
                                spacing: 2
                                anchors.verticalCenter: parent.verticalCenter

                                Text {
                                    font.family: Services.Fonts.family
                                    color: Services.Colors.accent
                                    font.pixelSize: 14
                                    font.bold: true
                                    text: Services.Launcher.confirmEntry ? Services.Launcher.confirmEntry.name : ""
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    color: Services.Colors.textMuted
                                    font.pixelSize: 11
                                    text: Services.Launcher.confirmEntry && Services.Launcher.isWebapp(Services.Launcher.confirmEntry)
                                        ? "web app — deletes this launcher"
                                        : "app — opens a terminal to uninstall"
                                }
                            }
                        }

                        Text {
                            font.family: Services.Fonts.family
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            color: Services.Colors.text
                            font.pixelSize: 12
                            text: Services.Launcher.confirmEntry && Services.Launcher.isWebapp(Services.Launcher.confirmEntry)
                                ? "Delete this web app?"
                                : "Uninstall this app?"
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 12

                            Rectangle {   // Yes
                                width: yesLabel.implicitWidth + 32
                                height: 30
                                radius: 15  // Nebula: button pill = h/2
                                color: Services.Launcher.confirmChoice === 0 ? Services.Colors.error : "transparent"
                                border.width: Services.Launcher.confirmChoice === 0 ? 0 : 1
                                border.color: Services.Colors.error

                                Text {
                                    font.family: Services.Fonts.family
                                    id: yesLabel
                                    anchors.centerIn: parent
                                    text: "Yes"
                                    font.pixelSize: 13
                                    font.bold: Services.Launcher.confirmChoice === 0
                                    color: Services.Launcher.confirmChoice === 0
                                        ? Services.Colors.errorText : Services.Colors.error
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Services.Launcher.confirmChoice = 0
                                        Services.Launcher.confirmAccept()
                                    }
                                }
                            }

                            Rectangle {   // No
                                width: noLabel.implicitWidth + 32
                                height: 30
                                radius: 15  // Nebula: button pill = h/2
                                color: Services.Launcher.confirmChoice === 1 ? Services.Colors.accentSurface : "transparent"
                                border.width: Services.Launcher.confirmChoice === 1 ? 0 : 1
                                border.color: Services.Colors.outlineVariant

                                Text {
                                    font.family: Services.Fonts.family
                                    id: noLabel
                                    anchors.centerIn: parent
                                    text: "No"
                                    font.pixelSize: 13
                                    font.bold: Services.Launcher.confirmChoice === 1
                                    color: Services.Launcher.confirmChoice === 1
                                        ? Services.Colors.primaryText : Services.Colors.text
                                    opacity: Services.Launcher.confirmChoice === 1 ? 1 : 0.85
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Services.Launcher.confirmChoice = 1
                                        Services.Launcher.confirmAccept()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // theme picker + power menu now live in modules/ instead of inline
            // here — same reasoning as the file getting long: the mode/size
            // logic (above) stays in Bar.qml, the actual markup moved out.
            PillThemeContent {
                anchors.margins: 12
                active: pill.mode === "theme"
            }

            PillWallpaperContent {
                anchors.margins: 12
                active: pill.mode === "wallpaper"
            }

            PillPowerContent {
                active: pill.mode === "power"
                onActionTriggered: (command) => {
                    powerProcess.command = command
                    powerProcess.running = true
                }
            }

            // clipboard history, extracted like theme/power: Bar keeps the
            // mode/size logic (above), the markup lives in modules/
            PillClipboardContent {
                id: clipboardContent
                anchors.margins: 12
                active: pill.mode === "clipboard"
            }

            // Control center folded in the same way — ControlCenterPanel is
            // already a self-contained 760x440 component (draws its own
            // background/radius), so no extraction needed, just center it
            // and gate its opacity by mode like everything else here.
            Item {
                anchors.fill: parent
                opacity: pill.mode === "controlcenter" ? 1 : 0
                visible: (pill.mode === "controlcenter") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                ControlCenterPanel {
                    anchors.centerIn: parent
                }
            }

            // Clock card folded in the same way — the pill itself morphs to
            // 620x520 (modes.clock) and ClockCardPopup centers inside it.
            // Replaces the old clockPopup PopupWindow: no separate window,
            // no anchor math, always drawn in the bar's own layer.
            Item {
                anchors.fill: parent
                opacity: pill.mode === "clock" ? 1 : 0
                visible: (pill.mode === "clock") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                ClockCardPopup {
                    id: clockCardView
                    anchors.centerIn: parent
                }
            }

            // Media card folded in the same way — clicking the visualiser
            // in the rest row morphs the pill to 528x240 (modes.media) and
            // this card centers inside. Replaces the old detached popup
            // window + the activity chip it hung off: one surface, no
            // anchor math, drawn in the bar's own layer like the clock.
            // Header, progress rail (click/drag to seek), transport — the
            // rail's position ticks come from Media.qml's Timer, which only
            // runs while this card is open so the closed bar never pays
            // for a 1s heartbeat.
            Item {
                anchors.fill: parent
                opacity: pill.mode === "media" ? 1 : 0
                visible: (pill.mode === "media") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Rectangle {
                    id: mediaCard
                    width: 500
                    height: 212
                    anchors.centerIn: parent
                    // M3 Expressive: tonal container (surfaceContainerHigh),
                    // extra-large 28dp corners, hairline outlineVariant —
                    // no hard low border
                    color: Services.Colors.surfaceContainerHigh
                    radius: 28
                    border.width: 1
                    border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                          Services.Colors.outlineVariant.g,
                                          Services.Colors.outlineVariant.b, 0.35)

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        spacing: 10

                        // header — art thumb, title/artist, app icon
                        Row {
                            width: parent.width
                            height: 72
                            spacing: 12

                            Rectangle {
                                id: artFrame
                                width: 76
                                height: 76
                                radius: 20
                                color: Services.Colors.surfaceContainerHighest
                                clip: true
                                anchors.verticalCenter: parent.verticalCenter

                                Image {
                                    anchors.fill: parent
                                    source: Services.Media.artUrl
                                    visible: Services.Media.artUrl !== ""
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                    asynchronous: true
                                    cache: true
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    visible: Services.Media.artUrl === ""
                                    content: "music_note"
                                    iconSize: 32
                                    customColor: Services.Colors.textMuted
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.togglePlay()
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 88
                                spacing: 4

                                Row {
                                    width: parent.width
                                    spacing: 8

                                    Text {
                                        font.family: Services.Fonts.family
                                        width: Math.max(0, parent.width - appGlyph.width - 8)
                                        elide: Text.ElideRight
                                        verticalAlignment: Text.AlignVCenter
                                        text: Services.Media.title
                                        color: Services.Colors.text
                                        font.pixelSize: 16
                                        font.bold: true
                                    }

                                    // source chip — tonal circle carrying the
                                    // real themed icon when the theme has one
                                    // (resolves the frame the player registers),
                                    // a Material glyph otherwise
                                    Rectangle {
                                        id: appGlyph
                                        width: 26
                                        height: 26
                                        radius: 13
                                        color: Services.Colors.surfaceContainerHighest
                                        anchors.verticalCenter: parent.verticalCenter

                                        Image {
                                            id: appIconImg
                                            anchors.centerIn: parent
                                            width: 17
                                            height: 17
                                            source: Services.Media.appIconSource
                                            visible: source.toString() !== ""
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                            // MUST stay synchronous: this
                                            // source is image://icon/*, and
                                            // quickshell's IconImageProvider
                                            // calls QIcon::pixmap() — GUI
                                            // thread only. An async load runs
                                            // it on QQuickPixmapReader and
                                            // aborts the shell (__cxa_pure_
                                            // virtual in QPlatformPixmap),
                                            // which is the unlock crash.
                                            asynchronous: false
                                            cache: true
                                        }

                                        Widgets.MaterialIconSymbol {
                                            anchors.centerIn: parent
                                            visible: !appIconImg.visible
                                            content: Services.Media.appIconName
                                            iconSize: 15
                                            customColor: Services.Colors.accent
                                        }
                                    }
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: Services.Media.artist
                                    color: Services.Colors.textMuted
                                    font.pixelSize: 12
                                }
                            }
                        }

                        // progress — elapsed · seekable rail · duration.
                        // Click/drag seeks (Media.seek guards on canSeek
                        // and length, so live radio stays inert); players
                        // that report no length get a flat muted rail with
                        // a LIVE tag instead of a fill. Position advances
                        // via the open-gated 1s Timer in services/Media.qml
                        // — the closed bar never ticks.
                        Row {
                            id: progressRow
                            width: parent.width
                            height: 16
                            spacing: 10

                            readonly property real frac: {
                                if (Services.Media.length <= 0) return 0
                                return Math.max(0, Math.min(1, Services.Media.position / Services.Media.length))
                            }

                            Text {
                                id: progressElapsed
                                width: 36
                                height: parent.height
                                verticalAlignment: Text.AlignVCenter
                                font.family: Services.Fonts.family
                                font.pixelSize: 11
                                color: Services.Colors.textMuted
                                text: Services.Media.position > 0
                                    ? Services.Media.formatTime(Services.Media.position) : ""
                            }

                            Item {
                                id: rail
                                height: parent.height
                                width: parent.width - progressElapsed.width - progressTotal.width - (progressRow.spacing * 2)

                                // M3 Expressive wavy progress (widgets kit):
                                // the active segment ripples while playing
                                // and settles flat when paused (amp ramp in
                                // the component); no-length streams (live
                                // radio) fall back to its indeterminate
                                // sweep instead of a dead flat rail.
                                // motionOn=false drops both to a flat seek
                                // bar (amp 0, determinate at frac).
                                Widgets.M3WavyProgressBar {
                                    anchors.fill: parent
                                    progress: progressRow.frac
                                    indeterminate: (Services.Media.length <= 0
                                        || Services.Media.liveLike)
                                        && Services.Motion.motionOn
                                    waveAmplitude: (Services.Media.playing
                                        && Services.Motion.motionOn) ? 3 : 0
                                    wavelength: 28
                                    activeThickness: 4
                                    trackThickness: 4
                                    activeColor: Services.Colors.accent
                                    trackColor: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                                        Services.Colors.text.b, 0.15)
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: (Services.Media.length > 0
                                        && Services.Media.hasPlayer
                                        && Services.Media.activePlayer.canSeek)
                                        ? Qt.PointingHandCursor : Qt.ArrowCursor

                                    function fracAt(mx) {
                                        return Math.max(0, Math.min(1, mx / width))
                                    }
                                    onPressed: (mouse) => Services.Media.seek(fracAt(mouse.x))
                                    onPositionChanged: (mouse) => {
                                        if (mouse.buttons & Qt.LeftButton)
                                            Services.Media.seek(fracAt(mouse.x))
                                    }
                                }
                            }

                            Text {
                                id: progressTotal
                                width: 36
                                height: parent.height
                                horizontalAlignment: Text.AlignRight
                                verticalAlignment: Text.AlignVCenter
                                font.family: Services.Fonts.family
                                font.pixelSize: 11
                                color: Services.Colors.textMuted
                                text: (Services.Media.length > 0 && !Services.Media.liveLike)
                                    ? Services.Media.formatTime(Services.Media.length) : "LIVE"
                            }
                        }

                        // transport — shuffle · prev · pill play · next ·
                        // repeat; hover glides on the tonal circles, the
                        // mode buttons only exist when the player speaks
                        // MPRIS shuffle/loop (Row skips invisible items)
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 20

                            Rectangle {
                                visible: Services.Media.shuffleSupported
                                width: 36
                                height: 36
                                radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                               Services.Colors.text.b, shuffleMa.containsMouse ? 0.16 : 0.08)
                                scale: shuffleMa.pressed ? 0.9 : 1
                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: "shuffle"
                                    iconSize: 17
                                    customColor: Services.Media.hasShuffle
                                        ? Services.Colors.accent : Services.Colors.textMuted
                                }

                                MouseArea {
                                    id: shuffleMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.toggleShuffle()
                                }
                            }

                            Rectangle {
                                id: prevBtn
                                width: 40
                                height: 40
                                radius: 20
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                               Services.Colors.text.b, prevMa.containsMouse ? 0.16 : 0.08)
                                scale: prevMa.pressed ? 0.9 : 1
                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: "skip_previous"
                                    iconSize: 20
                                    customColor: Services.Colors.text
                                }

                                MouseArea {
                                    id: prevMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.previous()
                                }
                            }

                            Rectangle {
                                id: playBtn
                                // M3E media transport: wide pill play button
                                width: 76
                                height: 48
                                radius: 24
                                anchors.verticalCenter: parent.verticalCenter
                                color: Services.Colors.accent
                                scale: playMa.pressed ? 0.92 : 1
                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: Services.Media.playing ? "pause" : "play_arrow"
                                    iconSize: 28
                                    fill: 1
                                    customColor: Services.Colors.primaryText
                                }

                                MouseArea {
                                    id: playMa
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.togglePlay()
                                }
                            }

                            Rectangle {
                                id: nextBtn
                                width: 40
                                height: 40
                                radius: 20
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                               Services.Colors.text.b, nextMa.containsMouse ? 0.16 : 0.08)
                                scale: nextMa.pressed ? 0.9 : 1
                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: "skip_next"
                                    iconSize: 20
                                    customColor: Services.Colors.text
                                }

                                MouseArea {
                                    id: nextMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.next()
                                }
                            }

                            Rectangle {
                                visible: Services.Media.loopSupported
                                width: 36
                                height: 36
                                radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                               Services.Colors.text.b, loopMa.containsMouse ? 0.16 : 0.08)
                                scale: loopMa.pressed ? 0.9 : 1
                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }

                                Widgets.MaterialIconSymbol {
                                    anchors.centerIn: parent
                                    content: Services.Media.loopState === 1 ? "repeat_one" : "repeat"
                                    iconSize: 17
                                    customColor: Services.Media.loopState !== 0
                                        ? Services.Colors.accent : Services.Colors.textMuted
                                }

                                MouseArea {
                                    id: loopMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Media.cycleLoop()
                                }
                            }
                        }
                    }
                }
            }

            // Overview folded the same way — SUPER+TAB (qs ipc call
            // overview cycle) morphs the pill itself into the filmstrip;
            // click-away is the outsideCatcher (panelOpen), Esc the pill's
            // Keys handler above. The keyboard selection model lives in
            // the panel component (arrow keys land here via the pill's
            // Exclusive focus while the mode is up).
            Item {
                anchors.fill: parent
                opacity: pill.mode === "overview" ? 1 : 0
                visible: (pill.mode === "overview") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                OverviewPanel {
                    anchors.fill: parent
                    anchors.margins: 18
                }
            }

            // Updates card folded the same way — the rest-row chip (or
            // `qs ipc call updates toggle`) morphs the pill to 328x420
            // (modes.updates) and the list centers inside. Replaces the
            // detached popup window + its FocusGrab: click-away is
            // the outsideCatcher (panelOpen), Esc the pill's Keys handler.
            Item {
                anchors.fill: parent
                opacity: pill.mode === "updates" ? 1 : 0
                visible: (pill.mode === "updates") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                UpdatesPopup {
                    anchors.centerIn: parent
                }
            }

            // Recording card folded the same way — the rec chip or the
            // control center's record tile morphs the pill to 308x380
            // (modes.recording) and the timer/stop card centers inside.
            // Replaces the detached popup window + its FocusGrab.
            Item {
                anchors.fill: parent
                opacity: pill.mode === "recording" ? 1 : 0
                visible: (pill.mode === "recording") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                ScreenRecordingPopup {
                    anchors.centerIn: parent
                }
            }

            // Polkit auth prompt — merged into the bar like the launcher
            // (was its own full-screen PanelWindow + scrim; see the
            // deprecated PolkitDialog.qml). The pill morphs to the prompt's
            // size (modes.polkit → 400 wide, height follows the column),
            // keyboard comes from the toplevel keyboardFocus predicate
            // (Services.Polkit.open → Exclusive, the launcher recipe), and
            // the pill mask gives the whole card input for free.
            //
            // Deliberately NOT in dismissPanels(): an auth request is
            // refused explicitly (Esc / Cancel), never by clicking away —
            // the outside catcher just swallows the click instead (the old
            // scrim's job, now panelOpen + the full-size mask region).
            Item {
                id: polkitContent
                anchors.fill: parent
                opacity: pill.mode === "polkit" ? 1 : 0
                visible: (pill.mode === "polkit") || opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Services.Motion.effectsFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                // color aliases — were `win.*` on the old dialog window
                readonly property color bg: Services.Colors.background
                readonly property color fg: Services.Colors.text
                readonly property color dim: Services.Colors.textMuted
                readonly property color accent: Services.Colors.accent
                readonly property color critical: Services.Colors.critical
                readonly property var flow: Services.Polkit.flow

                // absorbs clicks (no dismissal) and re-focuses the field so
                // a stray click never leaves the prompt typed into nowhere —
                // the old dialog's scrim MouseArea, in-pill form
                MouseArea {
                    anchors.fill: parent
                    onClicked: polkitField.forceActiveFocus()
                }

                // Esc cancels even when focus sits outside the field (keys
                // bubble from the focused item up the parent chain; the field
                // marks Escape accepted too, so the two never fight)
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Escape) {
                        Services.Polkit.cancel()
                        event.accepted = true
                    }
                }

                Column {
                    id: polkitCol
                    // plain x/y instead of anchors so the wrong-password
                    // shake can move the column (anchored items can't be
                    // offset on x)
                    x: 20 + shakeOffset
                    y: 20
                    width: parent.width - 40
                    spacing: 10

                    property real shakeOffset: 0

                    // ── header: lock + title + machine-readable action ──
                    Row {
                        width: parent.width
                        spacing: 12

                        Rectangle {
                            width: 40
                            height: 40
                            radius: 20
                            color: Services.Polkit.errorFlash ? polkitContent.critical : polkitContent.accent

                            Behavior on color {
                                ColorAnimation {
                                    duration: Services.Motion.effectsFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "\uf023"   // nf-fa-lock
                                font.family: Services.Fonts.family
                                font.pixelSize: 17
                                color: Services.Polkit.errorFlash
                                    ? Services.Colors.errorText : Services.Colors.primaryText
                            }
                        }

                        Column {
                            width: parent.width - 76
                            spacing: 2

                            Text {
                                width: parent.width
                                font.family: Services.Fonts.family
                                font.pixelSize: 15
                                font.bold: true
                                color: polkitContent.fg
                                text: "Authentication required"
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                visible: polkitContent.flow && polkitContent.flow.actionId !== ""
                                font.family: Services.Fonts.family
                                font.pixelSize: 11
                                color: polkitContent.dim
                                text: polkitContent.flow ? polkitContent.flow.actionId : ""
                                elide: Text.ElideRight
                            }
                        }

                        // brand signature, at the tail of the header so it
                        // never competes with the auth icon
                        Brand.Mark {
                            anchors.verticalCenter: parent.verticalCenter
                            markSize: 20
                            glow: 0.25
                        }
                    }

                    // ── what polkitd wants done ──
                    Text {
                        width: parent.width
                        visible: polkitContent.flow && polkitContent.flow.message !== ""
                        wrapMode: Text.WordWrap
                        font.family: Services.Fonts.family
                        font.pixelSize: 12
                        color: polkitContent.dim
                        text: polkitContent.flow ? polkitContent.flow.message : ""
                    }

                    Rectangle { width: parent.width; height: 1; color: Services.Colors.low }

                    // ── account chips, only when the flow offers a choice ──
                    Row {
                        width: parent.width
                        spacing: 6
                        visible: polkitContent.flow && polkitContent.flow.identities.length > 1

                        Text {
                            font.family: Services.Fonts.family
                            font.pixelSize: 11
                            font.bold: true
                            color: polkitContent.dim
                            text: "Account"
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Repeater {
                            model: polkitContent.flow ? polkitContent.flow.identities : []

                            Rectangle {
                                id: chip
                                required property var modelData
                                readonly property bool selected:
                                    polkitContent.flow && polkitContent.flow.selectedIdentity === modelData

                                width: chipLabel.width + 18
                                height: 24
                                radius: 12
                                color: selected ? polkitContent.accent : Services.Colors.surface

                                Text {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    font.family: Services.Fonts.family
                                    font.pixelSize: 11
                                    font.bold: chip.selected
                                    color: chip.selected ? polkitContent.bg : polkitContent.dim
                                    text: String(chip.modelData)
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Polkit.pickIdentity(chip.modelData)
                                }
                            }
                        }
                    }

                    // ── password field ──
                    Rectangle {
                        id: inputBox
                        width: parent.width
                        height: 38
                        radius: 16  // Nebula: field radius
                        color: Services.Colors.surface
                        border.width: polkitField.activeFocus ? 1 : 0
                        border.color: polkitContent.accent

                        Behavior on border.color {
                            ColorAnimation {
                                duration: Services.Motion.effectsFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.emphasizedDecelerate
                            }
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            color: Services.Polkit.errorFlash ? polkitContent.critical : polkitContent.dim
                            opacity: polkitField.text === "" ? 1 : 0
                            text: Services.Polkit.submitted ? "Checking…"
                                : Services.Polkit.errorFlash ? "Wrong password"
                                : (polkitContent.flow && polkitContent.flow.inputPrompt !== "") ? polkitContent.flow.inputPrompt
                                : "Password"

                            Behavior on opacity {
                                NumberAnimation { duration: Services.Motion.effectsFast }
                            }
                        }

                        // focus MouseArea UNDER the input (declared first) so
                        // clicks in the side margins still focus the field
                        // while clicks on the text itself place the cursor
                        MouseArea {
                            anchors.fill: parent
                            onClicked: polkitField.forceActiveFocus()
                        }

                        TextInput {
                            id: polkitField
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            selectByMouse: true
                            font.family: Services.Fonts.family
                            font.pixelSize: 13
                            color: Services.Polkit.errorFlash ? polkitContent.critical : polkitContent.fg
                            selectionColor: polkitContent.accent
                            echoMode: (polkitContent.flow && polkitContent.flow.responseVisible)
                                      ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "•"
                            readOnly: Services.Polkit.submitted

                            onAccepted: {
                                Services.Polkit.submit(text)
                                text = ""
                            }
                            Keys.onEscapePressed: {
                                Services.Polkit.cancel()
                                event.accepted = true
                            }
                        }
                    }

                    // ── supplementary note / error line ──
                    Text {
                        width: parent.width
                        visible: polkitContent.flow && polkitContent.flow.supplementaryMessage !== ""
                                 && !Services.Polkit.submitted
                        wrapMode: Text.WordWrap
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                        color: (polkitContent.flow && polkitContent.flow.supplementaryIsError)
                               || Services.Polkit.errorFlash ? polkitContent.critical : polkitContent.dim
                        text: polkitContent.flow ? polkitContent.flow.supplementaryMessage : ""
                    }

                    // ── actions ──
                    Row {
                        width: parent.width
                        spacing: 8
                        layoutDirection: Qt.RightToLeft

                        Rectangle {
                            id: authBtn
                            width: authTxt.implicitWidth + 34
                            height: 32
                            radius: 16
                            color: polkitContent.accent
                            opacity: Services.Polkit.submitted ? 0.6 : 1

                            Text {
                                id: authTxt
                                anchors.centerIn: parent
                                font.family: Services.Fonts.family
                                font.pixelSize: 12
                                font.bold: true
                                color: Services.Colors.primaryText
                                text: "Authenticate"
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: !Services.Polkit.submitted
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Services.Polkit.submit(polkitField.text)
                                    polkitField.text = ""
                                }
                            }
                        }

                        Rectangle {
                            id: cancelBtn
                            width: cancelTxt.implicitWidth + 34
                            height: 32
                            radius: 16
                            color: cancelMouse.containsMouse
                                   ? Services.Colors.surfaceAlt : Services.Colors.surface

                            Text {
                                id: cancelTxt
                                anchors.centerIn: parent
                                font.family: Services.Fonts.family
                                font.pixelSize: 12
                                color: polkitContent.fg
                                text: "Cancel"
                            }

                            MouseArea {
                                id: cancelMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Polkit.cancel()
                            }
                        }
                    }
                }

                // wrong-password shake (the original's shakeOffset pattern) —
                // targets the column, since the anchored content root can't
                // slide on x
                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: polkitCol; property: "shakeOffset"; to: -8; duration: Services.Motion.short1; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                    NumberAnimation { target: polkitCol; property: "shakeOffset"; to: 8; duration: Services.Motion.short2; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                    NumberAnimation { target: polkitCol; property: "shakeOffset"; to: 0; duration: Services.Motion.short1; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                }
                Connections {
                    target: Services.Polkit
                    function onFailuresChanged() {
                        if (Services.Polkit.failures > 0) {
                            polkitField.text = ""   // never keep the wrong password around
                            shake.restart()
                        }
                    }
                }
            }

        }

        // ---------------- activity chips ----------------
        // Tiny indicators beside the pill's right edge, in every rest state
        // (compact capsule included — the old rec/updates badges were only
        // reachable from the expanded row). Animation = slide-in from the
        // left: width grows from 0 while content is pulled left-to-right
        // under a clip, so each chip looks like it's drawn OUT of the bar;
        // when its condition clears it retracts back into the pill.
    // --- media indicator: slides out of the pill's left edge ---
    Item {
        id: mediaChip
        readonly property bool active: Services.Media.hasPlayer
        height: 26
        width: active ? mediaBody.width : 0
        opacity: (pill.mode === "rest" || pill.mode === "minimal") && active ? 1 : 0
        visible: opacity > 0.01
        clip: true
        anchors.right: pill.left
        anchors.rightMargin: 8
        anchors.verticalCenter: pill.verticalCenter

        Behavior on width { SpringAnimation { spring: Services.Motion.spatialFastSpring; damping: Services.Motion.spatialFastDamping } }
        Behavior on opacity { NumberAnimation { duration: Services.Motion.medium1; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

        Item {
            id: mediaInner
            height: parent.height
            width: mediaBody.width
            x: mediaChip.active ? 0 : mediaBody.width
            Behavior on x { SpringAnimation { spring: Services.Motion.popSpring; damping: Services.Motion.popDamping } }

            MediaVisualiser {
                id: mediaBody
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

        Row {
            id: activityRow
            anchors.left: pill.right
            // 8px off the pill's edge — the tray chip is inside the pill
            // now, so no straddle compensation is needed
            anchors.leftMargin: 8
            anchors.verticalCenter: pill.verticalCenter
            spacing: 6
            // transient pill modes (launcher/cc/…) own the screen — the
            // chips only belong to the resting bar; fade them out with the
            // mode change instead of popping them off mid-morph
            opacity: (pill.mode === "rest" || pill.mode === "minimal") ? 1 : 0
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                }
            }

            // --- screen recording: pulsing red dot + elapsed ---
            Item {
                id: recChip
                readonly property bool active: Services.ScreenRecording.recording || Services.ScreenRecording.starting
                height: 26
                width: active ? recBody.width : 0
                opacity: active ? 1 : 0
                visible: active || opacity > 0.01
                clip: true
                anchors.verticalCenter: parent.verticalCenter

                Behavior on width { SpringAnimation { spring: Services.Motion.spatialFastSpring; damping: Services.Motion.spatialFastDamping } }
                Behavior on opacity { NumberAnimation { duration: Services.Motion.medium1; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Item {
                    id: recInner
                    height: parent.height
                    width: recBody.width
                    x: recChip.active ? 0 : -recBody.width
                    Behavior on x { SpringAnimation { spring: Services.Motion.popSpring; damping: Services.Motion.popDamping } }

                    Rectangle {
                        id: recBody
                        height: 26
                        radius: 13
                        // Was Qt.rgba(0.88, 0.38, 0.38, 0.18) — an 18% wash.
                        // Two things were wrong with that: (1) 18% red laid
                        // over the pill's dark background desaturates into a
                        // barely-there tint that reads as a rendering bug, not
                        // a recording, and (2) the text was Colors.critical
                        // on a red wash — red on red, ~2.5:1. The sibling
                        // media/updates chips are solid Colors.surface, so
                        // this is solid too: the colour IS the signal, and
                        // white text on Colors.critical (#e74c3c, L≈0.22)
                        // comes out ~3.8:1 instead of 2.5:1. Only visible
                        // while recording, so the saturation is earned.
                        color: Services.Colors.critical
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.22)
                        width: recRow.implicitWidth + 18

                        Row {
                            id: recRow
                            anchors.centerIn: parent
                            spacing: 5

                            Text {
                                font.family: Services.Fonts.family
                                id: recDot
                                text: "●"
                                font.pixelSize: 9
                                color: Services.Colors.errorText
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                font.family: Services.Fonts.family
                                text: (Services.ScreenRecording.starting && !Services.ScreenRecording.recording)
                                    ? "Starting…" : Services.ScreenRecording.elapsedDisplay
                                font.pixelSize: 11
                                font.bold: true
                                color: Services.Colors.errorText
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.ScreenRecording.toggle()
                        }
                    }
                }

                // heartbeat pulse while rolling
                SequentialAnimation {
                    loops: Animation.Infinite
                    running: Services.ScreenRecording.recording && Services.Motion.motionOn
                    onStopped: recDot.opacity = 1
                    NumberAnimation { target: recDot; property: "opacity"; to: 0.25; duration: Math.round(550 * Services.Motion.durationScale); easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardCurve }
                    NumberAnimation { target: recDot; property: "opacity"; to: 1; duration: Math.round(550 * Services.Motion.durationScale); easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.standardDecelerate }
                }
            }

            // --- updates: monthly nudge chip (gate lives in Updates.qml) ---
            Item {
                id: updatesChip
                readonly property bool active: Services.Updates.showNudge
                height: 26
                width: active ? updatesBody.width : 0
                opacity: active ? 1 : 0
                visible: active || opacity > 0.01
                clip: true
                anchors.verticalCenter: parent.verticalCenter

                Behavior on width { SpringAnimation { spring: Services.Motion.spatialFastSpring; damping: Services.Motion.spatialFastDamping } }
                Behavior on opacity { NumberAnimation { duration: Services.Motion.medium1; easing.type: Easing.BezierSpline; easing.bezierCurve: Services.Motion.emphasizedDecelerate } }

                Item {
                    id: updatesInner
                    height: parent.height
                    width: updatesBody.width
                    x: updatesChip.active ? 0 : -updatesBody.width
                    Behavior on x { SpringAnimation { spring: Services.Motion.popSpring; damping: Services.Motion.popDamping } }

                    Rectangle {
                        id: updatesBody
                        height: 26
                        radius: 13
                        color: Services.Colors.surface
                        width: updatesRow.implicitWidth + 18

                        Row {
                            id: updatesRow
                            anchors.centerIn: parent
                            spacing: 5

                            Widgets.MaterialIconSymbol {
                                content: "system_update"
                                iconSize: 15
                                customColor: Services.Colors.accent
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                font.family: Services.Fonts.family
                                text: Services.Updates.count > 9 ? "9+ updates"
                                    : Services.Updates.count + (Services.Updates.count === 1 ? " update" : " updates")
                                font.pixelSize: 11
                                font.bold: true
                                color: Services.Colors.text
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.Updates.toggle()
                        }
                    }
                }
            }

        }

        // same trick for the tray popup — the whole feature is hover-driven,
        // so this is the only way to exercise it without a pointer:
        //   qs ipc call tray open / close / isOpen / count / ids / quit <id>
        IpcHandler {
            target: "tray"
            function open(): void { pill.trayTouch() }
            function close(): void { pill.trayOpen = false }
            function isOpen(): bool { return pill.trayOpen }
            // VISIBLE count — honours the tray.hidden list (raw registry
            // size lives in ids().length)
            function count(): int { return pill.trayItems.length }
            // every tray id currently registered — discovery aid for
            // building the tray.hidden list
            function ids(): string {
                return JSON.stringify(SystemTray.items.values.map(it => it.id))
            }
            // kill a tray app's process by id — the SAME path right-click
            // uses, exposed so it can be exercised without a pointer:
            // qs ipc call tray quit qBittorrent
            function quit(id: string): void {
                console.log("[tray] ipc quit:", id)
                pill.pkillTrayApp(id)
            }
        }

        // ---------------- tray popup (bar-side dropdown) ----------------
        // The tray icons moved out of the pill and into this drop-down,
        // because that is what a down-chevron promises. It stays a VERTICAL
        // list — but each row is now JUST the app's icon, behaving like the
        // tray icon it replaces: LEFT click opens the app, RIGHT click
        // closes its background process, middle = secondary activate. The
        // ✕/⌄ buttons are gone — they never received the click reliably,
        // and icon semantics are what a tray is supposed to have anyway.
        // The list still needs the room a horizontal lozenge never had, and
        // it opens directly BELOW THE CHEVRON, next to the bar, the way the
        // updates chip's card sits with its chip. It is not docked
        // to the screen's edge: the panel belongs to the control that
        // summons it, so the eye never has to jump from the chevron to the
        // far corner to find it.
        //
        // Motion is unchanged from the Meet-style version — the card still
        // springs out of its top edge and the rows cascade in on Motion's
        // stagger — so it transforms in the same visual language as the
        // bar's other surfaces. trayIdle still retires it on its own, and
        // the chevron still flips to point back up at it while open.
        // In-window card. This USED to be a PopupWindow — QuickShell's
        // PopupWindow is a ProxyPopupWindow: its pixels composite into the
        // PARENT window's surface (hyprctl layers confirms: no popup
        // surface ever appears, only the bar's own surface),
        // which made it subject to the bar's input mask — a mask that
        // covered only the pill + chips, so every click on the card fell
        // through to the window behind the bar (see the tray Region in
        // the mask). As a plain Item with its own mask region it receives
        // input through the exact same path as the pill itself, and the
        // whole surface-lifecycle layer (map pulse, stale-open recovery)
        // becomes unnecessary — there is no surface to go stale.
        Item {
            id: trayPopup
            // Centred on the chevron and read from pill.x LIVE rather than
            // re-deriving the pill's position as (W + pillW)/2: pill.x is
            // Qt's own computed position, correct even mid-morph, while the
            // hand-derived form assumes the rest width (the same trap the
            // control-center advanced panel hit — see its note below).
            // Clamped to the screen anyway: centred on a chip near the
            // pill's right edge, even this narrow card could clip off the
            // side of a small monitor. mapFromItem() is avoided on purpose: the
            // Quickshell docs say it does NOT update reactively.
            x: Math.max(12, Math.min(
                toplevel.width - trayCard.width - 12,
                pill.x + pill.width - 12 - statusBar.trayChip.width / 2
                    - trayCard.width / 2))
            y: pill.height + 4
            width: trayCard.width
            height: trayCard.height

            // Show instantly on open — the card's own spring/opacity
            // Behaviors do the visible part. Stays alive 270ms past close
            // so the exit animation can play out before the item (and its
            // mask region) is gone.
            property bool popShown: false
            visible: popShown

            Connections {
                target: pill
                function onTrayOpenChanged() {
                    if (pill.trayOpen) {
                        trayClose.stop()
                        trayPopup.popShown = true
                    } else {
                        trayClose.restart()
                    }
                }
            }

            Timer {
                id: trayClose
                interval: 270
                onTriggered: if (!pill.trayOpen) trayPopup.popShown = false
            }

            Rectangle {
                id: trayCard
                // Fixed 96px column — icon-only rows now: a vertical list
                // takes its height from the row count, not its width from
                // the contents (the TrayMenuList lesson: a Column sizing
                // itself off rows that stretch to the Column's width closes
                // a sizing loop that never settles). Narrow because a row
                // is JUST its icon — it carries the icon's own semantics
                // (click opens, double-click closes) instead of buttons.
                // Empty state keeps the old lozenge height.
                width: 96
                height: pill.trayItems.length > 0
                    ? trayColumn.implicitHeight + 16 : 44
                radius: 20  // Nebula: card = extraLarge
                color: Services.Colors.surface
                border.width: 1
                border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)

                // Empty state — this machine has no tray applet at all, so
                // this is currently what anyone hovering the chevron gets.
                // Without it the arrow would look broken rather than merely
                // pending content.
                Text {
                    font.family: Services.Fonts.family
                    id: trayEmptyHint
                    anchors.centerIn: parent
                    // hidden-by-config icons don't count — the popup says
                    // "No tray apps" when tray.hidden buries all of them
                    visible: pill.trayItems.length === 0
                    text: "No tray apps"
                    font.pixelSize: 11
                    color: Services.Colors.textMuted
                }

                // One shared killer for every row's close fallback (see
                // trayIconItem.quitViaPid) — a Process per delegate would
                // just be N idle objects doing the same job.
                Process {
                    id: trayKillProc
                }

                // The reveal. Grows out of its own top edge — the edge that
                // touches the bar — so it reads as emerging from the chevron
                // rather than inflating in place. bounceSpring lands it in
                // ~217ms with no overshoot (2026-11 hyprdots retune); opacity
                // rides the effects token instead (M3: effects never overshoot).
                // No y-slide: the surface is exactly card-height, so any
                // upward offset would clip the card against the top edge.
                transformOrigin: Item.Top
                scale: pill.trayOpen ? 1 : 0.6
                opacity: pill.trayOpen ? 1 : 0

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.bounceSpring
                        damping: Services.Motion.bounceDamping
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        duration: Services.Motion.effectsFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }

                // HoverHandler, not a MouseArea: the icons underneath need
                // their own mouse areas, and a MouseArea over the card would
                // eat them. HoverHandler observes without consuming.
                HoverHandler {
                    onHoveredChanged: if (hovered) pill.trayTouch()
                }

                Column {
                    id: trayColumn
                    anchors.top: parent.top
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    // mutually exclusive with trayEmptyHint — the hint is
                    // centre-anchored, so if both showed they'd overlap.
                    // Both sides count pill.trayItems (raw list minus the
                    // tray.hidden ids), never the raw registry.
                    visible: pill.trayItems.length > 0
                    spacing: 2

                    Repeater {
                        model: pill.trayItems

                        delegate: Item {
                            id: trayIconItem
                            required property int index
                            required property var modelData

                            // An icon-only row that IS the control: the
                            // app's icon centered in a disc, with the tray
                            // icon's own semantics — left click opens,
                            // right click closes the background process.
                            // No buttons: the ✕/⌄ never received the click
                            // reliably, and no buttons means no sibling
                            // MouseArea can stack over the row's own click
                            // area — there is exactly ONE input item per
                            // row now.

                            width: trayCard.width - 18
                            height: 40

                            // Meet's per-emoji hover disc
                            Rectangle {
                                anchors.fill: parent
                                radius: 12
                                color: quitFlash.running
                                    ? Services.Colors.critical
                                    : (trayIconArea.containsMouse
                                        ? Services.Colors.surfaceAlt
                                        : "transparent")
                            }

                            IconImage {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                source: modelData.icon
                            }

                            // "I couldn't close it" — a 400ms red flash on
                            // the ROW beats an input target that silently
                            // does nothing (all three quit tiers missing).
                            Timer {
                                id: quitFlash
                                interval: 400
                            }

                            // Cascade: each icon pops in on Motion's stagger
                            // so the row unfurls instead of appearing at once.
                            //
                            // The stagger is a PauseAnimation, NOT a `delay:`
                            // on the animation itself — QQuickAnimation,
                            // NumberAnimation and SpringAnimation have no
                            // `delay` property at all (SpringAnimation's are
                            // only damping/epsilon/mass/modulus/spring/
                            // velocity), and assigning one throws "Cannot
                            // assign to non-existent property" and takes the
                            // whole config down. The Behavior docs point at
                            // exactly this shape: "To provide multiple
                            // animations within a Behavior, use
                            // ParallelAnimation or SequentialAnimation."
                            //
                            // The pause length is BOUND to trayOpen rather
                            // than baked in, so the close has no stagger — a
                            // cascading fade-out would outlive the 270ms
                            // surface close.
                            opacity: pill.trayOpen ? 1 : 0
                            scale: pill.trayOpen ? 1 : 0.45
                            transformOrigin: Item.Center
                            Behavior on opacity {
                                SequentialAnimation {
                                    PauseAnimation {
                                        duration: pill.trayOpen
                                            ? Services.Motion.staggerDelay(index) : 0
                                    }
                                    NumberAnimation {
                                        duration: Services.Motion.effects
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                    }
                                }
                            }
                            Behavior on scale {
                                SequentialAnimation {
                                    PauseAnimation {
                                        duration: pill.trayOpen
                                            ? Services.Motion.staggerDelay(index) : 0
                                    }
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }
                            }

                            // The whole row behaves like the tray icon it
                            // represents — and like every tray item in the
                            // reference shells: ONE input item, immediate
                            // onClicked, no timing games. LEFT click opens
                            // the app right away; RIGHT click closes its
                            // background process via the pid-search +
                            // SIGTERM chain (quitApp → pkillTrayApp);
                            // middle = secondary activate. Close-on-right-
                            // click (not double click) is the corrected
                            // spec: double-click detection needed a delayed
                            // open plus a timing window, and none of it
                            // ever got the chance to run anyway — the
                            // clicks weren't being delivered at all until
                            // the card got its own mask region (see the
                            // tray Region in toplevel's mask). With close
                            // out of the left-click path the open is
                            // immediate again, the way a tray icon behaves
                            // everywhere else.
                            MouseArea {
                                id: trayIconArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                onContainsMouseChanged: if (containsMouse) pill.trayTouch()

                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) {
                                        console.log("[tray] close (right click):",
                                            modelData.id)
                                        if (trayIconItem.quitApp()) {
                                            // Stay open while other tray apps
                                            // remain, so closing several is
                                            // one right-click each with no
                                            // reopening between them; the row
                                            // vanishes on its own when the
                                            // SNI item unregisters.
                                            if (pill.trayItems.length <= 1)
                                                pill.trayOpen = false
                                        } else {
                                            quitFlash.restart()
                                        }
                                        return
                                    }
                                    if (mouse.button === Qt.MiddleButton) {
                                        console.log("[tray] secondary activate:",
                                            modelData.id)
                                        modelData.secondaryActivate()
                                        pill.trayOpen = false
                                        return
                                    }
                                    console.log("[tray] open (left click):",
                                        modelData.id)
                                    modelData.activate()
                                    pill.trayOpen = false
                                }
                            }

                            // Close path 1: the PID the SNI id embeds, per
                            // the org.kde.StatusNotifierItem-<pid>-<screen>
                            // convention. SIGTERM — apps read it as "please
                            // exit", not a hard kill.
                            function quitViaPid() {
                                const m = /-([0-9]+)-[0-9]+$/.exec(String(modelData.id))
                                if (!m) return false
                                trayKillProc.command = ["kill", m[1]]
                                // `running = true`, NOT start(): QuickShell's
                                // Process has no start() method — calling one
                                // threw "Property 'start' ... is not a
                                // function", which is why the old ✕ clicked
                                // through and closed NOTHING.
                                trayKillProc.running = true
                                return true
                            }

                            // Close path 2 (the workhorse): find the process
                            // id and pkill it — pill.pkillTrayApp scans
                            // /proc/*/exe for a basename that normalizes to
                            // this SNI id and SIGTERMs every match. The
                            // menu-tier detour is GONE by request: it added
                            // an async D-Bus fetch and a false-success mode
                            // (a "Close" entry that only closes a window)
                            // for nothing — this is the direct path.
                            function quitApp() {
                                const via = quitViaPid() ? "pid-in-id"
                                    : pill.pkillTrayApp(modelData.id) ? "pkill"
                                    : "FAILED"
                                // Logged so a "didn't close" report is
                                // diagnosable from qs.log without guessing:
                                // which path ran. "pkill" means the /proc
                                // matcher script was LAUNCHED (its result is
                                // async).
                                console.log("[tray] quit", modelData.id,
                                    "->", via)
                                return via !== "FAILED"
                            }
                        }
                    }
                }
            }
        }

        // Advanced side panel — docks to the right of the pill. Same
        // animate-then-hide pattern, driven by advancedPanel. Separate
        // window because it needs real room for pair/trust/forget controls
        // that don't fit in a tile-sized popover.
        PopupWindow {
            id: controlCenterAdvancedPopup
            anchor.window: toplevel
            // Docks to the LEFT of the pill now, using pill.x directly —
            // Qt's own computed position from the anchors, rather than
            // re-deriving "center + half-width" by hand. The hand-derived
            // version was the likely cause of "doesn't follow": it assumed
            // pill.width had already settled to its final controlcenter
            // value (760) at the moment this binding was read, but pill.x
            // is the actual live position regardless of what's mid-animation.
            anchor.rect.x: pill.x - 260 - 12 - 24
            // pill.y (top of the pill), not pill.height + 4 (below the whole
            // pill). Every other popup wants "below the pill" since the pill
            // is short for their triggers (osd/rest height). Control center
            // is different: the pill itself IS the 440px-tall panel now, so
            // "below it" meant "below the entire panel", landing at the
            // bottom instead of running alongside it.
            anchor.rect.y: pill.y - 24
            // Nebula port: +48 for the drop-shadow margin (see the
            // settings popup); mask keeps the band click-through and
            // tracks the LIVE sizer rect, so the closed 0×0 state
            // contributes no input at all.
            implicitWidth: 260 + 48
            // matches ControlCenterAdvanced's own 380px card, NOT the
            // pill's 440 — the window follows the CONTENT (advSizer is
            // centerIn + content-sized), so matching the pill would just
            // add transparent bands that eat desktop clicks beside it
            implicitHeight: 380 + 48
            color: "transparent"
            mask: Region {
                x: (controlCenterAdvancedPopup.implicitWidth - advSizer.width) / 2
                y: (controlCenterAdvancedPopup.implicitHeight - advSizer.height) / 2
                width: advSizer.width
                height: advSizer.height
            }

            property bool windowVisible: false
            visible: windowVisible

            // Same as settingsPopup (below): give the popup's content Qt
            // active focus the moment it maps, so an input inside (the wifi
            // password row) isn't fighting the bar surface for it.
            onVisibleChanged: if (visible) advPanel.forceActiveFocus()

            Connections {
                target: Services.ControlCenter
                function onAdvancedPanelChanged() {
                    if (Services.ControlCenter.advancedPanel !== ""
                        && toplevel.ownsOverlay(Services.ControlCenter)) {
                        advClose.stop()
                        controlCenterAdvancedPopup.windowVisible = true
                    } else {
                        advClose.restart()
                    }
                }
            }

            Timer {
                id: advClose
                interval: 270
                onTriggered: {
                    if (Services.ControlCenter.advancedPanel === "")
                        controlCenterAdvancedPopup.windowVisible = false
                }
            }

            Item {
                id: advSizer
                anchors.centerIn: parent
                clip: true

                // Nebula port: same CenterPanel drop shadow as the
                // settings card (offset y 10 · alpha 0.35)
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(Services.Colors.shadow.r, Services.Colors.shadow.g, Services.Colors.shadow.b, 0.35)
                    shadowBlur: 0.55
                    shadowVerticalOffset: 10
                    shadowScale: 1.0
                    autoPaddingEnabled: true
                }

                // "open" isn't one fixed size anymore — audio/network/bluetooth
                // now share this window (see ControlCenterAdvanced.qml), and
                // audio's list is usually much shorter. advPanel.height reads
                // the content's own live-computed height (same "content
                // decides size, container follows" idea as the pill's notif
                // and launcher modes) instead of a number hardcoded here.
                readonly property string mode: Services.ControlCenter.advancedPanel !== "" ? "open" : "closed"
                readonly property var modes: ({
                    open:   () => Qt.size(260, advPanel.height),
                    closed: () => Qt.size(0, 0)
                })
                readonly property size targetSize: (modes[mode] || modes.closed)()
                width:  targetSize.width
                height: targetSize.height

                Behavior on width { SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping } }
                Behavior on height { SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping } }

                ControlCenterAdvanced {
                    id: advPanel
                    anchors.centerIn: parent
                }
            }
        }

        // Updates + recording no longer have PopupWindows — they morph
        // inside the pill (modes "updates" / "recording"), same recipe as
        // media and the clock card: the pill mask + outsideCatcher do
        // click-away, Esc goes through the pill's Keys handler, and the
        // toplevel keyboardFocus predicate delivers keys.

        // Clock card: NO HyprlandFocusGrab. A grab and the Exclusive
        // keyboardFocus predicate entry on the SAME surface fight in
        // Hyprland — the grab installs a seat grab, the predicate's
        // exclusive-keyboard commit displaces it, the seat grab's
        // callback finishes the focus grab with sendCleared=true, and
        // quickshell's onCleared closed the popup 76ms after opening
        // (reproducible: open → cleared → closed, every time). Power/
        // CC survive only because they are NOT in the predicate. The
        // clock follows the launcher recipe instead: predicate delivers
        // keyboard (it types every day), the full-surface mask +
        // outsideCatcher handle click-away, Esc closes via the pill's
        // Keys handler above.

        HyprlandFocusGrab {
            id: ccGrab
            // Timestamp of the last advancedPanel change — onCleared uses
            // it to tell the two clear flavors apart (see below).
            property real flipAt: 0
            // toplevel instead of the old controlCenterPopup — the panel
            // lives inside the pill (inside toplevel) now. Same pattern as
            // the PowerMenu grab below, which faced this exact change earlier.
            //
            // While the ADVANCED popup is up it must be the ONLY whitelisted
            // surface: with toplevel also in the set the compositor keeps
            // keyboard on the bar layer surface (it never redirects focus
            // just because a new popup maps), so the popup's password field
            // received zero keystrokes. The settings popup types fine
            // because ITS grab whitelists only that popup — same rule here.
            // Closed → back to [toplevel] for the in-pill CC panel.
            windows: Services.ControlCenter.advancedPanel !== ""
                ? [controlCenterAdvancedPopup]
                : [toplevel]

            // `active` is driven imperatively, NOT by a declarative binding.
            // quickshell writes active=false itself on every clear
            // (onGrabCleared → setActive(false)), and the window-list flip
            // above reliably produces one transient clear: the toplevel
            // leaves the grab before the popup's surface is committed, so
            // for a frame the grab is empty. That write destroys a
            // declarative binding (its dependencies never change again, so
            // it cannot re-evaluate) — the grab would stay dead while the
            // panel is open and keyboard would never be confined to the
            // popup. Every transition therefore re-arms explicitly: the
            // destroy + recreate below also gives a FRESH activation, which
            // is what makes the compositor move keyboard focus into the
            // popup — settings gets its focus that same way on every open.
            //
            // onCleared must therefore DISTINGUISH clear flavors: the
            // transient one lands within a frame or two of advancedPanel
            // flipping (re-arm — the popup needs the grab to keep typing),
            // while any later clear is the seat grab's dismissal signal —
            // the user clicked or focused away, the exact mechanism the
            // power menu closes on — so close everything. Before this
            // timing guard, EVERY clear during the popup was re-armed and
            // click-away silently did nothing.
            onCleared: {
                if (Services.ControlCenter.advancedPanel !== ""
                    && Date.now() - ccGrab.flipAt < 250)
                    // transient clear mid-flip — re-arm once settled
                    Qt.callLater(function() {
                        if (toplevel.ownsOverlay(Services.ControlCenter))
                            ccGrab.active = true
                    })
                else
                    Services.ControlCenter.close()
            }
        }

        // Drives the grab above imperatively — a sibling, because
        // HyprlandFocusGrab is a C++ type with no default property, so a
        // declared child object is a load error ("Cannot assign to
        // non-existent default property").
        Connections {
            target: Services.ControlCenter
            function updateGrab() {
                ccGrab.active = toplevel.ownsOverlay(Services.ControlCenter)
            }
            // the service's own onOpenChanged writes ownerScreen before
            // these run (it connected at singleton creation), but the
            // ownerScreen hook keeps the check honest either way
            function onOpenChanged() {
                updateGrab()
                // Give the pill Qt active focus while the panel is up, so
                // the pill's Keys.onPressed actually receives Escape —
                // without an activeFocusItem inside the pill, key events
                // land on the window root and bubble past it. The popup
                // window focuses advPanel itself (onVisibleChanged there).
                if (Services.ControlCenter.open && toplevel.ownsOverlay(Services.ControlCenter))
                    Qt.callLater(() => pill.forceActiveFocus())
            }
            function onOwnerScreenChanged() { updateGrab() }
            function onAdvancedPanelChanged() {
                ccGrab.flipAt = Date.now()
                if (!toplevel.ownsOverlay(Services.ControlCenter)) return
                // let the grab's `windows` binding settle first, then
                // destroy + recreate over the new list
                Qt.callLater(function() {
                    if (!toplevel.ownsOverlay(Services.ControlCenter)) return
                    ccGrab.active = false
                    ccGrab.active = true
                })
            }
        }

        // power menu no longer has its own PopupWindow — it morphs inside the pill
        // (see powerContent above), same pattern as OSD/notification. We still need
        // a Process to actually run the shutdown/reboot/logout command, and a
        // focus grab so clicking outside the bar closes the menu.
        Process {
            id: powerProcess
        }

        HyprlandFocusGrab {
            windows: [toplevel]
            active: toplevel.ownsOverlay(Services.PowerMenu)
            onCleared: Services.PowerMenu.open = false
        }

        // Settings app — its own centered card window instead of a pill
        // morph: this is document-scale UI with a sidebar, and the launcher
        // deep-links into it (SettingsApp.page/focusId). toplevel only ever
        // grows with the pill, so vertical centering anchors to the screen.
        // Entrance is the modern spring scale-in — the card pops from 90%
        // with the shell's pop spring and settles centred, riding up a few
        // pixels as it lands (the M3 "expressive" enter for large surfaces).
        // Exit reverses, just as fast — the window itself never travels,
        // only the content does.
        PopupWindow {
            id: settingsPopup
            anchor.window: toplevel
            // Nebula port: 24px margin around the card so the drop shadow
            // has room to render (window = card + 48). The mask keeps the
            // margin click-through — same zero-size/Region trick the bar's
            // full-surface catcher uses — so the extra band never eats
            // desktop clicks or blocks the focus-grab click-away.
            anchor.rect.x: (toplevel.width - settingsSizer.width) / 2 - 24
            // Centred on the screen — computed once from the content
            // size, the same two properties the corner-grip resize uses
            // to re-centre a live drag.
            anchor.rect.y: ((toplevel.screen ? toplevel.screen.height : 900) - settingsSizer.height) / 2 - 24
            implicitWidth: Services.SettingsApp.winW + 48
            implicitHeight: Services.SettingsApp.winH + 48
            color: "transparent"
            // input = the LIVE sizer rect only (tracks the corner-resize
            // spring); zero while the card is at rest mid-entrance scale
            mask: Region {
                x: (settingsPopup.implicitWidth - settingsSizer.width) / 2
                y: (settingsPopup.implicitHeight - settingsSizer.height) / 2
                width: settingsSizer.width
                height: settingsSizer.height
            }

            // 0 = closed · 1 = resting open. One shared spring, retargeted
            // on each flip (Qt springs carry velocity across retargets),
            // so a flip mid-entrance exits as smoothly as a flip from the
            // resting state — the old slide needed both to/from durations
            // picked per flip, the spring needs neither.
            property real vis: 0
            Behavior on vis {
                SpringAnimation {
                    spring: Services.Motion.popSpring
                    damping: Services.Motion.popDamping
                }
            }

            property bool windowVisible: false
            visible: windowVisible

            Connections {
                target: Services.SettingsApp
                function onOpenChanged() {
                    if (toplevel.ownsOverlay(Services.SettingsApp)) {
                        settingsClose.stop()
                        settingsPopup.windowVisible = true
                        settingsPopup.vis = 1
                    } else {
                        settingsPopup.vis = 0
                        settingsClose.restart()
                    }
                }
            }

            Timer {
                id: settingsClose
                // hold the surface for the whole exit pop — any shorter and
                // the card is cut off before it has finished sinking away
                interval: Services.Motion.emphasizedExit + 120
                onTriggered: {
                    if (!Services.SettingsApp.open)
                        settingsPopup.windowVisible = false
                }
            }

            // workspace stickiness — settings lives on workspace 1, so
            // leaving that workspace closes it. Hide only, never force a
            // workspace switch back (that would fight the user).
            Connections {
                target: Hyprland
                function onFocusedWorkspaceChanged() {
                    if (Services.SettingsApp.open
                        && Hyprland.focusedWorkspace
                        && Hyprland.focusedWorkspace.id !== 1)
                        Services.SettingsApp.hide()
                }
            }

            Item {
                id: settingsSizer
                anchors.centerIn: parent
                clip: true

                // Nebula port: CenterPanel drop shadow (Nebula: radius 28 ·
                // blur 36 · offset y 10 · rgba(0,0,0,0.35)). Layer renders
                // the card once — shadow mask follows the panel's rounded
                // corners (transparent sizer corners), and the entrance
                // scale/opacity ride the layer output, so the shadow
                // scales in with the card.
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(Services.Colors.shadow.r, Services.Colors.shadow.g, Services.Colors.shadow.b, 0.35)
                    shadowBlur: 0.55
                    shadowVerticalOffset: 10
                    shadowScale: 1.0
                    autoPaddingEnabled: true
                }

                // macOS-style resizable window — the popup surface takes
                // the size live, the sizer (and with it the content)
                // springs to it, so a corner-grip drag re-centers smoothly.
                width:  Services.SettingsApp.winW
                height: Services.SettingsApp.winH

                // the spring scale-in, front and center: content scales up
                // from 90% with the pop spring and fades in, riding up as
                // it lands — the same pop every surface in this shell
                // plays when it appears. Entrance and exit are one gesture
                // (a single spring), just reversed: nothing slides in
                // from off-screen any more.
                scale: 0.90 + 0.10 * settingsPopup.vis
                opacity: settingsPopup.vis
                y: (1 - settingsPopup.vis) * 16
                transformOrigin: Item.Center

                Behavior on width { SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping } }
                Behavior on height { SpringAnimation { spring: Services.Motion.spatialSpring; damping: Services.Motion.spatialDamping } }

                SettingsWindow {
                    id: settingsWin
                    anchors.fill: parent
                }
            }

            onVisibleChanged: if (visible) settingsWin.forceActiveFocus()
        }

        HyprlandFocusGrab {
            windows: [settingsPopup]
            active: toplevel.ownsOverlay(Services.SettingsApp)
            onCleared: Services.SettingsApp.hide()
        }
    }
}

