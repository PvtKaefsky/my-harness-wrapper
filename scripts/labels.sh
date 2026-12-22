#!/bin/bash
set -uo pipefail

NEVER='duplicate|invalid|wontfix|question|good first issue|help wanted'
ATTRIB='(^|[^a-z0-9])(ai|a\.i\.|agents?|agentic|claude|anthropic|models?|llms?|gpt|chatgpt|copilot|bots?)([^a-z0-9]|$)'
LABEL_REF="github\.event\.label|github\.event *\[|\.labels|\[ *'labels?' *\]"
IFLINE="^[[:space:]]*if:[[:space:]]*(\\\$\\{\\{[[:space:]]*)?(github\.event\.label\.name *== *'[^']*'|'[^']*' *== *github\.event\.label\.name|contains\( *github\.event\.(pull_request|issue)\.labels\.\*\.name *, *'[^']*' *\))([[:space:]]*\\}\\})?[[:space:]]*\$"
LABELED='(^|[^A-Za-z0-9_])(un)?labeled([^A-Za-z0-9_]|$)'
ON_KEY="^(on|'on'|\"on\")[[:space:]]*:([[:space:]].*)?\$"
ON_MORE='^(-?[[:space:]]|-?$|#)'
YAML_QUOTED="^('([^']|'')*'|\"[^\"\\]*\")(([][:space:]},:].*)?)\$"
YAML_OPENS='(^|[[{,]|:[[:space:]])[[:space:]]*$|^[[:space:]]*(-[[:space:]]+)+$'
YAML_UNSURE='(^|[][:space:][{,:])[*&!][^[:space:]]|<<|(^[[:space:]-]*|[[{,][[:space:]]*)[?]'
YAML_NESTED='^(.+)(\[[^][{}]*\]|\{[^][{}]*\})(.*)$'
QUOTED="'([^']*)'"

nocase() { local rc; shopt -s nocasematch; [[ $1 =~ $2 ]]; rc=$?; shopt -u nocasematch; return "$rc"; }

usage() {
  echo "usage: labels.sh sync [--file FILE] [--repo OWNER/REPO]" >&2
  echo "       labels.sh apply pr <n> [--file FILE] [--repo OWNER/REPO] [--areas] [--add LABEL]... [--remove LABEL]..." >&2
  echo "       labels.sh apply issue <n> [--file FILE] [--repo OWNER/REPO] [--add LABEL]... [--remove LABEL]..." >&2
  exit 2
}

notrun() {
  echo "$1"
  echo "labels -> not run"
  exit 2
}

((BASH_VERSINFO[0] >= 4)) || notrun "bash $BASH_VERSION -> bash 4 or later is needed"
nocase "if: github.event.label.name == 'a'" "$IFLINE" && nocase x.labels "$LABEL_REF" && [[ 'x labeled' =~ $LABELED ]] &&
  [[ "'on': x" =~ $ON_KEY && '- x' =~ $ON_MORE && ! 'jobs:' =~ $ON_MORE && "'a''b' c" =~ $YAML_QUOTED && ${BASH_REMATCH[3]} == ' c' ]] &&
  [[ 'x: *a' =~ $YAML_UNSURE && '{? a' =~ $YAML_UNSURE && 'a: ' =~ $YAML_OPENS && ! 'a ' =~ $YAML_OPENS && ! 'x: a' =~ $YAML_UNSURE && '[a, [b]]' =~ $YAML_NESTED && ! '[a]' =~ $YAML_NESTED ]] && nocase wontfix "^($NEVER)\$" && nocase 'a claude' "$ATTRIB" && [[ "'a'" =~ $QUOTED ]] ||
  notrun "bash regex self-check -> a label pattern does not match its sample"

jqr() { jq "$@" | tr -d '\r'; }

