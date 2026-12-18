package main

import (
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"gotest.tools/v3/assert"

	"investigate/internal/claude"
)

func TestCombine(t *testing.T) {
	items := func() map[string]*Investigation {
		return map[string]*Investigation{
			"aaaaaa": {
				ID: "aaaaaa", Status: "done", Projects: []string{"p-prod"}, Title: "Spanner abort", Tag: "prod",
				Messages: []claude.Message{
					{Kind: "user", Text: "Investigate."},
					{Kind: "assistant", Text: "Root cause A; see the report."},
					{Kind: "report", Text: "# Spanner abort\n\nRoot cause A."},
					{Kind: "user", Text: "Why?"},
					{Kind: "assistant", Text: "Because."},
				},
				Entities: []claude.Entity{{Kind: "user", ID: "alice", Count: 2}, {Kind: "organization", ID: "org1", Count: 1}},
			},
			"bbbbbb": {
				ID: "bbbbbb", Status: "failed", Projects: []string{"q-prod", "p-prod"}, TraceID: "t1", Tag: "dev",
				Messages: []claude.Message{{Kind: "assistant", Text: "Root cause B."}},
				Entities: []claude.Entity{{Kind: "user", ID: "alice", Count: 1}, {Kind: "user", ID: "bob", Count: 5}},
			},
			"cccccc": {ID: "cccccc", Status: "running"},
		}
	}
	for _, tt := range []struct {
		name    string
		ids     []string
		want    *Investigation
		wantErr string
	}{
		{
			name: "alerts and reports, or else last answers, become the notes, the first tag and the entities are kept",
			ids:  []string{"aaaaaa", "bbbbbb"},
			want: &Investigation{
				Status:   "draft",
				Tag:      "prod",
				Projects: []string{"p-prod", "q-prod"},
				Notes: "Combine these earlier investigations of projects p-prod, q-prod and investigate further: " +
					"find what connects them, and what the earlier ones missed.\n\n" +
					"### Investigation aaaaaa: Spanner abort\n\nProjects: p-prod\n\n" +
					"Report:\n# Spanner abort\n\nRoot cause A.\n\n\n" +
					"### Investigation bbbbbb: \n\nProjects: q-prod, p-prod\nTrace id: t1\n\nReport:\nRoot cause B.\n",
				Messages: []claude.Message{},
				Entities: []claude.Entity{
					{Kind: "user", ID: "bob", Count: 5},
					{Kind: "user", ID: "alice", Count: 3},
					{Kind: "organization", ID: "org1", Count: 1},
				},
				Combined: []string{"aaaaaa", "bbbbbb"},
			},
		},
		{name: "one", ids: []string{"aaaaaa"}, wantErr: "at least two"},
		{name: "a running one", ids: []string{"aaaaaa", "cccccc"}, wantErr: "running"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{logger: slog.New(slog.NewTextHandler(io.Discard, nil)), state: t.TempDir(), items: items()}

			id, err := d.combine(tt.ids)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
				return
			}
			assert.NilError(t, err)
			got := d.items[id]
			got.ID, got.CreatedAt = "", 0
			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestWriteReport(t *testing.T) {
	for _, tt := range []struct {
		name     string
		messages []claude.Message
		want     string
	}{
		{name: "no report writes the seed", messages: []claude.Message{{Kind: "user", Text: "Investigate."}}, want: reportSeed},
		{
			name: "the latest report",
			messages: []claude.Message{
				{Kind: "report", Text: "# A\n\nOld."},
				{Kind: "user", Text: "Why?"},
				{Kind: "report", Text: "# A\n\nNew."},
				{Kind: "assistant", Text: "Updated."},
			},
			want: "# A\n\nNew.",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{state: t.TempDir()}
			inv := &Investigation{ID: "aaaaaa", Messages: tt.messages}

			err := d.writeReport(inv)

			assert.NilError(t, err)
			got, err := os.ReadFile(filepath.Join(d.state, "aaaaaa", reportFile))
			assert.NilError(t, err)
			assert.Equal(t, string(got), tt.want)
		})
	}
}

func TestSnapshot(t *testing.T) {
	const missing = "\x00"
	for _, tt := range []struct {
		name     string
		file     string
		messages []claude.Message
		want     *Investigation
	}{
		{
			name:     "a changed report is appended and names the title",
			file:     "# Spanner abort\n\nRoot cause.",
			messages: []claude.Message{{Kind: "assistant", Text: "Done."}},
			want: &Investigation{
				ID: "aaaaaa", Title: "Spanner abort",
				Messages: []claude.Message{
					{Kind: "assistant", Text: "Done."},
					{Kind: "report", Text: "# Spanner abort\n\nRoot cause."},
				},
			},
		},
		{
			name:     "a report without a heading keeps the title",
			file:     "Root cause.",
			messages: []claude.Message{},
			want: &Investigation{
				ID: "aaaaaa", Title: "Old",
				Messages: []claude.Message{{Kind: "report", Text: "Root cause."}},
			},
		},
		{
			name:     "an unchanged report",
			file:     "# A\n\nSame.",
			messages: []claude.Message{{Kind: "report", Text: "# A\n\nSame."}, {Kind: "assistant", Text: "No change."}},
			want: &Investigation{
				ID: "aaaaaa", Title: "Old",
				Messages: []claude.Message{{Kind: "report", Text: "# A\n\nSame."}, {Kind: "assistant", Text: "No change."}},
			},
		},
		{
			name: "the seed",
			file: reportSeed,
			want: &Investigation{ID: "aaaaaa", Title: "Old"},
		},
		{
			name: "an emptied report",
			file: " \n",
			want: &Investigation{ID: "aaaaaa", Title: "Old"},
		},
		{
			name: "no report",
			file: missing,
			want: &Investigation{ID: "aaaaaa", Title: "Old"},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{state: t.TempDir()}
			if tt.file != missing {
				assert.NilError(t, os.MkdirAll(filepath.Join(d.state, "aaaaaa"), 0o700))
				assert.NilError(t, os.WriteFile(filepath.Join(d.state, "aaaaaa", reportFile), []byte(tt.file), 0o600))
			}
			inv := &Investigation{ID: "aaaaaa", Title: "Old", Messages: tt.messages}

			err := d.snapshot(inv)

			assert.NilError(t, err)
			assert.DeepEqual(t, inv, tt.want)
		})
	}
}

