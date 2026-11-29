#!/bin/bash
set -uo pipefail

fails=0
echo "id -> $(id -u):$(id -g) HOME=${HOME:-}"

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); rc=$?
echo "SRC -> exit=$rc value=${SRC:-}"
[ "$rc" -eq 0 ] || fails=$((fails + 1))

CONFIG_DIR=/root/.claude
mkdir -p "$CONFIG_DIR"; rc=$?
echo "mkdir -p $CONFIG_DIR -> exit=$rc"
[ "$rc" -eq 0 ] || fails=$((fails + 1))
echo "test -d $CONFIG_DIR -> $([ -d "$CONFIG_DIR" ] && echo yes || echo no)"

LINK=/home/user/.claude
echo "test -L $LINK -> $([ -L "$LINK" ] && echo yes || echo no)"
echo "test -d $LINK -> $([ -d "$LINK" ] && echo yes || echo no)"
if [ ! -e "$LINK" ] && [ ! -L "$LINK" ]; then
  ln -s "$CONFIG_DIR" "$LINK"; rc=$?
  echo "ln -s $CONFIG_DIR $LINK -> exit=$rc"
  [ "$rc" -eq 0 ] || fails=$((fails + 1))
fi
LINK_REAL=$(readlink -f "$LINK" 2>/dev/null)
CONFIG_REAL=$(readlink -f "$CONFIG_DIR" 2>/dev/null)
echo "readlink -f $LINK -> ${LINK_REAL:-unresolved-link}"
echo "readlink -f $CONFIG_DIR -> ${CONFIG_REAL:-unresolved-config}"
if [ "${LINK_REAL:-unresolved-link}" = "${CONFIG_REAL:-unresolved-config}" ]; then
  echo "$LINK resolves to $CONFIG_DIR -> yes"
else
  echo "$LINK resolves to $CONFIG_DIR -> no"
  fails=$((fails + 1))
fi

SRC_MD="$SRC/config/CLAUDE.md"
echo "test -f $SRC_MD -> $([ -f "$SRC_MD" ] && echo yes || echo no)"
if [ -f "$SRC_MD" ]; then
  cp "$SRC_MD" "$CONFIG_DIR/CLAUDE.md"; rc=$?
  echo "cp $SRC_MD $CONFIG_DIR/CLAUDE.md -> exit=$rc"
  [ "$rc" -eq 0 ] || fails=$((fails + 1))
else
  fails=$((fails + 1))
fi

SRC_SETTINGS="$SRC/config/settings.json"
DST_SETTINGS="$CONFIG_DIR/settings.json"
AGT_POLICY="$SRC/config/agt-policy.json"
echo "command -v jq -> $(command -v jq || echo none)"
echo "test -f $SRC_SETTINGS -> $([ -f "$SRC_SETTINGS" ] && echo yes || echo no)"
echo "test -f $DST_SETTINGS -> $([ -f "$DST_SETTINGS" ] && echo yes || echo no)"
if [ -f "$SRC_SETTINGS" ] && [ -f "$DST_SETTINGS" ]; then
  TMP=$(mktemp "$DST_SETTINGS.XXXXXX"); rc=$?
  echo "mktemp $DST_SETTINGS.XXXXXX -> exit=$rc value=${TMP:-}"
  if [ "$rc" -ne 0 ] || [ -z "${TMP:-}" ]; then
    fails=$((fails + 1))
  else
    MERGE='def union($l; $p; $k): [$l, $p] | map(.permissions | if . == null then {} elif type == "object" then . else error("permissions is not an object") end | .[$k] | if . == null then [] elif type == "array" then . else error("permissions.\($k) is not an array") end) | reduce .[1][] as $x (.[0]; if any(.[]; . == $x) then . else . + [$x] end); .[0] as $l | .[1] as $p | $l * $p * {env: {AGT_CLAUDE_POLICY_PATH: $a}} | .permissions.allow = union($l; $p; "allow") | .permissions.deny = union($l; $p; "deny")'
    jq -s --arg a "$AGT_POLICY" "$MERGE" "$DST_SETTINGS" "$SRC_SETTINGS" > "$TMP"; rc=$?
    echo "jq -s --arg a $AGT_POLICY '$MERGE' $DST_SETTINGS $SRC_SETTINGS -> exit=$rc"
    if [ "$rc" -eq 0 ]; then
      chmod 644 "$TMP"; ch_rc=$?
      echo "chmod 644 $TMP -> exit=$ch_rc"
      if [ "$ch_rc" -ne 0 ]; then
        fails=$((fails + 1))
        rm -f "$TMP"; rm_rc=$?
        echo "rm -f $TMP -> exit=$rm_rc"
        [ "$rm_rc" -eq 0 ] || fails=$((fails + 1))
      else
        mv "$TMP" "$DST_SETTINGS"; mv_rc=$?
        echo "mv $TMP $DST_SETTINGS -> exit=$mv_rc"
        [ "$mv_rc" -eq 0 ] || fails=$((fails + 1))
      fi
    else
      rm -f "$TMP"; rm_rc=$?
      echo "rm -f $TMP -> exit=$rm_rc"
      [ "$rm_rc" -eq 0 ] || fails=$((fails + 1))
      fails=$((fails + 1))
    fi
  fi
