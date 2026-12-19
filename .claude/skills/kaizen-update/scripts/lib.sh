# shellcheck shell=bash
# Sourced by the kaizen-update scripts, which use its variables.
# shellcheck disable=SC2034

kaizen_hosts=(renoir wily)
# Hosts on other platforms, evaluated only: NAME=ATTR.
eval_hosts=(
  zap=darwinConfigurations.zap.system
  plumbus=darwinConfigurations.plumbus.system
  rpi5-homelab=nixosConfigurations.rpi5-homelab.config.system.build.toplevel
)

die() {
  echo "error: $*" >&2
  exit 1
}

# init [RUN]: sets run (absolute, created) and cds to the repo root.
init() {
  if [[ -n ${1-} ]]; then
    mkdir -p "$1"
    run=$(realpath "$1")
  fi
  cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)" || exit
  # A "." flake leaves submodules out, so wily builds without its work config.
  flake=.
  if git submodule status | grep -qv '^-'; then
    flake='.?submodules=1'
  fi
}

toplevel() {
  echo "nixosConfigurations.$1.config.system.build.toplevel"
}

# day EPOCH|ISO: prints MM-DD.
day() {
  if [[ $1 =~ ^[0-9]+$ ]]; then
    date -d "@$1" +%m-%d
  else
    date -d "$1" +%m-%d
  fi
}
