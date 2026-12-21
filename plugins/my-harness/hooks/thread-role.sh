#!/bin/bash
set -uo pipefail

dir=${CLAUDE_CONFIG_DIR:-${HOME:+$HOME/.claude}}
[ -n "$dir" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
IN=$(cat 2>/dev/null)
R=$(jq -r '
  def first_line: sub("^\\s+"; "") | split("\n")[0] | sub("\\s+$"; "");
  def brief: if contains("<relay from=\"coordinator\"") and contains("<note>") then split("<note>") | last else . end;
  select(type == "object") | (.session_id // "" | strings | select(test("^[A-Za-z0-9_-]{1,200}$"))) as $sid
  | (.prompt // "" | strings | brief | first_line | gsub("&gt;"; ">")) as $line
  | $sid, (if $line | test("^analysis-thread -> base: \\S+$") then "analysis-thread" else "none" end)' <<< "$IN" 2>/dev/null) || exit 0
mapfile -t R <<< "${R//$'\r'/}"
[ -n "${R[1]-}" ] || exit 0
( umask 077 && mkdir -p -- "$dir/my-harness/roles" && set -C && printf '%s\n' "${R[1]}" > "$dir/my-harness/roles/${R[0]}" ) >/dev/null 2>&1
exit 0
