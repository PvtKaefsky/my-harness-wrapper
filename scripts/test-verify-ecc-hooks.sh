#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
VERIFY=${1:-$ROOT/scripts/verify.sh}
fails=0

echo "test -f $VERIFY -> $([ -f "$VERIFY" ] && echo yes || echo no)"
if [ ! -f "$VERIFY" ]; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT

check() {
  local label=$1 verdict=pass
  shift
  "$@" || { verdict=FAIL; fails=$((fails + 1)); printf 'output -> [%s]\n' "$OUT"; }
  echo "$label -> $verdict"
}

{
  sed -n '/^set -/p' "$VERIFY"
  printf 'fail=0\nLIVE_DIR=$1\n'
  sed -n -e '/^sanitize() {.*}$/p' -e '/^ecc_hooks_check() {$/,/^}$/p' "$VERIFY"
  printf 'PS4='\''+$BASHPID '\''\n[ -z "${TRACE:-}" ] || { exec 9> "$TRACE"; BASH_XTRACEFD=9; set -x; }\necc_hooks_check\n{ set +x; } 2>/dev/null\necho "fail=$fail"\n'
} > "$WORK/step.sh"
OUT=
check "verify.sh defines ecc_hooks_check" grep -q '^ecc_hooks_check() {' "$WORK/step.sh"
check "verify.sh runs ecc_hooks_check" grep -q '^ecc_hooks_check$' "$VERIFY"
{
  sed -n '/^set -/p' "$VERIFY"
  printf 'fail=0\nCYGPATH=none\nECC_PATH=\n'
  sed -n -e '/^sanitize() {.*}$/p' -e '/^tested() {.*}$/p' -e '/^line_count() {$/,/^}$/p' -e '/^plugin_deps_check() {$/,/^}$/p' -e '/^ecc_text_check() {$/,/^}$/p' "$VERIFY"
  printf '[ "$PLUGIN_JSON" = "[]" ] || plugin_deps_check ecc@ecc >/dev/null\necc_text_check\necho "fail=$fail"\n'
} > "$WORK/text.sh"
check "verify.sh runs ecc_text_check" grep -q '^ecc_text_check$' "$VERIFY"

ago() { TZ=UTC0 printf "%($2)T" "$((EPOCHSECONDS - $1))"; }
NOW=$(ago 600 %Y-%m-%dT%H:%M:%S.123Z)
EARLIER=$(ago 7200 %Y-%m-%dT%H:%M:%S.123Z)
OLD=$(ago 90000 %Y-%m-%dT%H:%M:%S.123Z)
ECC='node -e "const p=require('\''path'\'');L(p.join(d,'\''scripts'\'','\''lib'\'','\''resolve-ecc-root'\''))"'
OTHER='node -e "require('\''other-plugin'\'')"'
ERROR='SyntaxError: missing ) after argument list'
record() {
  jq -n -c --arg type "$1" --arg command "$2" --arg stderr "$3" --arg time "$4" --arg session "$5" --arg version "$6" \
    '{type: "attachment", timestamp: $time, sessionId: $session, version: $version,
      attachment: {type: $type, hookName: "SessionStart:startup", command: $command, stderr: $stderr, exitCode: 1}}' | tr -d '\r'
}
failed() { record hook_non_blocking_error "$ECC" "Failed with non-blocking status code: [eval]:1 $ERROR" "$@"; }
quote() {
  jq -n -c --arg text "$(failed "$NOW" quoted 2.1.0)" --arg time "$NOW" \
    '{type: "user", timestamp: $time, sessionId: "s", version: "2.1.0", message: {content: ("hook_non_blocking_error " + $text)}}' | tr -d '\r'
}
transcripts() {
  CONFIG=$(mktemp -d "$WORK/config.XXXXXX")
  mkdir -p "$CONFIG/projects/a project/session/subagents"
  FILE="$CONFIG/projects/a project/session.jsonl"
}
step() { OUT=$("$BASH" "$WORK/step.sh" "$CONFIG" 2>&1); }
clean() { [[ $OUT == "ECC hooks that failed "*" -> none, $1 transcripts read"$'\nfail=0' ]]; }
reports() { [[ $OUT == "FAIL ECC hooks: "*", actual $1; a newest time before the last ECC reinstall needs no action"$'\nfail=1' ]]; }
clean_case() {
  local label=$1
  shift
  transcripts
  "$@" > "$FILE"
  step
  check "$label gives no FAIL" clean 1
}

