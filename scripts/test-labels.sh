#!/bin/bash
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$DIR/labels.sh"
REAL="$DIR/../.github/labels.json"
fails=0

echo "test -f $SCRIPT -> $([ -f "$SCRIPT" ] && echo yes || echo no)"
echo "command -v jq -> $(command -v jq || echo none)"
if [ ! -f "$SCRIPT" ] || ! command -v jq >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'cd "$DIR" && rm -rf -- "$WORK"' EXIT
export CALLS="$WORK/calls" FIX="$WORK/fix"
SHA=0123456789abcdef0123456789abcdef01234567
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'STUB'
#!/bin/bash
echo "gh $*" >> "$CALLS"
[ "$1" = api ] || { echo "stub gh: unexpected call" >&2; exit 1; }
shift
method=GET path=
while [ $# -gt 0 ]; do
  case $1 in
    -X) method=$2; shift ;;
    -f | -H) shift ;;
    *) path=$1 ;;
  esac
  shift
done
deny() { [ ! -e "$FIX/$1" ] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; }; }
page() { jq --argjson n "${path##*=}" '.[($n - 1) * 100:$n * 100]'; }
case "$method $path" in
  'POST repos/{owner}/{repo}/labels' | 'PATCH repos/{owner}/{repo}/labels/'*) deny no-create; exit ;;
  'POST repos/{owner}/{repo}/issues/'[37]/labels) deny no-add; exit ;;
  'DELETE repos/{owner}/{repo}/issues/'[37]/labels/*) deny no-remove; exit ;;
  'GET '*) ;;
  *) echo "stub gh: unexpected method" >&2; exit 1 ;;
esac
case $path in
  'repos/{owner}/{repo}/labels?per_page=100&page='*) page < "$FIX/labels.json" ;;
  'repos/{owner}/{repo}/pulls/7/files?per_page=100&page='*) jq -R '{filename: .}' "$FIX/diff.txt" | jq -s . | page ;;
  'repos/{owner}/{repo}/pulls/7' | 'repos/{owner}/{repo}/issues/3') cat "$FIX/item.json" ;;
  'repos/{owner}/{repo}') echo '{"default_branch":"main"}' ;;
  'repos/{owner}/{repo}/commits/'*)
    [ -e "$FIX/no-commit-${path##*/}" ] && { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    echo '{}' ;;
  'repos/{owner}/{repo}/contents/.github/workflows?ref='*)
    [ -e "$FIX/wf-error" ] && { echo "gh: Server Error (HTTP 500)" >&2; exit 1; }
    ref=${path##*ref=}
    [ -d "$FIX/wf/$ref" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    for f in "$FIX/wf/$ref"/*; do jq -n --arg p ".github/workflows/${f##*/}" --arg t "$([ -d "$f" ] && echo dir || echo file)" '{type: $t, path: $p}'; done | jq -s . ;;
  'repos/{owner}/{repo}/contents/.github/workflows/'*)
    ref=${path##*ref=} name=${path%%\?*}
    cat "$FIX/wf/$ref/${name##*/}" ;;
  *) echo "stub gh: unexpected api path" >&2; exit 1 ;;
esac
STUB
chmod +x "$WORK/bin/gh"

cat > "$WORK/labels.json" <<'JSON'
{"families": [
  {"name": "type", "mode": "single", "labels": [
    {"name": "type/feat", "color": "a2eeef", "description": "Type feat"},
    {"name": "type/fix", "color": "d73a4a", "description": "Type fix"}]},
  {"name": "size", "mode": "single", "labels": [
    {"name": "size/M", "color": "fef2c0", "description": "Band M"},
    {"name": "size/L", "color": "f9c48c", "description": "Band L"}]},
  {"name": "area", "mode": "several", "paths": {"config/": "area/config", "scripts/": "area/scripts", "docs/": "area/docs"}, "labels": [
    {"name": "area/config", "color": "1d76db", "description": "Changes under config/"},
    {"name": "area/scripts", "color": "1d76db", "description": "Changes under scripts/"},
    {"name": "area/docs", "color": "1d76db", "description": "Changes under docs/"}]},
  {"name": "research", "mode": "several", "labels": [],
    "pattern": {"name": "hyp/<n>", "color": "006b75", "description": "Works on hypothesis HYP-<n>"}},
  {"name": "signal", "mode": "several", "labels": [
    {"name": "review/escalation", "color": "d93f0b", "description": "Escalated"},
    {"name": "agent/reviewed", "color": "ededed", "description": "Reviewed"},
    {"name": "wontfix", "color": "ffffff", "description": "Will not be fixed"}]}
]}
JSON

