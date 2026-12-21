pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Storage layer for the Settings > Storage card: live volume usage from
// the helper's `overview` command, and cached directory treemap scans
// (`home` = ~, `root` = /) streamed as NDJSON progress while a scan is
// running. Heavy work lives in scripts/storage-scan.py; this singleton
// only owns the data, process lifetimes and staleness rules. The card
// draws and asks for refreshes — it never shells out itself.
Singleton {
    id: root

    readonly property string homePath: Quickshell.env("HOME")
    readonly property string helper:
        root.homePath + "/.config/quickshell/scripts/storage-scan.py"
    readonly property string cacheDir:
        root.homePath + "/.local/state/quickshell/storage"
    readonly property int autoRefreshMs: 30 * 60 * 1000

    // set by the card while its page is on screen; overview polling also
    // gates on the settings window being open on the Storage page
    property bool active: false
    property string target: "home"          // "home" | "root"

    property var overview: []
    property bool overviewLoaded: false
    property string overviewError: ""

    // cached treemaps — parsed JSON { target, root, label, scannedAt,
    // elapsedMs, size, tree } or null when there is no snapshot yet
    property bool loadedHome: false
    property bool loadedRoot: false
    property var homeData: null
    property var rootData: null
    property bool scanningHome: false
    property bool scanningRoot: false
    property bool readingHome: false
    property bool readingRoot: false
    property string errorHome: ""
    property string errorRoot: ""
    // { done, total, items: [{name,size,unreadable}] } — the top-level
    // folders already measured during the current scan (partial treemap
    // while the first snapshot has no cache to show)
    property var progressHome: ({ done: 0, total: 0, items: [] })
    property var progressRoot: ({ done: 0, total: 0, items: [] })

    readonly property bool targetScanning:
        target === "root" ? scanningRoot : scanningHome

    function cacheFor(t) { return t === "root" ? root.rootData : root.homeData }
    function isScanning(t) { return t === "root" ? root.scanningRoot : root.scanningHome }
    function progressFor(t) {
        return t === "root" ? root.progressRoot : root.progressHome
    }
    function errorFor(t) { return t === "root" ? root.errorRoot : root.errorHome }
    function cachePath(t) { return root.cacheDir + "/" + t + ".json" }

    // 1024-based byte labels shared by the card and its treemap tiles.
    // Whole numbers for big values (208 GB), one/two decimals when small;
    // trailing zeros are trimmed so 39.0 GB reads 39 GB.
    function formatBytes(n, decimals) {
        let v = Number(n)
        if (!isFinite(v) || v <= 0) return "0 B"
        if (v < 1024) return Math.round(v) + " B"
        const units = ["KB", "MB", "GB", "TB"]
        let i = -1
        do { v /= 1024; i++ } while (v >= 1024 && i < units.length - 1)
        const d = decimals !== undefined ? decimals
            : (i === 0 ? 0 : v >= 100 ? 0 : v >= 10 ? 1 : 2)
        return v.toFixed(d).replace(/\.0+$|(\.\d*[1-9])0+$/, "$1")
               + " " + units[i]
    }

    // ——— activation ——— the card calls these in Component.onCompleted /
    // onDestruction; a running scan is allowed to finish even if the card
    // is destroyed, so the next visit opens instantly from the new cache.
    function activate() {
        root.active = true
        root.refreshOverview()
        root.setTarget(root.target)
    }
    function deactivate() { root.active = false }

    function setTarget(t) {
        if (t !== "home" && t !== "root") return
        root.target = t
        root.ensure(t)
    }

    function ensure(t) {
        if (!root.active) return
        const loaded = t === "root" ? root.loadedRoot : root.loadedHome
        const reading = t === "root" ? root.readingRoot : root.readingHome
        if (!loaded) {
            if (!reading) root.readCache(t)
            return
        }
        if (root.isScanning(t)) return
        const data = root.cacheFor(t)
        const age = data && data.scannedAt
            ? Date.now() - Number(data.scannedAt) : Infinity
        if (!data || !data.tree || age > root.autoRefreshMs)
            root.startScan(t)
    }

    function refresh(t) {
        if (t === undefined || t === null || t === "") t = root.target
        root.startScan(t)
    }

    // ——— overview: df-style live capacity (fast, polled while visible) ———
    function refreshOverview() {
        if (overviewProc.running) return
        overviewProc.running = true
    }

    Process {
        id: overviewProc
        command: ["python3", root.helper, "overview"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const obj = JSON.parse(text)
                    if (obj && Array.isArray(obj.mounts)) {
                        root.overview = obj.mounts
                        root.overviewLoaded = true
                        root.overviewError = ""
                    } else if (obj && obj.error) {
                        root.overviewError = String(obj.error)
                    }
                } catch (err) {
                    root.overviewError = "Could not read volume usage"
                    console.log("Storage: overview parse failed:", err)
                }
            }
        }
        onExited: (code) => {
            if (code !== 0 && root.overviewError === "")
                root.overviewError = "Could not read volume usage"
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: root.active && SettingsApp.open
                 && SettingsApp.page === "storage"
        onTriggered: root.refreshOverview()
    }

    // ——— cache readers ——— one small cat per target; the helper writes
    // the cache atomically before emitting its done event
    function readCache(t) {
        if (t === "root") {
            if (root.readingRoot || (rootScan.running && root.scanningRoot)) return
            root.readingRoot = true
            rootRead.running = true
        } else {
            if (root.readingHome || (homeScan.running && root.scanningHome)) return
            root.readingHome = true
            homeRead.running = true
        }
    }

    function acceptCache(t, raw) {
        let parsed = null
        let parseError = ""
        if (raw && raw.trim() !== "") {
            try {
                parsed = JSON.parse(raw)
                if (!parsed || typeof parsed.tree !== "object" || !parsed.tree) {
                    parsed = null
                    parseError = "Cache is empty or malformed"
                }
            } catch (err) {
                parsed = null
                parseError = "Cache could not be read"
                console.log("Storage: cache parse failed for", t, err)
            }
        }
        if (t === "root") {
            root.readingRoot = false
            root.rootData = parsed
            root.loadedRoot = true
            if (parseError !== "") root.errorRoot = parseError
        } else {
            root.readingHome = false
            root.homeData = parsed
            root.loadedHome = true
            if (parseError !== "") root.errorHome = parseError
        }
        root.ensure(t)
    }

    Process {
        id: homeRead
        command: ["cat", root.cachePath("home")]
        stdout: StdioCollector {
            onStreamFinished: root.acceptCache("home", text)
        }
        stderr: StdioCollector {}
    }
    Process {
        id: rootRead
        command: ["cat", root.cachePath("root")]
        stdout: StdioCollector {
            onStreamFinished: root.acceptCache("root", text)
        }
        stderr: StdioCollector {}
    }

    // ——— scans ——— stdout is NDJSON: start · progress · done/error
    function startScan(t) {
        if (t !== "home" && t !== "root") return
        const scanning = root.isScanning(t)
        if (scanning) return
        if (t === "root") {
            if (rootScan.running) return
            root.errorRoot = ""
            root.scanningRoot = true
            root.progressRoot = ({ done: 0, total: 0, items: [] })
            rootScan.running = true
        } else {
            if (homeScan.running) return
            root.errorHome = ""
            root.scanningHome = true
            root.progressHome = ({ done: 0, total: 0, items: [] })
            homeScan.running = true
        }
    }

    function onScanLine(t, line) {
        if (!line || line.trim() === "") return
        let e
        try {
            e = JSON.parse(line)
        } catch (err) {
            console.log("Storage: scan line parse failed:", err)
            return
        }
        if (!e || !e.event) return
        if (e.event === "start") {
            if (t === "root")
                root.progressRoot = ({ done: 0, total: Number(e.total) || 0, items: [] })
            else
                root.progressHome = ({ done: 0, total: Number(e.total) || 0, items: [] })
        } else if (e.event === "progress") {
            const prev = root.progressFor(t)
            const items = (prev.items || []).concat([{
                name: String(e.name || "?"),
                size: Number(e.size) || 0,
                unreadable: !!e.unreadable
            }])
            const next = {
                done: Number(e.done) || 0,
                total: Number(e.total) || prev.total || 0,
                items: items
            }
            if (t === "root") root.progressRoot = next
            else root.progressHome = next
        } else if (e.event === "error") {
            const msg = String(e.message || "Scan failed")
            if (t === "root") root.errorRoot = msg
            else root.errorHome = msg
        } else if (e.event === "done") {
            root.scanSucceeded(t)
            root.readCache(t)
        }
    }

    function scanSucceeded(t) {
        if (t === "root") {
            root.scanningRoot = false
            root.errorRoot = ""
        } else {
            root.scanningHome = false
            root.errorHome = ""
        }
    }

    // only reached while the flag is still set: a done event clears it
    // first, so a normal exit is a no-op here
    function finishScan(t, code) {
        if (t === "root") {
            if (!root.scanningRoot) return
            root.scanningRoot = false
            if (root.errorRoot === "")
                root.errorRoot = code === 0
                    ? "Scan ended without a result"
                    : "Scan failed (exit " + code + ")"
        } else {
            if (!root.scanningHome) return
            root.scanningHome = false
            if (root.errorHome === "")
                root.errorHome = code === 0
                    ? "Scan ended without a result"
                    : "Scan failed (exit " + code + ")"
        }
    }

    Process {
        id: homeScan
        command: ["python3", root.helper, "scan", "home"]
        stdout: SplitParser {
            onRead: line => root.onScanLine("home", line)
        }
        stderr: StdioCollector {}
        onExited: (code) => root.finishScan("home", code)
    }
    Process {
        id: rootScan
        command: ["python3", root.helper, "scan", "root"]
        stdout: SplitParser {
            onRead: line => root.onScanLine("root", line)
        }
        stderr: StdioCollector {}
        onExited: (code) => root.finishScan("root", code)
    }
}
