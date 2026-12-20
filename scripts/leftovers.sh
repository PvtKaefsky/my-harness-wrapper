#!/bin/bash
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SELF_DIR/docker-lib.sh"
CACHES="$SELF_DIR/../config/declared-caches.txt"

usage() {
  echo "usage: leftovers.sh [--check | --mark <worktree>] [--task <label>] [--session <id>]" >&2
  exit 2
}

TASK="" SESSION="" MODE=remove MARK=""
while [ $# -gt 0 ]; do
  case $1 in
    --task) [ $# -ge 2 ] || usage; TASK=$2; shift ;;
    --session) [ $# -ge 2 ] || usage; SESSION=$2; shift ;;
    --check) MODE=check ;;
    --mark) [ $# -ge 2 ] || usage; MODE=mark MARK=$2; shift ;;
    *) usage ;;
  esac
  shift
done
[ -n "$TASK$SESSION" ] || usage
case "$TASK$SESSION" in *[$'|\n\r']*) usage ;; esac

if [ "$MODE" = mark ]; then
  dir=$(git -C "$MARK" rev-parse --absolute-git-dir) || exit 2
  printf 'task=%s\nsession=%s\n' "$TASK" "$SESSION" > "$dir/harness-leftovers" || exit 2
  echo "marked -> $MARK"
  exit 0
fi

ls_() { dk "$@" | tr -d '\r'; }
mine() { { [ -n "$TASK" ] && [ "$1" = "$TASK" ]; } || { [ -n "$SESSION" ] && [ "$2" = "$SESSION" ]; }; }
one() { [[ $1 != *'|'* ]] && mine "$2" "$3"; }
label() { grep -o "\"${1//./\\.}\":\"[^\"]*\"" <<< "$2" | head -n 1 | sed 's/^"[^"]*":"//; s/"$//; s/|/_/g'; }
partial=0

docker_ok=0
if ! command -v docker >/dev/null 2>&1; then
  echo "docker -> none on PATH, skipped containers, images, volumes and networks"
elif ! dk info >/dev/null 2>&1; then
  echo "docker info -> failed, skipped containers, images, volumes and networks"
else
  docker_ok=1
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

  ours_t="" ours_s="" keep=""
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
  while IFS= read -r cache; do
    [ -n "$cache" ] || continue
    keep+=$(printf '%s\n' "$rows" | awk -F'|' -v n="$cache:" 'index($3, n) == 1 { print $2 "|" $1 }' |
      sort | tail -n 1 | cut -d'|' -f2)$'\n'
  done <<< "${caches:-}"
  [ "$images" = 1 ] && while IFS='|' read -r id name; do
    j=$(ls_ image inspect --format '{{json .Config}}' "$id")
    add image "$(label harness.task "$j")" "$(label harness.session "$j")" "$id" "$name"
  done < <({ for s in K:"$keep" T:"$ours_t" S:"$ours_s" O:"$other"; do sed "s/^/${s%%:*}|/" <<< "${s#*:}"; done
    sed 's/^/R|/' <<< "$rows"; } | awk -F'|' -v ht="${TASK:+1}" '
    $1 != "R" { if ($2 != "") set[$1, $2] = 1; next }
    $2 == "" || seen[$2]++ || (("K", $2) in set) { next }
    ht && !(("T", $2) in set) && (("O", $2) in set) { next }
    (("T", $2) in set) || (("S", $2) in set) { print $2 "|" $4 }')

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
    [ "$MODE" = check ] && gone_paths+="${path%/.git}"$'\n'
  done
fi

left=0
act() {
  local item kind t s id name line
  for item in "${found[@]}"; do
    IFS='|' read -r kind t s id name <<< "$item"
    line="$kind task=$t session=$s name=$name"
    [ -n "$id" ] || { echo "left -> $line"; left=1; continue; }
    if [ "$MODE" = check ]; then
      echo "leftover -> $line"
      left=1
      continue
    fi
    case $kind in
      container) dk rm -f "$id" ;;
      image) dk image rm -f "$id" ;;
      volume) dk volume rm "$id" ;;
      network) dk network rm "$id" ;;
      worktree) git worktree remove "$name" ;;
      branch) git update-ref -d "refs/heads/$name" "$id" ;;
      remote-branch) git push -q --force-with-lease="refs/heads/$name:$id" origin ":refs/heads/$name" ;;
    esac > /dev/null && echo "removed -> $line" || { echo "left -> $line"; left=1; }
  done
}
act
if [ "$MODE" = remove ]; then
  [ -n "$common" ] && git worktree prune
