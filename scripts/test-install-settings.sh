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

carry() { local state; state=$(settings_carries "$2" "$3" "$4"); [ "${state%%: *}" = "$1" ]; }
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

COMPARE=$(sed -n '/^while IFS= read -r SKEY /,/^SKEYS_EOF$/p' "$VERIFY")
eval "$(sed -n -e '/^sanitize() {.*}$/p' -e '/^settings_probe() {$/,/^}$/p' "$VERIFY")"
compare() { local LIVE_SETTINGS=$1 SKEYS=$2 DELIVERED_SETTINGS=${3:-$PAYLOAD} fail=0; eval "$COMPARE"; }
says() { local out; out=$(compare "$2" "$3" "${4:-}"); [[ $out == "FAIL settings.$3: "*", actual $1" && $out != *invented* ]] || { printf 'output -> [%s]\n' "$out"; return 1; }; }
jq '.env.TOKEN = "invented-token" | del(.env.DISABLE_ERROR_REPORTING)' "$WORK/first.json" > "$WORK/no-entry.json"
check 'verify names a missing env entry and prints no live env value' says 'does not carry: env.DISABLE_ERROR_REPORTING is missing, expected "1"' "$WORK/no-entry.json" env
jq '.env.DISABLE_ERROR_REPORTING = "invented-value"' "$WORK/first.json" > "$WORK/other-entry.json"
check 'verify names a differing env entry and prints no live value of it' says 'does not carry: env.DISABLE_ERROR_REPORTING differs, expected "1"' "$WORK/other-entry.json" env
jq '.permissions.allow += ["invented-rule"] | .permissions.deny |= map(select(. != "Read(**/*.pem)"))' "$WORK/first.json" > "$WORK/no-rule.json"
check 'verify names a missing deny rule and prints no live rule' says 'does not carry: permissions.deny entry "Read(**/*.pem)" is missing' "$WORK/no-rule.json" permissions
printf '%s\n' '{"permissions":{"allow":["a"],"deny":["b","c"]}}' > "$WORK/want-rules.json"
printf '%s\n' '{"permissions":{"allow":"invented-text"}}' > "$WORK/live-rules.json"
check 'verify names each rule where the live lists are a string and absent' says 'does not carry: permissions.allow entry "a" is missing; permissions.deny entry "b" is missing; permissions.deny entry "c" is missing' "$WORK/live-rules.json" permissions "$WORK/want-rules.json"
printf '%s\n' '{"x":5,"y":{"a":{"b":1},"c":2}}' > "$WORK/want-xy.json"
printf '%s\n' '{"x":"invented-text","y":{"a":{"b":"invented-text"},"c":2}}' > "$WORK/live-xy.json"
check 'verify names a key whose delivered value is a number' says 'does not carry: x differs, expected 5' "$WORK/live-xy.json" x "$WORK/want-xy.json"
check 'verify names the direct member that holds a nested difference' says 'does not carry: y.a differs, expected {"b":1}' "$WORK/live-xy.json" y "$WORK/want-xy.json"
printf '%s\n' '{"z":"invented-text"}' > "$WORK/live-z.json"
check 'verify names an absent key with its delivered value' says 'absent from the live file, expected 5' "$WORK/live-z.json" x "$WORK/want-xy.json"
printf '{"x":"invented-text' > "$WORK/cut.json"
check 'verify gives only the state of a live file that is cut off' says 'not determined (jq exit=2)' "$WORK/cut.json" x "$WORK/want-xy.json"
printf '%s\n' '["invented-text"]' > "$WORK/list.json"
check 'verify gives only the state of a live file that is an array' says 'live top level is array' "$WORK/list.json" x "$WORK/want-xy.json"

jq '.env.TOKEN = "invented-token" | del(.env.DISABLE_ERROR_REPORTING) | .env.HARNESS_DIR = "/invented-dir"
  | .env.GIT_CONFIG_COUNT = "1" | .env.GIT_CONFIG_KEY_0 = "core.hooksPath" | .env.GIT_CONFIG_VALUE_0 = "/invented-path"
  | .hooks[][].hooks[].command = "invented-command attribution-guard.sh ("' "$WORK/first.json" > "$WORK/wrong.json"
