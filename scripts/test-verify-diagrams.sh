#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
VERIFY=${1:-$ROOT/scripts/verify.sh}
ID=diagrams@meklon-skills
FIRST="diagrams kit, the first of python3, python and py -3 that reports 3.10 or later and imports Pillow ->"
PILLOW="diagrams kit, Pillow ->"
RENDERER="diagrams kit, the first renderer in the kit's order that is found (a renderer being found does not show that it draws) ->"
NO_PYTHON="$RENDERER lookups not run, no Python 3.10 or later with Pillow was found for a module lookup"
fails=0

echo "test -f $VERIFY -> $([ -f "$VERIFY" ] && echo yes || echo no)"
if [ ! -f "$VERIFY" ]; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT

script() { printf '#!/bin/bash\n%s\n' "$2" > "$1" && chmod +x "$1"; }
check() {
  local label=$1 verdict=pass
  shift
  "$@" || { verdict=FAIL; fails=$((fails + 1)); }
  echo "$label -> $verdict"
}

TOOLS="$WORK/tools"
CONFIG="$WORK/config"
PLUGIN="$CONFIG/plugins/cache/meklon-skills/diagrams/plug'in \$(x)"
MARKER="$WORK/marker"
mkdir -p "$TOOLS" "$PLUGIN/skills/illustration/scripts"
for tool in bash env sed sleep timeout touch; do
  path=$(type -P "$tool") && script "$TOOLS/$tool" "exec $(printf '%q' "$path") \"\$@\""
done
cp -R "$TOOLS" "$WORK/notimeout" && rm -f "$WORK/notimeout/timeout"
if command -v cygpath >/dev/null 2>&1 && [ -z "$(PATH=/usr/bin type -P python3 python py resvg rsvg-convert inkscape \
  google-chrome google-chrome-stable chromium chromium-browser chrome)" ]; then TOOLS=/usr/bin; fi
script "$PLUGIN/skills/illustration/scripts/kit.py" "touch $(printf '%q' "$MARKER")"
PLUGIN_JSON=$(printf '[{"id": "%s", "installPath": "%s"}]' "$ID" "$PLUGIN")

check "verify.sh names no kit.py, import kit or skills/illustration" \
  eval '! grep -q -e "kit\.py" -e "import kit" -e "skills/illustration" "$VERIFY"'
{
  echo fail=0
  awk '/^(sanitize|cap)\(\) \{/ {print} /^DIAGRAMS_PROBE=/ {f=1} f {print} f && /^}$/ && d {exit} /^diagrams_report\(\) \{/ {d=1}' "$VERIFY"
  echo diagrams_report
  echo 'echo "fail=$fail"'
} > "$WORK/diagrams.sh"
check "verify.sh defines DIAGRAMS_PROBE and diagrams_report" grep -q '^diagrams_report() {' "$WORK/diagrams.sh"

eval "$(sed -n -e '/^\(sanitize\|cap\|lower\)() {.*}$/p' -e '/^line_count() {$/,/^}$/p' "$VERIFY")"
LONG=$(printf '\303\251%.0s' {1..100})
BYTES=$(for ((byte = 1; byte < 256; byte++)); do printf "\\x$(printf '%02x' "$byte")"; done)
TEXTS=("" "plain" $'two\nlines' $'\n\nblank lines first' $'a\ttab\r\e[31m\x7f' "a * ? [x] & \\ \$x" "ответ, é, 漢字" $'\xff\xfe invalid \xc3' $'ОТВЕТ É \xc2\x85 \xe2\x80\xa8' $'ends in newlines\n\n' $'\n' "$LONG" "$BYTES")
as() {
  local text want got name=$1
  local -x LC_ALL=C.UTF-8
  shift
  for text in "${TEXTS[@]}"; do
    want=$(printf '%s' "$text" | LC_ALL=C "$@"; echo .)
    got=$("$name" "$text"; echo .)
    [ "${got%.}" = "${want%.}" ] || { printf '%s %q -> [%q], expected [%q]\n' "$name" "$text" "${got%.}" "${want%.}"; return 1; }
  done
}
by_tr() { tr '\n' ' ' | tr '\000-\037\177' '?'; }
by_cut() { head -n 1 | cut -b 1-120 | tr -d '\n'; }
by_lines() { grep -a -c '' | tr -d '\n'; }
check "sanitize gives what tr gives, over every byte" as sanitize by_tr
check "cap gives the first 120 bytes of the first line" as cap by_cut
check "lower changes ASCII letters only" as lower tr A-Z a-z
check "line_count gives the number of lines" as line_count by_lines

stubs() {
  local spec
  BIN=$(mktemp -d "$WORK/bin.XXXXXX")
  script "$BIN/claude" 'echo "$PLUGIN_JSON"'
  for spec in "$@"; do script "$BIN/${spec%%=*}" "${spec#*=}"; done
}
says() {
  local line body="case \"\$*\" in *'import kit'*|*kit.py*) touch $(printf '%q' "$MARKER") ;; esac"
  for line; do body+=$'\n'"echo $(printf '%q' "$line")"; done
  printf '%s' "$body"
}
diag() {
  local tools=$TOOLS
  if [ "${1:-}" = --no-timeout ]; then tools=$WORK/notimeout; shift; fi
  OUT=$(env PATH="$BIN:$tools" CLAUDE_CONFIG_DIR="$CONFIG" PLUGIN_JSON="$PLUGIN_JSON" PLUGIN_IDS=$ID CLI_PLUGINS=yes \
    "$@" "$BASH" "$WORK/diagrams.sh" 2>&1 <<< 'stdin data')
  REPORT=$(grep -a -v '^fail=' <<< "$OUT")
}
report_is() { [ "$REPORT" = "$(printf '%s\n' "$@")" ] || { printf 'report -> [%s]\n' "$REPORT"; return 1; }; }
untouched() {
  [ "${OUT##*$'\n'}" = fail=0 ] && ! grep -a -q FAIL <<< "$OUT" && [ ! -e "$MARKER" ] && return
  printf 'output -> [%s], marker -> %s\n' "$OUT" "$([ -e "$MARKER" ] && echo present || echo absent)"
  return 1
}
case_is() {
  local label=$1
  shift
  check "$label" report_is "$@"
  check "$label: no FAIL, fail stays 0, the plugin's kit.py not loaded" untouched
}
unset KIT_RENDERER PYTHONPATH
MODS_NO=("module resvg_py no" "module cairosvg no")
WITH="$FIRST python3, 3.12.1"

