import QtQuick
import QtQuick.Controls   // ToolTip attached property on hero + thumbs
import Quickshell
import Quickshell.Io
import "../services" as Services
import "../widgets" as Widgets

// Carousel control — the `carousel` row type (Appearance: Theme /
// Wallpaper). M3 Expressive gallery layout:
//   · left: the big preview — click it (or Apply) to commit the current
//     selection; the selection name rides it as a tonal chip
//   · right: name, applied-state line, the apply rules for this source,
//     an Apply pill, and prev/next steppers
//   · below: every entry as a thumbnail in a wrapped grid — the current
//     one carries the accent ring + check badge. Themes only SELECT on
//     thumb click (a full switch retints the system, ~0.7s — applying
//     stays deliberate); wallpapers apply instantly, like the pill
//     picker. Category chips appear for wallpapers whose theme folder
//     has subfolders.
Item {
    id: root

    property var e: null
    readonly property bool themes: e && e.source === "themes"
    readonly property var list: themes ? Services.Themes.visibleThemes
                                       : Services.Wallpapers.wallpapers
    readonly property int sel: {
        const raw = themes ? Services.Themes.selectedIndex : Services.Wallpapers.selectedIndex
        if (list.length === 0) return 0
        return Math.max(0, Math.min(list.length - 1, raw))
    }
    // bounds-guarded: when a scan() replaces the list, this binding can
    // re-evaluate with the new list while `sel` still holds the old clamp
    // (bindings refresh in dependency order, not atomically) — list[sel]
    // then reads undefined and QML warns on the QString assign
    readonly property string selName: (list.length > 0 && sel < list.length)
                                      ? list[sel] : ""
    // what the name line shows: themes by name, wallpapers by file name
    // (the full path stays on the hover tooltip)
    readonly property string displayName: {
        if (selName === "") return ""
        if (themes) return selName
        const i = selName.lastIndexOf("/")
        return i >= 0 ? selName.slice(i + 1) : selName
    }
    readonly property string appliedName: themes ? Services.Themes.currentTheme
                                                 : Services.Wallpapers.current
    readonly property bool isApplied: selName !== "" && selName === appliedName

    // card layout — SettingsWindow sizes rows as 64 + extraHeight; the
    // column height already includes the 50px label-block head, so the
    // row grows to fit the card exactly (loader anchors us both sides)
    height: col.implicitHeight
    readonly property real extraHeight: col.implicitHeight - 64

    readonly property int heroH: 196
    readonly property int thumbW: 124
    readonly property int thumbH: 70

    function step(delta) {
        // stepping only MOVES the selection — no theme work per hop:
        // a full switch runs ~0.7s of python/gsettings/foot retint and
        // stacking that on every hop felt slow.
        if (list.length < 2) return
        if (themes) Services.Themes.moveSelection(delta)
        else Services.Wallpapers.moveSelection(delta)
    }
    function applyCurrent() {
        if (list.length === 0) return
        if (themes) Services.Themes.apply(list[sel])
        else Services.Wallpapers.apply(list[sel])
    }
    function thumbClicked(i) {
        if (root.themes) {
            Services.Themes.selectedIndex = i     // preview only — Apply commits
        } else {
            Services.Wallpapers.selectedIndex = i
            Services.Wallpapers.apply(list[i])    // cheap — apply on the spot
        }
    }

    // the hero's own art — thrown out and settled back on every step,
    // source swapped while invisible (same M3 move the old strip used)
    property int heroDir: 1
    property int heroLastSel: -1
    onSelChanged: {
        if (heroLastSel < 0) { heroLastSel = sel; return }
        let d = sel - heroLastSel
        const n = Math.max(1, list.length)
        if (d > n / 2) d -= n
        else if (d < -n / 2) d += n
        heroDir = d >= 0 ? 1 : -1
        heroLastSel = sel
        heroSwap.restart()
    }

    // slot art: theme screenshot (or, for themes that have never been
    // shot, the theme's own wallpaper), palette stripes as the last
    // resort; wallpaper photo for the wallpaper row
    function artOf(name) {
        if (name === "") return ""
        if (!root.themes) return "file://" + name
        const shot = Services.Themes.previewOf[name]
        if (shot) return "file://" + shot
        const wall = Services.Themes.wallpaperOf[name]
        return wall ? "file://" + wall : ""
    }

    Column {
        id: col
        width: parent.width
        spacing: 12

        Item { width: 1; height: 50 }   // clears the row's label block

        Rectangle {
            width: col.width
            height: cardCol.implicitHeight + 28
            radius: 28
            color: Services.Colors.surfaceContainerHigh
            border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                  Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.35)
            border.width: 1

            Column {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 12

                // ——————— hero + side panel ———————
                Row {
                    width: parent.width
                    height: root.heroH
                    spacing: 14

                    Rectangle {
                        id: hero
                        width: parent.width * 0.56
                        height: parent.height
                        radius: 20
                        clip: true
                        color: Services.Colors.surfaceContainer
                        border.color: Services.Colors.accent
                        border.width: 2
                        property real dx: 0
                        property string shownName: root.selName
                        x: dx

                        // theme palette for the stripe fallback (ids
                        // resolve through scope; delegates read it as
                        // hero.themeData)
                        property var themeData: ({})

                        Image {
                            id: heroPic
                            anchors.fill: parent
                            source: root.artOf(hero.shownName)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 800
                            visible: status === Image.Ready
                            cache: true
                        }
                        FileView {
                            printErrors: false
                            path: root.themes && hero.shownName !== ""
                                ? Quickshell.env("HOME") + "/.config/themes/" + hero.shownName + "/quickshell/colors.json"
                                : ""
                            onLoaded: {
                                try { hero.themeData = JSON.parse(text()) } catch (e) {}
                            }
                        }
                        Row {
                            anchors.fill: parent
                            visible: root.themes && heroPic.status !== Image.Ready
                            Repeater {
                                model: ["primary", "secondary_container", "on_background", "background"]
                                Rectangle {
                                    width: hero.width / 4
                                    height: hero.height
                                    color: {
                                        const md3 = hero.themeData.md3
                                        return (md3 && md3[modelData]) || Services.Colors.surfaceContainer
                                    }
                                }
                            }
                        }

                        SequentialAnimation {
                            id: heroSwap
                            ParallelAnimation {
                                NumberAnimation {
                                    target: hero; property: "dx"
                                    to: -root.heroDir * 18
                                    duration: Services.Motion.short1
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedAccelerate
                                }
                                NumberAnimation {
                                    target: hero; property: "opacity"
                                    to: 0
                                    duration: Services.Motion.short1
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedAccelerate
                                }
                            }
                            ScriptAction { script: hero.shownName = root.selName }
                            PropertyAction {
                                target: hero; property: "dx"
                                value: root.heroDir * 18
                            }
                            ParallelAnimation {
                                SpringAnimation {
                                    target: hero; property: "dx"
                                    to: 0
                                    spring: Services.Motion.bounceSpring
                                    damping: Services.Motion.bounceDamping
                                }
                                NumberAnimation {
                                    target: hero; property: "opacity"
                                    to: 1
                                    duration: Services.Motion.effects
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Services.Motion.emphasizedDecelerate
                                }
                            }
                        }

                        // selection name chip riding the preview
                        Rectangle {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.margins: 10
                            height: 26
                            radius: 13
                            width: heroNameRow.implicitWidth + 20
                            color: Qt.rgba(Services.Colors.surfaceContainerHighest.r,
                                           Services.Colors.surfaceContainerHighest.g,
                                           Services.Colors.surfaceContainerHighest.b, 0.88)
                            visible: root.selName !== ""

                            Row {
                                id: heroNameRow
                                anchors.centerIn: parent
                                spacing: 6

                                Widgets.MaterialIconSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    content: root.isApplied ? "check_circle" : "image"
                                    iconSize: 15
                                    customColor: root.isApplied ? Services.Colors.accent
                                                                : Services.Colors.text
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.displayName
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: Services.Colors.text
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, hero.width - 90)
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.applyCurrent()
                        }
                        ToolTip.visible: heroHover.containsMouse && root.selName !== ""
                        ToolTip.delay: 400
                        ToolTip.text: "Apply " + root.selName
                        HoverHandler { id: heroHover }
                    }

                    // ——————— side panel: name · state · rules · actions ———————
                    Column {
                        width: parent.width - parent.children[0].width - parent.spacing
                        height: parent.height
                        spacing: 10

                        Text {
                            width: parent.width
                            font.family: Services.Fonts.family
                            text: root.displayName
                            font.pixelSize: 19
                            font.bold: true
                            color: Services.Colors.text
                            elide: Text.ElideRight
                        }

                        Row {
                            spacing: 6

                            Widgets.MaterialIconSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                content: root.isApplied ? "check_circle" : "radio_button_unchecked"
                                iconSize: 16
                                customColor: root.isApplied ? Services.Colors.accent
                                                            : Services.Colors.textMuted
                            }

                            Text {
                                font.family: Services.Fonts.family
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.selName === ""
                                    ? "Nothing available"
                                    : root.isApplied
                                      ? (root.themes ? "Active theme" : "Active wallpaper")
                                      : "Previewing — not applied"
                                font.pixelSize: 12
                                font.bold: root.isApplied
                                color: root.isApplied ? Services.Colors.accent
                                                      : Services.Colors.textMuted
                            }
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            font.family: Services.Fonts.family
                            text: root.themes
                                ? "Click a thumbnail to preview it, then Apply to switch — a full switch retints the whole system."
                                : "Click any thumbnail to apply it instantly, or step through with the arrows."
                            font.pixelSize: 11
                            color: Services.Colors.textMuted
                        }

                        Item { width: 1; height: 2 }

                        Row {
                            spacing: 8

                            // Apply pill — accent when there's something to
                            // commit, tonal and inert once it's live
                            Rectangle {
                                height: 36
                                radius: 18
                                width: applyRow.implicitWidth + 28
                                color: root.isApplied
                                    ? Services.Colors.surfaceContainerHighest
                                    : Services.Colors.accent
                                opacity: root.selName === "" ? 0.5 : 1
                                scale: applyMa.pressed && !root.isApplied ? 0.95 : 1

                                Behavior on scale {
                                    SpringAnimation {
                                        spring: Services.Motion.popSpring
                                        damping: Services.Motion.popDamping
                                    }
                                }
                                Behavior on color {
                                    ColorAnimation {
                                        duration: Services.Motion.effectsFast
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Services.Motion.standardCurve
                                    }
                                }

                                Row {
                                    id: applyRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    Widgets.MaterialIconSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        content: "check"
                                        iconSize: 17
                                        customColor: root.isApplied
                                            ? Services.Colors.textMuted
                                            : Services.Colors.primaryText
                                    }

                                    Text {
                                        font.family: Services.Fonts.family
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.isApplied ? "Applied"
                                            : (root.themes ? "Apply theme" : "Apply wallpaper")
                                        font.pixelSize: 13
                                        font.bold: true
                                        color: root.isApplied
                                            ? Services.Colors.textMuted
                                            : Services.Colors.primaryText
                                    }
                                }

                                MouseArea {
                                    id: applyMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: root.isApplied || root.selName === ""
                                        ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: if (!root.isApplied) root.applyCurrent()
                                }
                            }

                            // prev / next steppers
                            Repeater {
                                model: [
                                    { icon: "chevron_left",  delta: -1 },
                                    { icon: "chevron_right", delta: 1 }
                                ]

                                delegate: Rectangle {
                                    required property var modelData
                                    width: 36
                                    height: 36
                                    radius: 18
                                    color: stepMa.containsMouse
                                        ? Services.Colors.surfaceContainerHighest
                                        : Services.Colors.surfaceContainer
                                    opacity: root.list.length > 1 ? 1 : 0.4
                                    scale: stepMa.pressed ? 0.92 : 1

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

                                    Widgets.MaterialIconSymbol {
                                        anchors.centerIn: parent
                                        content: modelData.icon
                                        iconSize: 20
                                        customColor: Services.Colors.text
                                    }

                                    MouseArea {
                                        id: stepMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.step(modelData.delta)
                                    }
                                }
                            }
                        }
                    }
                }

                // ——————— wallpaper category chips (only when the theme
                // folder actually has subfolders) ———————
                Row {
                    spacing: 6
                    visible: !root.themes && Services.Wallpapers.categories.length > 0

                    Repeater {
                        model: !root.themes ? ["all", ...Services.Wallpapers.categories] : []

                        delegate: Rectangle {
                            required property var modelData
                            height: 26
                            radius: 13
                            width: chipLabel.implicitWidth + 20
                            color: Services.Wallpapers.category === modelData
                                ? Services.Colors.accent : Services.Colors.surfaceContainer

                            Text {
                                id: chipLabel
                                font.family: Services.Fonts.family
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: 11
                                font.bold: Services.Wallpapers.category === modelData
                                color: Services.Wallpapers.category === modelData
                                    ? Services.Colors.primaryText : Services.Colors.textMuted
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Wallpapers.setCategory(modelData)
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(Services.Colors.outlineVariant.r,
                                  Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.25)
                }

                // ——————— thumbnail grid: every entry, wrapped ———————
                Flow {
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: root.list

                        delegate: Item {
                            id: thumb
                            required property int index
                            readonly property string name: (index >= 0 && index < root.list.length)
                                                          ? root.list[index] : ""
                            readonly property bool current: index === root.sel

                            width: root.thumbW
                            height: root.thumbH

                            Rectangle {
                                anchors.fill: parent
                                radius: 12
                                clip: true
                                color: Services.Colors.surfaceContainer
                                border.color: thumb.current ? Services.Colors.accent
                                                            : Qt.rgba(Services.Colors.outlineVariant.r,
                                                                      Services.Colors.outlineVariant.g,
                                                                      Services.Colors.outlineVariant.b, 0.35)
                                border.width: thumb.current ? 2 : 1

                                Image {
                                    anchors.fill: parent
                                    source: root.artOf(thumb.name)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize.width: 320
                                    visible: status === Image.Ready
                                    cache: true
                                }

                                // state layer: neighbours sit dimmed so the
                                // selection reads at a glance (thaws on hover)
                                Rectangle {
                                    anchors.fill: parent
                                    color: Services.Colors.background
                                    opacity: thumb.current ? 0
                                        : (thumbMa.containsMouse ? 0.15 : 0.38)
                                    Behavior on opacity {
                                        NumberAnimation {
                                            duration: Services.Motion.effectsFast
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Services.Motion.standardCurve
                                        }
                                    }
                                }

                                // applied check badge
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 6
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: Services.Colors.accent
                                    visible: thumb.name !== "" && thumb.name === root.appliedName

                                    Widgets.MaterialIconSymbol {
                                        anchors.centerIn: parent
                                        content: "check"
                                        iconSize: 13
                                        customColor: Services.Colors.primaryText
                                    }
                                }
                            }

                            MouseArea {
                                id: thumbMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.thumbClicked(index)
                            }
                            ToolTip.visible: thumbMa.containsMouse && thumb.name !== ""
                            ToolTip.delay: 400
                            ToolTip.text: thumb.name.split("/").pop().replace(/\.[^.]+$/, "")
                            HoverHandler { id: thumbHover }
                        }
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    visible: root.list.length === 0
                    text: root.themes ? "No themes found"
                                      : "No wallpapers for this theme"
                    font.pixelSize: 12
                    color: Services.Colors.textMuted
                }
            }
        }
    }
}
