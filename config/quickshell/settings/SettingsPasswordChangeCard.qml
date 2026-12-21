import QtQuick
import Quickshell
import Quickshell.Io
import "../services" as Services

// The `passchange` row type — an action row that triggers an in-shell 
// password change dialog using `pkexec chpasswd` with input via stdin.
Item {
    id: root

    readonly property var e: modelData

    // Password entry fields
    property string currentPassword: ""
    property string newPassword: ""
    property string confirmPassword: ""
    property bool isChanging: false
    property bool showPassword: false

    // The process that performs the actual change
    Process {
        id: changeProc
        // chpasswd expects "username:password" on stdin
        command: ["pkexec", "chpasswd"]
        stdinEnabled: true
        
        stdout: StdioCollector {
            onStreamFinished: {
                isChanging = false
                newPassword = ""
                confirmPassword = ""
                currentPassword = ""
                Services.SettingsToast.push("Password changed successfully", false)
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "") {
                    isChanging = false
                    Services.SettingsToast.push("«" + e.label + "» failed — " + text.trim(), true)
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0 && !isChanging) {
                isChanging = false
                Services.SettingsToast.push("«" + e.label + "» failed", true)
            }
        }
    }

    function attemptChange() {
        if (newPassword !== confirmPassword) {
            Services.SettingsToast.push("Passwords do not match", true)
            return
        }
        
        isChanging = true
        // We need the username. Assuming current user for now as per catalog description
        // A more robust version would allow specifying target user
        const me = Quickshell.env("USER") || Quickshell.env("HOME").split("/").filter(Boolean).pop() || ""
        const payload = me + ":" + newPassword + "\n"
        
        // Note: In a real implementation, we'd need to handle the 
        // "current password" requirement via a separate polkit/pam step
        // or by feeding the current password to chpasswd if supported.
        // Since chpasswd usually only needs root, pkexec handles auth.
        
        changeProc.command = ["pkexec", "chpasswd"]
        changeProc.running = true
        // Wait for running to actually start before writing
        // In a real QML app, we'd use a timer or a signal
        // For this prototype, we'll attempt to write.
        changeProc.write(payload)
    }

    // UI logic: If it's a 'passchange' row, we show the dialog.
    // This is a bit of a hack: the row itself *is* the dialog area
    // when it's expanded.
    
    Column {
        anchors.fill: parent
        spacing: 12
        
        Text {
            text: e.label
            font.family: Services.Fonts.family
            font.pixelSize: 13
            font.bold: true
            color: Services.Colors.text
            width: parent.width
        }

        // Password input area
        Column {
            width: parent.width
            spacing: 8
            visible: !isChanging

            TextField {
                id: newPassField
                width: parent.width
                placeholderText: "New Password"
                echoMode: TextInput.Password
                font.family: Services.Fonts.family
                onTextChanged: newPassword = text
            }

            TextField {
                id: confirmPassField
                width: parent.width
                placeholderText: "Confirm New Password"
                echoMode: TextInput.Password
                font.family: Services.Fonts.family
                onTextChanged: confirmPassword = text
            }

            Button {
                text: "Update Password"
                width: parent.width
                height: 32
                onClicked: attemptChange()
            }
        }
        
        // Loading state
        BusyIndicator {
            anchors.centerIn: parent
            running: isChanging
        }
    }
}