fixture() {
  rm -rf -- "$FIX"
  mkdir -p "$FIX"
  : > "$CALLS"
  printf '%s\n' "$1" > "$FIX/labels.json"
  printf '{"labels": %s, "head": {"sha": "%s"}, "base": {"ref": "release"}}\n' "${2:-[]}" "$SHA" > "$FIX/item.json"
}

workflow() {
  mkdir -p "$FIX/wf/$1"
  printf '%s\n' "$3" > "$FIX/wf/$1/$2"
}

run() {
  OUT=$(PATH="$WORK/bin:$PATH" bash "$SCRIPT" "$@" 2>&1)
  CODE=$?
}

expect() {
  local label=$1 want=$2 verdict=pass kind text
  shift 2
  [ "$CODE" -eq "$want" ] || { verdict=FAIL; label="$label, exit $CODE"; }
  while [ $# -gt 0 ]; do
    kind=$1 text=$2
    shift 2
    case $kind in
      out) grep -qxF -- "$text" <<<"$OUT" || { verdict=FAIL; label="$label, no output [$text]"; } ;;
      call) grep -qxF -- "$text" "$CALLS" || { verdict=FAIL; label="$label, no call [$text]"; } ;;
      nocall) ! grep -qF -- "$text" "$CALLS" || { verdict=FAIL; label="$label, call with [$text]"; } ;;
    esac
  done
  [ "$verdict" = pass ] || { fails=$((fails + 1)); printf '%s\n' "$OUT" | sed 's/^/  | /'; }
  echo "$label -> $verdict"
}

R='repos/{owner}/{repo}'
L='--file '"$WORK/labels.json"
HAVE='[{"name":"type/feat","color":"A2EEEF","description":"Type feat"},{"name":"type/fix","color":"000000","description":"Type fix"},{"name":"keep-me","color":"111111","description":"Unlisted"},{"name":"size/L","color":"f9c48c","description":"Band L"}]'

fixture "$HAVE"
run sync $L
expect 'sync creates missing labels, updates changed ones and leaves unlisted ones' 1 \
  call "gh api -X POST $R/labels -f name=size/M -f color=fef2c0 -f description=Band M" \
  call "gh api -X PATCH $R/labels/type%2Ffix -f color=d73a4a -f description=Type fix" \
  out 'label type/feat -> unchanged' \
  out 'label agent/reviewed -> refused: name or description refers to AI, an agent, Claude or a model' \
  nocall 'type/feat' nocall 'type%2Ffeat' nocall 'keep-me' nocall 'agent' nocall 'DELETE' nocall '/issues/'

jq '.families[0].labels += [{"name": "keep-me", "description": "Unlisted"}]' "$WORK/labels.json" > "$WORK/nocolour.json"
fixture "$HAVE"
run sync --file "$WORK/nocolour.json"
expect 'sync reports a listed label without a colour' 1 \
  out 'label keep-me -> not updated: colour is not six hex digits' nocall 'keep-me'

fixture "$HAVE" '[{"name":"type/fix"},{"name":"size/M"},{"name":"review/escalation"},{"name":"keep-me"}]'
run apply pr 7 $L --add type/feat --add size/L --remove review/escalation
expect 'apply replaces the label of each single family and removes a cleared signal' 0 \
  call "gh api -X POST $R/issues/7/labels -f labels[]=type/feat -f labels[]=size/L" \
  call "gh api -X DELETE $R/issues/7/labels/type%2Ffix" call "gh api -X DELETE $R/issues/7/labels/size%2FM" \
  call "gh api -X DELETE $R/issues/7/labels/review%2Fescalation" nocall 'keep-me' nocall 'name='