elif [ -f "$SRC_SETTINGS" ]; then
  jq --arg a "$AGT_POLICY" '. * {env: {AGT_CLAUDE_POLICY_PATH: $a}}' "$SRC_SETTINGS" > "$DST_SETTINGS.new" && chmod 644 "$DST_SETTINGS.new" && mv "$DST_SETTINGS.new" "$DST_SETTINGS"; rc=$?
  echo "jq --arg a $AGT_POLICY $SRC_SETTINGS > $DST_SETTINGS.new, chmod 644, mv to $DST_SETTINGS -> exit=$rc"
  [ "$rc" -eq 0 ] || rm -f "$DST_SETTINGS.new"
  [ "$rc" -eq 0 ] || fails=$((fails + 1))
else
  fails=$((fails + 1))
fi

for kv in "commit.gpgsign=false" "tag.gpgsign=false"; do
  key=${kv%%=*}; val=${kv#*=}
  prior=$(git config --global --get "$key" 2>/dev/null)
  echo "git config --global --get $key -> ${prior:-unset}"
  git config --global "$key" "$val"; rc=$?
  echo "git config --global $key $val -> exit=$rc"
  [ "$rc" -eq 0 ] || fails=$((fails + 1))
done

HOOKS_DIR="$SRC/git-hooks"
HOOKS_SET=""
echo "test -x $HOOKS_DIR/commit-msg -> $([ -x "$HOOKS_DIR/commit-msg" ] && echo yes || echo no)"
OTHER=""
for scope in global system; do
  prior=$(git config "--$scope" --get core.hooksPath 2>/dev/null); rc=$?
  echo "git config --$scope --get core.hooksPath -> exit=$rc value=${prior:-}"
  [ "$rc" -le 1 ] || fails=$((fails + 1))
  [ -z "$prior" ] || [ "$prior" = "$HOOKS_DIR" ] || OTHER="$OTHER $scope=[$prior]"
done
if [ ! -x "$HOOKS_DIR/commit-msg" ]; then
  echo "git config --global core.hooksPath -> not written, $HOOKS_DIR/commit-msg absent or not executable"
  fails=$((fails + 1))
elif [ -n "$OTHER" ]; then
  echo "git config --global core.hooksPath -> not written, another path is set:$OTHER"
  fails=$((fails + 1))
else
  git config --global core.hooksPath "$HOOKS_DIR"; rc=$?
  echo "git config --global core.hooksPath $HOOKS_DIR -> exit=$rc"
  if [ "$rc" -eq 0 ]; then HOOKS_SET=$HOOKS_DIR; else fails=$((fails + 1)); fi
fi

PLUGINS="$SRC/config/plugins.tsv"
echo "command -v claude -> $(command -v claude || echo none)"
echo "test -f $PLUGINS -> $([ -f "$PLUGINS" ] && echo yes || echo no)"
if [ -f "$PLUGINS" ]; then
  LIST_READ=no
  LIST_JSON=$(claude plugin list --json 2>/dev/null); rc=$?
  echo "claude plugin list --json, before the plugins.tsv rows -> exit=$rc"
  INSTALLED_IDS=$(printf '%s' "$LIST_JSON" | jq -r -n 'input | if type == "array" then .[] | .id | strings else error("top level is " + type) end' 2>/dev/null); ids_rc=$?
  INSTALLED_IDS=${INSTALLED_IDS//$'\r'/}
  echo "jq .[].id of that output -> exit=$ids_rc value=[$(printf '%s' "$INSTALLED_IDS" | LC_ALL=C tr '\n' ' ' | LC_ALL=C tr '\000-\037\177' '?')]"
  [ "$rc" -ne 0 ] || [ "$ids_rc" -ne 0 ] || LIST_READ=yes
  while IFS=$'\t' read -r -u 3 mp_source plugin_id _rest || [ -n "${mp_source:-}" ]; do
    case "${mp_source:-}" in ''|'#'*) continue ;; esac
    echo "plugins.tsv marketplace_source=$mp_source plugin_id -> ${plugin_id:-empty}"
    [ -n "${plugin_id:-}" ] || { fails=$((fails + 1)); continue; }
    installed=no
    if [ "$LIST_READ" = yes ]; then
      while IFS= read -r have_id; do
        [ "$have_id" != "$plugin_id" ] || installed=yes
      done <<< "$INSTALLED_IDS"
      echo "plugin_id $plugin_id installed before this run -> $installed"
    else
      echo "plugin_id $plugin_id installed before this run -> unknown, claude plugin list --json was not read, treated as not installed"
    fi
    mp_name=""
    case "$plugin_id" in *@?*) mp_name=${plugin_id#*@} ;; esac
    if [ "$installed" = yes ] && [ -z "$mp_name" ]; then
      echo "claude plugin marketplace update <marketplace> -> not run, plugin_id $plugin_id names no marketplace after an @"
      fails=$((fails + 1))
    elif [ "$installed" = yes ]; then
      claude plugin marketplace update "$mp_name"; rc=$?
      echo "claude plugin marketplace update $mp_name -> exit=$rc"
      [ "$rc" -eq 0 ] || fails=$((fails + 1))
      claude plugin update "$plugin_id"; rc=$?
      echo "claude plugin update $plugin_id -> exit=$rc"
      [ "$rc" -eq 0 ] || fails=$((fails + 1))
    else
      claude plugin marketplace add "$mp_source"; rc=$?
      echo "claude plugin marketplace add $mp_source -> exit=$rc"
      [ "$rc" -eq 0 ] || fails=$((fails + 1))
      claude plugin install "$plugin_id" --scope user --yes; rc=$?
      echo "claude plugin install $plugin_id --scope user --yes -> exit=$rc"
      [ "$rc" -eq 0 ] || fails=$((fails + 1))
    fi
    bash "$SRC/scripts/plugin-dependencies.sh" claude "$plugin_id"; rc=$?
    echo "bash $SRC/scripts/plugin-dependencies.sh claude $plugin_id -> exit=$rc"
    [ "$rc" -eq 0 ] || fails=$((fails + 1))
  done 3< "$PLUGINS"
else
  fails=$((fails + 1))
fi
bash "$SRC/scripts/deslop-install.sh"; rc=$?
echo "bash $SRC/scripts/deslop-install.sh -> exit=$rc"
fails=$((fails + rc))

COMMIT=$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null); rc=$?
echo "git -C $SRC rev-parse --short HEAD -> exit=$rc value=${COMMIT:-}"
[ "$rc" -eq 0 ] || fails=$((fails + 1))
GIT_EMAIL=$(git -C "$SRC" config --get user.email 2>/dev/null); rc=$?
echo "git -C $SRC config --get user.email -> exit=$rc value=${GIT_EMAIL:-}"
[ "$rc" -le 1 ] || fails=$((fails + 1))
INSTALLED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ); rc=$?
echo "date -u +%Y-%m-%dT%H:%M:%SZ -> exit=$rc value=${INSTALLED_AT:-}"
[ "$rc" -eq 0 ] || fails=$((fails + 1))
MANIFEST="$CONFIG_DIR/.my-harness-wrapper.manifest.json"
MTMP=$(mktemp "$MANIFEST.XXXXXX"); rc=$?
echo "mktemp $MANIFEST.XXXXXX -> exit=$rc value=${MTMP:-}"
if [ "$rc" -ne 0 ] || [ -z "${MTMP:-}" ]; then
  fails=$((fails + 1))
