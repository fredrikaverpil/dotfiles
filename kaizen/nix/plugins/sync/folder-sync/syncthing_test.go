package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync"
	"testing"

	"gotest.tools/v3/assert"
)

func TestReadGUI(t *testing.T) {
	for _, tt := range []struct {
		name    string
		gui     string
		want    gui
		wantErr string
	}{
		{
			name: "loopback",
			gui:  `<gui tls="false"><address>127.0.0.1:8384</address><apikey>key</apikey></gui>`,
			want: gui{Base: "http://127.0.0.1:8384", APIKey: "key"},
		},
		{
			name: "wildcard",
			gui:  `<gui tls="false"><address>0.0.0.0:8384</address><apikey>key</apikey></gui>`,
			want: gui{Base: "http://127.0.0.1:8384", APIKey: "key"},
		},
		{
			name: "IPv6 wildcard",
			gui:  `<gui tls="false"><address>[::]:8384</address><apikey>key</apikey></gui>`,
			want: gui{Base: "http://127.0.0.1:8384", APIKey: "key"},
		},
		{
			name:    "TLS",
			gui:     `<gui tls="true"><address>127.0.0.1:8384</address><apikey>key</apikey></gui>`,
			wantErr: "%s: the GUI uses TLS, which folder-sync does not speak",
		},
		{
			name:    "no key",
			gui:     `<gui tls="false"><address>127.0.0.1:8384</address></gui>`,
			wantErr: "%s: no API key",
		},
		{
			name:    "no port",
			gui:     `<gui tls="false"><address>127.0.0.1</address><apikey>key</apikey></gui>`,
			wantErr: `%s: GUI address "127.0.0.1": address 127.0.0.1: missing port in address`,
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "config.xml")
			assert.NilError(t, os.WriteFile(path, []byte("<configuration>"+tt.gui+"</configuration>"), 0o600))

			got, err := readGUI(path)

			if tt.wantErr != "" {
				assert.Error(t, err, fmt.Sprintf(tt.wantErr, path))
				return
			}
			assert.NilError(t, err)
			assert.DeepEqual(t, got, tt.want)
		})
	}
}

// fakeSyncthing serves replies, keyed by "METHOD PATH?QUERY", to requests with API key "key", and records the
// requests. Others get a 404; a request with no key gets a 401 with no body, and one with another key a 403.
func fakeSyncthing(t *testing.T, apiKey string, replies map[string]string) (*syncthing, func() []string) {
	var mu sync.Mutex
	var requests []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-API-Key") == "" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		if r.Header.Get("X-API-Key") != "key" {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		request := r.Method + " " + r.URL.Path + "?" + r.URL.RawQuery
		mu.Lock()
		requests = append(requests, request)
		mu.Unlock()
		reply, ok := replies[request]
		if !ok {
			http.NotFound(w, r)
			return
		}
		io.WriteString(w, reply)
	}))
	t.Cleanup(server.Close)
	recorded := func() []string {
		mu.Lock()
		defer mu.Unlock()
		return requests
	}
	return &syncthing{gui: gui{Base: server.URL, APIKey: apiKey}, client: server.Client()}, recorded
}

