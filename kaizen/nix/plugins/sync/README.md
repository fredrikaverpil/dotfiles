# Sync

Shows the state of every folder a host syncs or backs up in one bar indicator,
and runs them on demand. A folder is either:

- **backup:** a one-way [rclone](https://rclone.org) copy to a remote, run by
  `folder-sync` on a timer or by hand.
- **syncthing:** a folder [Syncthing](https://syncthing.net) keeps in step on
  its own; the plugin only reads its state and asks for a rescan.

## Configuration

Importing this Nix module installs `folder-sync` (with rclone on its `PATH`).
`~/.config/kaizen/plugins/sync.jsonc` enables the plugin and its units, and is
the only per-host input: the plugin, binary and units name no folder or remote.
The shell reloads edits on save; `folder-sync` reads the file on every run.

```jsonc
{
  "folders": [
    // Backed up every 15 minutes to drive:notes/current.
    {
      "name": "notes",
      "mode": "backup",
      "path": "~/Documents/notes",
      "remote": "drive:notes",
      "auto": true,
      "exclude": [".trash/**"],
      "historyDays": 90,
    },
    // The Syncthing folder whose ID is "personal".
    { "name": "personal", "mode": "syncthing" },
  ],
}
```

| Field | Mode | Default | Description |
| --- | --- | --- | --- |
| `name` | both | required | lowercase letters, digits and dashes; unique. A syncthing folder's is its Syncthing folder ID |
| `mode` | both | required | `backup` or `syncthing` |
| `path` | backup | required | local folder; may start with `~/` |
| `remote` | backup | required | rclone `REMOTE:PATH` |
| `auto` | backup | `false` | run on `kaizen-sync.timer` every 15 minutes |
| `exclude` | backup | `[]` | rclone filter patterns to leave out |
| `historyDays` | backup | `0` | days of history to keep; `0` keeps all |

A syncthing folder takes only `name` and `mode`: Syncthing holds its path and
devices. Any other field, an unknown mode or a bad name makes `folder-sync`
exit 2.

## Backup mode

A run is `rclone sync PATH REMOTE/current`, moving changed and deleted files to
`REMOTE/history/<UTC timestamp>`. After a successful run, history folders older
than `historyDays` are purged. The remote must already be in `rclone.conf`.

- **Auto folders** run on the timer, which skips its run while offline
  (NetworkManager's connectivity check, up to 30 s) or when no folder is
  `auto`. A failed run retries twice, 30 s apart; once those fail too, a
  critical toast names `journalctl --user -u kaizen-sync`.
- **Manual folders** run only from their own menu row and never go stale.
- **Status:** Each run writes `<name>.json` and takes `<name>.lock` in
  `~/.local/state/kaizen-shell/plugins/sync/`, so runs of one folder wait on
  each other. A run by hand outside the units writes neither.
- **Logged out:** When rclone's token no longer works, the folder shows as
  logged out and left-click (or **Log in to REMOTE:**) runs
  `rclone config reconnect`, which opens the browser; once that succeeds, it
  backs up the folders on that remote again.

## Syncthing mode

The plugin polls `folder-sync -status` every 30 s, and every 2 s while a folder
scans or syncs or just after **Sync now**. `folder-sync` reads the API key and
GUI address from `~/.config/syncthing/config.xml` at runtime, so the key is
never in Nix or on a command line. **Sync now** asks Syncthing to rescan the
folder; Syncthing transfers changes on its own.

- **Progress:** the lower of this device's completion and each connected
  peer's.
- **Away peers:** With no peer connected, the folder waits quietly, unless the
  peers were last seen over 24 hours ago: then it is stale.
- **Conflicts:** Syncthing has no API for conflict copies, so `folder-sync`
  lists `*.sync-conflict-*` files in the folder. The menu shows the first
  three paths. Resolve one by keeping the right content and deleting the copy:
  the copy syncs to every device until deleted.
- **Paused or down:** A folder paused in Syncthing, or any folder while
  Syncthing is unreachable, has its **Sync now** disabled and is left out of
  **Sync all now**, since a rescan would fail.

## Bar and menu

The bar shows the worst folder, worst first: logged out, Syncthing down, failed
(`rose`); conflicts, stale (`wood`); scanning or syncing (`fg`); waiting,
paused, ok (`off`). A backup goes stale when an auto folder's last success, or
a run still going, is over an hour old.

Left-click logs in when the worst folder is logged out; otherwise it runs
**Sync all now**: every auto backup folder and every syncthing folder. The
right-click menu has a node per folder with its state, its errors or conflict
paths, **Back up now** or **Sync now**, and **Sync all now**. Runs from the bar
and menu go through `kaizen-sync@<name>.service`, never the timer's unit, so
they neither retry nor notify, run offline too, and stay out of the timer's
start limit. A failed backup shows in the bar; a failed rescan in
`kaizen doctor`.

## `folder-sync`

```text
folder-sync [-config PATH] [-status | -has-auto] [NAME...] [-- RCLONE_ARGS...]
```

- Without a `NAME`, runs every `auto` folder; with names, runs those (backup or
  rescan).
- `RCLONE_ARGS` go to rclone, such as `-- --dry-run`; such a run prunes
  nothing.
- `-status` prints one JSON line per syncthing folder: the named ones, or all
  of them.
- `-has-auto` exits 0 when the config lists an auto folder, 1 when not and
  255 when it cannot tell: `kaizen-sync.service`'s `ExecCondition=` runs,
  skips or fails on those.
- Exits 2 on a bad command line or config.

## Where things live

| Path | Holds |
| --- | --- |
| [`folder-sync/`](folder-sync/) | the CLI |
| [`default.nix`](default.nix) | package |
| [`plugins/sync/`](../../../stow/.config/quickshell/kaizen/plugins/sync/) | the shell plugin: `Plugin.qml`, `SyncModel.js` (states, tested by `tst_SyncModel.qml`) |
| [`systemd/user/`](../../../stow/.config/systemd/user/) | `kaizen-sync.{timer,service}` (auto folders), `kaizen-sync@.service` (one folder by hand), `kaizen-sync-failed.service` (toast) |

Syncthing itself is configured in Nix per host, from the shared
[`nix/shared/syncthing.nix`](../../../../nix/shared/syncthing.nix); its hub is
[`rpi5-homelab`](../../../../nix/hosts/rpi5-homelab/README.md#syncthing-hub).
