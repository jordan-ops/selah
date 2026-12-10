// The control center panel — same idea as Waybar's modules-left /
// modules-right split: two Columns side by side with a thin Rectangle
// standing in for the "|".

import "../modules"
import "../services" as Services
import "../settings"
import "../widgets" as Widgets
import QtQuick
import Quickshell
import Quickshell.Networking
import Quickshell.Services.Notifications
import Quickshell.Widgets

// Visual language matches the settings window and the bar revamp: solid
// accent = ON (same as a selected choice chip), surface = idle, springs
// on every interactive press, BatteryRing as the hero status glyph so the
// bar and this panel never disagree about what the battery looks like.
Rectangle {
    // NOTE: Bar.qml's modes table ("controlcenter" size entry) needs to
    // match this — 760 / 500 (440 grew from 380 when the toggles went
    // 2 rows to 3; 500 grew from 440 when the content went readable-size
    // — the old 440 couldn't even hold the left column: header + status +
    // 3x3 grid + 2 sliders = 402 of 408 inner px, so the weather card
    // hung off the bottom edge). The advanced side popup deliberately
    // keeps ITS 380: it sizes from ControlCenterAdvanced's own card,
    // not from the pill.
    // 760 (was 600) is what gives the notification column room: the left
    // column is a fixed 340, so the notif column went 212 → 372 — the old
    // strip was too narrow to read a notification body in.
    // Right-clicking Audio/Network/Bluetooth opens the advanced window
    // directly — one click to the real controls instead of two.

    id: root

    // Vitals (CPU/RAM labels + sparkline) is demand-gated: this panel is
    // the control center's only always-instantiated reader (Bar folds it
    // behind an opacity gate, so it exists from startup), so it holds the
    // 2 s /proc probe only while it's actually on screen.
    onVisibleChanged: visible ? Services.Vitals.retain() : Services.Vitals.release()
    Component.onCompleted: if (visible) Services.Vitals.retain()

    // Mirror Services.Notifications.history into grpModel as ONE ROW PER
    // APP (a group's slot follows its newest member, so a fresh message
    // bumps that group to the top). The service reassigns the whole array
    // on arrival, which a ListView reads as a model RESET — delegates get
    // destroyed and recreated at their final positions, so add/displaced/
    // remove transitions never run (verified against a recording: cards
    // popped in with no drop). Row inserts/removes/moves fire the real
    // signals and the bounce plays. Rows hold no notifications: each
    // delegate reads notifsFor(name) in a binding, so any history change
    // refreshes a group's contents without disturbing its row slot.
    function syncHistory() {
        const keys = Services.Notifications.groupNames();
        // groups that lost every member (dismissed / Clear all):
        // remove transition fades each out in place
        for (let i = grpModel.count - 1; i >= 0; i--) if (keys.indexOf(grpModel.get(i).name) === -1) {
            grpModel.remove(i);
        }
        // align from the top: a new group inserts as row i (add
        // transition drops it in with the bounce spring), an existing
        // group whose newest member jumped the queue slides into place
        // (displaced spring), rows below displace-spring
        for (let i = 0; i < keys.length; i++) {
            let j = -1;
            for (let k = i; k < grpModel.count; k++) if (grpModel.get(k).name === keys[i]) {
                j = k;
                break;
            }
            if (j === i)
                continue;

            if (j === -1)
                grpModel.insert(i, {
                "name": keys[i],
                "expanded": true
            });
            else
                grpModel.move(j, i, 1);
        }
        while (grpModel.count > keys.length)grpModel.remove(grpModel.count - 1)
    }

    width: 760
    height: 500
    radius: 20  // Nebula: panel card = extraLarge
    // panel (alpha'd) over the pill's own panel fill: two layers, so the
    // control center reads slightly more opaque than the bare bar at
    // transparency > 0 — never a fully solid slab either way. At 0 both
    // are plain `background`, pixel-identical to before.
    color: Services.Colors.panel

    // If the whole panel closes (Bar.qml's animate-then-hide), close the
    // advanced side window too — otherwise it'd still be "open"
    // underneath next time the panel reappears.
    Connections {
        function onOpenChanged() {
            if (!Services.ControlCenter.open)
                Services.ControlCenter.closeAdvanced();

        }

        target: Services.ControlCenter
    }

    Row {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 16

        // ---------------- LEFT: header + status + toggles + sliders ----------------
        Column {
            id: leftColumn

            width: 340
            height: parent.height
            spacing: 12

            // Header — title left, settings gear right. The gear jumps
            // straight into the settings app (super+; does the same).
            Row {
                id: ccHeader

                width: parent.width
                height: 30
                spacing: 8

                Text {
                    id: ccTitle

                    font.family: Services.Fonts.family
                    text: "Control center"
                    color: Services.Colors.text
                    font.pixelSize: 17
                    font.bold: true
                    height: 30
                    verticalAlignment: Text.AlignVCenter
                }

                Item {
                    width: Math.max(4, parent.width - ccTitle.width - ccGearWrap.width - parent.spacing * 2)
                    height: 1
                }

                Rectangle {
                    id: ccGearWrap
                    width: 28
                    height: 28
                    radius: 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: ccGearMa.containsMouse ? Services.Colors.surfaceContainerHighest : "transparent"
                    Behavior on color {
                        ColorAnimation {
                            duration: Services.Motion.effectsFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.standardCurve
                        }
                    }

                    Widgets.MaterialIconSymbol {
                        id: ccGear
                        anchors.centerIn: parent
                        content: "settings"
                        iconSize: 18
                        customColor: ccGearMa.containsMouse ? Services.Colors.text : Services.Colors.textMuted
                    }

                    MouseArea {
                        id: ccGearMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.SettingsApp.toggle()
                    }
                }

            }

            // Hero status strip — the same BatteryRing the bar shows, plus
            // percent + charge state, network (click = advanced network),
            // and power. Replaces the old tiny BatteryIcon/Network pill.
            Rectangle {
                id: statusGroupCC

                width: parent.width
                height: 52
                radius: 16  // Nebula: inner strip card
                color: Services.Colors.surface

                BatteryRing {
                    id: ccRing

                    clickOpensCC: false
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    id: battCol

                    // no battery on this machine: ring collapses to the
                    // network glyph and this column vanishes — the divider
                    // below re-anchors straight to the ring so the net icon
                    // doesn't float in dead space
                    visible: Services.Battery.hasBattery
                    anchors.left: ccRing.right
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        font.family: Services.Fonts.family
                        text: Services.Battery.percent + "%"
                        color: Services.Colors.text
                        font.pixelSize: 15
                        font.bold: true
                    }

                    Text {
                        font.family: Services.Fonts.family
                        text: Services.Battery.charging ? "Charging" : "On battery"
                        color: Services.Colors.textMuted
                        font.pixelSize: 12
                    }

                }

                Rectangle {
                    id: statusDivider

                    anchors.left: Services.Battery.hasBattery ? battCol.right : ccRing.right
                    anchors.leftMargin: Services.Battery.hasBattery ? 14 : 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 30
                    color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g, Services.Colors.text.b, 0.15)
                }

                Widgets.MaterialIconSymbol {
                    id: netIcon

                    content: Services.Network.iconName
                    iconSize: 18
                    customColor: Services.Network.connected ? Services.Colors.text : Services.Colors.textMuted
                    anchors.left: statusDivider.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.ControlCenter.openAdvanced("network")
                    }

                }

                Text {
                    id: netName

                    font.family: Services.Fonts.family
                    text: Services.Network.connected ? Services.Network.name : "Offline"
                    font.pixelSize: 14
                    color: Services.Colors.text
                    elide: Text.ElideRight
                    anchors.left: netIcon.right
                    anchors.leftMargin: 6
                    anchors.right: ccPower.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.ControlCenter.openAdvanced("network")
                    }

                }

                Widgets.MaterialIconSymbol {
                    id: ccPower

                    content: "power_settings_new"
                    iconSize: 18
                    customColor: Services.Colors.text
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.PowerMenu.open = !Services.PowerMenu.open
                    }

                }

            }

            // 3x3 bento grid of tiles — nine cells, nine used. Left click
            // toggles; right click on Network/Bluetooth/Audio opens the
            // matching advanced window (one click to the real controls).
            Grid {
                // Left click OPENS the recording popup rather than starting a
                // recording straight from a tap. The popup is where capture
                // target (screen / window / region) and mic/system audio are
                // chosen, plus Start/Stop/Discard — none of which a bare
                // toggle could offer, so a one-tap start locked you into the
                // current defaults with no way to see or change them.
                // The control center is closed on the way out so the popup
                // isn't fighting a full panel for the same corner of screen;
                // Services.ScreenRecording is shared, so its state carries
                // over and the bar's rec chip still shows the elapsed time.

                id: toggleGrid

                columns: 3
                spacing: 10

                SquareToggle {
                    id: networkTile

                    icon: Services.Network.iconName
                    label: "Network"
                    active: Services.Network.connected
                    onToggled: Services.Network.toggleWifi()
                    onRightClicked: Services.ControlCenter.openAdvanced("network")
                }

                SquareToggle {
                    id: bluetoothTile

                    icon: "bluetooth"
                    label: "Bluetooth"
                    active: Services.Bluetooth.powered
                    onToggled: Services.Bluetooth.toggle()
                    onRightClicked: Services.ControlCenter.openAdvanced("bluetooth")
                }

                SquareToggle {
                    icon: "notifications_off"
                    label: "DND"
                    active: Services.DoNotDisturb.enabled
                    onToggled: Services.DoNotDisturb.toggle()
                }

                SquareToggle {
                    icon: "nightlight"
                    label: "Night Light"
                    active: Services.NightLight.active
                    onToggled: Services.NightLight.toggle()
                }

                // Left click mutes/unmutes, right click opens the output
                // device picker — the on-click / on-click-right split,
                // both living on one tile.
                SquareToggle {
                    id: audioTile

                    icon: Services.Volume.muted ? "volume_off" : "volume_up"
                    label: "Audio"
                    active: !Services.Volume.muted
                    onToggled: Services.Volume.toggleMute()
                    onRightClicked: Services.ControlCenter.openAdvanced("audio")
                }

                // Right click is kept as a deliberate start/stop shortcut for
                // when you genuinely want "hit it and record, defaults".
                SquareToggle {
                    id: recordTile

                    icon: "fiber_manual_record"
                    label: Services.ScreenRecording.recording ? Services.ScreenRecording.elapsedDisplay : Services.ScreenRecording.starting ? "Starting…" : "Record"
                    active: Services.ScreenRecording.recording || Services.ScreenRecording.starting
                    onToggled: {
                        Services.ControlCenter.close();
                        Services.ScreenRecording.open = true;
                    }
                    onRightClicked: Services.ScreenRecording.recording ? Services.ScreenRecording.stopRecording() : Services.ScreenRecording.startRecording()
                }

                // Game mode: hyprland animations/blur/shadows off, gaps
                // and rounding to zero, DND on, quickshell animations
                // paused — one flag (services/GameMode.qml explains the
                // hyprctl reload restore path). Right click restores the
                // config straight away.
                SquareToggle {
                    id: gameModeTile

                    icon: "sports_esports"
                    label: "Game Mode"
                    active: Services.GameMode.enabled
                    onToggled: Services.GameMode.toggle()
                    onRightClicked: Services.GameMode.disable()
                }

                // Keep awake: screensaver refuses to launch + a Wayland
                // idle-inhibit surface covers every other idle consumer.
                // Session-only by design (services/KeepAwake.qml) — a
                // restart always comes back with idle protection armed.
                SquareToggle {
                    id: keepAwakeTile

                    icon: "coffee"
                    label: "Keep Awake"
                    active: Services.KeepAwake.active
                    onToggled: Services.KeepAwake.toggle()
                }

                // Screen saver on/off — the on/off flag services/Screensaver
                // owns (the same on-disk toggle the pipes runner refuses to
                // start while it exists). Off also kills a running saver on
                // the spot — flip clock or pipes.sh terminals alike: either
                // way, CPU this tile exists to silence. Right click runs one
                // NOW regardless of the flag (the launcher's `force`, same
                // as System > Screensaver).
                SquareToggle {
                    icon: "bedtime"
                    label: "Screen Saver"
                    active: Services.Screensaver.enabled
                    onToggled: Services.Screensaver.toggle()
                    onRightClicked: Services.Screensaver.force()
                }

            }

            // Brightness + volume sliders — M3 Expressive split-track sliders.
            Row {
                width: parent.width
                height: 32
                spacing: 10

                Widgets.MaterialIconSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    content: "brightness_medium"
                    iconSize: 18
                    customColor: Services.Colors.text
                }

                SettingsFrostSlider {
                    width: parent.width - 28
                    height: 32
                    from: 0
                    to: 100
                    step: 1
                    suffix: "%"
                    value: Services.Brightness.level * 100
                    onMoved: (v) => Services.Brightness.setLevel(v / 100)
                }
            }

            Row {
                width: parent.width
                height: 32
                spacing: 10

                Widgets.MaterialIconSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    content: Services.Volume.muted ? "volume_off" : "volume_up"
                    iconSize: 18
                    customColor: Services.Volume.muted ? Services.Colors.textMuted : Services.Colors.text
                }

                SettingsFrostSlider {
                    width: parent.width - 28
                    height: 32
                    from: 0
                    to: 100
                    step: 1
                    suffix: "%"
                    value: Services.Volume.volume * 100
                    onMoved: (v) => Services.Volume.setVolume(v / 100)
                }
            }

        }

        // ---------------- SEPARATOR ----------------
        Rectangle {
            width: 1
            height: parent.height
            color: Qt.rgba(Services.Colors.text.r, Services.Colors.text.g, Services.Colors.text.b, 0.15)
        }

        // ---------------- RIGHT: notification history ----------------
        Column {
            id: rightColumn

            width: parent.width - leftColumn.width - 1 - parent.spacing * 2
            height: parent.height
            spacing: 10

            // media — compact row showing the current track with artwork,
            // play/pause and skip. Tapping opens the full media card in
            // the bar pill; clicking artwork does the same.
            // Nebula port: card = radius 20, surfaceContainerHigh, outline hairline
            Rectangle {
                width: parent.width
                height: 64
                radius: 20
                color: Services.Colors.surfaceContainerHigh
                border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
                border.width: 1

                Row {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10

                    // artwork with rounded corners — Image has no radius,
                    // so clip via a Rectangle wrapper
                    Rectangle {
                        width: 48
                        height: 48
                        radius: 12  // Nebula tile radius
                        clip: true
                        color: Services.Colors.surfaceContainer
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            id: ccArt
                            anchors.fill: parent
                            source: Services.Media.artUrl !== "" ? Services.Media.artUrl : Services.Media.appIconSource
                            fillMode: Image.PreserveAspectCrop
                            cache: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.Media.toggle()
                        }
                    }

                    Column {
                        spacing: 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(60, parent.width - 48 - transportRow.width - parent.spacing * 2)

                        Text {
                            font.family: Services.Fonts.family
                            text: Services.Media.title
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                            elide: Text.ElideRight
                            width: parent.width
                        }

                        Text {
                            font.family: Services.Fonts.family
                            text: Services.Media.artist
                            font.pixelSize: 10
                            color: Services.Colors.textMuted
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Row {
                        id: transportRow
                        spacing: 6
                        anchors.verticalCenter: parent.verticalCenter

                        Widgets.MaterialIconSymbol {
                            content: "skip_previous"
                            iconSize: 18
                            customColor: Services.Media.hasPlayer ? Services.Colors.text : Services.Colors.textMuted

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                enabled: Services.Media.hasPlayer
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Media.previous()
                            }
                        }

                        Widgets.MaterialIconSymbol {
                            content: Services.Media.playing ? "pause" : "play_arrow"
                            iconSize: 20
                            customColor: Services.Media.hasPlayer ? Services.Colors.accent : Services.Colors.textMuted

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                enabled: Services.Media.hasPlayer
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Media.togglePlay()
                            }
                        }

                        Widgets.MaterialIconSymbol {
                            content: "skip_next"
                            iconSize: 18
                            customColor: Services.Media.hasPlayer ? Services.Colors.text : Services.Colors.textMuted

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                enabled: Services.Media.hasPlayer
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.Media.next()
                            }
                        }
                    }
                }
            }

            // system vitals — CPU/RAM sparklines + live net rates
            // (Services.Vitals samples /proc every 2s, 10min buffers)
            Rectangle {
                id: vitalsCard

                width: parent.width
                height: 100
                radius: 20  // Nebula port: card radius
                color: Services.Colors.surfaceContainerHigh
                border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
                border.width: 1

                Column {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 16

                        Text {
                            font.family: Services.Fonts.family
                            text: "System"
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            id: cpuLabel

                            font.family: Services.Fonts.family
                            anchors.right: ramLabel.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "CPU " + Math.round(Services.Vitals.cpu) + "%"
                            font.pixelSize: 10
                            font.bold: true
                            color: Services.Colors.accent
                        }

                        Text {
                            id: ramLabel

                            font.family: Services.Fonts.family
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "RAM " + Math.round(Services.Vitals.mem) + "%"
                            font.pixelSize: 10
                            font.bold: true
                            color: Services.Colors.textMuted
                        }

                    }

                    Canvas {
                        id: vitGraph

                        property var ch: Services.Vitals.cpuHist
                        property var mh: Services.Vitals.memHist

                        function line(arr, color) {
                            const n = arr.length;
                            if (n < 1)
                                return ;

                            const ctx = getContext("2d");
                            const h = height, w = width;
                            const y = (v) => {
                                return Math.round((1 - Math.max(0, Math.min(100, v)) / 100) * (h - 2)) + 1;
                            };
                            ctx.beginPath();
                            if (n === 1) {
                                ctx.moveTo(0, y(arr[0]));
                                ctx.lineTo(w, y(arr[0]));
                            } else {
                                for (let i = 0; i < n; i++) {
                                    const x = i / (n - 1) * (w - 1) + 0.5;
                                    if (i === 0)
                                        ctx.moveTo(x, y(arr[i]));
                                    else
                                        ctx.lineTo(x, y(arr[i]));
                                }
                            }
                            ctx.strokeStyle = color;
                            ctx.lineWidth = 1.5;
                            ctx.lineJoin = "round";
                            ctx.lineCap = "round";
                            ctx.stroke();
                        }

                        width: parent.width
                        height: 40
                        onChChanged: requestPaint()
                        onMhChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        Component.onCompleted: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            line(mh, Services.Colors.textMuted);
                            line(ch, Services.Colors.accent);
                        }
                    }

                    Row {
                        width: parent.width
                        height: 12
                        spacing: 10

                        Text {
                            font.family: Services.Fonts.family
                            text: "\u2191 " + Services.Vitals.netUpLabel
                            font.pixelSize: 10
                            font.bold: true
                            color: Services.Colors.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            font.family: Services.Fonts.family
                            text: "\u2193 " + Services.Vitals.netDownLabel
                            font.pixelSize: 10
                            color: Services.Colors.textMuted
                            anchors.verticalCenter: parent.verticalCenter
                        }

                    }

                }

            }

            Row {
                width: parent.width
                height: 24
                spacing: 8

                Text {
                    id: notifTitle

                    font.family: Services.Fonts.family
                    // total notifications, not group rows — "3" means three
                    // messages even when they're folded into one app header
                    text: "Notifications" + (Services.Notifications.history.length > 0 ? "  " + Services.Notifications.history.length : "")
                    color: Services.Colors.text
                    font.pixelSize: 14
                    font.bold: true
                    height: 24
                    verticalAlignment: Text.AlignVCenter
                }

                Item {
                    width: Math.max(4, parent.width - notifTitle.width - clearAll.width - parent.spacing * 2)
                    height: 1
                }

                // tonal pill instead of a bare accent word — matches the
                // settings window's action buttons
                Rectangle {
                    id: clearAll

                    height: 24
                    radius: 12
                    width: clearAllLabel.width + 20
                    color: clearAllMa.containsMouse
                        ? Services.Colors.surfaceContainerHighest
                        : Services.Colors.surfaceContainer  // Nebula tonal chip

                    Behavior on color {
                        ColorAnimation {
                            duration: Services.Motion.effectsFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.standardCurve
                        }
                    }

                    Text {
                        id: clearAllLabel

                        font.family: Services.Fonts.family
                        anchors.centerIn: parent
                        text: "Clear all"
                        font.pixelSize: 11
                        font.bold: true
                        color: Services.Colors.accent
                    }

                    MouseArea {
                        id: clearAllMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.Notifications.history = []
                    }

                }

            }

            // one row per app, mirrored from Services.Notifications.history
            // (see root.syncHistory) — the transitions below need real row
            // inserts/removes, not array resets
            ListModel {
                id: grpModel

                Component.onCompleted: root.syncHistory()
            }

            Connections {
                function onHistoryChanged() {
                    root.syncHistory();
                }

                target: Services.Notifications
            }

            ListView {
                id: historyList

                width: parent.width
                height: Math.max(80, parent.height - 218) // media (64) + vitals (100) + title (24) + 3*spacing (30)
                clip: true
                spacing: 8
                model: grpModel

                // shown when there's nothing to display — same idea as a
                // Waybar module returning an empty string and disappearing
                Text {
                    font.family: Services.Fonts.family
                    anchors.centerIn: parent
                    visible: historyList.count === 0
                    text: "No notifications"
                    color: Services.Colors.textMuted
                    font.pixelSize: 12
                }

                // M3 spec motion (m3.material.io/styles/motion): new cards
                // ENTER by dropping one row up into the top slot (the 64px
                // drop) — the slide rides the bounce spring (lands in its
                // slot with no overshoot since the 2026-11 hyprdots retune)
                // while the fade keeps emphasized decelerate; removals
                // accelerate out with no bounce; rows pushed aside spring
                // into their new slots, so "Clear all" collapses as one
                // soft cascade.
                add: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            from: 0
                            to: 1
                            duration: Services.Motion.emphasizedEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Services.Motion.emphasizedDecelerate
                        }

                        SpringAnimation {
                            property: "y"
                            from: -64
                            spring: Services.Motion.bounceSpring
                            damping: Services.Motion.bounceDamping
                        }

                    }

                }

                remove: Transition {
                    NumberAnimation {
                        property: "opacity"
                        to: 0
                        duration: Services.Motion.emphasizedExit
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.emphasizedAccelerate
                    }

                }

                displaced: Transition {
                    // shoved rows spring into their new slots — M3E spatial,
                    // lands clean with no overshoot (2026-11 retune)
                    SpringAnimation {
                        property: "y"
                        spring: Services.Motion.bounceSpring
                        damping: Services.Motion.bounceDamping
                    }

                }

                // one group per app: header (icon, name, count, caret) with
                // the app's messages folded underneath. Click the header to
                // expand/collapse, right-click it to dismiss the whole
                // group; left-click a message runs its default action (same
                // path as the bar pill), right-click dismisses just it.
                delegate: Rectangle {
                    id: groupCard

                    // this app's messages, newest-first — a binding on the
                    // service's history, so a dismiss refreshes the group's
                    // contents without a row-model update
                    readonly property var notifs: Services.Notifications.notifsFor(model.name)
                    readonly property string appIcon: notifs.length > 0 ? notifs[0].appIcon : ""
                    readonly property bool open: model.expanded
                    // drives the badge on the app icon — a folded group
                    // still tells you something urgent is inside
                    readonly property bool hasCritical: {
                        for (let i = 0; i < notifs.length; i++) if (notifs[i].urgency === NotificationUrgency.Critical) {
                            return true;
                        }
                        return false;
                    }

                    width: historyList.width
                    // Nebula port: notification group card
                    radius: 20
                    color: Services.Colors.surfaceContainerHigh
                    border.color: Qt.rgba(Services.Colors.outlineVariant.r, Services.Colors.outlineVariant.g, Services.Colors.outlineVariant.b, 0.35)
                    border.width: 1
                    // header (always) + folded rows when open; the spring
                    // makes expand/collapse settle like the pill morph
                    height: headerRow.height + notifsCol.height + (notifsCol.height > 0 ? 6 : 0)

                    Row {
                        id: headerRow

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        height: 40
                        spacing: 8

                        Item {
                            width: 18
                            height: 18
                            anchors.verticalCenter: parent.verticalCenter

                            IconImage {
                                anchors.fill: parent
                                source: groupCard.appIcon !== "" ? Quickshell.iconPath(groupCard.appIcon, true) : ""
                                visible: source !== ""
                            }

                            // fallback bell for senders with no icon — the
                            // glyph the old per-notification rows used
                            Widgets.MaterialIconSymbol {
                                anchors.centerIn: parent
                                content: "notifications"
                                iconSize: 14
                                customColor: Services.Colors.accent
                                visible: groupCard.appIcon === ""
                            }

                            // urgent dot on the icon corner — surfaces
                            // critical content even when the group is
                            // folded shut
                            Rectangle {
                                visible: groupCard.hasCritical
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                width: 7
                                height: 7
                                radius: 4
                                color: Services.Colors.critical
                                border.width: 1.5
                                border.color: Services.Colors.surface
                            }

                        }

                        Text {
                            id: appNameText

                            font.family: Services.Fonts.family
                            text: model.name
                            font.pixelSize: 12
                            font.bold: true
                            color: Services.Colors.text
                            anchors.verticalCenter: parent.verticalCenter
                            // absorbs the slack so pill + caret pin right
                            width: Math.max(40, parent.width - 18 - countPill.width - caret.width - parent.spacing * 3)
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: countPill

                            height: 16
                            radius: 8
                            width: countLabel.width + 12
                            anchors.verticalCenter: parent.verticalCenter
                            color: Services.Colors.background

                            Text {
                                id: countLabel

                                anchors.centerIn: parent
                                text: groupCard.notifs.length
                                font.family: Services.Fonts.family
                                font.pixelSize: 10
                                font.bold: true
                                color: Services.Colors.accent
                            }

                        }

                        Widgets.MaterialIconSymbol {
                            id: caret

                            content: "expand_more"
                            iconSize: 16
                            customColor: Services.Colors.textMuted
                            anchors.verticalCenter: parent.verticalCenter
                            rotation: groupCard.open ? 0 : -90 // ▼ open, ▶ closed

                            Behavior on rotation {
                                SpringAnimation {
                                    spring: Services.Motion.spatialFastSpring
                                    damping: Services.Motion.spatialFastDamping
                                }
                            }
                        }

                    }

                    // click = expand/collapse, right-click = dismiss the
                    // whole group — sits over the header band only, so the
                    // message rows keep their own handlers
                    MouseArea {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: headerRow.height
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton)
                                Services.Notifications.dismissApp(model.name);
                            else
                                grpModel.setProperty(index, "expanded", !groupCard.open);
                        }
                    }

                    Column {
                        id: notifsCol

                        anchors.top: headerRow.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 0

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Services.Colors.background
                            visible: groupCard.open && groupCard.notifs.length > 0
                        }

                        // empty model when folded — the column collapses to
                        // 0 height and the card's height spring animates it
                        Repeater {
                            model: groupCard.open ? groupCard.notifs : []

                            delegate: Rectangle {
                                width: notifsCol.width
                                height: nTexts.height + 10
                                color: "transparent"

                                // declared first so it stacks UNDER the
                                // action chips: a chip takes its own click,
                                // plain text still falls through to
                                // invoke/dismiss as before
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton)
                                            Services.Notifications.dismissNotification(modelData);
                                        else
                                            Services.Notifications.invokeDefault(modelData);
                                    }
                                }

                                // critical entries carry a red rail in the
                                // icon gutter — scannable in a stack of
                                // near-identical rows
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: Math.max(0, nTexts.height - 4)
                                    radius: 1.5
                                    visible: modelData.urgency === NotificationUrgency.Critical
                                    color: Services.Colors.critical
                                }

                                Column {
                                    id: nTexts

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    // aligns under the app name (icon gutter)
                                    anchors.leftMargin: 36
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        font.family: Services.Fonts.family
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: modelData.summary
                                        visible: modelData.summary !== ""
                                        // urgency tints the headline: critical
                                        // pushes, low stays out of the way
                                        color: modelData.urgency === NotificationUrgency.Critical ? Services.Colors.critical : modelData.urgency === NotificationUrgency.Low ? Services.Colors.textMuted : Services.Colors.text
                                        font.pixelSize: 11
                                        font.bold: true
                                    }

                                    Text {
                                        font.family: Services.Fonts.family
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: modelData.body
                                        visible: modelData.body !== ""
                                        color: Services.Colors.textMuted
                                        font.pixelSize: 10
                                    }

                                    // the sender's own actions as tonal
                                    // pills — 0 height when it offered none
                                    Item {
                                        width: parent.width
                                        height: chipRow.implicitHeight > 0 ? chipRow.implicitHeight + 5 : 0

                                        Row {
                                            id: chipRow

                                            y: 5
                                            spacing: 6

                                            Repeater {
                                                model: Services.Notifications.chipsFor(modelData)

                                                delegate: Rectangle {
                                                    width: chipLabel.width + 16
                                                    height: 20
                                                    radius: 10
                                                    color: chipArea.pressed ? Services.Colors.accent : Services.Colors.background

                                                    Text {
                                                        id: chipLabel

                                                        anchors.centerIn: parent
                                                        text: modelData.text
                                                        font.family: Services.Fonts.family
                                                        font.pixelSize: 10
                                                        font.bold: true
                                                        color: chipArea.pressed ? Services.Colors.primaryText : Services.Colors.accent
                                                    }

                                                    MouseArea {
                                                        id: chipArea

                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: modelData.invoke()
                                                    }

                                                }

                                            }

                                        }

                                    }

                                }

                            }

                        }

                    }

                    Behavior on height {
                        SpringAnimation {
                            spring: Services.Motion.spatialSpring
                            damping: Services.Motion.spatialDamping
                        }

                    }

                }

            }

        }

    }

    // ---------------- Reusable square toggle tile ----------------
    // Bento-grid tile, icon-forward. When active it becomes a solid
    // accent chip with a dark glyph — the same "filled = on" language as
    // the settings window's selected chips. Two feedback layers:
    //   1. `flash` — instant tap feedback, always, no matter what: "did
    //      my click register", independent of nmcli/bluetoothctl timing.
    //   2. `color` bound to `active` — follows the real service state:
    //      "did the toggle actually flip".
    component SquareToggle: Rectangle {
        id: tile

        property string icon: ""
        property string label: ""
        property bool active: false
        // Press-down scale — starts the instant the cursor is down, not
        // on release. This alone tells you the tap landed. On release the
        // pop spring snaps the scale back up fast (~246ms, clean landing —
        // no bounce since the 2026-11 retune), and the active state lifts
        // the scale a touch so the flip is felt, not just seen.
        property real pressEff: 1

        signal toggled()
        signal rightClicked()

        width: 106
        height: 72
        // M3 Expressive: shape morph (squircle -> pill) + tonal fill signals active state cleanly without crowding the grid
        radius: tile.active ? 24 : 14
        color: tile.active ? Services.Colors.accent : Services.Colors.surfaceContainerHigh
        scale: pressEff

        Behavior on radius {
            SpringAnimation {
                spring: Services.Motion.spatialFastSpring
                damping: Services.Motion.spatialFastDamping
            }
        }

        // Hover/press state layer overlay (M3 8% hover / 12% press)
        Rectangle {
            id: stateLayer
            anchors.fill: parent
            radius: parent.radius
            color: tile.active ? Services.Colors.primaryText : Services.Colors.text
            opacity: pressArea.pressed ? 0.12 : (pressArea.containsMouse ? 0.08 : 0)
            Behavior on opacity {
                NumberAnimation {
                    duration: Services.Motion.effectsFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Services.Motion.standardCurve
                }
            }
        }

        // Flash overlay — a brightness pulse on every click, independent
        // of `active` (fires even if the underlying toggle fails).
        Rectangle {
            id: flash

            anchors.fill: parent
            radius: parent.radius
            color: Services.Colors.text
            opacity: 0
        }

        SequentialAnimation {
            id: flashAnim

            NumberAnimation {
                target: flash
                property: "opacity"
                to: 0.22
                duration: Services.Motion.short1
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Services.Motion.standardCurve
            }

            NumberAnimation {
                target: flash
                property: "opacity"
                to: 0
                duration: Services.Motion.short4
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Services.Motion.standardDecelerate
            }

        }

        Column {
            anchors.centerIn: parent
            spacing: 8

            Widgets.MaterialIconSymbol {
                content: tile.icon
                iconSize: 26
                fill: tile.active ? 1 : 0
                customColor: tile.active ? Services.Colors.primaryText : Services.Colors.text
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Text {
                font.family: Services.Fonts.family
                text: tile.label
                font.pixelSize: 14
                font.bold: tile.active
                color: tile.active ? Services.Colors.primaryText : Services.Colors.text
                anchors.horizontalCenter: parent.horizontalCenter
                elide: Text.ElideRight
                width: tile.width - 12
                horizontalAlignment: Text.AlignHCenter

                Behavior on color {
                    ColorAnimation {
                        duration: Services.Motion.short2
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Services.Motion.standardCurve
                    }

                }

            }

        }

        MouseArea {
            id: pressArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressedChanged: tile.pressEff = pressed ? 0.94 : 1
            onClicked: (mouse) => {
                flashAnim.restart();
                if (mouse.button === Qt.RightButton)
                    tile.rightClicked();
                else
                    tile.toggled();
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Services.Motion.short2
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

    }

}