CMD=${1:-}
shift 2>/dev/null
KIND= NUM=
case $CMD in
  sync) ;;
  apply)
    [ $# -ge 2 ] || usage
    KIND=$1 NUM=$2
    shift 2
    case $KIND in pr | issue) ;; *) usage ;; esac
    case $NUM in '' | *[!0-9]* | 0*) usage ;; esac
    ;;
  *) usage ;;
esac

FILE= REPO= AREAS_FROM_PR=
ADD=() DEL=()
while [ $# -gt 0 ]; do
  if [ "$1" = --areas ]; then
    [ "$KIND" = pr ] || usage
    AREAS_FROM_PR=1
    shift
    continue
  fi
  [ $# -ge 2 ] || usage
  case $1 in
    --file) FILE=$2 ;;
    --repo) REPO=$2 ;;
    --add) ADD+=("$2") ;;
    --remove) DEL+=("$2") ;;
    *) usage ;;
  esac
  [ "$CMD" = apply ] || [ "$1" = --file ] || [ "$1" = --repo ] || usage
  shift 2
done

for tool in git jq gh; do
  command -v "$tool" >/dev/null 2>&1 || notrun "command -v $tool -> none"
done
if [ -n "$REPO" ]; then
  [[ $REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ && ${REPO#*/} != . && ${REPO#*/} != .. ]] || usage
  export GH_REPO=$REPO
fi
if [ -z "$FILE" ]; then
  top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r') || notrun "git rev-parse --show-toplevel -> not a git repository"
  FILE=$top/.github/labels.json
fi
jq -e '.families | type == "array" and all(.[]; (.name | type == "string") and .name != "" and (.mode == "single" or .mode == "several"))' "$FILE" >/dev/null 2>&1 ||
  notrun "jq .families $FILE -> missing, not an array, or a family without a name or a single or several mode"
echo "label file -> $FILE"

ERR=$(mktemp) || notrun "mktemp -> failed"
trap 'rm -f -- "$ERR"' EXIT

ghout() { gh "$@" 2>"$ERR"; }
gherr() { head -n 1 "$ERR" | tr -d '\r'; }

API='repos/{owner}/{repo}'

pages() {
  local path=$1 shape=$2 n=1 page count
  PAGES='[]'
  while :; do
    page=$(ghout api "$path?per_page=100&page=$n") || notrun "gh api $path page $n -> exit=$?: $(gherr)"
    count=$(jqr -r 'if type == "array" then length else error end' <<<"$page" 2>/dev/null) &&
      PAGES=$(jqr -c -s ".[0] + (.[1] | map($shape))" <<<"$PAGES$page") || notrun "gh api $path page $n -> not a JSON array of the expected shape"
    [ "$count" -ge 100 ] || return 0
    n=$((n + 1))
  done
}

encode() { jqr -rn --arg n "$1" '$n | @uri'; }

badname() {
  [[ -z $1 || $1 == . || $1 == .. || $1 == -* || $1 == *[,[:cntrl:]]* ]] && echo "name is empty, a dot segment, starts with a dash or holds a comma or control character"
}

refusal() {
  local r
  r=$(badname "$1")
  if [ -n "$r" ]; then
    echo "$r"
  elif nocase "$1" "^($NEVER)\$"; then
    echo "on the never-apply list"
  elif nocase "$1"$'\n'"$2" "$ATTRIB"; then
    echo "name or description refers to AI, an agent, Claude or a model"
  fi
}

lookup() {
  jq -c --arg n "$1" 'first(.families[] as $f |
    ((($f.labels // [])[] | select(.name == $n)),
     ($f.pattern // empty | (.name | split("<n>")) as [$a, $b] |
      select(($n | startswith($a)) and ($n | endswith($b // "")) and ($n | length) > ($a + ($b // "") | length)) |
      ($n | .[($a | length):(length - ($b // "" | length))]) as $k | select($k | test("^[1-9][0-9]*$")) |
      .name = $n | .description = (.description | gsub("<n>"; $k)))
    ) + {family: $f.name, mode: $f.mode}) // empty' "$FILE" | tr -d '\r'
}

field() { jqr -r --arg k "$2" '.[$k] // ""' <<<"$1"; }

has_label() { jq -e --arg n "$2" 'any(.[]; (.name | ascii_downcase) == ($n | ascii_downcase))' <<<"$1" >/dev/null 2>&1; }

save() {
  local info=$1 method=$2 color name path=$API/labels args=()
  color=$(field "$info" color) name=$(field "$info" name)
  [[ $color =~ ^[0-9a-fA-F]{6}$ ]] || { echo "colour is not six hex digits"; return 1; }
  if [ "$method" = PATCH ]; then path+=/$(encode "$name"); else args=(-f "name=$name"); fi
  ghout api -X "$method" "$path" "${args[@]}" -f "color=$color" -f "description=$(field "$info" description)" >/dev/null ||
    { echo "exit=$?: $(gherr)"; return 1; }
}

fails=0
refuse() {
  echo "label $1 -> refused: $2"
  fails=$((fails + 1))
}

on_events() {
  local line out c q kind= flat= indent= ind body entry opened= closed= first=1
  local LC_ALL=C
  EVENTS=$'\n' NAMES_LABELED=0
  [ ${#1} -le 16384 ] && [[ $1 != *$'\xc2\x85'* && $1 != *$'\xe2\x80\xa8'* && $1 != *$'\xe2\x80\xa9'* ]] || return 1
  while IFS= read -r line; do
    out=
    while [[ $line =~ ^([^\'\"#]*)(.*)$ ]]; do
      out+=${BASH_REMATCH[1]} line=${BASH_REMATCH[2]} c=${BASH_REMATCH[2]:0:1}
      [ -n "$c" ] || break
      if [[ $c == '#' && $out =~ (^|[[:space:]])$ ]]; then
        break
      elif [[ $c == '#' || ! $out =~ $YAML_OPENS ]]; then
        [[ $c == '#' || $out != *: ]] || return 1
        out+=$c line=${line:1}
      else
        [[ $out == *[![:space:]-]* || ${#opened} -eq ${#closed} || $flat == *[\[{,:] ]] || return 1
        [[ $line =~ $YAML_QUOTED ]] || return 1
        q=${BASH_REMATCH[1]} line=${BASH_REMATCH[3]}
        [[ $q != *'#'* ]] || return 1
        q=${q:1:-1}
        [[ $q =~ ^[A-Za-z0-9_-]+$ ]] || q=text
        out+=$q
      fi
    done
    [[ ! $out =~ $YAML_UNSURE ]] || return 1
    out=${out,,}
    [[ ! $out =~ $LABELED ]] || NAMES_LABELED=1
    if [[ $out =~ ^([[:space:]]*)(.*[^[:space:]]) ]]; then
      ind=${#BASH_REMATCH[1]} body=${BASH_REMATCH[2]}
      flat+=${flat:+ }$body
      opened=${flat//[^[\{]/} closed=${flat//[^\]\}]/}
      [ ${#opened} -ge ${#closed} ] || return 1
      [ -n "$kind" ] || { [[ $body == [\[{]* ]] && kind=flow || kind=block; }
      if [ "$kind" = block ]; then
        if [ -z "$first" ]; then
          indent=${indent:-$ind}
          [ "$ind" -ge "$indent" ] && [ "$body" != - ] || return 1
        fi
        if [ -n "$first" ] || [ "$ind" -eq "$indent" ]; then
          [[ ! $body =~ ^-[[:space:]]+[[{] ]] || return 1
          [[ $body =~ ^(-[[:space:]]+)?([^:]*[^:[:space:]]) ]] && EVENTS+=${BASH_REMATCH[2]}$'\n'
        fi
      fi
    fi
    first=
  done <<<"$1"
  [ ${#opened} -eq ${#closed} ] || return 1
  if [ "$kind" = flow ]; then
    while [[ $flat =~ $YAML_NESTED ]]; do
      [[ $flat == \{* ]] || return 1
      flat=${BASH_REMATCH[1]}${BASH_REMATCH[3]}
    done
    [[ $flat == *[]\}] ]] || return 1
    while IFS= read -r -d , entry; do
      [[ $entry =~ ^[[:space:]]*([^:]*[^:[:space:]]) ]] && EVENTS+=${BASH_REMATCH[1]}$'\n'
    done <<<"${flat:1:-1},"
  fi
  [ "$EVENTS" != $'\n' ]
}

TRIG_ALL=0 TRIG_NAMES= LABEL_EVENT=0
triggered_labels() {
  local ref=$1 list paths path text line trig test event keys inside block
  ghout api "$API/commits/$ref" >/dev/null || { echo "commit $ref -> not found: $(gherr)"; return 1; }
  if ! list=$(ghout api "$API/contents/.github/workflows?ref=$ref"); then
    [[ $(<"$ERR") == *'HTTP 404'* ]] && { echo "workflows at $ref -> none"; return 0; }
    echo "workflows at $ref -> gh api failed: $(gherr)"
    return 1
  fi
  jq -e 'type == "array"' <<<"$list" >/dev/null 2>&1 || { echo "workflows at $ref -> listing is not a JSON array"; return 1; }
  paths=$(jqr -r '.[] | select(.type == "file") | .path' <<<"$list") || { echo "workflows at $ref -> listing could not be read"; return 1; }
  while IFS= read -r path; do
    [[ ${path,,} == *.yml || ${path,,} == *.yaml ]] || continue
    [[ $path =~ ^\.github/workflows/[A-Za-z0-9._-]+$ ]] || { echo "workflow $path at $ref -> unexpected path"; return 1; }
    text=$(ghout api -H 'Accept: application/vnd.github.raw' "$API/contents/$path?ref=$ref") ||
      { echo "workflow $path at $ref -> not readable"; return 1; }
    text=${text#$'\xef\xbb\xbf'}
    trig=0 test=0 event=0 keys=0 inside=0 block=
    while IFS= read -r line; do
      [[ $line == [\{\?\!\&\<\*]* || $line == ---[[:space:]]*[![:space:]]* || $line == \"*\\* ]] && keys=2
      if [[ $line =~ $ON_KEY ]]; then
        keys=$((keys + 1)) inside=1 block+=${BASH_REMATCH[2]}$'\n'
      elif [ "$inside" = 1 ]; then
        if [[ $line =~ $ON_MORE ]]; then block+=$line$'\n'; else inside=0; fi
      fi
      nocase "$line" "$LABEL_REF" || continue
      test=1
      if nocase "$line" "$IFLINE" && [[ $line =~ $QUOTED ]]; then TRIG_NAMES+=${BASH_REMATCH[1]}$'\n'; else TRIG_ALL=1; fi
    done <<<"${text//$'\r'/$'\n'}"
    if [ "$keys" = 1 ] && on_events "$block"; then
      [ "$NAMES_LABELED" = 0 ] || trig=1
      [ "$KIND" = issue ] && [[ $EVENTS == *$'\n'issues$'\n'* ]] && trig=1
      [[ $EVENTS == *$'\n'label$'\n'* ]] && event=1
    else
      echo "workflow $path at $ref -> no on: block that can be read with certainty, counted as triggering"
      trig=1 event=1
    fi
    [ "$trig" = 0 ] || TRIG_ALL=1
    [ "$event" = 0 ] || [ "$ref" != "$DEFAULT" ] || LABEL_EVENT=1
    echo "workflow $path at $ref -> label trigger=$trig, label test=$test, label event=$event"
  done <<<"$paths"
}

triggered() {
  [ "$TRIG_ALL" = 1 ] || [[ $'\n'${TRIG_NAMES,,} == *$'\n'"${1,,}"$'\n'* ]] || [[ $'\n'${TRIG_NAMES^^} == *$'\n'"${1^^}"$'\n'* ]]
}

ok_ref() { [[ $1 =~ ^[A-Za-z0-9._/-]+$ && $1 != *..* ]]; }

SCAN_OK=0 HOLD= HEAD_SHA= BASE_REF=
scan() {
  DEFAULT=$(ghout api "$API" | jqr -r '.default_branch // ""' 2>/dev/null)
  if ok_ref "$DEFAULT" && { [ "$KIND" != pr ] || { [[ $HEAD_SHA =~ ^[0-9a-f]{40}$ ]] && ok_ref "$BASE_REF"; }; }; then
    triggered_labels "$DEFAULT" &&
      { [ "$KIND" != pr ] || { triggered_labels "$HEAD_SHA" && { [ "$BASE_REF" = "$DEFAULT" ] || triggered_labels "$BASE_REF"; }; }; } &&
      SCAN_OK=1
  else
    echo "workflow refs -> default branch [$DEFAULT], head [$HEAD_SHA], base [$BASE_REF]: not usable"
  fi
  echo "workflow scan -> $([ "$SCAN_OK" = 1 ] && echo complete || echo incomplete)"
  [ "$LABEL_EVENT" = 0 ] || HOLD="a workflow on the default branch runs on the label event"
  [ "$SCAN_OK" = 1 ] || HOLD="workflow scan incomplete"
}

pages "$API/labels" '{name, color, description}'
existing=$PAGES

if [ "$CMD" = sync ]; then
  scan
  while IFS= read -r info; do
    name=$(field "$info" name)
    reason=$(refusal "$name" "$(field "$info" description)")
    if [ -n "$reason" ]; then refuse "$name" "$reason"; continue; fi
    state=$(jqr -r --argjson l "$info" 'map(select((.name | ascii_downcase) == ($l.name | ascii_downcase))) | first |
      if . == null then "missing" elif (.color // "" | tostring | ascii_downcase) == ($l.color // "" | tostring | ascii_downcase) and (.description // "") == ($l.description // "") then "unchanged" else "differs" end' <<<"$existing")
    if [ "$state" != unchanged ] && [ -n "$HOLD" ]; then refuse "$name" "$HOLD"; continue; fi
    case $state in
      unchanged) echo "label $name -> unchanged" ;;
      missing) if err=$(save "$info" POST); then echo "label $name -> created"; else echo "label $name -> not created: $err"; fails=$((fails + 1)); fi ;;
      differs) if err=$(save "$info" PATCH); then echo "label $name -> updated"; else echo "label $name -> not updated: $err"; fails=$((fails + 1)); fi ;;
    esac
  done < <(jqr -c '.families[] | .labels[]?' "$FILE")
  echo "labels sync -> refused or failed=$fails"
  [ "$fails" -eq 0 ]
  exit
fi

path=$API/issues/$NUM
[ "$KIND" = pr ] && path=$API/pulls/$NUM
item=$(ghout api "$path") || notrun "gh api $path -> exit=$?: $(gherr)"
jq -e '.labels | type == "array"' <<<"$item" >/dev/null 2>&1 || notrun "gh api $path -> no labels array"
HEAD_SHA=$(jqr -r '.head.sha // ""' <<<"$item")
BASE_REF=$(jqr -r '.base.ref // ""' <<<"$item")
mapfile -t CURRENT < <(jqr -r '.labels[].name' <<<"$item")
declare -A ON=()
for l in "${CURRENT[@]}"; do ON[$l]=1; done

if [ -n "$AREAS_FROM_PR" ]; then
  pages "$path/files" .filename
  fams=$(jqr -c .families "$FILE") &&
    areas=$(jqr -r -s '.[0] as $c | [.[1][] | .paths // {} | to_entries[] | . as $e |
    select(any($c[]; startswith($e.key))) | $e.value] | unique[]' <<<"$PAGES$fams") || notrun "jq .families $FILE -> area labels not read"
  mapfile -t AREAS < <(printf %s "$areas")
  echo "area labels from the files of pull request $NUM -> ${AREAS[*]:-none}"
  ADD+=("${AREAS[@]}")
  afam=$(jqr -r 'first(.[] | select(.paths) | .name) // ""' <<<"$fams")
  if [ -n "$afam" ]; then
    for l in "${CURRENT[@]}"; do
      [ "$(field "$(lookup "$l")" family)" = "$afam" ] && [[ " ${AREAS[*]} " != *" $l "* ]] && DEL+=("$l")
    done
  fi
fi

scan

blocked() {
  badname "$1" && return
  [ "$SCAN_OK" = 1 ] || { echo "workflow scan incomplete"; return; }
  triggered "$1" && echo "a workflow triggers on or tests this label"
}

TO_ADD=() TO_DEL=()
declare -A TAKEN=()
for l in "${ADD[@]}"; do
  info=$(lookup "$l")
  [ -n "$info" ] || { refuse "$l" "not listed in $FILE"; continue; }
  reason=$(refusal "$l" "$(field "$info" description)")
  reason=${reason:-$(blocked "$l")}
  [ -z "$reason" ] || { refuse "$l" "$reason"; continue; }
  fam=$(field "$info" family) sibs=() single=
  if [ "$(field "$info" mode)" = single ]; then
    single=1
    [ -z "${TAKEN[$fam]:-}" ] || { refuse "$l" "family $fam already takes ${TAKEN[$fam]} in this call"; continue; }
    for c in "${CURRENT[@]}"; do
      [ "$c" != "$l" ] && [ "$(field "$(lookup "$c")" family)" = "$fam" ] && sibs+=("$c")
    done
    for c in "${sibs[@]}"; do reason=${reason:-$(blocked "$c")}; done
    [ -z "$reason" ] || { refuse "$l" "removing another $fam label: $reason"; continue; }
  fi
  if [ -z "${ON[$l]:-}" ] && ! has_label "$existing" "$l"; then
    [ -z "$HOLD" ] || { refuse "$l" "missing from the repository and not created: $HOLD"; continue; }
    err=$(save "$info" POST) || { refuse "$l" "missing from the repository and not created: $err"; continue; }
    echo "label $l -> created"
  fi
  [ -z "$single" ] || TAKEN[$fam]=$l
  TO_DEL+=("${sibs[@]}")
  if [ -n "${ON[$l]:-}" ]; then echo "label $l -> already present"; else TO_ADD+=("$l"); fi
done
for l in "${DEL[@]}"; do
  reason=$(badname "$l")
  [ -z "$reason" ] || { refuse "$l" "$reason"; continue; }
  [ -n "${ON[$l]:-}" ] || { echo "label $l -> not present"; continue; }
  reason=$(blocked "$l")
  [ -z "$reason" ] || { refuse "$l" "$reason"; continue; }
  TO_DEL+=("$l")
done

mapfile -t TO_DEL < <(printf '%s\n' "${TO_DEL[@]}" | awk 'NF && !seen[$0]++')
args=() err=
for l in "${TO_ADD[@]}"; do args+=(-f "labels[]=$l"); done
if [ ${#args[@]} -gt 0 ]; then
  ghout api -X POST "$API/issues/$NUM/labels" "${args[@]}" >/dev/null || err="exit=$?: $(gherr)"
  for l in "${TO_ADD[@]}"; do
    if [ -z "$err" ]; then echo "label $l -> added"; else echo "label $l -> not added: $err"; fails=$((fails + 1)); fi
  done
fi
for l in "${TO_DEL[@]}"; do
  if [ -n "$err" ]; then
    echo "label $l -> not removed: the addition failed"
  elif ghout api -X DELETE "$API/issues/$NUM/labels/$(encode "$l")" >/dev/null; then
    echo "label $l -> removed"
    continue
  else
    echo "label $l -> not removed: exit=$?: $(gherr)"
  fi
  fails=$((fails + 1))
done
echo "labels apply -> refused or failed=$fails"
[ "$fails" -eq 0 ]
