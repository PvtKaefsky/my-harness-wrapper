#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
INSTALL=${1:-$ROOT/scripts/install-local.sh}
BOOTSTRAP=${2:-$ROOT/scripts/bootstrap.sh}
VERIFY=${3:-$ROOT/scripts/verify.sh}
PAYLOAD="$ROOT/config/settings.json"
fails=0

program() {
  local line
  line=$(grep -m 1 -E "^ *(local )?MERGE='" "$1")
  line=${line#*\'}
  printf '%s' "${line%\'}"
}
MERGE=$(program "$INSTALL")
[ -n "$MERGE" ] || { echo "MERGE= in $INSTALL -> absent"; echo "fail -> not run"; exit 1; }
echo "MERGE read from $INSTALL -> yes"
CLOUD=$(program "$BOOTSTRAP")
[ -n "$CLOUD" ] || { echo "MERGE= in $BOOTSTRAP -> absent"; echo "fail -> not run"; exit 1; }
echo "MERGE read from $BOOTSTRAP -> yes"
CARRIES=$(sed -n '/^settings_carries() {$/,/^}$/p' "$VERIFY")
[ -n "$CARRIES" ] || { echo "settings_carries in $VERIFY -> absent"; echo "fail -> not run"; exit 1; }
eval "$CARRIES"
echo "settings_carries read from $VERIFY -> yes"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@" >/dev/null; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
merge() { jq -s --arg h /deploy --arg w no --arg v "" "$MERGE" "$1" "$PAYLOAD" > "$2"; }
cloud() { jq -s "$CLOUD" "$1" "$PAYLOAD" > "$2"; }
once() { jq -e -s --arg k "$1" '.[0].permissions[$k] as $n | all(.[1].permissions[$k][]; . as $x | [$n[] | select(. == $x)] | length == 1)' "$2" "$PAYLOAD"; }
show() { jq -c ".permissions.$1" "$2"; }

printf '%s\n' '{"model":"x","permissions":{"allow":["Bash(ls:*)"],"deny":["Bash(rm:*)","Read(**/.env)"]}}' > "$WORK/live.json"
merge "$WORK/live.json" "$WORK/first.json"; first_rc=$?
merge "$WORK/first.json" "$WORK/second.json"; second_rc=$?
check 'the merge runs on a live file holding other allow and deny entries' [ "$first_rc" -eq 0 ]
check 'the existing allow entry survives' jq -e '.permissions.allow | index("Bash(ls:*)") != null' "$WORK/first.json"
check 'every payload allow entry is there once' once allow "$WORK/first.json"
check 'the existing deny entries survive' jq -e '.permissions.deny[:2] == ["Bash(rm:*)", "Read(**/.env)"]' "$WORK/first.json"
check 'every payload deny entry is there once' once deny "$WORK/first.json"
same() { [ "$second_rc" -eq 0 ] && cmp -s <(jq -S . "$WORK/first.json") <(jq -S . "$WORK/second.json"); }
check 'a second run changes nothing' same
echo "allow after the first run -> $(show allow "$WORK/first.json")"
echo "allow after the second run -> $(show allow "$WORK/second.json")"
echo "deny after the first run -> $(show deny "$WORK/first.json")"
echo "deny after the second run -> $(show deny "$WORK/second.json")"

cloud "$WORK/live.json" "$WORK/cloud.json"
agree() { cmp -s <(jq -S .permissions "$WORK/first.json") <(jq -S .permissions "$WORK/cloud.json"); }
check 'the bootstrap merge gives the same permissions' agree

printf '%s\n' '{"model":"x"}' > "$WORK/bare.json"
merge "$WORK/bare.json" "$WORK/bare-out.json"
check 'a live file with no permissions gains the payload entries' jq -e -s '.[0].permissions == .[1].permissions' "$WORK/bare-out.json" "$PAYLOAD"

jq -s --arg h /deploy --arg w no --arg v "" "[{}] + . | $MERGE" "$PAYLOAD" > "$WORK/none-out.json"
check 'no live file gives the payload entries' jq -e -s '.[0].permissions == .[1].permissions' "$WORK/none-out.json" "$PAYLOAD"

for var in DISABLE_TELEMETRY DO_NOT_TRACK; do
  check "the payload does not set $var" jq -e --arg k "$var" '.env | has($k) | not' "$PAYLOAD"
done
check 'a live file without env still merges' jq -e '.env | has("HARNESS_DIR")' "$WORK/bare-out.json"
TEL_BEFORE=$(grep -E '^  (TEL_PRIOR=|\[ -n "\$TEL_PRIOR" \])' "$INSTALL")
TEL_AFTER=$(grep -E '^  (TEL_BACK=|echo "jq -r \.env\.DISABLE_TELEMETRY)' "$INSTALL")
tel_log() {
  local DST_SETTINGS=$1 TEL_PRIOR TEL_BACK
  eval "$TEL_BEFORE"
  merge "$DST_SETTINGS" "$WORK/tel-merged.json" && mv "$WORK/tel-merged.json" "$DST_SETTINGS"
  eval "$TEL_AFTER"
}
printf '%s\n' '{"env":{"DISABLE_TELEMETRY":"1","DO_NOT_TRACK":"1","OTHER":"1"}}' > "$WORK/tel-one.json"
TEL_LOG=$(tel_log "$WORK/tel-one.json")
check 'a live "1" of DISABLE_TELEMETRY and DO_NOT_TRACK is removed' jq -e '.env | (has("DISABLE_TELEMETRY") or has("DO_NOT_TRACK") | not) and .OTHER == "1"' "$WORK/tel-one.json"
check 'the log names both variables removed' [ "${TEL_LOG##* -> }" = 'removed=["DISABLE_TELEMETRY","DO_NOT_TRACK"]' ]
cp "$WORK/tel-one.json" "$WORK/tel-again.json"
TEL_LOG=$(tel_log "$WORK/tel-again.json")
tel_same() { cmp -s <(jq -S . "$WORK/tel-one.json") <(jq -S . "$WORK/tel-again.json"); }
check 'a second install removes nothing more' tel_same
check 'the log of a second install names nothing removed' [ "${TEL_LOG##* -> }" = 'removed=[]' ]
printf '%s\n' '{"env":{"DISABLE_TELEMETRY":"0","DO_NOT_TRACK":1}}' > "$WORK/tel-other.json"
merge "$WORK/tel-other.json" "$WORK/tel-other-out.json"
check 'a live value other than "1" is kept' jq -e '.env.DISABLE_TELEMETRY == "0" and .env.DO_NOT_TRACK == 1' "$WORK/tel-other-out.json"

rejects() { ! merge "$1" "$WORK/rejected.json" 2>/dev/null && ! cloud "$1" "$WORK/rejected.json" 2>/dev/null; }
for key in allow deny; do
  printf '{"permissions":{"%s":"Bash(ls:*)"}}\n' "$key" > "$WORK/string.json"
  check "a string permissions.$key fails both merges" rejects "$WORK/string.json"
  printf '{"permissions":{"%s":{"a":"Bash(ls:*)"}}}\n' "$key" > "$WORK/object.json"
  check "an object permissions.$key fails both merges" rejects "$WORK/object.json"
done
printf '%s\n' '{"permissions":"x"}' > "$WORK/perm-string.json"
check 'a string permissions fails both merges' rejects "$WORK/perm-string.json"

HELPER=$(sed -n '/^first_line() {$/,/^}$/p' "$INSTALL")
PRIOR=$(sed -n '/^  PERM_PRIOR=/,/^  \[ -n "\$PERM_PRIOR" \]/p' "$INSTALL")
LOOP=$(sed -n '/^  for PERM_KEY in allow deny; do$/,/^  done$/p' "$INSTALL")
eval "$HELPER"
logs() {
  local DST_SETTINGS=$1 SRC_SETTINGS=$PAYLOAD fails=0 rc PERM_PRIOR PERM_KEY PERM_BACK PERM_ADDED
  eval "$PRIOR"
  merge "$DST_SETTINGS" "$WORK/logged.json" 2>/dev/null && mv "$WORK/logged.json" "$DST_SETTINGS"
  eval "$LOOP"
  echo "fails=$fails"
}
logged() { printf '%s\n' "$LOG" | grep -c -F -e "$1"; }
cp "$WORK/live.json" "$WORK/log.json"
LOG=$(logs "$WORK/log.json")
check 'the log names the allow entry added' [ "$(logged '.permissions.allow '"$WORK"'/log.json -> exit=0 entries=2 added=["mcp__ccd_pr__set_monitor"]')" -eq 1 ]
check 'the log names the deny entries added' [ "$(logged ' entries=15 added=["Read(**/.env.local)",')" -eq 1 ]
check 'the log prints no live entry' [ "$(logged 'Bash(')" -eq 0 ]
LOG=$(logs "$WORK/log.json")
check 'the log of a second run names nothing added' [ "$(logged ' added=[]')" -eq 2 ]
LOG=$(logs "$WORK/string.json")
check 'the log of a failed merge reads missing and counts two failures' [ "$(logged ' added=missing')$(logged 'fails=2')" = 21 ]

carry() { [ "$(settings_carries "$2" "$3" "$4")" = "$1" ]; }
check 'verify passes a live permissions with extra entries' carry 'carries' "$WORK/first.json" "$PAYLOAD" permissions
jq '.permissions.deny |= map(select(. != "Read(**/*.pem)"))' "$WORK/first.json" > "$WORK/short-deny.json"
check 'verify fails a live deny list missing a delivered entry' carry 'does not carry' "$WORK/short-deny.json" "$PAYLOAD" permissions
jq '.permissions.allow = ["Bash(ls:*)"]' "$WORK/first.json" > "$WORK/short-allow.json"
check 'verify fails a live allow list missing a delivered entry' carry 'does not carry' "$WORK/short-allow.json" "$PAYLOAD" permissions
check 'verify passes the env the local merge writes' carry 'carries' "$WORK/first.json" "$PAYLOAD" env
check 'verify passes the env the bootstrap merge writes' carry 'carries' "$WORK/cloud.json" "$PAYLOAD" env
jq '.env.HARNESS_NESTED_MODEL = "x"' "$WORK/first.json" > "$WORK/other-model.json"
check 'verify fails a live env with another nested model' carry 'does not carry' "$WORK/other-model.json" "$PAYLOAD" env
printf '%s\n' '{"x":["a"]}' > "$WORK/want-x.json"
printf '%s\n' '{"x":["a","b"]}' > "$WORK/live-x.json"
check 'verify keeps equality for an array under another key' carry 'does not carry' "$WORK/live-x.json" "$WORK/want-x.json" x
mkdir "$WORK/bin" "$WORK/Папка é"
printf '#!/bin/bash\nLC_ALL=C\nargs=("$@")\nfor i in "${!args[@]}"; do\n  [[ ${args[i]} != --slurpfile || ${args[i + 2]} != *[!\ -~]* ]] || { echo "jq: Could not open" >&2; exit 2; }\ndone\nexec %q "$@"\n' "$(type -P jq)" > "$WORK/bin/jq"
chmod +x "$WORK/bin/jq"
cp "$WORK/first.json" "$PAYLOAD" "$WORK/Папка é"
narrow() { local PATH="$WORK/bin:$PATH"; hash -r; carry "$@"; }
check 'verify compares files under a folder with a non-ASCII name' narrow 'carries' "$WORK/Папка é/first.json" "$WORK/Папка é/settings.json" permissions
: > "$WORK/empty.json"
cat "$WORK/first.json" "$WORK/first.json" > "$WORK/two.json"
printf '{"x":' > "$WORK/broken.json"
undetermined() { settings_carries "$1" "$2" permissions; [ $? -eq 2 ]; }
check 'verify counts no document in an empty live file' carry 'live file holds 0 JSON documents' "$WORK/empty.json" "$PAYLOAD" permissions
check 'verify counts two documents in the live file' carry 'live file holds 2 JSON documents' "$WORK/two.json" "$PAYLOAD" permissions
check 'verify counts two documents in the delivered file' carry 'delivered file holds 2 JSON documents' "$WORK/first.json" "$WORK/two.json" permissions
printf 5 > "$WORK/number.json"
check 'verify reads a live number without a final newline as the live file' carry 'live top level is number' "$WORK/number.json" "$PAYLOAD" permissions
{ cat "$WORK/first.json"; printf '"next file" 5'; } > "$WORK/marker.json"
check 'verify counts the separator text in the live file as a document' carry 'live file holds 3 JSON documents' "$WORK/marker.json" "$PAYLOAD" permissions
check 'verify counts no document in an empty delivered file' carry 'delivered file holds 0 JSON documents' "$WORK/first.json" "$WORK/empty.json" permissions
check 'verify gives no verdict on a broken live file' undetermined "$WORK/broken.json" "$PAYLOAD"
check 'verify gives no verdict on a missing live file' undetermined "$WORK/none.json" "$PAYLOAD"

eval "$(sed -n '/^hook_run() {$/,/^}$/p' "$VERIFY")"
GUARD_CMD=$(jq -r '[.hooks.PreToolUse[]?.hooks[]? | .command | select(contains("attribution-guard.sh"))][0]' "$PAYLOAD")
FOOTER=$(jq -n --arg c 'gh pr create --title t --body "x

_Generated by [Claude Code](https://claude.ai/code)_"' '{tool_name:"Bash",tool_input:{command:$c}}')
mkdir -p "$WORK/live-config"
probe() { printf '%s' "$FOOTER" | CLAUDE_CONFIG_DIR=$WORK/live-config HARNESS_DIR=$ROOT bash -c "$1" 2>/dev/null; }
denies_and_logs() { probe "$GUARD_CMD"; [ $? -eq 2 ] && [ "$(wc -l < "$WORK/live-config/my-harness/denials.jsonl")" -eq 1 ]; }
check 'a direct run of the guard on the footer probe writes one denial line' denies_and_logs
rm -rf "$WORK/live-config/my-harness"
leaves_log() { printf '%s' "$FOOTER" | CLAUDE_CONFIG_DIR=$WORK/live-config HOOK_HARNESS_DIR=$ROOT hook_run "$GUARD_CMD" 2>/dev/null; [ $? -eq 2 ] && [ ! -e "$WORK/live-config/my-harness/denials.jsonl" ]; }
check 'verify hook_run denies the footer probe and writes no line to the live denial log' leaves_log
check 'the payload registers the SessionEnd hook running leftovers-hook.sh' jq -e '.hooks.SessionEnd[0].hooks[0].command | test("^h=\\$\\{HARNESS_DIR:-/opt/my-harness-wrapper\\}; if \\[ -f \"\\$h/scripts/leftovers-hook.sh\" \\]; then bash \"\\$h/scripts/leftovers-hook.sh\"; fi$")' "$PAYLOAD"
check 'the SessionEnd hook sets a timeout of 30' jq -e '.hooks.SessionEnd[0].hooks[0].timeout == 30' "$PAYLOAD"
check 'both merges deliver the SessionEnd hook' jq -e -s '.[0].hooks.SessionEnd == .[2].hooks.SessionEnd and .[1].hooks.SessionEnd == .[2].hooks.SessionEnd' "$WORK/first.json" "$WORK/cloud.json" "$PAYLOAD"
check 'verify passes live hooks carrying the SessionEnd hook' carry 'carries' "$WORK/first.json" "$PAYLOAD" hooks
jq 'del(.hooks.SessionEnd)' "$WORK/first.json" > "$WORK/no-end.json"
check 'verify fails live hooks missing the SessionEnd hook' carry 'does not carry' "$WORK/no-end.json" "$PAYLOAD" hooks

echo "fail -> $fails"
[ "$fails" -eq 0 ]
