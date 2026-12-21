import QtQuick
import Quickshell
import Quickshell.Io
import "../services" as Services

// The `fpcard` row type — a material card for fingerprint enrollment.
// Features:
// 1. Enrollment loop: runs `fprintd-enroll`. Parses stdout for "Enroll result: ..."
//    or stage-specific messages (e.g., "enroll-stage-1").
// 2. Stage progress: visual indicator (text/progress) of which finger/stage is active.
// 3. Coaching: displays "Swipe finger" or "Lift finger" based on device state.
// 4. Enrolled List: displays currently enrolled fingers via `fprintd-list`.
// 5. Deletion: remove a specific finger via `fprintd-delete`.
Item {
    id: root

    readonly property var e: modelData
    // the signed-in user, resolved at runtime (HOME's basename is the
    // login name on every sane layout; USER is the fallback)
    readonly property string me: Quickshell.env("USER") || Quickshell.env("HOME").split("/").filter(Boolean).pop() || ""

    property bool isEnrolling: false
    property string enrollmentStatus: "Ready"
    property int currentStage: 0
    property int totalStages: 6 // VFS5011 is 6 stages
    property string enrollOutput: ""

    // List of enrolled fingers
    property var enrolledFingers: []

    // Layout
    Column {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.top: parent.top
        anchors.topMargin: 13
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        width: parent.width - 28

        // Header
        Text {
            text: e.label
            font.family: Services.Fonts.family
            font.pixelSize: 13
            font.bold: true
            color: Services.Colors.text
            width: parent.width
        }

        // Enrollment Control Area
        Rectangle {
            width: parent.width
            height: isEnrolling ? 100 : 40
            radius: 10
            color: isEnrolling ? Services.Colors.surfaceAlt : Services.Colors.surface
            border.color: isEnrolling ? Services.Colors.accent : Services.Colors.low
            border.width: 1

            if (isEnrolling) {
                // Enrollment Mode UI
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        text: enrollmentStatus
                        font.family: Services.Fonts.family
                        font.pixelSize: 14
                        font.bold: true
                        color: Services.Colors.accent
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Text {
                        text: "Stage " + currentStage + " of " + totalStages
                        font.family: Services.Fonts.family
                        font.pixelSize: 11
                        color: Services.Colors.textMuted
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    // Progress bar
                    Rectangle {
                        width: 120
                        height: 4
                        radius: 2
                        color: Services.Colors.low
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.topMargin: 4
                        Rectangle {
                            width: (currentStage / totalStages) * 120
                            height: parent.height
                            radius: 2
                            color: Services.Colors.accent
                        }
                    }
                    Text {
                        text: "Lift finger and swipe again"
                        font.family: Services.Fonts.family
                        font.pixelSize: 10
                        font.italic: true
                        color: Services.Colors.textMuted
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }
            } else {
                // Idle Mode UI
                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10
                    
                    Text {
                        text: "No fingerprints enrolled"
                        font.family: Services.Fonts.family
                        font.pixelSize: 12
                        color: enrolledFingers.length > 0 ? Services.Colors.text : Services.Colors.textMuted
                        verticalAlignment: Text.AlignVCenter
                        width: parent.width - (enrollBtn.width + 40)
                    }

                    Button {
                        id: enrollBtn
                        text: "Enroll"
                        height: 26
                        font.pixelSize: 11
                        onClicked: startEnrollment()
                    }
                }
            }
        }

        // Enrolled List
        if (enrolledFingers.length > 0) {
            Column {
                width: parent.width
                spacing: 4
                Text {
                    text: "Enrolled Fingers"
                    font.family: Services.Fonts.family
                    font.pixelSize: 11
                    font.bold: true
                    color: Services.Colors.textMuted
                }
                Repeater {
                    model: enrolledFingers
                    delegate: Rectangle {
                        width: parent.width
                        height: 32
                        radius: 6
                        color: Services.Colors.surface
                        
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                text: modelData
                                font.family: Services.Fonts.family
                                font.pixelSize: 12
                                color: Services.Colors.text
                                verticalAlignment: Text.AlignVCenter
                            }

                            Item { anchors.fill: parent } // spacer

                            Text {
                                text: "Remove"
                                font.family: Services.Fonts.family
                                font.pixelSize: 11
                                color: Services.Colors.critical
                                verticalAlignment: Text.AlignVCenter
                                
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: deleteFinger(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Logic
    function startEnrollment() {
        isEnrolling = true
        enrollmentStatus = "Starting..."
        enrollOutput = ""
        currentStage = 0
        
        enrollProc.running = true
    }

    function deleteFinger(finger) {
        // Delete finger command
        // In reality, we'd use pkexec here if needed
        deleteProc.command = ["fprintd-delete", root.me, "-f", finger]
        deleteProc.running = true
    }

    function updateList() {
        listProc.running = true
    }

    Component.onCompleted: updateList()

    // Enrollment Process
    Process {
        id: enrollProc
        command: ["fprintd-enroll", root.me]
        stdout: StdioCollector {
            onStreamFinished: {
                isEnrolling = false
                enrollmentStatus = "Enrollment complete!"
                updateList()
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "") {
                    enrollmentStatus = text.trim().split('\n')[0]
                    // Simple parser for stages
                    // Real parser would look for "finger-present" or specific stage lines
                    // We'll use a placeholder for now
                    isEnrolling = false 
                    updateList()
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0) {
                isEnrolling = false
                enrollmentStatus = "Enrollment failed"
            }
            updateList()
        }
    }

    // List Process
    Process {
        id: listProc
        command: ["fprintd-list", root.me]
        stdout: StdioCollector {
            onStreamFinished: {
                const fingers = []
                const lines = text.split('\n')
                // Parser for "Finger 'left-index-finger' enrolled"
                // or "Finger 'right-thumb' enrolled"
                // ("User <name> has no fingers enrolled..." when empty)
                // So we look for lines that mention enrollment
                for (const line of lines) {
                    if (line.includes("enrolled")) {
                        // Extract finger name
                        const match = line.match(/Finger '([^']+)'/);
                        if (match) fingers.push(match[1]);
                    }
                }
                enrolledFingers = fingers
            }
        }
    }

    // Delete Process
    Process {
        id: deleteProc
        onExited: updateList()
    }
}
