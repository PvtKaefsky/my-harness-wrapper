#!/bin/bash
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$SRC/scripts/leftovers.sh"
fails=0

for f in scripts/leftovers.sh scripts/docker-lib.sh config/declared-caches.txt; do
  echo "test -f $SRC/$f -> $([ -f "$SRC/$f" ] && echo yes || echo no)"
  [ -f "$SRC/$f" ] || { echo "fail -> not run"; exit 1; }
done

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin" ST="$WORK/state" REPO="$WORK/repo"
mkdir -p "$BIN" "$ST" "$WORK/plain" "$WORK/nodocker"

cat > "$BIN/docker" <<'EOF'
#!/bin/bash
st=${0%/*}/../state
printf '%s\n' "$*" >> "$st/calls"
[ -f "$st/fail" ] && [ "$*" = "$(cat "$st/fail")" ] && exit 1
del() { awk -F'|' -v k="$2" '$1 != k' "$st/$1" > "$st/$1.n" && mv "$st/$1.n" "$st/$1"; }
case "$1 $2" in
  "info "*) ;;
  "ps -a") cat "$st/containers" ;;
  "volume ls" | "network ls") cat "$st/${1}s" ;;
  "image ls")
    q=0 f=""
    for a; do case $a in -q) q=1 ;; label=*) f=${a#label=} ;; esac; done
    awk -F'|' -v f="$f" -v q="$q" '
      { k = f; v = ""; i = index(f, "="); if (i) { k = substr(f, 1, i - 1); v = substr(f, i + 1) }
        val = k == "harness.task" ? $2 : $3 }
      f != "" && (val == "" || (i && val != v)) { next }
      q { if (!seen[$1]++) print $1; next }
      { print $1 "|" $4 "|" $5 }' "$st/images" ;;
  "rm -f") del containers "$3" ;;
  "image rm")
    if [ "$3" = -f ]; then del images "$4"
    elif grep -qxF "$3" "$st/inuse" 2>/dev/null; then echo "image is in use" >&2; exit 1
    else del images "$3"; fi ;;
  "image inspect")
    awk -F'|' -v k="${@: -1}" '$1 == k { printf "{\"Labels\":{\"harness.session\":\"%s\",\"harness.task\":\"%s\"}}\n", $3, $2; exit }' "$st/images" ;;
  "volume rm") del volumes "$3" ;;
  "network rm") del networks "$3" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$BIN/docker"

cat > "$BIN/gh" <<'EOF'
#!/bin/bash
st=${0%/*}/../state
printf '%s\n' "$*" >> "$st/ghcalls"
[ "$1" = api ] || exit 1
[ -f "$st/ghfail" ] && [[ $2 == *"$(cat "$st/ghfail")"* ]] && exit 1
page=${2##*page=}
case $2 in
  repos/test-owner/test-repo) echo main ;;
  *'pulls?state=closed&base=release/9-x&'*) cat "$st/pr-merged-$page" 2> /dev/null ;;
  *'pulls?state=all&base=main&'*) [ "$page" = 1 ] && cat "$st/pr-default" ;;
  *'pulls?state=open&'*) [ "$page" = 1 ] && cat "$st/pr-open" && { [[ $4 != *.head.ref* ]] || cat "$st/pr-open-heads"; } ;;
esac
exit 0
EOF
chmod +x "$BIN/gh"

without() {
  local out=$1 d f n hit
  shift
  local skip=" $* "
  (IFS=:; for d in $PATH; do
    hit=
    for f in "$@"; do { [ -e "$d/$f" ] || [ -e "$d/$f.exe" ]; } && hit=1; done
    if [ -n "$hit" ]; then
      mkdir -p "$WORK/$out$d" && for f in "$d"/*; do
        n=${f##*/}
        case $skip in *" ${n%.exe} "*) ;; *) ln -s "$f" "$WORK/$out$d/" ;; esac
      done
      d=$WORK/$out$d
    fi
    printf '%s:' "$d"
  done)
}
NO_DOCKER_PATH=$(without nodocker docker)

