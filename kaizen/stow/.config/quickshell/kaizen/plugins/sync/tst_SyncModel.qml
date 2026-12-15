import QtQuick
import QtTest
import "SyncModel.js" as Model

TestCase {
    name: "SyncModel"

    // Local times, so stamps read the same in any zone.
    readonly property date now: new Date(2026, 10, 30, 14, 30)

    function iso(hours, minutes, day) {
        return new Date(2026, 10, day || 30, hours, minutes).toISOString();
    }

    function test_folders_data() {
        const work = {
            name: "work",
            remote: "drive:work"
        };
        const personal = {
            name: "personal",
            mode: "syncthing"
        };
        return [
            {
                tag: "valid",
                config: {
                    folders: [work]
                },
                want: [work]
            },
            {
                tag: "syncthing without remote",
                config: {
                    folders: [personal, work]
                },
                want: [personal, work]
            },
            {
                tag: "invalid dropped",
                config: {
                    folders: [null,
                        {
                            name: "My notes",
                            remote: "drive:"
                        },
                        {
                            name: "work"
                        },
                        work]
                },
                want: [work]
            },
            {
                tag: "no folders",
                config: {},
                want: []
            }
        ];
    }

    function test_folders(data) {
        compare(Model.folders(data.config), data.want);
    }

    function test_login_remote_data() {
        return [
            {
                tag: "path",
                remote: "drive:notes/work",
                want: "drive:"
            },
            {
                tag: "root",
                remote: "drive:",
                want: "drive:"
            }
        ];
    }

    function test_login_remote(data) {
        compare(Model.loginRemote(data.remote), data.want);
    }

    function test_worst_data() {
        return [
            {
                tag: "none",
                kinds: [],
                want: -1
            },
            {
                tag: "failed outranks stale",
                kinds: ["ok", "stale", "failed", "running"],
                want: 2
            },
            {
                tag: "logged out outranks failed",
                kinds: ["failed", "loggedOut"],
                want: 1
            },
            {
                tag: "down outranks failed",
                kinds: ["failed", "down"],
                want: 1
            },
            {
                tag: "conflicts outrank stale",
                kinds: ["stale", "conflicts"],
                want: 1
            },
            {
                tag: "running outranks waiting",
                kinds: ["ok", "waiting", "running"],
                want: 2
            },
            {
                tag: "waiting outranks paused",
                kinds: ["ok", "paused", "waiting"],
                want: 2
            },
            {
                tag: "first of equals",
                kinds: ["ok", "ok"],
                want: 0
            }
        ];
    }

    function test_worst(data) {
        verify(Model.worst(data.kinds.map(kind => ({
                    kind: kind
                }))) === data.want);
    }

    function test_parse_data() {
        return [
            {
                tag: "status",
                text: '{"state":"ok","lastSuccess":"x"}',
                want: {
                    state: "ok",
                    lastSuccess: "x"
                }
            },
            {
                tag: "no state",
                text: '{"lastSuccess":"x"}',
                want: null
            },
            {
                tag: "not json",
                text: "",
                want: null
            }
        ];
    }

    function test_parse(data) {
        compare(Model.parse(data.text), data.want);
    }

    function test_parse_statuses_data() {
        return [
            {
                tag: "lines",
                text: '{"name":"personal","state":"idle"}\n{"name":"photos","state":"down"}\n',
                want: {
                    personal: {
                        name: "personal",
                        state: "idle"
                    },
                    photos: {
                        name: "photos",
                        state: "down"
                    }
                }
            },
            {
                tag: "no name or not json skipped",
                text: '{"state":"idle"}\nnot json\n{"name":"personal","state":"idle"}',
                want: {
                    personal: {
                        name: "personal",
                        state: "idle"
                    }
                }
            },
            {
                tag: "empty",
                text: "",
                want: {}
            }
        ];
    }

    function test_parse_statuses(data) {
        compare(Model.parseStatuses(data.text), data.want);
    }

    function test_poll_failed() {
        const stderr = "flag provided but not defined: -status\n<3>folder-sync: usage: flag provided but not defined: -status\n";
        compare(Model.pollFailed(["personal"], stderr), {
            personal: {
                name: "personal",
                state: "down",
                error: "usage: flag provided but not defined: -status"
            }
        });
    }

    function test_view_data() {
        return [
            {
                tag: "none",
                status: null,
                want: {
                    kind: "stale",
                    role: "wood",
                    icon: Model.ICONS.stale,
                    label: "No backup yet"
                }
            },
            {
                tag: "recent",
                status: {
                    state: "ok",
                    lastSuccess: iso(14, 1)
                },
                want: {
                    kind: "ok",
                    role: "off",
                    icon: Model.ICONS.ok,
                    label: "Backed up 14:01"
                }
            },
            {
                tag: "stale",
                status: {
                    state: "ok",
                    lastSuccess: iso(13, 2, 25)
                },
                want: {
                    kind: "stale",
                    role: "wood",
                    icon: Model.ICONS.stale,
                    label: "Last backup Wed 13:02"
                }
            },
            {
                tag: "running",
                status: {
                    state: "running",
                    started: iso(14, 29),
                    lastSuccess: iso(14, 15)
                },
                want: {
                    kind: "running",
                    role: "fg",
                    icon: Model.ICONS.running,
                    label: "Backing up…"
                }
            },
            {
                tag: "running too long",
                status: {
                    state: "running",
                    started: iso(13, 0),
                    lastSuccess: iso(12, 45)
                },
                want: {
                    kind: "stale",
                    role: "wood",
                    icon: Model.ICONS.stale,
                    label: "Backing up since 13:00; last backup 12:45"
                }
            },
            {
                tag: "failed",
                status: {
                    state: "failed",
                    started: iso(14, 15),
                    finished: iso(14, 16),
                    lastSuccess: iso(14, 0)
                },
                want: {
                    kind: "failed",
                    role: "rose",
                    icon: Model.ICONS.failed,
                    label: "Failed 14:16; last backup 14:00"
                }
            },
            {
                tag: "failed, never backed up",
                status: {
                    state: "failed",
                    started: iso(14, 15),
                    finished: iso(14, 16)
                },
                want: {
                    kind: "failed",
                    role: "rose",
                    icon: Model.ICONS.failed,
                    label: "Failed 14:16; no backup yet"
                }
            },
            {
                tag: "logged out",
                status: {
                    state: "failed",
                    started: iso(14, 15),
                    finished: iso(14, 16),
                    lastSuccess: iso(14, 0),
                    error: "2026/11/30 14:16:01 CRITICAL: Failed to create file system: couldn't fetch token: invalid_grant: maybe token expired? - try refreshing with \"rclone config reconnect work-drive:\""
                },
                want: {
                    kind: "loggedOut",
                    role: "rose",
                    icon: Model.ICONS.loggedOut,
                    label: "Logged out of work-drive:; last backup 14:00"
                }
            },
            {
                tag: "manual, none",
                manual: true,
                status: null,
                want: {
                    kind: "ok",
                    role: "off",
                    icon: Model.ICONS.ok,
                    label: "No backup yet"
                }
            },
            {
                tag: "manual, old",
                manual: true,
                status: {
                    state: "ok",
                    lastSuccess: iso(13, 2, 25)
                },
                want: {
                    kind: "ok",
                    role: "off",
                    icon: Model.ICONS.ok,
                    label: "Backed up Wed 13:02"
                }
            },
            {
                tag: "manual, running too long",
                manual: true,
                status: {
                    state: "running",
                    started: iso(13, 0)
                },
                want: {
                    kind: "stale",
                    role: "wood",
                    icon: Model.ICONS.stale,
                    label: "Backing up since 13:00; no backup yet"
                }
            }
        ];
    }

    function test_view(data) {
        const folder = {
            remote: "work-drive:obsidian-backup",
            auto: !data.manual
        };
        compare(Model.view(data.status, now, folder), data.want);
    }

    function test_syncthing_view_data() {
        const hub = {
            name: "rpi5-homelab",
            connected: true,
            lastSeen: iso(14, 29),
            completion: 100
        };
        const idle = {
            name: "personal",
            state: "idle",
            needBytes: 0,
            globalBytes: 1000,
            peers: [hub]
        };
        function status(fields) {
            return Object.assign({}, idle, fields);
        }
        function away(lastSeen) {
            return [Object.assign({}, hub, {
                    connected: false,
                    lastSeen: lastSeen,
                    completion: 50
                })];
        }
        return [
            {
                tag: "no status yet",
                status: null,
                want: ["waiting", "off", "No status yet"]
            },
            {
                tag: "in sync",
                status: idle,
                want: ["ok", "off", "Up to date"]
            },
            {
                tag: "down",
                status: {
                    name: "personal",
                    state: "down",
                    error: "connection refused"
                },
                want: ["down", "rose", "Syncthing unreachable"]
            },
            {
                tag: "paused",
                status: {
                    name: "personal",
                    state: "paused",
                    needBytes: 0,
                    globalBytes: 0
                },
                want: ["paused", "off", "Paused in Syncthing"]
            },
            {
                tag: "folder error",
                status: status({
                    state: "error",
                    error: "folder path missing"
                }),
                want: ["failed", "rose", "Sync failed"]
            },
            {
                tag: "pull errors",
                status: status({
                    pullErrors: ["a.md: permission denied"]
                }),
                want: ["failed", "rose", "Sync failed"]
            },
            {
                tag: "one conflict",
                status: status({
                    conflicts: ["a.sync-conflict-20261215-140000-WILY.md"]
                }),
                want: ["conflicts", "wood", "1 conflict copy"]
            },
            {
                tag: "conflicts outrank syncing",
                status: status({
                    state: "syncing",
                    conflicts: ["a.sync-conflict-1.md", "b.sync-conflict-2.md"]
                }),
                want: ["conflicts", "wood", "2 conflict copies"]
            },
            {
                tag: "hub never seen",
                status: status({
                    peers: away("1970-01-01T00:00:00Z")
                }),
                want: ["stale", "wood", "rpi5-homelab never seen"]
            },
            {
                tag: "hub away a day",
                status: status({
                    state: "scanning",
                    peers: away(iso(13, 2, 25))
                }),
                want: ["stale", "wood", "rpi5-homelab last seen Wed 13:02"]
            },
            {
                tag: "scanning",
                status: status({
                    state: "scanning"
                }),
                want: ["running", "fg", "Scanning…"]
            },
            {
                tag: "fetching",
                status: status({
                    state: "syncing",
                    needBytes: 255
                }),
                want: ["running", "fg", "Syncing 74%"]
            },
            {
                tag: "deleting, no bytes to fetch",
                status: status({
                    state: "syncing"
                }),
                want: ["running", "fg", "Syncing…"]
            },
            {
                tag: "need over global",
                status: status({
                    state: "syncing",
                    needBytes: 2000
                }),
                want: ["running", "fg", "Syncing 0%"]
            },
            {
                tag: "hub fetching",
                status: status({
                    peers: [Object.assign({}, hub, {
                            completion: 99.6
                        })]
                }),
                want: ["running", "fg", "Syncing 99%"]
            },
            {
                tag: "hub away, its completion ignored",
                status: status({
                    peers: away(iso(9, 5))
                }),
                want: ["waiting", "off", "Waiting for rpi5-homelab, last seen 09:05"]
            },
            {
                tag: "hub away mid-sync",
                status: status({
                    needBytes: 500,
                    peers: away(iso(9, 5))
                }),
                want: ["waiting", "off", "Waiting for rpi5-homelab, last seen 09:05"]
            },
            {
                tag: "empty folder",
                status: status({
                    globalBytes: 0
                }),
                want: ["ok", "off", "Up to date"]
            }
        ];
    }

    function test_syncthing_view(data) {
        const view = Model.view(data.status, now, {
            name: "personal",
            mode: "syncthing"
        });
        compare(view, {
            kind: data.want[0],
            role: data.want[1],
            icon: Model.ICONS[data.want[0]],
            label: data.want[2]
        });
    }

    function test_syncthing_errors_data() {
        return [
            {
                tag: "error and pull errors",
                status: {
                    state: "error",
                    error: "folder path missing",
                    pullErrors: ["a.md: permission denied"]
                },
                want: ["folder path missing", "a.md: permission denied"]
            },
            {
                tag: "in sync",
                status: {
                    state: "idle"
                },
                want: []
            },
            {
                tag: "none",
                status: null,
                want: []
            }
        ];
    }

    function test_syncthing_errors(data) {
        compare(Model.syncthingErrors(data.status), data.want);
    }

    function test_error_data() {
        return [
            {
                tag: "last line, prefix dropped",
                status: {
                    state: "failed",
                    error: "Use \"rclone help backends\".\n\n2026/11/30 08:25:38 NOTICE: Fatal error: unknown flag: --bogus"
                },
                want: "Fatal error: unknown flag: --bogus"
            },
            {
                tag: "ok",
                status: {
                    state: "ok",
                    error: "stale"
                },
                want: ""
            },
            {
                tag: "none",
                status: null,
                want: ""
            }
        ];
    }

    function test_logged_out_data() {
        return [
            {
                tag: "token expired",
                status: {
                    state: "failed",
                    error: "couldn't fetch token: invalid_grant: maybe token expired?"
                },
                want: true
            },
            {
                tag: "other failure",
                status: {
                    state: "failed",
                    error: "Fatal error: unknown flag: --bogus"
                },
                want: false
            },
            {
                tag: "ok",
                status: {
                    state: "ok"
                },
                want: false
            },
            {
                tag: "none",
                status: null,
                want: false
            }
        ];
    }

    function test_logged_out(data) {
        compare(Model.loggedOut(data.status), data.want);
    }

    function test_error(data) {
        compare(Model.error(data.status), data.want);
    }
}