func TestDraft(t *testing.T) {
	const link = "https://console.cloud.google.com/monitoring/alerting/alerts/0.abc?project=p-dev"
	const body = "Fired {project_id=my-project-dev}\nView alert"
	for _, tt := range []struct {
		name    string
		req     request
		want    *Investigation
		wantErr string
	}{
		{
			name: "an alert's link becomes the notes and its project the project",
			req:  request{Verb: "draft", Tag: "dev", Alert: &Alert{App: "Slack", Body: "<" + link + "|View alert>"}},
			want: &Investigation{
				Status: "draft", Tag: "dev", Projects: []string{"p-dev"}, Notes: link,
				Alert:    &Alert{App: "Slack", Body: "<" + link + "|View alert>"},
				Messages: []claude.Message{}, Entities: []claude.Entity{},
			},
		},
		{
			name: "an alert without a link becomes the notes and its projects the projects",
			req:  request{Verb: "draft", Tag: "dev", Alert: &Alert{App: "Slack", Body: body}},
			want: &Investigation{
				Status: "draft", Tag: "dev", Projects: []string{"my-project-dev"}, Notes: body,
				Alert:    &Alert{App: "Slack", Body: body},
				Messages: []claude.Message{}, Entities: []claude.Entity{},
			},
		},
		{
			name: "empty",
			req:  request{Verb: "draft"},
			want: &Investigation{
				Status: "draft", Projects: []string{}, Messages: []claude.Message{}, Entities: []claude.Entity{},
			},
		},
		{
			name:    "a tag that is not configured",
			req:     request{Verb: "draft", Tag: "staging"},
			wantErr: `tag "staging": want one of dev`,
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{
				config: config{
					tags:            []Tag{{"dev", "water"}},
					projectPatterns: []*regexp.Regexp{regexp.MustCompile(`project_id=([\w-]+)`)},
				},
				state: t.TempDir(),
				items: map[string]*Investigation{},
			}

			id, err := d.draft(tt.req)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
				return
			}
			assert.NilError(t, err)
			got := d.items[id]
			got.ID, got.CreatedAt = "", 0
			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestEdit(t *testing.T) {
	for _, tt := range []struct {
		name    string
		req     request
		want    *Investigation
		wantErr string
	}{
		{
			name: "fields are stored as typed, projects cleaned",
			req:  request{Tag: "prod", Projects: []string{" a ", "", "a", "b"}, TraceID: " t ", Notes: "n"},
			want: &Investigation{
				ID: "aaaaaa", Status: "draft", Tag: "prod", Projects: []string{"a", "b"}, TraceID: " t ", Notes: "n",
			},
		},
		{
			name: "no tag",
			req:  request{Projects: []string{"a"}},
			want: &Investigation{ID: "aaaaaa", Status: "draft", Projects: []string{"a"}},
		},
		{
			name: "any project",
			req:  request{AnyProject: true},
			want: &Investigation{ID: "aaaaaa", Status: "draft", Projects: []string{}, AnyProject: true},
		},
		{
			name:    "a tag that is not configured",
			req:     request{Tag: "staging"},
			want:    &Investigation{ID: "aaaaaa", Status: "draft", Tag: "dev"},
			wantErr: "want one of dev, prod",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{
				tags:  []Tag{{"dev", "water"}, {"prod", "rose"}},
				state: t.TempDir(),
				items: map[string]*Investigation{"aaaaaa": {ID: "aaaaaa", Status: "draft", Tag: "dev"}},
			}

			err := d.edit(d.items["aaaaaa"], tt.req)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
			} else {
				assert.NilError(t, err)
			}
			assert.DeepEqual(t, d.items["aaaaaa"], tt.want)
		})
	}
}

