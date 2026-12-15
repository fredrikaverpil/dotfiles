// Command folder-sync syncs the folders listed in ~/.config/kaizen/plugins/sync.jsonc to their rclone remotes, or asks
// Syncthing to rescan them.
//
// Usage: folder-sync [-config PATH] [-status | -has-auto] [NAME...] [-- RCLONE_ARGS...]
//
// Without a NAME it syncs every folder with auto set. A backup folder syncs to REMOTE/current; changed and deleted
// files move to REMOTE/history/<UTC timestamp>. After a successful run, history older than historyDays is purged. With
// $STATE_DIRECTORY set (as kaizen-sync.service sets it), each folder's outcome goes to $STATE_DIRECTORY/<name>.json for
// the plugin, and runs of one folder wait on each other's lock there; a run by hand writes no status. RCLONE_ARGS go to
// rclone (e.g. --dry-run); a run with them prunes nothing.
//
// A syncthing folder is the Syncthing folder of its name, reached through the API that
// ~/.config/syncthing/config.xml describes: a run asks Syncthing to rescan it and writes no status. -status prints the
// state of the named syncthing folders, or of all of them, one JSON line each, for the plugin to poll.
//
// -has-auto exits 0 when the config lists an auto folder, 1 when it lists none and 255 when it cannot tell: as
// systemd's ExecCondition= reads them, kaizen-sync.service runs, skips or fails.
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/tailscale/hujson"
)

// errUsage marks a bad command line or config, which no retry fixes.
var errUsage = errors.New("usage")

// errDirNotFound marks rclone's exit status 3: the directory was not found.
var errDirNotFound = errors.New("directory not found")

// errNoAuto marks a config that lists no auto folder, for -has-auto.
var errNoAuto = errors.New("no auto folder")

// errCondition marks a -has-auto that cannot tell.
var errCondition = errors.New("condition")