git init -q "$REPO" && git -C "$REPO" config user.name test && git -C "$REPO" config user.email test@example.invalid &&
  git -C "$REPO" config commit.gpgsign false && git -C "$REPO" commit -q --allow-empty -m init
GW=$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir) GW=${GW%/repo/.git}

state() {
  : > "$ST/calls"
  printf '%s\n' 'c-task|T|S1|app-task' 'c-other|OTHER|S2|app-other' 'c-user|||user-db' 'c-sess||S1|sess-only' > "$ST/containers"
  printf '%s\n' 'v-task|T||v-task' 'v-other|OTHER||v-other' 'v-user|||v-user' > "$ST/volumes"
  printf '%s\n' 'n-task|T||net-task' 'n-other|OTHER||net-other' 'n-user|||bridge' > "$ST/networks"
  printf '%s\n' 'sha256:task|T||2026-12-01 10:00:00 +0000 UTC|app:task' \
    'sha256:other|OTHER||2026-12-01 10:00:00 +0000 UTC|app:other' \
    'sha256:user|||2026-11-01 10:00:00 +0000 UTC|user:old' \
    'sha256:sess||S1|2026-12-01 11:00:00 +0000 UTC|tool:sess' \
    'sha256:cache-old|||2026-11-02 10:00:00 +0000 UTC|deslop-please:old' \
    'sha256:cache-new|T||2026-11-20 10:00:00 +0000 UTC|deslop-please:new' > "$ST/images"
}
wt() {
  local name=$1
  shift
  git -C "$REPO" worktree add -q -b "b-$name" "$WORK/wt $name" &&
    { [ $# -eq 0 ] || bash "$SCRIPT" --mark "$WORK/wt $name" "$@" > /dev/null; }
}
run() {
  (cd "${DIR:-$REPO}" && PATH="${RUNPATH:-$BIN:$PATH}" CLAUDE_CONFIG_DIR="$WORK/cfg" bash "$SCRIPT" "$@") > "$WORK/out" 2> "$WORK/err"
  code=$?
}
removals() { grep -E '^(rm|image rm|volume rm|network rm) ' "$ST/calls" | sort; }
has_line() { grep -qxF "$1" "$WORK/out"; }
listed() { git -C "$REPO" worktree list --porcelain > "$WORK/listing" && grep -q "^worktree .*/wt $1\$" "$WORK/listing"; }
gone() { [ ! -e "$WORK/wt $1/.git" ] && ! listed "$1"; }
kept_all() {
  local f
  for f in "$@"; do
    case $f in
      c-*) grep -q "^$f|" "$ST/containers" ;;
      v-*) grep -q "^$f|" "$ST/volumes" ;;
      n-*) grep -q "^$f|" "$ST/networks" ;;
      sha256:*) grep -q "^$f|" "$ST/images" ;;
      *) [ -e "$WORK/wt $f/.git" ] && listed "$f" ;;
    esac || return 1
  done
}
check() {
  local name=$1 verdict=FAIL
  shift
  if "$@"; then verdict=ok; fi
  [ "$verdict" = ok ] || { fails=$((fails + 1)); sed 's/^/  out: /' "$WORK/out"; sed 's/^/  err: /' "$WORK/err"; }
  echo "check $name -> $verdict"
}
lines() { printf '%s\n' "$@" | sort; }

state
printf 'sha256:new|||2026-12-02 10:00:00 +0000 UTC|tool:new\n' >> "$ST/images"
wt task --task T
wt sess --session S1
wt other --task OTHER
wt plain

run --check --task T
check '--check lists what --task removal would remove and exits 1' eval '[ "$code" -eq 1 ] &&
  [ "$(grep "^leftover -> " "$WORK/out" | sort)" = "$(lines "leftover -> container task=T session=S1 name=app-task" \
    "leftover -> image task=T session= name=app:task" "leftover -> network task=T session= name=net-task" \
    "leftover -> volume task=T session= name=v-task" "leftover -> worktree task=T session= name=$GW/wt task")" ]'
