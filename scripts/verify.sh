#!/bin/bash
set -uo pipefail

REPO=${HARNESS_DIR:-/opt/my-harness-wrapper}
HARNESS_REF=main
HARNESS_MAIL="noreply@anthropic.com"
tested() { if [ "$1" "$2" ]; then echo "test $1 ${3-$2} -> yes"; else echo "test $1 ${3-$2} -> no"; fi; }
run() { echo "\$ $*"; "$@" 2>&1; echo "exit=$?"; }
sanitize() { local LC_ALL=C; set -- "${1//$'\n'/ }"; printf '%s' "${1//[[:cntrl:]]/?}"; }
cap() { local LC_ALL=C; set -- "${1%%$'\n'*}"; printf '%s' "${1:0:120}"; }
lower() { local LC_ALL=C; printf '%s' "${1,,[ABCDEFGHIJKLMNOPQRSTUVWXYZ]}"; }
line_count() {
  local -a lines=()
  [ -z "$1" ] || mapfile -t lines <<< "${1%$'\n'}"
  printf '%s' "${#lines[@]}"
}
live_state() { if [ -z "$1" ]; then printf absent; elif [ "$1" = "$2" ]; then printf 'as expected'; else printf differs; fi; }
settings_probe() {
  jq -S -c --arg k "$2" 'if type != "object" then {state: ("top level is " + type)}
    elif (has($k) | not) then {state: "key absent"}
    else {state: "present", value: .[$k]} end' "$1" 2>/dev/null
}
settings_carries() {
  jq -n -r --arg k "$3" '
    def holds($l; $w): ($l | type) == "object" and ($w | type) == "object"
      and all("allow", "deny"; . as $a | ($w | has($a) | not)
        or (($w[$a] | type) == "array" and ($l[$a] | type) == "array" and $w[$a] - $l[$a] == []))
      and (($l | del(.allow, .deny)) as $rest | $rest * ($w | del(.allow, .deny)) == $rest);
    def entries($l; $w): ($l | objects // {}) as $o
      | if ($w | type) != "object" then "\($k) differs, expected \($w | tojson)"
        else $w | keys_unsorted[] as $n | "\($k).\($n)" as $name
          | if ($name == "permissions.allow" or $name == "permissions.deny") and ($w[$n] | type) == "array"
            then ($w[$n] - ($o[$n] | arrays // []))[] | "\($name) entry \(tojson) is missing"
            elif $o | has($n) | not then "\($name) is missing, expected \($w[$n] | tojson)"
            elif {v: $o[$n]} * {v: $w[$n]} != {v: $o[$n]} then "\($name) differs, expected \($w[$n] | tojson)"
            else empty end
        end;
    def lacks($l; $w): [entries($l; $w)] | if . == [] then ["\($k) differs, expected \($w | tojson)"] else . end
      | "does not carry: " + join("; ");
    [inputs] as $docs | ($docs | rindex("next file")) as $next
    | $docs[:$next] as $live | $docs[$next + 1:] as $want
    | if ($live | length) != 1 then "live file holds " + ($live | length | tostring) + " JSON documents"
    elif ($want | length) != 1 then "delivered file holds " + ($want | length | tostring) + " JSON documents"
    else $live[0] as $L | $want[0] as $W
      | if ($L | type) != "object" then "live top level is " + ($L | type)
        elif ($W | type) != "object" then "delivered top level is " + ($W | type)
        elif ($L | has($k) | not) then "absent from the live file" + (if $W | has($k) then ", expected \($W[$k] | tojson)" else "" end)
        elif ($W | has($k) | not) then "absent from the delivered file"
        elif $k == "permissions" then (if holds($L[$k]; $W[$k]) then "carries" else lacks($L[$k]; $W[$k]) end)
        elif ((({($k): $L[$k]}) * ({($k): $W[$k]}))[$k]) == $L[$k] then "carries"
        else lacks($L[$k]; $W[$k]) end
    end' "$1" - "$2" 2>/dev/null <<< $'\n"next file"' || return 2
}
resolve_cli() {
  local found base cand ver list
  CLI_GLOB="\$LOCALAPPDATA/Claude-Data/*/claude-code/<version>/<build>/claude.exe"
  CLI_SEARCH="not searched, an earlier rule found the CLI"
  found=$(command -v claude 2>/dev/null)
  if [ -n "$found" ]; then CLI=$found; CLI_FROM=PATH; return; fi
  if [ -n "${CLAUDE_CODE_EXECPATH:-}" ] && [ -f "$CLAUDE_CODE_EXECPATH" ]; then
    CLI=$CLAUDE_CODE_EXECPATH; CLI_FROM=CLAUDE_CODE_EXECPATH; return
  fi
  CLI_SEARCH="not searched, LOCALAPPDATA unset or empty, or cygpath absent"
  if [ -n "${LOCALAPPDATA:-}" ] && [ "$CYGPATH" != none ]; then
    base=$(cygpath -u "$LOCALAPPDATA" 2>/dev/null)
    CLI_GLOB="$base/Claude-Data/*/claude-code/<version>/<build>/claude.exe"
    list=$(for cand in "$base"/Claude-Data/*/claude-code/*/*/claude.exe; do
      [ -f "$cand" ] || continue
      ver=${cand%/*/claude.exe}; ver=${ver##*/}
      printf '%s\t%s\n' "$ver" "$cand"
    done | LC_ALL=C sort -t "$(printf '\t')" -k1,1V -k2,2)
    CLI_SEARCH="count=$(line_count "$list")"
    found=${list##*$'\n'}
    if [ -n "$found" ]; then
      CLI=${found#*$'\t'}; CLI_FROM="the highest-version desktop app CLI under LOCALAPPDATA, version ${found%%$'\t'*}"; return
    fi
  fi
  CLI=""; CLI_FROM=none
}
plugin_content_check() {
  local id=$1 repo=$2 json=$3 name raw rc count p p_show conv tree tree_rc files files_rc hashes hash_rc line meta path rel i
  local m_mode m_type m_blob diff_n=0 miss_n=0 extra_n=0 diff_l="" miss_l="" extra_l=""
  local name_re='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  local -A want=() have=()
  local -a paths=() sums=()
  PC_EQUAL=no; PC_FILES=0; PC_DETAIL=""
  name=${id%%@*}
  if ! [[ "$name" =~ $name_re ]]; then
    PC_DETAIL="the name before the @ of $id does not match $name_re"
    return 1
  fi
  raw=$(jq -r --arg id "$id" 'if type == "array" then [.[] | select(.id == $id) | .installPath | strings] | unique | .[] else error("top level is " + type) end' <<< "$json" 2>/dev/null); rc=$?
  raw=${raw//$'\r'/}
  count=$(line_count "$raw")
  echo "jq installPath of $id from claude plugin list --json -> exit=$rc count=$count value=[$(sanitize "$raw")]"
  if [ "$rc" -ne 0 ] || [ "$count" != 1 ]; then
    PC_DETAIL="jq exit=$rc read $count installPath values for $id"
    return 1
  fi
  p=$raw
  if [ "$CYGPATH" != none ]; then
    conv=$(cygpath -u -- "$raw" 2>/dev/null) && [ -n "$conv" ] && p=$conv
  fi
  p_show=$(sanitize "$p")
  case "$p" in
    /*) ;;
    *) PC_DETAIL="the installPath of $id is not an absolute path"; return 1 ;;
  esac
  if [ ! -d "$p" ]; then
    PC_DETAIL="the installPath $p_show of $id is not a directory"
    return 1
  fi
  tree=$(git -C "$repo" -c core.quotePath=false ls-tree -r --full-name HEAD -- "plugins/$name/" 2>/dev/null); tree_rc=$?
  tree=${tree//$'\r'/}
  echo "git -C $repo ls-tree -r --full-name HEAD -- plugins/$name/ -> exit=$tree_rc entries=$(line_count "$tree")"
  if [ "$tree_rc" -ne 0 ]; then
    PC_DETAIL="git ls-tree exit=$tree_rc"
    return 1
  fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    meta=${line%%$'\t'*}; path=${line#*$'\t'}
    rel=${path#"plugins/$name/"}
    case "/$rel" in */.in_use/*) continue ;; esac
    read -r m_mode m_type m_blob <<< "$meta"
    [ "$m_type" = blob ] && [ "$m_mode" != 120000 ] || continue
    want["$rel"]=$m_blob
  done <<< "$tree"
  if [ "${#want[@]}" -eq 0 ]; then
    PC_DETAIL="HEAD has no regular files under plugins/$name/"
    return 1
  fi
  files=$(cd -- "$p" && find . -name .in_use -prune -o -type f -print); files_rc=$?
  files=${files//$'\r'/}
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    paths+=("${line#./}")
  done <<< "$files"
  echo "find $p_show -type f, .in_use excluded -> exit=$files_rc files=${#paths[@]}"
  if [ "$files_rc" -ne 0 ]; then
    PC_DETAIL="find exit=$files_rc"
    return 1
  fi
  hash_rc=0
  if [ "${#paths[@]}" -gt 0 ]; then
    hashes=$(printf '%s\n' "${paths[@]}" | git -C "$p" hash-object --no-filters --stdin-paths 2>/dev/null); hash_rc=$?
    hashes=${hashes//$'\r'/}
    mapfile -t sums <<< "$hashes"
  fi
  echo "git -C $p_show hash-object --no-filters --stdin-paths over those files -> exit=$hash_rc hashes=${#sums[@]}"
  if [ "$hash_rc" -ne 0 ] || [ "${#sums[@]}" -ne "${#paths[@]}" ]; then
    PC_DETAIL="git hash-object exit=$hash_rc gave ${#sums[@]} hashes for ${#paths[@]} files"
    return 1
  fi
  for i in "${!paths[@]}"; do have["${paths[i]}"]=${sums[i]}; done
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if [ -z "${have["$rel"]+set}" ]; then
      miss_n=$((miss_n + 1)); [ "$miss_n" -gt 5 ] || miss_l="$miss_l $rel"
    elif [ "${have["$rel"]}" != "${want["$rel"]}" ]; then
      diff_n=$((diff_n + 1)); [ "$diff_n" -gt 5 ] || diff_l="$diff_l $rel"
    fi
  done < <(printf '%s\n' "${!want[@]}" | LC_ALL=C sort)
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    [ -n "${want["$rel"]+set}" ] && continue
    extra_n=$((extra_n + 1)); [ "$extra_n" -gt 5 ] || extra_l="$extra_l $rel"
  done < <(printf '%s\n' "${!have[@]}" | LC_ALL=C sort)
  PC_FILES=${#want[@]}
  PC_DETAIL=$(sanitize "differing=$diff_n [${diff_l# }] missing=$miss_n [${miss_l# }] extra=$extra_n [${extra_l# }], up to 5 named each")
  if [ "$diff_n" -eq 0 ] && [ "$miss_n" -eq 0 ] && [ "$extra_n" -eq 0 ]; then PC_EQUAL=yes; fi
  return 0
}
canon_path() {
  local u r m
  [ -n "$1" ] || return 1
  if [ "$CYGPATH" = none ]; then readlink -f "$1" 2>/dev/null; return; fi
  u=$(cygpath -u -- "$1" 2>/dev/null); [ -n "$u" ] || u=$1
  r=$(readlink -f -- "$u" 2>/dev/null); [ -n "$r" ] || return 1
  m=$(cygpath -m -l -- "$r" 2>/dev/null); [ -n "$m" ] || return 1
  lower "$m"
}
hook_run() {
  local scratch rc
  scratch=$(mktemp -d 2>/dev/null) || return 125
  if [ -n "$HOOK_HARNESS_DIR" ]; then CLAUDE_CONFIG_DIR=$scratch HARNESS_DIR=$HOOK_HARNESS_DIR bash -c "$1"
  else CLAUDE_CONFIG_DIR=$scratch env -u HARNESS_DIR bash -c "$1"; fi
  rc=$?
  rm -rf "$scratch"
  return "$rc"
}
guard_clean_check() {
  local input=$1 in_rc=$2 cmd=$3 cmd_rc=$4 event=$5 what=$6 err rc show ok=no
  if [ "$in_rc" -ne 0 ] || [ -z "$input" ]; then
    show="sample input not built (jq exit=$in_rc)"
  elif [ "$cmd_rc" -ne 0 ] || [ -z "$cmd" ]; then
    show="no $event command in $LIVE_SETTINGS references attribution-guard.sh (jq exit=$cmd_rc)"
  else
    err=$(printf '%s' "$input" | hook_run "$cmd" 2>&1 >/dev/null); rc=$?
    if [ "$rc" -eq 0 ]; then
      show="exit=0"; ok=yes
    else
      show="exit=$rc, $(line_count "$err") lines on stderr, not shown"
    fi
  fi
  echo "run the live $event command on $what -> $show"
  if [ "$ok" != yes ]; then
    echo "FAIL $event attribution guard: expected exit=0 from the live $event command in $LIVE_SETTINGS on $what, actual $show"
    fail=1
  fi
}
plugin_deps_check() {
  local id=$1 raw rc count p conv p_show names name
  local name_re='^(@[A-Za-z0-9_~-][A-Za-z0-9._~-]*/)?[A-Za-z0-9_~-][A-Za-z0-9._~-]*$'
  raw=$(jq -r --arg id "$id" 'if type == "array" then [.[] | select(.id == $id) | .installPath | strings] | unique | .[] else error("top level is " + type) end' <<< "$PLUGIN_JSON" 2>/dev/null); rc=$?
  raw=${raw//$'\r'/}
  count=$(line_count "$raw")
  echo "jq installPath of $id from claude plugin list --json -> exit=$rc count=$count value=[$(sanitize "$raw")]"
  if [ "$rc" -ne 0 ] || [ "$count" != 1 ]; then
    echo "FAIL plugin installPath: expected one installPath for $id from claude plugin list --json, actual jq exit=$rc count=$count"
    fail=1
    return
  fi
  p=$raw
  if [ "$CYGPATH" != none ]; then
    conv=$(cygpath -u "$raw" 2>/dev/null) && [ -n "$conv" ] && p=$conv
  fi
  p_show=$(sanitize "$p")
  case "$p" in
    /*) ;;
    *) echo "FAIL plugin installPath: expected an absolute installPath for $id, actual [$p_show]"
       fail=1
       return ;;
  esac
  [ "$id" != ecc@ecc ] || ECC_PATH=$p
  tested -d "$p" "$p_show"
  if [ ! -d "$p" ]; then
    echo "FAIL plugin installPath: expected a directory at the installPath of $id, actual [$p_show] absent"
    fail=1
    return
  fi
  tested -f "$p/package.json" "$p_show/package.json"
  [ -f "$p/package.json" ] || return
  names=$(jq -r 'if type != "object" then error("top level is " + type)
    elif (has("dependencies") | not) then empty
    elif (.dependencies | type) != "object" then error("dependencies is " + (.dependencies | type))
    else .dependencies | keys[] end' "$p/package.json" 2>/dev/null); rc=$?
  names=${names//$'\r'/}
  echo "jq .dependencies keys $p_show/package.json -> exit=$rc count=$(line_count "$names")"
  if [ "$rc" -ne 0 ]; then
    echo "FAIL plugin dependencies: expected an object or no dependencies key in $p_show/package.json of $id, actual jq exit=$rc"
    fail=1
    return
  fi
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    if ! [[ "$name" =~ $name_re ]]; then
      echo "FAIL plugin dependency: expected a package name matching $name_re in $p_show/package.json of $id, actual [$(sanitize "$name")]"
      fail=1
      continue
    fi
    if [ -f "$p/node_modules/$name/package.json" ]; then
      echo "test -f $p_show/node_modules/$name/package.json -> yes"
    else
      echo "test -f $p_show/node_modules/$name/package.json -> no"
      echo "FAIL plugin dependency: expected $name, declared by $id, to resolve at $p_show/node_modules/$name/package.json, actual absent"
      fail=1
    fi
  done <<< "$names"
}
plugin_enabled_check() {
  local id=$1 id_show raw rc
  id_show=$(sanitize "$id")
  raw=$(jq -r --arg id "$id" 'if type == "array" then [.[] | select(.id == $id) | .enabled | tojson] | unique | join(" ") else error("top level is " + type) end' <<< "$PLUGIN_JSON" 2>/dev/null); rc=$?
  raw=${raw//$'\r'/}
  echo "jq enabled of $id_show from claude plugin list --json -> exit=$rc value=[$(sanitize "$raw")]"
  if [ "$rc" -ne 0 ] || [ "$raw" != true ]; then
    echo "FAIL plugin enabled: expected every entry for $id_show in claude plugin list --json to carry enabled true, actual jq exit=$rc value=[$(sanitize "$raw")]"
    fail=1
  fi
}
plugin_version_check() {
  local id=$1 id_show name dir dir_show manifest man_show want want_rc have have_rc count
  local name_re='^[A-Za-z0-9][A-Za-z0-9._-]*$'
  id_show=$(sanitize "$id")
  name=${id%%@*}
  if ! [[ "$name" =~ $name_re ]]; then
    echo "FAIL plugin version: expected the name of $id_show before its @ to match $name_re, actual [$(sanitize "$name")]"
    fail=1
    return
  fi
  dir="$REPO/plugins/$name"
  dir_show=$(sanitize "$dir")
  manifest="$dir/.claude-plugin/plugin.json"
  man_show=$(sanitize "$manifest")
  tested -d "$dir" "$dir_show"
  [ -d "$dir" ] || return
  tested -f "$manifest" "$man_show"
  if [ ! -f "$manifest" ]; then
    echo "FAIL plugin version: expected a manifest at $man_show for the plugin directory $dir_show, actual absent"
    fail=1
    return
  fi
  want=$(jq -r 'if type != "object" then error("top level is " + type)
    elif (.version | type) != "string" then error("version is " + (.version | type))
    else .version end' "$manifest" 2>/dev/null); want_rc=$?
  want=${want//$'\r'/}
  echo "jq .version $man_show -> exit=$want_rc value=[$(sanitize "$want")]"
  if [ "$want_rc" -ne 0 ] || [ -z "$want" ] || [ "$want" != "${want%%$'\n'*}" ]; then
    echo "FAIL plugin version: expected one non-empty string version in $man_show, actual jq exit=$want_rc value=[$(sanitize "$want")]"
    fail=1
    return
  fi
  have=$(jq -r --arg id "$id" 'if type != "array" then error("top level is " + type)
    else [.[] | select(.id == $id) | .version]
      | if all(.[]; type == "string") then unique | .[] else error("an entry carries a version that is not a string") end
    end' <<< "$PLUGIN_JSON" 2>/dev/null); have_rc=$?
  have=${have//$'\r'/}
  count=$(line_count "$have")
  echo "jq version of $id_show from claude plugin list --json -> exit=$have_rc count=$count value=[$(sanitize "$have")]"
  if [ "$have_rc" -ne 0 ] || [ "$count" != 1 ]; then
    echo "FAIL plugin version: expected one installed version for $id_show from claude plugin list --json, actual jq exit=$have_rc count=$count"
    fail=1
    return
  fi
  if [ "$have" != "$want" ]; then
    echo "FAIL plugin version: expected $id_show installed at version [$(sanitize "$want")] from $man_show, actual [$(sanitize "$have")]"
    fail=1
  else
    echo "compare the installed version of $id_show against $man_show -> yes, both $(sanitize "$want")"
  fi
}
ecc_text_check() {
  local out="" rc=1 script=bootstrap.sh what="ECC hook commands in hooks/hooks.json of the installed ecc@ecc"
  [ "$DELIVERY" != local ] || script=install-local.sh
  if [ -n "$ECC_PATH" ]; then
    out=$(exec jq -r '[.hooks[]?[]?.hooks[]?.command? | strings] | "\(any(contains([92, 92, 92, 92] | implode))) \(any(contains("resolve-ecc-root")))"' 2>/dev/null < "$ECC_PATH/hooks/hooks.json"); rc=$?
    out=${out//$'\r'/}
  fi
  if [ "$rc" -ne 0 ] || ! [[ $out =~ ^(true|false)\ (true|false)$ ]]; then
    echo "NOTE $what -> not read (exit=$rc); not counted into the exit status"
    return
  fi
  if [ "${BASH_REMATCH[1]}" = true ]; then
    echo "FAIL ECC hook commands: expected none with four backslashes in a row, which fail with a SyntaxError, actual the old hook text; run scripts/$script"
    fail=1
  fi
  if [ "${BASH_REMATCH[2]}" = false ]; then
    echo "NOTE $what -> none holds resolve-ecc-root, so the transcript step cannot recognise ECC's hooks; not counted into the exit status"
  fi
  [ "$out" != "false true" ] || echo "$what -> as expected"
}
ecc_hooks_check() {
  local dir="$LIVE_DIR/projects" out rc read what
  what=$(sanitize "ECC hooks that failed with a SyntaxError in the transcripts of the last 24 hours under $dir")
  if [ ! -d "$dir" ]; then echo "$what -> none, 0 transcripts read"; return; fi
  out=$(exec 2>/dev/null; find "$dir/" -type f -name '*.jsonl' -mmin -1440 | LC_ALL=C TRANSCRIPTS="$dir/" awk '
    index($0, ENVIRON["TRANSCRIPTS"]) != 1 { unread++; next }
    {
      file = $0
      while ((got = (getline line < file)) > 0) if (index(line, "hook_non_blocking_error")) print line
      close(file)
      if (got < 0) unread++; else count++
    }
    END { print count + 0; print unread + 0 }' | jq -n -R -r '
    (now - 86400 | floor | todate) as $since
    | [inputs | fromjson? | numbers, (objects
        | select(.timestamp | strings | test("^[0-9T:.-]+Z\\z") and . >= $since)
        | select(.attachment | objects | .type == "hook_non_blocking_error"
          and (.stderr | strings | contains("SyntaxError"))
          and any(.command, .stderr | strings; contains("resolve-ecc-root")))
        | {timestamp, sessionId, version: ((.version | strings | select(test("^[0-9A-Za-z.+-]{1,32}\\z"))) // "unknown")})] as $rows
    | [$rows[] | numbers] as [$count, $unread]
    | [$rows[] | objects] as $failed
    | "\($count) transcripts read" + (if $unread > 0 then ", \($unread) unreadable" else "" end),
      if $failed == [] then empty
      else "\([$failed[].sessionId] | unique | length) sessions, \($failed | length) records, CLI \([$failed[].version] | unique | join(" ")), the newest at \([$failed[].timestamp] | max)" end'); rc=$?
  out=${out//$'\r'/}
  read=${out%%$'\n'*}
  if [ "$out" != "$read" ]; then
    echo "FAIL ECC hooks: expected no $what, actual ${out#*$'\n'}; $read; a newest time before the last ECC reinstall needs no action"
    fail=1
  elif [ "$rc" -ne 0 ] || [ -z "$out" ] || [[ $read == *unreadable ]]; then
    echo "NOTE $what -> not determined (exit=$rc)${out:+, $out}; not counted into the exit status"
  else
    echo "$what -> none, $read"
  fi
}

DIAGRAMS_PROBE='import os, sys
out = os.dup(1)
null = os.open(os.devnull, os.O_WRONLY)
os.dup2(null, 1)
os.dup2(null, 2)

def say(text):
    os.write(out, (" ".join(text.split()) + "\n").encode("ascii", "backslashreplace"))

say("python %d.%d.%d" % tuple(sys.version_info[:3]))
try:
    import PIL
    say("pillow " + PIL.__version__)
    import importlib.util
    for name in sys.argv[1:]:
        say("module " + name + (" yes" if importlib.util.find_spec(name) else " no"))
except BaseException:
    pass
'
diagrams_show() {
  local shown
  shown=$(sanitize "$(cap "$1")")
  printf '%s' "${shown//FAIL/fail}"
}
diagrams_run() {
  (cd / && env -u PYLAUNCHER_ALLOW_INSTALL -u PYLAUNCHER_ALWAYS_INSTALL PYTHON_MANAGER_AUTOMATIC_INSTALL=false \
    timeout -k 0.5 4 "$@" -B -c "$DIAGRAMS_PROBE" resvg_py cairosvg </dev/null)
}
diagrams_has() {
  local name
  for name; do
    if [[ $name == /* ]]; then [ -e "$name" ] && return; else type -P "$name" >/dev/null && return; fi
  done
  return 1
}
diagrams_report() {
  local cand out version name module answer rest i=0 modules="" python=absent pillow=absent renderer=""
  local nopy="lookups not run, no Python 3.10 or later with Pillow was found for a module lookup"
  local -a cmd=() found=() programs=() outs=()
  if ! type -P timeout >/dev/null; then
    python="not looked for, timeout is not on PATH"
    pillow="not looked for"
    nopy="lookups not run, timeout is not on PATH, so no Python was looked for a module lookup"
  else
    exec 3< <(diagrams_run python3 2>/dev/null) 4< <(diagrams_run python 2>/dev/null) 5< <(diagrams_run py -3 2>/dev/null)
    IFS= read -r -d '' 'outs[0]' <&3
    IFS= read -r -d '' 'outs[1]' <&4
    IFS= read -r -d '' 'outs[2]' <&5
    exec 3<&- 4<&- 5<&-
    for cand in python3 python "py -3"; do
      out=${outs[i]//$'\r'/}
      i=$((i + 1))
      [[ $'\n'$out =~ $'\n'python\ (([0-9]{1,4})\.([0-9]{1,4})\.[0-9]{1,4}) ]] || continue
      version=${BASH_REMATCH[1]}
      if [ "${BASH_REMATCH[2]}" -lt 3 ] || { [ "${BASH_REMATCH[2]}" -eq 3 ] && [ "${BASH_REMATCH[3]}" -lt 10 ]; }; then
        echo "diagrams kit, $cand -> Python $version, too old, the kit needs 3.10 or later"
        continue
      fi
      answer=$(printf '%s\n' "$out" | sed -n 's/^pillow //p')
      [ -n "$answer" ] || continue
      read -r -a cmd <<< "$cand"
      found=("${cmd[@]}")
      python="$cand, $version"
      pillow=$answer
      modules=$out
      break
    done
  fi
  echo "diagrams kit, the first of python3, python and py -3 that reports 3.10 or later and imports Pillow -> $python"
  echo "diagrams kit, Pillow -> $(diagrams_show "$pillow")"
  rest=${KIT_RENDERER:-resvg,rsvg,inkscape,cairosvg,chrome},
  while [ -z "$renderer" ] && [ -n "$rest" ]; do
    read -r name <<< "${rest%%,*}"
    rest=${rest#*,}
    module=""
    case $name in
      resvg) programs=(resvg); module=resvg_py ;;
      rsvg) programs=(rsvg-convert) ;;
      inkscape) programs=(inkscape) ;;
      cairosvg) programs=(); module=cairosvg ;;
      chrome) programs=(google-chrome google-chrome-stable chromium chromium-browser chrome
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") ;;
      *) renderer="lookups not run, error: unknown renderer $name"; break ;;
    esac
    if diagrams_has ${programs[@]+"${programs[@]}"}; then renderer=$name
    elif [ -z "$module" ]; then continue
    elif [ "${#found[@]}" -eq 0 ]; then renderer=$nopy
    else
      answer=$(printf '%s\n' "$modules" | sed -n "s/^module $module //p")
      if [ "$answer" = yes ]; then renderer=$name
      elif [ "$answer" != no ]; then renderer="lookups not run, error: $cand gave no answer for module $module"; fi
    fi
  done
  echo "diagrams kit, the first renderer in the kit's order that is found (a renderer being found does not show that it draws) -> $(diagrams_show "${renderer:-absent}")"
}

run id
echo "HOME -> ${HOME:-}"
run ls -ld ~/.claude /root/.claude /home/user/.claude
echo "command -v jq -> $(command -v jq || echo none)"
if [ -z "${CLAUDE_CONFIG_DIR+set}" ]; then CCD_SHOW=unset
elif [ -z "$CLAUDE_CONFIG_DIR" ]; then CCD_SHOW="set but empty"
else CCD_SHOW="$CLAUDE_CONFIG_DIR"; fi
echo "CLAUDE_CONFIG_DIR -> $CCD_SHOW"
LIVE_DIR="${CLAUDE_CONFIG_DIR-${HOME:-/root}/.claude}"
echo "\${CLAUDE_CONFIG_DIR-\$HOME/.claude} -> ${LIVE_DIR:-empty}"
CYGPATH=$(command -v cygpath || echo none)
if [ "$CYGPATH" != none ] && [ -n "$LIVE_DIR" ]; then
  LIVE_CONV=$(cygpath -u "$LIVE_DIR" 2>/dev/null); LIVE_CONV_RC=$?
  echo "cygpath -u $LIVE_DIR -> exit=$LIVE_CONV_RC value=${LIVE_CONV:-empty}"
  [ "$LIVE_CONV_RC" -ne 0 ] || [ -z "$LIVE_CONV" ] || LIVE_DIR=$LIVE_CONV
fi
case "${LIVE_DIR:-}" in
  /*) ;;
  *) echo "FAIL live config dir path: expected an absolute path, actual ${LIVE_DIR:-empty}"; exit 1 ;;
esac
if [ "$CYGPATH" = none ]; then CANON_HOW="readlink -f"
else CANON_HOW="readlink -f, cygpath -m -l, ASCII lowercased"; fi
LIVE_REAL=$(canon_path "$LIVE_DIR")
echo "$CANON_HOW $LIVE_DIR -> $(sanitize "${LIVE_REAL:-unresolved}")"

resolve_cli
echo "command -v claude -> $(command -v claude || echo none)"
echo "CLAUDE_CODE_EXECPATH -> ${CLAUDE_CODE_EXECPATH:-unset or empty}"
echo "desktop app CLIs under $CLI_GLOB -> $CLI_SEARCH"
echo "claude CLI -> ${CLI:-none} from $CLI_FROM"
if [ -n "$CLI" ]; then
  run "$CLI" --version
  echo "\$ claude plugin list --json"
  PLUGIN_JSON=$("$CLI" plugin list --json 2>/dev/null); PLUGIN_RC=$?
else
  PLUGIN_JSON=""; PLUGIN_RC=127
fi
echo "claude plugin list --json -> exit=$PLUGIN_RC"
PLUGIN_IDS=$(jq -r 'if type == "array" then (.[] | .id // empty) else empty end' <<< "$PLUGIN_JSON" 2>/dev/null); IDS_RC=$?
PLUGIN_IDS=${PLUGIN_IDS//$'\r'/}
ECC_PATH=""
PLUGIN_ARRAY=$(jq -r 'type' <<< "$PLUGIN_JSON" 2>/dev/null)
echo "jq type of that output -> ${PLUGIN_ARRAY:-unreadable}"
if [ "$PLUGIN_RC" -ne 0 ]; then CLI_PLUGINS=unknown
elif [ "$PLUGIN_ARRAY" != array ] || [ "$IDS_RC" -ne 0 ]; then CLI_PLUGINS=unknown
elif [ -z "$PLUGIN_IDS" ]; then CLI_PLUGINS=no
else CLI_PLUGINS=yes; fi
echo "CLI_PLUGINS -> $CLI_PLUGINS"
echo "plugin ids -> $(sanitize "${PLUGIN_IDS:-none}")"
diagrams_report

LIVE_SETTINGS_STATE=$(jq -r 'if type == "object" then (if has("enabledPlugins") then "key present" else "key absent" end) else "top level is " + type end' "$LIVE_DIR/settings.json" 2>/dev/null)
if [ ! -f "$LIVE_DIR/settings.json" ]; then LIVE_SETTINGS_STATE="file absent"
elif [ -z "$LIVE_SETTINGS_STATE" ]; then LIVE_SETTINGS_STATE="unreadable or no JSON document"
elif [ "$LIVE_SETTINGS_STATE" != "${LIVE_SETTINGS_STATE%%$'\n'*}" ]; then LIVE_SETTINGS_STATE="more than one JSON document"
fi
echo "$LIVE_DIR/settings.json enabledPlugins -> $LIVE_SETTINGS_STATE"
case "$LIVE_SETTINGS_STATE" in
  "key present") HAS_EP=yes ;;
  "key absent") HAS_EP=no ;;
  *) HAS_EP=unknown ;;
esac
echo "HAS_EP -> $HAS_EP"

MANIFEST="$LIVE_DIR/.my-harness-wrapper.manifest.json"
tested -f "$MANIFEST"
if [ ! -f "$MANIFEST" ]; then
  echo "FAIL manifest: expected .my-harness-wrapper.manifest.json in $LIVE_DIR, actual absent"
  exit 1
fi
run cat "$MANIFEST"

fail=0

MAN_LOCAL=$(jq -r 'if type == "object" then (.local_checkout // empty | strings) else empty end' "$MANIFEST" 2>/dev/null); MAN_LOCAL_RC=$?
MAN_LOCAL=${MAN_LOCAL%$'\r'}
if [ -n "$MAN_LOCAL" ]; then DELIVERY=local; else DELIVERY=cloud; fi
echo "jq -r .local_checkout $MANIFEST -> exit=$MAN_LOCAL_RC value=$(sanitize "${MAN_LOCAL:-empty}")"
echo "git hooks delivery -> $DELIVERY"
if [ "$MAN_LOCAL_RC" -ne 0 ]; then
  echo "FAIL manifest.local_checkout: expected a readable manifest to take the delivery from, actual jq exit=$MAN_LOCAL_RC"
  fail=1
fi

want_commit=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null)
have_commit=$(jq -r '.commit // ""' "$MANIFEST" 2>/dev/null)
if [ "${have_commit:-unresolved-manifest}" != "${want_commit:-unresolved-repo}" ]; then
  echo "FAIL manifest.commit: expected ${want_commit:-unresolved-repo} from git -C $REPO rev-parse --short HEAD, actual ${have_commit:-unresolved-manifest}"
  fail=1
fi

SETUP="$REPO/env/setup.sh"
WANT_FROM="the export BOOTSTRAP_VERSION= line of $SETUP"
tested -f "$SETUP"
EXPORT_LINES=$(grep -a '^export BOOTSTRAP_VERSION=' "$SETUP" 2>/dev/null); EXPORT_RC=$?
if [ "$EXPORT_RC" -gt 1 ]; then
  WANT_STATE=unread; WANT_SHOW="not read (grep exit=$EXPORT_RC)"
elif [ "$EXPORT_RC" -eq 1 ]; then
  WANT_STATE=unread; WANT_SHOW="no such line (grep exit=1)"
elif [ -z "$EXPORT_LINES" ]; then
  WANT_STATE=unread; WANT_SHOW="matched but produced no output (grep exit=0)"
elif [ "$EXPORT_LINES" != "${EXPORT_LINES%%$'\n'*}" ]; then
  WANT_STATE=unread
  WANT_SHOW="more than one line [$(sanitize "$EXPORT_LINES")] (grep exit=0)"
else
  want_version=${EXPORT_LINES#export BOOTSTRAP_VERSION=}
  want_version=${want_version%"${want_version##*[!$' \t']}"}
  case "$want_version" in
    '')
      WANT_STATE=unread; WANT_SHOW="present and empty (grep exit=0)" ;;
    *[!0-9A-Za-z._-]*)
      WANT_STATE=unread
      WANT_SHOW="unparsed value [$(sanitize "$want_version")] (grep exit=0)" ;;
    *)
      WANT_STATE=value; WANT_SHOW="[$want_version]" ;;
  esac
fi
echo "grep '^export BOOTSTRAP_VERSION=' $SETUP -> $WANT_SHOW"
case "$WANT_STATE" in
  value) ;;
  unread)
    echo "FAIL expected version: expected one 'export BOOTSTRAP_VERSION=' line in $SETUP carrying a value of [0-9A-Za-z._-], actual $WANT_SHOW"
    fail=1 ;;
  *)
    echo "FAIL expected version: expected a known internal state, actual [$WANT_STATE]"
    fail=1 ;;
esac
VER_PROG='if type != "object" then "!top level is " + type
elif (has("bootstrap_version") | not) then "!field absent"
elif .bootstrap_version == null then "!field null"
elif (.bootstrap_version | type) != "string" then "!field is " + (.bootstrap_version | type)
else "=" + .bootstrap_version end'
have_version=$(jq -r "$VER_PROG" "$MANIFEST" 2>/dev/null); VER_RC=$?
if [ "$VER_RC" -ne 0 ]; then
  VER_SHOW="unreadable (jq exit=$VER_RC)"; VER_STATE=fail
elif [ -z "$have_version" ]; then
  VER_SHOW="no JSON document (jq exit=0)"; VER_STATE=fail
elif [ "$have_version" != "${have_version%%$'\n'*}" ]; then
  VER_SHOW="multiple values extracted [$(printf '%s' "$have_version" | tr '\n' ' ')] (jq exit=0)"; VER_STATE=fail
else
  case "$have_version" in
    '!'*) VER_SHOW="${have_version#!} (jq exit=0)"; VER_STATE=fail ;;
    '=')  VER_SHOW="present and empty (jq exit=0)"; VER_STATE=note ;;
    '='*) VER_SHOW="${have_version#=}"; VER_STATE=compare ;;
    *)    VER_SHOW="unrecognised extraction [$have_version]"; VER_STATE=fail ;;
  esac
fi
echo "jq .bootstrap_version $MANIFEST -> $VER_SHOW"
echo "test -f /home/user/bootstrap.log -> $([ -f /home/user/bootstrap.log ] && echo yes || echo no)"
if [ -f /home/user/bootstrap.log ]; then
  BLOG_LINE=$(grep -m1 '^BOOTSTRAP_VERSION=' /home/user/bootstrap.log 2>/dev/null); BLOG_RC=$?
  if [ "$BLOG_RC" -eq 0 ]; then BLOG_SHOW="$BLOG_LINE"
  elif [ "$BLOG_RC" -eq 1 ]; then BLOG_SHOW="no BOOTSTRAP_VERSION line (grep exit=1)"
  else BLOG_SHOW="unreadable (grep exit=$BLOG_RC)"; fi
  echo "grep -m1 '^BOOTSTRAP_VERSION=' /home/user/bootstrap.log -> $BLOG_SHOW"
fi
case "$VER_STATE" in
  fail)
    echo "FAIL manifest.bootstrap_version: expected a string version in $MANIFEST, actual $VER_SHOW"
    fail=1 ;;
  note|compare)
    if [ "$WANT_STATE" != value ]; then
      echo "compare manifest.bootstrap_version against $WANT_FROM -> no, no expectation was read"
    elif [ "$VER_STATE" = note ]; then
      echo "NOTE manifest.bootstrap_version: expected $want_version from $WANT_FROM, actual $VER_SHOW; not counted into the exit status"
    elif [ "$VER_SHOW" != "$want_version" ]; then
      echo "FAIL manifest.bootstrap_version: expected $want_version from $WANT_FROM, actual $VER_SHOW"
      fail=1
    else
      echo "compare manifest.bootstrap_version against $WANT_FROM -> yes, both $want_version"
    fi ;;
  *)
    echo "FAIL manifest.bootstrap_version: expected a known internal state, actual [$VER_STATE]"
    fail=1 ;;
esac

if [ "$CLI_PLUGINS" = unknown ]; then
  echo "FAIL live config dir agreement: expected claude plugin list --json to report a plugin state, actual could not tell (exit=$PLUGIN_RC, type ${PLUGIN_ARRAY:-unreadable})"
  fail=1
elif [ "$HAS_EP" = unknown ]; then
  echo "FAIL live config dir agreement: expected a readable object in $LIVE_DIR/settings.json, actual $LIVE_SETTINGS_STATE"
  fail=1
elif [ "$HAS_EP" != "$CLI_PLUGINS" ]; then
  echo "FAIL live config dir agreement: expected claude plugin list and $LIVE_DIR/settings.json to agree, actual plugins-listed=$CLI_PLUGINS and enabledPlugins=$HAS_EP"
  fail=1
fi

MAN_RAW=$(jq -r '.config_dir // ""' "$MANIFEST" 2>/dev/null); MAN_RC=$?
if [ "$MAN_RC" -ne 0 ]; then
  MAN_DIR=""; MAN_SHOW="unreadable (jq exit=$MAN_RC)"
elif [ -z "$MAN_RAW" ]; then
  MAN_DIR=""; MAN_SHOW="absent or empty"
else
  MAN_DIR="$MAN_RAW"; MAN_SHOW="$MAN_RAW"
  if [ "$CYGPATH" != none ]; then
    MAN_CONV=$(cygpath -u "$MAN_RAW" 2>/dev/null) && [ -n "$MAN_CONV" ] && MAN_DIR=$MAN_CONV && MAN_SHOW="$MAN_RAW, cygpath -u $MAN_CONV"
  fi
  case "$MAN_DIR" in /*) ;; *) MAN_SHOW="$MAN_RAW (not an absolute path)"; MAN_DIR="" ;; esac
fi
echo "jq -r .config_dir $MANIFEST -> $MAN_SHOW"
MAN_REAL=$([ -n "$MAN_DIR" ] && canon_path "$MAN_DIR")
if [ "${LIVE_REAL:-unresolved-live}" != "${MAN_REAL:-unresolved-manifest}" ]; then
  echo "FAIL manifest.config_dir: expected $LIVE_DIR (resolves to $(sanitize "${LIVE_REAL:-unresolved}")), actual $MAN_SHOW (resolves to $(sanitize "${MAN_REAL:-unresolved}"))"
  fail=1
fi

DELIVERED_MD="$REPO/config/CLAUDE.md"
LIVE_MD="$LIVE_DIR/CLAUDE.md"
tested -f "$DELIVERED_MD"
tested -f "$LIVE_MD"
if [ ! -f "$DELIVERED_MD" ]; then
  echo "FAIL payload: expected a file at $DELIVERED_MD, actual absent"
  fail=1
elif [ ! -f "$LIVE_MD" ]; then
  echo "FAIL payload: expected $LIVE_MD delivered from $DELIVERED_MD, actual absent"
  fail=1
else
  cmp -s "$DELIVERED_MD" "$LIVE_MD"; CMP_RC=$?
  echo "cmp -s $DELIVERED_MD $LIVE_MD -> exit=$CMP_RC"
  case "$CMP_RC" in
    0) echo "compare payload against $DELIVERED_MD -> yes, the live file is identical" ;;
    1) echo "FAIL payload: expected $LIVE_MD identical to $DELIVERED_MD, actual differs"
       fail=1 ;;
    *) echo "FAIL payload: expected cmp to compare $LIVE_MD against $DELIVERED_MD, actual cmp exit=$CMP_RC"
       fail=1 ;;
  esac
fi

DELIVERED_SETTINGS="$REPO/config/settings.json"
LIVE_SETTINGS="$LIVE_DIR/settings.json"
tested -f "$DELIVERED_SETTINGS"
tested -f "$LIVE_SETTINGS"
SKEYS=$(jq -r 'if type == "object" then keys_unsorted[] else empty end' "$DELIVERED_SETTINGS" 2>/dev/null); SKEYS_RC=$?
SKEYS=${SKEYS//$'\r'/}
if [ "$SKEYS_RC" -ne 0 ] || [ -z "$SKEYS" ]; then
  echo "FAIL settings: expected a JSON object with at least one key in $DELIVERED_SETTINGS, actual jq exit=$SKEYS_RC with $(line_count "$SKEYS") keys"
  fail=1
fi
echo "keys delivered by $DELIVERED_SETTINGS -> $(sanitize "${SKEYS:-none}")"
while IFS= read -r SKEY || [ -n "${SKEY:-}" ]; do
  [ -n "${SKEY:-}" ] || continue
  WANT_SET=$(settings_probe "$DELIVERED_SETTINGS" "$SKEY"); SWANT_RC=$?
  if [ "$SWANT_RC" -ne 0 ] || [ -z "$WANT_SET" ]; then
    echo "FAIL settings.$SKEY: expected a value from $DELIVERED_SETTINGS, actual no expectation could be read (jq exit=$SWANT_RC)"
    fail=1
    continue
  fi
  case "$WANT_SET" in
    *'"state":"present"'*) ;;
    *)
      echo "FAIL settings.$SKEY: expected $SKEY present in $DELIVERED_SETTINGS, actual $(sanitize "$WANT_SET")"
      fail=1
      continue ;;
  esac
  CARRY=$(settings_carries "$LIVE_SETTINGS" "$DELIVERED_SETTINGS" "$SKEY"); CARRY_RC=$?
  if [ "$CARRY_RC" -ne 0 ] || [ -z "$CARRY" ]; then
    CARRY_SHOW="not determined (jq exit=$CARRY_RC)"
  else
    CARRY_SHOW="$(sanitize "$CARRY")"
  fi
  if [ "$CARRY" != "carries" ]; then
    echo "FAIL settings.$SKEY: expected $LIVE_SETTINGS to carry the $SKEY value of $DELIVERED_SETTINGS, actual $CARRY_SHOW"
    fail=1
  else
    echo "compare settings.$SKEY against $DELIVERED_SETTINGS -> yes, the live value carries it"
  fi
done <<SKEYS_EOF
$SKEYS
SKEYS_EOF

HOOK_HARNESS_DIR=$(jq -r 'if type == "object" and (.env | type) == "object" then (.env.HARNESS_DIR // empty | strings) else empty end' "$LIVE_SETTINGS" 2>/dev/null); HOOK_HD_RC=$?
HOOK_HARNESS_DIR=${HOOK_HARNESS_DIR%$'\r'}
HOOK_OK=no
HOOK_NOTE=""
HOOK_SHOW=$(live_state "$HOOK_HARNESS_DIR" "")
if [ -n "$HOOK_HARNESS_DIR" ]; then
  HOOK_REAL=$(canon_path "$HOOK_HARNESS_DIR")
  REPO_REAL=$(canon_path "$REPO")
  if [ "${HOOK_REAL:-unresolved-hook}" = "${REPO_REAL:-unresolved-repo}" ]; then HOOK_OK=yes; HOOK_SHOW=$(sanitize "$HOOK_HARNESS_DIR")
  else HOOK_NOTE=", expected a path naming $REPO"; fi
fi
echo "jq -r .env.HARNESS_DIR $LIVE_SETTINGS -> exit=$HOOK_HD_RC value=$HOOK_SHOW$HOOK_NOTE"
if [ -n "$HOOK_HARNESS_DIR" ]; then
  if [ "$HOOK_OK" != yes ]; then
    echo "FAIL hook harness dir: expected env.HARNESS_DIR in $LIVE_SETTINGS to name $REPO (resolves to $(sanitize "${REPO_REAL:-unresolved}")), actual $HOOK_SHOW"
    fail=1
  else
    echo "compare env.HARNESS_DIR against $REPO -> yes, both resolve to $(sanitize "$REPO_REAL")"
  fi
fi

GUARD_OK=no
GUARD_MARK='attribution-guard: matched line ->'
GUARD_BODY='what changed, in one sentence.

_Generated by [Claude Code](https://claude.ai/code)_'
GUARD_INPUT=$(jq -n --arg c "gh pr create --title t --body \"$GUARD_BODY\"" '{tool_name:"Bash",tool_input:{command:$c}}' 2>/dev/null); GUARD_IN_RC=$?
GUARD_CMD=$(jq -r 'if type == "object" then ([.hooks.PreToolUse[]?.hooks[]? | select(.type == "command") | .command | select(type == "string" and contains("attribution-guard.sh"))] | .[0] // empty) else empty end' "$LIVE_SETTINGS" 2>/dev/null); GUARD_CMD_RC=$?
if [ "$GUARD_IN_RC" -ne 0 ] || [ -z "$GUARD_INPUT" ]; then
  GUARD_SHOW="sample input not built (jq exit=$GUARD_IN_RC)"
elif [ "$GUARD_CMD_RC" -ne 0 ] || [ -z "$GUARD_CMD" ]; then
  GUARD_SHOW="no PreToolUse command in $LIVE_SETTINGS references attribution-guard.sh (jq exit=$GUARD_CMD_RC)"
else
  GUARD_ERR=$(printf '%s' "$GUARD_INPUT" | hook_run "$GUARD_CMD" 2>&1 >/dev/null); GUARD_RC=$?
  if [ "$GUARD_RC" -ne 2 ]; then
    GUARD_SHOW="exit=$GUARD_RC, $(line_count "$GUARD_ERR") lines on stderr, not shown"
  elif [[ $GUARD_ERR == *"$GUARD_MARK"* ]]; then
    GUARD_SHOW="exit=2 carrying $GUARD_MARK"
    GUARD_OK=yes
  else
    GUARD_SHOW="exit=2 without $GUARD_MARK, $(line_count "$GUARD_ERR") lines on stderr, not shown"
  fi
fi
echo "run the live PreToolUse command on a gh pr create body carrying the footer -> $GUARD_SHOW"
if [ "$GUARD_OK" != yes ]; then
  echo "FAIL PreToolUse attribution guard: expected exit=2 carrying $GUARD_MARK from the live PreToolUse command in $LIVE_SETTINGS on a gh pr create body carrying the footer, actual $GUARD_SHOW"
  fail=1
fi
CLEAN_BODY='what changed, in one sentence.'
CLEAN_INPUT=$(jq -n --arg c "gh pr create --title t --body \"$CLEAN_BODY\"" '{tool_name:"Bash",tool_input:{command:$c}}' 2>/dev/null); CLEAN_IN_RC=$?
guard_clean_check "$CLEAN_INPUT" "$CLEAN_IN_RC" "$GUARD_CMD" "$GUARD_CMD_RC" PreToolUse "a gh pr create body without the footer"

POST_OK=no
POST_MARK='attribution-guard: matched line in the response body ->'
POST_INPUT=$(jq -n --arg b "$GUARD_BODY" '{hook_event_name:"PostToolUse",tool_name:"mcp__github__create_pull_request",tool_input:{body:"what changed, in one sentence."},tool_response:{body:$b}}' 2>/dev/null); POST_IN_RC=$?
POST_CMD=$(jq -r 'if type == "object" then ([.hooks.PostToolUse[]?.hooks[]? | select(.type == "command") | .command | select(type == "string" and contains("attribution-guard.sh"))] | .[0] // empty) else empty end' "$LIVE_SETTINGS" 2>/dev/null); POST_CMD_RC=$?
if [ "$POST_IN_RC" -ne 0 ] || [ -z "$POST_INPUT" ]; then
  POST_SHOW="sample input not built (jq exit=$POST_IN_RC)"
elif [ "$POST_CMD_RC" -ne 0 ] || [ -z "$POST_CMD" ]; then
  POST_SHOW="no PostToolUse command in $LIVE_SETTINGS references attribution-guard.sh (jq exit=$POST_CMD_RC)"
else
  POST_ERR=$(printf '%s' "$POST_INPUT" | hook_run "$POST_CMD" 2>&1 >/dev/null); POST_RC=$?
  if [ "$POST_RC" -ne 2 ]; then
    POST_SHOW="exit=$POST_RC, $(line_count "$POST_ERR") lines on stderr, not shown"
  elif [[ $POST_ERR == *"$POST_MARK"* ]]; then
    POST_SHOW="exit=2 carrying $POST_MARK"
    POST_OK=yes
  else
    POST_SHOW="exit=2 without $POST_MARK, $(line_count "$POST_ERR") lines on stderr, not shown"
  fi
fi
echo "run the live PostToolUse command on a create response whose body carries the footer -> $POST_SHOW"
if [ "$POST_OK" != yes ]; then
  echo "FAIL PostToolUse attribution guard: expected exit=2 carrying $POST_MARK from the live PostToolUse command in $LIVE_SETTINGS on a create response whose body carries the footer, actual $POST_SHOW"
  fail=1
fi
POST_CLEAN_INPUT=$(jq -n --arg b "$CLEAN_BODY" '{hook_event_name:"PostToolUse",tool_name:"mcp__github__create_pull_request",tool_input:{body:$b},tool_response:{body:$b}}' 2>/dev/null); POST_CLEAN_IN_RC=$?
guard_clean_check "$POST_CLEAN_INPUT" "$POST_CLEAN_IN_RC" "$POST_CMD" "$POST_CMD_RC" PostToolUse "a create response whose body carries no footer"

tested -f "$REPO/config/plugins.tsv"
if [ -f "$REPO/config/plugins.tsv" ]; then
  while IFS=$'\t' read -r -u 3 mp_source plugin_id _rest || [ -n "${mp_source:-}" ]; do
    mp_source=${mp_source%$'\r'}; plugin_id=${plugin_id%$'\r'}
    case "${mp_source:-}" in ''|'#'*) continue ;; esac
    [ -n "${plugin_id:-}" ] || continue
    if [ "$CLI_PLUGINS" = unknown ]; then
      echo "FAIL plugin: expected an id list from claude plugin list --json to test $plugin_id against, actual could not tell"
      fail=1
      continue
    fi
    FOUND=no
    while IFS= read -r have_id || [ -n "${have_id:-}" ]; do
      [ "$have_id" = "$plugin_id" ] && FOUND=yes
    done <<IDS_EOF
$PLUGIN_IDS
IDS_EOF
    if [ "$FOUND" = yes ]; then
      echo "plugin_id $plugin_id in claude plugin list --json -> yes"
      plugin_enabled_check "$plugin_id"
      plugin_deps_check "$plugin_id"
      plugin_version_check "$plugin_id"
      SHIP_NAME=${plugin_id%%@*}
      if [ -n "$SHIP_NAME" ] && [ -d "$REPO/plugins/$SHIP_NAME" ]; then
        plugin_content_check "$plugin_id" "$REPO" "$PLUGIN_JSON"
        if [ "$PC_EQUAL" = yes ]; then
          echo "compare the files under the installPath of $(sanitize "$plugin_id") against $REPO HEAD:plugins/$(sanitize "$SHIP_NAME") -> yes, $PC_FILES files"
        else
          echo "FAIL plugin contents: expected the files under the installPath of $(sanitize "$plugin_id") to equal $REPO HEAD:plugins/$(sanitize "$SHIP_NAME"), actual $PC_DETAIL"
          fail=1
        fi
      fi
    else
      echo "FAIL plugin: expected $plugin_id from $REPO/config/plugins.tsv among the installed ids, actual $(sanitize "${PLUGIN_IDS:-none}")"
      fail=1
    fi
  done 3< "$REPO/config/plugins.tsv"
else
  echo "FAIL config/plugins.tsv: expected a file at $REPO/config/plugins.tsv, actual absent"
  fail=1
fi

ecc_text_check
ecc_hooks_check

git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; REPO_RC=$?
echo "git -C $REPO rev-parse --git-dir -> exit=$REPO_RC"
RGIT=(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_COMMON_DIR -u GIT_ALTERNATE_OBJECT_DIRECTORIES git)
STATUS_TIMEOUT=10
if command -v timeout >/dev/null 2>&1; then TO=(timeout "$STATUS_TIMEOUT"); else TO=(); fi
COPY_TOP=no
if [ "$REPO_RC" -ne 0 ]; then
  COPY_SHOW="repo unreadable (git rev-parse exit=$REPO_RC)"
else
  TOP_RAW=$("${RGIT[@]}" -C "$REPO" rev-parse --show-toplevel 2>/dev/null); TOP_RC=$?
  TOP_REAL=$([ -n "$TOP_RAW" ] && canon_path "$TOP_RAW")
  REPO_TOP_REAL=$(canon_path "$REPO")
  if [ "$TOP_RC" -ne 0 ] || [ -z "$TOP_RAW" ]; then
    COPY_SHOW="unreadable (git exit=$TOP_RC)"
  elif [ -z "$TOP_REAL" ]; then
    COPY_SHOW="no, the top level [$(sanitize "$(cap "$TOP_RAW")")] did not resolve through canon_path"
  elif [ "$TOP_REAL" != "${REPO_TOP_REAL:-unresolved-repo}" ]; then
    COPY_SHOW="no, the top level is [$(sanitize "$(cap "$TOP_RAW")")]"
  else
    COPY_SHOW=yes; COPY_TOP=yes
  fi
fi
echo "git -C $REPO rev-parse --show-toplevel names $REPO -> $COPY_SHOW"
BRANCH_OUT=""; BRANCH_RC=""
if [ "$COPY_TOP" != yes ]; then
  BRANCH_SHOW="not read, top level check $COPY_SHOW"
else
  BRANCH_OUT=$("${RGIT[@]}" -C "$REPO" symbolic-ref -q HEAD 2>/dev/null); BRANCH_RC=$?
  if [ "$BRANCH_RC" -eq 1 ]; then
    BRANCH_SHOW="detached HEAD (git exit=1)"
  elif [ "$BRANCH_RC" -ne 0 ]; then
    BRANCH_SHOW="unreadable (git exit=$BRANCH_RC)"
  else
    BRANCH_SHOW="[$(sanitize "$(cap "$BRANCH_OUT")")]"
  fi
fi
echo "git -C $REPO symbolic-ref -q HEAD -> $BRANCH_SHOW"
if [ "$COPY_TOP" != yes ] || [ "$BRANCH_RC" != 0 ] || [ "$BRANCH_OUT" != "refs/heads/$HARNESS_REF" ]; then
  echo "FAIL deployed copy branch: expected [refs/heads/$HARNESS_REF] from git -C $REPO symbolic-ref -q HEAD, actual $BRANCH_SHOW"
  fail=1
fi
STATUS_OK=no
FLAG_SHOW="not read"
if [ "$COPY_TOP" != yes ]; then
  STATUS_SHOW="not read, top level check $COPY_SHOW"
else
  STATUS_ERRF=$(mktemp 2>/dev/null)
  if [ -z "${STATUS_ERRF:-}" ]; then
    STATUS_SHOW="not read, mktemp produced no file"
  else
    STATUS_OUT=$(${TO[@]+"${TO[@]}"} "${RGIT[@]}" -C "$REPO" -c core.fsmonitor=false -c core.quotePath=true --no-optional-locks status --porcelain --untracked-files=all --ignore-submodules=none 2>"$STATUS_ERRF"); STATUS_RC=$?
    STATUS_ERR=$(cat "$STATUS_ERRF" 2>/dev/null)
    rm -f "$STATUS_ERRF"
    if [ "$STATUS_RC" -eq 124 ] && [ "${#TO[@]}" -gt 0 ]; then
      STATUS_SHOW="timed out after ${STATUS_TIMEOUT}s (exit=124)"
    elif [ "$STATUS_RC" -ne 0 ]; then
      STATUS_SHOW="unreadable (git exit=$STATUS_RC) [$(sanitize "$(cap "$STATUS_ERR")")]"
    elif [ -n "$STATUS_ERR" ]; then
      STATUS_SHOW="unreadable, git wrote to stderr [$(sanitize "$(cap "$STATUS_ERR")")] (git exit=0)"
    elif [ -z "$STATUS_OUT" ]; then
      STATUS_SHOW="no entries (git exit=0)"; STATUS_OK=yes
    else
      STATUS_COUNT=$(printf '%s\n' "$STATUS_OUT" | grep -a -c '')
      STATUS_FIRST=$(printf '%s\n' "$STATUS_OUT" | head -n 5 | LC_ALL=C cut -b 1-120 | {
        IFS= read -r l; s=$l
        while IFS= read -r l; do s="$s | $l"; done
        printf '%s' "$s"
      })
      STATUS_SHOW="$STATUS_COUNT entries, the first up to 5 at up to 120 bytes each [$(sanitize "$STATUS_FIRST")] (git exit=0)"
    fi
  fi
  FLAG_OUT=$("${RGIT[@]}" -C "$REPO" ls-files -v 2>/dev/null); FLAG_RC=$?
  if [ "$FLAG_RC" -ne 0 ]; then
    FLAG_SHOW="unreadable (git exit=$FLAG_RC)"; STATUS_OK=no
  else
    FLAG_COUNT=$(printf '%s\n' "$FLAG_OUT" | LC_ALL=C grep -a -c -E '^([a-z]|S) ')
    FLAG_SHOW=$FLAG_COUNT
    [ "$FLAG_COUNT" = 0 ] || STATUS_OK=no
  fi
fi
echo "git -C $REPO status --porcelain --untracked-files=all --ignore-submodules=none -> $STATUS_SHOW"
echo "git -C $REPO ls-files -v, entries marked skip-worktree or assume-unchanged -> $FLAG_SHOW"
if [ "$STATUS_OK" != yes ]; then
  echo "FAIL deployed copy changes: expected no entries from git -C $REPO status --porcelain --untracked-files=all --ignore-submodules=none and no entry marked skip-worktree or assume-unchanged, actual status $STATUS_SHOW, marked $FLAG_SHOW"
  fail=1
fi
REMOTE_TIMEOUT=5
REMOTE_REF="refs/heads/$HARNESS_REF"
DEPLOYED=""; REMOTE_HEAD=""
if [ "$REPO_RC" -ne 0 ]; then
  DEPLOYED_SHOW="not read, repo unreadable (git rev-parse exit=$REPO_RC)"
else
  DEPLOYED_OUT=$("${RGIT[@]}" -C "$REPO" rev-parse --verify -q HEAD 2>/dev/null); DEPLOYED_RC=$?
  if [ "$DEPLOYED_RC" -eq 0 ] && [[ "$DEPLOYED_OUT" =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]]; then
    DEPLOYED=$DEPLOYED_OUT; DEPLOYED_SHOW="[$DEPLOYED]"
  else
    DEPLOYED_SHOW="unreadable (git exit=$DEPLOYED_RC) [$(sanitize "$(cap "$DEPLOYED_OUT")")]"
  fi
fi
echo "git -C $REPO rev-parse --verify -q HEAD -> $DEPLOYED_SHOW"
if [ "$REPO_RC" -ne 0 ]; then
  REMOTE_SHOW="not read, repo unreadable (git rev-parse exit=$REPO_RC)"
elif ! command -v timeout >/dev/null 2>&1; then
  REMOTE_SHOW="not read, command -v timeout -> none"
else
  ORIGIN_URL=$("${RGIT[@]}" -C "$REPO" config --get remote.origin.url 2>/dev/null); ORIGIN_RC=$?
  if [ "$ORIGIN_RC" -ne 0 ] || [ -z "$ORIGIN_URL" ]; then
    REMOTE_SHOW="not read, git -C $REPO config --get remote.origin.url -> exit=$ORIGIN_RC$([ "$ORIGIN_RC" -ne 0 ] || printf ' value=empty')"
  else
    REMOTE_OUT=$(cd / && GIT_TERMINAL_PROMPT=0 timeout -k 2 "$REMOTE_TIMEOUT" "${RGIT[@]}" ls-remote -- "$ORIGIN_URL" "$REMOTE_REF" </dev/null 2>/dev/null); REMOTE_RC=$?
    REMOTE_OUT=${REMOTE_OUT//$'\r'/}
    REMOTE_LINE=$(printf '%s\n' "$REMOTE_OUT" | LC_ALL=C grep -a -E "^([0-9a-f]{40}|[0-9a-f]{64})"$'\t'"$REMOTE_REF\$" | head -n 1)
    if [ "$REMOTE_RC" -eq 124 ] || [ "$REMOTE_RC" -eq 137 ]; then
      REMOTE_SHOW="not read, timed out after ${REMOTE_TIMEOUT}s (exit=$REMOTE_RC)"
    elif [ "$REMOTE_RC" -ge 125 ] && [ "$REMOTE_RC" -le 127 ]; then
      REMOTE_SHOW="not read (timeout or env exit=$REMOTE_RC)"
    elif [ "$REMOTE_RC" -ne 0 ]; then
      REMOTE_SHOW="not read (git exit=$REMOTE_RC)"
    elif [ -z "$REMOTE_LINE" ]; then
      REMOTE_SHOW="not read, no $REMOTE_REF line (git exit=0)"
    else
      REMOTE_HEAD=${REMOTE_LINE%%$'\t'*}; REMOTE_SHOW="[$REMOTE_HEAD]"
    fi
  fi
fi
echo "git ls-remote -- <origin URL of $REPO> $REMOTE_REF, under timeout ${REMOTE_TIMEOUT}s -> $REMOTE_SHOW"
if [ -z "$REMOTE_HEAD" ]; then
  echo "NOTE remote $HARNESS_REF head: expected a head from git ls-remote -- <origin URL of $REPO> $REMOTE_REF, actual $REMOTE_SHOW; not counted into the exit status"
elif [ -z "$DEPLOYED" ]; then
  echo "NOTE remote $HARNESS_REF head: expected the deployed commit from git -C $REPO rev-parse --verify -q HEAD to compare against $REMOTE_HEAD, actual $DEPLOYED_SHOW; not counted into the exit status"
elif [ "$DEPLOYED" != "$REMOTE_HEAD" ]; then
  echo "NOTE remote $HARNESS_REF head: expected the deployed commit $DEPLOYED to equal the head of $REMOTE_REF on origin, actual $REMOTE_HEAD; not counted into the exit status"
else
  echo "compare the deployed commit against the head of $REMOTE_REF on origin -> yes, both $DEPLOYED"
fi
CFG_MAIL=$(git -C "$REPO" config --get user.email 2>/dev/null); CFG_RC=$?
if [ "$REPO_RC" -ne 0 ]; then
  CFG_SHOW="repo unreadable (git rev-parse exit=$REPO_RC); any value here would come from global scope"
elif [ "$CFG_RC" -eq 1 ]; then
  CFG_SHOW="unset (git exit=1)"
elif [ "$CFG_RC" -ne 0 ]; then
  CFG_SHOW="unreadable (git exit=$CFG_RC)"
elif [ -z "$CFG_MAIL" ]; then
  CFG_SHOW="present with empty or absent value (git exit=0)"
elif [ "$CFG_MAIL" != "${CFG_MAIL%%$'\n'*}" ]; then
  CFG_SHOW="multiple lines [$(sanitize "$CFG_MAIL")] (git exit=0)"
else
  CFG_SHOW="[$(sanitize "$CFG_MAIL")]"
fi
echo "git -C $REPO config --get user.email -> $CFG_SHOW (not asserted; shown for contrast)"

ident_var_state() {
  if [ -z "${!1+set}" ]; then printf 'unset'
  elif [ -z "${!1}" ]; then printf 'set but empty'
  else printf 'set'; fi
}
email_causes() {
  local v=$1 ats local_part domain rest label labels=0 why=""
  local empty=no long=no chars=no hyphen=no
  ats=${v//[!@]/}
  if [ "${#ats}" -ne 1 ]; then
    printf '%s' ", ${#ats} @ signs"
    return
  fi
  local_part=${v%@*}; domain=${v#*@}
  [ -n "$local_part" ] || why="$why, an empty local part"
  case "$local_part" in
    *[$' \t\n\r\v\f<>']*) why="$why, whitespace, < or > in the local part" ;;
  esac
  rest="$domain."
  while [ -n "$rest" ]; do
    label=${rest%%.*}; rest=${rest#*.}
    labels=$((labels + 1))
    [ -n "$label" ] || empty=yes
    [ "${#label}" -le 63 ] || long=yes
    case "$label" in
      *[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-]*) chars=yes ;;
    esac
    case "$label" in -*|*-) hyphen=yes ;; esac
  done
  [ "$labels" -ge 2 ] || why="$why, a domain of a single label"
  [ "$empty" = no ] || why="$why, an empty domain label"
  [ "$long" = no ] || why="$why, a domain label longer than 63 characters"
  [ "$chars" = no ] || why="$why, a domain label carrying a character other than an ASCII letter, digit or hyphen"
  [ "$hyphen" = no ] || why="$why, a domain label with a leading or trailing hyphen"
  printf '%s' "$why"
}

ROLE_IDENT_AUTHOR=""
ROLE_IDENT_COMMITTER=""
ROLE_PARSED_AUTHOR=no
ROLE_PARSED_COMMITTER=no
for IDENT_ROLE in AUTHOR COMMITTER; do
  IDENT_N="GIT_${IDENT_ROLE}_NAME"; IDENT_E="GIT_${IDENT_ROLE}_EMAIL"
  N_STATE=$(ident_var_state "$IDENT_N"); E_STATE=$(ident_var_state "$IDENT_E")
  echo "$IDENT_N -> $N_STATE, $IDENT_E -> $E_STATE (git var GIT_${IDENT_ROLE}_IDENT reads this pair at highest precedence)"
  if [ "$N_STATE" != set ] || [ "$E_STATE" != set ]; then
    echo "FAIL git ${IDENT_ROLE} variables: expected $IDENT_N and $IDENT_E each set and non-empty, actual $N_STATE and $E_STATE"
    fail=1
  fi
  if [ "$E_STATE" = set ]; then
    EMAIL_WHY=$(email_causes "${!IDENT_E}"); EMAIL_RC=$?
    [ "$EMAIL_RC" -eq 0 ] || EMAIL_WHY=", a check that did not complete (email_causes exit=$EMAIL_RC)"
    if [ -n "$EMAIL_WHY" ]; then
      echo "FAIL git ${IDENT_ROLE} email: expected $IDENT_E to hold one @, a non-empty local part without whitespace, < or >, and a domain of two or more dot-separated labels of 1 to 63 ASCII letters, digits or hyphens with no leading or trailing hyphen, actual [$(sanitize "${!IDENT_E}")] with${EMAIL_WHY#,}"
      fail=1
    else
      echo "$IDENT_E address form -> yes"
    fi
  fi
  IDENT_RAW=$(git -C "$REPO" var "GIT_${IDENT_ROLE}_IDENT" 2>/dev/null); IDENT_RC=$?
  IDENT_PARSED=no
  if [ "$REPO_RC" -ne 0 ]; then
    IDENT_SHOW="repo unreadable (git rev-parse exit=$REPO_RC)"
  elif [ "$IDENT_RC" -ne 0 ]; then
    IDENT_SHOW="unreadable (git var exit=$IDENT_RC)"
  elif [ -z "$IDENT_RAW" ]; then
    IDENT_SHOW="empty (git var exit=0)"
  elif [ "$IDENT_RAW" != "${IDENT_RAW%%$'\n'*}" ]; then
    IDENT_SHOW="multiple lines [$(sanitize "$IDENT_RAW")] (git var exit=0)"
  else
    case "$IDENT_RAW" in
      *"> "*) IDENT_SHOW="$(sanitize "${IDENT_RAW%> *}>")"; IDENT_PARSED=yes ;;
      *) IDENT_SHOW="unparseable [$(sanitize "$IDENT_RAW")] (git var exit=0)" ;;
    esac
  fi
  echo "git -C $REPO var GIT_${IDENT_ROLE}_IDENT -> $IDENT_SHOW"
  if [ "$IDENT_PARSED" != yes ]; then
    echo "FAIL git ${IDENT_ROLE} identity: expected an identity of the form Name <email> from git -C $REPO var GIT_${IDENT_ROLE}_IDENT, actual $IDENT_SHOW"
    fail=1
  elif [ "$N_STATE" = set ] && [ "$E_STATE" = set ]; then
    WANT_IDENT="$(sanitize "${!IDENT_N} <${!IDENT_E}>")"
    if [ "$IDENT_SHOW" != "$WANT_IDENT" ]; then
      echo "FAIL git ${IDENT_ROLE} identity: expected $WANT_IDENT from $IDENT_N and $IDENT_E, actual $IDENT_SHOW"
      fail=1
    else
      echo "compare GIT_${IDENT_ROLE}_IDENT against $IDENT_N and $IDENT_E -> yes, git resolves the pair"
    fi
  fi
  if [ "$IDENT_PARSED" = yes ]; then
    IDENT_MAIL=${IDENT_SHOW##*<}; IDENT_MAIL=${IDENT_MAIL%>}
    if [ "$IDENT_MAIL" = "$HARNESS_MAIL" ]; then
      echo "FAIL git ${IDENT_ROLE} identity: expected an email other than the harness default $HARNESS_MAIL, actual $IDENT_SHOW"
      fail=1
    fi
  fi
  eval "ROLE_IDENT_${IDENT_ROLE}=\$IDENT_SHOW"
  eval "ROLE_PARSED_${IDENT_ROLE}=\$IDENT_PARSED"
done
if [ "$ROLE_PARSED_AUTHOR" != yes ] || [ "$ROLE_PARSED_COMMITTER" != yes ]; then
  echo "compare GIT_AUTHOR_IDENT against GIT_COMMITTER_IDENT -> not run, author parsed $ROLE_PARSED_AUTHOR and committer parsed $ROLE_PARSED_COMMITTER"
elif [ "$ROLE_IDENT_AUTHOR" != "$ROLE_IDENT_COMMITTER" ]; then
  echo "FAIL git identity agreement: expected GIT_AUTHOR_IDENT and GIT_COMMITTER_IDENT to name one identity, actual $ROLE_IDENT_AUTHOR and $ROLE_IDENT_COMMITTER"
  fail=1
else
  echo "compare GIT_AUTHOR_IDENT against GIT_COMMITTER_IDENT -> yes, both $ROLE_IDENT_AUTHOR"
fi
ASSIGNEE_STATE=$(ident_var_state HARNESS_ASSIGNEE)
if [ "$ASSIGNEE_STATE" != set ]; then
  echo "HARNESS_ASSIGNEE -> $ASSIGNEE_STATE"
  echo "FAIL HARNESS_ASSIGNEE: expected a GitHub login set and non-empty, actual $ASSIGNEE_STATE"
  fail=1
else
  ASSIGNEE_SHOW="[$(sanitize "$HARNESS_ASSIGNEE")]"
  echo "HARNESS_ASSIGNEE -> $ASSIGNEE_SHOW"
  ASSIGNEE_WHY=""
  case "$HARNESS_ASSIGNEE" in
    *[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-]*) ASSIGNEE_WHY="$ASSIGNEE_WHY, a character other than a letter, digit or hyphen" ;;
  esac
  case "$HARNESS_ASSIGNEE" in
    -*|*-) ASSIGNEE_WHY="$ASSIGNEE_WHY, a leading or trailing hyphen" ;;
  esac
  case "$HARNESS_ASSIGNEE" in
    *--*) ASSIGNEE_WHY="$ASSIGNEE_WHY, consecutive hyphens" ;;
  esac
  ASSIGNEE_LEN=$(printf '%s' "$HARNESS_ASSIGNEE" | LC_ALL=C wc -c | tr -d ' ')
  if [ "$ASSIGNEE_LEN" -gt 39 ]; then
    ASSIGNEE_WHY="$ASSIGNEE_WHY, $ASSIGNEE_LEN bytes"
  fi
  if [ -n "$ASSIGNEE_WHY" ]; then
    echo "FAIL HARNESS_ASSIGNEE: expected a GitHub login of at most 39 letters, digits and single hyphens with no leading or trailing hyphen, actual $ASSIGNEE_SHOW with${ASSIGNEE_WHY#,}"
    fail=1
  fi
fi
for SIGN_KEY in commit.gpgsign tag.gpgsign; do
  have_sign=$(git -C "$REPO" config --get "$SIGN_KEY" 2>/dev/null); SIGN_RC=$?
  if [ "$REPO_RC" -ne 0 ]; then
    SIGN_SHOW="repo unreadable (git rev-parse exit=$REPO_RC)"
  elif [ "$SIGN_RC" -eq 1 ]; then
    SIGN_SHOW="unset (git exit=1)"
  elif [ "$SIGN_RC" -ne 0 ]; then
    SIGN_SHOW="unreadable (git exit=$SIGN_RC)"
  elif [ -z "$have_sign" ]; then
    SIGN_SHOW="present with empty or absent value (git exit=0)"
  elif [ "$have_sign" != "${have_sign%%$'\n'*}" ]; then
    SIGN_SHOW="multiple lines [$(sanitize "$have_sign")] (git exit=0)"
  else
    SIGN_SHOW="[$(sanitize "$have_sign")]"
  fi
  echo "git -C $REPO config --get $SIGN_KEY -> $SIGN_SHOW"
  if [ "$REPO_RC" -ne 0 ] || [ "$have_sign" != "false" ]; then
    echo "FAIL git $SIGN_KEY: expected [false] from git -C $REPO config --get $SIGN_KEY, actual $SIGN_SHOW"
    fail=1
  fi
done
WANT_HOOKS="$REPO/git-hooks"
WANT_HOOKS_REAL=$(canon_path "$WANT_HOOKS")
HGIT=("${RGIT[@]}")
HP_UNDER=""
T_HIDE=""
if [ "$DELIVERY" = local ]; then
  GHP_OUT=$("${RGIT[@]}" config --global --get-all core.hooksPath 2>/dev/null); GHP_RC=$?
  GHP_OUT=${GHP_OUT//$'\r'/}
  GHP_HIT=""
  if [ "$GHP_RC" -eq 0 ]; then
    while IFS= read -r GHP_LINE; do
      [ -n "$GHP_LINE" ] || continue
      [ "$(canon_path "$GHP_LINE")" != "${WANT_HOOKS_REAL:-unresolved-want}" ] || GHP_HIT=yes
    done <<< "$GHP_OUT"
    GHP_SHOW="[$(sanitize "$GHP_OUT")] (git exit=0)"
  elif [ "$GHP_RC" -eq 1 ]; then
    GHP_SHOW="unset (git exit=1)"
  else
    GHP_SHOW="unreadable (git exit=$GHP_RC)"
  fi
  echo "git config --global --get-all core.hooksPath -> $GHP_SHOW"
  if [ "$GHP_RC" -gt 1 ] || [ -n "$GHP_HIT" ]; then
    echo "FAIL global core.hooksPath: expected no global core.hooksPath naming $WANT_HOOKS under local delivery, actual $GHP_SHOW"
    fail=1
  fi
  TRIPLE_RAW=$(jq -r 'if type == "object" and (.env | type) == "object" then [.env.GIT_CONFIG_COUNT, .env.GIT_CONFIG_KEY_0, .env.GIT_CONFIG_VALUE_0] | map(if . == null then "" else tostring end) | join("\u001f") else "\u001f\u001f" end' "$LIVE_SETTINGS" 2>/dev/null); TRIPLE_RC=$?
  TRIPLE_RAW=${TRIPLE_RAW%$'\r'}
  IFS=$'\x1f' read -r T_COUNT T_KEY T_VALUE <<< "$TRIPLE_RAW"
  T_REAL=$([ -n "$T_VALUE" ] && canon_path "$T_VALUE")
  T_WANT="env.GIT_CONFIG_COUNT [1], env.GIT_CONFIG_KEY_0 [core.hooksPath] and env.GIT_CONFIG_VALUE_0 naming $WANT_HOOKS"
  if [ "$TRIPLE_RC" -ne 0 ] || [ "$T_COUNT" != 1 ] || [ "$T_KEY" != core.hooksPath ] || [ "${T_REAL:-unresolved-value}" != "${WANT_HOOKS_REAL:-unresolved-want}" ]; then
    T_HIDE='the GIT_CONFIG_* triple fails'
    T_MATCH=""
    [ "${T_REAL:-unresolved-value}" != "${WANT_HOOKS_REAL:-unresolved-want}" ] || T_MATCH=$T_VALUE
    if [ "$HAS_EP" = unknown ]; then T_SHOW=$LIVE_SETTINGS_STATE
    elif [ "$TRIPLE_RC" -ne 0 ]; then T_SHOW="not one readable JSON object"
    else T_SHOW="GIT_CONFIG_COUNT $(live_state "$T_COUNT" 1), GIT_CONFIG_KEY_0 $(live_state "$T_KEY" core.hooksPath), GIT_CONFIG_VALUE_0 $(live_state "$T_VALUE" "$T_MATCH")"; fi
    echo "jq .env.GIT_CONFIG_COUNT, .env.GIT_CONFIG_KEY_0, .env.GIT_CONFIG_VALUE_0 $LIVE_SETTINGS -> exit=$TRIPLE_RC, expected $T_WANT, actual $T_SHOW"
    echo "FAIL settings git hooks triple: expected $T_WANT in $LIVE_SETTINGS, actual $T_SHOW (jq exit=$TRIPLE_RC)"
    fail=1
  else
    echo "jq .env.GIT_CONFIG_COUNT, .env.GIT_CONFIG_KEY_0, .env.GIT_CONFIG_VALUE_0 $LIVE_SETTINGS -> exit=$TRIPLE_RC value=[$T_COUNT] [$T_KEY] [$(sanitize "$T_VALUE")] (resolves to $(sanitize "$T_REAL"))"
  fi
  if [ -n "$T_COUNT" ] && [ -n "$T_KEY" ] && [ -n "$T_VALUE" ]; then
    HGIT=(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_COMMON_DIR -u GIT_ALTERNATE_OBJECT_DIRECTORIES "GIT_CONFIG_COUNT=$T_COUNT" "GIT_CONFIG_KEY_0=$T_KEY" "GIT_CONFIG_VALUE_0=$T_VALUE" git)
    HP_UNDER=", under the GIT_CONFIG_* triple of $LIVE_SETTINGS"
  else
    HGIT=(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_COMMON_DIR -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_CONFIG_COUNT -u GIT_CONFIG_KEY_0 -u GIT_CONFIG_VALUE_0 git)
    HP_UNDER=", with no GIT_CONFIG_* triple, $LIVE_SETTINGS carrying none"
  fi
fi
HP_OUT=$("${HGIT[@]}" -C "$REPO" config --get core.hooksPath 2>/dev/null); HP_RC=$?
HP_OK=no
if [ "$REPO_RC" -ne 0 ]; then
  HP_SHOW="repo unreadable (git rev-parse exit=$REPO_RC)"
elif [ "$HP_RC" -eq 1 ]; then
  HP_SHOW="unset (git exit=1)"
elif [ "$HP_RC" -ne 0 ]; then
  HP_SHOW="unreadable (git exit=$HP_RC)"
elif [ -z "$HP_OUT" ]; then
  HP_SHOW="present with empty value (git exit=0)"
else
  HP_REAL=$(canon_path "$HP_OUT")
  HP_SHOW="[$(sanitize "$HP_OUT")] (resolves to $(sanitize "${HP_REAL:-unresolved}"))"
  [ "${HP_REAL:-unresolved-hooks}" != "${WANT_HOOKS_REAL:-unresolved-want}" ] || HP_OK=yes
  { [ "$HP_OK" = yes ] && [ -z "$T_HIDE" ]; } || HP_SHOW="$(live_state "$HP_OK" yes), not shown (git exit=0)"
fi
echo "git -C $REPO config --get core.hooksPath$HP_UNDER -> $HP_SHOW"
if [ "$HP_OK" = yes ]; then
  echo "compare core.hooksPath against $WANT_HOOKS -> yes"
else
  echo "FAIL core.hooksPath: expected the effective value in $REPO to name $WANT_HOOKS (resolves to $(sanitize "${WANT_HOOKS_REAL:-unresolved}")), actual $HP_SHOW"
  fail=1
fi
[ "$HP_OK" = yes ] || T_HIDE=${T_HIDE:-core.hooksPath is not confirmed}
HT_MARK='harness commit-msg: matched line ->'
HT_ROOT=$(mktemp -d 2>/dev/null)
ht_show() { if [ -n "$T_HIDE" ]; then printf 'output not shown while %s' "$T_HIDE"; else sanitize "$(cap "$1")"; fi; }
ht_git() { (cd "$HT_ROOT/repo" && ${TO[@]+"${TO[@]}"} "${HGIT[@]}" -c user.name=verify.sh -c user.email=verify@example.com -c commit.gpgsign=false "$@"); }
ht_case() {
  local label=$1 want=$2 msg=$3 mark=${4:-$HT_MARK} check=${5:-commit-msg hook} err rc shown show ok=no
  if [ -z "${HT_ROOT:-}" ] || [ ! -d "$HT_ROOT/repo" ]; then
    show="not run, ${HT_SETUP:-mktemp -d produced no directory}"
  else
    printf '%s\n' "$msg" > "$HT_ROOT/message"
    err=$(ht_git commit -q --allow-empty -F "$HT_ROOT/message" 2>&1 >/dev/null); rc=$?
    shown=$(grep -a -m1 -F -- "$mark" <<<"$err") \
      || shown=$(grep -a -m1 -F -- 'harness ' <<<"$err") || shown=$err
    show="exit=$rc [$(ht_show "$shown")]"
    if [ "$want" = refused ]; then
      [ "$rc" -eq 0 ] || [[ $err != *"$mark"* ]] || ok=yes
    else
      [ "$rc" -ne 0 ] || ok=yes
    fi
  fi
  echo "git commit through the effective core.hooksPath, $label -> $show"
  if [ "$ok" != yes ]; then
    if [ "$want" = refused ]; then
      echo "FAIL $check, $label: expected a non-zero exit carrying $mark, actual $show"
    else
      echo "FAIL $check, $label: expected exit=0, actual $show"
    fi
    fail=1
  fi
}
HT_SETUP=""
if [ -n "$HT_ROOT" ]; then
  HT_OUT=$("${HGIT[@]}" init -q "$HT_ROOT/repo" 2>&1); HT_RC=$?
  [ -n "$T_HIDE" ] || { [ "$HT_RC" -eq 0 ] && [ "$(ht_git config --get core.hooksPath 2>/dev/null)" = "$HP_OUT" ]; } \
    || T_HIDE='core.hooksPath is not confirmed'
  if [ "$HT_RC" -eq 0 ]; then
    printf 'x\n' > "$HT_ROOT/repo/file" && HT_OUT=$(ht_git add file 2>&1); HT_RC=$?
  fi
  [ "$HT_RC" -eq 0 ] || { HT_SETUP="setup exit=$HT_RC [$(ht_show "$HT_OUT")]"; rm -rf "$HT_ROOT/repo"; }
fi
ht_case "a message carrying a Co-Authored-By: Claude trailer" refused "verify.sh rejected case

Co-Authored-By: Claude <noreply@anthropic.com>"
ht_case "a clean message" committed "verify.sh clean case"
HT_OWN='verify.sh: the repository'"'"'s own pre-commit hook ran'
if [ -d "${HT_ROOT:-}/repo/.git/hooks" ]; then
  printf '#!/bin/sh\necho "%s" >&2\nexit 1\n' "$HT_OWN" > "$HT_ROOT/repo/.git/hooks/pre-commit" \
    && chmod +x "$HT_ROOT/repo/.git/hooks/pre-commit" || HT_SETUP="writing .git/hooks/pre-commit failed"
  [ -z "$HT_SETUP" ] || rm -rf "$HT_ROOT/repo"
fi
ht_case "a repository's own pre-commit hook exiting 1" refused "verify.sh forwarding case" "$HT_OWN" "hook forwarding"
HT_LOCAL='verify.sh: the pre-commit hook in the repository'"'"'s own core.hooksPath ran'
if [ -d "${HT_ROOT:-}/repo/.git/hooks" ]; then
  { mkdir -p "$HT_ROOT/repo/.githooks" \
    && printf '#!/bin/sh\necho "%s" >&2\nexit 1\n' "$HT_LOCAL" > "$HT_ROOT/repo/.githooks/pre-commit" \
    && chmod +x "$HT_ROOT/repo/.githooks/pre-commit" \
    && ht_git config core.hooksPath .githooks; } || HT_SETUP="writing .githooks/pre-commit or setting core.hooksPath .githooks failed"
  [ -z "$HT_SETUP" ] || rm -rf "$HT_ROOT/repo"
fi
ht_case "a repository whose own core.hooksPath names its pre-commit hook exiting 1" refused "verify.sh local hooks path case" "$HT_LOCAL" "hook forwarding"
if [ -n "$HT_ROOT" ]; then
  rm -rf -- "$HT_ROOT"; HT_RC=$?
  echo "rm -rf <temporary repository> -> exit=$HT_RC"
  if [ "$HT_RC" -ne 0 ]; then
    echo "FAIL commit-msg hook cleanup: expected rm -rf of the temporary repository to exit 0, actual exit=$HT_RC"
    fail=1
  fi
fi
echo "manifest.git_user_email -> $(jq -r '.git_user_email // ""' "$MANIFEST" 2>/dev/null)"

echo "fail -> $fail"
exit "$fail"
