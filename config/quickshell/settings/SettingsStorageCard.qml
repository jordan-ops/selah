import QtQuick
import Quickshell
import Quickshell.Io
import "../services" as Services
import "../widgets" as Widgets

// Storage card — the `storagecard` row type (Settings > Storage).
// Top: live free space on the volume behind the selected map (Home or
// System) plus the live capacity bars for every real mounted filesystem.
// Bottom: a squarified directory treemap of the selected tree (cached under
// ~/.local/state/quickshell/storage/), with breadcrumb drill-down, hover
// details and a manual rescan. All system work lives in services/Storage;
// this file only draws and routes clicks.
Item {
    id: root

    property var e: null

    readonly property string target: Services.Storage.target
    readonly property var cache: Services.Storage.cacheFor(root.target)
    readonly property bool scanning: Services.Storage.isScanning(root.target)
    readonly property string scanError: Services.Storage.errorFor(root.target)
    readonly property var progress: Services.Storage.progressFor(root.target)

    // names below the tree root; [] = at the top. Kept by name (not node
    // reference) so a rescan that changes object identities keeps the
    // user's place when the same folders still exist.
    property var trailNames: []
    property double nowMs: Date.now()

    readonly property string targetLabel: root.target === "root" ? "System" : "Home"
    readonly property real mapH: Math.max(190, Math.min(280,
        Math.round((root.width - 28) * 0.42)))

    readonly property var palette: [
        "#7aa2f7", "#f7768e", "#9ece6a", "#e0af68", "#bb9af7",
        "#7dcfff", "#ff9e64", "#73daca", "#b4a7e7", "#c0caf5"
    ]

    Component.onCompleted: Services.Storage.activate()
    Component.onDestruction: Services.Storage.deactivate()
    onTargetChanged: root.trailNames = []
    onScanningChanged: if (!root.scanning) refreshIcon.rotation = 0

    // re-render "Updated 2m ago" without touching the service
    Timer {
        interval: 30000
        repeat: true
        running: Services.SettingsApp.open && Services.SettingsApp.page === "storage"
        triggeredOnStart: true
        onTriggered: root.nowMs = Date.now()
    }

    // ── live volume headline (the filesystem the active map lives on) ──
    readonly property var focusMount: {
        const ms = Services.Storage.overview || []
        if (root.target === "root") {
            for (let i = 0; i < ms.length; i++)
                if (ms[i].mount === "/") return ms[i]
            return null
        }
        const home = Services.Storage.homePath
        let best = null
        for (let i = 0; i < ms.length; i++) {
            const mp = ms[i].mount
            const inside = mp === "/" ? home.indexOf("/") === 0
                : (home === mp || home.indexOf(mp + "/") === 0)
            if (inside && (!best || mp.length > best.mount.length))
                best = ms[i]
        }
        return best
    }
    readonly property real focusPct: root.focusMount
        ? Number(root.focusMount.pct) || 0 : -1
    readonly property color freeColor: root.focusPct >= 90
        ? Services.Colors.critical
        : (root.focusPct >= 80 ? Services.Colors.warning : Services.Colors.text)
    readonly property string headlineText: root.focusMount
        ? Services.Storage.formatBytes(root.focusMount.avail) + " free"
        : (Services.Storage.overviewLoaded ? "No volume found" : "Reading volumes…")
    readonly property string headlineSub: root.focusMount
        ? root.volumeLabel(root.focusMount) + " volume · "
          + Services.Storage.formatBytes(root.focusMount.total) + " total · "
          + Math.round(root.focusPct) + "% used"
        : (Services.Storage.overviewError !== "" ? Services.Storage.overviewError
                                                 : "Checking mounted filesystems")

    function usageColor(pct) {
        if (pct >= 90) return Services.Colors.critical
        if (pct >= 80) return Services.Colors.warning
        return Services.Colors.accent
    }

    function volumeLabel(m) {
        if (!m) return ""
        if (m.mount === "/") return "System"
        if (m.mount === "/home") return "Home"
        if (m.mount === "/boot" || m.mount === "/boot/efi") return "Boot"
        return String(m.mount || "").split("/").filter(Boolean).pop() || m.mount
    }

    // ── treemap navigation ──
    // while the first scan runs there is no cache yet: the folders that
    // already finished become a growing top-level map in real time
    readonly property var partialRoot: {
        if (root.cache && root.cache.tree) return null
        const p = Services.Storage.progressFor(root.target)
        const kids = []
        let total = 0
        if (p && p.items) {
            for (let i = 0; i < p.items.length; i++) {
                const it = p.items[i]
                if (!(it.size > 0)) continue
                kids.push({
                    name: it.name, size: it.size,
                    dir: !it.unreadable, children: []
                })
                total += it.size
            }
        }
        if (kids.length === 0) return null
        kids.sort((a, b) => b.size - a.size)
        return {
            name: root.target === "root" ? "System" : "Home",
            size: total, dir: true, children: kids
        }
    }
    readonly property var sourceRoot: (root.cache && root.cache.tree)
        ? root.cache.tree : root.partialRoot
    readonly property var navState: {
        const r = root.sourceRoot
        if (!r) return { nodes: [], names: [], current: null }
        const nodes = [r]
        const names = []
        let n = r
        const trail = root.trailNames || []
        for (let i = 0; i < trail.length; i++) {
            const kids = n.children || []
            let hit = null
            for (let k = 0; k < kids.length; k++) {
                const c = kids[k]
                if (c.dir && !c.synthetic && c.name === trail[i]
                    && Array.isArray(c.children) && c.children.length > 0) {
                    hit = c
                    break
                }
            }
            if (!hit) break
            nodes.push(hit)
            names.push(hit.name)
            n = hit
        }
        return { nodes: nodes, names: names, current: n }
    }
    readonly property var displayNode: root.navState.current
    readonly property var breadcrumbs: root.navState.nodes
    readonly property var crumbModel: {
        const nodes = root.breadcrumbs
        const out = []
        for (let i = 0; i < nodes.length; i++)
            out.push({
                index: i,
                label: i === 0
                    ? (root.target === "root" ? "/" : "Home")
                    : String(nodes[i].name || ""),
                last: i === nodes.length - 1
            })
        return out
    }
    function openCrumb(i) {
        if (i >= root.breadcrumbs.length - 1) return
        root.trailNames = root.navState.names.slice(0, i)
    }
    function openFolder(child) {
        root.trailNames = root.navState.names.concat([child.name])
    }
    function setTarget(t) {
        if (t === root.target) return
        root.trailNames = []
        Services.Storage.setTarget(t)
    }

    // ── status strings ──
    function ago(ms) {
        if (!ms) return ""
        const s = Math.max(0, Math.floor((root.nowMs - Number(ms)) / 1000))
        if (s < 10) return "just now"
        if (s < 60) return s + "s ago"
        const m = Math.floor(s / 60)
        if (m < 60) return m + "m ago"
        const h = Math.floor(m / 60)
        if (h < 24) return h + "h ago"
        return Math.floor(h / 24) + "d ago"
    }
    readonly property int skippedCount: root.cache && Array.isArray(root.cache.skipped)
        ? root.cache.skipped.length : 0
    readonly property string updatedText: root.cache && root.cache.scannedAt
        ? "Updated " + root.ago(root.cache.scannedAt)
          + (root.skippedCount > 0
             ? " · " + root.skippedCount
               + (root.skippedCount === 1 ? " folder" : " folders") + " skipped"
             : "")
        : ""
    readonly property int scanDone: root.progress ? Number(root.progress.done) || 0 : 0
    readonly property int scanTotal: root.progress ? Number(root.progress.total) || 0 : 0
    readonly property real scanMeasured: {
        let sum = 0
        const items = root.progress ? root.progress.items || [] : []
        for (let i = 0; i < items.length; i++) sum += Number(items[i].size) || 0
        return sum
    }
    readonly property string scanningText: {
        if (!root.scanning) return root.scanError
        const what = "Scanning " + root.targetLabel + "…"
        if (root.scanTotal <= 0)
            return root.scanCacheShown ? what : "Measuring " + root.targetLabel + " folders…"
        return what + " " + root.scanDone + " of " + root.scanTotal + " folders"
    }
    readonly property bool scanCacheShown: !!(root.cache && root.cache.tree)

    readonly property string detailText: {
        const b = treemap.hoveredBox
        const cur = root.navState.current
        if (b) {
            const c = b.item
            const base = cur && cur.size > 0 ? cur.size : (root.sourceRoot ? root.sourceRoot.size : 0)
            const pct = base > 0 ? (Number(c.size) || 0) * 100 / base : 0
            const shownPct = pct >= 10 ? pct.toFixed(0) : pct.toFixed(1)
            let label = c.name === "files" && c.synthetic
                ? "Files directly in this folder"
                : (c.synthetic ? "Grouped smaller items" : String(c.name))
            let tail = ""
            if (b.clickable) tail = " · click to open"
            else if (c.dir && !c.synthetic) tail = " · no deeper breakdown"
            else if (c.synthetic) tail = " · not broken down"
            return label + " · " + Services.Storage.formatBytes(c.size)
                   + " · " + shownPct + "% of "
                   + (cur ? (cur === root.sourceRoot ? root.targetLabel : cur.name) : "folder")
                   + tail
        }
        if (!root.sourceRoot) {
            if (root.scanError !== "") return "Scan didn't finish — use the rescan button to try again"
            return root.scanning ? "The map fills in as top-level folders finish measuring"
                                 : "No map yet — use the rescan button to start a scan"
        }
        if (treemap.boxes.length === 0) return "No measurable items in this folder"
        return "Hover a block for its size · click a folder to drill in"
    }

    // reusable material surface helpers
    readonly property color hairline: Qt.rgba(
        Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g,
        Services.Colors.outlineVariant.b, 0.4)

    // per-row height follows the content, minus the 64px label block the
    // settings list reserves above every card (same contract as Time/Power)
    height: col.implicitHeight
    readonly property real extraHeight: Math.max(0, col.implicitHeight - 64)

    Column {
        id: col
        width: parent.width
        spacing: 10

        Item { width: 1; height: 50 }   // clears the row's label block

        Rectangle {
            id: card
            width: col.width
            height: cardCol.implicitHeight + 28
            radius: 16
            color: Services.Colors.surface
            border.color: root.hairline
            border.width: 1

            Column {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                // ── headline: free space on the active map's volume ──
                Item {
                    width: cardCol.width
                    height: headCol.implicitHeight

                    Column {
                        id: headCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            font.family: Services.Fonts.family
                            width: parent.width
                            text: root.headlineText
                            font.pixelSize: 23
                            font.bold: true
                            color: root.freeColor
                            elide: Text.ElideRight
                        }
                        Text {
                            font.family: Services.Fonts.family
                            width: parent.width
                            text: root.headlineSub
                            font.pixelSize: 11
                            color: Services.Colors.textMuted
                            elide: Text.ElideRight
                        }
                    }
                }

                // ── every real mounted filesystem, live ──
                Column {
                    width: cardCol.width
                    spacing: 6
                    visible: (Services.Storage.overview || []).length > 0

                    Repeater {
                        model: Services.Storage.overview

                        delegate: Item {
                            id: vol
                            required property var modelData
                            required property int index
                            width: cardCol.width
                            height: 28

                            Text {
                                font.family: Services.Fonts.family
                                anchors.left: parent.left
                                anchors.right: volRight.left
                                anchors.rightMargin: 8
                                anchors.top: parent.top
                                elide: Text.ElideRight
                                text: root.volumeLabel(vol.modelData)
                                      + "  ·  " + vol.modelData.device
                                      + "  " + vol.modelData.fstype
                                font.pixelSize: 11
                                font.bold: true
                                color: Services.Colors.text
                            }

                            Row {
                                id: volRight
                                anchors.right: parent.right
                                anchors.top: parent.top
                                spacing: 6

                                Text {
                                    font.family: Services.Fonts.family
                                    text: Services.Storage.formatBytes(vol.modelData.avail)
                                          + " free"
                                    font.pixelSize: 11
                                    color: Services.Colors.text
                                }
                                Text {
                                    font.family: Services.Fonts.family
                                    text: Math.round(Number(vol.modelData.pct) || 0) + "%"
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: root.usageColor(Number(vol.modelData.pct) || 0)
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 5
                                radius: 2.5
                                color: Services.Colors.surfaceContainerHighest

                                Rectangle {
                                    width: Math.max(
                                        (Number(vol.modelData.pct) || 0) > 0 ? 5 : 0,
                                        parent.width * Math.min(1,
                                            Math.max(0, Number(vol.modelData.pct) || 0) / 100))
                                    height: parent.height
                                    radius: 2.5
                                    color: root.usageColor(Number(vol.modelData.pct) || 0)
                                }
                            }
                        }
                    }
                }

                Text {
                    width: cardCol.width
                    visible: (Services.Storage.overview || []).length === 0
                    text: Services.Storage.overviewError !== ""
                        ? Services.Storage.overviewError : "Reading mounted filesystems…"
                    font.family: Services.Fonts.family
                    font.pixelSize: 11
                    color: Services.Storage.overviewError !== ""
                        ? Services.Colors.critical : Services.Colors.textMuted
                }

                Rectangle {
                    width: cardCol.width
                    height: 1
                    color: Services.Colors.outlineVariant
                    opacity: 0.45
                }

                // ── map header: title · Home/System switch · rescan ──
                Item {
                    width: cardCol.width
                    height: 26

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Widgets.MaterialIconSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            content: "grid_view"
                            iconSize: 15
                            customColor: Services.Colors.textMuted
                        }
                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Disk map"
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Rectangle {
                            id: targetSeg
                            width: segRow.implicitWidth + 6
                            height: 26
                            radius: 13
                            color: Services.Colors.background
                            border.color: root.hairline
                            border.width: 1

                            Row {
                                id: segRow
                                x: 3
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0

                                Repeater {
                                    model: [
                                        { key: "home", label: "Home" },
                                        { key: "root", label: "System" }
                                    ]

                                    delegate: Rectangle {
                                        id: seg
                                        required property var modelData
                                        readonly property bool on: root.target === modelData.key
                                        width: segLabel.implicitWidth + 16
                                        height: 20
                                        radius: 10
                                        color: seg.on ? Services.Colors.primary : "transparent"

                                        Behavior on color {
                                            ColorAnimation {
                                                duration: Services.Motion.effectsFast
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                            }
                                        }

                                        Text {
                                            id: segLabel
                                            font.family: Services.Fonts.family
                                            anchors.centerIn: parent
                                            text: seg.modelData.label
                                            font.pixelSize: 10
                                            font.bold: seg.on
                                            color: seg.on ? Services.Colors.primaryText
                                                          : Services.Colors.textMuted
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.setTarget(seg.modelData.key)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: refreshBtn
                            width: 26
                            height: 26
                            radius: 13
                            color: refreshMa.containsMouse && !root.scanning
                                ? Services.Colors.surfaceContainerHighest : "transparent"
                            opacity: root.scanning ? 0.65 : 1
                            Accessible.role: Accessible.Button
                            Accessible.name: root.scanning
                                ? "Scanning storage" : "Rescan storage"

                            Behavior on color {
                                ColorAnimation {
                                    duration: Services.Motion.effectsFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                }
                            }

                            Widgets.MaterialIconSymbol {
                                id: refreshIcon
                                anchors.centerIn: parent
                                content: "refresh"
                                iconSize: 16
                                customColor: refreshMa.containsMouse && !root.scanning
                                    ? Services.Colors.text : Services.Colors.textMuted
                            }

                            NumberAnimation {
                                target: refreshIcon
                                property: "rotation"
                                from: 0
                                to: 360
                                duration: 900
                                loops: Animation.Infinite
                                running: root.scanning
                            }

                            MouseArea {
                                id: refreshMa
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.scanning
                                cursorShape: enabled ? Qt.PointingHandCursor
                                                     : Qt.ArrowCursor
                                onClicked: Services.Storage.refresh(root.target)
                            }
                        }
                    }
                }

                // ── treemap canvas + empty/loading state ──
                Rectangle {
                    id: mapBox
                    width: cardCol.width
                    height: root.mapH
                    radius: 14
                    color: Services.Colors.background
                    border.color: root.hairline
                    border.width: 1
                    clip: true

                    SettingsStorageTreemap {
                        id: treemap
                        anchors.fill: parent
                        anchors.margins: 5
                        node: root.displayNode
                        palette: root.palette
                        onDrillRequested: (child) => root.openFolder(child)
                    }

                    Column {
                        anchors.centerIn: parent
                        width: Math.max(80, parent.width - 48)
                        spacing: 4
                        visible: root.displayNode === null || treemap.boxes.length === 0

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            font.family: Services.Fonts.family
                            text: {
                                if (root.scanError !== "" && !root.scanning
                                    && !root.sourceRoot)
                                    return "Couldn't scan " + root.targetLabel
                                if (root.scanning && !root.sourceRoot)
                                    return "Measuring " + root.targetLabel + " folders…"
                                return "No items to map here"
                            }
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            font.family: Services.Fonts.family
                            text: {
                                if (root.scanError !== "" && !root.scanning
                                    && !root.sourceRoot)
                                    return root.scanError
                                if (root.scanning && !root.sourceRoot)
                                    return "Top-level folders appear as they finish — a full first scan can take a minute."
                                if (root.scanError !== "" && !root.scanning)
                                    return root.scanError
                                return "Nothing measurable under this folder."
                            }
                            font.pixelSize: 10
                            color: Services.Colors.textMuted
                            wrapMode: Text.Wrap
                            visible: text !== ""
                        }
                    }
                }

                // ── breadcrumbs (left) + snapshot age (right) ──
                Item {
                    width: cardCol.width
                    height: 18

                    Item {
                        anchors.left: parent.left
                        anchors.right: updatedText.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        height: 18
                        clip: true

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Repeater {
                                model: root.crumbModel

                                delegate: Row {
                                    id: crumb
                                    required property var modelData
                                    spacing: 2

                                    Text {
                                        font.family: Services.Fonts.family
                                        visible: crumb.modelData.index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "›"
                                        font.pixelSize: 11
                                        color: Services.Colors.textMuted
                                        opacity: 0.7
                                    }
                                    Text {
                                        font.family: Services.Fonts.family
                                        id: crumbLabel
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, 96)
                                        text: crumb.modelData.label
                                        font.pixelSize: 10
                                        font.bold: crumb.modelData.last
                                        color: crumbMa.containsMouse
                                            ? Services.Colors.text
                                            : (crumb.modelData.last
                                                ? Services.Colors.text
                                                : Services.Colors.textMuted)
                                        elide: Text.ElideRight

                                        MouseArea {
                                            id: crumbMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !crumb.modelData.last
                                            cursorShape: enabled ? Qt.PointingHandCursor
                                                                 : Qt.ArrowCursor
                                            onClicked: root.openCrumb(crumb.modelData.index)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        id: updatedText
                        font.family: Services.Fonts.family
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.updatedText
                        font.pixelSize: 10
                        color: Services.Colors.textMuted
                    }
                }

                // ── hover / hint line ──
                Text {
                    font.family: Services.Fonts.family
                    width: cardCol.width
                    height: 16
                    text: root.detailText
                    font.pixelSize: 10
                    color: treemap.hoveredBox ? Services.Colors.text
                                              : Services.Colors.textMuted
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }

                // ── progress / error strip (only while scanning or failed) ──
                Item {
                    width: cardCol.width
                    height: 24
                    visible: root.scanning || root.scanError !== ""

                    Text {
                        id: scanLabel
                        font.family: Services.Fonts.family
                        anchors.left: parent.left
                        anchors.right: scanMeta.left
                        anchors.rightMargin: 8
                        anchors.top: parent.top
                        text: root.scanningText
                        font.pixelSize: 10
                        color: root.scanError !== "" && !root.scanning
                            ? Services.Colors.critical : Services.Colors.textMuted
                        elide: Text.ElideRight
                    }
                    Text {
                        id: scanMeta
                        font.family: Services.Fonts.family
                        anchors.right: parent.right
                        anchors.top: parent.top
                        visible: root.scanning && root.scanMeasured > 0
                        text: Services.Storage.formatBytes(root.scanMeasured) + " measured"
                        font.pixelSize: 10
                        color: Services.Colors.textMuted
                    }
                    Rectangle {
                        visible: root.scanning
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 3
                        radius: 1.5
                        color: Services.Colors.surfaceContainerHighest

                        Rectangle {
                            width: root.scanTotal > 0
                                ? parent.width * Math.min(1, root.scanDone / root.scanTotal)
                                : 0
                            height: parent.height
                            radius: 1.5
                            color: Services.Colors.accent

                            Behavior on width {
                                NumberAnimation {
                                    duration: Services.Motion.effects
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