check '--check removes nothing' eval '[ -z "$(removals)" ] && kept_all c-task v-task n-task sha256:task task'

run --task T
check '--task removes only resources labelled with its task' eval '[ "$code" -eq 0 ] &&
  [ "$(removals)" = "$(lines "image rm -f sha256:task" "network rm n-task" "rm -f c-task" "volume rm v-task")" ]'
check '--task prints each item it removed' eval 'has_line "removed -> container task=T session=S1 name=app-task" &&
  has_line "removed -> image task=T session= name=app:task" && has_line "removed -> volume task=T session= name=v-task" &&
  has_line "removed -> network task=T session= name=net-task" && has_line "removed -> worktree task=T session= name=$GW/wt task"'
check "it keeps another task's container, volume, network, image and worktree" kept_all c-other v-other n-other sha256:other other
check 'it keeps unlabelled resources and an unlabelled image' kept_all c-user v-user n-user sha256:user sha256:new plain
check 'it keeps the newest image of a declared cache' kept_all sha256:cache-new sha256:cache-old
check 'it removes a marked worktree' gone task

run --check --task T
check '--check exits 0 once nothing is left' eval '[ "$code" -eq 0 ] && ! grep -q "^leftover -> " "$WORK/out"'

state
sed -i 's#^\([^|]*\)|T|#\1|release/249-x|#' "$ST/images" "$ST/containers" "$ST/volumes" "$ST/networks"
printf '%s\n' 'sha256:new|||2026-12-02 10:00:00 +0000 UTC|tool:new' \
  'sha256:newer|||2026-12-02 12:00:00 +0000 UTC|deslop-please:newer' >> "$ST/images"
mkdir -p "$WORK/cfg/my-harness" && printf 'sha256:user\n' > "$WORK/cfg/my-harness/baseline-$(printf 'release/249-x' | od -An -tx1 | tr -d ' \n').txt"
run --check --task release/249-x
check '--check lists the task images and, with a stale baseline file, no unlabelled image' eval '[ "$(grep "^leftover -> image " "$WORK/out" | sort)" = \
  "$(lines "leftover -> image task=release/249-x session= name=app:task" "leftover -> image task=release/249-x session= name=deslop-please:new")" ]'
run --task release/249-x
check 'it removes the task images and an older cache and, with a stale baseline file, no unlabelled image' eval '[ "$code" -eq 0 ] &&
  [ "$(removals | grep "^image")" = "$(lines "image rm -f sha256:cache-new" "image rm -f sha256:task")" ] && ! grep -q " session= name=tool:new" "$WORK/out"'
check "it keeps unlabelled images, the newest cache and another task's image" \
  kept_all sha256:new sha256:newer sha256:cache-old sha256:other sha256:user

state
printf 'c-pipe|x|S1|S9|odd\n' >> "$ST/containers"
printf 'sha256:both|T|S1|2026-12-01 12:00:00 +0000 UTC|tool:both\n' >> "$ST/images"
run --check --session S1
check '--check --session prints the task label of an image carrying both labels' has_line 'leftover -> image task=T session=S1 name=tool:both'
run --session S1
check '--session removes what carries the session label' eval '[ "$code" -eq 0 ] &&
  [ "$(removals)" = "$(lines "image rm -f sha256:both" "image rm -f sha256:sess" "rm -f c-sess" "rm -f c-task")" ] &&
  has_line "removed -> worktree task= session=S1 name=$GW/wt sess"'
check '--session removes the marked worktree' gone sess
check "a label holding the separator matches nothing" kept_all c-pipe

wt mark
run --mark "$WORK/wt mark" --task T --session S1
check '--mark writes the marker in the git dir and nothing in the working tree' eval '[ "$code" -eq 0 ] &&
  [ "$(tr -d "\r" < "$(git -C "$WORK/wt mark" rev-parse --absolute-git-dir)/harness-leftovers")" = "$(printf "task=T\nsession=S1")" ] &&
  [ -z "$(git -C "$WORK/wt mark" status --porcelain --ignored)" ]'

