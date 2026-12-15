#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# Syncs the vault to work-drive:obsidian-backup/current; changed and deleted
# files move to history/<UTC timestamp>. Under kaizen-notes-backup.service,
# writes the outcome to $STATE_DIRECTORY/status.json for the plugin:
# { state: running|ok|failed, started, finished, lastSuccess, error }; a run by
# hand writes none. Extra arguments go to rclone (e.g. --dry-run).

src="$HOME/Documents/Obsidian/work"
# The remote also in the plugin's NotesBackupModel.js (REMOTE), which logs in to it.
dest="work-drive:obsidian-backup"
status="${STATE_DIRECTORY:+$STATE_DIRECTORY/status.json}"
lastSuccess=$(jq -r '.lastSuccess // empty' "$status" 2>/dev/null || true)
started=$(date -u +%FT%TZ)

# write STATE [FINISHED] [ERROR]: replaces status.json atomically.
write() {
  [[ -n $status ]] || return 0
  jq -n --arg state "$1" --arg started "$started" --arg finished "${2:-}" \
    --arg lastSuccess "$lastSuccess" --arg error "${3:-}" \
    '{state: $state, started: $started}
      + {finished: $finished, lastSuccess: $lastSuccess, error: $error}
      | with_entries(select(.value != ""))' >"$status.tmp"
  mv "$status.tmp" "$status"
}

write running
log=$(mktemp)
trap 'rm -f "$log"' EXIT

if rclone sync "$src" "$dest/current" \
  --backup-dir "$dest/history/$(date -u +%Y-%m-%dT%H%M%SZ)" \
  --stats-one-line -v "$@" 2>&1 | tee "$log"; then
  lastSuccess=$(date -u +%FT%TZ)
  write ok "$lastSuccess"
else
  write failed "$(date -u +%FT%TZ)" "$(grep -E 'ERROR|CRITICAL|Failed' "$log" | tail -n 3 || tail -n 3 "$log")"
  exit 1
fi