[ "$(grep -n -m1 ' -X POST ' "$CALLS" | cut -d: -f1)" -lt "$(grep -n -m1 ' -X DELETE ' "$CALLS" | cut -d: -f1)" ] || CODE=9
expect 'apply adds labels before it removes any' 0

fixture "$HAVE" '[{"name":"type/fix"}]'
touch "$FIX/no-add"
run apply pr 7 $L --add type/feat --add size/L
expect 'apply removes no label where the addition fails, and names each label' 1 \
  out 'label type/feat -> not added: exit=1: HTTP 403: Resource not accessible by integration' \
  out 'label size/L -> not added: exit=1: HTTP 403: Resource not accessible by integration' \
  out 'label type/fix -> not removed: the addition failed' out 'labels apply -> refused or failed=3' nocall 'DELETE'

fixture "$HAVE" '[{"name":"type/fix"}]'
touch "$FIX/no-remove"
run apply pr 7 $L --add type/feat
expect 'apply names a label whose removal fails' 1 out 'label type/feat -> added' \
  out 'label type/fix -> not removed: exit=1: HTTP 403: Resource not accessible by integration' out 'labels apply -> refused or failed=1'

fixture "$HAVE"
run apply pr 7 $L --add size/L --add size/M
expect 'apply refuses a second label of one single family in one call' 1 \
  out 'label size/M -> refused: family size already takes size/L in this call' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=size/L"

fixture "$HAVE"
run apply pr 7 $L --add agent/reviewed --add wontfix --add unlisted --add type/feat
expect 'apply refuses attribution, never-apply and unlisted labels' 1 \
  out 'label agent/reviewed -> refused: name or description refers to AI, an agent, Claude or a model' \
  out 'label wontfix -> refused: on the never-apply list' \
  out "label unlisted -> refused: not listed in $WORK/labels.json" \
  call "gh api -X POST $R/issues/7/labels -f labels[]=type/feat" nocall 'agent/reviewed' nocall 'wontfix'

fixture "$HAVE"
workflow "$SHA" label.yml 'on:
  pull_request:
    types: [labeled]
jobs:
  x:
    if: github.event.label.name == '"'"'type/feat'"'"'
  y:
    runs-on: ubuntu-latest'
run apply pr 7 $L --add type/feat --add size/L
expect 'apply refuses every label while a head workflow triggers on labeled' 1 \
  out 'workflow .github/workflows/label.yml at '"$SHA"' -> label trigger=1, label test=1, label event=0' \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' \
  out 'label size/L -> refused: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE"
workflow "$SHA" gate.yml 'on: pull_request
jobs:
  x:
    if: contains(github.event.pull_request.labels.*.name, '"'"'TYPE/FEAT'"'"')'
run apply pr 7 $L --add type/feat --add size/L
expect 'apply refuses only the label a workflow tests, matching its name case-insensitively' 1 \
  out 'workflow .github/workflows/gate.yml at '"$SHA"' -> label trigger=0, label test=1, label event=0' \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=size/L" nocall 'type/feat'

mkdir -p "$WORK/badgrep" && printf '#!/bin/bash\nexit 134\n' > "$WORK/badgrep/grep" && chmod +x "$WORK/badgrep/grep"
: > "$CALLS"
OUT=$(PATH="$WORK/badgrep:$WORK/bin:$PATH" bash "$SCRIPT" apply pr 7 $L --add type/feat --add size/L --add wontfix --add agent/reviewed 2>&1); CODE=$?
expect 'apply refuses the label a workflow tests, never-apply and attribution labels while every grep exits 134' 1 \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' \
  out 'label wontfix -> refused: on the never-apply list' \
  out 'label agent/reviewed -> refused: name or description refers to AI, an agent, Claude or a model' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=size/L" nocall 'type/feat' nocall 'wontfix' nocall 'agent/reviewed'

jq '.families[1].labels += [{"name": "size/[L]", "color": "ffffff", "description": "Band [L]"}, {"name": "size/*", "color": "ffffff", "description": "Band *"}]' "$WORK/labels.json" > "$WORK/glob.json"
for g in 'size/[L]' 'size/*'; do
  fixture "$HAVE"
  workflow "$SHA" gate.yml 'on: pull_request