func TestStartPrompt(t *testing.T) {
	for _, tt := range []struct {
		name       string
		projects   []string
		anyProject bool
		traceID    string
		notes      string
		want       string
	}{
		{
			name:     "projects",
			projects: []string{"a", "b"},
			want:     "Investigate `a`, `b`.",
		},
		{
			name:     "trace and notes",
			projects: []string{"a"},
			traceID:  "t",
			notes:    "n",
			want:     "Investigate trace `t` in `a`.\n\nn",
		},
		{
			name:       "projects and any project",
			projects:   []string{"a"},
			anyProject: true,
			notes:      "n",
			want: "Investigate `a`. Any GCP project is in scope: follow the evidence into whichever projects it " +
				"points to.\n\nn",
		},
		{
			name:       "any project and trace",
			anyProject: true,
			traceID:    "t",
			want: "Investigate trace `t`. Any GCP project is in scope: follow the evidence into whichever projects " +
				"it points to.",
		},
		{
			name:       "any project",
			anyProject: true,
			notes:      "n",
			want: "Investigate. Any GCP project is in scope: follow the evidence into whichever projects it points " +
				"to.\n\nn",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got := startPrompt(tt.projects, tt.anyProject, tt.traceID, tt.notes)

			assert.Equal(t, got, tt.want)
		})
	}
}

func TestRetag(t *testing.T) {
	for _, tt := range []struct {
		name    string
		tag     string
		want    *Investigation
		wantErr string
	}{
		{
			name: "a finished investigation",
			tag:  "prod",
			want: &Investigation{ID: "aaaaaa", Status: "done", Tag: "prod"},
		},
		{
			name: "clears the tag",
			want: &Investigation{ID: "aaaaaa", Status: "done"},
		},
		{
			name:    "a tag that is not configured",
			tag:     "staging",
			want:    &Investigation{ID: "aaaaaa", Status: "done", Tag: "dev"},
			wantErr: "want one of dev, prod",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{
				tags:  []Tag{{"dev", "water"}, {"prod", "rose"}},
				state: t.TempDir(),
				items: map[string]*Investigation{"aaaaaa": {ID: "aaaaaa", Status: "done", Tag: "dev"}},
			}

			err := d.retag(d.items["aaaaaa"], tt.tag)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
			} else {
				assert.NilError(t, err)
			}
			assert.DeepEqual(t, d.items["aaaaaa"], tt.want)
		})
	}
}

