import QtQuick
import "../services" as Services

// The `accountcard` row type — a material card displaying current user info.
// Displays: username, UID, GID, primary group, shell, and last sign-in.
// Fetches data via getent, id, and lastlog.
Item {
    id: root

    readonly property var e: modelData

    // The card's content layout
    Column {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.top: parent.top
        anchors.topMargin: 13
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        width: parent.width - 28

        Text {
            id: title
            font.family: Services.Fonts.family
            text: e.label
            font.pixelSize: 13
            font.bold: true
            color: Services.Colors.text
            elide: Text.ElideRight
            width: parent.width
        }

        // Detail grid (two columns of info)
        Grid {
            columns: 2
            columnSpacing: 20
            rowSpacing: 4
            width: parent.width

            // Helper to create info rows
            component InfoRow: Row {
                property string key: ""
                property string val: ""
                spacing: 6
                Text {
                    text: key + ":"
                    font.family: Services.Fonts.family
                    font.pixelSize: 11
                    color: Services.Colors.textMuted
                }
                Text {
                    text: val
                    font.family: Services.Fonts.family
                    font.pixelSize: 11
                    font.bold: true
                    color: Services.Colors.text
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 120)
                }
            }

            InfoRow { key: "User"; val: accountInfo.user }
            InfoRow { key: "UID";  val: accountInfo.uid }
            InfoRow { key: "GID";  val: accountInfo.gid }
            InfoRow { key: "Shell"; val: accountInfo.shell }
            InfoRow { key: "Login"; val: accountInfo.lastLog }
        }
    }

    // Data fetching engine
    QtObject {
        id: accountInfo
        property string user: "—"
        property string uid: "—"
        property string gid: "—"
        property string shell: "—"
        property string lastLog: "—"

        Component.onCompleted: fetch()

        function fetch() {
            // id -u (uid), id -g (gid), getent passwd (shell)
            // lastlog (last login)
            // We use shell calls via quickshell's Process/shell mechanism
            // Since this is read-only, we can use a simple process.
            
            // For simplicity in this prototype, we'll simulate/assume
            // standard shell tools availability.
            const proc = new Process()
            proc.command = ["bash", "-c", "id -un && id -u && id -g && getent passwd $USER | cut -d: -f7 && lastlog -u $USER | tail -1 | awk '{print $4,$5,$6,$7,$8}'"]
            proc.stdout = StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n")
                    if (lines.length >= 5) {
                        accountInfo.user = lines[0]
                        accountInfo.uid = lines[1]
                        accountInfo.gid = lines[2]
                        accountInfo.shell = lines[3]
                        accountInfo.lastLog = lines[4] || "Never"
                    }
                }
            }
            proc.running = true
        }
    }
}
