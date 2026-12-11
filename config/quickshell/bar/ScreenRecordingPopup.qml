import QtQuick
import "../services" as Services
import "../widgets" as Widgets

Rectangle {
    id: root
    width: 260
    // 340 (was 300): the Output/Compress section joined the column, and
    // the content column is centred so the leftover slack splits evenly
    // instead of pooling under the buttons. Bar's modes.recording follows
    // at card + 20px top/bottom = 380.
    height: 340
    radius: 20  // Nebula port
    // In-pill card now (was a standalone popup window): tonal surface +
    // hairline outline, the mediaCard language — `background` would vanish
    // into the pill, which is exactly the background color.
    color: Services.Colors.surfaceContainerHigh
    border.width: 1
    border.color: Services.Colors.outline

    // Escape closes — normally caught by the pill's Keys handler (focus is
    // forced onto the pill while this card is up, and handlers bubble from
    // the focused item UP the parent chain). This handler is the fallback
    // for the moment focus lands inside this subtree; the buttons below do
    // not accept keys, so nothing shadows it.
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            Services.ScreenRecording.close()
            event.accepted = true
        }
    }

    // centred rather than anchored to the top: the sections drop out
    // entirely while recording (the timer state is much shorter than the
    // setup state), and a top-anchored column left a dead band under the
    // buttons in whichever state was the short one.
    Column {
        anchors.centerIn: parent
        // same 16px inset the anchors.margins used to provide, applied to
        // the width so centring keeps the sides padded too
        width: parent.width - 32
        spacing: 14

        // HEADER. No anchors inside a Row — Qt refuses outright: "Cannot
        // specify left, right, horizontalCenter, fill or centerIn anchors for
        // items inside Row. Row will not function." (which is exactly what it
        // threw when this header used anchors.left / anchors.right.) So the
        // title is sized to the Row's leftover width instead, which left-aligns
        // it by construction, and the close button follows as the last child.
        Row {
            width: parent.width
            // Row does not vertically centre its children — it places them at
            // their own y, defaulting to 0. Both children are given the full
            // height so they align to it instead of sitting on top of the line.
            height: 22

            Text {
                font.family: Services.Fonts.family
                height: parent.height
                width: Math.max(0, parent.width - closeBtn.width)
                verticalAlignment: Text.AlignVCenter
                text: "Screen Recording"
                font.pixelSize: 14
                font.bold: true
                color: Services.Colors.text
            }

            // Explicit close, so the popup is never a one-way door — the
            // control center's record tile now opens this, and before this
            // the only ways out were clicking away or a Hyprland focus-grab
            // clear, neither of which is discoverable.
            Rectangle {
                id: closeBtn
                width: 22; height: 22; radius: 11
                color: closeArea.containsMouse ? Services.Colors.surface : "transparent"

                Widgets.MaterialIconSymbol {
                    anchors.centerIn: parent
                    content: "close"
                    iconSize: 15
                    customColor: closeArea.containsMouse ? Services.Colors.text : Services.Colors.textMuted
                }

                MouseArea {
                    id: closeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: Services.ScreenRecording.close()
                }
            }
        }

        // Big elapsed display while recording, otherwise show setup/
        // processing/error state instead of pretending the recorder is
        // ready after a failure.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8

            Widgets.LoadingIndicator {
                anchors.verticalCenter: parent.verticalCenter
                visible: Services.ScreenRecording.starting
                    || Services.ScreenRecording.processing
                running: Services.ScreenRecording.starting
                    || Services.ScreenRecording.processing
                size: 18
            }

        Text {
            font.family: Services.Fonts.family
            text: Services.ScreenRecording.recording
                ? Services.ScreenRecording.elapsedDisplay
                : Services.ScreenRecording.starting
                    ? "Starting…"
                    : Services.ScreenRecording.processing
                        ? "Processing…"
                        : Services.ScreenRecording.lastError !== ""
                            ? Services.ScreenRecording.lastError
                            : "Ready"
            font.pixelSize: Services.ScreenRecording.recording ? 30
                : Services.ScreenRecording.starting
                    || Services.ScreenRecording.processing ? 18
                : Services.ScreenRecording.lastError !== "" ? 11 : 14
            font.weight: Font.Light
            color: Services.ScreenRecording.recording
                || Services.ScreenRecording.lastError !== ""
                ? Services.Colors.critical : Services.Colors.textMuted
            elide: Text.ElideRight
        }
        }

        // ---------------- Capture target ----------------
        Column {
            width: parent.width
            spacing: 6
            visible: !Services.ScreenRecording.recording && !Services.ScreenRecording.starting

            Text { font.family: Services.Fonts.family; text: "Capture"; font.pixelSize: 11; color: Services.Colors.text_muted }

            Row {
                width: parent.width
                spacing: 8

                Repeater {
                    model: [
                        { key: "screen", label: "Screen" },
                        { key: "window", label: "Window" },
                        { key: "region", label: "Region" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: (parent.width - 16) / 3
                        height: 30
                        radius: 15
                        property bool active: Services.ScreenRecording.captureTarget === modelData.key
                        color: active
                            ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g, Services.Colors.accent.b, 0.18)
                            : Services.Colors.surfaceContainerHighest
                        scale: capMa.pressed ? 0.94 : 1

                        Behavior on scale {
                            SpringAnimation {
                                spring: Services.Motion.popSpring
                                damping: Services.Motion.popDamping
                            }
                        }

                        Text {
                            font.family: Services.Fonts.family
                            anchors.centerIn: parent
                            text: modelData.label
                            font.pixelSize: 11
                            color: active ? Services.Colors.accent : Services.Colors.text
                        }
                        MouseArea {
                            id: capMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.ScreenRecording.setCaptureTarget(modelData.key)
                        }
                    }
                }
            }
        }

        // ---------------- Audio ----------------
        Column {
            width: parent.width
            spacing: 6
            visible: !Services.ScreenRecording.recording && !Services.ScreenRecording.starting

            Text { font.family: Services.Fonts.family; text: "Audio"; font.pixelSize: 11; color: Services.Colors.text_muted }

            Row {
                width: parent.width
                spacing: 8

                Rectangle {
                    width: (parent.width - 8) / 2
                    height: 30
                    radius: 15
                    color: Services.ScreenRecording.audioMic
                        ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g, Services.Colors.accent.b, 0.18)
                        : Services.Colors.surfaceContainerHighest
                    scale: micMa.pressed ? 0.94 : 1

                    Behavior on scale {
                        SpringAnimation {
                            spring: Services.Motion.popSpring
                            damping: Services.Motion.popDamping
                        }
                    }

                    Text {
                        font.family: Services.Fonts.family
                        anchors.centerIn: parent
                        text: "Mic"
                        font.pixelSize: 11
                        color: Services.ScreenRecording.audioMic ? Services.Colors.accent : Services.Colors.text
                    }
                    MouseArea { id: micMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.ScreenRecording.toggleMic() }
                }

                Rectangle {
                    width: (parent.width - 8) / 2
                    height: 30
                    radius: 15
                    color: Services.ScreenRecording.audioSystem
                        ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g, Services.Colors.accent.b, 0.18)
                        : Services.Colors.surfaceContainerHighest
                    scale: sysMa.pressed ? 0.94 : 1

                    Behavior on scale {
                        SpringAnimation {
                            spring: Services.Motion.popSpring
                            damping: Services.Motion.popDamping
                        }
                    }

                    Text {
                        font.family: Services.Fonts.family
                        anchors.centerIn: parent
                        text: "System"
                        font.pixelSize: 11
                        color: Services.ScreenRecording.audioSystem ? Services.Colors.accent : Services.Colors.text
                    }
                    MouseArea { id: sysMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.ScreenRecording.toggleSystem() }
                }
            }
        }

        // ---------------- Output ----------------
        // Compress is the answer to "recordings come out very large": a
        // toggle that re-encodes the file after Stop (services/
        // ScreenRecording.qml). It stays visible while a compress job is
        // running so the state is readable, and hides during a live
        // recording like the other setup controls.
        Column {
            width: parent.width
            spacing: 6
            visible: !Services.ScreenRecording.recording && !Services.ScreenRecording.starting

            Text { font.family: Services.Fonts.family; text: "Output"; font.pixelSize: 11; color: Services.Colors.text_muted }

            Rectangle {
                width: parent.width
                height: 30
                radius: 15
                color: Services.ScreenRecording.compress
                    ? Qt.rgba(Services.Colors.accent.r, Services.Colors.accent.g, Services.Colors.accent.b, 0.18)
                    : Services.Colors.surfaceContainerHighest
                scale: compMa.pressed ? 0.94 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    anchors.centerIn: parent
                    text: Services.ScreenRecording.compress ? "Compress ✓" : "Compress"
                    font.pixelSize: 11
                    color: Services.ScreenRecording.compress ? Services.Colors.accent : Services.Colors.text
                }
                MouseArea { id: compMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.ScreenRecording.toggleCompress() }
            }
        }

        // ---------------- Start / Stop / Discard ----------------
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10

            Rectangle {
                visible: !Services.ScreenRecording.recording && !Services.ScreenRecording.starting
                width: 140; height: 36; radius: 18
                // Same fix as the bar's rec chip: this was an 18% red wash
                // with #e06060 on it, i.e. red-on-red and washed out. Start
                // is this popup's primary action, so it gets the same solid
                // critical fill with white text (~3.8:1) as the bar chip.
                color: Services.Colors.critical
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.22)
                scale: startMa.pressed ? 0.94 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Text {
                    font.family: Services.Fonts.family
                    anchors.centerIn: parent
                    text: "● Start"
                    font.pixelSize: 13
                    font.bold: true
                    color: Services.Colors.errorText
                }
                MouseArea { id: startMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Services.ScreenRecording.startRecording(); Services.ScreenRecording.close(); } }
            }

            Rectangle {
                visible: Services.ScreenRecording.recording
                width: 100; height: 36; radius: 18
                color: Services.Colors.surfaceContainerHighest
                scale: stopMa.pressed ? 0.94 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Text { font.family: Services.Fonts.family; anchors.centerIn: parent; text: "Stop"; font.pixelSize: 13; color: Services.Colors.text }
                MouseArea { id: stopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.ScreenRecording.stopRecording() }
            }

            Rectangle {
                visible: Services.ScreenRecording.recording
                width: 100; height: 36; radius: 18
                color: Qt.rgba(0.5, 0.5, 0.5, 0.12)
                scale: discMa.pressed ? 0.94 : 1

                Behavior on scale {
                    SpringAnimation {
                        spring: Services.Motion.popSpring
                        damping: Services.Motion.popDamping
                    }
                }

                Text { font.family: Services.Fonts.family; anchors.centerIn: parent; text: "Discard"; font.pixelSize: 13; color: Services.Colors.textMuted }
                MouseArea { id: discMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Services.ScreenRecording.discardRecording() }
            }
        }
    }
}