func TestLoad(t *testing.T) {
	for _, tt := range []struct {
		name         string
		files        map[string]any
		want         map[string]*Investigation
		wantSettings settings
	}{
		{
			name: "older fields move to the current ones",
			files: map[string]any{
				"aaaaaa/investigation.json": map[string]any{
					"id": "aaaaaa", "status": "done", "project": "p-prod", "envHint": "prod",
				},
				"bbbbbb/investigation.json": map[string]any{"id": "bbbbbb", "status": "draft"},
			},
			want: map[string]*Investigation{
				"aaaaaa": {ID: "aaaaaa", Status: "done", Projects: []string{"p-prod"}, Tag: "prod"},
				"bbbbbb": {ID: "bbbbbb", Status: "draft", Projects: []string{}},
			},
			wantSettings: settings{"claude-sonnet-5-5", "high", []Tag{{"prod", "rose"}}},
		},
		{
			name: "runs before models were recorded used the defaults, and settings keep what is set",
			files: map[string]any{
				"settings.json":             map[string]any{"model": "claude-opus-5-5", "tags": []Tag{{"old", "leaf"}}},
				"aaaaaa/investigation.json": map[string]any{"id": "aaaaaa", "status": "done", "sessionId": "s"},
			},
			want: map[string]*Investigation{
				"aaaaaa": {
					ID: "aaaaaa", Status: "done", SessionID: "s", Projects: []string{},
					Model: "claude-sonnet-5-5", Effort: "high",
				},
			},
			wantSettings: settings{"claude-opus-5-5", "high", []Tag{{"prod", "rose"}}},
		},
		{
			name: "the first answer with a heading becomes the report of an investigation without one",
			files: map[string]any{
				"aaaaaa/investigation.json": map[string]any{
					"id": "aaaaaa", "status": "done", "projects": []string{},
					"messages": []claude.Message{
						{Kind: "user", Text: "Investigate."},
						{Kind: "assistant", Text: "Searching."},
						{Kind: "assistant", Text: "# Spanner abort\n\nRoot cause."},
						{Kind: "user", Text: "Why?"},
						{Kind: "assistant", Text: "# Because\n\nIt aborted."},
					},
				},
				"bbbbbb/investigation.json": map[string]any{
					"id": "bbbbbb", "status": "done", "projects": []string{},
					"messages": []claude.Message{
						{Kind: "assistant", Text: "# Old\n\nOld."},
						{Kind: "report", Text: "# New\n\nNew."},
					},
				},
			},
			want: map[string]*Investigation{
				"aaaaaa": {
					ID: "aaaaaa", Status: "done", Projects: []string{},
					Messages: []claude.Message{
						{Kind: "user", Text: "Investigate."},
						{Kind: "assistant", Text: "Searching."},
						{Kind: "assistant", Text: "# Spanner abort\n\nRoot cause."},
						{Kind: "report", Text: "# Spanner abort\n\nRoot cause."},
						{Kind: "user", Text: "Why?"},
						{Kind: "assistant", Text: "# Because\n\nIt aborted."},
					},
				},
				"bbbbbb": {
					ID: "bbbbbb", Status: "done", Projects: []string{},
					Messages: []claude.Message{
						{Kind: "assistant", Text: "# Old\n\nOld."},
						{Kind: "report", Text: "# New\n\nNew."},
					},
				},
			},
			wantSettings: settings{"claude-sonnet-5-5", "high", []Tag{{"prod", "rose"}}},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			state := t.TempDir()
			for path, v := range tt.files {
				assert.NilError(t, writeJSON(filepath.Join(state, path), v))
			}
			d := &daemon{
				tags:   []Tag{{"prod", "rose"}},
				logger: slog.New(slog.NewTextHandler(io.Discard, nil)),
				state:  state,
				items:  map[string]*Investigation{},
			}

			err := d.load()

			assert.NilError(t, err)
			assert.DeepEqual(t, d.items, tt.want)
			assert.DeepEqual(t, d.settings, tt.wantSettings)
			var written settings
			assert.NilError(t, readJSON(filepath.Join(state, "settings.json"), &written))
			assert.DeepEqual(t, written, tt.wantSettings)
		})
	}
}

