import QtQuick
import "../services" as Services

// Presentational treemap for one directory node: squarified layout of its
// direct children (folders + synthetic "files"/"Other" remainders). The
// card owns navigation (node/breadcrumb); this file only lays out, paints,
// reports hover and asks to drill into a folder. Layout is recomputed only
// when the node or the canvas size changes.
Item {
    id: root

    property var node: null
    property var palette: [
        "#7aa2f7", "#f7768e", "#9ece6a", "#e0af68", "#bb9af7",
        "#7dcfff", "#ff9e64", "#73daca", "#b4a7e7", "#c0caf5"
    ]
    property color mutedColor: Services.Colors.surfaceContainerHighest
    property color mutedInk: Services.Colors.text

    property var boxes: []
    property int hoveredIndex: -1
    readonly property var hoveredBox:
        (root.hoveredIndex >= 0 && root.hoveredIndex < root.boxes.length)
        ? root.boxes[root.hoveredIndex] : null

    signal drillRequested(var child)

    clip: true

    onNodeChanged: root.rebuild()
    onWidthChanged: root.rebuild()
    onHeightChanged: root.rebuild()
    onPaletteChanged: root.rebuild()
    onMutedColorChanged: root.rebuild()

    function inkFor(c) {
        const lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        return lum > 0.52 ? "#14141b" : "#f4f4f0"
    }

    function rebuild() {
        root.hoveredIndex = -1
        root.boxes = root.buildBoxes(root.node, root.width, root.height)
    }

    // Squarified treemap (Bruls, Huizing & van Wijk): grow a row while its
    // worst aspect ratio improves, place it along the shorter side of the
    // remaining rectangle, repeat. Areas are proportional to bytes.
    function buildBoxes(node, W, H) {
        if (!node || !node.children || W <= 0 || H <= 0) return []
        const items = []
        for (let i = 0; i < node.children.length; i++) {
            const c = node.children[i]
            const sz = Number(c && c.size) || 0
            if (sz > 0) items.push({ item: c, size: sz })
        }
        if (items.length === 0) return []
        items.sort((a, b) => b.size - a.size)
        let total = 0
        for (let i = 0; i < items.length; i++) total += items[i].size
        if (total <= 0) return []

        const entries = items.map((it, idx) => ({
            item: it.item,
            idx: idx,
            area: it.size / total * W * H
        }))

        const out = []
        const palette = root.palette && root.palette.length > 0
            ? root.palette : ["#7aa2f7"]

        function makeBox(entry, x, y, w, h) {
            const c = entry.item
            const synth = !c.dir || !!c.synthetic
            const color = synth
                ? root.mutedColor
                : palette[entry.idx % palette.length]
            return {
                item: c,
                x: x, y: y, w: Math.max(0, w), h: Math.max(0, h),
                synth: synth,
                clickable: !!c.dir && !c.synthetic
                    && Array.isArray(c.children) && c.children.length > 0,
                color: color,
                ink: synth ? root.mutedInk : root.inkFor(color)
            }
        }

        function worst(row, side) {
            let sum = 0, max = 0, min = Infinity
            for (let k = 0; k < row.length; k++) {
                const a = row[k].area
                sum += a
                if (a > max) max = a
                if (a < min) min = a
            }
            if (sum <= 0 || side <= 0) return Infinity
            return Math.max((side * side * max) / (sum * sum),
                            (sum * sum) / (side * side * min))
        }

        function place(row, r) {
            let sum = 0
            for (let k = 0; k < row.length; k++) sum += row[k].area
            if (r.w >= r.h) {
                const sw = Math.min(r.w, sum / r.h)
                let y = r.y
                for (let k = 0; k < row.length; k++) {
                    const h = k === row.length - 1
                        ? Math.max(0, r.y + r.h - y)
                        : (sw > 0 ? row[k].area / sw : 0)
                    out.push(makeBox(row[k], r.x, y, sw, h))
                    y += h
                }
                return { x: r.x + sw, y: r.y, w: Math.max(0, r.w - sw), h: r.h }
            }
            const sh = Math.min(r.h, sum / r.w)
            let x = r.x
            for (let k = 0; k < row.length; k++) {
                const w = k === row.length - 1
                    ? Math.max(0, r.x + r.w - x)
                    : (sh > 0 ? row[k].area / sh : 0)
                out.push(makeBox(row[k], x, r.y, w, sh))
                x += w
            }
            return { x: r.x, y: r.y + sh, w: r.w, h: Math.max(0, r.h - sh) }
        }

        let rect = { x: 0, y: 0, w: W, h: H }
        let i = 0
        while (i < entries.length && rect.w > 0.01 && rect.h > 0.01) {
            const side = Math.min(rect.w, rect.h)
            let row = [entries[i]]
            let j = i + 1
            while (j < entries.length) {
                const next = row.concat([entries[j]])
                if (worst(next, side) <= worst(row, side)) {
                    row = next
                    j++
                } else {
                    break
                }
            }
            rect = place(row, rect)
            i = j
        }
        return out
    }

    Repeater {
        model: root.boxes

        delegate: Item {
            id: tile
            required property var modelData
            required property int index

            x: modelData.x + 1
            y: modelData.y + 1
            width: Math.max(0, modelData.w - 2)
            height: Math.max(0, modelData.h - 2)
            visible: width > 0.5 && height > 0.5
            z: root.hoveredIndex === index ? 2 : 0

            Rectangle {
                anchors.fill: parent
                radius: Math.min(6, Math.min(tile.width, tile.height) / 4)
                color: hoverMa.containsMouse
                    ? Qt.lighter(tile.modelData.color, 1.10)
                    : tile.modelData.color
                border.width: root.hoveredIndex === tile.index ? 2 : 0
                border.color: Qt.rgba(Services.Colors.text.r,
                                       Services.Colors.text.g,
                                       Services.Colors.text.b, 0.85)

                Behavior on color {
                    ColorAnimation {
                        duration: Services.Motion.effectsFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    spacing: 1
                    visible: tile.width >= 46 && tile.height >= 20

                    Text {
                        font.family: Services.Fonts.family
                        width: parent.width
                        text: tile.modelData.item.name === "files"
                            ? "files" : String(tile.modelData.item.name || "")
                        font.pixelSize: 10
                        font.bold: true
                        color: tile.modelData.ink
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    Text {
                        font.family: Services.Fonts.family
                        width: parent.width
                        visible: tile.height >= 36
                        text: Services.Storage.formatBytes(tile.modelData.item.size)
                        font.pixelSize: 9
                        color: tile.modelData.ink
                        opacity: 0.78
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }

            MouseArea {
                id: hoverMa
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: tile.modelData.clickable
                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                onEntered: root.hoveredIndex = tile.index
                onExited: if (root.hoveredIndex === tile.index) root.hoveredIndex = -1
                onClicked: {
                    if (tile.modelData.clickable)
                        root.drillRequested(tile.modelData.item)
                }
            }
        }
    }
}
