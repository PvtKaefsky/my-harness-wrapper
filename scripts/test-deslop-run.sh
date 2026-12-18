#!/bin/bash
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fails=0
unset HARNESS_TASK CLAUDE_CODE_SESSION_ID

for f in scripts/deslop-run.sh scripts/docker-lib.sh config/deslop-please.pins config/deslop-please.Dockerfile; do
  echo "test -f $SRC/$f -> $([ -f "$SRC/$f" ] && echo yes || echo no)"
  [ -f "$SRC/$f" ] || { echo "fail -> not run"; exit 1; }
done

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin"
mkdir -p "$BIN" "$WORK/tmp" "$WORK/tree/src" "$WORK/host" "$WORK/harness/scripts" "$WORK/harness/config" "$WORK/nodocker"
cp "$SRC/scripts/deslop-run.sh" "$SRC/scripts/docker-lib.sh" "$WORK/harness/scripts/"
cp "$SRC/config/deslop-please.pins" "$SRC/config/deslop-please.Dockerfile" "$WORK/harness/config/"
RUNNER="$WORK/harness/scripts/deslop-run.sh"
REV=$(sed -n -E 's/^rev=([0-9a-f]+).*/\1/p' "$SRC/config/deslop-please.pins")
printf 'secret\n' > "$WORK/host/secret"

repo() {
  git init -q "$1" && git -C "$1" config user.name test && git -C "$1" config user.email test@example.invalid &&
    git -C "$1" config core.autocrlf false && git -C "$1" config commit.gpgsign false
}
commit() { git -C "$1" add -A -f && git -C "$1" commit -q -m "$2" && git -C "$1" rev-parse HEAD; }
repo "$WORK/tree"
printf 'x = 1\n' | tee "$WORK/tree/gone.py" > "$WORK/tree/src/m.py"
commit "$WORK/tree" tree > /dev/null
rm "$WORK/tree/gone.py"
printf 'note\n' > "$WORK/tree/notes.txt"
printf 'KEY=untracked\n' > "$WORK/tree/.env"
mkdir -p "$WORK/plain" "$WORK/tree/sub"
printf 'x\n' > "$WORK/tree/sub/inner"
git -C "$WORK/tree" update-index --add --cacheinfo "160000,$(git -C "$WORK/tree" rev-parse HEAD),sub"

repo "$WORK/envtree"
mkdir -p "$WORK/envtree/svc/api" "$WORK/envtree/cfg" "$WORK/envtree/new"
printf 'A=1\nB=two\n' > "$WORK/envtree/.env.example"
printf 'PORT=8080\n' > "$WORK/envtree/svc/api/.env.example"
printf 'TOKEN=\n' > "$WORK/envtree/cfg/.env.example"
printf 'TOKEN=base\n' > "$WORK/envtree/cfg/.env"
BASE=$(commit "$WORK/envtree" base)
printf 'A=1\nB=three\nC=4\n' > "$WORK/envtree/.env.example"
printf 'NEW=1\n' > "$WORK/envtree/new/.env.example"
printf 'TOKEN=head\n' > "$WORK/envtree/cfg/.env"
commit "$WORK/envtree" head > /dev/null

