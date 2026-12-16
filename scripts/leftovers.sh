#!/bin/bash
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SELF_DIR/docker-lib.sh"
CACHES="$SELF_DIR/../config/declared-caches.txt"

usage() {
  echo "usage: leftovers.sh [--check | --baseline | --mark <worktree>] [--task <label>] [--session <id>]" >&2
  exit 2
}

TASK="" SESSION="" MODE=remove MARK=""
while [ $# -gt 0 ]; do
  case $1 in
    --task) [ $# -ge 2 ] || usage; TASK=$2; shift ;;
    --session) [ $# -ge 2 ] || usage; SESSION=$2; shift ;;
    --check) MODE=check ;;
    --baseline) MODE=baseline ;;
    --mark) [ $# -ge 2 ] || usage; MODE=mark MARK=$2; shift ;;
    *) usage ;;
  esac
  shift
done
[ -n "$TASK$SESSION" ] || usage
[ "$MODE" != baseline ] || [ -n "$TASK" ] || usage
case "$TASK$SESSION" in *[$'|\n\r']*) usage ;; esac

BASEFILE="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/baseline-$(printf '%s' "$TASK" | od -An -tx1 | tr -d ' \n').txt"

if [ "$MODE" = mark ]; then
  dir=$(git -C "$MARK" rev-parse --absolute-git-dir) || exit 2
  printf 'task=%s\nsession=%s\n' "$TASK" "$SESSION" > "$dir/harness-leftovers" || exit 2
  echo "marked -> $MARK"
  exit 0
fi

ls_() { dk "$@" | tr -d '\r'; }
mine() { { [ -n "$TASK" ] && [ "$1" = "$TASK" ]; } || { [ -n "$SESSION" ] && [ "$2" = "$SESSION" ]; }; }
one() { [[ $1 != *'|'* ]] && mine "$2" "$3"; }
has() { [ -n "$2" ] && grep -qxF "$1" <<< "$2"; }
label() { grep -o "\"${1//./\\.}\":\"[^\"]*\"" <<< "$2" | head -n 1 | sed 's/^"[^"]*":"//; s/"$//; s/|/_/g'; }
partial=0 forced=""

docker_ok=0
if ! command -v docker >/dev/null 2>&1; then
  echo "docker -> none on PATH, skipped containers, images, volumes and networks"
elif ! dk info >/dev/null 2>&1; then
  echo "docker info -> failed, skipped containers, images, volumes and networks"
else
  docker_ok=1
fi

if [ "$MODE" = baseline ]; then
  [ "$docker_ok" = 1 ] || exit 0
  ids=$(ls_ image ls -q --no-trunc | sort -u) && mkdir -p "${BASEFILE%/*}" &&
    printf '%s\n' "$ids" > "$BASEFILE.new" && mv -f "$BASEFILE.new" "$BASEFILE" || { rm -f "$BASEFILE.new"; exit 2; }
  echo "baseline -> $BASEFILE"
  exit 0
fi

found=()
add() { found+=("$1|$2|$3|$4|$5"); }