func TestSetSettings(t *testing.T) {
	tags := []Tag{{"prod", "rose"}}
	for _, tt := range []struct {
		name    string
		req     request
		want    settings
		wantErr string
	}{
		{name: "both", req: request{Model: "claude-opus-5-5", Effort: "max"}, want: settings{"claude-opus-5-5", "max", tags}},
		{name: "omitted ones are kept", req: request{Effort: "low"}, want: settings{"claude-sonnet-5-5", "low", tags}},
		{
			name:    "unknown model",
			req:     request{Model: "gpt"},
			want:    settings{"claude-sonnet-5-5", "high", tags},
			wantErr: "want one of",
		},
		{
			name:    "unknown effort",
			req:     request{Effort: "ultra"},
			want:    settings{"claude-sonnet-5-5", "high", tags},
			wantErr: "want one of",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{state: t.TempDir(), settings: settings{"claude-sonnet-5-5", "high", tags}}

			err := d.setSettings(tt.req)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
			} else {
				assert.NilError(t, err)
			}
			assert.DeepEqual(t, d.settings, tt.want)
		})
	}
}

func TestEditProjects(t *testing.T) {
	for _, tt := range []struct {
		name     string
		op       string
		projects []string
		want     []string
		wantErr  string
	}{
		{name: "add a new one first", op: "add", projects: []string{" c "}, want: []string{"c", "a", "b"}},
		{name: "add moves a known one first", op: "add", projects: []string{"b"}, want: []string{"b", "a"}},
		{name: "remove", op: "remove", projects: []string{"a"}, want: []string{"b"}},
		{name: "rename in place", op: "rename", projects: []string{"b", " c "}, want: []string{"a", "c"}},
		{name: "rename to itself", op: "rename", projects: []string{"a", "a"}, want: []string{"a", "b"}},
		{
			name:     "remove an unknown one",
			op:       "remove",
			projects: []string{"c"},
			want:     []string{"a", "b"},
			wantErr:  `no project "c"`,
		},
		{
			name:     "rename to a known one",
			op:       "rename",
			projects: []string{"a", "b"},
			want:     []string{"a", "b"},
			wantErr:  `project "b" exists`,
		},
		{
			name:     "an empty id",
			op:       "rename",
			projects: []string{"a", " "},
			want:     []string{"a", "b"},
			wantErr:  "a project id is empty",
		},
		{
			name:     "too few ids",
			op:       "rename",
			projects: []string{"a"},
			want:     []string{"a", "b"},
			wantErr:  "want 2 project ids, got 1",
		},
		{
			name:     "unknown op",
			op:       "edit",
			projects: []string{"a"},
			want:     []string{"a", "b"},
			wantErr:  "want add, remove or rename",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{state: t.TempDir(), projects: []string{"a", "b"}}

			err := d.editProjects(tt.op, tt.projects)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
				assert.DeepEqual(t, d.projects, tt.want)
				return
			}
			assert.NilError(t, err)
			var got []string
			assert.NilError(t, readJSON(filepath.Join(d.state, "projects.json"), &got))
			assert.DeepEqual(t, got, tt.want)
			assert.DeepEqual(t, d.projects, tt.want)
		})
	}
}

func TestSourcesNote(t *testing.T) {
	for _, tt := range []struct {
		name       string
		sourceDirs []string
		want       string
	}{
		{name: "none", want: ""},
		{name: "one", sourceDirs: []string{"/src/a"}, want: "\n\nSource repositories are cloned under `/src/a`."},
		{
			name:       "several",
			sourceDirs: []string{"/src/a", "/src/b"},
			want:       "\n\nSource repositories are cloned under `/src/a`, `/src/b`.",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			d := &daemon{sourceDirs: tt.sourceDirs}

			got := d.sourcesNote()

			assert.Equal(t, got, tt.want)
		})
	}
}

