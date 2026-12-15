import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui as Ui

import "NotesBackupModel.js" as Model

// The last run of kaizen-notes-backup.service, which backs up the work notes
// to Google Drive, from the status.json it writes. Always shown: quiet while
// recent, a warning when stale, an alert on failure. Left-click backs up now,
// or logs in to the remote again when its login no longer works.
Ui.Plugin {
    id: plugin

    // status.json, null until it loads: { state, started, finished, lastSuccess, error }.
    property var status: null
    property date now: new Date()
    readonly property var view: Model.view(plugin.status, plugin.now)
    readonly property string error: Model.error(plugin.status)

    function backUp() {
        Quickshell.execDetached(["systemctl", "--user", "start", "--no-block", "kaizen-notes-backup.service"]);
    }

    function logIn() {
        login.running = true;
    }

    barIndicator: ({
            label: plugin.view.icon,
            foreground: plugin.shell.palette[plugin.view.role],
            action: () => plugin.view.kind === "loggedOut" ? plugin.logIn() : plugin.backUp()
        })
    menuItems: Object.assign({
        "plugins.notes-backup": {
            icon: plugin.view.icon,
            label: "Notes backup"
        },
        "plugins.notes-backup.status": {
            icon: plugin.view.icon,
            label: plugin.view.label,
            enabled: false
        }
    }, plugin.error ? {
        "plugins.notes-backup.error": {
            icon: "\u{F0026}",
            label: plugin.error,
            enabled: false
        }
    } : {}, {
        "plugins.notes-backup.login": {
            icon: "\u{F0342}",
            label: "Log in to Google Drive",
            enabled: plugin.view.kind === "loggedOut" && !login.running,
            action: () => plugin.logIn()
        },
        "plugins.notes-backup.run": {
            icon: "󰑐",
            label: "Back up now",
            enabled: plugin.view.kind !== "running",
            action: () => plugin.backUp()
        }
    })

    // Staleness moves with the clock.
    Timer {
        interval: 60 * 1000
        running: true
        repeat: true
        onTriggered: plugin.now = new Date()
    }

    // Opens the browser; rclone stores the new token in rclone.conf. A backup
    // after it replaces the failed status.
    Process {
        id: login
        command: ["timeout", "300", "rclone", "config", "reconnect", Model.REMOTE, "--auto-confirm"]
        onExited: function (exitCode) {
            if (exitCode === 0)
                plugin.backUp();
        }
    }

    FileView {
        path: Ui.Paths.state + "/plugins/notes-backup/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            plugin.now = new Date();
            plugin.status = Model.parse(text());
        }
        onLoadFailed: plugin.status = null
    }
}
