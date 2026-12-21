pragma Singleton
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

// Aether wallpaper + palette picker — state and subprocesses.
//
// The UI is modelled on aether's own desktop app (Wails/Svelte), scaled down
// to what an overlay can carry comfortably:
//
//   aether app                      this picker
//   ------------------------------   -------------------------------------
//   tab strip: Local/Wallhaven/...   view: Themes | Local | Wallhaven
//   flat local browser               Themes groups wallpapers BY THEME, so
//                                    the library is never one flat pile
//   WallhavenFilters (search +       same: search box + toplist/latest/
//     sorting select)                  random/... chips, inside the overlay
//   SettingsSidebar:                 left panel:
//     ExtractionModeSelect             23 extract modes in aether's 5 groups
//     PresetsSection                   38 static 16-colour presets
//     ColorAdjustments                 12 sliders (saturation, vibrance, ...)
//   ActionBar: Apply / Save as new   footer: Create / Create + apply
//
// Everything colour-related is delegated to the aether binary so the numbers
// are aether's, not ours:
//
//   --extract-palette <wp> --extract-mode <m>   -> 16 base colours      (~44 ms)
//   --adjust-palette  '<16>' --saturation 20 ... -> 16 edited colours   (~53 ms)
//   --show-variables   '<16>'                   -> every colors.toml key
//
// The last one is what lets a palette the user edited land as a real theme:
// it runs aether's own palette->role mapping (accent, bg shades, orange/brown)
// and returns exactly the keys aether's --generate writes, verified key-for-key.
// scripts/matugen-apply.sh feeds the result to switch-theme.sh.
//
// Mirrors services/Wallpapers.qml: one shared `open` flag plus ownerScreen so
// only the focused screen's bar reacts. AetherPicker.qml does the drawing.
Singleton {
    id: root

    property bool open: false
    property string ownerScreen: ""

    onOpenChanged: {
        if (!open) return
        const fm = Compositor.monitor
        ownerScreen = fm ? fm.name
            : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")
    }

    readonly property string home: Quickshell.env("HOME")
    readonly property string wallpaperDir: home + "/Wallpapers"
    readonly property string applyScript:
        Quickshell.shellDir + "/scripts/matugen-apply.sh"
    readonly property string mapScript:
        Quickshell.shellDir + "/scripts/matugen-map.py"
    readonly property string listScript:
        Quickshell.shellDir + "/scripts/aether-list.py"
    readonly property string manageScript:
        Quickshell.shellDir + "/scripts/theme-manage.py"
    readonly property string wallhavenScript:
        Quickshell.shellDir + "/scripts/wallhaven.py"
    readonly property string dataDir: Quickshell.shellDir + "/aether-data"

    // ==================================================================
    // aether's own tables (modes / slider limits / presets), loaded from
    // aether-data/*.json — generated straight out of aether's frontend
    // constants so the lists can never drift from the app.
    // ==================================================================
    property var modeGroups: []
    property var modes: []
    property var limits: ({})
    property var presets: ({})
    property bool dataLoaded: false

    FileView {
        path: root.dataDir + "/modes.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                root.modeGroups = d.groups || []
                root.modes = d.modes || []
                root._checkData()
            } catch (e) { console.warn("aether modes.json:", e) }
        }
    }
    FileView {
        path: root.dataDir + "/adjustments.json"
        printErrors: false
        onLoaded: {
            try { root.limits = JSON.parse(text()); root._checkData() }
            catch (e) { console.warn("aether adjustments.json:", e) }
        }
    }
    FileView {
        path: root.dataDir + "/presets.json"
        printErrors: false
        onLoaded: {
            try { root.presets = JSON.parse(text()); root._checkData() }
            catch (e) { console.warn("aether presets.json:", e) }
        }
    }
    function _checkData() {
        const ok = modes.length > 0 && Object.keys(limits).length > 0
                && Object.keys(presets).length > 0
        if (ok && !dataLoaded) {
            dataLoaded = true
            if (!adjustments || Object.keys(adjustments).length === 0)
                adjustments = defaultAdjustments()
        }
    }

    // ==================================================================
    // view state
    // ==================================================================
    // "themes" | "local" | "wallhaven"
    property string view: "themes"
    property bool groupOpen: false
    property string groupTheme: ""
    // non-empty: we are picking a wallpaper to ADD to this theme instead of
    // creating a new one. Set from the open group's "+ add" buttons.
    property string addTheme: ""

    property string filter: ""

    // ==================================================================
    // listings
    // ==================================================================
    property var groups: []        // [{name,dir,count,cover,wallpapers:[...]}]
    property var localItems: []    // standalone wallpapers only
    property bool listLoaded: false
    property string listError: ""
    property var viewModel: []     // what the grid draws (see rebuildModel)
    property int currentIndex: 0

    // rebuildModel() reassigns `viewModel`, and because that is a plain JS
    // array QML reads it as a model RESET — every delegate is torn down.
    // The grid has to snapshot its scroll offset while the old delegates
    // are still alive and write it back once the new ones report a height,
    // so the rebuild is bracketed by these two signals. See AetherGrid.
    signal aboutToRebuild(bool isAppend)
    signal rebuildSettled()
    // A wallhaven page request just finished. The grid owns the scroll
    // position and can see how close to the tail it is, so IT decides
    // whether another page is wanted rather than being replayed blindly.
    signal whMoreSettled()

    // ==================================================================
    // wallhaven
    // ==================================================================
    // Sorting labels mirror WallhavenFilters.svelte's select. aether's CLI
    // spells "latest" as date_added, which is also its default.
    readonly property var sortings: ([
        { id: "toplist",    label: "Toplist" },
        { id: "date_added", label: "Latest" },
        { id: "random",     label: "Random" },
        { id: "relevance",  label: "Relevance" },
        { id: "views",      label: "Views" },
        { id: "favorites",  label: "Favorites" }
    ])
    // The filter chips aether's own Wallhaven tab shows above the grid.
    // wallhaven takes these as bitmasks: category is General/Anime/People
    // (1/2/4), purity is SFW/Sketchy/NSFW (1/2/4).
    readonly property var whCategories: ([
        { id: "general", label: "General", bit: 1 },
        { id: "anime",   label: "Anime",   bit: 2 },
        { id: "people",  label: "People",  bit: 4 }
    ])
    readonly property var whPurities: ([
        { id: "sfw",     label: "SFW",     bit: 1 },
        { id: "sketchy", label: "Sketchy", bit: 2 },
        { id: "nsfw",    label: "NSFW",    bit: 4 }
    ])
    // "1920x1080+" style minimum-resolution presets (wallhaven calls it
    // `atleast`). "" = no minimum.
    readonly property var whResolutions: ([
        { id: "",           label: "Any resolution" },
        { id: "1280x720",   label: "1280 × 720+" },
        { id: "1920x1080",  label: "1920 × 1080+" },
        { id: "2560x1440",  label: "2560 × 1440+" },
        { id: "3840x2160",  label: "3840 × 2160+" },
        { id: "5120x2880",  label: "5120 × 2880+" }
    ])
    property int whCategoryMask: 7
    property int whPurityMask: 1
    property string whAtLeast: ""
    // how big the wallpaper cards are: 1 = S, 2 = M, 3 = L. aether's own
    // wallhaven grid has this in its corner.
    property int gridSize: 2
    property var whItems: []
    property string whQuery: ""
    property string whSorting: "toplist"
    property int whPage: 1
    property int whLastPage: 1
    property int whTotal: 0
    property bool whSearching: false
    // true when the in-flight whSearchProc run should APPEND its page to
    // whItems instead of replacing them (infinite scroll). Set by
    // startWhRun() along with the request it belongs to, consumed at the
    // top of the parse — which is safe because `busy` keeps a newer run
    // from starting before this one has been read. The rebuild takes it as
    // an argument rather than re-reading it.
    property bool whAppending: false
    property string whLoadedFor: ""   // "sorting|query" behind whItems

    // ==================================================================
    // palette
    // ==================================================================
    // matugen scheme types (matugen -t), picked from the same dropdown
    // aether's extraction modes used to feed. "material" survives as
    // an alias for tonal-spot so saved sessions still resolve.
    property string extractMode: "scheme-tonal-spot"
    property bool lightMode: false
    property var basePalette: []      // 16 raw (extraction or preset)
    property var palette: []          // 16 shown + used to create the theme
    property string paletteSource: "" // path basePalette came from
    property var schemeCache: ({})    // "type|light|path" -> matugen scheme JSON text
    property string schemeSource: ""  // path schemeCache's current scheme came from
    property bool presetActive: false
    property string presetName: ""
    property var adjustments: ({})

    property bool extracting: false
    property bool adjusting: false
    property bool applying: false
    property string statusMsg: ""
    property bool createWithApply: true

    // ==================================================================
    // editor view
    // ==================================================================
    // The editor is aether's own "view" tab: one wallpaper blown up, with
    // its palette underneath as a table of named slots. It reads the same
    // `palette` the picker edits, so the two views never disagree.
    // how the big preview fits its box: "fill" (cropped, what aether's own
    // editor shows) or "fit" (the whole picture, letterboxed)
    property string editorFit: "fill"
    // semantic roles aether derives from the palette (accent, bg shades,
    // orange/brown, ...) -- `aether --show-variables` output.
    property var semanticVars: ({})
    property bool semanticBusy: false
    // favourites (paths), for the heart on a card. Stored by us now
    // (aether-data/favorites.json) — the old binary kept its list in
    // WebKit localstorage, unreachable without it.
    property var favorites: []
    property bool favBusy: false

    // "1.7 MB" / "50 KB" -- the original download size, byte-for-byte
    // what aether's own card footer prints.
    function humanSize(bytes) {
        const b = Number(bytes)
        if (!b || b <= 0) return ""
        if (b < 1024) return b + " B"
        if (b < 1048576) return Math.round(b / 1024) + " KB"
        return (b / 1048576).toFixed(1) + " MB"
    }

    // Rapid arrow-key scrolling fires extracts faster than they finish. Only
    // the LAST requested path matters, so park it and drain when the running
    // one exits — otherwise the preview lags behind the selection.
    property string pendingExtractPath: ""
    property bool pendingExtractLightMode: false
    property int pendingExtractSession: 0
    property int sessionId: 0

    property var paletteCache: ({})   // "mode|light|path" -> [16]

    readonly property bool busy: extracting || adjusting || applying
    readonly property bool canCreate: selectedWallpaper() !== null
                                      && palette.length === 16 && !busy

    // Wallpaper paths are user files: a space or "#" in a name would truncate
    // the URL at that byte. Same helper LockScreen.qml uses. wallhaven cards
    // already carry an http(s) URL, which needs no prefixing.
    function fileUrl(path) {
        if (!path) return ""
        const s = String(path)
        if (s.startsWith("http://") || s.startsWith("https://")) return s
        return "file://" + s.split("/").map(encodeURIComponent).join("/")
    }

    function defaultAdjustments() {
        const out = {}
        for (const k in limits) out[k] = limits[k].default
        return out
    }

    // ==================================================================
    // session
    // ==================================================================
    function openPicker() {
        // Bar.qml hands WlrKeyboardFocus.Exclusive to Launcher/Themes/
        // Wallpapers/Clipboard. Two surfaces claiming it at once fight over
        // the keyboard and neither wins, so retire those first.
        Launcher.closeLauncher()
        Themes.closePicker()
        Wallpapers.closePicker()
        Clipboard.close()
        beginSession()
        open = true
    }

    function closePicker() { open = false }
    function toggle() { open ? closePicker() : openPicker() }
    function dismiss() { closePicker() }

    function beginSession() {
        sessionId++
        filter = ""
        pendingExtractPath = ""
        applying = applyProc.running || whDownloadProc.running
        extracting = extractProc.running
        statusMsg = applying ? "Finishing previous apply ..." : ""
        listLoaded = false
        refresh()
        refreshFavorites()
        if (view === "wallhaven" && whItems.length === 0)
            whSearchTimer.restart()
    }

    function refresh() { if (!listProc.running) listProc.running = true }

    // ==================================================================
    // navigation between the three views / groups
    // ==================================================================
    function setView(v) {
        if (v === view) return
        if (v === "editor") {
            // The editor shows ONE wallpaper — the one that was selected
            // before the tab was opened. currentIndex deliberately does
            // NOT reset: the arrows in the editor walk the same list the
            // grid was drawing.
            view = v
            filter = ""
            groupOpen = false
            addTheme = ""
            editorIndex = currentIndex
        } else {
            view = v
            filter = ""
            groupOpen = false
            addTheme = ""
            currentIndex = 0
        }
        if (v === "wallhaven" && whItems.length === 0) whSearchTimer.restart()
        rebuildModel()
        Qt.callLater(extractTimer.restart)
    }

    function openGroup(name) {
        view = "themes"
        filter = ""
        groupTheme = name
        groupOpen = true
        currentIndex = 0
        rebuildModel()
        Qt.callLater(extractTimer.restart)
    }

    function closeGroup() {
        groupOpen = false
        filter = ""
        currentIndex = 0
        rebuildModel()
        Qt.callLater(extractTimer.restart)
    }

    // "+ add wallpaper to <theme>" from inside an open group: the picker then
    // behaves as a source browser whose footer adds instead of creates.
    function beginAdd(themeName, toView) {
        addTheme = themeName
        view = toView
        filter = ""
        currentIndex = 0
        rebuildModel()
        Qt.callLater(extractTimer.restart)
    }

    function cancelAdd() {
        addTheme = ""
        view = "themes"
        rebuildModel()
    }

    // Esc / the breadcrumb: leave the deepest state you are in.
    function goBack() {
        if (addTheme !== "") { cancelAdd(); return }
        if (groupOpen) { closeGroup(); return }
        dismiss()
    }

    // ==================================================================
    // rename / delete the theme a card points at
    //
    // The picker never touches ~/.config/themes itself: theme-manage.py does
    // the path validation and the two regenerable derived files (shell
    // thumbnail, btop theme), and it refuses to delete the theme the desktop
    // is currently wearing — btop, hyprland and kitty still point at it.
    // ==================================================================
    property bool managing: false
    // `notice` deliberately outlives `statusMsg`: listProc wipes statusMsg the
    // moment the rescan lands, which would erase "renamed gruvbox" a frame
    // after it appeared.
    property string notice: ""
    Timer {
        id: noticeTimer
        interval: 3500
        repeat: false
        onTriggered: root.notice = ""
    }
    function say(msg) { root.notice = msg; noticeTimer.restart() }

    // The theme Rename / Delete act on: the group you are inside, or the group
    // card under the cursor. "" in Local, in wallhaven, and in add-mode.
    function targetGroup() {
        if (view !== "themes" || addTheme !== "") return ""
        if (groupOpen) return groupTheme
        const it = viewModel[currentIndex]
        if (it && it.kind === "group") return String(it.theme || "")
        return ""
    }

    // Directory names have to be slugs: theme-manage.py rejects anything else
    // before it is ever joined onto ~/.config/themes.
    function slugify(s) {
        return String(s).trim().toLowerCase()
            .replace(/\s+/g, "-")
            .replace(/[^a-z0-9._-]+/g, "-")
            .replace(/-+/g, "-")
            .replace(/^[-.]+/, "")
            .replace(/[-.]+$/, "")
            .slice(0, 64)
    }

    function renameTheme(from, to) {
        if (managing) return
        if (!from) { say("select a theme first"); return }
        const clean = slugify(to)
        if (!clean) { say("type a name first"); return }
        if (clean === from) return
        manageProc.op = "rename"
        manageProc.argA = from
        manageProc.argB = clean
        managing = true
        manageProc.running = true
    }

    function deleteTheme(name) {
        if (managing) return
        if (!name) { say("select a theme first"); return }
        manageProc.op = "delete"
        manageProc.argA = name
        manageProc.argB = ""
        managing = true
        manageProc.running = true
    }

    // Delete ONE wallpaper file — from the theme it lives in (group
    // items) or the standalone library (theme ""). theme-manage.py
    // re-validates the path against the wallpaper folders and refuses
    // the live wallpaper and a theme's last image; the live check is
    // repeated here so the refusal lands instantly, no process spawn.
    function deleteWallpaper(it) {
        if (managing) return
        if (!it || !it.path) { say("select a wallpaper first"); return }
        if (it.path === Wallpapers.current) {
            say("that wallpaper is live — set another one first")
            return
        }
        manageProc.op = "delete-wallpaper"
        manageProc.argA = String(it.theme || "")
        manageProc.argB = String(it.path)
        managing = true
        manageProc.running = true
    }

    Process {
        id: manageProc
        property string op: "delete"
        property string argA: ""
        property string argB: ""
        property bool parsed: false
        running: false
        command: op === "rename"
            ? ["python3", root.manageScript, "rename", argA, argB]
            : op === "delete-wallpaper"
              ? ["python3", root.manageScript, "delete-wallpaper", argA, argB]
              : ["python3", root.manageScript, "delete", argA]
        stdout: StdioCollector {
            onStreamFinished: {
                manageProc.parsed = true
                try {
                    const d = JSON.parse(text)
                    if (!d.ok) { root.say(String(d.error || "that did not work")); return }
                    if (manageProc.op === "delete-wallpaper") {
                        root.say("deleted " + d.deleted
                            + (manageProc.argA !== "" ? " from " + manageProc.argA : ""))
                    } else if (manageProc.op === "delete") {
                        root.say("deleted " + manageProc.argA)
                        // Leaving a group you just deleted would keep drawing
                        // its cards until the rescan lands.
                        if (root.groupOpen && root.groupTheme === manageProc.argA)
                            root.closeGroup()
                    } else {
                        root.say("renamed " + manageProc.argA + " → " + d.name)
                        // Follow the rename instead of dropping back to the root.
                        if (root.groupOpen && root.groupTheme === manageProc.argA)
                            root.groupTheme = d.name
                    }
                    root.filter = ""
                    root.currentIndex = 0
                    root.rebuildModel()
                    root.refresh()
                    Qt.callLater(extractTimer.restart)
                } catch (e) {
                    root.say("theme operation failed")
                    console.warn("theme-manage parse:", e)
                }
            }
        }
        onExited: (code) => {
            if (code !== 0 && !manageProc.parsed)
                root.say("theme operation failed")
            manageProc.parsed = false
            root.managing = false
        }
    }

    // ==================================================================
    // the model the grid draws
    // ==================================================================
    function groupOf(name) {
        for (let i = 0; i < groups.length; ++i)
            if (groups[i].name === name) return groups[i]
        return null
    }

    // wallhaven id -> local thumbnail path. A MAP rather than a field on
    // the item: the item list is copied into the view model on every
    // rebuild, and a rebuild would drop the path again — and a rebuild
    // also throws the grid's scroll position away.
    property var localThumbs: ({})

    // ids whose thumbnail could not be fetched. Without this the picker
    // asks for the same image again and again, one process after another.
    property var thumbFailed: ({})

    function wallpaperCard(it, kind) {
        // `path` is the file that ends up as the theme background, and for
        // wallhaven it is a remote URL. `extract` is what the palette is read
        // from, so it must always be a local file — aether's cached 800 px
        // preview (or the wallhaven thumbnail), falling back to the original.
        //
        // A wallhaven card draws from the CDN (Qt fetches those in parallel
        // and the grid fills in as they land) and keeps a LOCAL copy only
        // for the wallpaper that is selected, because the palette extractor
        // cannot read a URL.
        const isRemote = kind === "wallhaven"
        const local = it.previewPath || it.thumbnailPath || it.path || ""
        const cached = localThumbs[it.id] || ""
        return {
            kind: kind || "wallpaper",
            title: String(it.name || "").replace(/\.[^.]+$/, ""),
            sub: it.theme || "",
            preview: (isRemote && cached) ? cached : (isRemote ? (it.thumbURL || local) : local),
            extract: isRemote ? cached : local,
            path: it.path || "",
            theme: it.theme || "",
            id: it.id || "",
            remote: isRemote,
            // the card footer prints both of these, exactly like aether's
            // own wallhaven grid: "3840 × 2160" and "1.7 MB"
            resolution: it.resolution || "",
            fileSize: it.file_size || it.size || 0,
            downloadedPath: it.downloadedPath || "",
            localThumb: cached
        }
    }

    function matches(item, q) {
        if (!q) return true
        const s = q.toLowerCase()
        return item.title.toLowerCase().includes(s)
            || (item.sub && item.sub.toLowerCase().includes(s))
    }

    // isAppend: true only when the caller grew whItems in place (infinite
    // scroll). The grid preserves its scroll offset for those rebuilds and
    // starts at the top for every other one, so this is passed explicitly
    // instead of being re-read from whAppending — by the time the rebuild
    // runs the flag has already been consumed.
    function rebuildModel(isAppend = false) {
        let out = []
        if (view === "editor") {
            // The editor has no list of its own: it shows ONE wallpaper,
            // the one that was selected before the tab was opened. The
            // model is left alone so that wallpaper is still in it.
            return
        } else if (view === "wallhaven") {
            out = whItems.map(it => wallpaperCard(it, "wallhaven"))
        } else if (view === "themes") {
            if (groupOpen) {
                const g = groupOf(groupTheme)
                if (g) out = g.wallpapers.map(it => wallpaperCard(it, "wallpaper"))
            } else {
                out = groups.map(g => ({
                    kind: "group",
                    title: g.name,
                    sub: g.count + (g.count === 1 ? " wallpaper" : " wallpapers"),
                    preview: g.cover,
                    path: "",
                    theme: g.name,
                    id: "",
                    remote: false
                }))
            }
        } else {
            out = localItems.map(it => wallpaperCard(it, "wallpaper"))
        }
        // The search box is sent to wallhaven as the query itself; re-filtering
        // the returned page by the same text client-side would delete every
        // result (wallhaven thumbnails carry no name to match against).
        const q = filter.trim()
        if (q && view !== "wallhaven") out = out.filter(it => matches(it, q))
        // Fires before the reassignment, so the grid can snapshot its
        // scroll offset while the old delegates are still alive.
        aboutToRebuild(isAppend)
        viewModel = out
        if (currentIndex >= out.length) currentIndex = Math.max(0, out.length - 1)
        rebuildSettled()
    }

    function selectedWallpaper() {
        const it = viewModel[currentIndex]
        if (!it || it.kind === "group" || !it.path) return null
        return it
    }

    function move(delta) {
        if (viewModel.length === 0) return
        currentIndex = (currentIndex + delta + viewModel.length) % viewModel.length
        Qt.callLater(extractTimer.restart)
    }

    function select(i) {
        if (i < 0 || i >= viewModel.length) return
        currentIndex = i
        Qt.callLater(extractTimer.restart)
    }

    // Enter / double-click on a card: groups open, wallpapers act.
    function activate() {
        const it = viewModel[currentIndex]
        if (!it) return
        if (it.kind === "group") { openGroup(it.theme); return }
        if (addTheme !== "") addToTheme()
        else create(true)              // Enter = create AND apply
    }

    function setFilter(f) {
        filter = f
        currentIndex = 0
        rebuildModel()
        if (view === "wallhaven") whSearchTimer.restart()
        else Qt.callLater(extractTimer.restart)
    }

    // ==================================================================
    // editor
    // ==================================================================
    // The card the editor is showing: the selected one, or — when the
    // editor was opened from a card that is no longer selected — the one
    // the editor remembers.
    property int editorIndex: -1
    readonly property var editorItem: {
        const m = viewModel
        // In the editor the selection IS the wallpaper on screen, so the
        // arrow keys walk the list behind it and the big preview follows.
        if (view === "editor") {
            const it = m[currentIndex]
            return (it && it.kind !== "group") ? it : null
        }
        if (editorIndex >= 0 && editorIndex < m.length) {
            const it = m[editorIndex]
            if (it && it.kind !== "group") return it
        }
        return selectedWallpaper()
    }

    function openEditor() {
        const it = selectedWallpaper()
        if (!it) { statusMsg = "select a wallpaper first"; return }
        editorIndex = currentIndex
        if (view !== "editor") setView("editor")
        refreshSemantic()
        refreshFavorites()
    }

    function closeEditor() {
        if (view === "editor") setView("wallhaven")
    }

    function editorSetFit(mode) {
        editorFit = (editorFit === mode) ? (mode === "fit" ? "fill" : "fit") : mode
    }

    // The image the big preview draws. For a local wallpaper that is the
    // file itself; for a wallhaven hit it is the CDN URL until its
    // thumbnail has been fetched for the palette extraction, after which
    // the local copy is used — wallhaven's CDN throttles anonymous
    // clients hard enough that a blank preview can outlast a whole
    // session, while a file on disk just works.
    readonly property string editorImage: {
        const it = editorItem
        if (!it) return ""
        if (it.downloadedPath) return fileUrl(it.downloadedPath)
        if (it.remote) {
            const cached = localThumbs[it.id]
            if (cached) return fileUrl(cached)
            return it.preview || ""
        }
        return fileUrl(it.path)
    }

    readonly property string editorTitle: {
        const it = editorItem
        if (!it) return ""
        return it.title || ""
    }

    readonly property string editorResolution: {
        const it = editorItem
        if (!it) return ""
        return it.resolution || ""
    }

    readonly property string editorLocation: {
        const it = editorItem
        if (!it) return ""
        if (it.downloadedPath) return it.downloadedPath
        if (it.remote) return it.path || ""
        return it.path || ""
    }

    // "Use" on a card: this wallpaper becomes the theme. It is the same
    // path the footer's "Create + apply" takes, minus the create step when
    // the wallpaper is already part of a theme.
    function useSelected() {
        const it = selectedWallpaper()
        if (!it) { statusMsg = "select a wallpaper first"; return }
        create(true)
    }

    // "+ Extra" on a card: the wallpaper joins the theme that is open, or
    // the theme of the card it belongs to, without touching any colour.
    function extraSelected() {
        const it = selectedWallpaper()
        if (!it) { statusMsg = "select a wallpaper first"; return }
        const target = addTheme !== "" ? addTheme : (it.theme || "")
        if (!target) {
            // nothing to add to — the wallpaper becomes its own theme
            create(false)
            return
        }
        addTheme = target
        addToTheme()
    }

    // ==================================================================
    // editor actions
    // ==================================================================
    // Open the wallpaper where it really lives — the file for a local one,
    // the wallhaven page for a remote one.
    function openExternally(it) {
        if (!it) return
        const target = (it.downloadedPath || it.path || "").trim()
        if (target === "") { statusMsg = "nothing to open"; return }
        if (target.startsWith("http://") || target.startsWith("https://"))
            openProc.command = ["xdg-open", target]
        else
            openProc.command = ["xdg-open", target]
        openProc.running = true
    }

    // Set the wallpaper itself, without touching a single colour. Remote
    // wallpapers are downloaded first — Background.qml prepends file://
    // and cannot load a URL, so the image has to be on disk.
    function setWallpaper(it) {
        if (!it) return
        const target = (it.downloadedPath || it.path || "").trim()
        if (target === "") { statusMsg = "nothing to set"; return }
        if (it.remote && !it.downloadedPath) {
            startDownload(it, "wallpaper")
            return
        }
        setWallpaperFile(target)
    }

    function setWallpaperFile(path) {
        wallpaperProc.forPath = path
        wallpaperProc.running = true
        statusMsg = "wallpaper set"
    }

    // Pull a fresh palette out of the wallpaper on screen.
    function reextract() {
        const it = editorItem || selectedWallpaper()
        if (!it) { statusMsg = "select a wallpaper first"; return }
        paletteCache = ({})
        if (presetActive) { presetActive = false; presetName = "" }
        startExtractNow(it.extract)
    }

    // A palette nobody chose: aether's own Random / Shuffle buttons.
    function randomPalette() {
        if (basePalette.length < 16) { statusMsg = "no palette yet"; return }
        const p = basePalette.slice(0, 16)
        for (let i = p.length - 1; i > 0; --i) {
            const j = Math.floor(Math.random() * (i + 1))
            const t = p[i]; p[i] = p[j]; p[j] = t
        }
        basePalette = p
        runAdjust()
    }

    function shufflePalette() {
        if (palette.length < 16) { statusMsg = "no palette yet"; return }
        const p = palette.slice(0, 16)
        for (let i = p.length - 1; i > 0; --i) {
            const j = Math.floor(Math.random() * (i + 1))
            const t = p[i]; p[i] = p[j]; p[j] = t
        }
        basePalette = p
        runAdjust()
    }

    // ==================================================================
    // favourites
    // ==================================================================
    function refreshFavorites() {
        favProc.path = root.dataDir + "/favorites.json"
        favProc.reload()
    }

    function isFavorite(path) {
        if (!path) return false
        for (const f of favorites) if (f === path) return true
        return false
    }

    function toggleFavorite(path) {
        if (!path) return
        const has = isFavorite(path)
        const next = has ? favorites.filter(f => f !== path) : favorites.concat([path])
        favorites = next
        const json = JSON.stringify(next)
        favToggleProc.json = json
        favToggleProc.running = true
    }

    // ==================================================================
    // semantic colours (matugen scheme -> role mapping)
    // ==================================================================
    // matugen-map.py `--scheme` runs the exact mapper matugen-apply.sh
    // uses at Create time, so the shades shown in the editor are the
    // ones that would actually land in the theme. Two paths:
    //   happy path (no preset, no adjustments) -> the scheme itself;
    //   otherwise the adjusted 16 are mapped positionally.
    // The scheme for the happy path is the one extractProc cached, so
    // this is normally a pure function of paletteSource.
    function refreshSemantic() {
        if (palette.length !== 16) { semanticVars = ({}); return }
        if (semanticProc.running) return
        const scheme = schemeFor(paletteSource)
        semanticProc.forScheme = scheme || ""
        semanticProc.forPalette = JSON.stringify(palette.slice(0, 16))
        semanticProc.forLightMode = lightMode
        semanticProc.running = true
    }

    function schemeFor(path) {
        if (!path) return ""
        return schemeCache[paletteCacheKey(path, extractMode, lightMode)] || ""
    }

    // true when the displayed palette is exactly the scheme's base16 —
    // only then may the mapper take the scheme path at Create time
    function paletteIsSchemeBase() {
        if (!paletteSource || palette.length < 16 || basePalette.length < 16) return false
        if (!schemeFor(paletteSource)) return false
        for (let i = 0; i < 16; i++)
            if (String(palette[i]).toLowerCase() !== String(basePalette[i]).toLowerCase())
                return false
        return true
    }

    // ==================================================================
    // wallhaven
    // ==================================================================
    function setSorting(id) {
        if (whSorting === id) return
        whSorting = id
        whSearchTimer.restart()
    }
    // wallhaven's own "Search for similar..." — the API spells it like:<id>,
    // so this is exactly the query a user could type, minus the typing. The
    // id is the selected card's (its label prints it too), and setFilter()
    // takes the same path as typing: debounce timer -> whSearch().
    function whSimilar() {
        if (view !== "wallhaven") return
        const it = viewModel[currentIndex]
        if (!it || !it.id) {
            statusMsg = "select a wallhaven result first"
            return
        }
        setFilter("like:" + it.id)
    }
    function whSearchKey() { return whSorting + "|" + filter.trim() }

    // The filter chips above the grid take part in the request, so the key
    // that decides "is what is on screen still what was asked for" has to
    // include them — otherwise flipping a chip would keep the old results.
    function whFilterKey() {
        return whSorting + "|" + whCategoryMask + "|" + whPurityMask
            + "|" + whAtLeast + "|" + filter.trim()
    }

    function toggleWhCategory(id) {
        const row = whCategories
        let mask = 0
        for (const c of row) {
            if (c.id === id) {
                // clicking the only lit chip clears it; clicking a lit one
                // turns it off; clicking an unlit one turns it on
                mask = (mask & c.bit) ? (mask & ~c.bit) : (mask | c.bit)
            } else {
                mask |= c.bit
            }
        }
        // never leave the grid with nothing selected — an empty bitmask
        // makes wallhaven answer with the whole site
        if (mask === 0) {
            for (const c of row) if (c.id === id) mask = c.bit
        }
        whCategoryMask = mask
        whSearchTimer.restart()
    }

    function toggleWhPurity(id) {
        const row = whPurities
        let mask = 0
        for (const c of row) {
            if (c.id === id) {
                mask = (mask & c.bit) ? (mask & ~c.bit) : (mask | c.bit)
            } else {
                mask |= c.bit
            }
        }
        if (mask === 0) {
            for (const c of row) if (c.id === id) mask = c.bit
        }
        whPurityMask = mask
        whSearchTimer.restart()
    }

    function setWhAtLeast(id) {
        if (whAtLeast === id) return
        whAtLeast = id
        whSearchTimer.restart()
    }

    // wallhaven takes these as a THREE-DIGIT string of 0/1 — one digit per
    // category, in wallhaven's own order — NOT as a bitmask. Sending a
    // bitmask makes the API answer 500 (verified live: categories=7 -> 500,
    // categories=111 -> 24 results).
    function whCategoryDigits() {
        const order = ["general", "anime", "people"]
        let out = ""
        for (const id of order) {
            let bit = 0
            for (const c of whCategories) if (c.id === id) bit = c.bit
            out += (whCategoryMask & bit) ? "1" : "0"
        }
        return out
    }

    function whPurityDigits() {
        const order = ["sfw", "sketchy", "nsfw"]
        let out = ""
        for (const id of order) {
            let bit = 0
            for (const p of whPurities) if (p.id === id) bit = p.bit
            out += (whPurityMask & bit) ? "1" : "0"
        }
        return out
    }

    // Single entry point for a wallhaven fetch. The whole request state
    // (q / sorting / pg) lives on whSearchProc and is read back by the
    // parse, so a run may only start once the PREVIOUS one has been fully
    // parsed and reaped: `running` alone is not enough, because
    // StdioCollector can outlive the process (the same hazard this file
    // documents for whDownloadProc) and a run started inside that window
    // would inherit the old run's pg and append intent. `busy` is that
    // handshake, cleared by finishRun() once both halves have reported.
    function startWhRun(append, page) {
        whSearchProc.outputFinished = false
        whSearchProc.processExited = false
        whSearchProc.busy = true
        whAppending = append
        whSearching = true
        whSearchProc.q = filter.trim()
        whSearchProc.sorting = whSorting
        whSearchProc.pg = page
        whSearchProc.categories = whCategoryMask
        whSearchProc.purity = whPurityMask
        whSearchProc.atLeast = whAtLeast
        whSearchProc.running = true
    }

    function whSearch() {
        if (view !== "wallhaven") return
        if (whSearchProc.busy) { whDirty = true; return }
        startWhRun(false, 1)
    }

    // Infinite scroll (replaces the old ◀ ▶ pager): AetherGrid calls this
    // when the viewport comes within about a screen of the tail of the
    // loaded results — deliberately NOT at the very end, because a page
    // costs ~2 s and almost all of that is network to wallhaven.cc, so
    // waiting until the last pixel means watching a static screen for two
    // seconds. One page at a time; the next page is requested
    // speculatively (whPage only advances when the response echoes it
    // back), so a failed fetch retries the same page instead of skipping
    // it. New searches/sortings reset to page 1 via whSearch() and
    // replace the list as before.
    //
    // A call that lands while a run is still in flight — including the
    // window after exit where the output has not been parsed yet, since
    // `busy` covers it — is simply dropped. finishRun() then emits
    // whMoreSettled() unconditionally, which brings the grid back to
    // re-evaluate the prefetch condition, so no trigger can be lost. (This
    // used to park such calls in whMorePending and replay them blindly,
    // which could not know how close to the end the viewport still was.)
    function whMore() {
        if (view !== "wallhaven") return
        if (whSearchProc.busy) return
        if (whPage >= whLastPage) return
        startWhRun(true, whPage + 1)
    }
    // Set by whSearch() when a fresher query arrives while a run is in
    // flight; consumed by finishRun(), which re-runs it so the newest
    // query wins.
    property bool whDirty: false

    // ==================================================================
    // palette: extract -> (preset overrides) -> adjust
    // ==================================================================
    function paletteCacheKey(path, mode, light) {
        return mode + "|" + (light ? "light" : "dark") + "|" + path
    }

    function requestPalette() {
        const item = selectedWallpaper()
        if (!item) {
            basePalette = []; palette = []; paletteSource = ""; extracting = false
            return
        }
        if (presetActive && presets[presetName]) {
            basePalette = presets[presetName].slice(0, 16)
            paletteSource = item.extract
            schemeSource = ""   // a preset has no scheme — positional map
            extracting = false
            runAdjust()
            return
        }
        // A wallhaven wallpaper has no local file yet: the palette has to
        // be read out of one, so the ONE thumbnail that is needed is
        // fetched here. The grid itself draws from the CDN.
        //
        // The map is the source of truth, NOT the card: the cards in the
        // view model are copies made before the thumbnail landed, so asking
        // them would ask for the same image again.
        const cached = localThumbs[item.id] || ""
        if (item.remote && !cached) {
            if (thumbFailed[item.id]) { statusMsg = "no thumbnail for " + item.id; return }
            startThumbFetch(item.id)
            return
        }
        startExtractNow(item.remote ? cached : item.extract)    }

    // Fetch one thumbnail into the local cache, then extract from it.
    function startThumbFetch(id) {
        if (!id) return
        if (localThumbs[id]) { Qt.callLater(() => root.requestPalette()); return }
        if (thumbProc.running) { pendingThumbId = id; return }
        statusMsg = "fetching " + id + " ..."
        thumbProc.forId = id
        thumbProc.gotPath = ""
        thumbProc.running = true
    }

    function noteThumb(id, path) {
        if (!id || !path) return
        const map = Object.assign({}, localThumbs)
        map[id] = path
        localThumbs = map
    }

    // Called by the debounced timer: start unless one is already in flight,
    // in which case _drainPending picks the last request up.
    function startExtractNow(src) {
        if (!src) return
        if (extractProc.running) {
            pendingExtractPath = src
            pendingExtractLightMode = lightMode
            pendingExtractSession = sessionId
            return
        }
        _startExtract(src)
    }

    function _startExtract(src) {
        const key = paletteCacheKey(src, extractMode, lightMode)
        const cached = paletteCache[key]
        if (cached) {
            basePalette = cached.slice(0, 16)
            paletteSource = src
            schemeSource = src
            extracting = false
            statusMsg = ""
            runAdjust()
            _drainPending(src)
            return
        }
        extracting = true
        statusMsg = ""
        extractProc.forPath = src
        extractProc.forKey = key
        extractProc.forSession = sessionId
        extractProc.outputFinished = false
        extractProc.processExited = false
        extractProc.running = true
    }

    function _drainPending(justFinished) {
        if (pendingExtractPath && pendingExtractSession === sessionId
                && pendingExtractPath !== justFinished) {
            const next = pendingExtractPath
            pendingExtractPath = ""
            Qt.callLater(() => root._startExtract(next))
        } else {
            pendingExtractPath = ""
        }
    }

    // In-process HSL adjustments (were `aether --adjust-palette`).
    // Same slider keys/ranges as aether-data/adjustments.json, so the
    // editor UI is untouched; computed locally, applied at Create
    // time via --palette. shadows/highlights/gamma/blackPoint/
    // whitePoint have no cheap HSL analogue and are approximated:
    // shadows/highlights shift lightness in the dark/light thirds,
    // gamma is a midtone curve, black/white point rescale L.
    function runAdjust() {
        if (basePalette.length < 16) { palette = []; return }
        const a = adjustments || {}
        const any = Object.keys(limits).some(k => Number(a[k] || 0) !== (limits[k] ? limits[k].default : 0))
        if (!any) {
            palette = basePalette.slice(0, 16)
            adjusting = false
            refreshSemantic()
            return
        }
        palette = basePalette.slice(0, 16).map(c => adjustColor(c, a))
        adjusting = false
        refreshSemantic()
    }

    function adjustColor(hex, a) {
        let [h, s, l] = hexToHsl(hex)
        const put = (k, d) => Number(a[k] === undefined ? d : a[k])
        h = (h + put("hueShift", 0) / 360 + 1) % 1
        // temperature: warm shifts hue toward red, cool away; tint shifts toward green
        h = (h + put("temperature", 0) * 0.0006 + put("tint", 0) * 0.0004 + 1) % 1
        s = clamp01(s * (1 + put("saturation", 0) / 100) + put("vibrance", 0) / 400)
        l = clamp01(l + put("brightness", 0) / 300 + put("contrast", 0) * (l - 0.5) / 150)
        if (l < 0.5) l = clamp01(l + put("shadows", 0) / 400)
        else l = clamp01(l + put("highlights", 0) / 400)
        const g = put("gamma", 0)
        if (g !== 0) l = clamp01(Math.pow(l, 1 / (1 + g / 200)))
        const bp = put("blackPoint", 0) / 100, wp = put("whitePoint", 0) / 100
        if (bp > 0 || wp > 0) l = clamp01((l - bp) / Math.max(0.05, 1 - bp - wp))
        return hslToHex(h, s, l)
    }

    function clamp01(v) { return Math.max(0, Math.min(1, v)) }

    function hexToHsl(hex) {
        const m = /^#?([0-9a-f]{6})$/i.exec(String(hex || ""))
        if (!m) return [0, 0, 0]
        const n = parseInt(m[1], 16)
        const r = ((n >> 16) & 255) / 255, g = ((n >> 8) & 255) / 255, b = (n & 255) / 255
        const mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn
        let h = 0
        if (d > 0) {
            if (mx === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6
            else if (mx === g) h = ((b - r) / d + 2) / 6
            else h = ((r - g) / d + 4) / 6
        }
        const l = (mx + mn) / 2
        const s = d === 0 ? 0 : d / (l > 0.5 ? 2 - mx - mn : mx + mn)
        return [h, s, l]
    }

    function hslToHex(h, s, l) {
        const f = (n) => {
            const k = (n + h * 12) % 12
            const a = s * Math.min(l, 1 - l)
            const v = l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))
            return Math.round(255 * v).toString(16).padStart(2, "0")
        }
        return "#" + f(0) + f(8) + f(4)
    }

    function setAdjust(key, value) {
        if (!(key in limits)) return
        const lo = limits[key].min, hi = limits[key].max
        const next = Math.max(lo, Math.min(hi, Number(value)))
        const merged = Object.assign({}, adjustments)
        merged[key] = next
        adjustments = merged
        adjustTimer.restart()
    }

    function resetAdjustments() {
        adjustments = defaultAdjustments()
        adjustTimer.restart()
    }

    // aether's own nudge row: ±15° hue, ±15% saturation, cooler/warmer.
    function nudge(kind) {
        const at = k => Number(adjustments[k] || 0)
        const set = (k, v) => setAdjust(k, v)
        if (kind === "hueDown") set("hueShift", at("hueShift") - 15)
        else if (kind === "hueUp") set("hueShift", at("hueShift") + 15)
        else if (kind === "desat") set("saturation", at("saturation") - 15)
        else if (kind === "sat") set("saturation", at("saturation") + 15)
        else if (kind === "cool") set("temperature", at("temperature") - 15)
        else if (kind === "warm") set("temperature", at("temperature") + 15)
    }

    function setExtractMode(m) {
        if (extractMode === m) return
        extractMode = m
        paletteCache = ({})          // a different mode invalidates every preview
        // An active preset pins the palette (requestPalette short-circuits to
        // it), so a mode change would silently do nothing and the dropdown
        // would look broken. Drop the preset and re-extract from the wallpaper.
        if (presetActive) { presetActive = false; presetName = ""; statusMsg = "preset cleared" }
        extractTimer.restart()
    }

    function setLightMode(on) {
        if (lightMode === on) return
        lightMode = on
        paletteCache = ({})
        if (presetActive) { presetActive = false; presetName = ""; statusMsg = "preset cleared" }
        else statusMsg = on ? "light mode" : "dark mode"
        extractTimer.restart()
    }
    function toggleLight() { setLightMode(!lightMode) }

    function applyPreset(name) {
        if (!presets[name]) return
        presetActive = true
        presetName = name
        requestPalette()
    }
    function clearPreset() {
        if (!presetActive) return
        presetActive = false
        presetName = ""
        paletteCache = ({})
        extractTimer.restart()
    }

    // ==================================================================
    // create / add
    // ==================================================================
    // Create builds a brand new theme; addToTheme only ever drops a file into
    // an existing theme's backgrounds/. Neither path rewrites a colour of a
    // theme it did not make — that guarantee lives in matugen-apply.sh.
    function create(withApply) {
        if (applying) return
        const item = selectedWallpaper()
        if (!item) { statusMsg = "select a wallpaper first"; return }
        if (palette.length !== 16) { statusMsg = "palette is not ready yet"; return }
        createWithApply = withApply
        if (item.remote) { startDownload(item); return }
        runApply(item.path, palette)
    }

    function addToTheme() {
        if (applying) return
        const item = selectedWallpaper()
        if (!item) { statusMsg = "select a wallpaper first"; return }
        if (item.remote) { startDownload(item); return }   // adds on completion
        runAdd(item.path)
    }

    function runApply(path, colors) {
        applying = true
        statusMsg = (createWithApply ? "Creating theme ..." : "Saving theme ...")
        applyProc.forPath = path
        applyProc.forPalette = JSON.stringify(colors.slice(0, 16))
        // happy path: untouched scheme -> apply script maps the scheme
        // itself; anything edited goes through --from-palette
        applyProc.forScheme = paletteIsSchemeBase() ? schemeFor(paletteSource) : ""
        applyProc.forLightMode = lightMode
        applyProc.forApply = createWithApply
        applyProc.forAddTo = ""
        applyProc.forSession = sessionId
        applyProc.running = true
    }

    function runAdd(path) {
        applying = true
        statusMsg = "Adding to " + addTheme + " ..."
        applyProc.forPath = path
        applyProc.forPalette = ""
        applyProc.forApply = false
        applyProc.forAddTo = addTheme
        applyProc.forSession = sessionId
        applyProc.running = true
    }

    // ==================================================================
    // Subprocesses
    // ==================================================================

    // semantic roles: matugen-map.py's scheme/palette -> role mapping
    // (the same mapper matugen-apply.sh runs at Create time)
    Process {
        id: semanticProc
        property string forScheme: ""    // matugen scheme JSON, happy path
        property string forPalette: ""   // 16-colour JSON, adjusted path
        property bool forLightMode: false
        running: false
        command: forScheme !== ""
            ? ["bash", "-c", "printf %s \"$1\" | python3 \"$2\" --scheme - $3", "map",
               forScheme, root.mapScript, forLightMode ? "--light" : ""]
            : ["bash", "-c",
               "printf %s \"$1\" | python3 \"$2\" --from-palette /dev/stdin /dev/stdout $3", "map",
               forPalette, root.mapScript, forLightMode ? "--mode light" : "--mode dark"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text)
                    root.semanticVars = d && !d.error ? d : ({})
                } catch (e) {
                    root.semanticVars = ({})
                    console.warn("matugen-map semantic parse:", e)
                }
                root.semanticBusy = false
            }
        }
        onExited: () => { root.semanticBusy = false }
    }

    // one thumbnail into the local cache — the palette extractor needs a
    // real file, the grid does not
    Process {
        id: thumbProc
        property string forId: ""
        property string gotPath: ""
        running: false
        command: ["python3", root.wallhavenScript, "thumb", forId]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = String(text || "").trim()
                if (p) thumbProc.gotPath = p.split("\n").pop().trim()
            }
        }
        onExited: () => {
            if (thumbProc.gotPath) {
                root.noteThumb(thumbProc.forId, thumbProc.gotPath)
                // the card now has a local file, so the extraction can run
                Qt.callLater(() => {
                    const it = root.selectedWallpaper()
                    if (!it) return
                    const cached = root.localThumbs[it.id] || ""
                    if (cached) root.startExtractNow(cached)
                    else if (!it.remote) root.startExtractNow(it.extract)
                })
            } else {
                // it failed: remember that, so the picker does not ask
                // for the same image on every redraw
                const failed = Object.assign({}, root.thumbFailed)
                failed[thumbProc.forId] = true
                root.thumbFailed = failed
                root.statusMsg = "no thumbnail for " + thumbProc.forId
            }
            if (root.pendingThumbId) {
                const next = root.pendingThumbId
                root.pendingThumbId = ""
                Qt.callLater(() => root.startThumbFetch(next))
            } else {
                Qt.callLater(() => root.requestPalette())
            }
        }
    }

    property string pendingThumbId: ""

    // favourites list — our own JSON (see the property comment above)
    FileView {
        id: favProc
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                root.favorites = Array.isArray(d)
                    ? d.map(f => (f && typeof f === "object" && f.path) ? String(f.path) : String(f))
                    : []
            } catch (e) { root.favorites = [] }
            root.favBusy = false
        }
    }

    Process {
        id: favToggleProc
        property string json: ""
        running: false
        command: ["bash", "-c",
            "printf %s \"$1\" > \"$2\"", "qs", json,
            root.dataDir + "/favorites.json"]
        onExited: () => { root.refreshFavorites() }
    }

    // "open externally" — the file manager's default handler
    Process {
        id: openProc
        running: false
        command: ["xdg-open", ""]
    }

    // "set as wallpaper" — quickshell renders the wallpaper itself, so this
    // is the same state file Background.qml watches.
    Process {
        id: wallpaperProc
        property string forPath: ""
        running: false
        command: ["bash", "-c", "printf %s \"$1\" > \"$2\"", "qs",
                  forPath, root.home + "/.local/state/quickshell/current-wallpaper"]
    }

    // Local + grouped listing. scripts/aether-list.py merges aether's own
    // recursive scan (which supplies cached 800 px previews) with a direct
    // scan of ~/.config/themes/*/backgrounds — one theme file exists only in
    // the theme dir, so neither source alone is complete.
    Process {
        id: listProc
        running: false
        command: ["python3", root.listScript]
        stdout: StdioCollector {
            onStreamFinished: {
                root.listLoaded = true
                try {
                    const d = JSON.parse(text)
                    if (d.error) { root.listError = String(d.error); return }
                    root.groups = d.themes || []
                    root.localItems = d.local || []
                    root.listError = ""
                    // The group you were looking at may have vanished.
                    if (root.groupOpen && !root.groupOf(root.groupTheme))
                        root.groupOpen = false
                    root.rebuildModel()
                    if (!root.busy) root.statusMsg = ""
                    Qt.callLater(extractTimer.restart)
                } catch (e) {
                    root.listError = "listing failed"
                    console.warn("aether list parse:", e)
                }
            }
        }
    }

    Process {
        id: extractProc
        property string forPath: ""
        property string forKey: ""
        property int forSession: 0
        property bool outputFinished: false
        property bool processExited: false
        running: false

        function finishRequest() {
            if (!outputFinished || !processExited) return
            root.extracting = false
            root._drainPending(forPath)
        }

        command: {
            const cmd = ["matugen", "image", forPath,
                         "-m", root.lightMode ? "light" : "dark",
                         "-t", root.extractMode === "material" ? "scheme-tonal-spot" : root.extractMode,
                         "--dry-run", "-j", "hex", "--prefer", "darkness"]
            return cmd
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (extractProc.forSession === root.sessionId && text) {
                    try {
                        const d = JSON.parse(text)
                        const c = []
                        const variant = root.lightMode ? "light" : "dark"
                        for (let i = 0; i < 16; i++) {
                            const e = d.base16 && d.base16["base" + i.toString(16).padStart(2, "0")]
                            const col = e && e[variant] && e[variant].color
                            if (!col) break
                            c.push(col)
                        }
                        if (c.length >= 16) {
                            // cache the scheme itself for the semantic
                            // mapper + the Create-time happy path
                            root.schemeCache[extractProc.forKey] = text
                            root.schemeSource = extractProc.forPath
                            root.paletteCache[extractProc.forKey] = c
                            const item = root.selectedWallpaper()
                            // Match on the source we actually requested.
                            // For a wallhaven hit that is the LOCAL thumb
                            // the picker fetched, and the card's own
                            // `extract` field is a stale copy made before
                            // that file existed — so the map is what
                            // decides, not the card.
                            const want = item
                                ? (root.localThumbs[item.id] || item.extract)
                                : ""
                            if (item && want === extractProc.forPath
                                    && extractProc.forSession === root.sessionId) {
                                root.basePalette = c
                                root.paletteSource = extractProc.forPath
                                root.statusMsg = ""
                                root.runAdjust()
                            }
                        } else if (d.error) {
                            root.statusMsg = String(d.error)
                        }
                    } catch (e) { console.warn("aether extract parse:", e) }
                }
                extractProc.outputFinished = true
                extractProc.finishRequest()
            }
        }
        onExited: (code) => {
            extractProc.processExited = true
            extractProc.finishRequest()
        }
    }

    // wallhaven: 1 page = 24 results. The search runs through
    // scripts/wallhaven.py rather than aether's own CLI: aether's
    // `--search-wallhaven` silently drops --ratios/--top-range/--seed and
    // never reports the original file size, and the card footer needs both
    // the size and the category/purity bitmasks the chips above the grid
    // speak. wallhaven.py speaks wallhaven's v1 API directly and returns
    // the exact fields this picker draws.
    Process {
        id: whSearchProc
        property string q: ""
        property string sorting: "toplist"
        property int pg: 1
        property int categories: 7
        property int purity: 1
        property string atLeast: ""
        // Two-flag handshake, same shape as whDownloadProc: stdout can be
        // collected AFTER the process is reaped, so a run only counts as
        // finished once BOTH halves have reported. Until then `busy` stops
        // startWhRun() from launching the next run on top of this one's
        // q/pg/append state — gating on `running` alone was not enough and
        // made every append read as a fresh search.
        property bool busy: false
        property bool outputFinished: false
        property bool processExited: false
        running: false
        command: {
            const cmd = ["python3", root.wallhavenScript, "search"]
            // wallhaven answers 500 on an EMPTY q, so an empty search box
            // asks for everything instead (the site does the same).
            if (q !== "") cmd.push(q)
            else cmd.push("--all")
            cmd.push("--sorting", sorting, "--page", String(pg),
                     "--categories", root.whCategoryDigits(),
                     "--purity", root.whPurityDigits())
            if (atLeast !== "") cmd.push("--at-least", atLeast)
            cmd.push("--json")
            return cmd
        }

        function finishRun() {
            if (!outputFinished || !processExited) return
            busy = false
            root.whSearching = false
            root.whAppending = false
            // a fresher query landed while this run was in flight
            if (root.whDirty) {
                root.whDirty = false
                Qt.callLater(() => root.whSearch())
            }
            // The request is settled. The grid holds the scroll position
            // and the prefetch margin, so IT decides whether another page
            // is wanted; deferred so it lands after any re-search above.
            Qt.callLater(() => root.whMoreSettled())
        }

        stdout: StdioCollector {
            onStreamFinished: {
                // Consume the append intent exactly once, for THIS run —
                // busy gating guarantees no newer run has overwritten it.
                // rebuildModel() takes it as an argument rather than
                // re-reading the flag, so a throw below cannot mislabel a
                // later rebuild.
                const appending = root.whAppending
                root.whAppending = false
                try {
                    const d = JSON.parse(text)
                    // wallhaven.py answers {"results": [...], "meta": {...}};
                    // aether's own CLI answers {"wallpapers": [...]}. Accept
                    // both so a switch between the two backends is invisible.
                    const raw = d.wallpapers || d.results
                    if (Array.isArray(raw)) {
                        const items = raw.map(w => ({
                            name: w.id || "",
                            path: w.path || "",
                            // the CDN thumb: Qt fetches these in parallel and
                            // the grid fills in as they land
                            thumbURL: (w.thumbs && (w.thumbs.large
                                || w.thumbs.original)) || w.thumbURL || "",
                            // the LOCAL copy, fetched only for the wallpaper
                            // that is actually selected
                            localThumb: w.thumb_path || "",
                            id: w.id || "",
                            theme: "",
                            resolution: w.resolution || "",
                            fileSize: w.file_size || 0,
                            category: w.category || "",
                            purity: w.purity || ""
                        }))
                        if (d.meta) {
                            // append runs speculatively (whPage is not
                            // advanced before the request), so fall back to
                            // the page actually requested if the echo is
                            // missing — otherwise page 2 would re-request
                            root.whPage = d.meta.current_page || whSearchProc.pg
                            root.whLastPage = d.meta.last_page || 1
                            root.whTotal = d.meta.total || 0
                        }
                        root.whLoadedFor = root.whFilterKey()
                        root.whSearching = false
                        root.whRetries = 0
                        if (appending) {
                            // infinite scroll: grow the list in place — the
                            // selection and the grid's scroll position must
                            // not jump when the new page lands under it
                            root.whItems = root.whItems.concat(items)
                        } else {
                            root.whItems = items
                            root.currentIndex = 0
                            if (root.whItems.length) Qt.callLater(extractTimer.restart)
                        }
                        root.rebuildModel(appending)
                        root.statusMsg = root.whItems.length === 0 ? "no wallhaven results" : ""
                    } else if (d.error) {
                        root.statusMsg = String(d.error)
                    }
                } catch (e) {
                    root.statusMsg = "wallhaven search failed"
                    console.warn("wallhaven parse:", e)
                    // wallhaven answers 500 when an anonymous client asks
                    // too often (the API caps ~45 requests a minute), so a
                    // failed page is worth one more try a beat later.
                    root.scheduleWhRetry()
                }
                // outside the try so a parse failure cannot latch `busy`
                whSearchProc.outputFinished = true
                whSearchProc.finishRun()
            }
        }
        onExited: () => {
            whSearchProc.processExited = true
            whSearchProc.finishRun()
        }
    }

    // One retry, then give up: a page that keeps failing must not turn
    // into a loop that hammers the API.
    //
    // wallhaven caps ANONYMOUS clients at roughly 45 requests a minute and
    // answers the overflow with a 500, so the wait between tries grows:
    // 2 s, then 6 s, then 15 s. Three tries is plenty — after that the
    // user is told, rather than the picker spinning forever.
    property int whRetries: 0
    function scheduleWhRetry() {
        if (whRetries >= 3) {
            whRetries = 0
            statusMsg = "wallhaven is rate limiting — try again in a minute"
            return
        }
        whRetries++
        whRetryTimer.interval = whRetries === 1 ? 2000 : (whRetries === 2 ? 6000 : 15000)
        whRetryTimer.restart()
    }
    Timer {
        id: whRetryTimer
        interval: 2000
        repeat: false
        onTriggered: root.whSearch()
    }

    Timer {
        id: whSearchTimer
        interval: 450
        repeat: false
        onTriggered: root.whSearch()
    }

    // wallhaven cards act on the CDN URL, so the full image has to land on
    // disk before it can become a theme (or a theme's extra background).
    Process {
        id: whDownloadProc
        property string forId: ""
        property int forSession: 0
        property string downloadedPath: ""
        // StdioCollector can finish AFTER the process exits, so a plain
        // onExited would sometimes read an empty path and report failure for
        // a download that actually succeeded. Same two-flag handshake the
        // palette extractor uses.
        property bool outputFinished: false
        property bool processExited: false
        property string thenRun: ""    // "apply" | "add"
        running: false

        function finishRequest() {
            if (!outputFinished || !processExited) return
            if (forSession !== root.sessionId) { root.applying = false; return }
            if (!downloadedPath) {
                root.applying = false
                root.statusMsg = "download failed"
                return
            }
            // a full image is now on disk: remember where it is for the
            // editor's big preview, whichever way the user goes next
            if (thenRun === "add") root.runAdd(downloadedPath)
            else if (thenRun === "wallpaper") root.setWallpaperFile(downloadedPath)
            else root.runApply(downloadedPath, root.palette)
        }
        // wallhaven.py prints the absolute path on stdout (same
        // contract thumb uses) — no JSON envelope needed here
        command: ["python3", root.wallhavenScript, "download", forId]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = String(text || "").trim().split("\n").pop().trim()
                if (p) {
                    whDownloadProc.downloadedPath = p
                    root.noteDownloaded(whDownloadProc.forId, p)
                }
                whDownloadProc.outputFinished = true
                whDownloadProc.finishRequest()
            }
        }
        onExited: () => {
            whDownloadProc.processExited = true
            whDownloadProc.finishRequest()
        }
    }

    function startDownload(item, after) {
        if (!item || !item.id || applying) return
        applying = true
        statusMsg = "downloading " + item.id + " ..."
        whDownloadProc.forId = item.id
        whDownloadProc.forSession = sessionId
        whDownloadProc.downloadedPath = ""
        whDownloadProc.thenRun = after || (addTheme !== "" ? "add" : "apply")
        whDownloadProc.outputFinished = false
        whDownloadProc.processExited = false
        whDownloadProc.running = true
    }

    // The full image landed on disk: remember WHERE, so the editor's big
    // preview can show the real resolution instead of the CDN thumb.
    function noteDownloaded(id, path) {
        if (!id || !path) return
        for (const it of whItems) {
            if (it.id === id) {
                it.downloadedPath = path
                whItems = whItems.slice()
                return
            }
        }
    }

    Process {
        id: applyProc
        property string forPath: ""
        property string forPalette: ""
        property string forScheme: ""
        property bool forLightMode: false
        property bool forApply: true
        property string forAddTo: ""
        property int forSession: 0
        running: false
        // The scheme JSON is ~18KB — too big to ride argv reliably,
        // and Process.stdin can't be a file the script cp's. So the
        // helper writes it to a temp file first, then runs the apply
        // script with --scheme-file pointing at it (the script
        // consumes and the temp is removed by the helper's trap).
        command: {
            const inner = ["bash", root.applyScript, forPath]
            if (forAddTo !== "") inner.push("--add-to", forAddTo)
            else {
                if (forScheme !== "") inner.push("--scheme-file", "$SCHEME_TMP")
                else if (forPalette !== "") inner.push("--palette", forPalette)
                else inner.push("--mode", root.lightMode ? "light" : "dark")
                if (forLightMode) inner.push("--light")
                if (!forApply) inner.push("--no-apply")
            }
            const script = "SCHEME_TMP=$(mktemp /tmp/selah-scheme-XXXXXX.json); "
                + "trap 'rm -f \"$SCHEME_TMP\"' EXIT; "
                + "printf %s \"$1\" > \"$SCHEME_TMP\"; "
                + "export SCHEME_TMP; exec " + inner.map(s => "'" + s.replace(/'/g, "'\\''") + "'").join(" ")
            return ["bash", "-c", script, "apply", forScheme]
        }
        onExited: (code) => {
            root.applying = false
            if (applyProc.forSession !== root.sessionId) return
            if (code === 0) {
                const added = applyProc.forAddTo !== ""
                root.statusMsg = added
                    ? "wallpaper added to " + applyProc.forAddTo
                    : "theme created"
                if (added) {
                    root.addTheme = ""
                    root.view = "themes"
                    // Land inside the theme you just added to. groupTheme must
                    // be set here: beginAdd() only sets addTheme, and the list
                    // rescan below clears groupOpen when it cannot resolve an
                    // empty groupTheme — which would dump you at the root
                    // instead of showing the wallpaper you just added.
                    root.groupTheme = applyProc.forAddTo
                    root.groupOpen = true
                    root.currentIndex = 0
                    root.rebuildModel()
                }
                // Stay open so you can keep trying wallpapers; Esc closes.
                // The rescan also picks the wallpaper that was just added.
                root.refresh()
            } else {
                root.statusMsg = added ? "add failed" : "create failed"
            }
        }
    }

    Timer {
        id: extractTimer
        interval: 200
        repeat: false
        onTriggered: root.requestPalette()
    }

    Timer {
        id: adjustTimer
        interval: 150
        repeat: false
        onTriggered: root.runAdjust()
    }

    IpcHandler {
        target: "aether"
        function toggle(): void { root.toggle() }
        function open(): void { root.openPicker() }
        function close(): void { root.closePicker() }
        function toggleLight(): void { root.toggleLight() }
        function wallhaven(): void { root.setView("wallhaven") }
        // testing / scripting hooks
        function view(name: string): void { root.setView(name) }
        function openGroup(name: string): void { root.openGroup(name) }
        function setFilter(q: string): void { root.setFilter(q) }
        function setSorting(s: string): void { root.setSorting(s) }
        // testing hook: what the grid's scroll trigger calls
        function whNext(): void { root.whMore() }
        function setMode(m: string): void { root.setExtractMode(m) }
        function preset(name: string): void { root.applyPreset(name) }
        function clearPreset(): void { root.clearPreset() }
        function setAdjust(key: string, value: string): void {
            root.setAdjust(key, Number(value))
        }
        function resetAdjusts(): void { root.resetAdjustments() }
        function select(i: string): void { root.select(Number(i)) }
        function move(d: string): void { root.move(Number(d)) }
        function create(apply: string): void { root.create(apply !== "0") }
        function add(): void { root.addToTheme() }
        function beginAdd(theme: string, viewName: string): void {
            root.beginAdd(theme, viewName)
        }
        function goBack(): void { root.goBack() }
        function rename(from: string, to: string): void { root.renameTheme(from, to) }
        function remove(name: string): void { root.deleteTheme(name) }
        function status(): string {
            const it = root.viewModel[root.currentIndex]
            return JSON.stringify({
                open: root.open,
                view: root.view,
                groupOpen: root.groupOpen,
                group: root.groupTheme,
                addTheme: root.addTheme,
                groups: root.groups.length,
                local: root.localItems.length,
                count: root.viewModel.length,
                index: root.currentIndex,
                kind: it ? it.kind : "",
                path: it ? it.path : "",
                mode: root.extractMode,
                lightMode: root.lightMode,
                preset: root.presetActive ? root.presetName : "",
                palette: root.palette,
                extracting: root.extracting,
                adjusting: root.adjusting,
                applying: root.applying,
                whSearching: root.whSearching,
                whItems: root.whItems.length,
                whLoadedFor: root.whLoadedFor,
                semantic: Object.keys(root.semanticVars || {}).length,
                editorImage: root.editorImage,
                editorTitle: root.editorTitle,
                favorites: root.favorites.length,
                thumbPath: root.localThumbs[root.viewModel[root.currentIndex]
                           ? root.viewModel[root.currentIndex].id : ""] || "",
                whTotal: root.whTotal,
                whPage: root.whPage,
                whLastPage: root.whLastPage,
                target: root.targetGroup(),
                managing: root.managing,
                notice: root.notice,
                status: root.statusMsg
            })
        }
    }
}
