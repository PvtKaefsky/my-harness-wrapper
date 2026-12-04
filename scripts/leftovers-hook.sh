#!/bin/bash
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/my-harness/leftovers.jsonl"

input=$(cat)
id=$(jq -r '.session_id | strings' <<< "$input" 2>/dev/null | tr -d '\r')
dir=$(jq -r '.cwd | strings' <<< "$input" 2>/dev/null | tr -d '\r')
[ -n "$id" ] || exit 0
[ -n "$dir" ] && [ -d "$dir" ] && cd -- "$dir" 2>/dev/null

lines=$(bash "$SELF_DIR/leftovers.sh" --check --session "$id" 2>/dev/null |
  jq -R -c --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg session "$id" '
    capture("^leftover -> (?<kind>[a-z]+) task=(?<task>.*?) session=.*? name=(?<name>.*)$")
    | {time: $time, session: $session, task, kind, name}' 2>/dev/null | tr -d '\r')
[ -n "$lines" ] && mkdir -p "${LOG%/*}" 2>/dev/null && printf '%s\n' "$lines" >> "$LOG" 2>/dev/null
exit 0
