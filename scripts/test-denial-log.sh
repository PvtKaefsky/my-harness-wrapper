#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HELPER="$ROOT/plugins/my-harness/hooks/denial-log.sh"
GATE="$ROOT/plugins/my-harness/hooks/web-guidance-gate.sh"
GUARD="$ROOT/scripts/attribution-guard.sh"
fails=0

echo "test -f $HELPER -> $([ -f "$HELPER" ] && echo yes || echo no)"
echo "command -v jq -> $(command -v jq || echo none)"
if [ ! -f "$HELPER" ] || ! command -v jq >/dev/null 2>&1; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
cd "$WORK" || { echo "cd $WORK -> failed, not run"; exit 1; }
export GIT_CEILING_DIRECTORIES="$WORK"
export CLAUDE_CONFIG_DIR="$WORK/config"
export HOME="$WORK/home"
LOG="$CLAUDE_CONFIG_DIR/my-harness/denials.jsonl"

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@" >/dev/null; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}

lines() { if [ -f "$1" ]; then LC_ALL=C wc -l < "$1" | tr -d ' '; else echo 0; fi; }
helper() { bash -c '. "$1"; shift; denial_log "$@"' _ "$HELPER" "$@"; }
SECRET=b5-secret-$$-contents
TRAILER='Co-Authored-By: Claude <noreply@anthropic.com>'
printf 'body %s\n\n%s\n' "$SECRET" "$TRAILER" > by.md
printf 'clean body %s\n' "$SECRET" > clean.md
mkdir -p py && printf 'x\n' > py/main.py && git -C py init -q && git -C py -c core.autocrlf=false add -A
bash_in() { jq -n --arg c "$1" --arg w "${2:-$WORK}" '{session_id:"s-1",cwd:$w,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}'; }

out=$(helper s-1 web-guidance-gate web-scope Skill 'modern-web-guidance:modern-web-guidance'); rc=$?
keys_ok() { jq -e -s 'length == 1 and (.[0] | keys == ["hook","matched","rule","session","time","tool"] and (.time | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")) and .session == "s-1" and .hook == "web-guidance-gate" and .rule == "web-scope" and .tool == "Skill" and .matched == "modern-web-guidance:modern-web-guidance")' "$LOG" >/dev/null 2>&1; }
check "one denial -> one line with keys time, session, hook, rule, tool, matched only, time in ISO 8601 UTC (exit=$rc, stdout bytes=${#out})" eval '[ "$rc" -eq 0 ] && [ -z "$out" ] && keys_ok'

LONG=$(printf '%500s' '' | tr ' ' m)
rm -f "$LOG"; helper s-1 h r t "$(printf 'a\001b\nc\177d%s' "$LONG")"
check 'matched with U+0001, a newline and U+007F, 504 characters -> cut to 200 characters, control characters replaced by ?' \
  jq -e -s '.[0].matched | length == 200 and startswith("a?b?c?dm") and (test("[\u0000-\u001f\u007f]") | not)' "$LOG"