func TestStatus(t *testing.T) {
	home := t.TempDir()
	for _, file := range []string{
		"personal/note.md",
		"personal/sub/note.sync-conflict-20261215-120000-ABCDEFG.md",
		"personal/.stversions/old.sync-conflict-20261201-120000-ABCDEFG.md",
	} {
		path := filepath.Join(home, file)
		assert.NilError(t, os.MkdirAll(filepath.Dir(path), 0o700))
		assert.NilError(t, os.WriteFile(path, nil, 0o600))
	}
	replies := map[string]string{
		"GET /rest/config/folders/personal?": `{"path": "~/personal", "devices": [
			{"deviceID": "SELF"}, {"deviceID": "HUB"}, {"deviceID": "LAPTOP1234"}]}`,
		"GET /rest/system/status?":            `{"myID": "SELF"}`,
		"GET /rest/db/status?folder=personal": `{"state": "syncing", "error": "", "needBytes": 25, "globalBytes": 100}`,
		"GET /rest/folder/errors?folder=personal": `{"errors": [
			{"path": "a.md", "error": "denied"}, {"path": "b.md", "error": "denied"},
			{"path": "c.md", "error": "denied"}, {"path": "d.md", "error": "denied"}]}`,
		"GET /rest/config/devices?": `[
			{"deviceID": "SELF", "name": "me"}, {"deviceID": "HUB", "name": "hub"}, {"deviceID": "LAPTOP1234", "name": ""}]`,
		"GET /rest/system/connections?": `{"connections": {
			"HUB": {"connected": true}, "LAPTOP1234": {"connected": false}}}`,
		"GET /rest/stats/device?": `{
			"HUB": {"lastSeen": "2026-12-15T22:00:00+01:00"}, "LAPTOP1234": {"lastSeen": "1970-01-01T01:00:00+01:00"}}`,
		"GET /rest/db/completion?device=HUB&folder=personal":        `{"completion": 80}`,
		"GET /rest/db/completion?device=LAPTOP1234&folder=personal": `{"completion": 100}`,
		"GET /rest/config/folders/archive?":                         `{"path": "~/archive", "paused": true}`,
		"GET /rest/config/folders/stopped?":                         `{"path": "~/stopped"}`,
	}
	for _, tt := range []struct {
		name   string
		folder string
		apiKey string
		want   syncthingStatus
	}{
		{
			name:   "syncing",
			folder: "personal",
			apiKey: "key",
			want: syncthingStatus{
				Name:        "personal",
				State:       "syncing",
				PullErrors:  []string{"a.md: denied", "b.md: denied", "c.md: denied"},
				NeedBytes:   25,
				GlobalBytes: 100,
				Peers: []peer{
					{Name: "hub", Connected: true, LastSeen: "2026-12-15T22:00:00+01:00", Completion: 80},
					{Name: "LAPTOP1", LastSeen: "1970-01-01T01:00:00+01:00", Completion: 100},
				},
				Conflicts: []string{"sub/note.sync-conflict-20261215-120000-ABCDEFG.md"},
			},
		},
		{
			name:   "no such folder",
			folder: "photos",
			apiKey: "key",
			want:   syncthingStatus{Name: "photos", State: "error", Error: `no such Syncthing folder "photos"`},
		},
		{
			name:   "paused",
			folder: "archive",
			apiKey: "key",
			want:   syncthingStatus{Name: "archive", State: "paused"},
		},
		{
			name:   "not running",
			folder: "stopped",
			apiKey: "key",
			want: syncthingStatus{
				Name:  "stopped",
				State: "down",
				Error: "GET /rest/db/status: not found: 404 page not found",
			},
		},
		{
			name:   "wrong key",
			folder: "personal",
			apiKey: "wrong",
			want: syncthingStatus{
				Name:  "personal",
				State: "down",
				Error: "GET /rest/config/folders/personal: 403 Forbidden: forbidden",
			},
		},
		{
			name:   "no key",
			folder: "personal",
			apiKey: "",
			want: syncthingStatus{
				Name:  "personal",
				State: "down",
				Error: "GET /rest/config/folders/personal: 401 Unauthorized",
			},
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			s, _ := fakeSyncthing(t, tt.apiKey, replies)

			got := s.status(tt.folder, home)

			assert.DeepEqual(t, got, tt.want)
		})
	}
}

func TestRescan(t *testing.T) {
	s, requests := fakeSyncthing(t, "key", map[string]string{"POST /rest/db/scan?folder=personal": ""})

	err := s.rescan("personal")

	assert.NilError(t, err)
	assert.DeepEqual(t, requests(), []string{"POST /rest/db/scan?folder=personal"})
}

func TestWriteStatuses(t *testing.T) {
	cfg := config{Folders: []folder{
		{Name: "work", Path: "~/work", Remote: "drive:work", Mode: "backup"},
		{Name: "personal", Mode: "syncthing"},
	}}
	noSyncthing := func() (*syncthing, error) { return nil, errors.New("no config") }
	for _, tt := range []struct {
		name    string
		names   []string
		want    string
		wantErr string
	}{
		{
			name: "every syncthing folder",
			want: `{"name":"personal","state":"down","error":"no config","needBytes":0,"globalBytes":0}` + "\n",
		},
		{
			name:  "named",
			names: []string{"personal"},
			want:  `{"name":"personal","state":"down","error":"no config","needBytes":0,"globalBytes":0}` + "\n",
		},
		{name: "a backup folder", names: []string{"work"}, wantErr: "usage: folder work is not a syncthing folder"},
		{name: "unknown", names: []string{"photos"}, wantErr: `usage: no folder "photos"`},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var out bytes.Buffer

			err := writeStatuses(cfg, tt.names, noSyncthing, "/home", &out)

			if tt.wantErr != "" {
				assert.Error(t, err, tt.wantErr)
				return
			}
			assert.NilError(t, err)
			assert.Equal(t, out.String(), tt.want)
		})
	}
}