transcripts
failed "$NOW" one 2.1.353 > "$FILE"
step
check "a failed ECC hook record gives a FAIL" reports "1 sessions, 1 records, CLI 2.1.353, the newest at $NOW; 1 transcripts read"

{ failed "$EARLIER" one 2.1.353; failed "$NOW" one 2.1.353; printf '{"type":"attachment","attachment":{"type":"hook_non_blocking_error'; } > "$FILE"
record hook_non_blocking_error "command hook 3" "[eval]:1 $ECC $ERROR" "$EARLIER" two 2.1.354 | awk '{printf "%s\r\n", $0}' \
  > "$CONFIG/projects/a project/session/subagents/agent.jsonl"
step
check "the FAIL counts sessions, records and versions, and finds ECC in stderr alone" \
  reports "2 sessions, 3 records, CLI 2.1.353 2.1.354, the newest at $NOW; 2 transcripts read"

mkdir "$WORK/bin"
for tool in find awk jq; do
  printf '#!/bin/bash\necho "+$$ +$PPID " >> "$STARTED"\nexec %q "$@"\n' "$(type -P "$tool")" > "$WORK/bin/$tool"
  chmod +x "$WORK/bin/$tool"
done
OUT=$(PATH="$WORK/bin:$PATH" STARTED="$WORK/started" TRACE="$WORK/trace" "$BASH" "$WORK/step.sh" "$CONFIG" 2>&1)
STARTED=$(cat "$WORK/started" "$WORK/trace" | grep -o -E '^\++[0-9]+ (\+[0-9]+ )?' | tr -s '+ ' '\n\n' | grep . | sort -u | grep -c '')
STARTED=$((STARTED - 1))
few() { [[ $OUT == FAIL* ]] && [ "$STARTED" -ge 4 ] && [ "$STARTED" -le 5 ]; }
check "the step starts $STARTED processes, at most 5" few

clean_case "a successful ECC hook record" record hook_success "$ECC" "hook_non_blocking_error $ERROR" "$NOW" s 2.1.353
clean_case "a failed hook record of another plugin" record hook_non_blocking_error "$OTHER" "[eval]:1 $OTHER $ERROR" "$NOW" s 2.1.353
clean_case "the error quoted in ordinary text" quote
clean_case "a failed ECC hook record older than 24 hours" failed "$OLD" s 2.1.353
clean_case "a failed ECC hook record without a SyntaxError" record hook_non_blocking_error "$ECC" "Error: Cannot find module" "$NOW" s 2.1.353

transcripts
failed "$NOW" s 2.1.353 > "$FILE"
touch -t "$(printf '%(%Y%m%d%H%M)T' "$((EPOCHSECONDS - 90000))")" "$FILE"
step
check "a transcript unchanged for 24 hours is not read" clean 0

transcripts
failed "$NOW" s 2.1.353 > "$FILE"
mv "$CONFIG/projects" "$WORK/moved"
ln -s "$WORK/moved" "$CONFIG/projects"
if [ -L "$CONFIG/projects" ]; then
  step
  check "a projects directory that is a symbolic link is read" reports "1 sessions, 1 records, CLI 2.1.353, the newest at $NOW; 1 transcripts read"
else
  echo "a projects directory that is a symbolic link -> skipped, ln -s makes no link here"
fi

transcripts
{ failed "$NOW" s "private text"; failed "$NOW" s $'2.1.353\n'; failed "zprivate text" s 2.1.353; failed "$NOW"$'\n' s 2.1.353; } > "$FILE"
step
check "a version or a time of another form is not printed" reports "1 sessions, 2 records, CLI unknown, the newest at $NOW; 1 transcripts read"

failed "$NOW" s "$(printf '%033d' 0)" > "$FILE"
step
check "a version of 33 characters is not printed" reports "1 sessions, 1 records, CLI unknown, the newest at $NOW; 1 transcripts read"
failed "$NOW" s "$(printf '%032d' 0)" > "$FILE"
step
check "a version of 32 characters is printed" reports "1 sessions, 1 records, CLI $(printf '%032d' 0), the newest at $NOW; 1 transcripts read"
{ failed "$NOW" s 2.1.353 | jq -c 'del(.version)'; failed "$NOW" s 2.1.353 | jq -c '.version = 2'; } > "$FILE"
step
check "a record without a version text gives unknown" reports "1 sessions, 2 records, CLI unknown, the newest at $NOW; 1 transcripts read"

