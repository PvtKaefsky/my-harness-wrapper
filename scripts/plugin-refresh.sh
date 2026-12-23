#!/bin/bash
set -uo pipefail

CLI=${1:?claude CLI}
ID=${2:?plugin_id}
CONFIG_DIR=${3:?Claude config directory}
SETTINGS="$CONFIG_DIR/settings.json"
RECORDS="$CONFIG_DIR/plugins/installed_plugins.json"
KNOWN="$CONFIG_DIR/plugins/known_marketplaces.json"
STATE='def state: {enabledPlugins, pluginConfigs} | map_values(if . == null then {} else with_entries(select(.key == $id)) end);'

sanitize() { printf '%s' "$1" | LC_ALL=C tr '\n' ' ' | LC_ALL=C tr '\000-\037\177' '?'; }

unix_path() {
  local conv
  if command -v cygpath >/dev/null 2>&1 && conv=$(cygpath -u -- "$1" 2>/dev/null) && [ -n "$conv" ]; then
    printf '%s' "$conv"
  else
    printf '%s' "$1"
  fi
}

read_places() {
  local raw rc
  SCOPE="" SHA="" INSTALLED="" CLONE="" SOURCE=""
  raw=$(jq -r --arg id "$ID" '.plugins[$id] // [] | (map(select(.scope == "user"))[0] // (if length == 1 then .[0] else empty end)) | .scope, (.gitCommitSha // ""), (.installPath // "")' 2>/dev/null < "$RECORDS"); rc=$?
  { IFS= read -r SCOPE; IFS= read -r SHA; IFS= read -r INSTALLED; } <<< "${raw//$'\r'/}"
  [[ "$SHA" =~ ^[0-9a-f]{40,64}$ ]] || SHA=""
  echo "install record of $ID -> scope=[$(sanitize "$SCOPE")] commit=[$SHA] installPath=[$(sanitize "$INSTALLED")]"
  INSTALLED=$(unix_path "$INSTALLED")
  [ -n "$SCOPE" ] && [ -n "$INSTALLED" ] || { WHY="no install record at user scope and no single one at another, jq exit=$rc on $RECORDS"; return 1; }

  raw=$(jq -r --arg m "${ID#*@}" '.[$m].installLocation // empty' 2>/dev/null < "$KNOWN"); rc=$?
  CLONE=$(unix_path "${raw//$'\r'/}")
  [ -n "$CLONE" ] || { WHY="no installLocation of the marketplace, jq exit=$rc on $KNOWN"; return 1; }
  raw=$(git -C "$CLONE" rev-parse --show-cdup 2>&1); rc=$?
  [ "$rc" -eq 0 ] && [ -z "$raw" ] || { WHY="the marketplace has no readable git clone, git rev-parse exit=$rc value=[$(sanitize "$raw")]"; return 1; }

  raw=$(jq -r --arg n "${ID%%@*}" '[.plugins[] | select(.name == $n) | .source | strings][0] // empty' 2>/dev/null < "$CLONE/.claude-plugin/marketplace.json"); rc=$?
  SOURCE=${raw//$'\r'/}
  case "$SOURCE/" in
    */../*) SOURCE="" ;;
    ./*) [ "$(git -C "$CLONE" cat-file -t "HEAD:${SOURCE#./}" 2>/dev/null)" = tree ] || SOURCE="" ;;
    *) SOURCE="" ;;
  esac
  [ -n "$SOURCE" ] || { WHY="its source is not a directory tracked in the marketplace's clone, jq exit=$rc on its marketplace.json"; return 1; }
}

sums() { [ -z "$2" ] || ( cd -- "$1" && printf '%s' "$2" | tr '\n' '\0' | xargs -0 cksum -- ); }
count() { printf '%s' "$1" | grep -a -c ''; }

compare_files() {
  local index tracked links have missing extra both ours theirs differing
  WHY="the files could not be read"
  index=$(git -C "$CLONE/$SOURCE" ls-files -s -z -- . | tr '\0' '\n') || return 2
  tracked=$(printf '%s\n' "$index" | sed -e '/^160000 /d' -e $'s/^[^\t]*\t//' |
    grep -a -v -E '(^|/)((node_modules|\.in_use|__pycache__)/|yarn\.lock$)' | LC_ALL=C sort)
  [ -n "$tracked" ] || return 2
  links=$(printf '%s\n' "$index" | sed -n $'s/^120000 [^\t]*\t//p' | LC_ALL=C sort)
  have=""
  if [ -d "$INSTALLED" ]; then
    have=$(cd -- "$INSTALLED" && find . \( -name node_modules -o -name .in_use -o -name __pycache__ \) -prune -o ! -type d ! -name yarn.lock -print) || return 2
  fi
  have=$(printf '%s\n' "$have" | sed 's|^\./||' | LC_ALL=C sort)
  missing=$(LC_ALL=C comm -23 <(echo "$tracked") <(echo "$have"))
  extra=$(LC_ALL=C comm -13 <(echo "$tracked") <(echo "$have"))
  both=$(LC_ALL=C comm -12 <(echo "$tracked") <(echo "$have") | LC_ALL=C comm -23 - <(echo "$links"))
  theirs=$(sums "$CLONE/$SOURCE" "$both") && ours=$(sums "$INSTALLED" "$both") || return 2
  differing=$(diff <(echo "$theirs") <(echo "$ours") | sed -n 's/^< [0-9]* [0-9]* //p')
  WHY="files compared: differing=$(count "$differing") missing=$(count "$missing") extra=$(count "$extra"), the first up to 5 [$(sanitize "$(printf '%s\n' "$differing" "$missing" "$extra" | grep -a . | head -n 5)")]"
  [ -z "$differing$missing$extra" ]
}

compare() {
  local rc
  read_places || return 2
  if [ -n "$SHA" ] && git -C "$CLONE" cat-file -e "$SHA^{commit}" 2>/dev/null; then
    git -C "$CLONE" --literal-pathspecs diff-tree -r --quiet "$SHA" HEAD -- "$SOURCE" 2>/dev/null; rc=$?
    WHY="$(sanitize "$SOURCE") compared at $SHA and at HEAD of the clone, git diff-tree exit=$rc"
    [ "$rc" -le 1 ] || return 2
    return "$rc"
  fi
  compare_files
}

read_settings() { if [ -s "$SETTINGS" ]; then cat "$SETTINGS"; else echo '{}'; fi; }

changed_keys() {
  { printf '%s\n' "$BEFORE"; read_settings; } | jq -r -s --arg id "$ID" "$STATE"'
    def leaves: . as $v | [paths(type != "object" or . == {}) | select(length > 1 and all(.[]; type == "string")) | . as $p | {key: join("."), value: [$v | getpath($p)]}] | from_entries;
    (.[0] | leaves) as $b | (.[1] | state | leaves) as $n | ($b + $n) | keys[] | select($b[.] != $n[.])' 2>/dev/null
}

write_back() {
  local tmp
  tmp=$(mktemp "$SETTINGS.XXXXXX") || return 1
  if { [ ! -e "$SETTINGS" ] || cp -p "$SETTINGS" "$tmp"; } &&
    { printf '%s\n' "$BEFORE"; read_settings; } | jq -s --arg id "$ID" '.[0] as $b | .[1]
      | reduce ("enabledPlugins", "pluginConfigs") as $k (.; if $b[$k] != {} then .[$k] += $b[$k] elif .[$k] != null then del(.[$k][$id]) else . end)' > "$tmp" 2>/dev/null &&
    mv "$tmp" "$SETTINGS"; then
    return 0
  fi
  rm -f "$tmp"
  return 1
}

finish() {
  local keys left
  trap - EXIT
  trap '' HUP INT TERM
  if ! keys=$(changed_keys); then
    echo "enabled state and options of $ID after the reinstall -> $SETTINGS could not be read"
    fails=1
  elif [ -n "$keys" ]; then
    keys=$(sanitize "${keys//$'\r'/}")
    if write_back && left=$(changed_keys) && [ -z "$left" ]; then
      echo "written back to $SETTINGS -> $keys"
    else
      echo "write back to $SETTINGS -> failed, these keys differ from their earlier values: $keys"
      fails=1
    fi
  fi
  if [ -n "$SIGNAL" ]; then
    trap - "$SIGNAL"
    kill -s "$SIGNAL" "$$"
  fi
  exit "$fails"
}
interrupted() {
  SIGNAL=$1 fails=1
  echo "reinstall of $ID -> interrupted by $SIGNAL; a second run of the installer installs it if it is absent"
  exit 1
}

compare; rc=$?
case "$rc" in
  0) echo "$ID against its marketplace -> not behind, $WHY"; exit 0 ;;
  1) echo "$ID against its marketplace -> behind, $WHY" ;;
  *) echo "$ID against its marketplace -> not determined, $WHY; no reinstall"; exit 0 ;;
esac
if [ "$SCOPE" != user ]; then
  echo "reinstall of $ID -> not run, installed at scope $(sanitize "$SCOPE") and not at user scope"
  exit 0
fi
if ! BEFORE=$(read_settings | jq -c --arg id "$ID" "$STATE state" 2>/dev/null) || [ -z "$BEFORE" ]; then
  echo "reinstall of $ID -> not run, its enabled state and options could not be read from $SETTINGS"
  exit 1
fi

OPTIONS=$("$CLI" plugin configure "$ID" --json 2>/dev/null < /dev/null); rc=$?
echo "claude plugin configure $ID --json -> exit=$rc"
MANIFEST="$INSTALLED/.claude-plugin/plugin.json"
DECLARED=$(jq -r '[.. | objects | .userConfig? | objects | to_entries[] | select(.value.sensitive? == true) | .key] | unique[]' 2>/dev/null < "$MANIFEST") ||
  { [ -d "$INSTALLED" ] && [ ! -e "$MANIFEST" ]; } || DECLARED="(names not known)"
if REPORTED=$(printf '%s' "$OPTIONS" | jq -r -n 'input | .configured as $set | .schema | to_entries[] | .key as $k | (if .value.sensitive == true and any($set[]; . == $k) then "set " else "known " end) + $k' 2>/dev/null); then
  REPORTED=${REPORTED//$'\r'/}
  SET=$(sed -n 's/^set //p' <<< "$REPORTED")
  if [ -n "$SET" ]; then
    echo "reinstall of $ID -> not run, the uninstall would delete the stored values of these sensitive options: $(sanitize "$SET")"
    echo "to reinstall $ID by hand -> claude plugin uninstall $ID --scope user --keep-data && claude plugin install $ID --scope user, set its options again, then run the installer again"
    exit 0
  fi
  [ "$DECLARED" != "(names not known)" ] || DECLARED=""
  DECLARED=$(grep -v -x -F -f <(sed 's/^known //' <<< "$REPORTED") <<< "${DECLARED//$'\r'/}")
fi
[ -z "$DECLARED" ] || echo "sensitive options of $ID -> the CLI does not report whether they are set, and the uninstall deletes their stored values; set again those that were set: $(sanitize "${DECLARED//$'\r'/}")"

fails=0
SIGNAL=""
trap '' PIPE
trap finish EXIT
for name in HUP INT TERM; do trap "interrupted $name" "$name"; done
"$CLI" plugin uninstall "$ID" --scope user --keep-data; rc=$?
echo "claude plugin uninstall $ID --scope user --keep-data -> exit=$rc"
if [ "$rc" -ne 0 ]; then
  echo "claude plugin install $ID -> not run, the uninstall failed"
  fails=1
else
  "$CLI" plugin install "$ID" --scope user --yes; rc=$?
  echo "claude plugin install $ID --scope user --yes -> exit=$rc"
  if [ "$rc" -ne 0 ]; then
    echo "$ID -> absent, its install after the uninstall failed; a second run of the installer installs it, enabled"
    fails=1
  elif read_places && compare_files; then
    echo "$ID after the reinstall -> equal to its marketplace, $WHY"
  else
    echo "$ID after the reinstall -> still differs from its marketplace or could not be compared, $WHY; no second reinstall in this run"
    fails=1
  fi
fi
