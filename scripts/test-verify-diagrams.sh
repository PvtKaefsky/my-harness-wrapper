#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
VERIFY=${1:-$ROOT/scripts/verify.sh}
ID=diagrams@meklon-skills
FIRST="diagrams kit, the first of python3, python and py -3 that reports 3.10 or later ->"
PILLOW="diagrams kit, Pillow ->"
RENDERER="diagrams kit, the first renderer in the kit's order whose probe passes (a passing probe does not show that the renderer draws) ->"
NO_PYTHON="$RENDERER probes not run, no Python 3.10 or later was found"
fails=0

echo "test -f $VERIFY -> $([ -f "$VERIFY" ] && echo yes || echo no)"
if [ ! -f "$VERIFY" ]; then
  echo "fail -> not run"
  exit 1
fi

REAL=()
for cand in python3 python "py -3"; do
  read -r -a cmd <<< "$cand"
  path=$(type -P "${cmd[0]}") || continue
  "$path" "${cmd[@]:1}" -c 'import sys; sys.exit(sys.version_info < (3, 10))' >/dev/null 2>&1 </dev/null || continue
  REAL=("$path" "${cmd[@]:1}")
  break
done

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT

native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
script() { printf '#!/bin/bash\n%s\n' "$2" > "$1" && chmod +x "$1"; }
check() {
  local label=$1 verdict=pass
  shift
  "$@" || { verdict=FAIL; fails=$((fails + 1)); }
  echo "$label -> $verdict"
}

TOOLS="$WORK/tools"
LIVE="$WORK/live"
DEPLOY="$WORK/deploy"
PLUGIN="$WORK/plug'in \$(x)"
KIT="$PLUGIN/skills/illustration/scripts"
mkdir -p "$TOOLS" "$LIVE" "$DEPLOY/config" "$WORK/empty" "$WORK/pil/PIL" "$KIT"
for tool in awk basename bash cat chmod cmp cp cut cygpath date dirname env find git grep head iconv id jq ls \
  mkdir mktemp od perl readlink rm sed sh sort tail timeout touch tr uname uniq wc xargs; do
  path=$(type -P "$tool") && script "$TOOLS/$tool" "exec $(printf '%q' "$path") \"\$@\""
done
SEARCH="$TOOLS"
if command -v cygpath >/dev/null 2>&1; then SEARCH="$TOOLS:/usr/bin"; fi
script "$TOOLS/claude" 'if [ "$*" = "plugin list --json" ]; then cat "$STUB_PLUGINS"; else echo 0.0.0; fi'
echo '__version__ = "99.1"' > "$WORK/pil/PIL/__init__.py"
echo '[{"id":"other@x"}]' > "$WORK/none.json"
echo 'not json' > "$WORK/broken.json"
jq -n --arg id "$ID" '[{id: $id}]' > "$WORK/nopath.json"
jq -n --arg id "$ID" --arg p "$(native "$PLUGIN")" '[{id: $id, installPath: $p}]' > "$WORK/installed.json"

cp -R "$ROOT/git-hooks" "$ROOT/env" "$ROOT/scripts" "$DEPLOY/"
cp "$ROOT/config/CLAUDE.md" "$ROOT/config/settings.json" "$DEPLOY/config/"
cp "$ROOT/config/CLAUDE.md" "$LIVE/"
echo '#none' > "$DEPLOY/config/plugins.tsv"
printf '[core]\n\thooksPath = %s\n\tautocrlf = false\n[commit]\n\tgpgsign = false\n[tag]\n\tgpgsign = false\n' \
  "$(native "$DEPLOY/git-hooks")" > "$WORK/gitconfig"
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 KIT_RENDERER PYTHONPATH
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1 HARNESS_DIR=$DEPLOY HARNESS_ASSIGNEE=probe
export GIT_AUTHOR_NAME=Probe GIT_AUTHOR_EMAIL=probe@example.com
export GIT_COMMITTER_NAME=Probe GIT_COMMITTER_EMAIL=probe@example.com
git init -q -b main "$DEPLOY" && git -C "$DEPLOY" add -A && git -C "$DEPLOY" commit -q -m "chore: fixture"
jq --arg h "$(native "$DEPLOY")" '.env.HARNESS_DIR = $h | .enabledPlugins = {}' "$ROOT/config/settings.json" > "$LIVE/settings.json"
jq -n --arg c "$(git -C "$DEPLOY" rev-parse --short HEAD)" --arg d "$(native "$LIVE")" \
  --arg v "$(sed -n 's/^export BOOTSTRAP_VERSION=//p' "$ROOT/env/setup.sh" | tr -d '\r')" \
  '{commit: $c, config_dir: $d, bootstrap_version: $v}' > "$LIVE/.my-harness-wrapper.manifest.json"

