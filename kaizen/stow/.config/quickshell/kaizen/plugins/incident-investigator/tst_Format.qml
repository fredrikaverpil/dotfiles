import QtQuick
import QtTest
import "Format.js" as Format

TestCase {
    name: "Format"

    function test_name_data() {
        return [
            {
                tag: "title",
                item: {
                    title: "Spanner abort",
                    traceId: "4f9d",
                    startedAt: 1
                },
                want: "Spanner abort"
            },
            {
                tag: "trace",
                item: {
                    title: "",
                    traceId: "4f9d",
                    startedAt: 1
                },
                want: "4f9d"
            },
            {
                tag: "started",
                item: {
                    title: "",
                    traceId: "",
                    startedAt: new Date(2026, 9, 1, 22, 28).getTime()
                },
                want: "2026-10-01 22:28"
            },
            {
                tag: "draft",
                item: {
                    traceId: "",
                    startedAt: 0
                },
                want: "New investigation"
            },
        ];
    }

    function test_name(data) {
        const got = Format.name(data.item);

        compare(got, data.want);
    }

    function test_projects_data() {
        return [
            {
                tag: "none",
                item: {
                    projects: [],
                    anyProject: false
                },
                want: ""
            },
            {
                tag: "projects",
                item: {
                    projects: ["p-dev", "p-prod"],
                    anyProject: false
                },
                want: "p-dev, p-prod"
            },
            {
                tag: "any project",
                item: {
                    projects: [],
                    anyProject: true
                },
                want: "any project"
            },
            {
                tag: "projects and any",
                item: {
                    projects: ["p-dev"],
                    anyProject: true
                },
                want: "p-dev, any"
            }
        ];
    }

    function test_projects(data) {
        const got = Format.projects(data.item);

        compare(got, data.want);
    }

    function test_matches_data() {
        const item = {
            title: "Spanner abort",
            traceId: "4f9d",
            projects: ["p-dev"],
            notes: "",
            error: "",
            alert: {
                app: "Slack",
                summary: "Error Log Alert",
                body: "Alert body"
            },
            messages: [
                {
                    kind: "user",
                    text: "Investigate"
                },
                {
                    kind: "tools",
                    commands: ["gcloud logging read x"]
                }
            ]
        };
        return [
            {
                tag: "empty",
                item: item,
                query: "",
                want: true
            },
            {
                tag: "trace",
                item: item,
                query: "4F9D",
                want: true
            },
            {
                tag: "alert",
                item: item,
                query: "alert body",
                want: true
            },
            {
                tag: "command",
                item: item,
                query: "LOGGING READ X",
                want: true
            },
            {
                tag: "none",
                item: item,
                query: "nope",
                want: false
            },
        ];
    }

    function test_matches(data) {
        const got = Format.matches(data.item, data.query);

        compare(got, data.want);
    }

    function test_blocks_split_headings_and_fences() {
        const markdown = "Intro\n\n## Likely root cause\n\nText\n```sh\n# a comment\nls\n```\nAfter\n~~~\nopen";

        const blocks = Format.blocks(markdown);

        compare(blocks, [
            {
                heading: false,
                code: false,
                text: "Intro\n"
            },
            {
                heading: true,
                code: false,
                text: "Likely root cause"
            },
            {
                heading: false,
                code: false,
                text: "\nText"
            },
            {
                heading: false,
                code: true,
                text: "# a comment\nls"
            },
            {
                heading: false,
                code: false,
                text: "After"
            },
            {
                heading: false,
                code: true,
                text: "open"
            },
        ]);
    }

    function test_inline_code_is_coloured_and_literal() {
        const markdown = "Trace `a*b_<i>&` in ``x`y`` and **bold** `🔥`";

        const html = Format.literals(markdown, "#6099C0");

        compare(html, 'Trace <span style="color:#6099C0">a&#42;b&#95;&#60;i&#62;&#38;</span>' + ' in <span style="color:#6099C0">x&#96;y</span> and **bold** <span style="color:#6099C0">🔥</span>');
    }

    function test_links_are_clickable_and_coloured() {
        const markdown = "Hit [the error](https://x.dev/a?b=1&c=2) twice";

        const html = Format.literals(markdown, "#6099C0");

        compare(html, 'Hit <a href="https://x.dev/a?b=1&amp;c=2"><span style="color:#6099C0">the error</span></a> twice');
    }

    function test_urls_are_coloured_and_not_linked() {
        const markdown = "See https://x.dev/a_b?c=1&d=2. And `https://y.dev`";

        const html = Format.literals(markdown, "#6099C0");

        compare(html, 'See <span style="color:#6099C0">https&#58;&#47;&#47;x&#46;dev&#47;a&#95;b&#63;c&#61;1&#38;d&#61;2</span>.' + ' And <span style="color:#6099C0">https&#58;&#47;&#47;y&#46;dev</span>');
    }

    function test_literals_lead_items_with_zero_width_space_data() {
        const span = '<span style="color:#6099C0">x</span>';
        return [
            {
                tag: "bullet",
                markdown: "- `x` a\n- b",
                want: "- ​" + span + " a\n- b"
            },
            {
                tag: "ordered",
                markdown: "Intro\n2. `x` a",
                want: "Intro\n2. ​" + span + " a"
            },
            {
                tag: "nested in quote",
                markdown: "> - `x`",
                want: "> - ​" + span
            },
            {
                tag: "link",
                markdown: "* [x](https://x.dev) a",
                want: '* ​<a href="https://x.dev">' + span + "</a> a"
            },
            {
                tag: "paragraph start",
                markdown: "`x` a",
                want: span + " a"
            },
            {
                tag: "mid item",
                markdown: "- a `x`",
                want: "- a " + span
            },
        ];
    }

    function test_literals_lead_items_with_zero_width_space(data) {
        const got = Format.literals(data.markdown, "#6099C0");

        compare(got, data.want);
    }

    function test_html_data() {
        return [
            {
                tag: "report",
                markdown: "# Auth fails\n\nLogins **failed** for `svc`.\n\n## Evidence\n\n- [first error](https://x.dev/?a=1&b=2) at 10:00\n- retry *passed*\n",
                want: "<h1>Auth fails</h1>\n<p>Logins <strong>failed</strong> for <code>svc</code>.</p>\n<h2>Evidence</h2>\n" + '<ul><li>\n<a href="https://x.dev/?a=1&amp;b=2">first error</a> at 10:00\n</li><li>\nretry <em>passed</em>\n</li></ul>'
            },
            {
                tag: "paragraph lines join",
                markdown: "one\ntwo\n\nthree",
                want: "<p>one two</p>\n<p>three</p>"
            },
            {
                tag: "nested and ordered lists",
                markdown: "1. a\n   - b\n   - c\n2. d\n\nafter",
                want: "<ol><li>\na\n<ul><li>\nb\n</li><li>\nc\n</li></ul>\n</li><li>\nd\n</li></ol>\n<p>after</p>"
            },
            {
                tag: "list item continues",
                markdown: "- a\n  more",
                want: "<ul><li>\na more\n</li></ul>"
            },
            {
                tag: "list kind changes",
                markdown: "- a\n1. b",
                want: "<ul><li>\na\n</li></ul>\n<ol><li>\nb\n</li></ol>"
            },
            {
                tag: "fence keeps markdown and escapes html",
                markdown: "```text\n**x** <b> & `y`\n\n- z\n```\nafter",
                want: "<pre><code>**x** &lt;b&gt; &amp; `y`\n\n- z</code></pre>\n<p>after</p>"
            },
            {
                tag: "unclosed fence runs to the end",
                markdown: "~~~\nx",
                want: "<pre><code>x</code></pre>"
            },
            {
                tag: "table",
                markdown: "| Time | What |\n|---|:---:|\n| 10:00 | `err` |\n| 10:05 | ok |\n\nafter",
                want: "<table>\n<thead><tr><th>Time</th><th>What</th></tr></thead>\n<tbody>\n<tr><td>10:00</td><td><code>err</code></td></tr>\n<tr><td>10:05</td><td>ok</td></tr>\n</tbody>\n</table>\n<p>after</p>"
            },
            {
                tag: "inline code and links stay literal",
                markdown: "`**a** <i>` and [x_*y*](https://x.dev/a_b) and https://y.dev/c?d=1&e=2.",
                want: '<p><code>**a** &lt;i&gt;</code> and <a href="https://x.dev/a_b">x_*y*</a> and <a href="https://y.dev/c?d=1&amp;e=2">https://y.dev/c?d=1&amp;e=2</a>.</p>'
            },
            {
                tag: "emphasis needs no inner space",
                markdown: "a * b * c and 2*3*4 and snake_case_name",
                want: "<p>a * b * c and 2*3*4 and snake_case_name</p>"
            },
            {
                tag: "heading closes a list",
                markdown: "- a\n## B",
                want: "<ul><li>\na\n</li></ul>\n<h2>B</h2>"
            },
            {
                tag: "empty",
                markdown: "",
                want: ""
            }
        ];
    }

    function test_html(data) {
        const got = Format.html(data.markdown);

        compare(got, data.want);
    }
}
