#!/usr/bin/env bash
# shellcheck shell=bash
set -e

TOKENS_LIMIT="${CONTEXT_METER_LIMIT:-200000}"

if ! command -v jq >/dev/null 2>&1; then
  user_name="${USER:-$(id -un)}"
  PATH="$PATH:$HOME/.nix-profile/bin:/etc/profiles/per-user/$user_name/bin:/run/current-system/sw/bin:/opt/homebrew/bin"
  export PATH
fi

if ! command -v jq >/dev/null 2>&1; then
  if [ "${1:-}" = "--hook" ]; then
    printf '{}\n'
    exit 0
  fi
  echo "Context window: unavailable (jq not found)." >&2
  exit 1
fi

read_usage() {
  local transcript="$1"
  [ -f "$transcript" ] || return 0
  jq -rs '
    [.[] | select(.type == "PLANNER_RESPONSE")] | last |
    if . then
      "\((.input_tokens // 0) + (.cache_read_tokens // 0))\t\(.model // "unknown")"
    else
      empty
    end
  ' "$transcript" 2>/dev/null || true
}

format_k() {
  printf '%dk' "$((($1 + 500) / 1000))"
}

if [ "${1:-}" != "--hook" ]; then
  transcript="${1:-${ANTIGRAVITY_APP_DATA_DIR:-}/brain/${ANTIGRAVITY_CONVERSATION_ID:-}/.system_generated/logs/transcript.jsonl}"
  usage="$(read_usage "$transcript")"
  if [ -z "$usage" ]; then
    printf 'Context window: not measured yet.\n'
    exit 0
  fi
  IFS=$'\t' read -r tokens model <<<"$usage"
  printf 'Context window: %s tokens used (limit: %s, model: %s).\n' \
    "$(format_k "$tokens")" "$(format_k "$TOKENS_LIMIT")" "$model"
  exit 0
fi

input="$(cat)"
{
  IFS= read -r transcript
  IFS= read -r artifact_dir
} < <(printf '%s' "$input" | jq -r '(.transcriptPath // ""), (.artifactDirectoryPath // "")' 2>/dev/null || true)

if [ -z "$transcript" ] || [ ! -f "$transcript" ]; then
  printf '{}\n'
  exit 0
fi

usage="$(read_usage "$transcript")"
if [ -z "$usage" ]; then
  printf '{}\n'
  exit 0
fi

IFS=$'\t' read -r tokens _model <<<"$usage"
if ! [[ "$tokens" =~ ^[0-9]+$ ]]; then
  printf '{}\n'
  exit 0
fi

state_file=""
warned="false"
if [ -n "$artifact_dir" ]; then
  state_file="$artifact_dir/scratch/.context-meter.json"
  if [ -f "$state_file" ]; then
    warned="$(jq -r '.warned // false' "$state_file" 2>/dev/null || printf 'false')"
  fi
fi

write_state() {
  [ -n "$state_file" ] || return 0
  mkdir -p "$(dirname "$state_file")"
  printf '{"warned":%s}\n' "$1" >"$state_file"
}

if [ "$tokens" -lt "$TOKENS_LIMIT" ]; then
  if [ "$warned" = "true" ]; then
    write_state false
  fi
  printf '{}\n'
  exit 0
fi

if [ "$warned" = "true" ]; then
  printf '{}\n'
  exit 0
fi

write_state true

tokens_k="$(format_k "$tokens")"
limit_k="$(format_k "$TOKENS_LIMIT")"
note="Context window: ${tokens_k} tokens used, past the ${limit_k} token limit."
user_note="**Context window:** ${tokens_k} tokens used, past the ${limit_k} token limit."

jq -nc --arg msg "$note" --arg md "$user_note" '{
  injectSteps: [
    {
      systemMessage: {
        systemMessage: $msg,
        metadata: {
          user_markdown: $md
        }
      }
    }
  ]
}'