stubs() {
  local spec
  BIN=$(mktemp -d "$WORK/bin.XXXXXX")
  for spec in "$@"; do script "$BIN/${spec%%=*}" "${spec#*=}"; done
}
answers() { printf 'case "$1" in --version) echo "Python %s" ;; *) echo "%s"; echo "FAIL on stderr" >&2; exit %s ;; esac' "$1" "${2:-}" "${3:-0}"; }
run() {
  local config=$1
  shift
  OUT=$(env CLAUDE_CONFIG_DIR="$config" PATH="$BIN:$SEARCH" STUB_PLUGINS="$WORK/installed.json" "$@" \
    "$BASH" "$VERIFY" 2>&1 <<< 'stdin data')
  RC=$?
  REPORT=$(grep -a '^diagrams kit, ' <<< "$OUT")
}
report_is() { [ "$REPORT" = "$(printf '%s\n' "$@")" ] || { printf 'report -> [%s]\n' "$REPORT"; return 1; }; }
healthy() {
  [ "$RC" -eq 0 ] && [ "${OUT##*$'\n'}" = "fail -> 0" ] && ! grep -a -q FAIL <<< "$OUT" && return
  echo "exit=$RC"
  grep -a -E 'FAIL|^fail -> ' <<< "$OUT"
  return 1
}
only_manifest() {
  [ "$RC" -eq 1 ] && [ "$(grep -a FAIL <<< "$OUT")" = "FAIL manifest: expected .my-harness-wrapper.manifest.json in $WORK/empty, actual absent" ] && return
  echo "exit=$RC"
  grep -a FAIL <<< "$OUT"
  return 1
}
case_is() {
  local label=$1
  shift
  check "$label: the report lines" report_is "$@"
  check "$label: no FAIL apart from the fixture's missing manifest, exit 1" only_manifest
}

stubs
run "$LIVE" STUB_PLUGINS="$WORK/none.json"
check "no Python on PATH: absent" report_is "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"
check "no Python on PATH, an installed harness: no FAIL, exit 0" healthy

OLD="diagrams kit, python3 --version -> 3.9.18, too old, the kit needs 3.10 or later"
stubs "python3=$(answers 3.9.18 "pillow 1.0")"
run "$LIVE" STUB_PLUGINS="$WORK/none.json"
check "python3 at 3.9.18: too old" report_is "$OLD" "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"
check "python3 at 3.9.18, an installed harness: no FAIL, exit 0" healthy

STORE='echo "Python was not found; run without arguments to install from the Microsoft Store" >&2; exit 49'
stubs "python3=$STORE" "python=$STORE" 'py=[ "$1" = -3 ] && [ "$2" = --version ] && echo "Python 3.15.0" || echo "pillow absent"'
run "$WORK/empty"
case_is "the Store stubs, then py -3, without Pillow" "$FIRST py -3, 3.15.0" "$PILLOW absent" "$RENDERER probes not run, the kit needs Pillow"

stubs "python3=$(answers 3.9.18)" "python=$(answers 3.10.0 "pillow 12.0.0")"
run "$WORK/empty" STUB_PLUGINS="$WORK/none.json"
case_is "python3 at 3.9.18, python at 3.10.0, the plugin not installed" \
  "$OLD" "$FIRST python, 3.10.0" "$PILLOW 12.0.0" "$RENDERER probes not run, $ID is not installed"

stubs "python3=$(answers 4.0.0 "pillow absent")"
run "$WORK/empty" STUB_PLUGINS="$WORK/none.json"
case_is "python3 at 4.0.0, no Pillow and no plugin: Pillow is the reason" \
  "$FIRST python3, 4.0.0" "$PILLOW absent" "$RENDERER probes not run, the kit needs Pillow"

stubs "python3=$(answers 3.12.1 "pillow 12.0.0")"
run "$WORK/empty" STUB_PLUGINS="$WORK/broken.json"
case_is "an unreadable plugin list is an error, not a missing plugin" \
  "$FIRST python3, 3.12.1" "$PILLOW 12.0.0" "$RENDERER probes not run, error: claude plugin list --json was not read"