else
  jq -n \
    --arg bootstrap_version "${BOOTSTRAP_VERSION:-}" \
    --arg commit "${COMMIT:-}" \
    --arg config_dir "$CONFIG_DIR" \
    --arg core_hooks_path "$HOOKS_SET" \
    --arg git_user_email "${GIT_EMAIL:-}" \
    --arg installed_at "${INSTALLED_AT:-}" \
    '{bootstrap_version: $bootstrap_version, commit: $commit, config_dir: $config_dir, core_hooks_path: $core_hooks_path, git_user_email: $git_user_email, installed_at: $installed_at}' \
    > "$MTMP"; rc=$?
  echo "jq -n > $MTMP -> exit=$rc"
  if [ "$rc" -eq 0 ]; then
    chmod 644 "$MTMP"; ch_rc=$?
    echo "chmod 644 $MTMP -> exit=$ch_rc"
    if [ "$ch_rc" -ne 0 ]; then
      fails=$((fails + 1))
      rm -f "$MTMP"; rm_rc=$?
      echo "rm -f $MTMP -> exit=$rm_rc"
      [ "$rm_rc" -eq 0 ] || fails=$((fails + 1))
    else
      mv "$MTMP" "$MANIFEST"; mv_rc=$?
      echo "mv $MTMP $MANIFEST -> exit=$mv_rc"
      [ "$mv_rc" -eq 0 ] || fails=$((fails + 1))
    fi
  else
    rm -f "$MTMP"; rm_rc=$?
    echo "rm -f $MTMP -> exit=$rm_rc"
    [ "$rm_rc" -eq 0 ] || fails=$((fails + 1))
    fails=$((fails + 1))
  fi
fi
echo "test -f $MANIFEST -> $([ -f "$MANIFEST" ] && echo yes || echo no)"

echo "fails -> $fails"
[ "$fails" -le 255 ] || fails=255
exit "$fails"