func TestInstructions(t *testing.T) {
	dir := t.TempDir()
	assert.NilError(t, os.WriteFile(filepath.Join(dir, "base.md"), []byte("# Base\n\nRead only.\n"), 0o600))
	assert.NilError(t, os.WriteFile(filepath.Join(dir, "org.md"), []byte("\nImages are ours.\n"), 0o600))
	for _, tt := range []struct {
		name    string
		files   []string
		want    string
		wantErr string
	}{
		{name: "none", want: ""},
		{name: "joined in order", files: []string{"base.md", "org.md"}, want: "# Base\n\nRead only.\n\nImages are ours."},
		{name: "a missing file", files: []string{"base.md", "gone.md"}, wantErr: "gone.md"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var files []string
			for _, f := range tt.files {
				files = append(files, filepath.Join(dir, f))
			}
			d := &daemon{instructionFiles: files}

			got, err := d.instructions()

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
			} else {
				assert.NilError(t, err)
			}
			assert.Equal(t, got, tt.want)
		})
	}
}

func TestReadConfig(t *testing.T) {
	t.Setenv("HOME", "/home/me")
	type pattern struct{ Kind, Regex string }
	type result struct {
		ClaudeConfigDir  string
		SourceDirs       []string
		InstructionFiles []string
		Tags             []Tag
		Patterns         []pattern
		ProjectPatterns  []string
		Plugins          []string
		MCPTools         []string
	}
	builtIn := []pattern{
		{"user", `\busers/([A-Za-z0-9][A-Za-z0-9_.|@~-]*)`},
		{"organization", `\borganizations/([A-Za-z0-9][A-Za-z0-9_.|~-]*)`},
	}
	for _, tt := range []struct {
		name    string
		file    string
		want    result
		wantErr string
	}{
		{
			name: "every field, in JSONC",
			file: `{
				// The work profile.
				"claudeConfigDir": "~/.claude-work",
				"sourceDirs": ["~/code", "/srv/code"],
				"instructionFiles": ["/etc/org.md",],
				"tags": [{"name": "prod", "color": "rose"}],
				"entityPatterns": [{"kind": "user", "regex": "member_id=(\\w+)"}],
				"projectPatterns": ["project_id=([\\w-]+)"],
				"plugins": ["incident-io@claude-plugins-official"],
				"mcpTools": ["mcp__plugin_incident-io_incident_io__incident_show"],
			}`,
			want: result{
				ClaudeConfigDir:  "/home/me/.claude-work",
				SourceDirs:       []string{"/home/me/code", "/srv/code"},
				InstructionFiles: []string{"/etc/org.md"},
				Tags:             []Tag{{"prod", "rose"}},
				Patterns:         append(builtIn, pattern{"user", `member_id=(\w+)`}),
				ProjectPatterns:  []string{`project_id=([\w-]+)`},
				Plugins:          []string{"incident-io@claude-plugins-official"},
				MCPTools:         []string{"mcp__plugin_incident-io_incident_io__incident_show"},
			},
		},
		{
			name: "the profile only",
			file: `{"claudeConfigDir": "/c"}`,
			want: result{ClaudeConfigDir: "/c", Tags: []Tag{}, Patterns: builtIn},
		},
		{name: "no profile", file: `{}`, wantErr: "claudeConfigDir is required"},
		{
			name:    "a relative path",
			file:    `{"claudeConfigDir": "/c", "sourceDirs": ["code"]}`,
			wantErr: "want an absolute path or ~/",
		},
		{name: "an unknown field", file: `{"claudeConfigDir": "/c", "tag": []}`, wantErr: `unknown field "tag"`},
		{
			name:    "a pattern without a group",
			file:    `{"claudeConfigDir": "/c", "entityPatterns": [{"kind": "user", "regex": "id"}]}`,
			wantErr: "want a group",
		},
		{
			name:    "an invalid pattern",
			file:    `{"claudeConfigDir": "/c", "entityPatterns": [{"kind": "user", "regex": "("}]}`,
			wantErr: "entity pattern",
		},
		{
			name:    "a project pattern without a group",
			file:    `{"claudeConfigDir": "/c", "projectPatterns": ["project_id"]}`,
			wantErr: "want a group",
		},
		{
			name:    "a plugin without a marketplace",
			file:    `{"claudeConfigDir": "/c", "plugins": ["incident-io"]}`,
			wantErr: "want name@marketplace",
		},
		{
			name:    "an mcp tool wildcard",
			file:    `{"claudeConfigDir": "/c", "mcpTools": ["mcp__plugin_incident-io_incident_io__*"]}`,
			wantErr: "want an exact mcp__SERVER__TOOL name",
		},
		{
			name:    "an mcp server without a tool",
			file:    `{"claudeConfigDir": "/c", "mcpTools": ["mcp__plugin_incident-io_incident_io"]}`,
			wantErr: "want an exact mcp__SERVER__TOOL name",
		},
		{
			name:    "a tool that is not mcp",
			file:    `{"claudeConfigDir": "/c", "mcpTools": ["Bash(rm *)"]}`,
			wantErr: "want an exact mcp__SERVER__TOOL name",
		},
		{
			name:    "an invalid project pattern",
			file:    `{"claudeConfigDir": "/c", "projectPatterns": ["("]}`,
			wantErr: "project pattern",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "config.jsonc")
			assert.NilError(t, os.WriteFile(path, []byte(tt.file), 0o600))

			cfg, err := readConfig(path)

			if tt.wantErr != "" {
				assert.ErrorContains(t, err, tt.wantErr)
				return
			}
			assert.NilError(t, err)
			got := result{
				ClaudeConfigDir:  cfg.claudeConfigDir,
				SourceDirs:       cfg.sourceDirs,
				InstructionFiles: cfg.instructionFiles,
				Tags:             cfg.tags,
				Plugins:          cfg.claudePlugins,
				MCPTools:         cfg.mcpTools,
			}
			for _, p := range cfg.entityPatterns {
				got.Patterns = append(got.Patterns, pattern{p.Kind, p.Regexp.String()})
			}
			for _, re := range cfg.projectPatterns {
				got.ProjectPatterns = append(got.ProjectPatterns, re.String())
			}
			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestGCPAlertLink(t *testing.T) {
	const link = "https://console.cloud.google.com/monitoring/alerting/alerts/0.abc?channelType=slack&project=my-project"
	type result struct{ Link, Project string }
	for _, tt := range []struct {
		name string
		text string
		want result
	}{
		{name: "plain", text: "Alert fired " + link + " now", want: result{link, "my-project"}},
		{name: "slack markup", text: "<" + link + "|View alert>", want: result{link, "my-project"}},
		{name: "escaped ampersand", text: strings.ReplaceAll(link, "&", "&amp;"), want: result{link, "my-project"}},
		{
			name: "incident",
			text: "https://console.cloud.google.com/monitoring/alerting/incidents/0.abc?project=p-prod",
			want: result{"https://console.cloud.google.com/monitoring/alerting/incidents/0.abc?project=p-prod", "p-prod"},
		},
		{
			name: "no project",
			text: "https://console.cloud.google.com/monitoring/alerting/alerts/0.abc",
			want: result{"https://console.cloud.google.com/monitoring/alerting/alerts/0.abc", ""},
		},
		{name: "no link", text: "CPU high", want: result{}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			gotLink, gotProject := gcpAlertLink(tt.text)

			assert.DeepEqual(t, result{gotLink, gotProject}, tt.want)
		})
	}
}

func TestAlertProjects(t *testing.T) {
	patterns := []*regexp.Regexp{regexp.MustCompile(`project=(\w+)`), regexp.MustCompile(`in (\w+)\.`)}
	for _, tt := range []struct {
		name string
		text string
		want []string
	}{
		{name: "one", text: "{project=a}", want: []string{"a"}},
		{
			name: "distinct, by pattern, then in order",
			text: "in c. {project=b} {project=a} {project=b}",
			want: []string{"b", "a", "c"},
		},
		{name: "none", text: "CPU high", want: []string{}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got := alertProjects(tt.text, patterns)

			assert.DeepEqual(t, got, tt.want)
		})
	}
}