fi

enc() { printf '%s' "$1" | sed 's/%/%25/g; s/&/%26/g; s/#/%23/g; s/+/%2B/g'; }
pages() {
  local p=1 out
  while :; do
    out=$(gh api "$1&per_page=100&page=$p" --jq "$2" | tr -d '\r') || return 1
    [ -n "$out" ] || return 0
    printf '%s\n' "$out"
    [ "$(printf '%s\n' "$out" | wc -l)" -ge 100 ] || return 0
    p=$((p + 1))
  done
}
consider() {
  local kind=$1 list=$2 b tip
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    tip=$(awk -v b="$b" '$1 == b { print $2 }' <<< "$list")
    [ -n "$tip" ] || continue
    if ! grep -qxF -- "$b"$'\t'"$tip" <<< "$heads"; then tip=
    elif [ "$kind" = branch ] && grep -qxF -- "$b" <<< "$checked_out"; then tip=
    fi
    add "$kind" "$TASK" "" "$tip" "$b"
  done <<< "$refs"
}

found=()
repo=$(git config --get remote.origin.url 2>/dev/null |
  sed -nE 's#^(https://([^@/]+@)?github\.com/|git@github\.com:|ssh://git@github\.com/)([^/]+/[^/]+)/?$#\3#p')
repo=${repo%.git}
if [ -z "$TASK" ]; then
  :
elif [ -z "$common" ]; then
  echo "branches -> skipped, not in a git repository"
elif ! command -v gh >/dev/null 2>&1; then
  echo "gh -> none on PATH, skipped branches"
elif [ -z "$repo" ]; then
  echo "branches -> skipped, origin is not a GitHub remote"
elif ! def=$(gh api "repos/$repo" --jq .default_branch | tr -d '\r') || [ -z "$def" ] ||
  ! merged=$(pages "repos/$repo/pulls?state=closed&base=$(enc "$TASK")" \
    '.[] | [.head.ref, .head.sha, (.head.repo.full_name // ""), (.merged_at // "")] | @tsv') ||
  ! into_def=$(pages "repos/$repo/pulls?state=all&base=$(enc "$def")" '.[].head.ref') ||
  ! open_refs=$(pages "repos/$repo/pulls?state=open" '.[] | .base.ref, .head.ref') ||
  ! remote=$(git ls-remote --heads origin | tr -d '\r' | awk '{ sub(/^refs\/heads\//, "", $2); print $2, $1 }') ||
  ! local=$(git for-each-ref --format='%(refname:lstrip=2) %(objectname)' refs/heads) ||
  ! checked_out=$(git worktree list --porcelain | tr -d '\r' | GONE=$(printf '%s\n' "${gone_paths:-}") awk '
    BEGIN { n = split(ENVIRON["GONE"], a, "\n"); for (i = 1; i <= n; i++) g[a[i]] = 1 }
    /^worktree / { p = substr($0, 10) }
    /^branch refs\/heads\// && !(p in g) { print substr($0, 19) }'); then
  partial=1
  echo "branches -> skipped, a listing failed"
else
  heads=$(awk -F'\t' -v r="$repo" 'tolower($3) == tolower(r) && $4 != "" { print $1 "\t" $2 }' <<< "$merged")
  refs=$(cut -f1 <<< "$heads" | sort -u | while IFS= read -r b; do
    case $b in release/*) continue ;; esac
    [ "$b" = "$def" ] && continue
    grep -qxF -- "$b" <<< "$into_def" && continue
    grep -qxF -- "$b" <<< "$open_refs" && continue
    printf '%s\n' "$b"
  done)
  consider branch "$local"
  consider remote-branch "$remote"
fi
act

[ "$MODE" = remove ] && [ "$partial" = 1 ] && left=1
exit "$left"