run "$WORK/empty" STUB_PLUGINS="$WORK/nopath.json"
case_is "a listed plugin without an installPath is an error" \
  "$FIRST python3, 3.12.1" "$PILLOW 12.0.0" "$RENDERER probes not run, error: claude plugin list --json gives no single installPath for $ID"

stubs "python3=$(answers 3.12.1 "FAIL" 3)"
run "$WORK/empty"
case_is "a Python that prints FAIL on stdout and stderr and exits 3" \
  "$FIRST python3, 3.12.1" "$PILLOW not read, exit=3" "$RENDERER probes not run, error: exit=3 before Pillow was read"

stubs 'python3=case "$1" in --version) echo "Python 3.12.1" ;; *) echo "pillow ${PYTHON_MANAGER_AUTOMATIC_INSTALL-unset} ${PYLAUNCHER_ALLOW_INSTALL-unset} ${PYLAUNCHER_ALWAYS_INSTALL-unset}" ;; esac'
run "$WORK/empty" STUB_PLUGINS="$WORK/none.json" PYLAUNCHER_ALLOW_INSTALL=1 PYLAUNCHER_ALWAYS_INSTALL=1
check "a Python launcher is told to install nothing" grep -q -x -F -- "$PILLOW false unset unset" <<< "$REPORT"

if [ "${#REAL[@]}" -eq 0 ]; then
  echo "the kit cases -> not run, no Python 3.10 or later"
else
  quoted=$(printf '%q ' "${REAL[@]}")
  version=$("${REAL[@]}" --version 2>&1 </dev/null | tr -d '\r')
  START="$FIRST python3, ${version#Python }"

  stubs "python3=[ \"\$1\" = --version ] || set -- -I -S \"\$@\"; exec $quoted\"\$@\""
  run "$WORK/empty"
  case_is "a real Python without Pillow" "$START" "$PILLOW absent" "$RENDERER probes not run, the kit needs Pillow"

  stubs "python3=exec $quoted\"\$@\""
  kit() {
    local label=$1 want=$2
    cat > "$KIT/kit.py"
    shift 2
    run "$WORK/empty" PYTHONPATH="$(native "$WORK/pil")" "$@"
    case_is "$label" "$START" "$PILLOW 99.1" "$RENDERER $want"
  }
  run "$WORK/empty" PYTHONPATH="$(native "$WORK/pil")"
  check "an installed plugin without its kit is an error" grep -q -F -- "$RENDERER probes not run, error: FileNotFoundError: no kit.py in " <<< "$REPORT"

  kit "every probe fails" absent <<< 'RENDERERS = {"alpha": (None, lambda: False), "beta": (None, lambda: None)}'
  ORDERED='import sys
assert sys.stdin.read() == ""
RENDERERS = {"alpha": (None, lambda: False), "beta": (None, lambda: "/bin/beta"), "gamma": (None, lambda: True)}'
  kit "the first passing probe in the order of RENDERERS" beta <<< "$ORDERED"
  kit "an empty KIT_RENDERER" beta KIT_RENDERER= <<< "$ORDERED"
  kit "KIT_RENDERER names another order" gamma KIT_RENDERER="alpha, gamma,beta" <<< "$ORDERED"
  kit "KIT_RENDERER names only a renderer whose probe fails" absent KIT_RENDERER=alpha <<< "$ORDERED"
  kit "KIT_RENDERER names an unknown renderer" "probes not run, error: ValueError: unknown renderer delta" KIT_RENDERER=delta <<< "$ORDERED"
  kit "a kit that prints FAIL and raises it" "probes not run, error: RuntimeError: fail one fail two" <<< 'import os, sys
print("FAIL printed")
print("FAIL printed", file=sys.stderr)
os.system("echo FAIL")
raise RuntimeError("FAIL one\nFAIL two")'
  kit "a kit that exits the process" "probes not run, error: exit=3 without a result" <<< 'import os
os._exit(3)'
  if command -v timeout >/dev/null 2>&1; then
    kit "a kit that hangs" "probes not run, error: exit=124 without a result" <<< 'import time
time.sleep(60)'
  fi
  check "the probes write nothing beside the kit" [ "$(ls -A "$KIT")" = kit.py ]
fi

echo "fail -> $fails"
[ "$fails" -eq 0 ]