jobs:
  x:
    if: github.event.label.name == '"'"'size/L'"'"''
  run apply pr 7 --file "$WORK/glob.json" --add "$g"
  expect "apply matches the label [$g] only to itself while a workflow tests size/L" 0 \
    call "gh api -X POST $R/issues/7/labels -f labels[]=$g"
done

fixture "$HAVE"
workflow "$SHA" ci.yml 'on: push'
run apply pr 7 $L --add size/L
expect 'apply refuses nothing while no workflow names a label' 0 \
  out 'workflow .github/workflows/ci.yml at '"$SHA"' -> label trigger=0, label test=0, label event=0' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=size/L"

fixture "$HAVE"
workflow "$SHA" prefix.yml 'on:
  pull_request:
    types: [labeled]
jobs:
  x:
    if: startsWith(github.event.label.name, '"'"'size/'"'"')'
run apply pr 7 $L --add type/feat
expect 'apply refuses every label while a workflow tests label names other than by a literal compare' 1 \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE"
workflow "$SHA" big.yml "on: pull_request
jobs:
  x:
    if: startsWith(github.event.label.name, 'size/')
    steps:
$(printf '      - run: echo %06d\n' $(seq 1 8000))"
run apply pr 7 $L --add type/feat
expect 'apply refuses every label while a workflow over 64 KiB tests label names near its start' 1 \
  out 'workflow .github/workflows/big.yml at '"$SHA"' -> label trigger=0, label test=1, label event=0' \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' nocall ' -X '

for case in "github.event.label.name != 'size/L'" "!contains(github.event.pull_request.labels.*.name, 'size/L')" \
  "github.event.label.name == 'size/L' || true" "github.event['label'].name == 'size/L'"; do
  fixture "$HAVE"
  workflow "$SHA" cond.yml "on:
  pull_request:
    types: [labeled]
jobs:
  x:
    if: $case"
  run apply pr 7 $L --add type/feat
  expect "apply refuses every label while a labeled workflow tests [$case]" 1 \
    out 'label type/feat -> refused: a workflow triggers on or tests this label' nocall ' -X '
done

fixture "$HAVE"
workflow release target.yml 'on:
  pull_request_target:
    types: [labeled]'
run apply pr 7 $L --add size/L
expect 'apply refuses a label a base-branch workflow triggers on' 1 \
  out 'workflow .github/workflows/target.yml at release -> label trigger=1, label test=0, label event=0' \
  out 'label size/L -> refused: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE"
workflow main issues.yml 'on:
  issues:
  pull_request:
    types: [opened]'
run apply issue 3 $L --add type/feat
expect 'apply refuses issue labels while a workflow names the issues event' 1 \
  out 'label type/feat -> refused: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE"
touch "$FIX/no-commit-$SHA"
run apply pr 7 $L --add size/L
expect 'apply refuses labels when the head commit cannot be read' 1 \
  out 'label size/L -> refused: workflow scan incomplete' nocall ' -X '

fixture "$HAVE"
workflow main any.yml 'on: { pull_request: { types: [opened, labeled] } }'
run apply pr 7 $L --add size/L
expect 'apply refuses every label while a default-branch workflow fires on any label' 1 \
  out 'label size/L -> refused: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE" '[{"name":"size/M"}]'
workflow main ci.yml 'on: push
jobs:
  x:
    if: contains(github.event.pull_request.labels.*.name, '"'"'size/M'"'"')'
run apply pr 7 $L --add size/L
expect 'apply refuses a label whose removal a workflow tests' 1 \
  out 'label size/L -> refused: removing another size label: a workflow triggers on or tests this label' nocall ' -X '

fixture "$HAVE"
touch "$FIX/wf-error"
run apply pr 7 $L --add size/L
expect 'apply refuses labels when the workflow scan fails' 1 \
  out 'label size/L -> refused: workflow scan incomplete' nocall ' -X '

