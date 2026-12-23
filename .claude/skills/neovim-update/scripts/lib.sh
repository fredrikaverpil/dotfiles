# shellcheck shell=bash
# Sourced by the neovim-update scripts, which use its variables.
# shellcheck disable=SC2034

scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# The Neovim config to update, by its NVIM_APPNAME: APP=nvim-simple for the other.
app=${APP:-nvim-fredrik}
config=stow/shared/.config/$app
lockfile=$config/nvim-pack-lock.json
cooldown_days=3
# vim.pack's install directory for the live config.
pack_dir=${XDG_DATA_HOME:-$HOME/.local/share}/$app/site/pack/core/opt

# A fetch of a moved or deleted repo fails instead of prompting.
export GIT_TERMINAL_PROMPT=0

die() {
  echo "error: $*" >&2
  exit 1
}

# init RUN: sets run (absolute, created) and cds to the repo root.
init() {
  mkdir -p "$1"
  run=$(realpath "$1")
  cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)" || exit
}

# plan_get NAME FIELD: prints FIELD of NAME's entry in RUN/plan.json.
plan_get() {
  jq -er --arg n "$1" --arg f "$2" '.[] | select(.name == $n) | .[$f] // empty' "$run/plan.json"
}
