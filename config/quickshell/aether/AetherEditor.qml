import QtQuick
import "../services" as Services
import "../widgets" as Widgets

// Aether's EDITOR tab: one wallpaper blown up, its palette underneath as a
// table of named slots, and the semantic roles aether derives from it.
//
// Recreated from the aether app's own editor screen:
//
//   aether app                        this file
//   -------------------------------   -------------------------------
//   wallpaper preview + overlay       AetherEditor: the big image, with
//                                     the file name, resolution and path
//                                     in the corner and the action row
//                                     (view / edit / wallpaper / refresh /
//                                     Extract) on the right
//   Palette table (16 slots)          the 8 named columns, base row on top
//                                     and bright row underneath, each cell
//                                     carrying its hex and its contrast
//                                     grade
//   Semantic colors                   BACKGROUND / FOREGROUND / ACCENT /
//                                     UI, straight out of aether's own
//                                     palette->role mapping
//
// The palette it shows is `Services.Aether.palette` — the SAME array the
// sliders edit — so the editor and the picker can never disagree about
// what colour a theme will be made of.
Item {
    id: root

    readonly property var aether: Services.Aether

    // ------------------------------------------------------------------
    // contrast grading (WCAG 2.1), the same numbers aether prints
    // ------------------------------------------------------------------
    function _channel(c) {
        const v = c / 255
        return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
    }

    function _luminance(hex) {
        const s = String(hex || "").replace("#", "")
        if (s.length < 6) return 0
        const r = parseInt(s.substr(0, 2), 16)
        const g = parseInt(s.substr(2, 2), 16)
        const b = parseInt(s.substr(4, 2), 16)
        return 0.2126 * _channel(r) + 0.7152 * _channel(g) + 0.0722 * _channel(b)
    }

    function contrastRatio(a, b) {
        const l1 = _luminance(a), l2 = _luminance(b)
        const hi = Math.max(l1, l2), lo = Math.min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    // "AAA" / "AA" / "AA Large" / "" — the badge on every swatch
    function grade(hex, bg) {
        const r = contrastRatio(hex, bg)
        if (r >= 7) return "AAA"
        if (r >= 4.5) return "AA"
        if (r >= 3) return "AA Large"
        return ""
    }

    // the background every contrast is measured against
    readonly property string themeBg: {
        const p = aether.palette
        return (p && p.length === 16) ? p[0] : "#000000"
    }

    // the 16 slots in aether's own order: base row 0-7, bright row 8-15
    readonly property var slots: [
        { key: "bg",       label: "BG",       sub: "B",     slot: 0, bright: 8 },
        { key: "red",      label: "Red",      sub: "R",     slot: 1, bright: 9 },
        { key: "green",    label: "Green",    sub: "G",     slot: 2, bright: 10 },
        { key: "yellow",   label: "Yellow",   sub: "Y",     slot: 3, bright: 11 },
        { key: "blue",     label: "Blue",     sub: "B",     slot: 11, bright: 12 },
        { key: "magenta",  label: "Magenta",  sub: "M",     slot: 5, bright: 13 },
        { key: "cyan",     label: "Cyan",     sub: "C",     slot: 6, bright: 14 },
        { key: "fg",       label: "FG",       sub: "F",     slot: 7, bright: 15 }
    ]

    function colorAt(i) {
        const p = aether.palette
        return (p && p.length === 16) ? p[i] : "#000000"
    }

    // ------------------------------------------------------------------
    // semantic roles, out of aether's own palette->role mapping
    // ------------------------------------------------------------------
    readonly property var v: aether.semanticVars || ({})

    function role(key, fallback) {
        const val = v[key]
        return val ? val : (fallback || "#000000")
    }

    readonly property var bgRoles: ([
        { label: "Darker", key: "darker_bg" },
        { label: "Dark",   key: "dark_bg" },
        { label: "Base",   key: "bg" },
        { label: "Lighter", key: "lighter_bg" }
    ])
    readonly property var fgRoles: ([
        { label: "Muted", key: "muted" },
        { label: "Dark",  key: "dark_fg" },
        { label: "Base",  key: "fg" },
        { label: "Light", key: "light_fg" },
        { label: "Bright", key: "bright_fg" }
    ])
    readonly property var accentRoles: ([
        { label: "Accent", key: "accent" },
        { label: "Orange", key: "orange" },
        { label: "Brown",  key: "brown" }
    ])
    readonly property var uiRoles: ([
        { label: "Cursor",  key: "cursor" },
        { label: "Selection", key: "selection" },
        { label: "Sel. bg", key: "selection_background" },
        { label: "Sel. fg", key: "selection_foreground" }
    ])

    // ==================================================================
    // the wallpaper, blown up
    // ==================================================================
    Rectangle {
        id: previewBox
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(280, Math.round(parent.height * 0.42))
        color: Services.Colors.scrim
        radius: 20
        clip: true

        Image {
            id: preview
            anchors.fill: parent
            source: root.aether.editorImage
            asynchronous: true
            cache: true
            // "fill" crops the picture to the box (what aether's editor
            // shows); "fit" shows the whole thing, letterboxed.
            fillMode: root.aether.editorFit === "fit"
                ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            sourceSize.width: 1600
            // a soft vignette so the overlay text stays readable over any
            // wallpaper, bright or dark
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.55; color: "transparent" }
                    GradientStop { position: 1.0; color: "#66000000" }
                }
            }
        }

        // no wallpaper yet
        Column {
            anchors.centerIn: parent
            spacing: 6
            visible: root.aether.editorImage === ""
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "no wallpaper selected"
                color: Services.Colors.textMuted
                font.family: Services.Fonts.family
                font.pixelSize: 14
            }
        }

        // --- the overlay: name, resolution, where it lives -------------
        Item {
            id: overlay
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 12
            width: parent.width - actionRow.width - 32
            height: 42
            visible: root.aether.editorImage !== ""

            Column {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                spacing: 2
                Text {
                    text: root.aether.editorTitle
                    color: "#ffffff"
                    font.family: Services.Fonts.family
                    font.pixelSize: 14
                    font.bold: true
                    elide: Text.ElideMiddle
                    width: overlay.width
                }
                Text {
                    text: (root.aether.editorResolution !== ""
                           ? root.aether.editorResolution + "  ·  "
                           : "") + root.aether.editorLocation
                    color: "#b0b0b0"
                    font.family: Services.Fonts.family
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                    width: overlay.width
                }
            }
        }

        // --- the action row, bottom right ------------------------------
        Row {
            id: actionRow
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            spacing: 6
            visible: root.aether.editorImage !== ""

            // small square icon buttons
            Repeater {
                model: [
                    { glyph: "aspect_ratio", tip: "fit / fill" },
                    { glyph: "open_in_new", tip: "open externally" },
                    { glyph: "wallpaper", tip: "set as wallpaper" },
                    { glyph: "refresh", tip: "re-extract" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: 34
                    height: 34
                    radius: 17
                    color: Qt.rgba(Services.Colors.scrim.r, Services.Colors.scrim.g, Services.Colors.scrim.b, 0.55)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)
                    scale: edMa.pressed ? 0.9 : 1

                    Behavior on scale {
                        SpringAnimation {
                            spring: Services.Motion.popSpring
                            damping: Services.Motion.popDamping
                        }
                    }

                    Widgets.MaterialIconSymbol {
                        anchors.centerIn: parent
                        content: modelData.glyph
                        iconSize: 17
                        customColor: "#e8e8e8"
                    }
                    MouseArea {
                        id: edMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const it = root.aether.editorItem
                            if (!it) return
                            if (modelData.tip === "fit / fill")
                                root.aether.editorSetFit("fill")
                            else if (modelData.tip === "open externally")
                                root.aether.openExternally(it)
                            else if (modelData.tip === "set as wallpaper")
                                root.aether.setWallpaper(it)
                            else if (modelData.tip === "re-extract")
                                root.aether.reextract()
                        }
                    }
                }
            }

            Rectangle {
                width: extractT.implicitWidth + 26
                height: 34
                radius: 17
                color: Services.Colors.accent
                border.width: 1
                border.color: Services.Colors.accent
                readonly property bool busy: root.aether.extracting
                opacity: busy ? 0.6 : 1
                scale: extractMa.pressed && !busy ? 0.94 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 6

                    Widgets.LoadingIndicator {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.aether.extracting
                        running: root.aether.extracting
                        size: 15
                        indicatorColor: Services.Colors.primaryText
                    }

                    Text {
                        id: extractT
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.aether.extracting ? "extracting ..." : "Extract"
                        color: Services.Colors.primaryText
                        font.family: Services.Fonts.family
                        font.pixelSize: 13
                        font.bold: true
                    }
                }
                MouseArea {
                    id: extractMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.aether.extracting
                        ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: if (!root.aether.extracting) root.aether.reextract()
                }
            }
        }
    }

    // ==================================================================
    // the palette table
    // ==================================================================
    Item {
        id: paletteHead
        anchors.top: previewBox.bottom
        anchors.topMargin: 16
        anchors.left: parent.left
        anchors.right: parent.right
        height: 22

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Palette"
                color: Services.Colors.text
                font.family: Services.Fonts.family
                font.pixelSize: 14
                font.bold: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "16 colors · " + root.aether.extractMode
                color: Services.Colors.textMuted
                font.family: Services.Fonts.family
                font.pixelSize: 12
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Repeater {
                model: [{ l: "Random" }, { l: "Shuffle" }]
                delegate: Rectangle {
                    required property var modelData
                    width: rndT.implicitWidth + 20
                    height: 26
                    radius: 6
                    color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                                   Services.Colors.text.b, 0.08)
                    border.width: 1
                    border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
                    Text {
                        id: rndT
                        anchors.centerIn: parent
                        text: modelData.l
                        color: Services.Colors.textMuted
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.l === "Random") root.aether.randomPalette()
                            else root.aether.shufflePalette()
                        }
                    }
                }
            }
        }
    }

    GridView {
        id: paletteGrid
        anchors.top: paletteHead.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.min(170, Math.max(110, parent.height * 0.23))
        clip: true
        model: root.slots
        flow: GridView.LeftToRight
        cellWidth: Math.floor(width / root.slots.length)
        cellHeight: Math.floor(height / 2)
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: col
            required property int index
            required property var modelData
            width: paletteGrid.cellWidth
            height: paletteGrid.cellHeight

            // the column's name
            Text {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.leftMargin: 4
                text: col.modelData.label
                color: Services.Colors.textMuted
                font.family: Services.Fonts.family
                font.pixelSize: 11
            }

            // two swatches: base on top, bright underneath. They are
            // explicit items rather than a Repeater, because both rows
            // anchor to the same top and would land on top of each other.
            Rectangle {
                id: baseSw
                anchors.top: col.top
                anchors.topMargin: 16
                anchors.left: col.left
                anchors.right: col.right
                anchors.margins: 2
                height: Math.floor((col.height - 16) / 2) - 2
                color: root.colorAt(col.modelData.slot)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 5
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    text: root.colorAt(col.modelData.slot).toUpperCase()
                    color: root.pickText(root.colorAt(col.modelData.slot))
                    font.family: Services.Fonts.family
                    font.pixelSize: 10
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.top: parent.top
                    anchors.topMargin: 3
                    text: root.grade(root.colorAt(col.modelData.slot), root.themeBg)
                    color: root.pickText(root.colorAt(col.modelData.slot))
                    font.family: Services.Fonts.family
                    font.pixelSize: 9
                    font.bold: true
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.12)
                }
            }

            Rectangle {
                anchors.top: baseSw.bottom
                anchors.left: col.left
                anchors.right: col.right
                anchors.margins: 2
                height: baseSw.height
                color: root.colorAt(col.modelData.bright)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 5
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    text: root.colorAt(col.modelData.bright).toUpperCase()
                    color: root.pickText(root.colorAt(col.modelData.bright))
                    font.family: Services.Fonts.family
                    font.pixelSize: 10
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.top: parent.top
                    anchors.topMargin: 3
                    text: root.grade(root.colorAt(col.modelData.bright), root.themeBg)
                    color: root.pickText(root.colorAt(col.modelData.bright))
                    font.family: Services.Fonts.family
                    font.pixelSize: 9
                    font.bold: true
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.12)
                }
            }
        }
    }

    // the hint line under the table, verbatim from aether's editor
    Text {
        anchors.top: paletteGrid.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        text: "Click to edit · Shift-click to select · Ctrl-click to copy · "
            + "Drag onto a template override · L lock · C copy"
        color: Services.Colors.textMuted
        font.family: Services.Fonts.family
        font.pixelSize: 11
    }

    // ==================================================================
    // semantic colors
    // ==================================================================
    Item {
        id: semanticHead
        anchors.top: paletteGrid.bottom
        anchors.topMargin: 30
        anchors.left: parent.left
        anchors.right: parent.right
        height: 22

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Semantic colors"
                color: Services.Colors.text
                font.family: Services.Fonts.family
                font.pixelSize: 14
                font.bold: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Derived automatically. Click a shade to pin it."
                color: Services.Colors.textMuted
                font.family: Services.Fonts.family
                font.pixelSize: 12
            }
        }
    }

    GridView {
        id: semanticGrid
        anchors.top: semanticHead.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        clip: true
        model: [
            { label: "BACKGROUND", roles: root.bgRoles },
            { label: "FOREGROUND", roles: root.fgRoles },
            { label: "ACCENT",     roles: root.accentRoles },
            { label: "UI",         roles: root.uiRoles }
        ]
        flow: GridView.LeftToRight
        cellWidth: Math.floor(width / 2)
        cellHeight: Math.floor(height / 2)

        delegate: Item {
            id: grp
            required property int index
            required property var modelData
            width: semanticGrid.cellWidth
            height: semanticGrid.cellHeight

            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g,
                               Services.Colors.text.b, 0.04)
                border.width: 1
                border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
            }

            Text {
                anchors.top: parent.top
                anchors.topMargin: 10
                anchors.left: parent.left
                anchors.leftMargin: 10
                text: grp.modelData.label
                color: Services.Colors.textMuted
                font.family: Services.Fonts.family
                font.pixelSize: 10
                font.bold: true
                font.letterSpacing: 1
            }

            Row {
                id: shades
                anchors.top: parent.top
                anchors.topMargin: 28
                anchors.left: parent.left
                anchors.leftMargin: 10
                spacing: 6

                Repeater {
                    model: grp.modelData.roles
                    delegate: Column {
                        required property var modelData
                        spacing: 3
                        Rectangle {
                            width: Math.max(36, (shades.width - shades.spacing * 4) / 5)
                            height: 26
                            radius: 3
                            color: root.role(modelData.key)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.15)
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                                text: root.role(modelData.key).toUpperCase()
                                color: root.pickText(root.role(modelData.key))
                                font.family: Services.Fonts.family
                                font.pixelSize: 8
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.label
                            color: Services.Colors.textMuted
                            font.family: Services.Fonts.family
                            font.pixelSize: 9
                        }
                    }
                }
            }
        }
    }

    // black or white text on a swatch, whichever reads
    function pickText(hex) {
        return contrastRatio(hex, "#ffffff") >= contrastRatio(hex, "#000000")
            ? "#ffffff" : "#101010"
    }
}
