import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Ui as Ui

import "SyncModel.js" as Model

// The state of each folder in the config's folders: a backup folder's last run
// from the <name>.json folder-sync writes, a syncthing folder's from polling
// folder-sync -status. Always shown, as the worst of them: quiet while recent
// or in sync, a warning when stale or in conflict, an alert on failure.
// Left-click logs in to a remote again when the worst folder's login no longer
// works, or else runs the auto backup folders and rescans every syncthing
// folder not paused or down. Runs from here go through
// kaizen-sync@<name>.service, never the timer's unit.
Ui.Plugin {
    id: plugin

    readonly property string stateDir: Ui.Paths.state + "/plugins/sync"
    readonly property var folders: Model.folders(plugin.config)
    // Each folder's status by name, from <name>.json: { state, started,
    // finished, lastSuccess, error }.
    property var statuses: ({})
    // Each syncthing folder's status by name, a line of folder-sync -status.
    property var syncthingStatuses: ({})
    property date now: new Date()
    readonly property var views: plugin.folders.map(folder => Model.view((folder.mode === "syncthing" ? plugin.syncthingStatuses : plugin.statuses)[folder.name] || null, plugin.now, folder))
    readonly property int worst: Model.worst(plugin.views)
    readonly property var autoNames: plugin.folders.filter(folder => folder.auto === true && folder.mode !== "syncthing").map(folder => folder.name)
    readonly property var syncthingNames: plugin.folders.filter(folder => folder.mode === "syncthing").map(folder => folder.name)
    // A paused folder's rescan would fail, as would any while Syncthing is down.
    readonly property var allNames: plugin.autoNames.concat(plugin.syncthingNames.filter(name => !["paused", "down"].includes(plugin.syncthingStatuses[name]?.state)))
    // Set for a while by Sync now, so the scan it asks for shows soon.
    property bool rescanned: false
    readonly property bool fastPoll: plugin.rescanned || plugin.views.some((view, index) => view.kind === "running" && plugin.folders[index]?.mode === "syncthing")
    // The remote login renews, set while it runs.
    property string loginRemote: ""

    function sync(names) {
        if (names.length > 0)
            Quickshell.execDetached(["systemctl", "--user", "start", "--no-block"].concat(names.map(name => "kaizen-sync@" + name + ".service")));
        if (names.some(name => plugin.syncthingNames.includes(name))) {
            plugin.rescanned = true;
            rescannedTimer.restart();
        }
    }

    function syncAll() {
        plugin.sync(plugin.allNames);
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
            action: () => plugin.views[plugin.worst].kind === "loggedOut" ? plugin.logIn(plugin.folders[plugin.worst].remote) : plugin.syncAll()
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
            // views lags folders for a moment after a config change.
            if (!view)
                return;
            const syncthing = folder.mode === "syncthing";
            const status = (syncthing ? plugin.syncthingStatuses : plugin.statuses)[folder.name] || null;
            const errors = syncthing ? Model.syncthingErrors(status) : [Model.error(status)].filter(error => error);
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
            errors.forEach((error, errorIndex) => {
                items[node + ".error" + errorIndex] = {
                    icon: "\u{F0026}",
                    label: error,
                    enabled: false
                };
            });
            const conflicts = syncthing && status ? status.conflicts || [] : [];
            conflicts.slice(0, 3).forEach((path, conflictIndex) => {
                items[node + ".conflict" + conflictIndex] = {
                    icon: Model.ICONS.conflicts,
                    label: path,
                    enabled: false
                };
            });
            if (conflicts.length > 3)
                items[node + ".conflictMore"] = {
                    icon: Model.ICONS.conflicts,
                    label: (conflicts.length - 3) + " more",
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
                label: syncthing ? "Sync now" : "Back up now",
                enabled: !["running", "paused", "down"].includes(view.kind),
                action: () => plugin.sync([folder.name])
            };
        });
        items["plugins.sync.run"] = {
            icon: "󰑐",
            label: "Sync all now",
            enabled: plugin.allNames.length > 0,
            action: () => plugin.syncAll()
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

    // Every 30 s, every 2 s while a syncthing folder scans or syncs.
    Timer {
        interval: plugin.fastPoll ? 2000 : 30 * 1000
        running: plugin.syncthingNames.length > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: poll.running = true
    }

    Timer {
        id: rescannedTimer
        interval: 10 * 1000
        onTriggered: plugin.rescanned = false
    }

    Process {
        id: poll
        command: ["folder-sync", "-status"].concat(plugin.syncthingNames)
        stdout: StdioCollector {
            id: pollOut
        }
        stderr: StdioCollector {
            id: pollErr
        }
        onExited: function (exitCode) {
            plugin.syncthingStatuses = exitCode === 0 ? Model.parseStatuses(pollOut.text) : Model.pollFailed(plugin.syncthingNames, pollErr.text);
            plugin.now = new Date();
        }
    }

    // Opens the browser; rclone stores the new token in rclone.conf. A run of
    // the folders on that remote replaces their failed status.
    Process {
        id: login
        command: ["timeout", "300", "rclone", "config", "reconnect", plugin.loginRemote, "--auto-confirm"]
        onExited: function (exitCode) {
            if (exitCode === 0)
                plugin.sync(plugin.folders.filter(folder => folder.mode !== "syncthing" && Model.loginRemote(folder.remote) === plugin.loginRemote).map(folder => folder.name));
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
