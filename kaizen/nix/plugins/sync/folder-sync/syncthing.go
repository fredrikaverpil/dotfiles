package main

import (
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// errNotFound marks the API's 404.
var errNotFound = errors.New("not found")

// errNoFolder marks a syncthing folder that Syncthing does not have.
var errNoFolder = errors.New("no such Syncthing folder")

// syncthing is a client of Syncthing's REST API.
type syncthing struct {
	gui    gui
	client *http.Client
}

// gui is where Syncthing's API listens and the key it takes.
type gui struct {
	Base   string
	APIKey string
}

// newSyncthing reaches the API that the Syncthing config at path describes.
func newSyncthing(path string) (*syncthing, error) {
	g, err := readGUI(path)
	if err != nil {
		return nil, err
	}
	return &syncthing{gui: g, client: &http.Client{Timeout: 5 * time.Second}}, nil
}

// readGUI reads the API's address and key from Syncthing's config.xml at path.
func readGUI(path string) (gui, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return gui{}, err
	}
	var cfg struct {
		GUI struct {
			TLS     bool   `xml:"tls,attr"`
			Address string `xml:"address"`
			APIKey  string `xml:"apikey"`
		} `xml:"gui"`
	}
	if err := xml.Unmarshal(data, &cfg); err != nil {
		return gui{}, fmt.Errorf("parse %s: %v", path, err)
	}
	host, port, err := net.SplitHostPort(cfg.GUI.Address)
	switch {
	case err != nil:
		return gui{}, fmt.Errorf("%s: GUI address %q: %v", path, cfg.GUI.Address, err)
	case cfg.GUI.TLS:
		// Its certificate is self-signed.
		return gui{}, fmt.Errorf("%s: the GUI uses TLS, which folder-sync does not speak", path)
	case cfg.GUI.APIKey == "":
		return gui{}, fmt.Errorf("%s: no API key", path)
	}
	// A wildcard listener answers on loopback too.
	if ip := net.ParseIP(host); host == "" || ip != nil && ip.IsUnspecified() {
		host = "127.0.0.1"
	}
	return gui{Base: "http://" + net.JoinHostPort(host, port), APIKey: cfg.GUI.APIKey}, nil
}

// call sends a request to the API and decodes its JSON reply into v, unless v is nil.
func (s *syncthing) call(method, path string, query url.Values, v any) error {
	target := s.gui.Base + path
	if len(query) > 0 {
		target += "?" + query.Encode()
	}
	req, err := http.NewRequest(method, target, nil)
	if err != nil {
		return err
	}
	req.Header.Set("X-API-Key", s.gui.APIKey)
	resp, err := s.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		reason := errors.New(resp.Status)
		if resp.StatusCode == http.StatusNotFound {
			reason = errNotFound
		}
		err := fmt.Errorf("%s %s: %w", method, path, reason)
		if msg := strings.TrimSpace(string(body)); msg != "" {
			return fmt.Errorf("%w: %s", err, msg)
		}
		return err
	}
	if v == nil {
		return nil
	}
	if err := json.NewDecoder(resp.Body).Decode(v); err != nil {
		return fmt.Errorf("%s %s: %v", method, path, err)
	}
	return nil
}

// rescan asks Syncthing to scan folder name now, which sends any change it finds.
func (s *syncthing) rescan(name string) error {
	return s.call(http.MethodPost, "/rest/db/scan", url.Values{"folder": {name}}, nil)
}

// syncthingStatus is one line of folder-sync -status: a syncthing folder's state, for the plugin.
type syncthingStatus struct {
	Name string `json:"name"`
	// State is Syncthing's folder state (idle, scanning, syncing, error, ...), "paused", or "down" when its API fails.
	State string `json:"state"`
	// Error is the folder's error, or why the API failed.
	Error string `json:"error,omitempty"`
	// PullErrors are up to three files Syncthing failed to sync, as "path: error".
	PullErrors []string `json:"pullErrors,omitempty"`
	// NeedBytes is how much of GlobalBytes this device still has to fetch.
	NeedBytes   int64 `json:"needBytes"`
	GlobalBytes int64 `json:"globalBytes"`
	// Peers are the other devices sharing the folder, in the folder's order.
	Peers []peer `json:"peers,omitempty"`
	// Conflicts are the folder's conflict copies, relative to its path.
	Conflicts []string `json:"conflicts,omitempty"`
}