fixture "$HAVE"
touch "$FIX/no-create"
run apply pr 7 $L --add hyp/12 --add size/L
expect 'without permission to create labels apply adds only existing ones' 1 \
  out 'label hyp/12 -> refused: missing from the repository and not created: exit=1: HTTP 403: Resource not accessible by integration' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=size/L"
run sync $L
expect 'without permission to create labels sync reports each one' 1 \
  out 'label size/M -> not created: exit=1: HTTP 403: Resource not accessible by integration'

fixture "$HAVE" '[{"name":"size/L"}]'
touch "$FIX/no-create"
run apply pr 7 $L --add size/M --add size/L
expect 'a single-family label that cannot be created leaves the family label in place' 1 \
  out 'label size/M -> refused: missing from the repository and not created: exit=1: HTTP 403: Resource not accessible by integration' \
  out 'label size/L -> already present' nocall '/issues/'

fixture "$HAVE" '[{"name":"x,y"}]'
run apply pr 7 $L --remove 'x,y'
expect 'apply refuses to remove a name holding a comma' 1 \
  out 'label x,y -> refused: name is empty, a dot segment, starts with a dash or holds a comma or control character' nocall ' -X '

for name in . ..; do
  fixture "$HAVE" "[{\"name\":\"$name\"}]"
  run apply pr 7 $L --remove "$name"
  expect "apply refuses to remove a name that is the dot segment [$name]" 1 \
    out "label $name -> refused: name is empty, a dot segment, starts with a dash or holds a comma or control character" nocall ' -X '
done

fixture "$HAVE"
run apply pr 7 $L --remove ''
expect 'apply refuses to remove an empty name' 1 \
  out 'label  -> refused: name is empty, a dot segment, starts with a dash or holds a comma or control character' nocall ' -X '

fixture "$HAVE" '[{"name":"-x"}]'
run apply pr 7 $L --remove -x
expect 'apply refuses to remove a name that starts with a dash' 1 \
  out 'label -x -> refused: name is empty, a dot segment, starts with a dash or holds a comma or control character' nocall ' -X '

fixture "$HAVE" '[{"name":"x\u001by"}]'
run apply pr 7 $L --remove $'x\ey'
expect 'apply refuses to remove a name holding an escape character' 1 \
  out $'label x\ey -> refused: name is empty, a dot segment, starts with a dash or holds a comma or control character' nocall ' -X '

fixture "$HAVE"
run apply issue 3 $L --add hyp/12 --add hyp/0 --add hyp/x
expect 'apply creates a pattern label on an issue, scanning the default branch only' 1 \
  call "gh api -X POST $R/labels -f name=hyp/12 -f color=006b75 -f description=Works on hypothesis HYP-12" \
  call "gh api $R/issues/3" call "gh api -X POST $R/issues/3/labels -f labels[]=hyp/12" \
  out "label hyp/0 -> refused: not listed in $WORK/labels.json" nocall "ref=$SHA" nocall 'ref=release'

git init -q "$WORK/repo" && cd "$WORK/repo" || { echo "git init -> failed, not run"; exit 1; }
mkdir -p config scripts docs
git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m base && git tag base
touch config/a scripts/b
git add . && git -c user.name=t -c user.email=t@example.com commit -q -m change
fixture "$HAVE" '[{"name":"area/docs"},{"name":"area/config"}]'
printf 'config/x\nscripts/y\n' > "$FIX/diff.txt"
run apply pr 7 $L --areas
expect 'apply sets the area labels from the pull request diff, not the local checkout' 0 \
  out 'area labels from the files of pull request 7 -> area/config area/scripts' \
  call "gh api -X POST $R/issues/7/labels -f labels[]=area/scripts" \
  call "gh api -X DELETE $R/issues/7/labels/area%2Fdocs" \
  call "gh api -X POST $R/labels -f name=area/scripts -f color=1d76db -f description=Changes under scripts/"

{ seq -f 'other/%g' 1 100; echo docs/z; } > "$FIX/diff.txt"
run apply pr 7 $L --areas
expect 'apply reads the second page of the changed files' 0 \
  out 'area labels from the files of pull request 7 -> area/docs' call "gh api $R/pulls/7/files?per_page=100&page=2" nocall 'page=3'