wt dirty --task D
printf 'x\n' > "$WORK/wt dirty/untracked.txt"
wt stale
rm -rf "$WORK/wt stale"
state
run --task D
check 'a worktree git refuses to remove stays and is printed as left' eval '[ "$code" -eq 1 ] &&
  has_line "left -> worktree task=D session= name=$GW/wt dirty" && [ -f "$WORK/wt dirty/untracked.txt" ] && listed dirty'
check 'removal runs git worktree prune' eval '! listed stale'

state
printf 'image ls -q --no-trunc --filter label=harness.task' > "$ST/fail"
run --task T
check 'a failed image listing skips images and exits 1' eval '[ "$code" -eq 1 ] &&
  has_line "images -> skipped, a listing or $SRC/scripts/../config/declared-caches.txt failed" &&
  [ -z "$(removals | grep "^image")" ]'
printf '%s' 'ps -a --format {{.ID}}|{{.Label "harness.task"}}|{{.Label "harness.session"}}|{{.Names}}' > "$ST/fail"
: > "$ST/calls"
run --task T
check 'a failed container listing removes no container and exits 1' eval '[ "$code" -eq 1 ] &&
  has_line "containers -> skipped, the listing failed" && [ -z "$(removals | grep "^rm ")" ]'
rm "$ST/fail"

git -C "$REPO" -c worktree.useRelativePaths=true worktree add -q -b b-rel "$WORK/wt rel" &&
  bash "$SCRIPT" --mark "$WORK/wt rel" --task R > /dev/null
run --task R
check 'it removes a marked worktree whose gitdir path is relative' gone rel

wt nodock --task T
: > "$ST/calls"
RUNPATH=$NO_DOCKER_PATH run --task T
check 'with no docker it states the skip and still removes the worktree' eval '[ "$code" -eq 0 ] &&
  has_line "docker -> none on PATH, skipped containers, images, volumes and networks" && gone nodock && [ -z "$(removals)" ]'

DIR="$WORK/plain" run --check --task T
check 'outside a git repository it skips worktrees and says so' has_line 'worktrees -> skipped, not in a git repository'

state
for i in $(seq 1 50); do printf 'sha256:u%s|||2026-11-01 10:00:00 +0000 UTC|unrelated:%s\n' "$i" "$i"; done >> "$ST/images"
inspected() { grep '^image inspect ' "$ST/calls" | awk '{ print $NF }' | sort; }
mkdir -p "$WORK/gbin"
printf '#!/bin/bash\necho >> "%s"\nexec "%s" "$@"\n' "$ST/greps" "$(command -v grep)" > "$WORK/gbin/grep"
chmod +x "$WORK/gbin/grep"
greps() { : > "$ST/greps"; RUNPATH="$WORK/gbin:$BIN:$PATH" run "$@"; wc -l < "$ST/greps"; }
n=$(greps --check --session S1)
check "with 50 unrelated images --session inspects only its own image and runs grep $n times, under 20" \
  eval '[ "$(inspected)" = "sha256:sess" ] && [ "$n" -lt 20 ]'
: > "$ST/calls"
n=$(greps --check --task T)
check "with 50 unrelated images --task inspects only its own image and runs grep $n times, under 20" \
  eval '[ "$(inspected)" = "sha256:task" ] && [ "$n" -lt 20 ]'

run --check
check 'neither --task nor --session is a usage error' eval '[ "$code" -eq 2 ]'

