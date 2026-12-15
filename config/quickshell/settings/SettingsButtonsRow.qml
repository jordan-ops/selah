import QtQuick
import Quickshell
import Quickshell.Io
import "../services" as Services
import "../widgets" as Widgets

// Horizontal button group — the `buttons` row type: every multi-choice
// setting drawn as one row of material-style chips (wraps when the set
// is wide, the row grows via extraHeight). Apply flavors, tried in
// order: option.command[] (shell out), entry.hyprKey (hyprctl eval),
// entry.settingsKey (settings.json). The same hyprKey / settingsKey /
// readCommand also live-reads the current value, so the chip that
// matches reality starts out highlighted (accel profile, focus mode,
// power profile, layout …). current starts as null: nothing is
// highlighted until a read lands, so a ""-valued option (accel
// "Default") never pre-selects itself.
Item {
    id: root

    property var e: null
    property var current: null

    readonly property real extraHeight: Math.max(0, flow.height - 64)

    width: 330
    height: flow.height

    function read() {
        if (!e) return
        if (e.hyprKey) {
            rd.command = ["hyprctl", "getoption", e.hyprKey]
            rd.running = true
        } else if (e.settingsKey) {
            current = Services.Settings.get(e.settingsKey, null)
        } else if (e.readCommand) {
            rd.command = e.readCommand
            rd.running = true
        }
    }

    function apply(opt) {
        if (!e) return
        if (opt.command) {
            act.command = opt.command
            act.running = true
            return
        }
        if (e.hyprKey) {
            // Apply/Revert baseline: what getoption last reported (a
            // null current means no read landed — nothing to revert to)
            if (root.current !== null && root.current !== undefined)
                Services.SettingsApp.hyprChanged(e.hyprKey, root.current, opt.value)
            current = opt.value   // optimistic; the re-read settles it
            wr.command = ["hyprctl", "eval",
                Services.SettingsCatalog.hyprEval(e.hyprKey,
                    Services.SettingsCatalog.hyprLuaValue(opt.value))]
            wr.running = true
            rdDelay.restart()
        } else if (e.settingsKey) {
            Services.Settings.set(e.settingsKey, opt.value)
            current = opt.value
        }
    }

    // per-row reset affordance in the window's row delegate — pick the
    // catalog default's option and run the same apply path it would
    function resetToDefault() {
        if (!root.e || root.e.default === undefined) return
        const opts = root.e.options || []
        for (let i = 0; i < opts.length; i++)
            if (String(opts[i].value) === String(root.e.default)) {
                root.apply(opts[i])
                return
            }
    }

    Component.onCompleted: read()

    // Revert evaled baselines back — re-read so the highlighted chip
    // matches what hyprland now holds
    Connections {
        target: Services.SettingsApp
        function onRevertDone() { if (!rd.running) root.read() }
    }

    Process {
        id: wr
        // eval failure (nonzero exit) — same honest toast as the switch
        onExited: (exitCode) => {
            if (exitCode !== 0)
                SettingsToast.push("«" + (root.e && root.e.label ? root.e.label
                                           : "Setting")
                                   + "» — hyprctl eval failed", true)
        }
    }
    Process {
        id: act
        onExited: root.read()
    }
    Process {
        id: rd
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.e && root.e.hyprKey) {
                    const v = Services.SettingsCatalog.hyprParse(text)
                    root.current = v === null || v === undefined ? null : v
                } else {
                    const t = text.trim()
                    root.current = t === "" ? null : t
                }
            }
        }
    }
    Timer { id: rdDelay; interval: 150; onTriggered: root.read() }

    Flow {
        id: flow
        anchors.right: parent.right
        width: root.width
        spacing: 6

        Repeater {
            model: root.e ? (root.e.options || []) : []

            delegate: Rectangle {
                readonly property bool selected:
                    root.current !== null
                    && String(modelData.value) === String(root.current)
                height: 28
                radius: selected ? 14 : (chipMouse.pressed ? 6 : 10)
                // selected chip grows a check slot (filter-chip style,
                // the M3ButtonGroup companion animation)
                width: btnLabel.width + (selected ? 44 : 26)
                scale: chipMouse.pressed ? 0.95 : 1

                Behavior on width {
                    NumberAnimation {
                        duration: Services.Motion.effectsFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.standardCurve
                    }
                }
                color: selected ? Services.Colors.accent
                    : (chipMouse.containsMouse ? Services.Colors.surfaceContainerHighest
                                               : Services.Colors.surface)
                Accessible.role: Accessible.Button
                Accessible.name: (root.e && root.e.label ? root.e.label : "Option")
                    + ": " + modelData.label

                Behavior on radius {
                    NumberAnimation {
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
                Behavior on color {
                    ColorAnimation {
                        duration: Services.Motion.effectsFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedDecelerate
                    }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 4

                    Widgets.MaterialIconSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: selected
                        content: "check"
                        iconSize: 14
                        fill: selected ? 1 : 0
                        customColor: Services.Colors.primaryText

                        Behavior on fill {
                            NumberAnimation {
                                duration: Services.Motion.effects
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.standardCurve
                            }
                        }
                    }

                    Text {
                        font.family: Services.Fonts.family
                        id: btnLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        font.pixelSize: 12
                        font.bold: selected
                        color: parent.parent.selected ? Services.Colors.primaryText : Services.Colors.textMuted

                        Behavior on color {
                            ColorAnimation {
                                duration: Services.Motion.effectsFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Services.Motion.emphasizedDecelerate
                            }
                        }
                    }
                }

                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.apply(modelData)
                }
            }
        }
    }
}
