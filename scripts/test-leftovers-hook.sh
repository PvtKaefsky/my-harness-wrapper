#!/bin/bash
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$SRC/scripts/leftovers-hook.sh"
fails=0

for f in scripts/leftovers-hook.sh scripts/leftovers.sh; do
  echo "test -f $SRC/$f -> $([ -f "$SRC/$f" ] && echo yes || echo no)"
  [ -f "$SRC/$f" ] || { echo "fail -> not run"; exit 1; }
done

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin" ST="$WORK/state" REPO="$WORK/repo" CFG="$WORK/cfg"
LOG="$CFG/my-harness/leftovers.jsonl"
mkdir -p "$BIN" "$ST" "$WORK/plain" "$WORK/nodocker"

cat > "$BIN/docker" <<'EOF'
#!/bin/bash
st=${0%/*}/../state
printf '%s\n' "$*" >> "$st/calls"
case "$1 $2" in
  "info "*) ;;
  "ps -a") cat "$st/containers" ;;
  "image ls" | "volume ls" | "network ls") ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$BIN/docker"

NO_DOCKER_PATH=$(IFS=:; for d in $PATH; do
  if [ -e "$d/docker" ] || [ -e "$d/docker.exe" ]; then
    mkdir -p "$WORK/nodocker$d" && for f in "$d"/*; do case ${f##*/} in docker | docker.exe) ;; *) ln -s "$f" "$WORK/nodocker$d/" ;; esac; done
    d=$WORK/nodocker$d
  fi
  printf '%s:' "$d"
done)

git init -q "$REPO" && git -C "$REPO" config user.name test && git -C "$REPO" config user.email test@example.invalid &&
  git -C "$REPO" config commit.gpgsign false && git -C "$REPO" commit -q --allow-empty -m init

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
input() { jq -n -c --arg s "$1" --arg c "$2" '{session_id: $s, cwd: $c, hook_event_name: "SessionEnd", reason: "other"}'; }
run() {
  local path=$1 in=$2
  [ "${3:-}" = append ] || rm -f "$LOG"
  : > "$ST/calls"
  printf '%s' "$in" | PATH="$path" CLAUDE_CONFIG_DIR="$CFG" bash "$HOOK" > /dev/null 2>&1
  rc=$?
  count=0
  [ -f "$LOG" ] && count=$(grep -c '' "$LOG")
  echo "  exit=$rc lines=$count"
}
nolog() { [ "$rc" -eq 0 ] && [ ! -e "$LOG" ]; }
removed_nothing() { ! grep -qE '^(rm|image rm|volume rm|network rm)' "$ST/calls"; }
field() { jq -r --arg k "$1" '.[$k]' "$LOG" | tr -d '\r'; }

printf '%s\n' 'c-mine|T|S1|app-mine' 'c-other|OTHER|S2|app-other' 'c-user|||user-db' > "$ST/containers"
run "$BIN:$PATH" "$(input S1 "$WORK/plain")"
check 'one labelled container left gives one log line and exit 0' [ "$rc" -eq 0 -a "$count" -eq 1 ]
check 'the line carries exactly time, session, task, kind and name' \
  jq -e -s 'length == 1 and (.[0] | keys == ["kind", "name", "session", "task", "time"])' "$LOG" > /dev/null
check 'the line names the session, task, kind and name of the container' \
  [ "$(field session)|$(field task)|$(field kind)|$(field name)" = 'S1|T|container|app-mine' ]
check 'the time is UTC in ISO 8601' grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' <<< "$(field time)"
check 'the hook removes nothing' removed_nothing
run "$BIN:$PATH" "$(input S1 "$WORK/plain")" append
check 'a second run appends its line to the log' [ "$count" -eq 2 ]

printf '%s\n' 'c-other|OTHER|S2|app-other' 'c-user|||user-db' > "$ST/containers"
run "$BIN:$PATH" "$(input S1 "$WORK/plain")"
check 'with nothing left the hook writes nothing' nolog

printf '%s\n' 'c-mine|T|S1|app-mine' > "$ST/containers"
run "$NO_DOCKER_PATH" "$(input S1 "$WORK/plain")"
check 'with no docker on PATH the hook writes nothing and exits 0' nolog

git -C "$REPO" worktree add -q -b b-space "$WORK/wt a b" && bash "$SRC/scripts/leftovers.sh" --mark "$WORK/wt a b" --task T --session S1 > /dev/null
: > "$ST/containers"
run "$BIN:$PATH" "$(input S1 "$REPO")"
check 'a marked worktree in the input cwd gives one line' [ "$rc" -eq 0 -a "$count" -eq 1 ]
check 'a name holding spaces is kept whole' [ "$(field kind)|$(field name)" = "worktree|$(cd "$WORK/wt a b" && pwd -W 2>/dev/null || pwd)" ]
check 'the hook leaves the marked worktree in place' [ -d "$WORK/wt a b" ]

printf '%s\n' 'c-mine|T|S1|app-mine' > "$ST/containers"
for bad in 'not json' '' '{"cwd":"/"}' '{"session_id":{"x":1}}' '["S1"]'; do
  run "$BIN:$PATH" "$bad"
  check "a malformed input [$bad] writes nothing and exits 0" nolog
done
run "$BIN:$PATH" "$(input S1 "$WORK/missing")"
check 'a cwd that is no directory still logs the container' [ "$rc" -eq 0 -a "$count" -eq 1 ]

echo "fail -> $fails"
[ "$fails" -eq 0 ]
