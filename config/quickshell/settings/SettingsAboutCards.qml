import QtQuick
import Quickshell
import "../services" as Services
import "../widgets" as Widgets
import "../brand" as Brand

// About page — M3 Expressive layout, top to bottom:
//   · hero identity card (SELAH + live theme / wallpaper / update state)
//   · updates card (repo + package status with the three update actions,
//     wired to the same `qs ipc call updates …` transport the catalog
//     rows used — they were unreachable before, since this page replaces
//     the row list entirely)
//   · fastfetch details grouped by domain (System / Hardware / Display /
//     Network & battery) in a two-column card grid, sorted A→Z inside
//     each card
// theme/wallpaper selectors live in Appearance as their own cards
// (one home per selector).
Flickable {
    id: root

    property var ffRows: []
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: col.implicitHeight

    // bucket every fastfetch row by label prefix, then sort inside —
    // deterministic grouping is the "sorting" for free-form labels
    readonly property var groups: {
        const g = { system: [], hardware: [], display: [], network: [], other: [] }
        const rows = ffRows || []
        for (const e of rows) {
            const l = e.label
            if (/^(OS|Host|Kernel|Uptime|Packages|Locale)$/.test(l)) g.system.push(e)
            else if (/^(CPU|GPU|Memory|Swap|Disk)/.test(l)) g.hardware.push(e)
            else if (/^(Display|Window Manager|Theme|Icons|Font|Cursor|Terminal)/.test(l)) g.display.push(e)
            else if (/^(Local IP|Battery)/.test(l)) g.network.push(e)
            else g.other.push(e)
        }
        for (const k in g) g[k].sort((a, b) => a.label.localeCompare(b.label))
        return g
    }

    // one card per non-empty group, with its M3 title icon
    readonly property var cards: {
        const defs = [
            { title: "System",            key: "system",   icon: "computer" },
            { title: "Hardware",          key: "hardware", icon: "developer_board" },
            { title: "Display",           key: "display",  icon: "monitor" },
            { title: "Network & battery", key: "network",  icon: "wifi" },
            { title: "Other",             key: "other",    icon: "info" }
        ]
        return defs.filter(d => groups[d.key].length > 0)
    }

    // the two-column grid: consecutive cards pair up into rows
    readonly property var pairs: {
        const out = []
        for (let i = 0; i < cards.length; i += 2)
            out.push([cards[i], i + 1 < cards.length ? cards[i + 1] : null])
        return out
    }

    readonly property string wallpaperName: {
        const p = Services.Wallpapers.current || ""
        const i = p.lastIndexOf("/")
        return i >= 0 ? p.slice(i + 1) : p
    }

    Column {
        id: col
        width: root.width
        spacing: 12

        // ——————— hero identity card ———————
        Rectangle {
            width: col.width
            height: heroCol.implicitHeight + 36
            radius: 28
            color: Services.Colors.surfaceContainer
            border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                  Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.35)
            border.width: 1

            Column {
                id: heroCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 12

                Row {
                    spacing: 14

                    Rectangle {
                        width: 48
                        height: 48
                        radius: 24
                        color: Services.Colors.surfaceContainerHighest
                        anchors.verticalCenter: parent.verticalCenter

                        Brand.Mark {
                            anchors.centerIn: parent
                            markSize: 30
                            glow: 0.25
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            font.family: Services.Fonts.family
                            text: "SELAH"
                            font.pixelSize: 22
                            font.bold: true
                            font.letterSpacing: 2.5
                            color: Services.Colors.text
                        }

                        Text {
                            font.family: Services.Fonts.family
                            text: "Quickshell × Hyprland desktop"
                            font.pixelSize: 12
                            color: Services.Colors.textMuted
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(Services.Colors.outlineVariant.r,
                                  Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.35)
                }

                // live state lines: icon · label … value
                Repeater {
                    model: [
                        { icon: "palette",       label: "Theme",
                          value: Services.Themes.currentTheme },
                        { icon: "image",         label: "Wallpaper",
                          value: root.wallpaperName },
                        { icon: "system_update", label: "Updates",
                          value: Services.Updates.count > 0
                                 ? Services.Updates.count + " package"
                                   + (Services.Updates.count === 1 ? "" : "s")
                                   + " pending"
                                 : Services.Updates.repoStatusText }
                    ]

                    delegate: Row {
                        required property var modelData
                        width: parent.width
                        height: 22
                        spacing: 10

                        Widgets.MaterialIconSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            content: modelData.icon
                            iconSize: 17
                            customColor: Services.Colors.accent
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            font.pixelSize: 12
                            color: Services.Colors.textMuted
                            width: 92
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 129
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            text: modelData.value
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                        }
                    }
                }
            }
        }

        // ——————— updates card ———————
        Rectangle {
            width: col.width
            height: updCol.implicitHeight + 32
            radius: 20
            color: Services.Colors.surfaceContainerHigh
            border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                  Services.Colors.outlineVariant.g,
                                  Services.Colors.outlineVariant.b, 0.35)
            border.width: 1

            Column {
                id: updCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 10

                Row {
                    spacing: 8

                    Widgets.MaterialIconSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        content: "system_update"
                        iconSize: 18
                        customColor: Services.Colors.accent
                    }

                    Text {
                        font.family: Services.Fonts.family
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Updates"
                        font.pixelSize: 14
                        font.bold: true
                        color: Services.Colors.text
                    }
                }

                Repeater {
                    model: [
                        { label: "Desktop (selah)",
                          value: Services.Updates.repoStatusText },
                        { label: "System packages",
                          value: Services.Updates.count > 0
                                 ? Services.Updates.count + " pending"
                                 : "Up to date" }
                    ]

                    delegate: Row {
                        required property var modelData
                        width: parent.width
                        height: 20

                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            font.pixelSize: 12
                            color: Services.Colors.textMuted
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            text: modelData.value
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                        }
                    }
                }

                Row {
                    spacing: 8

                    Repeater {
                        model: [
                            { icon: "refresh",       label: "Check now",        call: "check" },
                            { icon: "download",      label: "Update desktop",   call: "apply" },
                            { icon: "system_update", label: "Update packages",  call: "upgrade" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            width: updRow.implicitWidth + 24
                            height: 32
                            radius: 16
                            color: updMa.containsMouse
                                ? Services.Colors.surfaceContainerHighest
                                : Services.Colors.surfaceContainer
                            scale: updMa.pressed ? 0.96 : 1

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

                            Row {
                                id: updRow
                                anchors.centerIn: parent
                                spacing: 6

                                Widgets.MaterialIconSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    content: modelData.icon
                                    iconSize: 16
                                    customColor: Services.Colors.accent
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: Services.Colors.accent
                                }
                            }

                            MouseArea {
                                id: updMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(
                                               ["qs", "ipc", "call", "updates", modelData.call])
                            }
                        }
                    }
                }
            }
        }

        // ——————— fastfetch group cards, two-column grid ———————
        Repeater {
            model: root.pairs

            delegate: Row {
                required property var modelData
                width: col.width
                spacing: 12

                Repeater {
                    model: modelData.filter(d => d !== null)

                    delegate: Rectangle {
                        required property var modelData
                        readonly property var rows: root.groups[modelData.key]

                        width: (col.width - 12) / 2
                        height: infoCol.implicitHeight + 28
                        radius: 20
                        color: Services.Colors.surfaceContainerHigh
                        border.color: Qt.rgba(Services.Colors.outlineVariant.r,
                                              Services.Colors.outlineVariant.g,
                                              Services.Colors.outlineVariant.b, 0.35)
                        border.width: 1

                        Column {
                            id: infoCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 0

                            Row {
                                spacing: 8

                                Widgets.MaterialIconSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    content: modelData.icon
                                    iconSize: 17
                                    customColor: Services.Colors.accent
                                }

                                Text {
                                    font.family: Services.Fonts.family
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.title
                                    font.pixelSize: 13
                                    font.bold: true
                                    color: Services.Colors.text
                                }
                            }

                            Item { width: 1; height: 8 }

                            Repeater {
                                model: rows

                                delegate: Column {
                                    required property var modelData
                                    required property int index
                                    width: infoCol.width

                                    Row {
                                        width: parent.width
                                        height: 26

                                        Text {
                                            font.family: Services.Fonts.family
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.label
                                            font.pixelSize: 12
                                            color: Services.Colors.textMuted
                                            width: Math.min(implicitWidth, parent.width * 0.42)
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            font.family: Services.Fonts.family
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - parent.children[0].width - 10
                                            horizontalAlignment: Text.AlignRight
                                            elide: Text.ElideRight
                                            text: modelData.value
                                            font.pixelSize: 12
                                            font.bold: true
                                            color: Services.Colors.text
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        visible: index < rows.length - 1
                                        color: Qt.rgba(Services.Colors.outlineVariant.r,
                                                      Services.Colors.outlineVariant.g,
                                                      Services.Colors.outlineVariant.b, 0.18)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
