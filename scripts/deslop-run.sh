#!/bin/bash
set -uo pipefail

SELF_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$SELF_DIR/docker-lib.sh"
PINS="$SELF_DIR/../config/deslop-please.pins"
DOCKERFILE="$SELF_DIR/../config/deslop-please.Dockerfile"

notrun() {
  echo "$1, deslop pass not run" >&2
  exit 2
}

abspath() { printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd)" "$(basename "$1")"; }

[ $# -ge 1 ] || notrun "usage: deslop-run.sh <tree> [deslop-please arguments]"
[ -d "$1" ] || notrun "tree $1 -> not a directory"
TREE=$(cd "$1" && pwd) || notrun "tree $1 -> not readable"
command -v git >/dev/null 2>&1 || notrun "command -v git -> none"
[ "$(git -C "$TREE" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || notrun "tree $1 -> not a git work tree"
shift

URL="" REV="" IMAGE="" INDEXERS=()
[ -f "$PINS" ] || notrun "test -f $PINS -> no"
while IFS='=' read -r key value || [ -n "${key:-}" ]; do
  value=${value%$'\r'}
  case "$key" in
    url) URL=$value ;;
    rev) REV=$value ;;
    image) IMAGE=$value ;;
    indexer) INDEXERS+=("$value") ;;
  esac
done < "$PINS"
valid=yes
[[ "$URL" =~ ^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || valid=no
[[ "$REV" =~ ^[0-9a-f]{40}$ ]] || valid=no
[[ "$IMAGE" =~ ^[a-z0-9][a-z0-9._/-]*:[A-Za-z0-9._-]+(@sha256:[0-9a-f]{64})?$ ]] || valid=no
[ "${#INDEXERS[@]}" -gt 0 ] || valid=no
for pkg in "${INDEXERS[@]}"; do [[ "$pkg" =~ ^@[a-z0-9._-]+/[a-z0-9._-]+@[0-9]+\.[0-9]+\.[0-9]+$ ]] || valid=no; done
[ "$valid" = yes ] || notrun "pins in $PINS -> malformed"

command -v docker >/dev/null 2>&1 || notrun "command -v docker -> none"
dk info >/dev/null 2>&1 || notrun "docker info -> exit=$?"

SCRATCH=$(mktemp -d) || notrun "mktemp -d -> exit=$?"
NAME="deslop-run-$$-$RANDOM"
TAG="deslop-please:$REV"
cleanup() {
  dk rm -f "$NAME" >/dev/null 2>&1
  rm -rf -- "$SCRATCH"
}
trap cleanup EXIT

MOUNTS=() ARGS=() UPDATE="" FROM_SET="" FROM=""
while [ $# -gt 0 ]; do
  case $1 in
    --env-from)
      [ $# -ge 2 ] || notrun "$1 -> no commit"
      FROM_SET=yes FROM=$2
      shift 2
      continue ;;
    --env-from=*)
      FROM_SET=yes FROM=${1#*=}
      shift
      continue ;;
    --allow | --update-allow)
      [ $# -ge 2 ] || notrun "$1 -> no path"
      flag=$1 path=$2
      shift 2 ;;
    --allow=* | --update-allow=*)
      flag=${1%%=*} path=${1#*=}
      shift ;;
    *)
      ARGS+=("$1")
      shift
      continue ;;
  esac
  if [ "$flag" = --allow ]; then
    [ -f "$path" ] || notrun "--allow $path -> not a file"
    MOUNTS+=(-v "$(hostpath "$(abspath "$path")"):/deslop/allow:ro")
    ARGS+=(--allow /deslop/allow)
  else
    mkdir -p "$SCRATCH/out" && chmod 0777 "$SCRATCH/out" || notrun "mkdir output directory -> failed"
    MOUNTS+=(-v "$(hostpath "$SCRATCH/out"):/deslop/out")
    ARGS+=(--update-allow /deslop/out/allow)
    UPDATE=$path
  fi
done

BASE=""
if [ -n "$FROM_SET" ]; then
  [[ $FROM != -* ]] && BASE=$(git -C "$TREE" rev-parse --verify --quiet "$FROM^{commit}") || notrun "--env-from $FROM -> not a commit"
fi

if ! dkenv docker build -q ${HARNESS_LABELS[@]+"${HARNESS_LABELS[@]}"} -t "$TAG" --build-arg "IMAGE=$IMAGE" --build-arg "URL=$URL" \
  --build-arg "REV=$REV" --build-arg "INDEXERS=${INDEXERS[*]}" - < "$DOCKERFILE" > "$SCRATCH/build.log" 2>&1; then
  tail -n 20 "$SCRATCH/build.log" >&2
  notrun "docker build config/deslop-please.Dockerfile -> failed"
fi

git -C "$TREE" ls-files -s -z > "$SCRATCH/index" || notrun "git ls-files -> failed"
: > "$SCRATCH/files"
: > "$SCRATCH/envs"
EXAMPLES=() SENT_ENVS=() last="" dir=/ linked=no
while IFS= read -r -d '' entry; do
  mode=${entry%% *} path=${entry#*$'\t'}
  [ "$path" != "$last" ] && [ "$mode" != 160000 ] || continue
  last=$path d=${path%/*}
  [ "$d" = "$path" ] && d=""
  if [ "$d" != "$dir" ]; then
    dir=$d linked=no q=$d
    while [ -n "$q" ]; do
      [ -L "$TREE/$q" ] && { linked=yes; break; }
      [ "${q%/*}" = "$q" ] && q="" || q=${q%/*}
    done
  fi
  [ "$linked" = no ] && { [ -e "$TREE/$path" ] || [ -L "$TREE/$path" ]; } || continue
  printf './%s\0' "$path" >> "$SCRATCH/files"
  case ${path##*/} in .env.example) EXAMPLES+=("$path") ;; .env) SENT_ENVS+=("$path") ;; esac
done < "$SCRATCH/index"

sent_env() { local e; for e in ${SENT_ENVS[@]+"${SENT_ENVS[@]}"}; do [ "$e" = "$1" ] && return 0; done; return 1; }
BLOCK=()
for ex in ${EXAMPLES[@]+"${EXAMPLES[@]}"}; do
  env=${ex%.example}
  sent_env "$env" && continue
  if [ -z "$BASE" ]; then
    BLOCK+=("env not built $(printf %q "$ex") -> no --env-from")
    continue
  fi
  m="" oid=""
  read -r m _ oid _ <<< "$(GIT_LITERAL_PATHSPECS=1 git -C "$TREE" ls-tree "$BASE" -- "$ex")"
  case $m in
    100644 | 100755) ;;
    *) BLOCK+=("env not built $(printf %q "$ex") -> $BASE holds no regular file at that path"); continue ;;
  esac
  mkdir -p "$SCRATCH/env/$(dirname -- "$env")" && git -C "$TREE" cat-file blob "$oid" > "$SCRATCH/env/$env" ||
    notrun "git cat-file blob $oid -> failed"
  printf './%s\0' "$env" >> "$SCRATCH/envs"
  BLOCK+=("env built $(printf %q "$env") from $BASE")
  while IFS= read -r l || [ -n "$l" ]; do BLOCK+=("| $l"); done < "$SCRATCH/env/$env"