if [ "$docker_ok" = 1 ]; then
  L='{{.Label "harness.task"}}|{{.Label "harness.session"}}'
  labelled() {
    local kind=$1 out id t s name
    shift
    out=$(ls_ "$@") || { partial=1; echo "${kind}s -> skipped, the listing failed"; return; }
    while IFS='|' read -r id t s name; do one "$name" "$t" "$s" && add "$kind" "$t" "$s" "$id" "$name"; done <<< "$out"
  }
  labelled container ps -a --format "{{.ID}}|$L|{{.Names}}"

  ours_t="" ours_s="" keep="" base="" has_base=0
  other=""
  if rows=$(ls_ image ls --no-trunc --format '{{.ID}}|{{.CreatedAt}}|{{.Repository}}:{{.Tag}}') &&
    { [ -z "$TASK" ] || other=$(ls_ image ls -q --no-trunc --filter label=harness.task); } &&
    { [ -z "$TASK" ] || ours_t=$(ls_ image ls -q --no-trunc --filter "label=harness.task=$TASK"); } &&
    { [ -z "$SESSION" ] || ours_s=$(ls_ image ls -q --no-trunc --filter "label=harness.session=$SESSION"); } &&
    caches=$(tr -d '\r' < "$CACHES"); then
    images=1
  else
    images=0 partial=1
    echo "images -> skipped, a listing or $CACHES failed"
  fi
  [ -n "$TASK" ] && [ -f "$BASEFILE" ] && { base=$(tr -d '\r' < "$BASEFILE"); has_base=1; }
  while IFS= read -r cache; do
    [ -n "$cache" ] || continue
    keep+=$(printf '%s\n' "$rows" | awk -F'|' -v n="$cache:" 'index($3, n) == 1 { print $2 "|" $1 }' |
      sort | tail -n 1 | cut -d'|' -f2)$'\n'
  done <<< "${caches:-}"
  [ "$images" = 1 ] && while IFS='|' read -r id name own; do
    [ "$own" = 1 ] && forced+="$id"$'\n'
    j=$(ls_ image inspect --format '{{json .Config}}' "$id")
    add image "$(label harness.task "$j")" "$(label harness.session "$j")" "$id" "$name"
  done < <({ for s in K:"$keep" T:"$ours_t" S:"$ours_s" O:"$other" B:"$base"; do sed "s/^/${s%%:*}|/" <<< "${s#*:}"; done
    sed 's/^/R|/' <<< "$rows"; } | awk -F'|' -v hb="$has_base" -v ht="${TASK:+1}" '
    $1 != "R" { if ($2 != "") set[$1, $2] = 1; next }
    $2 == "" || seen[$2]++ || (("K", $2) in set) { next }
    ht && !(("T", $2) in set) && (("O", $2) in set) { next }
    (("T", $2) in set) || (("S", $2) in set) { print $2 "|" $4 "|1"; next }
    hb == 1 && !(("B", $2) in set) { print $2 "|" $4 "|0" }')

  labelled volume volume ls --format "{{.Name}}|$L|{{.Name}}"
  labelled network network ls --format "{{.ID}}|$L|{{.Name}}"
fi

common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
if [ -z "$common" ]; then
  echo "worktrees -> skipped, not in a git repository"
else
  for admin in "$common"/worktrees/*/; do
    [ -f "${admin}harness-leftovers" ] || continue
    t=$(tr -d '\r' < "${admin}harness-leftovers" | sed -n 's/^task=//p')
    s=$(tr -d '\r' < "${admin}harness-leftovers" | sed -n 's/^session=//p')
    mine "$t" "$s" || continue
    path=$(tr -d '\r' < "${admin}gitdir")
    case $path in /* | [A-Za-z]:/*) ;; *) path=$(realpath -m "$admin$path") ;; esac
    add worktree "$t" "$s" - "${path%/.git}"
  done
fi

left=0
for item in "${found[@]}"; do
  IFS='|' read -r kind t s id name <<< "$item"
  line="$kind task=$t session=$s name=$name"
  if [ "$MODE" = check ]; then
    echo "leftover -> $line"
    left=1
    continue
  fi
  case $kind in
    container) dk rm -f "$id" ;;
    image) if has "$id" "$forced"; then dk image rm -f "$id"; else dk image rm "$id"; fi ;;
    volume) dk volume rm "$id" ;;
    network) dk network rm "$id" ;;
    worktree) git worktree remove "$name" ;;
  esac > /dev/null && echo "removed -> $line" || { echo "left -> $line"; left=1; }
done

if [ "$MODE" = remove ]; then
  [ -n "$common" ] && git worktree prune
  [ "$partial" = 0 ] || left=1
  [ -n "$TASK" ] && [ "$docker_ok" = 1 ] && [ "$left" = 0 ] && rm -f "$BASEFILE"
fi
exit "$left"