printf 'docs/z\n' > "$FIX/diff.txt"
run apply pr 7 $L --areas
expect 'apply ignores the paths the local HEAD changes' 0 \
  out 'area labels from the files of pull request 7 -> area/docs' \
  call "gh api -X DELETE $R/issues/7/labels/area%2Fconfig"

mkdir -p "$WORK/badjq" && printf '#!/bin/bash\n[[ " $* " != *" %s "* ]] || { echo >> "$FIX/reads"; [ "$(wc -l < "$FIX/reads")" -ne "${BAD_READ:-0}" ] || exit 2; }\n[[ " $* " != *" --slurpfile "* ]] || exit 2\nexec "%s" "$@"\n' "$WORK/labels.json" "$(command -v jq)" > "$WORK/badjq/jq" && chmod +x "$WORK/badjq/jq"
fixture "$HAVE" '[{"name":"area/docs"},{"name":"area/config"}]'
printf 'docs/z\n' > "$FIX/diff.txt"
OUT=$(PATH="$WORK/badjq:$WORK/bin:$PATH" bash "$SCRIPT" apply pr 7 $L --areas 2>&1); CODE=$?
expect 'apply sets the area labels where jq opens no file given to --slurpfile' 0 \
  out 'area labels from the files of pull request 7 -> area/docs' \
  call "gh api -X DELETE $R/issues/7/labels/area%2Fconfig" nocall 'area%2Fdocs'

rm -f "$FIX/reads" && : > "$CALLS"
OUT=$(BAD_READ=2 PATH="$WORK/badjq:$WORK/bin:$PATH" bash "$SCRIPT" apply pr 7 $L --areas 2>&1); CODE=$?
expect 'apply removes no area label where the label file cannot be read again' 2 \
  out "jq .families $WORK/labels.json -> area labels not read" out 'labels -> not run' nocall ' -X '

jq '.families[2].paths = "docs/"' "$WORK/labels.json" > "$WORK/badpaths.json"
: > "$CALLS"
run apply pr 7 --file "$WORK/badpaths.json" --areas
expect 'apply removes no area label where the path map is not an object' 2 out 'labels -> not run' nocall ' -X '

run apply issue 3 $L --areas
expect 'apply refuses --areas on an issue' 2 nocall 'issues/3'

jq 'del(.families[].paths)' "$WORK/labels.json" > "$WORK/nopaths.json"
fixture "$HAVE" '[{"name":"keep-me"},{"name":"area/docs"}]'
printf 'config/x\n' > "$FIX/diff.txt"
run apply pr 7 --file "$WORK/nopaths.json" --areas
expect 'apply --areas with no path map removes no label' 0 \
  out 'area labels from the files of pull request 7 -> none' nocall ' -X '

fixture "$(jq -n '[range(100) | {name: "x\(.)", color: "111111", description: ""}] + [{name: "type/feat", color: "a2eeef", description: "Type feat"}]')"
run sync $L
expect 'sync reads the second page of the labels' 1 out 'label type/feat -> unchanged' call "gh api $R/labels?per_page=100&page=2" nocall 'page=3'

fixture "$HAVE"
workflow main README.md 'Runs when labeled'
run sync $L
expect 'sync ignores a file that is no workflow' 1 out 'label size/M -> created' nocall 'README.md'

fixture "$HAVE"
mkdir -p "$FIX/wf/main/nested.yml"
run sync $L
expect 'sync ignores a directory in the workflow listing' 1 out 'workflow scan -> complete' \
  out 'label size/M -> created' nocall 'nested.yml'

HELD='a workflow on the default branch runs on the label event'
fixture "$HAVE"
workflow main CI.YML 'on: label'
run sync $L
expect 'sync scans a workflow file with an upper-case extension' 1 \
  out 'workflow .github/workflows/CI.YML at main -> label trigger=0, label test=0, label event=1' \
  out "label size/M -> refused: $HELD" nocall ' -X '

for wf in 'on: label' 'jobs:'; do
  fixture "$HAVE"
  workflow main label.yml "$wf"
  run sync $L
  expect "sync creates and updates no label while the default branch holds [$wf]" 1 out "label size/M -> refused: $HELD" \
    out "label type/fix -> refused: $HELD" out 'label type/feat -> unchanged' nocall ' -X '
