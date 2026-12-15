package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"gotest.tools/v3/assert"
)

func TestValidate(t *testing.T) {
	work := folder{Name: "work", Path: "~/work", Remote: "drive:work", Mode: "backup"}
	for _, tt := range []struct {
		name    string
		folders []folder
		want    string
	}{
		{name: "valid", folders: []folder{work}},
		{name: "none"},
		{
			name:    "bad name",
			folders: []folder{{Name: "My notes", Path: "~/work", Remote: "drive:", Mode: "backup"}},
			want:    `folders[0]: name "My notes" is not lowercase letters, digits and dashes`,
		},
		{
			name:    "duplicate name",
			folders: []folder{work, work},
			want:    `folders[1]: name "work" is not unique`,
		},
		{
			name:    "no path",
			folders: []folder{{Name: "work", Remote: "drive:", Mode: "backup"}},
			want:    "folder work: no path",
		},
		{
			name:    "no remote",
			folders: []folder{{Name: "work", Path: "~/work", Remote: "drive", Mode: "backup"}},
			want:    `folder work: remote "drive" is not REMOTE:PATH`,
		},
		{
			name:    "unknown mode",
			folders: []folder{{Name: "work", Path: "~/work", Remote: "drive:", Mode: "mirror"}},
			want:    `folder work: mode "mirror" is not backup or syncthing`,
		},
		{
			name:    "mistyped syncthing mode",
			folders: []folder{{Name: "personal", Mode: "syncthingg"}},
			want:    `folder personal: mode "syncthingg" is not backup or syncthing`,
		},
		{name: "syncthing", folders: []folder{work, {Name: "personal", Mode: "syncthing"}}},
		{
			name:    "syncthing with a path",
			folders: []folder{{Name: "personal", Path: "~/personal", Mode: "syncthing"}},
			want:    "folder personal: a syncthing folder takes only name and mode",
		},
		{
			name:    "syncthing on the timer",
			folders: []folder{{Name: "personal", Mode: "syncthing", Auto: true}},
			want:    "folder personal: a syncthing folder takes only name and mode",
		},
		{
			name:    "negative history days",
			folders: []folder{{Name: "work", Path: "~/work", Remote: "drive:", Mode: "backup", HistoryDays: -1}},
			want:    "folder work: historyDays -1 is negative",
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			err := config{Folders: tt.folders}.validate()

			if tt.want == "" {
				assert.NilError(t, err)
				return
			}
			assert.Error(t, err, tt.want)
		})
	}
}

func TestHasAutoFolder(t *testing.T) {
	for _, tt := range []struct {
		name   string
		config string
		want   error
	}{
		{
			name:   "auto folder",
			config: `{"folders": [{"name": "personal", "mode": "syncthing"}, {"name": "work", "path": "~/w", "remote": "d:w", "mode": "backup", "auto": true}]}`,
			want:   nil,
		},
		{
			name:   "syncthing only",
			config: `{"folders": [{"name": "personal", "mode": "syncthing"}]}`,
			want:   errNoAuto,
		},
		{
			name:   "invalid",
			config: `{"folders": [{"name": "personal", "mode": "syncthing", "auto": true}]}`,
			want:   errCondition,
		},
		{
			name:   "not json",
			config: `{`,
			want:   errCondition,
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "sync.jsonc")
			assert.NilError(t, os.WriteFile(path, []byte(tt.config), 0o600))

			err := hasAutoFolder(path)

			assert.Assert(t, errors.Is(err, tt.want), "got %v, want %v", err, tt.want)
		})
	}
}