CONFIG="$WORK/absent"
step
check "no projects directory gives no FAIL" clean 0

transcripts
failed "$NOW" s 2.1.353 > "$FILE"
printf '#!/bin/bash\nexit 3\n' > "$WORK/bin/jq"
OUT=$(PATH="$WORK/bin:$PATH" STARTED="$WORK/started" "$BASH" "$WORK/step.sh" "$CONFIG" 2>&1)
undetermined() { [[ $OUT == "NOTE ECC hooks "*" -> not determined (exit=$1)$2; not counted into the exit status"$'\nfail=0' ]]; }
check "a jq that fails gives a NOTE" undetermined 3 ""
rm "$WORK/bin/jq"
printf '#!/bin/bash\n%q "$@"\nexit 4\n' "$(type -P find)" > "$WORK/bin/find"
failed "$OLD" s 2.1.353 > "$FILE"
OUT=$(PATH="$WORK/bin:$PATH" STARTED="$WORK/started" "$BASH" "$WORK/step.sh" "$CONFIG" 2>&1)
check "a find that fails gives a NOTE" undetermined 4 ", 1 transcripts read"
printf '#!/bin/bash\n%q "$@"\necho %q\necho %q\n' "$(type -P find)" "$WORK/outside.jsonl" "$CONFIG/projects/gone.jsonl" > "$WORK/bin/find"
failed "$NOW" s 2.1.353 > "$WORK/outside.jsonl"
OUT=$(PATH="$WORK/bin:$PATH" STARTED="$WORK/started" "$BASH" "$WORK/step.sh" "$CONFIG" 2>&1)
check "a transcript that cannot be read gives a NOTE, and a path outside projects is not read" undetermined 0 ", 1 transcripts read, 2 unreadable"

INSTALLED="$WORK/private folder/ecc"
mkdir -p "$INSTALLED/hooks"
LISTED=$(printf '[{"id":"ecc@ecc","installPath":"%s"}]' "$INSTALLED")
OLD_TEXT="$ECC.replace(/\\\\\\\\/g,'/')"
NEW_TEXT="$ECC.split(String.fromCharCode(92)).join('/')"
hooks() { printf '%s\n' "$@" | jq -n -R '{hooks: {Stop: [{hooks: [inputs | {type: "command", command: .}]}]}}' > "$INSTALLED/hooks/hooks.json"; }
text() { OUT=$(DELIVERY=$1 PLUGIN_JSON=${2-$LISTED} "$BASH" "$WORK/text.sh" 2>&1); }
old_text() { [[ $OUT == "FAIL ECC hook commands: "*"run scripts/$1.sh"$'\nfail=1' && $OUT != *"private folder"* ]]; }
note() { [[ $OUT == "NOTE ECC hook commands"*"$1"*"; not counted into the exit status"$'\nfail=0' && $OUT != *"private folder"* && $OUT != *$'\n'*$'\n'* ]]; }
quiet() { [[ $OUT == "ECC hook commands "*$'\nfail=0' ]]; }

hooks "$NEW_TEXT" "$OLD_TEXT"
text local
check "a hook command with four backslashes gives a FAIL that names install-local.sh" old_text install-local
text cloud
check "a hook command with four backslashes gives a FAIL that names bootstrap.sh outside local delivery" old_text bootstrap
hooks "$NEW_TEXT" "$OTHER.replace(/\\\\/g,'/')"
text local
check "hook commands with the marker and two backslashes give no FAIL and no NOTE" quiet
hooks "$OTHER"
text local
check "hook commands without the marker give a NOTE" note "cannot recognise ECC's hooks"
printf '{"hooks":' > "$INSTALLED/hooks/hooks.json"
text local
check "a hook file that is cut off gives a NOTE" note "not read"
: > "$INSTALLED/hooks/hooks.json"
text local
check "an empty hook file gives a NOTE" note "not read"
rm "$INSTALLED/hooks/hooks.json"
text local
check "an absent hook file gives a NOTE" note "not read"
text local '[]'
check "no ECC installed gives a NOTE" note "not read"

echo "fail -> $fails"
[ "$fails" -eq 0 ]
