import QtQuick
import QtTest
import "Actions.js" as Actions
import "Format.js" as Format

TestCase {
    name: "Actions"

    readonly property var tags: [
        {
            name: "prod",
            color: "rose"
        },
        {
            name: "dev",
            color: "water"
        }
    ]

    function row(fields) {
        return Object.assign({
            key: "",
            text: "",
            glyph: "",
            detail: "",
            keys: [],
            enabled: true,
            isSeparator: false,
            hasChildren: false,
            children: [],
            action: "",
            arg: "",
            ids: []
        }, fields);
    }

    function radio(key, text, on, action, arg) {
        return row({
            key: key,
            text: text,
            glyph: on ? Format.icons.radioOn : Format.icons.radio,
            action: action,
            arg: arg
        });
    }

    function check(key, text, on, action, arg) {
        return row({
            key: key,
            text: text,
            glyph: on ? Format.icons.checkOn : Format.icons.check,
            action: action,
            arg: arg
        });
    }

    function counted(row, count) {
        return Object.assign({}, row, {
            detail: count
        });
    }

    // The rows with ids set, their submenus' too.
    function about(ids, rows) {
        return rows.map(each => Object.assign({}, each, {
                ids: ids,
                children: about(ids, each.children)
            }));
    }

    function tagMenu(tag, ids) {
        return row({
            key: "tag",
            text: "Tag",
            glyph: Format.icons.tag,
            detail: tag,
            hasChildren: true,
            children: [radio("tag.prod", "prod", tag === "prod", "tag", tag === "prod" ? "" : "prod"), radio("tag.dev", "dev", tag === "dev", "tag", tag === "dev" ? "" : "dev")]
        });
    }

    // Combined from › for sources "b", listed and done, and "gone", deleted.
    readonly property var source: item({
        id: "b",
        title: "Spanner abort",
        projects: ["p-prod"]
    })
    readonly property var sourcesMenu: row({
        key: "sources",
        text: "Combined from",
        glyph: Format.icons.combined,
        hasChildren: true,
        children: [row({
                key: "sources.b",
                text: "Spanner abort",
                glyph: Format.icons.done,
                detail: "p-prod",
                action: "select",
                arg: "b"
            }), row({
                key: "sources.gone",
                text: "gone",
                glyph: Format.icons.close,
                detail: "deleted",
                enabled: false
            })]
    })

    function item(fields) {
        return Object.assign({
            id: "a",
            title: "",
            traceId: "",
            startedAt: 0,
            status: "done",
            tag: "",
            projects: [],
            sessionId: "",
            claudeConfigDir: "",
            messages: []
        }, fields);
    }

    function actionState(fields) {
        return Object.assign({
            all: [],
            listed: [],
            picked: [],
            clearable: 0,
            clearLabel: "Clear all",
            tags: [],
            tagCounts: {},
            model: Format.models[0],
            effort: "high",
            tagFilter: "",
            projectFilter: [],
            projects: [],
            remembered: []
        }, fields);
    }

    readonly property var done: item({
        status: "done",
        tag: "prod",
        sessionId: "s",
        claudeConfigDir: "/c",
        messages: [
            {
                kind: "assistant",
                text: "first"
            },
            {
                kind: "report",
                text: "# Old"
            },
            {
                kind: "user",
                text: "why"
            },
            {
                kind: "assistant",
                text: "last"
            },
            {
                kind: "report",
                text: "# New"
            }
        ]
    })

    function test_report_data() {
        return [
            {
                tag: "latest report",
                item: done,
                want: "# New"
            },
            {
                tag: "no report",
                item: item({
                    messages: [
                        {
                            kind: "assistant",
                            text: "# Answer"
                        }
                    ]
                }),
                want: ""
            }
        ];
    }

    function test_report(data) {
        const got = Actions.report(data.item);

        compare(got, data.want);
    }

    function test_itemRows_data() {
        const terminal = row({
            key: "terminal",
            text: "Terminal",
            glyph: Format.icons.terminal,
            action: "terminal"
        });
        const rerun = row({
            key: "rerun",
            text: "Re-run",
            glyph: Format.icons.refresh,
            action: "rerun"
        });
        return [
            {
                tag: "draft",
                item: item({
                    status: "draft",
                    tag: "prod"
                }),
                tags: tags,
                selection: "",
                want: [row({
                        key: "run",
                        text: "Run",
                        glyph: Format.icons.play,
                        action: "run"
                    }), row({
                        key: "discard",
                        text: "Discard",
                        glyph: Format.icons.trash,
                        action: "discard"
                    }), tagMenu("prod")]
            },
            {
                tag: "running",
                item: item({
                    status: "running",
                    tag: "prod",
                    sessionId: "s",
                    claudeConfigDir: "/c",
                    messages: [
                        {
                            kind: "report",
                            text: "# Earlier"
                        },
                        {
                            kind: "assistant",
                            text: "so far"
                        }
                    ]
                }),
                tags: tags,
                selection: "",
                want: [row({
                        key: "stop",
                        text: "Stop",
                        glyph: Format.icons.stop,
                        action: "stop"
                    }), terminal, row({
                        key: "copyReport",
                        text: "Copy report",
                        glyph: Format.icons.copy,
                        action: "copy",
                        arg: "# Earlier"
                    }), row({
                        key: "copyReportHtml",
                        text: "Copy report as rich text",
                        glyph: Format.icons.copy,
                        action: "copyHtml",
                        arg: "# Earlier"
                    }), tagMenu("prod")]
            },
            {
                tag: "done with a selection",
                item: done,
                tags: tags,
                selection: "fir",
                want: [rerun, row({
                        key: "followUp",
                        text: "Follow up",
                        glyph: Format.icons.reply,
                        action: "followUp"
                    }), terminal, row({
                        key: "copyReport",
                        text: "Copy report",
                        glyph: Format.icons.copy,
                        action: "copy",
                        arg: "# New"
                    }), row({
                        key: "copyReportHtml",
                        text: "Copy report as rich text",
                        glyph: Format.icons.copy,
                        action: "copyHtml",
                        arg: "# New"
                    }), row({
                        key: "copySelection",
                        text: "Copy selection",
                        glyph: Format.icons.copy,
                        action: "copy",
                        arg: "fir"
                    }), tagMenu("prod")]
            },
            {
                tag: "failed without report or tags",
                item: item({
                    status: "failed"
                }),
                tags: [],
                selection: "",
                want: [rerun]
            }
        ];
    }

    function test_itemRows(data) {
        const got = Actions.itemRows(data.item, data.tags, data.selection);

        compare(got, data.want);
    }

    function test_rowRows_data() {
        const failed = item({
            status: "failed"
        });
        const draft = item({
            status: "draft"
        });
        const open = status => row({
                key: "open",
                text: "Open",
                glyph: Format.icons[status],
                keys: ["Enter"],
                action: "open"
            });
        const pick = row({
            key: "pick",
            text: "Pick",
            glyph: Format.icons.check,
            keys: ["Space"],
            action: "pick"
        });
        const combine = row({
            key: "combine",
            text: "Combine",
            glyph: Format.icons.plus,
            enabled: false,
            action: "combine"
        });
        const picked = actionState({
            picked: [failed, item({
                    id: "b"
                })]
        });
        return [
            {
                tag: "deletable",
                state: actionState({}),
                item: failed,
                want: about(["a"], [open("failed"), row({
                        key: "rerun",
                        text: "Re-run",
                        glyph: Format.icons.refresh,
                        action: "rerun"
                    }), pick, combine, row({
                        key: "delete",
                        text: "Delete",
                        glyph: Format.icons.trash,
                        keys: ["Backspace"],
                        action: "delete"
                    })])
            },
            {
                tag: "draft",
                state: actionState({}),
                item: draft,
                want: about(["a"], [open("draft")].concat(Actions.itemRows(draft, [], ""), [pick, combine]))
            },
            {
                tag: "picked set",
                state: picked,
                item: failed,
                want: Actions.pickedRows(picked, true)
            }
        ];
    }

    function test_rowRows(data) {
        const got = Actions.rowRows(data.state, data.item);

        compare(got, data.want);
    }

    function test_contextRows_data() {
        const failed = item({
            status: "failed"
        });
        const other = item({
            id: "b"
        });
        const rows = keys => about(["a"], [row({
                    key: "open",
                    text: "Open",
                    glyph: Format.icons.failed,
                    keys: ["Enter"],
                    action: "open"
                }), row({
                    key: "rerun",
                    text: "Re-run",
                    glyph: Format.icons.refresh,
                    action: "rerun"
                }), row({
                    key: "pick",
                    text: "Pick",
                    glyph: Format.icons.check,
                    keys: ["Space"],
                    action: "pick"
                }), row({
                    key: "combine",
                    text: "Combine",
                    glyph: Format.icons.plus,
                    enabled: false,
                    action: "combine"
                }), row({
                    key: "delete",
                    text: "Delete",
                    glyph: Format.icons.trash,
                    keys: keys,
                    action: "delete"
                })]);
        const pickedWith = actionState({
            picked: [failed, other]
        });
        return [
            {
                tag: "nothing picked",
                state: actionState({}),
                item: failed,
                want: rows(["Backspace"])
            },
            {
                tag: "unpicked row while others are picked",
                state: actionState({
                    picked: [other, item({
                            id: "c"
                        })]
                }),
                item: failed,
                want: rows([])
            },
            {
                tag: "picked row",
                state: pickedWith,
                item: failed,
                want: Actions.pickedRows(pickedWith, true)
            }
        ];
    }

    function test_contextRows(data) {
        const got = Actions.contextRows(data.state, data.item);

        compare(got, data.want);
    }

    function test_pickedRows_data() {
        return [
            {
                tag: "keyed, a shared tag",
                state: actionState({
                    tags: tags,
                    picked: [item({
                            tag: "dev"
                        }), item({
                            id: "b",
                            tag: "dev"
                        })]
                }),
                keyed: true,
                want: about(["a", "b"], [row({
                        key: "combine",
                        text: "Combine",
                        glyph: Format.icons.plus,
                        detail: "2 investigations",
                        action: "combine"
                    }), tagMenu("dev"), row({
                        key: "unpick",
                        text: "Unpick",
                        glyph: Format.icons.close,
                        keys: ["Esc"],
                        action: "unpick"
                    }), row({
                        key: "delete",
                        text: "Delete 2",
                        glyph: Format.icons.trash,
                        keys: ["Backspace"],
                        action: "delete"
                    })])
            },
            {
                tag: "one running, tags differ",
                state: actionState({
                    tags: tags,
                    picked: [item({
                            status: "running",
                            tag: "dev"
                        })]
                }),
                keyed: false,
                want: about(["a"], [row({
                        key: "combine",
                        text: "Combine",
                        glyph: Format.icons.plus,
                        detail: "1 investigation",
                        enabled: false,
                        action: "combine"
                    }), tagMenu("dev"), row({
                        key: "unpick",
                        text: "Unpick",
                        glyph: Format.icons.close,
                        action: "unpick"
                    })])
            },
            {
                tag: "no shared tag",
                state: actionState({
                    tags: tags,
                    picked: [item({
                            status: "running",
                            tag: "dev"
                        }), item({
                            id: "b",
                            status: "running"
                        })]
                }),
                keyed: false,
                want: about(["a", "b"], [row({
                        key: "combine",
                        text: "Combine",
                        glyph: Format.icons.plus,
                        detail: "2 investigations",
                        action: "combine"
                    }), tagMenu(""), row({
                        key: "unpick",
                        text: "Unpick",
                        glyph: Format.icons.close,
                        action: "unpick"
                    })])
            }
        ];
    }

    function test_pickedRows(data) {
        const got = Actions.pickedRows(data.state, data.keyed);

        compare(got, data.want);
    }

    function test_filterRows_data() {
        return [
            {
                tag: "no tags or projects",
                state: actionState({}),
                want: []
            },
            {
                tag: "tags counted, all filtered",
                state: actionState({
                    tags: tags,
                    tagCounts: {
                        "": 3,
                        prod: 2
                    }
                }),
                want: [row({
                        key: "filter.tag",
                        text: "Tag",
                        glyph: Format.icons.tag,
                        hasChildren: true,
                        children: [counted(radio("filter.tag.", "All", true, "filterTag", ""), "3"), counted(radio("filter.tag.prod", "prod", false, "filterTag", "prod"), "2"), counted(radio("filter.tag.dev", "dev", false, "filterTag", "dev"), "0")]
                    })]
            },
            {
                tag: "projects only",
                state: actionState({
                    projectFilter: ["p-dev"],
                    projects: ["p-dev", "p-prod"]
                }),
                want: [row({
                        key: "filter.project",
                        text: "Project",
                        glyph: Format.icons.filter,
                        detail: "p-dev",
                        hasChildren: true,
                        children: [radio("filter.project.", "All projects", false, "filterProject", ""), check("filter.project.p-dev", "p-dev", true, "filterProject", "p-dev"), check("filter.project.p-prod", "p-prod", false, "filterProject", "p-prod")]
                    })]
            }
        ];
    }

    function test_filterRows(data) {
        const got = Actions.filterRows(data.state);

        compare(got, data.want);
    }

    function test_listRows_data() {
        const search = row({
            key: "search",
            text: "Search list",
            glyph: Format.icons.filter,
            action: "search"
        });
        const first = item({
            title: "Errors spike",
            projects: ["p-dev"]
        });
        const second = item({
            id: "b",
            title: "Latency",
            status: "running"
        });
        return [
            {
                tag: "empty",
                state: actionState({}),
                want: [search]
            },
            {
                tag: "filtered and picked",
                state: actionState({
                    listed: [first, second],
                    picked: [second],
                    tags: tags,
                    tagCounts: {
                        "": 2,
                        dev: 1
                    },
                    tagFilter: "dev",
                    projectFilter: ["p-dev"],
                    projects: ["p-dev", "p-prod"]
                }),
                want: [search, row({
                        key: "filter",
                        text: "Filter",
                        glyph: Format.icons.filter,
                        detail: "dev, p-dev",
                        hasChildren: true,
                        children: [row({
                                key: "filter.tag",
                                text: "Tag",
                                glyph: Format.icons.tag,
                                detail: "dev",
                                hasChildren: true,
                                children: [counted(radio("filter.tag.", "All", false, "filterTag", ""), "2"), counted(radio("filter.tag.prod", "prod", false, "filterTag", "prod"), "0"), counted(radio("filter.tag.dev", "dev", true, "filterTag", "dev"), "1")]
                            }), row({
                                key: "filter.project",
                                text: "Project",
                                glyph: Format.icons.filter,
                                detail: "p-dev",
                                hasChildren: true,
                                children: [radio("filter.project.", "All projects", false, "filterProject", ""), check("filter.project.p-dev", "p-dev", true, "filterProject", "p-dev"), check("filter.project.p-prod", "p-prod", false, "filterProject", "p-prod")]
                            })]
                    }), row({
                        key: "pickAll",
                        text: "Pick all listed",
                        glyph: Format.icons.checkOn,
                        action: "pickAll"
                    }), row({
                        key: "unpick",
                        text: "Unpick",
                        glyph: Format.icons.close,
                        keys: ["Esc"],
                        action: "unpick"
                    }), row({
                        key: "goto",
                        text: "Go to",
                        glyph: Format.icons.arrow,
                        hasChildren: true,
                        children: [row({
                                key: "goto.a",
                                text: "Errors spike",
                                glyph: Format.icons.done,
                                detail: "p-dev",
                                action: "select",
                                arg: "a"
                            }), row({
                                key: "goto.b",
                                text: "Latency",
                                glyph: Format.icons.running,
                                action: "select",
                                arg: "b"
                            })]
                    })]
            }
        ];
    }

    function test_listRows(data) {
        const got = Actions.listRows(data.state);

        compare(got, data.want);
    }

    function test_draftRows_data() {
        const run = row({
            key: "run",
            text: "Run",
            glyph: Format.icons.play,
            keys: ["Ctrl", "Enter"],
            action: "run"
        });
        const discard = row({
            key: "discard",
            text: "Discard",
            glyph: Format.icons.trash,
            action: "discard"
        });
        const add = row({
            key: "projects.add",
            text: "Add a project…",
            glyph: Format.icons.plus,
            adds: true,
            action: "project"
        });
        const fields = [row({
                key: "trace",
                text: "Trace id",
                glyph: Format.icons.draft,
                action: "focusTrace"
            }), row({
                key: "notes",
                text: "Notes",
                glyph: Format.icons.draft,
                action: "focusNotes"
            })];
        return [
            {
                tag: "no tags or projects",
                state: actionState({}),
                draft: {
                    id: "a",
                    tag: "",
                    projects: [],
                    anyProject: false,
                    choices: [],
                    combined: []
                },
                want: about(["a"], [run, discard, row({
                        key: "projects",
                        text: "Projects",
                        glyph: Format.icons.filter,
                        hasChildren: true,
                        children: [add]
                    }), check("anyProject", "Any project", false, "anyProject", "")].concat(fields))
            },
            {
                tag: "tagged with a project",
                state: actionState({
                    tags: tags,
                    remembered: ["p-dev"]
                }),
                draft: {
                    id: "a",
                    tag: "prod",
                    projects: ["p-prod"],
                    anyProject: true,
                    choices: ["p-dev", "p-prod"],
                    combined: []
                },
                want: about(["a"], [run, discard, row({
                        key: "projects",
                        text: "Projects",
                        glyph: Format.icons.filter,
                        detail: "p-prod",
                        hasChildren: true,
                        children: [Object.assign(check("projects.p-dev", "p-dev", false, "project", "p-dev"), {
                                tools: [
                                    {
                                        key: "rename",
                                        glyph: Format.icons.draft,
                                        keys: ["F2"],
                                        action: "renameProject",
                                        arg: "p-dev",
                                        edits: true
                                    },
                                    {
                                        key: "remove",
                                        glyph: Format.icons.trash,
                                        keys: ["Shift", "Del"],
                                        action: "removeProject",
                                        arg: "p-dev"
                                    }
                                ]
                            }), check("projects.p-prod", "p-prod", true, "project", "p-prod"), add]
                    }), check("anyProject", "Any project", true, "anyProject", ""), tagMenu("prod")].concat(fields))
            },
            {
                tag: "combined",
                state: actionState({
                    all: [source]
                }),
                draft: {
                    id: "a",
                    tag: "",
                    projects: [],
                    anyProject: false,
                    choices: [],
                    combined: ["b", "gone"]
                },
                want: about(["a"], [run, discard, row({
                        key: "projects",
                        text: "Projects",
                        glyph: Format.icons.filter,
                        hasChildren: true,
                        children: [add]
                    }), check("anyProject", "Any project", false, "anyProject", "")].concat(fields, [sourcesMenu]))
            }
        ];
    }

    function test_draftRows(data) {
        const got = Actions.draftRows(data.state, data.draft);

        compare(got, data.want);
    }

    function test_conversationRows_data() {
        const running = item({
            status: "running"
        });
        const combined = Object.assign({}, done, {
            combined: ["b", "gone"]
        });
        const del = row({
            key: "delete",
            text: "Delete",
            glyph: Format.icons.trash,
            action: "delete"
        });
        const showReport = row({
            key: "view",
            text: "Show report",
            glyph: Format.icons.report,
            action: "view",
            arg: "report"
        });
        return [
            {
                tag: "done",
                item: done,
                view: "conversation",
                want: about(["a"], Actions.itemRows(done, tags, "fir").concat([showReport, del]))
            },
            {
                tag: "done showing its report",
                item: done,
                view: "report",
                want: about(["a"], Actions.itemRows(done, tags, "fir").concat([row({
                        key: "view",
                        text: "Show conversation",
                        glyph: Format.icons.reply,
                        action: "view",
                        arg: "conversation"
                    }), del]))
            },
            {
                tag: "running without a report",
                item: running,
                view: "conversation",
                want: about(["a"], Actions.itemRows(running, tags, "fir"))
            },
            {
                tag: "combined",
                item: combined,
                view: "conversation",
                want: about(["a"], Actions.itemRows(combined, tags, "fir").concat([showReport, sourcesMenu, row({
                        key: "delete",
                        text: "Delete",
                        glyph: Format.icons.trash,
                        action: "delete"
                    })]))
            }
        ];
    }

    function test_conversationRows(data) {
        const got = Actions.conversationRows(actionState({
            tags: tags,
            all: [source]
        }), data.item, "fir", data.view);

        compare(got, data.want);
    }

    function test_messageRows_data() {
        const conversation = item({
            sessionId: "s",
            messages: [
                {
                    kind: "user",
                    text: "why"
                },
                {
                    kind: "tools",
                    commands: ["ls", "pwd"]
                },
                {
                    kind: "assistant",
                    text: "because"
                },
                {
                    kind: "report",
                    text: "# Why"
                }
            ]
        });
        const copy = arg => row({
                key: "copyMessage",
                text: "Copy",
                glyph: Format.icons.copy,
                keys: ["Ctrl", "C"],
                action: "copy",
                arg: arg
            });
        const edit = row({
            key: "edit",
            text: "Edit",
            glyph: Format.icons.draft,
            keys: ["Enter"],
            action: "edit",
            arg: "0"
        });
        const branch = row({
            key: "branch",
            text: "Branch",
            glyph: Format.icons.play,
            action: "branch",
            arg: "0"
        });
        return [
            {
                tag: "own message",
                item: conversation,
                index: 0,
                selection: "",
                want: about(["a"], [copy("why"), edit, branch])
            },
            {
                tag: "own message while running",
                item: Object.assign({}, conversation, {
                    status: "running"
                }),
                index: 0,
                selection: "",
                want: about(["a"], [copy("why")])
            },
            {
                tag: "own message without a session",
                item: Object.assign({}, conversation, {
                    sessionId: ""
                }),
                index: 0,
                selection: "",
                want: about(["a"], [copy("why")])
            },
            {
                tag: "commands",
                item: conversation,
                index: 1,
                selection: "",
                want: about(["a"], [copy("ls\npwd")])
            },
            {
                tag: "report",
                item: conversation,
                index: 3,
                selection: "",
                want: about(["a"], [copy("# Why"), row({
                        key: "view",
                        text: "Show report",
                        glyph: Format.icons.report,
                        keys: ["Enter"],
                        action: "view",
                        arg: "report"
                    })])
            },
            {
                tag: "answer with a selection",
                item: conversation,
                index: 2,
                selection: "caus",
                want: about(["a"], [row({
                        key: "copySelection",
                        text: "Copy selection",
                        glyph: Format.icons.copy,
                        keys: ["Ctrl", "C"],
                        action: "copy",
                        arg: "caus"
                    })])
            }
        ];
    }

    function test_messageRows(data) {
        const got = Actions.messageRows(data.item, data.index, data.selection);

        compare(got, data.want);
    }

    function test_submenuRows_data() {
        const opus = radio("model.opus", "opus", true, "model", "opus");
        const rows = [row({
                key: "new",
                text: "New investigation"
            }), row({
                key: "model",
                text: "Model",
                hasChildren: true,
                children: [opus]
            })];
        return [
            {
                tag: "a submenu",
                key: "model",
                want: [opus]
            },
            {
                tag: "a row without children",
                key: "new",
                want: []
            },
            {
                tag: "missing",
                key: "effort",
                want: []
            }
        ].map(each => Object.assign({
                rows: rows
            }, each));
    }

    function test_submenuRows(data) {
        const got = Actions.submenuRows(data.rows, data.key);

        compare(got, data.want);
    }

    function test_windowRows_data() {
        const model = row({
            key: "model",
            text: "Model",
            glyph: Format.icons.model,
            detail: Format.models[0],
            hasChildren: true,
            children: Format.models.map(name => radio("model." + name, name, name === Format.models[0], "model", name))
        });
        const effort = row({
            key: "effort",
            text: "Effort",
            glyph: Format.icons.effort,
            detail: "high",
            hasChildren: true,
            children: Format.efforts.map(name => radio("effort." + name, name, name === "high", "effort", name))
        });
        return [
            {
                tag: "nothing to clear",
                state: actionState({}),
                want: [row({
                        key: "new",
                        text: "New investigation",
                        glyph: Format.icons.plus,
                        action: "new"
                    }), model, effort]
            },
            {
                tag: "filtered",
                state: actionState({
                    clearable: 3,
                    clearLabel: "Clear dev",
                    tagFilter: "dev"
                }),
                want: [row({
                        key: "new",
                        text: "New investigation",
                        glyph: Format.icons.plus,
                        detail: "tag dev",
                        action: "new"
                    }), row({
                        key: "clear",
                        text: "Clear dev",
                        glyph: Format.icons.trash,
                        action: "clear"
                    }), model, effort]
            }
        ];
    }

    function test_windowRows(data) {
        const got = Actions.windowRows(data.state);

        compare(got, data.want);
    }
}
