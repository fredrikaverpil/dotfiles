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
        return [
            {
                tag: "valid",
                config: {
                    folders: [work]
                },
                want: [work]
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