done

fixture "$HAVE"
touch "$FIX/wf-error"
run sync $L
expect 'sync creates and updates no label while the workflow scan is incomplete' 1 \
  out 'label size/M -> refused: workflow scan incomplete' out 'label type/fix -> refused: workflow scan incomplete' nocall ' -X '

fixture "$HAVE"
workflow main label.yml 'on: label'
run apply pr 7 $L --add type/feat --add size/M
expect 'apply adds an existing label and creates none while a default-branch workflow runs on label' 1 \
  out "label size/M -> refused: missing from the repository and not created: $HELD" \
  call "gh api -X POST $R/issues/7/labels -f labels[]=type/feat" nocall 'name='

fixture "$HAVE"
workflow "$SHA" label.yml 'on: label'
run apply pr 7 $L --add size/M
expect 'apply creates a label while only the head holds a workflow on label' 0 out 'label size/M -> created' out 'label size/M -> added'

on_block() {
  local label=$1 trigger=$2 event=$3 want=1 result='refused: a workflow triggers on or tests this label'
  fixture "$HAVE"
  workflow main on.yml "$4"
  run apply issue 3 $L --add hyp/12
  case $trigger$event in
    00) want=0 result=created ;;
    01) result="refused: missing from the repository and not created: $HELD" ;;
  esac
  expect "on block: $label" "$want" out "label hyp/12 -> $result" \
    out "workflow .github/workflows/on.yml at main -> label trigger=$trigger, label test=0, label event=$event"
}
on_block 'labeled in comments, a step name and issues in permissions do not count' 0 0 $'# runs when labeled\non: # labeled\n  push: # unlabeled, issues\n# labeled\npermissions:\n  issues: write\njobs:\n  x:\n    steps:\n      - name: list labeled items\n        run: gh issue list'
on_block 'an input named label or issues does not count' 0 0 $'on:\n  workflow_dispatch:\n    inputs:\n      label:\n        description: Don\'t use [x], use "a: b"\n      issues:\n        type: string\njobs:'
on_block 'an input named label in braces does not count' 0 0 'on: { workflow_dispatch: { inputs: { label: { type: string } } }, push: { branches: ["x}"] } }'
on_block 'cron and glob strings can be read' 0 0 $'on:\r\n  schedule:\r\n    - cron: \'0 0 * * *\' # labeled\r\n  push:\r\n    branches: [\'v*\', "!x"]\r\njobs:\r'
on_block 'a double-quoted key' 1 0 $'"on":\n  pull_request:\n    types: ["labeled"]'
on_block 'a single-quoted key' 1 0 $'\'on\' :\n  pull_request:\n    types:\n    - unlabeled'
on_block 'the block goes on after a blank line, a comment and items in column 0' 1 0 $'on:\n- push\n\n# x\n- issues\njobs:'
on_block 'the block ends at the next key in column 0' 0 0 $'on:\n- push\nenv:\n  label: labeled'
on_block 'label as a scalar' 0 1 'on: label # x'
on_block 'label as a scalar on the next line' 0 1 $'on:\n  "label"'
on_block 'label in a list' 0 1 $'on: [push,\n  \'label\']'
on_block 'label as an item' 0 1 $'on:\n  - push\n  - label'
on_block 'label as a key' 0 1 $'on:\n    push:\n        branches: [a]\n    label :\n        types: [created]'
on_block 'label as a key in braces' 0 1 $'on:\n  { push: { branches: [a, b] }, label: { types: [created] } }'
on_block 'issues as a key' 1 0 $'on:\n  issues:\n    types: [opened]'
on_block 'no on key counts as triggering' 1 1 $'name: x\njobs:'
on_block 'two on keys count as triggering' 1 1 $'on: push\n"on": push'
on_block 'an empty block counts as triggering' 1 1 $'on:\njobs:'
on_block 'an alias counts as triggering' 1 1 $'x: &a [labeled]\non:\n  pull_request:\n    types: *a'
on_block 'an explicit key counts as triggering' 1 1 $'on:\n  push:\n  ? label'
on_block 'an anchored event counts as triggering' 1 1 'on: [push, &a label]'
on_block 'a map in a list counts as triggering' 1 1 'on: [push, { label: { types: [created] } }]'
on_block 'a map in an item counts as triggering' 1 1 $'on:\n  - push\n  - { label: { types: [created] } }'
on_block 'a quote inside plain text hides no event' 0 1 $'on: {push: {branches: [a \']}, label: null, release: {branches: [b \']}}'
on_block 'a quote inside plain text hides no labeled type' 1 0 $'on: {pull_request: {branches: [a \'], types: [labeled], paths: [b \']}}'
on_block 'a quote after a colon inside plain text counts as triggering' 1 1 "on: {push: {branches: [a:'b]}, label: {types: [c:']}}"
on_block 'a Unicode line separator counts as triggering' 1 1 $'on:\n  push: # x\xe2\x80\xa8  label:'
on_block 'a Unicode next line counts as triggering' 1 1 $'on:\n  push: # x\xc2\x85  label:'
on_block 'a wide space before # starts no comment' 0 1 $'on: {push: null, x: a\xe3\x80\x80#, label: null,\n  y: null}'
on_block 'a merge key counts as triggering' 1 1 $'on:\n  <<: {label: null}\n  push:'
on_block 'an escaped key beside an on line inside a string counts as triggering' 1 1 $'name: "x\non: push\ny"\n"o\\u006E": label'
on_block 'an aliased key beside an on line inside a string counts as triggering' 1 1 $'k: &a on\nname: "x\non: push\ny"\n*a : label'
on_block 'a map after a document marker counts as triggering' 1 1 $'--- {name: "x\non: push\ny", "o\\x6e": label}'
on_block 'a document marker alone can be read' 0 0 $'---\non: push'
on_block 'a block over 16 KiB counts as triggering' 1 1 "on: [$(printf 'push, %.0s' {1..3000})push]"
on_block 'a line of a list that starts with a quote after plain text counts as triggering' 1 1 $'on: [push\n  \', label, a \']'
on_block 'a line of a list that starts with a dash and a quote after plain text counts as triggering' 1 1 $'on: {push: {branches: [a\n    - \']}, label: null, release: {branches: [b \']}}'
on_block 'quoted items and keys after a closed list can be read' 0 0 $'on:\n  push:\n    branches: [main]\n    paths:\n      - \'a/**\'\n      - "b"\n  "release":'
on_block 'closing brackets before their opening ones count as triggering' 1 1 $'on:\n  workflow_dispatch:\n    inputs: { x: a }\n    y: a ]]\n  pull_request: {branches: [a\n      - \'], types: [labeled], paths: [b \']}\n  schedule: b [['
on_block 'a quote right after a colon counts as triggering' 1 1 $'on: {"push":\'x} # \', label: }'
on_block 'a byte order mark before the key' 0 0 $'\xef\xbb\xbfon: push'
on_block 'a # right after a closing quote counts as triggering' 1 1 $'on: \'label\'# x'
on_block 'a # inside quotes counts as triggering' 1 1 $'on:\n  push:\n    branches: ["a # b"]'
on_block 'a # after a doubled quote counts as triggering' 1 1 $'on: { push: { branches: [\'a\'\' # b\'] }, label: }'
on_block 'an escape in double quotes counts as triggering' 1 1 'on: "lab\u0065l"'
on_block 'a string over two lines counts as triggering' 1 1 $'on:\n  push:\n    branches: ["a\n      b"]'
on_block 'a bracket closed in column 0 counts as triggering' 1 1 $'on: [\n  push,\nlabel\n]'
on_block 'an item on the line after its dash counts as triggering' 1 1 $'on:\n  - push\n  -\n    label'

fixture '[]'
run sync --file "$REAL"
want=$(jq '[.families[] | .labels[]?] | length' "$REAL" | tr -d '\r')
got=$(grep -c ' -> created$' <<<"$OUT")
[ "$got" = "$want" ] || CODE=9
expect "the harness label file passes every check and creates its $want labels" 0

echo "fail -> $fails"
[ "$fails" -eq 0 ]