func main() {
	err := run(os.Args[1:])
	switch {
	case err == nil:
	case errors.Is(err, errNoAuto):
		// A skip, not a failure: nothing to log.
		os.Exit(1)
	case errors.Is(err, errCondition):
		fmt.Fprintf(os.Stderr, "<3>folder-sync: %v\n", err)
		os.Exit(255)
	case errors.Is(err, errUsage):
		fmt.Fprintf(os.Stderr, "<3>folder-sync: %v\n", err)
		os.Exit(2)
	default:
		fmt.Fprintf(os.Stderr, "<3>folder-sync: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	flags := flag.NewFlagSet("folder-sync", flag.ContinueOnError)
	configPath := flags.String("config", "", "config file (default $XDG_CONFIG_HOME/kaizen/plugins/sync.jsonc)")
	printStatus := flags.Bool("status", false, "print the state of syncthing folders as JSON lines")
	hasAuto := flags.Bool("has-auto", false, "exit 0 when the config lists an auto folder, 1 when not, 255 on an error")
	// The flag package would drop a "--".
	args, rcloneArgs := splitArgs(args)
	if err := flags.Parse(args); err != nil {
		return fmt.Errorf("%w: %v", errUsage, err)
	}
	names := flags.Args()
	configDir, err := os.UserConfigDir()
	switch {
	case err != nil && *hasAuto:
		return fmt.Errorf("%w: %v", errCondition, err)
	case err != nil:
		return err
	case *configPath == "":
		*configPath = filepath.Join(configDir, "kaizen", "plugins", "sync.jsonc")
	}
	if *hasAuto {
		return hasAutoFolder(*configPath)
	}
	var cfg config
	if err := readJSONC(*configPath, &cfg); err != nil {
		return fmt.Errorf("%w: %v", errUsage, err)
	}
	if err := cfg.validate(); err != nil {
		return fmt.Errorf("%w: %s: %v", errUsage, *configPath, err)
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	client := sync.OnceValues(func() (*syncthing, error) {
		return newSyncthing(filepath.Join(configDir, "syncthing", "config.xml"))
	})
	if *printStatus {
		return writeStatuses(cfg, names, client, home, os.Stdout)
	}
	folders, err := cfg.selectFolders(names)
	if err != nil {
		return fmt.Errorf("%w: %v", errUsage, err)
	}
	runner := folderRunner{
		home:     home,
		stateDir: os.Getenv("STATE_DIRECTORY"),
		now:      time.Now,
		rclone:   rclone,
	}
	var failed []string
	for _, f := range folders {
		if err := syncFolder(runner, client, f, rcloneArgs); err != nil {
			fmt.Fprintf(os.Stderr, "<3>folder-sync: %s: %v\n", f.Name, err)
			failed = append(failed, f.Name)
		}
	}
	if len(failed) > 0 {
		return fmt.Errorf("failed: %s", strings.Join(failed, ", "))
	}
	return nil
}

// syncFolder runs one folder: a syncthing folder through client, any other through runner.
func syncFolder(runner folderRunner, client func() (*syncthing, error), f folder, rcloneArgs []string) error {
	if f.Mode != "syncthing" {
		return runner.sync(f, rcloneArgs)
	}
	s, err := client()
	if err != nil {
		return err
	}
	return s.rescan(f.Name)
}

// hasAutoFolder returns nil when the config at path lists an auto folder, errNoAuto when it lists none, and an
// errCondition error when it cannot be read.
func hasAutoFolder(path string) error {
	var cfg config
	if err := readJSONC(path, &cfg); err != nil {
		return fmt.Errorf("%w: %v", errCondition, err)
	}
	if err := cfg.validate(); err != nil {
		return fmt.Errorf("%w: %s: %v", errCondition, path, err)
	}
	if !slices.ContainsFunc(cfg.Folders, func(f folder) bool { return f.Auto }) {
		return errNoAuto
	}
	return nil
}

// writeStatuses writes the state of the named syncthing folders, or of every syncthing folder, to out as JSON lines.
func writeStatuses(cfg config, names []string, client func() (*syncthing, error), home string, out io.Writer) error {
	folders := cfg.Folders
	if len(names) > 0 {
		var err error
		if folders, err = cfg.selectFolders(names); err != nil {
			return fmt.Errorf("%w: %v", errUsage, err)
		}
	}
	encoder := json.NewEncoder(out)
	for _, f := range folders {
		if f.Mode != "syncthing" {
			if len(names) > 0 {
				return fmt.Errorf("%w: folder %s is not a syncthing folder", errUsage, f.Name)
			}
			continue
		}
		st := syncthingStatus{Name: f.Name, State: "down"}
		if s, err := client(); err != nil {
			st.Error = err.Error()
		} else {
			st = s.status(f.Name, home)
		}
		if err := encoder.Encode(st); err != nil {
			return err
		}
	}
	return nil
}

// splitArgs splits the arguments at the first "--" into its own and rclone's.
func splitArgs(args []string) (own, rcloneArgs []string) {
	i := slices.Index(args, "--")
	if i < 0 {
		return args, nil
	}
	return args[:i], args[i+1:]
}

type config struct {
	Folders []folder `json:"folders"`
}

// folder is one entry of the config's folders.
type folder struct {
	// Name names its status file and menu node; a syncthing folder's is its Syncthing folder ID.
	Name string `json:"name"`
	// Path is the local folder; a leading ~/ is the home directory.
	Path string `json:"path"`
	// Remote is the rclone remote and path, e.g. "drive:notes".
	Remote string `json:"remote"`
	// Mode is how it syncs: "backup", one way to the remote, or "syncthing", by the Syncthing folder of its name.
	Mode string `json:"mode"`
	// Auto puts it on kaizen-sync.timer.
	Auto bool `json:"auto"`
	// Exclude lists rclone filter patterns to leave out.
	Exclude []string `json:"exclude"`
	// HistoryDays is how many days of history to keep; 0 keeps all.
	HistoryDays int `json:"historyDays"`
}

// validName fits a file name, a menu node id and a systemd instance name.
var validName = regexp.MustCompile(`^[a-z0-9][a-z0-9-]*$`)

func (c config) validate() error {
	seen := map[string]bool{}
	for i, f := range c.Folders {
		switch {
		case !validName.MatchString(f.Name):
			return fmt.Errorf("folders[%d]: name %q is not lowercase letters, digits and dashes", i, f.Name)
		case seen[f.Name]:
			return fmt.Errorf("folders[%d]: name %q is not unique", i, f.Name)
		case f.Mode == "syncthing" && (f.Path != "" || f.Remote != "" || f.Auto || f.Exclude != nil || f.HistoryDays != 0):
			return fmt.Errorf("folder %s: a syncthing folder takes only name and mode", f.Name)
		case f.Mode == "syncthing":
			// Syncthing holds its path and devices.
		case f.Mode != "backup":
			return fmt.Errorf("folder %s: mode %q is not backup or syncthing", f.Name, f.Mode)
		case f.Path == "":
			return fmt.Errorf("folder %s: no path", f.Name)
		case !strings.Contains(f.Remote, ":"):
			return fmt.Errorf("folder %s: remote %q is not REMOTE:PATH", f.Name, f.Remote)
		case f.HistoryDays < 0:
			return fmt.Errorf("folder %s: historyDays %d is negative", f.Name, f.HistoryDays)
		}
		seen[f.Name] = true
	}
	return nil
}

// selectFolders returns the named folders in the order named, or every auto folder when none is named.
func (c config) selectFolders(names []string) ([]folder, error) {
	if len(names) == 0 {
		var folders []folder
		for _, f := range c.Folders {
			if f.Auto {
				folders = append(folders, f)
			}
		}
		return folders, nil
	}
	folders := make([]folder, 0, len(names))
	for _, name := range names {
		i := slices.IndexFunc(c.Folders, func(f folder) bool { return f.Name == name })
		if i < 0 {
			return nil, fmt.Errorf("no folder %q", name)
		}
		folders = append(folders, c.Folders[i])
	}
	return folders, nil
}

func readJSONC(path string, v any) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if data, err = hujson.Standardize(data); err != nil {
		return fmt.Errorf("parse %s: %v", path, err)
	}
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(v); err != nil {
		return fmt.Errorf("parse %s: %v", path, err)
	}
	return nil
}

// status is a folder's <name>.json, which the plugin reads.
type status struct {
	State       string `json:"state"`
	Started     string `json:"started"`
	Finished    string `json:"finished,omitempty"`
	LastSuccess string `json:"lastSuccess,omitempty"`
	Error       string `json:"error,omitempty"`
}

const (
	stampLayout   = "2006-01-02T15:04:05Z"
	historyLayout = "2006-01-02T150405Z"
)

type folderRunner struct {
	home string
	// stateDir holds the status files and locks; "" writes none.
	stateDir string
	now      func() time.Time
	// rclone runs rclone with args, writing its output to out.
	rclone func(args []string, out io.Writer) error
}

func rclone(args []string, out io.Writer) error {
	cmd := exec.Command("rclone", args...)
	cmd.Stdout = out
	cmd.Stderr = out
	err := cmd.Run()
	if exitErr, ok := errors.AsType[*exec.ExitError](err); ok && exitErr.ExitCode() == 3 {
		return fmt.Errorf("%w: %v", errDirNotFound, err)
	}
	return err
}

// sync runs one folder and records its outcome.
func (r folderRunner) sync(f folder, rcloneArgs []string) error {
	if r.stateDir != "" {
		unlock, err := lock(filepath.Join(r.stateDir, f.Name+".lock"))
		if err != nil {
			return err
		}
		defer unlock()
	}
	previous, err := r.readStatus(f.Name)
	if err != nil {
		return err
	}
	now := r.now().UTC()
	current := status{State: "running", Started: now.Format(stampLayout), LastSuccess: previous.LastSuccess}
	if err := r.writeStatus(f.Name, current); err != nil {
		return err
	}
	var log bytes.Buffer
	out := io.MultiWriter(os.Stdout, &log)
	runErr := r.rclone(backupArgs(f, r.home, now, rcloneArgs), out)
	if runErr == nil && f.HistoryDays > 0 && len(rcloneArgs) == 0 {
		runErr = r.prune(f, now, out)
	}
	current.Finished = r.now().UTC().Format(stampLayout)
	if runErr != nil {
		current.State = "failed"
		current.Error = errorLines(log.String())
	} else {
		current.State = "ok"
		current.LastSuccess = current.Finished
	}
	if err := r.writeStatus(f.Name, current); err != nil {
		return err
	}
	return runErr
}

// backupArgs are rclone's arguments to back f up at now.
func backupArgs(f folder, home string, now time.Time, extra []string) []string {
	args := []string{
		"sync", expandHome(f.Path, home), joinRemote(f.Remote, "current"),
		"--backup-dir", joinRemote(f.Remote, "history/"+now.Format(historyLayout)),
		"--stats-one-line", "-v",
	}
	for _, pattern := range f.Exclude {
		args = append(args, "--exclude", pattern)
	}
	return append(args, extra...)
}

// prune purges f's history folders older than f.HistoryDays at now.
func (r folderRunner) prune(f folder, now time.Time, out io.Writer) error {
	history := joinRemote(f.Remote, "history")
	// The listing stays out of the log, which it would flood.
	var listing bytes.Buffer
	if err := r.rclone([]string{"lsf", "--dirs-only", history}, &listing); err != nil {
		if errors.Is(err, errDirNotFound) {
			return nil
		}
		out.Write(listing.Bytes())
		return err
	}
	cutoff := now.AddDate(0, 0, -f.HistoryDays)
	for line := range strings.Lines(listing.String()) {
		name := strings.TrimSuffix(strings.TrimSpace(line), "/")
		// Other lines are rclone's notices or folders it did not make.
		at, err := time.Parse(historyLayout, name)
		if err != nil || !at.Before(cutoff) {
			continue
		}
		if err := r.rclone([]string{"purge", joinRemote(history, name), "-v"}, out); err != nil {
			return err
		}
	}
	return nil
}

func expandHome(path, home string) string {
	if rest, ok := strings.CutPrefix(path, "~/"); ok {
		return filepath.Join(home, rest)
	}
	return path
}

// joinRemote appends sub to remote, which may name the remote's root ("drive:").
func joinRemote(remote, sub string) string {
	if strings.HasSuffix(remote, ":") || strings.HasSuffix(remote, "/") {
		return remote + sub
	}
	return remote + "/" + sub
}

var errorLine = regexp.MustCompile(`ERROR|CRITICAL|Failed`)

// errorLines are the last three lines of log that report an error, or its last three lines if none does.
func errorLines(log string) string {
	var all, matched []string
	scanner := bufio.NewScanner(strings.NewReader(log))
	for scanner.Scan() {
		all = append(all, scanner.Text())
		if errorLine.MatchString(scanner.Text()) {
			matched = append(matched, scanner.Text())
		}
	}
	lines := matched
	if len(lines) == 0 {
		lines = all
	}
	return strings.Join(lines[max(0, len(lines)-3):], "\n")
}

func (r folderRunner) readStatus(name string) (status, error) {
	var s status
	if r.stateDir == "" {
		return s, nil
	}
	data, err := os.ReadFile(filepath.Join(r.stateDir, name+".json"))
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return s, err
	}
	// A corrupt file only loses the last success.
	_ = json.Unmarshal(data, &s)
	return s, nil
}

// writeStatus replaces <name>.json atomically.
func (r folderRunner) writeStatus(name string, s status) error {
	if r.stateDir == "" {
		return nil
	}
	data, err := json.Marshal(s)
	if err != nil {
		return err
	}
	path := filepath.Join(r.stateDir, name+".json")
	if err := os.WriteFile(path+".tmp", data, 0o600); err != nil {
		return err
	}
	return os.Rename(path+".tmp", path)
}

// lock waits for an exclusive lock on path.
func lock(path string) (unlock func(), err error) {
	file, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX); err != nil {
		file.Close()
		return nil, fmt.Errorf("lock %s: %v", path, err)
	}
	return func() { file.Close() }, nil
}