stubs
diag
case_is "no Python on PATH" "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"

stubs "python3=$(says "python 3.9.18" "pillow 9.0" "${MODS_NO[@]}")"
diag
case_is "a Python older than 3.10 is too old" "diagrams kit, python3 -> Python 3.9.18, too old, the kit needs 3.10 or later" \
  "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"

STORE='echo "Python was not found; run without arguments to install from the Microsoft Store" >&2; exit 49'
stubs "python3=$STORE" "python=$(says "python 3.12.1")" "py=$(says "python 3.13.2" "pillow 11.0" "${MODS_NO[@]}")"
diag
case_is "the Store stub, then a 3.12 without Pillow passed over for py -3 with it" \
  "$FIRST py -3, 3.13.2" "$PILLOW 11.0" "$RENDERER absent"

stubs "python3=echo python 3.12.1; echo \"pillow \${PYTHON_MANAGER_AUTOMATIC_INSTALL-unset} \${PYLAUNCHER_ALLOW_INSTALL-unset} \${PYLAUNCHER_ALWAYS_INSTALL-unset} \$PWD\"; read -r x && echo stdin"
diag PYLAUNCHER_ALLOW_INSTALL=1 PYLAUNCHER_ALWAYS_INSTALL=1
check "the Python launcher is told to install nothing, from /, with no stdin" grep -q -x -F -- "$PILLOW false unset unset /" <<< "$REPORT"

stubs "python3=$(says "python 3.12.1" "pillow 12.0" "${MODS_NO[@]}")" "rsvg-convert=exit 1" "inkscape=exit 1"
diag
case_is "a renderer found by its program, after a module looked for and not found" "$WITH" "$PILLOW 12.0" "$RENDERER rsvg"
diag KIT_RENDERER=" inkscape ,rsvg"
case_is "KIT_RENDERER sets the order" "$WITH" "$PILLOW 12.0" "$RENDERER inkscape"
diag KIT_RENDERER=
case_is "an empty KIT_RENDERER keeps the kit's order" "$WITH" "$PILLOW 12.0" "$RENDERER rsvg"
diag KIT_RENDERER="cairo,rsvg"
case_is "an unknown name in KIT_RENDERER is an error" "$WITH" "$PILLOW 12.0" "$RENDERER lookups not run, error: unknown renderer cairo"
diag KIT_RENDERER="chrome,resvg,cairosvg"
case_is "every lookup failing gives absent" "$WITH" "$PILLOW 12.0" "$RENDERER absent"

stubs "resvg=exit 1" "chromium=exit 1"
diag
case_is "a renderer found by its program with no Python" "$FIRST absent" "$PILLOW absent" "$RENDERER resvg"
diag KIT_RENDERER=cairosvg,chrome
case_is "a module lookup with no Python is not run" "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"
diag --no-timeout KIT_RENDERER=chrome
case_is "no timeout: no Python is run, programs are still looked for" \
  "$FIRST not looked for, timeout is not on PATH" "$PILLOW not looked for" "$RENDERER chrome"

stubs "python3=$(says "python 3.11.0" "pillow 10.0" "module resvg_py no" "module cairosvg yes")"
diag
case_is "a renderer found by its module" "$FIRST python3, 3.11.0" "$PILLOW 10.0" "$RENDERER cairosvg"

stubs "python3=$(says "python 3.12.1" "pillow FAIL" "module resvg_py FAIL"); echo FAIL >&2; exit 3"
diag
case_is "a Python that prints FAIL and exits 3" "$WITH" "$PILLOW fail" \
  "$RENDERER lookups not run, error: python3 gave no answer for module resvg_py"

stubs "python3=exec sleep 30" "py=$(says "python 3.13.2" "pillow 11.0" "${MODS_NO[@]}")"
diag
case_is "a first Python that hangs does not hide py -3" "$FIRST py -3, 3.13.2" "$PILLOW 11.0" "$RENDERER absent"

HANG="echo python 3.12.1; sleep 6; touch $(printf '%q' "$WORK/survivor")"
stubs "python3=$HANG" "python=$HANG" "py=$HANG"
start=$(date +%s%N)
diag
took=$((($(date +%s%N) - start) / 1000000))
case_is "three Pythons that hang" "$FIRST absent" "$PILLOW absent" "$NO_PYTHON"
check "three Pythons that hang: the diagrams lines took ${took} ms, at most 10000" [ "$took" -le 10000 ]
sleep 3
check "three Pythons that hang: none still runs 7 s after the start" [ ! -e "$WORK/survivor" ]
check "the test took ${SECONDS} s, at most 60" [ "$SECONDS" -le 60 ]

echo "fail -> $fails"
[ "$fails" -eq 0 ]