printf '%s\n' '{"local_checkout":"/"}' > "$WORK/Папка é/.my-harness-wrapper.manifest.json"
printf '#!/bin/bash\necho "[]"\n' > "$WORK/bin/claude"
chmod +x "$WORK/bin/claude"
run() { cp "$1" "$WORK/Папка é/settings.json"; RUN=$(PATH="$WORK/bin:$PATH" CLAUDE_CONFIG_DIR="$WORK/Папка é" HARNESS_DIR=${COPY:-$ROOT} bash "$VERIFY" 2>&1); }
has() { local text; for text in "$@"; do [[ $RUN == *"$text"* ]] || { echo "absent -> [$text]"; return 1; }; done; }
hides() { ! grep -F -- "$1" <<< "$RUN"; }
fails() { local line; line=$(grep -F -- "FAIL $1" <<< "$RUN"); [[ $line == *", actual $2"* ]] || { echo "FAIL line -> [$line]"; return 1; }; }
TRIPLE='env.GIT_CONFIG_COUNT [1], env.GIT_CONFIG_KEY_0 [core.hooksPath] and env.GIT_CONFIG_VALUE_0 naming '$ROOT/git-hooks
run "$WORK/wrong.json"
check 'a verify run names the missing env entry' has 'env.DISABLE_ERROR_REPORTING is missing, expected "1"'
check 'a verify run says that HARNESS_DIR differs' has "value=differs, expected a path naming $ROOT" "to name $ROOT (resolves to "
check 'a verify run prints no live HARNESS_DIR' hides invented-dir
check 'a verify run counts the stderr lines of a broken live hook command' has 'without attribution-guard: matched line ->, 2 lines on stderr, not shown' 'body without the footer -> exit=2, 2 lines on stderr, not shown'
check 'a verify run prints no text of a broken live hook command' hides invented-command
check 'a verify run names the differing part of the git hooks triple' has 'GIT_CONFIG_COUNT as expected, GIT_CONFIG_KEY_0 as expected, GIT_CONFIG_VALUE_0 differs' "-> exit=0, expected $TRIPLE" "FAIL settings git hooks triple: expected $TRIPLE"
check 'a verify run hides the effective core.hooksPath and the commit output of a failing triple' has '-> differs, not shown (git exit=0)' '[output not shown while the GIT_CONFIG_* triple fails]'
check 'a verify run prints no live value of the git hooks triple' hides invented-path
none() { has "FAIL settings.hooks" && [[ $RUN == *'fail -> 1' ]] && hides invented-; }
check 'a verify run on wrong live settings prints none of their values' none
check 'a verify run names the differing part on the FAIL line of the git hooks triple' fails 'settings git hooks triple' 'GIT_CONFIG_COUNT as expected, GIT_CONFIG_KEY_0 as expected, GIT_CONFIG_VALUE_0 differs (jq exit=0)'
check 'a verify run says that HARNESS_DIR differs on its FAIL line' fails 'hook harness dir' differs
jq '.hooks[][].hooks[].command = "echo invented-command >&2; exit 3; attribution-guard.sh" | .env.HARNESS_DIR = $h' --arg h "$ROOT" "$WORK/first.json" > "$WORK/no-triple.json"
run "$WORK/no-triple.json"
check 'a verify run names an absent git hooks triple' has "FAIL settings git hooks triple: expected $TRIPLE" 'GIT_CONFIG_COUNT absent, GIT_CONFIG_KEY_0 absent, GIT_CONFIG_VALUE_0 absent'
check 'a verify run gives the exit code and stderr count of a hook command that repeats itself' has 'carrying the footer -> exit=3, 1 lines on stderr, not shown' 'body without the footer -> exit=3, 1 lines on stderr, not shown'
check 'a verify run prints no stderr text of that hook command' hides invented-
check 'a verify run names the absent triple on its FAIL line' fails 'settings git hooks triple' 'GIT_CONFIG_COUNT absent, GIT_CONFIG_KEY_0 absent, GIT_CONFIG_VALUE_0 absent (jq exit=0)'
check 'a verify run counts the stderr lines of the PostToolUse footer check' has 'on a create response whose body carries the footer -> exit=3, 1 lines on stderr, not shown'
guards() { local event want; for event in PreToolUse PostToolUse; do for want in 2 0; do fails "$event attribution guard: expected exit=$want" 'exit=3, 1 lines on stderr, not shown' || return 1; done; done; }
check 'a verify run gives the exit code and stderr count on each FAIL line of the attribution guard' guards
printf '{"env":{"TOKEN":"invented-token' > "$WORK/cut-env.json"
run "$WORK/cut-env.json"
check 'a verify run names the state of a cut off live file in the triple lines' has "expected $TRIPLE, actual unreadable or no JSON document" "FAIL settings.env: "
check 'a verify run prints no value of a cut off live file' hides invented-
check 'a verify run names the state of a cut off live file on the FAIL line of the triple' fails 'settings git hooks triple' 'unreadable or no JSON document'
jq --arg h "$ROOT" '.env += {HARNESS_DIR: $h, GIT_CONFIG_COUNT: "1", GIT_CONFIG_KEY_0: "core.hooksPath", GIT_CONFIG_VALUE_0: ($h + "/git-hooks")}' "$WORK/first.json" > "$WORK/right.json"
HD=$(jq -r .env.HARNESS_DIR "$WORK/right.json")
HD=${HD%$'\r'}
run "$WORK/right.json"
check 'a verify run prints a matching git hooks triple' has "exit=0 value=[1] [core.hooksPath] [$HD/git-hooks] (resolves to "
check 'a verify run prints a matching HARNESS_DIR' has "exit=0 value=$HD"$'\n'"compare env.HARNESS_DIR against $ROOT -> yes"
jq '.env.GIT_CONFIG_COUNT = "invented-count"' "$WORK/right.json" > "$WORK/wrong-count.json"
run "$WORK/wrong-count.json"
check 'a verify run names a wrong GIT_CONFIG_COUNT alone' fails 'settings git hooks triple' 'GIT_CONFIG_COUNT differs, GIT_CONFIG_KEY_0 as expected, GIT_CONFIG_VALUE_0 as expected (jq exit=0)'
check 'a verify run prints no wrong GIT_CONFIG_COUNT' hides invented-
jq '.env.GIT_CONFIG_KEY_0 = "invented-section.invented-key"' "$WORK/right.json" > "$WORK/wrong-key.json"
run "$WORK/wrong-key.json"
check 'a verify run names a wrong GIT_CONFIG_KEY_0 alone' fails 'settings git hooks triple' 'GIT_CONFIG_COUNT as expected, GIT_CONFIG_KEY_0 differs, GIT_CONFIG_VALUE_0 as expected (jq exit=0)'
check 'a verify run prints no wrong GIT_CONFIG_KEY_0' hides invented-
printf '{}\n' > "$WORK/Папка é/.my-harness-wrapper.manifest.json"
in_cloud() { GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=$1 run "$WORK/first.json"; }
in_cloud "$ROOT/git-hooks"
check 'a cloud verify run prints a matching core.hooksPath' has 'git hooks delivery -> cloud' "config --get core.hooksPath -> [" '/git-hooks] (resolves to ' 'trailer -> exit=1 [harness commit-msg: matched line ->'
mkdir "$WORK/invented-hooks"
printf '#!/bin/sh\necho invented-output >&2\nexit 1\n' > "$WORK/invented-hooks/commit-msg"
chmod +x "$WORK/invented-hooks/commit-msg"
in_cloud "$WORK/invented-hooks"
check 'a cloud verify run says that core.hooksPath differs' has 'git hooks delivery -> cloud' 'config --get core.hooksPath -> differs, not shown (git exit=0)' 'trailer -> exit=1 [output not shown while core.hooksPath is not confirmed]'
check 'a cloud verify run says that core.hooksPath differs on its FAIL line' fails core.hooksPath 'differs, not shown (git exit=0)'
check 'a cloud verify run prints no differing core.hooksPath and no output of its hooks' hides invented-
git config --file "$WORK/global.config" core.hooksPath "$WORK/invented-hooks"
mkdir -p "$WORK/copy/git-hooks"
in_copy() { GIT_CONFIG_COUNT=0 GIT_CONFIG_GLOBAL="$WORK/global.config" COPY="$WORK/copy" run "$WORK/first.json"; }
unconfirmed() { has "$1" 'trailer -> exit=1 [output not shown while core.hooksPath is not confirmed]' && hides invented-; }
in_copy
check 'a cloud verify run on a copy that is no repository prints no output of other hooks' unconfirmed 'config --get core.hooksPath -> repo unreadable'
git init -q "$WORK/copy"
git -C "$WORK/copy" config core.hooksPath "$WORK/copy/git-hooks"
in_copy
check 'a cloud verify run prints no output of other hooks behind a matching value in the copy' unconfirmed "compare core.hooksPath against $WORK/copy/git-hooks -> yes"
git config --file "$WORK/global.config" core.hooksPath '~invented-account/invented-hooks'
in_copy
unread() { has 'setup exit=' '[output not shown while core.hooksPath is not confirmed]' && hides invented-; }
check 'a cloud verify run prints no error of a git init that refuses core.hooksPath' unread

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
