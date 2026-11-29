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
cloud() { jq -s --arg a /deploy/config/agt-policy.json "$CLOUD" "$1" "$PAYLOAD" > "$2"; }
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

holds() { jq -e -s --arg w /deploy/config/agt-policy.json '.[0].env.AGT_CLAUDE_POLICY_PATH == $w' "$1"; }
check 'the local merge sets AGT_CLAUDE_POLICY_PATH to the deployed policy' holds "$WORK/first.json"
check 'the local merge with no live file sets it too' holds "$WORK/none-out.json"
check 'the bootstrap merge sets AGT_CLAUDE_POLICY_PATH to the deployed policy' holds "$WORK/cloud.json"
check 'the bootstrap names the deployed policy' grep -q -x -F 'AGT_POLICY="$SRC/config/agt-policy.json"' "$BOOTSTRAP"
FRESH=$(grep -m 1 -F "jq --arg a \"\$AGT_POLICY\" '" "$BOOTSTRAP" | sed "s/^[^']*'//; s/'.*//")
jq --arg a /deploy/config/agt-policy.json "$FRESH" "$PAYLOAD" > "$WORK/cloud-fresh.json"
check 'the bootstrap with no live file sets it too' holds "$WORK/cloud-fresh.json"
check 'the bootstrap with no live file keeps the rest of the payload' jq -e -s '(.[0] | del(.env.AGT_CLAUDE_POLICY_PATH)) == .[1]' "$WORK/cloud-fresh.json" "$PAYLOAD"

AGT=$(sed -n '/^agt_policy_check() {$/,/^}$/p; /^canon_path() {$/,/^}$/p; /^sanitize() {/p' "$VERIFY")
CYGPATH=$(command -v cygpath || echo none)
eval "$AGT"
mkdir -p "$WORK/deploy/config" "$WORK/empty/config"
cp "$ROOT/config/agt-policy.json" "$WORK/deploy/config/agt-policy.json"
printf '{\n' > "$WORK/other.json"
cp "$WORK/other.json" "$WORK/empty/config/agt-policy.json"
points() { jq -n --arg p "$1" '{env: {AGT_CLAUDE_POLICY_PATH: $p}}' > "$WORK/agt.json"; }
verdict() { local out; out=$(agt_policy_check "$WORK/agt.json" "$2/config/agt-policy.json"); grep -q -F -- "$1" <<<"$out"; }
points "$WORK/deploy/config/agt-policy.json"
check 'verify passes a path naming the deployed policy' verdict 'resolves to it and parses as one JSON object' "$WORK/deploy"
printf '%s\n' '{"env":{}}' > "$WORK/agt.json"
check 'verify fails an unset AGT_CLAUDE_POLICY_PATH' verdict 'actual unset' "$WORK/deploy"
points "$WORK/other.json"
check 'verify fails a path naming another file' verdict "other.json (resolves to" "$WORK/deploy"
points "$WORK/absent/config/agt-policy.json"
check 'verify fails a path naming an absent file' verdict 'actual absent' "$WORK/absent"
points "$WORK/empty/config/agt-policy.json"
check 'verify fails a policy that does not parse' verdict 'to parse as one JSON object, actual it does not' "$WORK/empty"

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

echo "fail -> $fails"
[ "$fails" -eq 0 ]