done
for e in ${SENT_ENVS[@]+"${SENT_ENVS[@]}"}; do BLOCK+=("env tracked $(printf %q "$e")"); done
if [ ${#EXAMPLES[@]} -eq 0 ] && [ ${#SENT_ENVS[@]} -eq 0 ]; then
  echo "deslop-run config -> no .env.example and no tracked .env" >&2
else
  printf '%s\n' "deslop-run config -> begin" ${BLOCK[@]+"${BLOCK[@]}"} "deslop-run config -> end" >&2
fi

stream() {
  tar -C "$TREE" --null --verbatim-files-from --no-recursion -T "$SCRATCH/files" -cf - &&
    { [ ! -s "$SCRATCH/envs" ] || tar -C "$SCRATCH/env" --null --verbatim-files-from --no-recursion -T "$SCRATCH/envs" -cf -; }
}

COPY='mkdir /tmp/src && tar -C /tmp/src -xif - && (cd /tmp/src && find . -path "*[[:cntrl:]]*" -prune -o -name .git -prune \
  -o \( -type d -o -type l \) \( -name node_modules -o -name ".*" ! -name .cargo ! -path . \) -prune -print \
  -o -type d -name target -exec test -f "{}/CACHEDIR.TAG" \; -prune -print \
  -o \( -type f -o -type l \) -path "./*/pyvenv.cfg" -printf "%h\n") > /tmp/skip &&
  tar -C /tmp/src --exclude=.git --exclude=node_modules --anchored --no-wildcards -X /tmp/skip -cf - . | tar -C /work -xf - ||
  { echo "copy of the tree -> failed" >&2; exit 2; }
exec deslop-please "$@"'
stream | dkenv docker run -i --rm --name "$NAME" ${HARNESS_LABELS[@]+"${HARNESS_LABELS[@]}"} --pids-limit 4096 --cap-drop ALL --security-opt no-new-privileges \
  ${MOUNTS[@]+"${MOUNTS[@]}"} "$TAG" bash -o pipefail -c "$COPY" deslop-run ${ARGS[@]+"${ARGS[@]}"}
codes=("${PIPESTATUS[@]}")
code=${codes[1]}
case $code in 0 | 1 | 2) ;; *) notrun "docker run $TAG -> exit=$code" ;; esac
[ "${codes[0]}" -eq 0 ] || notrun "tar of the tracked files -> exit=${codes[0]}"
if [ -n "$UPDATE" ] && { [ -e "$SCRATCH/out/allow" ] || [ -L "$SCRATCH/out/allow" ]; }; then
  [ -f "$SCRATCH/out/allow" ] && [ ! -L "$SCRATCH/out/allow" ] || notrun "written allowlist -> not a regular file"
  cp -- "$SCRATCH/out/allow" "$UPDATE" || notrun "cp allowlist to $UPDATE -> failed"
fi
exit "$code"
