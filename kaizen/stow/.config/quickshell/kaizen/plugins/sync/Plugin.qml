import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Ui as Ui

import "SyncModel.js" as Model

// The last run of each folder in the config's folders, from the <name>.json
// folder-sync writes. Always shown, as the worst of them: quiet while recent, a
// warning when stale, an alert on failure. Left-click syncs the auto folders
// now, or logs in to a remote again when its login no longer works. Runs from
// here go through kaizen-sync@<name>.service, never the timer's unit.
Ui.Plugin {
    id: plugin

    readonly property string stateDir: Ui.Paths.state + "/plugins/sync"
    readonly property var folders: Model.folders(plugin.config)
    // Each folder's status by name, from <name>.json: { state, started,
    // finished, lastSuccess, error }.
    property var statuses: ({})
    property date now: new Date()
    readonly property var views: plugin.folders.map(folder => Model.view(plugin.statuses[folder.name] || null, plugin.now, folder.remote))
    readonly property int worst: Model.worst(plugin.views)
    readonly property var autoNames: plugin.folders.filter(folder => folder.auto === true).map(folder => folder.name)
    // The remote login renews, set while it runs.
    property string loginRemote: ""

    function sync(names) {
        if (names.length > 0)
            Quickshell.execDetached(["systemctl", "--user", "start", "--no-block"].concat(names.map(name => "kaizen-sync@" + name + ".service")));
    }

    function syncAuto() {
        plugin.sync(plugin.autoNames);
    }

    function logIn(remote) {
        plugin.loginRemote = Model.loginRemote(remote);
        login.running = true;
    }

    function setStatus(name, status) {
        const statuses = Object.assign({}, plugin.statuses);
        if (status)
            statuses[name] = status;
        else
            delete statuses[name];
        plugin.statuses = statuses;
        plugin.now = new Date();
    }

    barIndicator: plugin.worst < 0 ? null : ({
            label: plugin.views[plugin.worst].icon,
            foreground: plugin.shell.palette[plugin.views[plugin.worst].role],
            action: () => plugin.views[plugin.worst].kind === "loggedOut" ? plugin.logIn(plugin.folders[plugin.worst].remote) : plugin.syncAuto()
        })
    menuItems: {
        const items = {
            "plugins.sync": {
                icon: plugin.worst < 0 ? Model.ICONS.ok : plugin.views[plugin.worst].icon,
                label: "Sync"
            }
        };
        plugin.folders.forEach((folder, index) => {
            const view = plugin.views[index];
            const error = Model.error(plugin.statuses[folder.name] || null);
            const node = "plugins.sync." + folder.name;
            items[node] = {
                icon: view.icon,
                label: folder.name
            };
            items[node + ".status"] = {
                icon: view.icon,
                label: view.label,
                enabled: false
            };
            if (error)
                items[node + ".error"] = {
                    icon: "\u{F0026}",
                    label: error,
                    enabled: false
                };
            if (view.kind === "loggedOut")
                items[node + ".login"] = {
                    icon: "\u{F0342}",
                    label: "Log in to " + Model.loginRemote(folder.remote),
                    enabled: !login.running,
                    action: () => plugin.logIn(folder.remote)
                };
            items[node + ".run"] = {
                icon: "󰑐",
                label: "Back up now",
                enabled: view.kind !== "running",
                action: () => plugin.sync([folder.name])
            };
        });
        items["plugins.sync.run"] = {
            icon: "󰑐",
            label: "Back up all auto folders now",
            enabled: plugin.autoNames.length > 0,
            action: () => plugin.syncAuto()
        };
        return items;
    }

    // Staleness moves with the clock.
    Timer {
        interval: 60 * 1000
        running: true
        repeat: true
        onTriggered: plugin.now = new Date()
    }

    // Opens the browser; rclone stores the new token in rclone.conf. A run of
    // the folders on that remote replaces their failed status.
    Process {
        id: login
        command: ["timeout", "300", "rclone", "config", "reconnect", plugin.loginRemote, "--auto-confirm"]
        onExited: function (exitCode) {
            if (exitCode === 0)
                plugin.sync(plugin.folders.filter(folder => Model.loginRemote(folder.remote) === plugin.loginRemote).map(folder => folder.name));
        }
    }

    // The folder must exist for its listing to see a first status file
    // appear; kaizen-sync.service's StateDirectory= sets its mode.
    Process {
        running: true
        command: ["mkdir", "-p", plugin.stateDir]
        onExited: statusFiles.folder = "file://" + plugin.stateDir
    }

    FolderListModel {
        id: statusFiles
        nameFilters: ["*.json"]
        showDirs: false
    }

    Instantiator {
        model: statusFiles
        delegate: FileView {
            required property string filePath
            required property string fileBaseName
            path: filePath
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: plugin.setStatus(fileBaseName, Model.parse(text()))
            onLoadFailed: plugin.setStatus(fileBaseName, null)
        }
        onObjectRemoved: (index, object) => plugin.setStatus(object.fileBaseName, null)
    }
}