func TestSelectFolders(t *testing.T) {
	work := folder{Name: "work", Auto: true}
	personal := folder{Name: "personal"}
	notes := folder{Name: "notes", Auto: true}
	cfg := config{Folders: []folder{work, personal, notes}}
	for _, tt := range []struct {
		name    string
		names   []string
		want    []folder
		wantErr string
	}{
		{name: "auto", want: []folder{work, notes}},
		{name: "named, in order", names: []string{"notes", "personal"}, want: []folder{notes, personal}},
		{name: "unknown", names: []string{"work", "photos"}, wantErr: `no folder "photos"`},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got, err := cfg.selectFolders(tt.names)

			if tt.wantErr != "" {
				assert.Error(t, err, tt.wantErr)
				return
			}
			assert.NilError(t, err)
			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestSplitArgs(t *testing.T) {
	for _, tt := range []struct {
		name           string
		args           []string
		wantOwn        []string
		wantRcloneArgs []string
	}{
		{name: "none"},
		{name: "names", args: []string{"work"}, wantOwn: []string{"work"}},
		{
			name:           "names and rclone",
			args:           []string{"work", "--", "--dry-run"},
			wantOwn:        []string{"work"},
			wantRcloneArgs: []string{"--dry-run"},
		},
		{name: "rclone only", args: []string{"--", "--dry-run"}, wantOwn: []string{}, wantRcloneArgs: []string{"--dry-run"}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			own, rcloneArgs := splitArgs(tt.args)

			assert.DeepEqual(t, [][]string{own, rcloneArgs}, [][]string{tt.wantOwn, tt.wantRcloneArgs})
		})
	}
}

func TestBackupArgs(t *testing.T) {
	now := time.Date(2026, 12, 15, 9, 5, 7, 0, time.UTC)
	for _, tt := range []struct {
		name   string
		folder folder
		extra  []string
		want   []string
	}{
		{
			name:   "remote path",
			folder: folder{Path: "~/notes/work", Remote: "drive:backup"},
			want: []string{
				"sync", "/home/me/notes/work", "drive:backup/current",
				"--backup-dir", "drive:backup/history/2026-12-15T090507Z", "--stats-one-line", "-v",
			},
		},
		{
			name:   "remote root, absolute path, excludes and extra",
			folder: folder{Path: "/srv/work", Remote: "drive:", Exclude: []string{"*.tmp", ".cache/**"}},
			extra:  []string{"--dry-run"},
			want: []string{
				"sync", "/srv/work", "drive:current",
				"--backup-dir", "drive:history/2026-12-15T090507Z", "--stats-one-line", "-v",
				"--exclude", "*.tmp", "--exclude", ".cache/**", "--dry-run",
			},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			got := backupArgs(tt.folder, "/home/me", now, tt.extra)

			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestErrorLines(t *testing.T) {
	for _, tt := range []struct {
		name string
		log  string
		want string
	}{
		{
			name: "last three errors",
			log:  "a ERROR 1\nb\nc ERROR 2\nd CRITICAL 3\ne Failed 4\nf\n",
			want: "c ERROR 2\nd CRITICAL 3\ne Failed 4",
		},
		{name: "no error lines", log: "a\nb\nc\nd\n", want: "b\nc\nd"},
		{name: "empty"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, errorLines(tt.log), tt.want)
		})
	}
}

func TestSync(t *testing.T) {
	started := time.Date(2026, 12, 15, 9, 0, 0, 0, time.UTC)
	finished := started.Add(time.Minute)
	work := folder{Name: "work", Path: "~/work", Remote: "drive:work"}
	errRclone := errors.New("exit status 1")
	for _, tt := range []struct {
		name     string
		previous *status
		output   string
		err      error
		want     status
	}{
		{
			name:   "first run",
			output: "Transferred: 1 / 1\n",
			want: status{
				State: "ok", Started: "2026-12-15T09:00:00Z", Finished: "2026-12-15T09:01:00Z",
				LastSuccess: "2026-12-15T09:01:00Z",
			},
		},
		{
			name:     "failed run keeps the last success",
			previous: &status{State: "ok", Started: "2026-12-15T08:45:00Z", LastSuccess: "2026-12-15T08:46:00Z"},
			output:   "NOTICE: x\nCRITICAL: Failed to create file system\n",
			err:      errRclone,
			want: status{
				State: "failed", Started: "2026-12-15T09:00:00Z", Finished: "2026-12-15T09:01:00Z",
				LastSuccess: "2026-12-15T08:46:00Z", Error: "CRITICAL: Failed to create file system",
			},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			stateDir := t.TempDir()
			if tt.previous != nil {
				writeJSON(t, filepath.Join(stateDir, "work.json"), tt.previous)
			}
			var during status
			times := []time.Time{started, finished}
			runner := folderRunner{
				home:     "/home/me",
				stateDir: stateDir,
				now: func() time.Time {
					now := times[0]
					times = times[1:]
					return now
				},
				rclone: func(_ []string, out io.Writer) error {
					during = readJSON(t, filepath.Join(stateDir, "work.json"))
					fmt.Fprint(out, tt.output)
					return tt.err
				},
			}

			err := runner.sync(work, nil)

			assert.Equal(t, err, tt.err)
			wantDuring := status{State: "running", Started: tt.want.Started}
			if tt.previous != nil {
				wantDuring.LastSuccess = tt.previous.LastSuccess
			}
			assert.DeepEqual(t, during, wantDuring)
			assert.DeepEqual(t, readJSON(t, filepath.Join(stateDir, "work.json")), tt.want)
		})
	}
}

func TestSyncPrunes(t *testing.T) {
	now := time.Date(2026, 12, 15, 9, 0, 0, 0, time.UTC)
	backup := []string{
		"sync", "/home/me/work", "drive:work/current",
		"--backup-dir", "drive:work/history/2026-12-15T090000Z", "--stats-one-line", "-v",
	}
	list := []string{"lsf", "--dirs-only", "drive:work/history"}
	listing := "NOTICE: a notice\n2026-11-14T085959Z/\n2026-11-15T090000Z/\n2026-12-01T000000Z/\nmine/\n"
	errRclone := errors.New("exit status 1")
	for _, tt := range []struct {
		name        string
		historyDays int
		rcloneArgs  []string
		listing     string
		listErr     error
		backupErr   error
		wantCalls   [][]string
		wantErr     error
	}{
		{name: "no history days", wantCalls: [][]string{backup}},
		{
			name:        "older than history days",
			historyDays: 30,
			listing:     listing,
			wantCalls:   [][]string{backup, list, {"purge", "drive:work/history/2026-11-14T085959Z", "-v"}},
		},
		{
			name:        "no history yet",
			historyDays: 30,
			listErr:     errDirNotFound,
			wantCalls:   [][]string{backup, list},
		},
		{
			name:        "listing fails",
			historyDays: 30,
			listErr:     errRclone,
			wantCalls:   [][]string{backup, list},
			wantErr:     errRclone,
		},
		{
			name:        "failed run",
			historyDays: 30,
			backupErr:   errRclone,
			wantCalls:   [][]string{backup},
			wantErr:     errRclone,
		},
		{
			name:        "rclone args",
			historyDays: 30,
			rcloneArgs:  []string{"--dry-run"},
			wantCalls:   [][]string{append(slices.Clone(backup), "--dry-run")},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var calls [][]string
			runner := folderRunner{
				home: "/home/me",
				now:  func() time.Time { return now },
				rclone: func(args []string, out io.Writer) error {
					calls = append(calls, args)
					switch args[0] {
					case "sync":
						return tt.backupErr
					case "lsf":
						fmt.Fprint(out, tt.listing)
						return tt.listErr
					}
					return nil
				},
			}
			work := folder{Name: "work", Path: "~/work", Remote: "drive:work", HistoryDays: tt.historyDays}

			err := runner.sync(work, tt.rcloneArgs)

			assert.Equal(t, err, tt.wantErr)
			assert.DeepEqual(t, calls, tt.wantCalls)
		})
	}
}

func writeJSON(t *testing.T, path string, v any) {
	t.Helper()
	data, err := json.Marshal(v)
	assert.NilError(t, err)
	assert.NilError(t, os.WriteFile(path, data, 0o600))
}

func readJSON(t *testing.T, path string) status {
	t.Helper()
	data, err := os.ReadFile(path)
	assert.NilError(t, err)
	var s status
	assert.NilError(t, json.Unmarshal(data, &s))
	return s
}