cat > "$BIN/docker" <<'EOF'
#!/bin/bash
here=${0%/*}
mode=$(cat "$here/mode" 2>/dev/null)
printf '%s\n' "$@" > "$here/args-$1"
env > "$here/env-$1"
case $1 in
  info) [ "$mode" = infofail ] && exit 1; echo 0.0.0-fake ;;
  build)
    if [ "$mode" = hang ]; then
      : > "$here/started"
      for _ in $(seq 100); do [ -f "$here/release" ] && break; sleep 0.1; done
      exit 1
    fi
    [ "$mode" = buildfail ] && { echo "build step failed" >&2; exit 1; }; echo sha256:fake ;;
  rm) ;;
  run)
    cat > "$here/stream.tar"
    prev=""
    for a in "$@"; do
      if [ "$prev" = -v ] && [ "${a%:/deslop/out}" != "$a" ]; then
        out=${a%:/deslop/out}
        if [ "$mode" = symlink ]; then
          MSYS=winsymlinks:nativestrict ln -s "$(cat "$here/secret-path")" "$out/allow"
        else
          printf 'new\n' > "$out/allow"
        fi
      fi
      prev=$a
    done
    if [ "$mode" = copy ]; then
      prev=""
      for a in "$@"; do
        [ "$prev" = -c ] && script=$a
        prev=$a
      done
      script=${script//\/tmp\/skip/$'\001'} script=${script//\/work/$'\002'} script=${script//\/tmp\/src/$'\003'}
      script=${script//$'\001'/$here/skip} script=${script//$'\002'/$here/w} script=${script//$'\003'/$here/s}
      rm -rf "$here/s" "$here/w" && mkdir -p "$here/w" && cd "$here/w" &&
        bash -o pipefail -c "$script" deslop-run < "$here/stream.tar"
      exit
    fi
    case $mode in exit1) exit 1 ;; exit2) exit 2 ;; exit125) exit 125 ;; esac ;;
  *) exit 1 ;;
esac
EOF
printf '#!/bin/bash\nfind . | LC_ALL=C sort > "${0%%/*}/copied"\n' > "$BIN/deslop-please"
chmod +x "$BIN/docker" "$BIN/deslop-please"
printf '%s\n' "$WORK/host/secret" > "$BIN/secret-path"
CTRL=$'a\tb'
for d in node_modules/.bin "$CTRL/node_modules/.bin" .venv venv .cargo src; do mkdir -p "$WORK/copytree/$d"; done
printf 'echo indexer from the tree\n' | tee "$WORK/copytree/$CTRL/node_modules/.bin/scip-typescript" > "$WORK/copytree/node_modules/.bin/scip-typescript"
printf 'x = 1\n' | tee "$WORK/copytree/.venv/a.py" "$WORK/copytree/venv/b.py" > "$WORK/copytree/src/m.py"
: | tee "$WORK/copytree/pyvenv.cfg" "$WORK/copytree/venv/pyvenv.cfg" > "$WORK/copytree/.cargo/config.toml"
mkdir -p "$WORK/copytree/tools/.bin" "$WORK/copytree/pkg" "$WORK/copytree/env"
cp "$WORK/copytree/node_modules/.bin/scip-typescript" "$WORK/copytree/tools/.bin/"
links=no
for l in node_modules .tool; do (cd "$WORK/copytree/pkg" && MSYS=winsymlinks:nativestrict ln -s ../tools "$l") 2>/dev/null && links=yes; done
(cd "$WORK/copytree/env" && MSYS=winsymlinks:nativestrict ln -s ../venv/pyvenv.cfg pyvenv.cfg) 2>/dev/null || links=no
[ -L "$WORK/copytree/pkg/node_modules" ] && [ -L "$WORK/copytree/pkg/.tool" ] || links=no
repo "$WORK/copytree" && commit "$WORK/copytree" copy > /dev/null
ctrl=no
git -C "$WORK/copytree" ls-files -z | tr '\0' '\n' > "$WORK/files" && grep -qF -- "$CTRL/" "$WORK/files" && ctrl=yes
repo "$WORK/linktree" && mkdir -p "$WORK/linktree/lk" && printf 'x\n' > "$WORK/linktree/lk/secret"
commit "$WORK/linktree" link > /dev/null && rm -r "$WORK/linktree/lk"
MSYS=winsymlinks:nativestrict ln -s "$WORK/host" "$WORK/linktree/lk" 2>/dev/null

export DESLOP_RUN_CANARY=host-value
STUB_PATH="$BIN:$PATH"
NO_DOCKER_PATH="$WORK/nodocker:$(printf '%s' "$PATH" | tr ':' '\n' | while IFS= read -r d; do
  [ -x "$d/docker" ] || [ -x "$d/docker.exe" ] || printf '%s:' "$d"; done)"
for t in dirname git; do
  PATH=$NO_DOCKER_PATH command -v "$t" >/dev/null 2>&1 || ln -s "$(command -v "$t")" "$WORK/nodocker/$t"
done

check() {
  local name=$1 verdict=FAIL
  shift
  if "$@"; then verdict=ok; fi
  [ "$verdict" = ok ] || fails=$((fails + 1))
  echo "check $name -> $verdict"
}

run() {
  local mode=$1
  shift
  rm -f "$BIN"/args-* "$BIN"/env-*
  printf '%s\n' "$mode" > "$BIN/mode"
  TMPDIR="$WORK/tmp" PATH=$STUB_PATH "$BASH" "$RUNNER" "$@" > "$WORK/out" 2> "$WORK/err"
  code=$?
}

host() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }
exits2() { [ "$code" -eq 2 ] && grep -qxF -- "$1" "$WORK/err"; }
has() { grep -qxF -- "$1" "$2"; }
hasre() { grep -qE -- "$1" "$2"; }
no() { [ -f "$2" ] && ! grep -qE -- "$1" "$2"; }
out_dir() { sed -n 's#:/deslop/out$##p' "$BIN/args-run"; }
out_gone() { local d; d=$(out_dir); [ -n "$d" ] && [ ! -e "$d" ]; }
rm_named() {
  local name
  name=$(grep -A1 -xF -- --name "$BIN/args-run" | tail -n 1)
  [ -n "$name" ] && has rm "$BIN/args-rm" && has -f "$BIN/args-rm" && has "$name" "$BIN/args-rm"
}
next_is() { grep -A1 -xF -- "$1" "$BIN/args-run" | tail -n 1 | grep -qxF -- "$2"; }
reset_allow() { printf 'old\n' > "$WORK/host/allow.txt"; }
sent() { tar -tif "$BIN/stream.tar" > "$WORK/sent" && has "$1" "$WORK/sent"; }
body() { tar -xiOf "$BIN/stream.tar" "$1"; }
block() { [ "$(cat "$WORK/err")" = "$(printf '%s\n' "$@")" ]; }

run '' "$WORK/tree" --language python
check 'the tool exit 0 passes through' [ "$code" -eq 0 ]
check 'no mount of the tree: no -v, the stream on standard input' \
  eval 'no "^-v$|:/src" "$BIN/args-run" && ! grep -qF -- "$(host "$WORK/tree")" "$BIN/args-run" && has -i "$BIN/args-run"'
check 'the stream leaves out the untracked notes.txt and the untracked .env, and holds the tracked src/m.py' \
  eval 'sent ./src/m.py && ! has ./notes.txt "$WORK/sent" && ! has ./.env "$WORK/sent"'
check 'the stream leaves out the tracked gone.py deleted from the working tree' eval '! sent ./gone.py'
check 'the stream leaves out the submodule sub' eval 'sent ./src/m.py && ! grep -qE "^\./sub(/|$)" "$WORK/sent"'
check 'with no .env.example and no tracked .env the block is one line' block 'deslop-run config -> no .env.example and no tracked .env'
check 'no --privileged' no '^--privileged' "$BIN/args-run"
check 'all capabilities are dropped' next_is --cap-drop ALL
check 'no-new-privileges is set' next_is --security-opt no-new-privileges
check 'a pids limit is set' next_is --pids-limit 4096
check 'no Docker socket mount' no 'docker\.sock' "$BIN/args-run"
check 'no host network' no '^(--network|--net)(=host)?$|^host$' "$BIN/args-run"
check 'no -e, --env or --env-file' no '^(-e|--env|--env-file)(=.*)?$' "$BIN/args-run"
check 'no host variable reaches docker run' no '^DESLOP_RUN_CANARY=' "$BIN/env-run"
check 'the tool arguments pass through' has python "$BIN/args-run"
check 'the image is tagged with the pinned commit' has "deslop-please:$REV" "$BIN/args-run"
check 'the container is removed on exit' rm_named

run copy "$WORK/copytree"
check 'the copy keeps the source file, .cargo and a tree root holding pyvenv.cfg' \
  eval '[ "$code" -eq 0 ] && has ./src/m.py "$BIN/copied" && has ./.cargo/config.toml "$BIN/copied" && has ./pyvenv.cfg "$BIN/copied"'
check 'the copy leaves out node_modules, .venv and a venv holding pyvenv.cfg' no '^\./(node_modules|\.venv|venv)(/|$)' "$BIN/copied"
if [ "$ctrl" = yes ]; then
  check 'the copy leaves out a node_modules under a path holding a control character' \
    eval 'has "./$CTRL" "$BIN/copied" && ! grep -qF -- "./$CTRL/node_modules" "$BIN/copied"'
else
  echo "check the copy leaves out a node_modules under a path holding a control character -> not run, git records the name without its control character here"
fi
if [ "$links" = yes ]; then
  check 'the copy leaves out a symlinked node_modules, dot-name and pyvenv.cfg' no '^\./(pkg/node_modules|pkg/\.tool|env)(/|$)' "$BIN/copied"
  check 'the stream sends the tracked link pkg/.tool as a link' eval 'tar -tvif "$BIN/stream.tar" > "$WORK/listed" && grep -qE "^l.* \./pkg/\.tool -> \.\./tools$" "$WORK/listed"'
  run '' "$WORK/linktree"
  check 'the stream leaves out a tracked file below a symbolically linked directory' eval '[ "$code" -eq 0 ] && ! sent ./lk/secret'
else
  echo "check the copy leaves out a symlinked node_modules, dot-name and pyvenv.cfg -> not run, ln -s makes no symbolic link here"
  echo "check the stream leaves out a tracked file below a symbolically linked directory -> not run, ln -s makes no symbolic link here"
fi

status_before=$(git -C "$WORK/envtree" status --porcelain)
run '' "$WORK/envtree" --env-from "$BASE" --json
check '--env-from does not reach the tool' eval '[ "$code" -eq 0 ] && ! has --env-from "$BIN/args-run" && ! has "$BASE" "$BIN/args-run"'
check 'a .env is built from the --env-from commit'"'"'s example where the head changed it' eval '[ "$(body ./.env)" = "$(printf "A=1\nB=two")" ]'
check 'two examples at different depths each get their .env' eval 'sent ./.env && sent ./svc/api/.env && [ "$(body ./svc/api/.env)" = PORT=8080 ]'
check 'an example the commit lacks gets no .env' eval '! sent ./new/.env'
check 'a tracked .env is sent unchanged' eval '[ "$(body ./cfg/.env)" = TOKEN=head ]'
check 'the block lists each built .env with the example'"'"'s lines, the example the commit lacks, and the tracked .env by path' block \
  'deslop-run config -> begin' "env built .env from $BASE" '| A=1' '| B=two' \
  "env not built new/.env.example -> $BASE holds no regular file at that path" \
  "env built svc/api/.env from $BASE" '| PORT=8080' 'env tracked cfg/.env' 'deslop-run config -> end'
check 'the block never prints the tracked .env'"'"'s content' eval '! grep -qF TOKEN=head "$WORK/err"'
check 'the tree'"'"'s git status is the same after the run' [ "$(git -C "$WORK/envtree" status --porcelain)" = "$status_before" ]

run '' "$WORK/envtree"
check 'without --env-from no .env is built, and the block says so' block 'deslop-run config -> begin' \
  'env not built .env.example -> no --env-from' 'env not built new/.env.example -> no --env-from' \
  'env not built svc/api/.env.example -> no --env-from' 'env tracked cfg/.env' 'deslop-run config -> end'
run '' "$WORK/envtree" --env-from=nosuch
check 'an --env-from value that is no commit exits 2 with the runner line' exits2 '--env-from nosuch -> not a commit, deslop pass not run'
run '' "$WORK/plain"
check 'a tree that is not a git work tree exits 2 with the runner line' exits2 "tree $WORK/plain -> not a git work tree, deslop pass not run"

run exit1 "$WORK/tree"
check 'the tool exit 1 passes through' [ "$code" -eq 1 ]
run exit2 "$WORK/tree"
check 'the tool exit 2 passes through' [ "$code" -eq 2 ]
run exit125 "$WORK/tree"
check 'a docker run failure exits 2 with the runner line' exits2 "docker run deslop-please:$REV -> exit=125, deslop pass not run"

reset_allow
for form in pair equals; do
  if [ "$form" = pair ]; then run '' "$WORK/tree" --allow "$WORK/host/allow.txt"; else run '' "$WORK/tree" "--allow=$WORK/host/allow.txt"; fi
  check "--allow ($form) mounts that file read-only at /deslop/allow" has "$(host "$WORK/host/allow.txt"):/deslop/allow:ro" "$BIN/args-run"
  check "--allow ($form) passes /deslop/allow" has /deslop/allow "$BIN/args-run"
done

for form in pair equals; do
  reset_allow
  if [ "$form" = pair ]; then run '' "$WORK/tree" --update-allow "$WORK/host/allow.txt"; else run '' "$WORK/tree" "--update-allow=$WORK/host/allow.txt"; fi
  check "--update-allow ($form) maps to a writable output directory" hasre ':/deslop/out$' "$BIN/args-run"
  check "--update-allow ($form) passes /deslop/out/allow" has /deslop/out/allow "$BIN/args-run"
  check "--update-allow ($form) copies the written allowlist back" has new "$WORK/host/allow.txt"
  check "the output directory is removed on exit ($form)" out_gone
done

if MSYS=winsymlinks:nativestrict ln -s "$WORK/host/secret" "$WORK/link" 2>/dev/null && [ -L "$WORK/link" ]; then
  reset_allow
  run symlink "$WORK/tree" --update-allow "$WORK/host/allow.txt"
  check 'a symlinked written allowlist exits 2 with the runner line' exits2 'written allowlist -> not a regular file, deslop pass not run'
  check 'a symlinked written allowlist leaves the destination unchanged' has old "$WORK/host/allow.txt"
else
  echo "check a symlinked written allowlist -> not run, ln -s makes no symbolic link here"
fi

run '' "$WORK/tree" --update-allow "$WORK/host/none/allow.txt"
check 'a failed allowlist copy exits 2 with the runner line' exits2 "cp allowlist to $WORK/host/none/allow.txt -> failed, deslop pass not run"

run '' "$WORK/tree" --allow "$WORK/host/missing.txt"
check 'a missing --allow file exits 2 with the runner line' exits2 "--allow $WORK/host/missing.txt -> not a file, deslop pass not run"

printf 'infofail\n' > "$BIN/mode"
PATH=$NO_DOCKER_PATH "$BASH" "$RUNNER" "$WORK/tree" > "$WORK/out" 2> "$WORK/err"
code=$?
check 'a missing docker exits 2 with the runner line' exits2 'command -v docker -> none, deslop pass not run'

run infofail "$WORK/tree"
check 'a failing docker exits 2 with the runner line' exits2 'docker info -> exit=1, deslop pass not run'

run buildfail "$WORK/tree"
check 'a failed build exits 2 with the runner line' exits2 'docker build config/deslop-please.Dockerfile -> failed, deslop pass not run'

run '' "$WORK/missing"
check 'a bad tree exits 2 with the runner line' exits2 "tree $WORK/missing -> not a directory, deslop pass not run"

labels() { awk 'p { print; p = 0; next } $0 == "--label" { p = 1 }' "$BIN/args-$1"; }
labelled() { [ -f "$BIN/args-build" ] && [ -f "$BIN/args-run" ] && ! grep -q "harness\." "$BIN/args-build" && [ "$(labels run)" = "$1" ]; }
tmp_empty() { [ -z "$(ls -A "$WORK/tmp")" ]; }

HARNESS_TASK='release/t *' CLAUDE_CODE_SESSION_ID='s 1' run '' "$WORK/tree" --update-allow "$WORK/host/allow.txt"
check 'with HARNESS_TASK and CLAUDE_CODE_SESSION_ID set the cache image build carries no harness label and the run carries both labels, each value one argument' \
  labelled "$(printf '%s\n' 'harness.task=release/t *' 'harness.session=s 1')"
check 'a normal run leaves no folder under the temp root' eval '[ "$code" -eq 0 ] && tmp_empty'
HARNESS_TASK= run '' "$WORK/tree"
check 'with HARNESS_TASK empty and CLAUDE_CODE_SESSION_ID unset the build and the run carry no harness label' labelled ''
HARNESS_TASK=release/t CLAUDE_CODE_SESSION_ID= run '' "$WORK/tree"
check 'with CLAUDE_CODE_SESSION_ID empty the build carries no harness label and the run carries the task label alone' labelled harness.task=release/t
CLAUDE_CODE_SESSION_ID=s-1 run '' "$WORK/tree"
check 'with HARNESS_TASK unset the build carries no harness label and the run carries the session label alone' labelled harness.session=s-1

rm -f "$BIN/started" "$BIN/release"
printf 'hang\n' > "$BIN/mode"
TMPDIR="$WORK/tmp" PATH=$STUB_PATH "$BASH" "$RUNNER" "$WORK/tree" > "$WORK/out" 2> "$WORK/err" &
pid=$!
for _ in $(seq 100); do [ -f "$BIN/started" ] && break; sleep 0.1; done
during=$(ls -A "$WORK/tmp" | wc -l)
kill -TERM "$pid"
wait "$pid"
code=$?
: > "$BIN/release"
check 'SIGTERM during the image build exits 143 with one temp folder present before the signal' \
  eval '[ -f "$BIN/started" ] && [ "$during" -eq 1 ] && [ "$code" -eq 143 ]'
check 'a run ended by SIGTERM leaves no folder under the temp root' tmp_empty

printf 'rev=not-a-commit\n' >> "$WORK/harness/config/deslop-please.pins"
run '' "$WORK/tree"
check 'malformed pins exit 2 with the runner line' exits2 "pins in $WORK/harness/scripts/../config/deslop-please.pins -> malformed, deslop pass not run"

echo "fail -> $fails"
[ "$fails" -eq 0 ]
