#!/bin/bash
set -uo pipefail
export LC_ALL=C

sanitize() { printf '%s' "$1" | tr '\n' ' ' | tr '\000-\037\177' '?'; }
fail() { echo "$1"; exit 1; }

P=${1:-}
[ -n "$P" ] || fail "plugin dir argument -> absent"
command -v jq >/dev/null 2>&1 || fail "command -v jq -> none"
[ -d "$P" ] || fail "test -d $(sanitize "$P") -> no"
[ "$P" = / ] || P=${P%/}
ROOT_REAL=$(realpath -- "$P") || fail "realpath $(sanitize "$P") -> failed"
M=.claude-plugin/plugin.json

load() {
  case "$(realpath -- "$P/$1" 2>/dev/null)" in
    "$ROOT_REAL"/*) ;;
    *) fail "path $(sanitize "$1") -> outside the plugin dir" ;;
  esac
  JSON=$(jq -c -s 'if length == 1 then .[0] else error("not one JSON value") end' "$P/$1" 2>/dev/null) \
    || fail "jq $(sanitize "$1") -> unreadable JSON"
  JSON=${JSON//$'\r'/}
}

rel() {
  local p=${1#./}
  case "/$p/" in */../* | //*) fail "path $(sanitize "$1") -> outside the plugin dir" ;; esac
  case $p in *\\* | [A-Za-z]:*) fail "path $(sanitize "$1") -> outside the plugin dir" ;; esac
  REL=${p%/}
}

manifest_values() {
  MV=$(jq -r --arg k "$1" '.[$k] // empty | if type == "array" then .[] else . end
    | if type == "string" then
        (if explode | any(. < 32 or . == 127) then error("control character") else "path\t" + . end)
      elif type == "object" then "inline\t" + tojson
      else error("not a path or object") end' <<< "$MAN" 2>/dev/null) \
    || fail "jq $M $1 -> not a path, a list of paths or an object"
  MV=${MV//$'\r'/}
}

HOOKS_JQ='(if (.hooks | type) == "object" then .hooks else . end) as $h
  | if ($h | type) != "object" then error("not an object") else $h end
  | keys[] as $e
  | if ($h[$e] | type) != "array" then error("not an array") else $h[$e][] end
  | (if has("matcher") then "matcher=[" + (.matcher | if type == "string" then . else tojson end) + "]"
     else "matcher=none" end) as $m
  | if (.hooks | type) != "array" then error("no hooks array") else .hooks[] end
  | "hook \($e) \($m) -> \(tojson)"'
MCP_JQ='(if (.mcpServers | type) == "object" then .mcpServers else . end)
  | if type != "object" then error("not an object") else . end
  | keys[] as $k | "mcp server \($k) -> \(.[$k] | tojson)"'

registered() {
  local kind=$1 def=$2 prog=$3 key=$4 seen=" " type val label out line n=0
  local -a src=()
  [ -f "$P/$def" ] && src+=("path"$'\t'"$def")
  manifest_values "$key"
  while IFS= read -r line; do [ -n "$line" ] && src+=("$line"); done <<< "$MV"
  for line in "${src[@]}"; do
    type=${line%%$'\t'*} val=${line#*$'\t'}
    if [ "$type" = path ]; then
      rel "$val"
      case $seen in *" $REL "*) continue ;; esac
      seen="$seen$REL "
      [ -f "$P/$REL" ] || fail "test -f $(sanitize "$REL") -> no"
      load "$REL"
      label=$REL
    else
      JSON=$val label="$M $key inline"
    fi
    out=$(jq -r "$prog" <<< "$JSON" 2>/dev/null) || fail "jq $kind of $(sanitize "$label") -> unreadable"
    out=${out//$'\r'/}
    echo "$kind source -> $(sanitize "$label")"
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "$(sanitize "$line")"
      n=$((n + 1))
    done <<< "$out"
  done
  [ "$n" -gt 0 ] || echo "$kind -> none"
}

listed() {
  local kind=$1 def=$2 key=$3 type val line f name
  local -a paths=() found=()
  [ -d "$P/$def" ] && paths+=("$def")
  manifest_values "$key"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    type=${line%%$'\t'*} val=${line#*$'\t'}
    [ "$type" = path ] || fail "jq $M $key -> not a path"
    rel "$val"
    [ -e "$P/$REL" ] || fail "test -e $(sanitize "$REL") -> no"
    paths+=("$REL")
  done <<< "$MV"
  for val in "${paths[@]}"; do
    if [ -f "$P/$val" ]; then
      found+=("$val")
    elif [ "$kind" = skill ] && [ -f "$P/$val/SKILL.md" ]; then
      found+=("$val/SKILL.md")
    else
      while IFS= read -r -d '' f; do found+=("${f#"$P"/}"); done < <(
        if [ "$kind" = skill ]; then find "$P/$val" -mindepth 2 -maxdepth 2 -name SKILL.md -print0
        else find "$P/$val" -name '*.md' -print0; fi)
    fi
  done
  [ "${#found[@]}" -gt 0 ] || { echo "$kind -> none"; return; }
  printf '%s\0' "${found[@]}" | sort -zu | while IFS= read -r -d '' f; do
    if [ "$kind" = skill ]; then name=${f%/*} name=${name##*/}; else name=${f##*/} name=${name%.md}; fi
    echo "$kind $(sanitize "$name") -> $(sanitize "$f")"
  done
}

main() {
  echo "plugin dir -> $(sanitize "$P")"
  if [ -f "$P/$M" ]; then
    load "$M"
    MAN=$JSON
    echo "manifest -> $M"
  else
    MAN='{}'
    echo "manifest -> none"
  fi
  [ "$(jq -r type <<< "$MAN" | tr -d '\r')" = object ] || fail "jq $M -> not an object"
  echo "name -> $(sanitize "$(jq -r '.name // "none" | tostring' <<< "$MAN" | tr -d '\r')")"
  echo "version -> $(sanitize "$(jq -r '.version // "none" | tostring' <<< "$MAN" | tr -d '\r')")"
  registered hooks hooks/hooks.json "$HOOKS_JQ" hooks
  registered mcp .mcp.json "$MCP_JQ" mcpServers
  listed command commands commands
  listed agent agents agents
  listed skill skills skills
}

OUT=$(main); RC=$?
if [ "$RC" -eq 0 ]; then printf '%s\n' "$OUT"; else printf '%s\n' "${OUT##*$'\n'}"; fi
exit "$RC"
