import QtQuick
import QtTest
import "../modules/notifications/NotificationLogic.js" as Notification

TestCase {
    name: "NotificationLogic"

    function test_notification_snapshots_normalize_optional_fields_and_preserve_supplied_time() {
        compare(Notification.asString(null), "");
        compare(Notification.asString(4), "4");
        compare(Notification.snapshotOf({
            appName: "Mail",
            urgency: 2
        }, 123), {
            app: "Mail",
            appIcon: "",
            summary: "",
            body: "",
            image: "",
            icon: "",
            badgeIcon: "",
            badgeEmoji: "",
            border: "",
            animation: "",
            actions: [],
            urgency: 2,
            timestamp: 123
        });
    }

    function test_notification_urgency_is_set_by_notifications_matching_every_field_of_a_rule() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts$"
                },
                urgency: "critical"
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " in #general$"
                }
            },
            {
                match: {
                    body: "["
                },
                urgency: "critical"
            },
            {
                match: {},
                urgency: "critical"
            },
            {
                urgency: "critical"
            },
            {
                match: {
                    sumary: "x"
                },
                urgency: "critical"
            },
        ]);

        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] in #alerts",
            urgency: 1
        }, rules), 2);
        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "New message in alerts",
            urgency: 1
        }, rules), 2);
        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] in #general",
            urgency: 1
        }, rules), 1);
        compare(Notification.urgencyOf({
            appName: "Chromium",
            summary: "[x] in #alerts",
            urgency: 1
        }, rules), 1);
        compare(Notification.urgencyOf({
            appName: "Mail",
            summary: "x",
            body: "[",
            urgency: 1
        }, rules), 1);
        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] in #alerts",
            urgency: 1
        }), 1);
        compare(Notification.durationFor({
            appName: "Slack",
            summary: "[x] in #alerts",
            urgency: 1,
            expireTimeout: 1
        }, 0, 2, rules), 0);
        compare(Notification.snapshotOf({
            appName: "Slack",
            summary: "[x] in #alerts",
            urgency: 1
        }, 123, rules), {
            app: "Slack",
            appIcon: "",
            summary: "[x] in #alerts",
            body: "",
            image: "",
            icon: "",
            badgeIcon: "",
            badgeEmoji: "",
            border: "",
            animation: "",
            actions: [],
            urgency: 2,
            timestamp: 123
        });
    }

    function test_notification_rule_errors_name_the_first_invalid_field() {
        const match = {
            app: "^Slack$"
        };
        const cases = [
            {
                rule: {
                    match: match,
                    urgency: null,
                    dedup: {
                        group: "calendar",
                        keep: true
                    },
                    actions: [
                        {
                            label: "Run",
                            command: ["run"],
                            env: {
                                A: "1"
                            }
                        }
                    ]
                },
                want: ""
            },
            {
                rule: "rule",
                want: "not an object"
            },
            {
                rule: {
                    match: match,
                    animaton: "glow"
                },
                want: "animaton: unknown field"
            },
            {
                rule: {
                    match: match,
                    toString: "x"
                },
                want: "toString: unknown field"
            },
            {
                rule: {
                    match: match,
                    border: "red"
                },
                want: "border: not one of rose, leaf, wood, water, blossom, sky"
            },
            {
                rule: {
                    match: {
                        app: 1
                    }
                },
                want: "match: app: not a string"
            },
            {
                rule: {
                    match: match,
                    dedup: {
                        keep: true
                    }
                },
                want: "dedup: group: missing"
            },
            {
                rule: {
                    match: match,
                    dedup: {
                        group: "g",
                        keep: "yes"
                    }
                },
                want: "dedup: keep: not a boolean"
            },
            {
                rule: {
                    match: match,
                    actions: [
                        {
                            label: "Run",
                            command: "run"
                        }
                    ]
                },
                want: "actions: [0]: command: not a list"
            },
            {
                rule: {
                    match: match,
                    actions: [
                        {
                            label: "Run",
                            command: ["run"],
                            env: {
                                A: 1
                            }
                        }
                    ]
                },
                want: "actions: [0]: env: A: not a string"
            },
        ];
        for (const c of cases)
            verify(Notification.ruleError(c.rule) === c.want, JSON.stringify(c.rule) + " => " + Notification.ruleError(c.rule));
    }

    function test_notification_rule_icons_resolve_relative_paths_against_the_rules_file() {
        const icons = ["../icons/github.svg", "/abs/github.svg", "file:///abs/github.svg", "image://icon/slack"].map(icon => Notification.compileRules([
                {
                    match: {
                        app: "^Slack$"
                    },
                    icon: icon,
                    badgeIcon: icon
                }
            ], "/home/me/.config/quickshell/kaizen/notification-rules.d/10-kaizen.jsonc")[0]).map(rule => [rule.icon, rule.badgeIcon]);
        compare(icons, [["file:///home/me/.config/quickshell/kaizen/notification-rules.d/../icons/github.svg", "file:///home/me/.config/quickshell/kaizen/notification-rules.d/../icons/github.svg"], ["file:///abs/github.svg", "file:///abs/github.svg"], ["file:///abs/github.svg", "file:///abs/github.svg"], ["image://icon/slack", "image://icon/slack"]]);
    }

    function test_notification_rules_files_concatenate_in_file_name_order_skipping_invalid_ones() {
        ignoreWarning(/^notifications: \/core\/b\.jsonc: skipping: SyntaxError/);
        ignoreWarning("notifications: /host/c.jsonc: dropping rules: not a list");
        ignoreWarning('notifications: /host/d.jsonc: dropping rule 0 {"match":{"app":"^D$"},"urgency":"loud"}: urgency: not one of low, normal, critical');
        const rules = Notification.rulesFrom([
            {
                path: "/host/d.jsonc",
                text: '[{"match": {"app": "^D$"}, "urgency": "loud"}, {"match": {"summary": "^E$"}, "border": "rose"}]'
            },
            {
                path: "/host/c.jsonc",
                text: "{}"
            },
            {
                path: "/core/a.jsonc",
                text: '// core\n[{"match": {"app": "^A$"}, "urgency": "critical",},]'
            },
            {
                path: "/core/b.jsonc",
                text: "[{"
            },
        ]);

        compare(rules.map(rule => ({
                    checks: rule.checks.map(check => check.field + "=" + check.pattern.source),
                    urgency: rule.urgency,
                    border: rule.border
                })), [
            {
                checks: ["app=^A$"],
                urgency: "critical",
                border: ""
            },
            {
                checks: ["summary=^E$"],
                urgency: "",
                border: "rose"
            },
        ]);
    }

    function test_notification_urgency_comes_from_the_first_matching_rule_with_one() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts-dev$"
                },
                urgency: "normal"
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " from Bot$"
                }
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " from Bot$"
                },
                urgency: "low"
            },
            {
                match: {
                    app: "^Slack$"
                },
                urgency: "critical"
            },
        ]);

        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] in #alerts-dev",
            urgency: 2
        }, rules), 1);
        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] from Bot",
            urgency: 2
        }, rules), 0);
        compare(Notification.urgencyOf({
            appName: "Slack",
            summary: "[x] in #general",
            urgency: 0
        }, rules), 2);
        compare(Notification.urgencyOf({
            appName: "Mail",
            urgency: 2
        }, rules), 2);
        compare(Notification.durationFor({
            appName: "Slack",
            summary: "[x] from Bot",
            urgency: 2,
            expireTimeout: 1
        }, 0, 2, rules), 5000);
    }

    function test_notification_dedup_comes_from_the_first_matching_rule_with_a_group() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Chromium$",
                    body: "^calendar\\.google\\.com\\n"
                },
                dedup: {
                    group: "calendar",
                    keep: true
                }
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " from Google Calendar$"
                },
                urgency: "critical"
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " from Google Calendar$"
                },
                dedup: {
                    group: "calendar",
                    keep: false
                }
            },
            {
                match: {
                    app: "^Slack$"
                },
                dedup: {
                    group: "slack",
                    keep: false
                }
            },
        ]);

        compare(Notification.dedupOf({
            appName: "Chromium",
            body: "calendar.google.com\n09:00 – 09:30"
        }, rules), {
            group: "calendar",
            keep: true
        });
        compare(Notification.dedupOf({
            appName: "Chromium",
            body: "mail.google.com\ncalendar.google.com"
        }, rules), null);
        compare(Notification.dedupOf({
            appName: "Slack",
            summary: "[x] from Google Calendar"
        }, rules), {
            group: "calendar",
            keep: false
        });
        compare(Notification.dedupOf({
            appName: "Slack",
            summary: "[x] in #general"
        }, rules), {
            group: "slack",
            keep: false
        });
        compare(Notification.dedupOf({
            appName: "Slack",
            summary: "[x] from Google Calendar"
        }), null);
    }

    function test_notification_collapse_is_the_same_object_for_every_toast_of_its_rule() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    body: "^Reviews assigned"
                },
                collapse: {
                    summary: null,
                    body: "Several"
                }
            },
            {
                match: {
                    app: "^Slack$"
                },
                collapse: null
            },
        ]);

        const first = Notification.ruleValue({
            appName: "Slack",
            body: "Reviews assigned to you on a"
        }, rules, "collapse");
        const second = Notification.ruleValue({
            appName: "Slack",
            body: "Reviews assigned to you on b"
        }, rules, "collapse");
        compare(first, {
            summary: null,
            body: "Several"
        });
        verify(first === second);
        compare(Notification.ruleValue({
            appName: "Slack",
            body: "Hi"
        }, rules, "collapse"), "");
    }

    function test_image_given_as_a_path_loads_as_a_file() {
        compare(Notification.imageSource("image://icon//tmp/x.png"), "file:///tmp/x.png");
        compare(Notification.imageSource("image://icon/dialog-information"), "image://icon/dialog-information");
        compare(Notification.imageSource("image://qsimage/1"), "image://qsimage/1");
        compare(Notification.imageSource(""), "");
        compare(Notification.imageSource(undefined), "");
    }

    function test_notification_badge_icon_comes_from_the_first_matching_rule_with_one() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^satty$"
                },
                badgeIcon: "/nix/store/x-satty.svg"
            },
        ]);

        compare(Notification.badgeIconOf({
            appName: "satty"
        }, rules), "file:///nix/store/x-satty.svg");
        compare(Notification.badgeIconOf({
            appName: "Slack"
        }, rules), "");
        compare(Notification.badgeIconOf({
            appName: "satty"
        }), "");
    }

    function test_notification_icon_comes_from_the_first_matching_rule_with_one() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " from Google Calendar$"
                },
                urgency: "critical",
                icon: null
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " from GitHub$"
                },
                icon: "/nix/store/x-github.svg"
            },
            {
                match: {
                    app: "^Slack$"
                },
                icon: "image://icon/slack"
            },
        ]);

        compare(Notification.iconOf({
            appName: "Slack",
            summary: "[x] from GitHub"
        }, rules), "file:///nix/store/x-github.svg");
        compare(Notification.iconOf({
            appName: "Slack",
            summary: "[x] from Google Calendar"
        }, rules), "image://icon/slack");
        compare(Notification.iconOf({
            appName: "Chromium",
            summary: "[x] from GitHub"
        }, rules), "");
        compare(Notification.iconOf({
            appName: "Slack",
            summary: "[x] from GitHub"
        }), "");
        compare(Notification.snapshotOf({
            appName: "Slack",
            summary: "[x] from GitHub",
            urgency: 1
        }, 123, rules), {
            app: "Slack",
            appIcon: "",
            summary: "[x] from GitHub",
            body: "",
            image: "",
            icon: "file:///nix/store/x-github.svg",
            badgeIcon: "",
            badgeEmoji: "",
            border: "",
            animation: "",
            actions: [],
            urgency: 1,
            timestamp: 123
        });
    }

    function test_notification_border_comes_from_the_first_matching_rule_with_one() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts$"
                },
                urgency: "critical",
                border: "rose",
                animation: "orbit"
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts-dev$"
                },
                urgency: "critical",
                border: "water"
            },
        ]);

        compare(Notification.ruleValue({
            appName: "Slack",
            summary: "[x] in #alerts"
        }, rules, "border"), "rose");
        compare(Notification.ruleValue({
            appName: "Slack",
            summary: "[x] in #alerts-dev"
        }, rules, "border"), "water");
        compare(Notification.ruleValue({
            appName: "Slack",
            summary: "[x] in #alerts-dev"
        }, rules, "animation"), "");
        compare(Notification.ruleValue({
            appName: "Slack",
            summary: "[x] in #general"
        }, rules, "border"), "");
        compare(Notification.ruleValue({
            appName: "Slack",
            summary: "[x] in #alerts"
        }, undefined, "border"), "");
        compare(Notification.snapshotOf({
            appName: "Slack",
            summary: "[x] in #alerts",
            urgency: 1
        }, 123, rules), {
            app: "Slack",
            appIcon: "",
            summary: "[x] in #alerts",
            body: "",
            image: "",
            icon: "",
            badgeIcon: "",
            badgeEmoji: "",
            border: "rose",
            animation: "orbit",
            actions: [],
            urgency: 2,
            timestamp: 123
        });
    }

    function test_notification_badge_emoji_comes_from_the_first_matching_rule_with_one() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Signal$",
                    summary: " Averpil$"
                },
                badgeEmoji: "❤️"
            },
        ]);

        compare(Notification.snapshotOf({
            appName: "Signal",
            summary: "Bob Averpil",
            image: "image://qsimage/1",
            urgency: 1
        }, 123, rules), {
            app: "Signal",
            appIcon: "",
            summary: "Bob Averpil",
            body: "",
            image: "image://qsimage/1",
            icon: "",
            badgeIcon: "",
            badgeEmoji: "❤️",
            border: "",
            animation: "",
            actions: [],
            urgency: 1,
            timestamp: 123
        });
    }

    function test_notification_heartbeat_beats_twice_then_rests() {
        const lub = Notification.heartbeat(150);
        const dub = Notification.heartbeat(450);
        const rest = Notification.heartbeat(1500);

        fuzzyCompare(lub, 1, 0.01);
        fuzzyCompare(dub, 0.6, 0.01);
        fuzzyCompare(rest, 0, 0.01);
        verify(Notification.heartbeat(2400 + 150) === lub);
    }

    function test_notification_glow_breathes_in_and_out() {
        fuzzyCompare(Notification.glow(0), 0, 0.001);
        fuzzyCompare(Notification.glow(1600), 1, 0.001);
        fuzzyCompare(Notification.glow(800), 0.5, 0.001);
        fuzzyCompare(Notification.glow(3200 + 1600), 1, 0.001);
    }

    function test_notification_glow_flares_on_arrival_then_settles() {
        verify(Notification.glowFlare(0) === 1);
        fuzzyCompare(Notification.glowFlare(750), 0.125, 0.001);
        verify(Notification.glowFlare(1500) === 0);
        verify(Notification.glowFlare(-1) === 0);
        verify(Notification.glowFlare(NaN) === 0);
    }

    function test_notification_lightning_strikes_flickers_then_fades() {
        verify(Notification.lightning(0) === 1);
        fuzzyCompare(Notification.lightning(80), 0.2, 0.001);
        verify(Notification.lightning(110) === 1);
        fuzzyCompare(Notification.lightning(305), 0.25, 0.001);
        verify(Notification.lightning(500) === 0);
        verify(Notification.lightning(2999) === 0);
        verify(Notification.lightning(3000 + 80) === Notification.lightning(80));
    }

    function test_notification_bolt_crosses_the_card_with_a_fork() {
        const bolt = Notification.bolt(196000000);
        const trunk = bolt.trunk;
        const fork = bolt.fork;

        compare(Notification.bolt(196000000), bolt);
        verify(trunk.length === 17);
        verify(trunk[0].x === 0);
        verify(trunk[16].x === 1);
        verify(fork.length === 5);
        verify(trunk.indexOf(fork[0]) >= 4 && trunk.indexOf(fork[0]) < 12);
        verify(fork[4].y === (fork[0].y < 0.5 ? 0.85 : 0.15));
        [trunk, fork].forEach(points => points.forEach((point, i) => {
                verify(point.y >= 0.15 && point.y <= 0.85);
                verify(i === 0 || point.x > points[i - 1].x);
            }));
    }

    function test_notification_scan_sweeps_then_rests() {
        verify(Notification.scan(0) === 0);
        verify(Notification.scan(800) === 0.5);
        fuzzyCompare(Notification.scan(400), 0.15625, 0.001);
        fuzzyCompare(Notification.scan(1599), 1, 0.001);
        verify(Notification.scan(1600) === -1);
        verify(Notification.scan(2999) === -1);
        verify(Notification.scan(3000 + 400) === Notification.scan(400));
    }

    function test_notification_scan_bytes_fill_rows_of_hex_pairs() {
        const bytes = Notification.scanBytes(42, 3, 4);
        const lines = bytes.split("\n");

        compare(Notification.scanBytes(42, 3, 4), bytes);
        verify(Notification.scanBytes(43, 3, 4) !== bytes);
        compare(lines.length, 3);
        lines.forEach(line => verify(/^[0-9a-f]{2}( [0-9a-f]{2}){3}$/.test(line)));
    }

    function test_notification_alarm_rattles_in_two_bursts() {
        verify(Notification.alarmRattle(0) === 0);
        fuzzyCompare(Notification.alarmRattle(100), 1, 0.001);
        fuzzyCompare(Notification.alarmRattle(140), -1, 0.001);
        verify(Notification.alarmRattle(600) === 0);
        fuzzyCompare(Notification.alarmRattle(800), 1, 0.001);
        verify(Notification.alarmRattle(1500) === 0);
        verify(Notification.alarmRattle(3000 + 100) === Notification.alarmRattle(100));
    }

    function test_notification_alarm_rings_after_each_burst() {
        verify(Notification.alarmRing(0, 0) === 0);
        fuzzyCompare(Notification.alarmRing(800, 0), 0.5, 0.001);
        verify(Notification.alarmRing(1600, 0) === -1);
        verify(Notification.alarmRing(600, 1) === -1);
        fuzzyCompare(Notification.alarmRing(1100, 1), 0.25, 0.001);
        verify(Notification.alarmRing(3000 + 800, 0) === Notification.alarmRing(800, 0));
    }

    function test_notification_icon_sources_preserve_schemes_and_normalize_paths() {
        compare(Notification.iconSource("/tmp/icon.png"), "file:///tmp/icon.png");
        compare(Notification.iconSource("file:///tmp/icon.png"), "file:///tmp/icon.png");
        compare(Notification.iconSource("image://icon/mail"), "image://icon/mail");
        compare(Notification.iconSource("mail"), "mail");
        compare(Notification.iconSource(null), "");
    }

    function test_notification_shortcodes_map_every_alias_to_its_emoji() {
        const emoji = [
            {
                emoji: "👍",
                name: "thumbs up",
                shortcodes: ["+1", "thumbsup"]
            },
            {
                emoji: "🪾",
                name: "leafless tree",
                shortcodes: []
            },
            {
                emoji: "🏻",
                name: null,
                shortcodes: ["skin-tone-2"]
            },
        ];
        compare(Notification.shortcodesFrom(emoji), {
            "+1": "👍",
            thumbsup: "👍",
            "skin-tone-2": "🏻"
        });
        compare(Notification.shortcodesFrom([]), {});
    }

    function test_notification_emojify_replaces_known_shortcodes_only() {
        const codes = {
            hammer_and_wrench: "🛠️",
            memo: "📝",
            "+1": "👍",
            "skin-tone-2": "🏻"
        };
        compare(Notification.emojify("Up next: :hammer_and_wrench::memo: Sprint :+1::skin-tone-2: :custom: 10:30:00", codes), "Up next: 🛠️📝 Sprint 👍🏻 :custom: 10:30:00");
    }

    function test_notification_duration_honors_urgency_residency_and_bounds() {
        const low = 0;
        const critical = 2;
        compare(Notification.durationFor({
            urgency: critical,
            expireTimeout: 1
        }, low, critical), 0);
        compare(Notification.durationFor({
            urgency: 1,
            resident: true
        }, low, critical), 0);
        compare(Notification.durationFor({
            urgency: low,
            expireTimeout: 1
        }, low, critical), 5000);
        compare(Notification.durationFor({
            urgency: 1,
            expireTimeout: 1
        }, low, critical), 8000);
        compare(Notification.durationFor({
            urgency: 1,
            expireTimeout: 99999
        }, low, critical), 30000);
        compare(Notification.durationFor({
            urgency: 1,
            expireTimeout: "invalid"
        }, low, critical), 8000);
        compare(Notification.durationFor({
            urgency: 1,
            expireTimeout: 0
        }, low, critical), 0);
        compare(Notification.durationFor({
            urgency: 1,
            expireTimeout: -1
        }, low, critical), 8000);
    }

    function test_notification_capture_keeps_actions_and_hints_unprocessed() {
        compare(Notification.captureOf({
            id: 7,
            appName: "Slack",
            desktopEntry: "slack",
            summary: ":tada: hi",
            urgency: 1,
            expireTimeout: -1,
            actions: [
                {
                    identifier: "default",
                    text: "Open"
                }
            ],
            hints: {
                "sender-pid": 42
            }
        }, 123), {
            timestamp: 123,
            id: 7,
            app: "Slack",
            desktopEntry: "slack",
            appIcon: "",
            summary: ":tada: hi",
            body: "",
            image: "",
            urgency: 1,
            expireTimeout: -1,
            resident: false,
            transient: false,
            actions: [
                {
                    identifier: "default",
                    text: "Open"
                }
            ],
            hints: {
                "sender-pid": 42
            }
        });
    }

    function test_notification_app_id_prefers_the_desktop_entry() {
        compare(Notification.appIdOf({
            desktopEntry: "slack",
            appName: "Slack"
        }), "slack");
        compare(Notification.appIdOf({
            desktopEntry: "slack.desktop",
            appName: "Slack"
        }), "slack");
        compare(Notification.appIdOf({
            desktopEntry: "",
            appName: "Signal"
        }), "Signal");
        compare(Notification.appIdOf({}), "");
    }

    function test_notification_focus_pattern_is_the_matching_rules_else_the_apps_own_id() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " from Google Calendar$"
                },
                focus: "^chrome-calendar"
            },
            {
                match: {
                    app: "^Slack$"
                }
            },
        ]);

        compare(Notification.focusPatternOf({
            appName: "Slack",
            desktopEntry: "slack",
            summary: "[x] from Google Calendar"
        }, rules), "^chrome-calendar");
        compare(Notification.focusPatternOf({
            appName: "Slack",
            desktopEntry: "slack",
            summary: "[x] from Egil"
        }, rules), "(?i)^slack$");
        compare(Notification.focusPatternOf({
            appName: "Mail",
            desktopEntry: "org.a.b"
        }, rules), "(?i)^org\\.a\\.b$");
        compare(Notification.focusPatternOf({}, rules), "");
    }

    function test_notification_buttons_skip_the_default_action() {
        const open = {
            identifier: "default",
            text: "Open"
        };
        const reply = {
            identifier: "reply",
            text: "Reply"
        };
        const mute = {
            identifier: "mute",
            text: "Mute"
        };
        compare(Notification.buttons([open, reply, mute]), [reply, mute]);
        compare(Notification.buttons([open]), []);
        compare(Notification.buttons(null), []);
    }

    function test_notification_actions_come_from_the_first_matching_rule_with_any() {
        const rules = Notification.compileRules([
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts$"
                },
                border: "rose",
                actions: []
            },
            {
                match: {
                    app: "^Slack$",
                    summary: " in #?alerts"
                },
                actions: [
                    {
                        label: "Escalate",
                        command: ["escalate"],
                        env: {
                            TEAM: "ops"
                        }
                    }
                ]
            },
            {
                match: {
                    app: "^Slack$"
                },
                actions: [
                    {
                        label: "Log",
                        command: ["log"]
                    }
                ]
            },
        ]);
        const escalate = {
            text: "Escalate",
            command: ["escalate"],
            env: {
                TEAM: "ops"
            }
        };

        compare(Notification.actionsOf({
            appName: "Slack",
            summary: "[x] in #alerts"
        }, rules), [escalate]);
        compare(Notification.actionsOf({
            appName: "Slack",
            summary: "[x] in #general"
        }, rules), [
            {
                text: "Log",
                command: ["log"],
                env: {}
            }
        ]);
        compare(Notification.actionsOf({
            appName: "Mail",
            summary: "[x] in #alerts"
        }, rules), []);
        compare(Notification.actionsOf({
            appName: "Slack",
            summary: "[x] in #alerts"
        }), []);
        compare(Notification.buttons([
            {
                identifier: "default",
                text: "Open"
            },
            {
                identifier: "reply",
                text: "Reply"
            }
        ], [escalate]), [
            {
                identifier: "reply",
                text: "Reply"
            },
            escalate]);
    }

    function test_notification_action_commands_carry_the_notification_and_the_actions_variables() {
        const record = {
            app: "Slack",
            summary: "[x] in #alerts",
            body: "a\nb"
        };
        const action = {
            text: "Escalate",
            command: ["escalate"],
            env: {
                TEAM: "ops"
            }
        };

        compare(Notification.commandOf(record, action), ["env", "NOTIFICATION_APP=Slack", "NOTIFICATION_SUMMARY=[x] in #alerts", "NOTIFICATION_BODY=a\nb", "TEAM=ops", "escalate",]);
    }
}