L=release/9-x OWNER=test-owner/test-repo bn=0
NO_GH_PATH=$BIN-nogh:$(without nogh gh docker)
mkdir -p "$BIN-nogh" && ln -s "$BIN/docker" "$BIN-nogh/docker"
tsv() { local IFS=$'\t'; printf '%s\n' "$*"; }
bsetup() {
  local b r t
  bn=$((bn + 1)) B=$WORK/b$bn
  r=$B/repo
  git init -q --bare "$B/origin.git" && git -C "$B/origin.git" config core.hooksPath "$B/origin.git/hooks" &&
    git init -q "$r" && git -C "$r" config user.name test && git -C "$r" config user.email test@example.invalid &&
    git -C "$r" config commit.gpgsign false && git -C "$r" commit -q --allow-empty -m init &&
    git -C "$r" remote add origin "https://github.com/$OWNER.git" &&
    git -C "$r" config "url.$B/origin.git.insteadOf" "https://github.com/$OWNER.git" || return 1
  t=$(git -C "$r" rev-parse 'HEAD^{tree}')
  for b in main "$L" release/8-y p-ok p-default p-base p-fork p-closed p-rmoved p-lmoved p-wt p-open; do
    git -C "$r" update-ref "refs/heads/$b" "$(git -C "$r" commit-tree -m "$b" -p HEAD "$t")" || return 1
  done
  git -C "$r" -c push.negotiate=false push -q origin 'refs/heads/*:refs/heads/*' || return 1
  : > "$ST/ghcalls"
  for i in $(seq 1 100); do tsv "filler-$i" 0000000 "$OWNER" ""; done > "$ST/pr-merged-1"
  { for b in main "$L" release/8-y p-ok p-default p-base p-rmoved p-lmoved p-wt p-open; do tsv "$b" "$(git -C "$r" rev-parse "$b")" "$OWNER" 2026-12-20T10:00:00Z; done
    tsv p-fork "$(git -C "$r" rev-parse p-fork)" someone/fork 2026-12-20T10:00:00Z
    tsv p-closed "$(git -C "$r" rev-parse p-closed)" "$OWNER" ""; } > "$ST/pr-merged-2"
  printf '%s\n' "$L" p-default > "$ST/pr-default"
  printf '%s\n' main "$L" p-base > "$ST/pr-open"
  printf '%s\n' p-open > "$ST/pr-open-heads"
  git -C "$r" -c push.negotiate=false push -q origin "$(git -C "$r" commit-tree -m moved -p p-rmoved "$t"):refs/heads/p-rmoved" &&
    git -C "$r" update-ref refs/heads/p-lmoved "$(git -C "$r" commit-tree -m moved -p p-lmoved "$t")" &&
    git -C "$r" worktree add -q "$B/wt" p-wt &&
    git -C "$r" worktree add -q -b w-task "$B/wt task" && bash "$SCRIPT" --mark "$B/wt task" --task "$L" > /dev/null
}
refs() { git -C "$B/$1" for-each-ref --format='%(refname:short)' refs/heads | sort | tr '\n' ' '; }
on() { local w=" $(refs "$1") " b; for b in "${@:2}"; do [[ $w == *" $b "* ]] || return 1; done; }
off() { local w=" $(refs "$1") " b; for b in "${@:2}"; do [[ $w != *" $b "* ]] || return 1; done; }
bline() { has_line "$1 -> $2 task=$L session= name=$3"; }

state
sed -i "s#^\([^|]*\)|T|#\1|$L|#" "$ST/images" "$ST/containers" "$ST/volumes" "$ST/networks"
bsetup
before_l=$(refs repo) before_r=$(refs origin.git)
DIR=$B/repo run --check --task "$L"
check '`--check` deletes nothing' eval '[ "$code" -eq 1 ] && [ "$(refs repo)" = "$before_l" ] && [ "$(refs origin.git)" = "$before_r" ] &&
  [ -z "$(removals)" ] && [ "$(grep -E "^leftover -> (remote-)?branch " "$WORK/out" | sort)" = "$(lines \
    "leftover -> branch task=$L session= name=p-ok" "leftover -> branch task=$L session= name=p-rmoved" \
    "leftover -> remote-branch task=$L session= name=p-lmoved" "leftover -> remote-branch task=$L session= name=p-ok" \
    "leftover -> remote-branch task=$L session= name=p-wt")" ]'
: > "$ST/ghcalls"
DIR=$B/repo run --session S1
check '`--session` deletes no branch' eval '[ "$(refs repo)" = "$before_l" ] && [ "$(refs origin.git)" = "$before_r" ] &&
  [ ! -s "$ST/ghcalls" ] && ! grep -qE "branch " "$WORK/out"'