type peer struct {
	Name      string `json:"name"`
	Connected bool   `json:"connected"`
	// LastSeen is when Syncthing last saw it, RFC 3339.
	LastSeen string `json:"lastSeen"`
	// Completion is how much of the folder it has in percent, as of its last connection.
	Completion float64 `json:"completion"`
}

// status reports folder name, with its path's leading ~/ in home.
func (s *syncthing) status(name, home string) syncthingStatus {
	st, err := s.folderStatus(name, home)
	switch {
	case errors.Is(err, errNoFolder):
		return syncthingStatus{Name: name, State: "error", Error: err.Error()}
	case err != nil:
		return syncthingStatus{Name: name, State: "down", Error: err.Error()}
	}
	return st
}

func (s *syncthing) folderStatus(name, home string) (syncthingStatus, error) {
	var folderConfig struct {
		Path    string `json:"path"`
		Paused  bool   `json:"paused"`
		Devices []struct {
			DeviceID string `json:"deviceID"`
		} `json:"devices"`
	}
	err := s.call(http.MethodGet, "/rest/config/folders/"+name, nil, &folderConfig)
	if errors.Is(err, errNotFound) {
		return syncthingStatus{}, fmt.Errorf("%w %q", errNoFolder, name)
	}
	if err != nil {
		return syncthingStatus{}, err
	}
	// A paused folder has no runtime state: the calls below would fail.
	if folderConfig.Paused {
		return syncthingStatus{Name: name, State: "paused"}, nil
	}
	var system struct {
		MyID string `json:"myID"`
	}
	var db struct {
		State       string `json:"state"`
		Error       string `json:"error"`
		NeedBytes   int64  `json:"needBytes"`
		GlobalBytes int64  `json:"globalBytes"`
	}
	var folderErrors struct {
		Errors []struct {
			Path  string `json:"path"`
			Error string `json:"error"`
		} `json:"errors"`
	}
	var devices []struct {
		DeviceID string `json:"deviceID"`
		Name     string `json:"name"`
	}
	var connections struct {
		Connections map[string]struct {
			Connected bool `json:"connected"`
		} `json:"connections"`
	}
	var stats map[string]struct {
		LastSeen string `json:"lastSeen"`
	}
	folderQuery := url.Values{"folder": {name}}
	for _, c := range []struct {
		path  string
		query url.Values
		v     any
	}{
		{"/rest/system/status", nil, &system},
		{"/rest/db/status", folderQuery, &db},
		{"/rest/folder/errors", folderQuery, &folderErrors},
		{"/rest/config/devices", nil, &devices},
		{"/rest/system/connections", nil, &connections},
		{"/rest/stats/device", nil, &stats},
	} {
		if err := s.call(http.MethodGet, c.path, c.query, c.v); err != nil {
			return syncthingStatus{}, err
		}
	}
	st := syncthingStatus{
		Name:        name,
		State:       db.State,
		Error:       db.Error,
		NeedBytes:   db.NeedBytes,
		GlobalBytes: db.GlobalBytes,
	}
	for _, e := range folderErrors.Errors[:min(3, len(folderErrors.Errors))] {
		st.PullErrors = append(st.PullErrors, e.Path+": "+e.Error)
	}
	for _, d := range folderConfig.Devices {
		if d.DeviceID == system.MyID {
			continue
		}
		var completion struct {
			Completion float64 `json:"completion"`
		}
		query := url.Values{"folder": {name}, "device": {d.DeviceID}}
		if err := s.call(http.MethodGet, "/rest/db/completion", query, &completion); err != nil {
			return syncthingStatus{}, err
		}
		p := peer{
			Name:       d.DeviceID[:min(7, len(d.DeviceID))],
			Connected:  connections.Connections[d.DeviceID].Connected,
			LastSeen:   stats[d.DeviceID].LastSeen,
			Completion: completion.Completion,
		}
		for _, known := range devices {
			if known.DeviceID == d.DeviceID && known.Name != "" {
				p.Name = known.Name
			}
		}
		st.Peers = append(st.Peers, p)
	}
	st.Conflicts = conflicts(expandHome(folderConfig.Path, home))
	return st, nil
}

// conflicts lists the conflict copies under root, relative to it. It skips what it cannot read: a missing folder is
// Syncthing's error to report.
func conflicts(root string) []string {
	var found []string
	_ = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		switch {
		case err != nil:
			return nil
		case d.IsDir() && d.Name() == ".stversions":
			return fs.SkipDir
		case !d.IsDir() && strings.Contains(d.Name(), ".sync-conflict-"):
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return nil
			}
			found = append(found, rel)
		}
		return nil
	})
	return found
}