( umask 077 && : > umask-probe )
if [ "$(stat -c %a umask-probe 2>/dev/null)" = 600 ]; then
  check "new log -> directory mode 700, file mode 600 (actual $(stat -c %a "${LOG%/*}" "$LOG" 2>&1 | tr '\n' ' '))" \
    eval '[ "$(stat -c %a "${LOG%/*}")" = 700 ] && [ "$(stat -c %a "$LOG")" = 600 ]'
else
  echo "new log -> directory mode 700, file mode 600 -> not checked, this filesystem ignores umask 077 (probe mode $(stat -c %a umask-probe 2>&1))"
fi

rm -f "$LOG"; helper s-1 h r t "$(printf 'a\342\200\250b\342\200\251c')"
check 'matched with U+2028 and U+2029 -> both replaced by ?' jq -e -s '.[0].matched == "a?b?c"' "$LOG"

rm -f "$LOG"; helper s-1 h r t /169.254.169.254/; helper /s h r t /home/u/.netrc
check 'matched /169.254.169.254/ and /home/u/.netrc, session /s -> logged unchanged, no path conversion' \
  jq -e -s 'map(.matched) == ["/169.254.169.254/", "/home/u/.netrc"] and .[1].session == "/s"' "$LOG"

rm -f "$LOG"; HUGE=$(head -c 300000 /dev/zero | tr '\0' h)
( . "$HELPER"; denial_log s-1 h r t "$HUGE" )
check 'matched of 300,000 characters -> one line, matched cut to 200' jq -e -s 'length == 1 and (.[0].matched | length == 200)' "$LOG"

rm -f "$LOG"; WIDE=$(printf '%1000s' '' | sed 's/ /\xf0\x9f\x98\x80/g'); QUOTES=$(printf '%1000s' '' | tr ' ' '"')
helper "$WIDE" "$QUOTES" "$WIDE" "$QUOTES" "$WIDE"
check 'every field 1,000 four-byte or quote characters -> one line under 4,096 bytes, valid JSON' \
  eval '[ "$(lines "$LOG")" -eq 1 ] && [ "$(LC_ALL=C wc -c < "$LOG")" -lt 4096 ] && jq -e . "$LOG" >/dev/null 2>&1'

rm -f "$LOG"; mkdir -p "${LOG%/*}"; { head -c 3000000 /dev/zero | tr '\0' x | fold -w 99; echo; } > "$LOG"; before=$(LC_ALL=C wc -c < "$LOG"); first=$(head -c 99 "$LOG")
helper s-1 h r t m
check "existing 3 MB log -> kept whole, one line appended, no rotation" \
  eval '[ "$(head -c 99 "$LOG")" = "$first" ] && [ "$(LC_ALL=C wc -c < "$LOG")" -gt "$before" ] && tail -n 1 "$LOG" | jq -e ".matched == \"m\"" >/dev/null && [ -z "$(ls "${LOG%/*}" | grep -v -x denials.jsonl)" ]'

rm -f "$LOG"
for i in $(seq 20); do bash_in "gh pr create --title t$i --body-file $WORK/by.md" | bash "$GUARD" >/dev/null 2>&1 & done; wait
check "20 concurrent attribution-guard denials -> 20 lines, each valid JSON, none holding the body file's contents (lines=$(lines "$LOG"))" \
  eval '[ "$(lines "$LOG")" -eq 20 ] && [ "$(jq -c . "$LOG" 2>/dev/null | wc -l)" -eq 20 ] && ! grep -a -q -F -e "$SECRET" -e "noreply@anthropic.com" "$LOG"'
check 'attribution-guard line -> hook attribution-guard, rule attribution, tool Bash, matched the body file path' \
  jq -e -s '.[0] | .hook == "attribution-guard" and .rule == "attribution" and .tool == "Bash" and (.matched | endswith("by.md"))' "$LOG"

rm -f "$LOG"
bash_in "gh pr create --title t --body-file $WORK/clean.md" | bash "$GUARD" >/dev/null 2>&1
jq -n --arg w "$WORK/py" '{session_id:"s-1",cwd:$w,hook_event_name:"PreToolUse",tool_name:"Skill",tool_input:{skill:"modern-web-guidance:modern-web-guidance",args:"templates/index.html"}}' | bash "$GATE" >/dev/null 2>&1
check 'allowed attribution-guard and web-gate calls -> no line' eval '[ "$(lines "$LOG")" -eq 0 ]'

rm -f "$LOG"
ASK=$(jq -n -c '{session_id:"s-1",hook_event_name:"PreToolUse",tool_name:"Edit",tool_input:{file_path:".claude/settings.json"}}' | bash "$ROOT/plugins/my-harness/hooks/governance-guard.sh" 2>/dev/null)
check 'governance-guard "ask" on an Edit of .claude/settings.json -> no line' \
  eval '[ "$(printf "%s" "$ASK" | jq -r .hookSpecificOutput.permissionDecision 2>/dev/null)" = ask ] && [ "$(lines "$LOG")" -eq 0 ]'

rm -f "$LOG"; mkdir -p "$CLAUDE_CONFIG_DIR/my-harness/roles" && printf 'analysis-thread\n' > "$CLAUDE_CONFIG_DIR/my-harness/roles/a-1"
bash_in 'git push origin HEAD' | jq -c '.session_id = "a-1"' | bash "$ROOT/plugins/my-harness/hooks/governance-guard.sh" >/dev/null 2>&1; rc=$?
check "governance-guard B6 denial of git push in an analysis thread -> exit=2, one line, rule B6-analysis-write, matched git push (exit=$rc)" \
  eval '[ "$rc" -eq 2 ] && jq -e -s "length == 1 and (.[0] | .hook == \"governance-guard\" and .rule == \"B6-analysis-write\" and .tool == \"Bash\" and .session == \"a-1\" and .matched == \"git push\")" "$LOG" >/dev/null'

rm -f "$LOG"; mkdir -p cowork && cp -R "$ROOT/plugins/my-harness/." cowork/
bash_in 'npx -y modern-web-guidance@latest search "x"' "$WORK/py" | bash cowork/hooks/web-guidance-gate.sh >/dev/null 2>&1; rc=$?
check "web gate denial from a copy of plugins/my-harness alone -> exit=2, one line, rule web-scope (exit=$rc)" \
  eval '[ "$rc" -eq 2 ] && jq -e -s "length == 1 and .[0].hook == \"web-guidance-gate\" and .[0].rule == \"web-scope\"" "$LOG" >/dev/null'

rm -f "$LOG"; unset CLAUDE_CONFIG_DIR
helper s-1 h r t m
check 'CLAUDE_CONFIG_DIR unset -> line in $HOME/.claude/my-harness/denials.jsonl' eval '[ "$(lines "$HOME/.claude/my-harness/denials.jsonl")" -eq 1 ]'
export CLAUDE_CONFIG_DIR="$WORK/config"

mkdir -p empty
out=$(env -u CLAUDE_CONFIG_DIR -u HOME bash -uc '. "$1"; denial_log s h r t m; echo "rc=$?"' _ "$HELPER" 2>&1)
check "CLAUDE_CONFIG_DIR and HOME unset under set -u -> returns 0, writes nothing ($out)" eval '[ "$out" = "rc=0" ]'
out=$(PATH="$WORK/empty" "$BASH" -c '. "$1"; denial_log s h r t m; echo "rc=$?"' _ "$HELPER" 2>&1)
check "jq not on PATH -> returns 0, no output, no line ($out)" eval '[ "$out" = "rc=0" ] && [ ! -f "$LOG" ]'
: > blocked
out=$(CLAUDE_CONFIG_DIR="$WORK/blocked" bash -c '. "$1"; denial_log s h r t m; echo "rc=$?"' _ "$HELPER" 2>&1)
check "configuration directory is a regular file -> returns 0, no output ($out)" eval '[ "$out" = "rc=0" ]'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
