#!/usr/bin/env bash
# shellcheck shell=bash
set -e

dir="$(cd "$(dirname "$0")" && pwd)"
script="$dir/context-meter.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

assert_eq() {
  local name="$1" got="$2" want="$3"
  if [ "$got" != "$want" ]; then
    printf 'FAIL %s:\n  got:  %s\n  want: %s\n' "$name" "$got" "$want" >&2
    exit 1
  fi
}

append_step() {
  local file="$1" input="$2" cache="$3" model="${4:-gemini-4-neon-high}"
  printf '{"type":"PLANNER_RESPONSE","model":"%s","input_tokens":%d,"cache_read_tokens":%d}\n' \
    "$model" "$input" "$cache" >>"$file"
}

run_hook() {
  local transcript="$1" artifact="$2"
  jq -nc --arg t "$transcript" --arg a "$artifact" \
    '{transcriptPath: $t, artifactDirectoryPath: $a, conversationId: "test"}' |
    "$script" --hook
}

# Arrange
t1="$tmp/t1.jsonl"
a1="$tmp/a1"
mkdir -p "$a1"

# Missing transcript
got="$(run_hook "$t1" "$a1")"
assert_eq "missing transcript" "$got" "{}"

# Below limit (150k)
append_step "$t1" 50000 100000
got="$(run_hook "$t1" "$a1")"
assert_eq "below limit" "$got" "{}"

# Crosses limit (210k) -> warns once
append_step "$t1" 10000 200000
got="$(run_hook "$t1" "$a1" | jq -r '.injectSteps[0].systemMessage.systemMessage')"
assert_eq "crosses limit" "$got" "Context window: 210k tokens used, past the 200k token limit."

# Stays over limit (300k) -> debounced
append_step "$t1" 50000 250000
got="$(run_hook "$t1" "$a1")"
assert_eq "debounced while over" "$got" "{}"

# Drops below limit (30k, e.g. /compact) -> resets warned flag
append_step "$t1" 10000 20000
got="$(run_hook "$t1" "$a1")"
assert_eq "drops below limit" "$got" "{}"

# Crosses limit again (220k) -> warns again
append_step "$t1" 20000 200000
got="$(run_hook "$t1" "$a1" | jq -r '.injectSteps[0].systemMessage.systemMessage')"
assert_eq "warns again after drop" "$got" "Context window: 220k tokens used, past the 200k token limit."

# New conversation -> warns independently
t2="$tmp/t2.jsonl"
a2="$tmp/a2"
mkdir -p "$a2"
append_step "$t2" 5000 200000
got="$(run_hook "$t2" "$a2" | jq -r '.injectSteps[0].systemMessage.metadata.user_markdown')"
assert_eq "new conversation user_markdown" "$got" "**Context window:** 205k tokens used, past the 200k token limit."

# Standalone CLI mode
got="$("$script" "$t2")"
assert_eq "cli mode" "$got" "Context window: 205k tokens used (limit: 200k, model: gemini-4-neon-high)."

got="$("$script" "$tmp/missing.jsonl")"
assert_eq "cli mode missing" "$got" "Context window: not measured yet."

printf 'PASS\n'