DIR=$B/repo run --check --session S1
check '`--check --session` lists no branch' eval '! grep -qE "^leftover -> (remote-)?branch " "$WORK/out"'

state
sed -i "s#^\([^|]*\)|T|#\1|$L|#" "$ST/images" "$ST/containers" "$ST/volumes" "$ST/networks"
DIR=$B/repo run --task "$L"
with_part=$(removals)
check 'a part branch merged into the label is deleted remote and local' eval 'off repo p-ok && off origin.git p-ok &&
  bline removed branch p-ok && bline removed remote-branch p-ok'
check 'a combined branch' eval 'on repo main release/8-y "$L" && on origin.git main release/8-y "$L"'
check 'a branch that heads a pull request into the default branch' eval 'on repo p-default && on origin.git p-default'
check 'a branch that is the base of an open pull request' eval 'on repo p-base && on origin.git p-base'
check 'a branch that heads an open pull request into another branch' eval 'on repo p-open && on origin.git p-open &&
  ! grep -q "name=p-open\$" "$WORK/out"'
check 'a fork head' eval 'on repo p-fork && on origin.git p-fork'
check 'a closed pull request that did not merge' eval 'on repo p-closed && on origin.git p-closed'
check 'a remote tip that moved after the merge' eval '[ "$code" -eq 1 ] && on origin.git p-rmoved && bline left remote-branch p-rmoved &&
  off repo p-rmoved && bline removed branch p-rmoved'
check 'a local tip that moved after the merge' eval 'on repo p-lmoved && bline left branch p-lmoved &&
  off origin.git p-lmoved && bline removed remote-branch p-lmoved'
check 'a local branch a worktree has checked out' eval 'on repo p-wt && bline left branch p-wt && off origin.git p-wt'
order=$(sed -nE 's/^(removed|left) -> (worktree|branch|remote-branch) .*/\2/p' "$WORK/out" | uniq | tr '\n' ' ')
state
sed -i "s#^\([^|]*\)|T|#\1|$L|#" "$ST/images" "$ST/containers" "$ST/volumes" "$ST/networks"
rm "$ST"/pr-merged-*
bsetup
rm "$ST"/pr-merged-*
DIR=$B/repo run --task "$L"
check "removal output lists worktrees, then local branches, then remote branches, and the other kinds' results are the same with and without a merged part branch" \
  eval '[ "$order" = "worktree branch remote-branch " ] && [ -n "$with_part" ] && [ "$(removals)" = "$with_part" ] &&
    [ "$(refs repo)" = "$before_l" ]'

bsetup
printf 'pulls?state=open' > "$ST/ghfail"
DIR=$B/repo run --task "$L"
rm "$ST/ghfail"
check 'a failed listing' eval '[ "$code" -eq 1 ] && has_line "branches -> skipped, a listing failed" && on repo p-ok && on origin.git p-ok'

bsetup
printf '#!/bin/sh\nexit 1\n' > "$B/origin.git/hooks/pre-receive" && chmod +x "$B/origin.git/hooks/pre-receive"
DIR=$B/repo run --task "$L"
check 'a refused deletion' eval '[ "$code" -eq 1 ] && bline left remote-branch p-ok && on origin.git p-ok && off repo p-ok'

bsetup
DIR=$B/repo RUNPATH=$NO_GH_PATH run --task "$L"
check 'no `gh` on `PATH`' eval 'has_line "gh -> none on PATH, skipped branches" && on repo p-ok && on origin.git p-ok'

: > "$WORK/out"; : > "$WORK/err"
caches_doc=$(awk '/^## /{on = ($0 == "## Declared caches")} on' "$SRC/docs/scripts.md" 2>/dev/null)
while IFS= read -r cache || [ -n "$cache" ]; do
  cache=${cache%$'\r'}
  [ -n "$cache" ] || continue
  check "docs/scripts.md Declared caches lists $cache" grep -qF "| \`$cache\` |" <<< "$caches_doc"
done < "$SRC/config/declared-caches.txt"

echo "fail -> $fails"
[ "$fails" -eq 0 ]
