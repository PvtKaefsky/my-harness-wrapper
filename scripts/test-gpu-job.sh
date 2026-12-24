#!/bin/bash
set -uo pipefail
unset $(git rev-parse --local-env-vars)

RUNNER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/gpu-job.sh"
fails=0

echo "test -f $RUNNER -> $([ -f "$RUNNER" ] && echo yes || echo no)"
for tool in git jq sha256sum; do
  echo "command -v $tool -> $(command -v "$tool" || echo none)"
done
if [ ! -f "$RUNNER" ] || ! command -v git >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1 || ! command -v sha256sum >/dev/null 2>&1; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
BIN="$WORK/bin" STATE="$WORK/state" R="$WORK/my repo" J="$WORK/job folder"
mkdir -p "$BIN" "$WORK/tmp" "$WORK/data set"

cat > "$BIN/docker" <<'EOF'
#!/bin/bash
state=$FAKE_STATE
mode=$(cat "$state/mode")
echo "$1 ${2:-}" >> "$state/calls"
known() { grep -qxF -- "$1" "$state/images"; }
case $1 in
  info)
    if [ "$mode" = nodaemon ]; then echo "Cannot connect to the Docker daemon" >&2; exit 1; fi
    echo 0.0.0-fake ;;
  version) echo "Docker 0.0.0-fake" ;;
  pull)
    [ "$mode" = pullfail ] && exit 1
    printf '%s\n' "$2" >> "$state/images" ;;
  build)
    printf '%s\n' "$@" > "$state/build"
    echo "build output"
    [ "$mode" != otherstart ] || mkdir "$FAKE_OUT"
    if [ "$mode" = hang ]; then
      : > "$state/started"
      for _ in $(seq 100); do [ -f "$state/release" ] && break; sleep 0.1; done
      exit 1
    fi
    [ "$mode" = buildfail ] && { echo "build step failed" >&2; exit 1; }
    rm -rf "$state/context" && cp -R "${!#}" "$state/context"
    while [ "$1" != -t ]; do shift; done
    printf '%s\n' "$2" >> "$state/images" ;;
  image)
    if [ "$2" = rm ]; then
      known "$3" || exit 1
      grep -vxF -- "$3" "$state/images" > "$state/images.new"
      mv "$state/images.new" "$state/images"
      exit 0
    fi
    shift 2
    for i in "$@"; do known "$i" || { echo "No such image: $i" >&2; exit 1; }; done
    for i in "$@"; do jq -n --arg i "$i" --argjson c "$(cat "$state/config.json")" '{Id: "sha256:fake", Ref: $i, Config: $c}'; done | jq -s . ;;
  run)
    printf '%s\n' "$@" > "$state/run"
    echo "numpy==0.0.0" ;;
  create)
    printf '%s\n' "$@" > "$state/create"
    [ "$mode" = createfail ] && { echo "create refused" >&2; exit 1; }
    [ -f "$state/container.json" ] && { echo "name in use" >&2; exit 1; }
    printf '[{"Id":"c1","Image":"sha256:fake","Config":{"Labels":{"%s":"%s"}},"State":{"Status":"running","ExitCode":0,"OOMKilled":false,"StartedAt":"T1","FinishedAt":"T2"}}]\n' \
      harness.task "$(grep -m 1 '^harness.task=' "$state/create" | cut -d= -f2)" > "$state/container.json"
    echo c1 ;;
  start) [ "$mode" = startfail ] && { echo "no such device" >&2; exit 1; }; echo "$2" ;;
  container) [ -f "$state/container.json" ] && cat "$state/container.json" ;;
  logs)
    printf '%s\n' "$@" > "$state/logs"
    [ "$mode" = logsfail ] && exit 1
    echo "T1 to stdout"
    echo "T1 to stderr" >&2 ;;
  rm)
    [ -z "$(cat "$state/sums")" ] || [ -s "$(cat "$state/sums")" ] || echo "removed before the records" >> "$state/calls"
    rm "$state/container.json" ;;
  *) exit 1 ;;
esac
EOF
printf '#!/bin/bash\necho "Fake Card, 1.0, 100 MiB, 90 MiB, 3 %%"\n' > "$BIN/nvidia-smi"
REAL_JQ=$(command -v jq)
cat > "$BIN/jq" <<EOF
#!/bin/bash
if [ "\$1" = -j ] || [ "\$(cat "\$FAKE_STATE/mode")" != crlf ]; then exec "$REAL_JQ" "\$@"; fi
"$REAL_JQ" "\$@" | awk '{printf "%s\r\n", \$0}'
exit "\${PIPESTATUS[0]}"
EOF
cat > "$BIN/mkdir" <<EOF
#!/bin/bash
"$(command -v mkdir)" "\$@" || exit
mode=\$(cat "\$FAKE_STATE/mode" 2>/dev/null)
[ "\$mode" != nomode ] || [ "\$1" != -m ] || exit 1
[ "\$mode" != mkdirfail ] || [[ \$* != */out ]] || exit 1
EOF
cat > "$BIN/chmod" <<EOF
#!/bin/bash
[ "\$(cat "\$FAKE_STATE/mode")" != nomode ] || exit 1
exec "$(command -v chmod)" "\$@"
EOF
chmod +x "$BIN"/*

printf '[core]\n\tautocrlf = true\n\tsafecrlf = false\n[init]\n\tdefaultBranch = main\n' > "$WORK/gitconfig"
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1 FAKE_STATE="$STATE"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export HARNESS_TASK=other-task CLAUDE_CODE_SESSION_ID=some-session

HEX=$(printf 'a%.0s' $(seq 64))
PIN="python:3.13-slim@sha256:$HEX" PIN2="ghcr.io/a/b:1@sha256:$HEX"
DOCKERFILE="FROM $PIN"$'\nCOPY . /job\nCMD ["python3", "run me.py"]'

git init -q "$R" || { echo "git init -> failed, not run"; exit 1; }
GIT_FOLDER=$(git -C "$R" rev-parse --path-format=absolute --git-common-dir)
[ "$GIT_FOLDER" -ef "$R/.git" ] || { echo "the test's repository -> not found, not run"; exit 1; }
R=$(dirname "$GIT_FOLDER")
printf 'first\nsecond\n' > "$R/code.py"
printf '%s\n' "$DOCKERFILE" > "$R/Dockerfile"
git -C "$R" add . && git -C "$R" commit -q -m one
COMMIT=$(git -C "$R" rev-parse HEAD)
printf 'remote\n' > "$R/remote.txt"
git -C "$R" add . && git -C "$R" commit -q -m two
REMOTE=$(git -C "$R" rev-parse HEAD)
git -C "$R" update-ref refs/remotes/origin/side "$REMOTE" && git -C "$R" reset -q --hard "$COMMIT"
printf 'untracked\n' > "$R/untracked.txt"
git -C "$R" worktree add -q --detach "$WORK/linked" "$COMMIT"
EXCLUDE="$R/.git/info/exclude"
RUN="$R/runs/demo"
export FAKE_OUT="$RUN/out"

host() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }

check() {
  local name=$1 verdict=FAIL
  shift
  if "$@"; then verdict=pass; fi
  [ "$verdict" = pass ] || { fails=$((fails + 1)); sed 's/^/  | /' "$WORK/out"; }
  echo "$name -> $verdict"
}

sums() {
  (cd "$J" && find . -type f ! -name SHA256SUMS -exec sha256sum {} + > "$WORK/sums" && mv "$WORK/sums" SHA256SUMS)
  SUM=$(sha256sum < "$J/SHA256SUMS") SUM=${SUM%% *}
}
job() {
  rm -rf "$J" && mkdir -p "$J/sub"
  printf '%s\n' "$1" > "$J/job.json"
  printf '%s\n' "${2:-$DOCKERFILE}" > "$J/Dockerfile"
  printf 'print(1)\n' | tee "$J/sub/x.py" > "$J/run me.py"
  sums
}
fresh() {
  rm -rf "$STATE" "$R/runs" && mkdir -p "$STATE"
  : > "$STATE/sums"
  mode ''
  printf '%s\n' "$PIN" "$PIN2" > "$STATE/images"
  printf '{"Entrypoint":null,"Cmd":["python3","run me.py"]}\n' > "$STATE/config.json"
  : > "$EXCLUDE"
  rm -f "$R/.gitignore"
}
mode() { printf '%s\n' "$1" > "$STATE/mode"; }
leaks=0
run() {
  : > "$STATE/calls"
  TMPDIR="$WORK/tmp" PATH="$BIN:$PATH" "$BASH" "$RUNNER" "$@" > "$WORK/out" 2>&1
  code=$?
  [ -z "$(ls -A "$WORK/tmp")" ] || leaks=$((leaks + 1))
}
start() { run start "$R" "$J" "$SUM" "$@"; }
called() { grep -qE -- "^$1( |\$)" "$STATE/calls"; }
stopped() {
  [ "$code" -eq 2 ] && [ "$(tail -n 1 "$WORK/out")" = "gpu-job -> stopped" ] &&
    tail -n 2 "$WORK/out" | head -n 1 | grep -qF -- "$1" && ! called create
}
started() { [ "$code" -eq 0 ] && tail -n 1 "$WORK/out" | grep -qE '^gpu-job -> started demo\b' && called start; }
holds() { grep -qxF -- "$1" "$2"; }

OK='{"name":"demo","minutes":5,"memory_gb":8}'

fresh
job "$OK"
for call in '' 'other' 'start' "start|$R|$J" "start|$R|$J|$SUM|--force" "start|$R|$J|$SUM|--pull|x" 'save' "save|$R" "save|$R|demo|x" "save|$R|../demo" "save|$R|Demo"; do
  IFS='|' read -r -a words <<< "$call"
  run ${words[@]+"${words[@]}"}
  call=${call//"${R%/*}"/}
  check "a wrong call stops: $(printf '%s' "${call//"$WORK"/}" | tr '|' ' ' | sed "s/$SUM/<hash>/")" stopped 'wrong call'
done

mkdir "$WORK/few"
for missing in git jq docker sha256sum; do
  rm -f "$WORK/few"/*
  for tool in dirname git jq docker sha256sum; do
    [ "$tool" = "$missing" ] && continue
    printf '#!/bin/bash\nexec "%s" "$@"\n' "$(PATH="$BIN:$PATH" command -v "$tool")" > "$WORK/few/$tool"
    chmod +x "$WORK/few/$tool"
  done
  : > "$STATE/calls"
  PATH="$WORK/few" "$BASH" "$RUNNER" start "$R" "$J" "$SUM" > "$WORK/out" 2>&1
  code=$?
  check "start: a missing $missing stops" stopped "command -v $missing -> none"
done
mode nodaemon
start
check 'start: a Docker daemon that does not answer stops' stopped 'docker info -> failed'

fresh
run start "$R" "$J" "$HEX"
check 'start: another hash of SHA256SUMS stops' stopped 'not the one given'
run start "$R" "$WORK/none" "$SUM"
check 'start: an absent job folder stops' stopped 'no job folder'
printf 'x\n' > "$J/extra file"
start
check 'start: a file outside the list stops' stopped 'extra file'
job "$OK" && rm "$J/sub/x.py"
start
check 'start: a listed file that is absent stops' stopped 'sub/x.py'
job "$OK" && printf 'changed\n' > "$J/run me.py"
start
check 'start: a file that differs from its hash stops' stopped 'differs from its hash in SHA256SUMS: run me.py'
job "$OK" && rm "$J/SHA256SUMS"
start
check 'start: a folder without SHA256SUMS stops' stopped 'SHA256SUMS -> absent'
fresh
job "$OK"
links=no
if MSYS=winsymlinks:nativestrict ln -s "$WORK/gitconfig" "$J/link" 2>/dev/null && [ -L "$J/link" ]; then
  links=yes
  start
  check 'start: a symlink in the folder stops' stopped 'symlink'
else
  echo "start: a symlink in the folder stops -> not run, ln -s makes no symbolic link here"
fi
job "$OK" && sed 's/  / */' "$J/SHA256SUMS" > "$WORK/sums" && mv "$WORK/sums" "$J/SHA256SUMS"
SUM=$(sha256sum < "$J/SHA256SUMS") SUM=${SUM%% *}
start
check 'start: a list in the binary form of sha256sum starts' started

while IFS='|' read -r name json; do
  fresh
  job "$json"
  start
  check "start: job.json with $name stops" stopped 'job.json -> an unknown field, or a value'
done <<EOF
an array|[$OK]
two objects|$OK $OK
an unknown field|{"name":"demo","minutes":5,"memory_gb":8,"network":"host"}
no name|{"minutes":5,"memory_gb":8}
no minutes|{"name":"demo","memory_gb":8}
no memory_gb|{"name":"demo","minutes":5}
a name with a capital|{"name":"Demo","minutes":5,"memory_gb":8}
a name that leaves runs/|{"name":"../demo","minutes":5,"memory_gb":8}
a name that ends in a newline|{"name":"demo\n","minutes":5,"memory_gb":8}
a name that starts with a dash|{"name":"-demo","minutes":5,"memory_gb":8}
a name of 64 characters|{"name":"$HEX","minutes":5,"memory_gb":8}
minutes as text|{"name":"demo","minutes":"5","memory_gb":8}
zero minutes|{"name":"demo","minutes":0,"memory_gb":8}
half a gigabyte|{"name":"demo","minutes":5,"memory_gb":0.5}
a short commit|{"name":"demo","minutes":5,"memory_gb":8,"commit":"${COMMIT:0:12}"}
a null commit|{"name":"demo","minutes":5,"memory_gb":8,"commit":null}
a dockerfile outside the context|{"name":"demo","minutes":5,"memory_gb":8,"dockerfile":"sub/../../Dockerfile"}
an absolute dockerfile|{"name":"demo","minutes":5,"memory_gb":8,"dockerfile":"/Dockerfile"}
args as text|{"name":"demo","minutes":5,"memory_gb":8,"args":"x"}
a number in args|{"name":"demo","minutes":5,"memory_gb":8,"args":["x",1]}
a comma in out|{"name":"demo","minutes":5,"memory_gb":8,"out":"/out,readonly"}
a relative out|{"name":"demo","minutes":5,"memory_gb":8,"out":"out"}
a comma in an input's path|{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"/a,b","at":"/data"}]}
a comma in an input's at|{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"/","at":"/data,x"}]}
a newline in an input's at|{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"/","at":"/data\nx"}]}
a relative input|{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"data","at":"/data"}]}
an unknown key in an input|{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"/","at":"/data","mode":"rw"}]}
EOF
fresh
job '{"name":'
start
check 'start: job.json with no JSON stops' stopped 'job.json -> not JSON'
job '{"name":"demo","minutes":5,"memory_gb":8,"inputs":[{"path":"/no/such/folder","at":"/data"}]}'
start
check 'start: job.json with an input that is no folder stops' stopped '/no/such/folder is no folder'
job "$OK"
git init -q "$WORK/a,b"
run start "$WORK/a,b" "$J" "$SUM"
check 'start: a repository with a comma in its path stops' stopped 'holds a comma'

fresh
job "$OK"
start
check 'start: a good job starts' started
check 'start: the job folder is kept in job/' diff -r "$J" "$RUN/job"
check 'start: build.log holds the output of the build' holds 'build output' "$RUN/build.log"
check 'start: images.json holds the image and its base with the digest' \
  eval '[ "$("$REAL_JQ" -r ".[].Ref" "$RUN/images.json" | tr -d "\r")" = "gpu-job-demo"$'"'\n'"'"$PIN" ]'
check 'start: packages.txt holds what the image lists' holds 'numpy==0.0.0' "$RUN/packages.txt"
check 'start: host.txt holds the computer, Docker and the card' \
  eval 'holds "$(uname -n)" "$RUN/host.txt" && holds "Docker 0.0.0-fake" "$RUN/host.txt" && grep -q "^Fake Card" "$RUN/host.txt"'
check 'start: without a commit the context is the job folder' diff -r "$J" "$STATE/context"

start
check 'start: an existing out folder stops' eval 'stopped "runs/demo/out -> exists" && [ -d "$RUN/out" ]'

check 'a runs/ that Git does not ignore gets /runs/ in info/exclude' \
  eval 'holds /runs/ "$EXCLUDE" && ! git -C "$R" status --porcelain | grep -q runs'
fresh
printf 'runs/\n' > "$R/.gitignore"
start
check 'a runs/ that Git ignores leaves info/exclude unchanged' eval 'started && [ ! -s "$EXCLUDE" ]'
fresh
printf '!/runs/\n' > "$R/.gitignore"
start
check 'start: a runs/ that Git cannot ignore stops' stopped 'not ignored'
start
check 'a second stop adds no second /runs/ line' [ "$(grep -cxF /runs/ "$EXCLUDE")" -eq 1 ]

fresh
run start "$WORK/linked" "$J" "$SUM"
check 'a call from a linked worktree writes to the main checkout' eval 'started && [ -d "$RUN/out" ] && [ ! -e "$WORK/linked/runs" ]'
run start "$WORK" "$J" "$SUM"
check 'start: a folder outside Git stops' stopped 'not a git repository'

fresh
job "{\"name\":\"demo\",\"minutes\":5,\"memory_gb\":8,\"commit\":\"$COMMIT\"}"
start
check 'a commit is the build context, as a clean clone with LF' \
  eval 'started && [ "$(git -C "$STATE/context" rev-parse HEAD)" = "$COMMIT" ] && [ ! -e "$STATE/context/untracked.txt" ] &&
    [ ! -e "$STATE/context/job.json" ] && [ "$(tr -dc "\r" < "$STATE/context/code.py" | wc -c)" -eq 0 ]'
fresh
job "{\"name\":\"demo\",\"minutes\":5,\"memory_gb\":8,\"commit\":\"$REMOTE\"}"
start
check 'a commit that only a remote-tracking branch holds starts' eval 'started && [ -f "$STATE/context/remote.txt" ]'
fresh
job "{\"name\":\"demo\",\"minutes\":5,\"memory_gb\":8,\"commit\":\"${HEX:0:40}\"}"
start
check 'start: a commit the main checkout lacks stops' stopped 'lacks the commit'

image_case() {
  fresh
  job "$OK" "$2"
  start
  if [ "$3" = started ]; then check "$1" started; elif [[ $3 == *' '* ]]; then check "$1" stopped "$3"
  else check "$1" stopped "image '$3' lacks a tag or a digest"; fi
}
TOP="FROM $PIN"
image_case 'start: a base image without a digest stops' 'FROM python:3.13-slim' python:3.13-slim
image_case 'start: a base image without a tag stops' "FROM python@sha256:$HEX" "python@sha256:$HEX"
image_case 'start: a registry port is no tag' "FROM localhost:5000/a@sha256:$HEX" "localhost:5000/a@sha256:$HEX"
image_case 'start: a base image in a variable stops' $'ARG BASE=a\nFROM ${BASE}' '${BASE}'
image_case 'start: COPY --from= without a digest stops' "$TOP"$'\nCOPY --chown=1 --from=busybox:1 /a /b' busybox:1
image_case 'start: RUN --mount=...,from= without a digest stops' "$TOP"$'\nRUN --mount=type=bind,from=busybox:1,target=/b true' busybox:1
image_case 'start: # syntax= without a digest stops' $'# syntax=docker/dockerfile:1\n'"$TOP" docker/dockerfile:1
image_case 'start: a second FROM without a digest stops' "$TOP"$' AS one\nfrom --platform=linux/amd64 debian:12 as two' debian:12
image_case 'start: an image name after a line break stops' "$TOP"$'\nCOPY \\\n# note\n  --from=busybox:1 /a /b' busybox:1
image_case 'start: a Dockerfile with CRLF is read' "$TOP"$'\r\nCOPY --from=busybox:1 /a /b\r' busybox:1
image_case 'start: a // directive stops' $'//syntax=a:1\n'"$TOP" 'is no instruction'
image_case 'start: << stops' "$TOP"$'\nRUN cat <<EOF\nx\nEOF' "holds '<<'"
image_case 'start: << across a line break stops' "$TOP"$'\nRUN cat <\\\n<EOF\nx\nEOF' "holds '<<'"
image_case 'start: a # escape= line stops' $'# note\n# Escape = `\n'"$TOP" 'holds a # escape= line'
image_case 'start: a quote in a flag stops' "$TOP"$'\nRUN --mount=type=bind,target="/a b",from=busybox:1 true' 'holds a quote'
image_case 'start: a backslash in a flag stops' "$TOP"$'\nCOPY --fr\\om=busybox:1 /a /b' 'escape character'
BAD='a line that is no comment holds'
image_case 'start: a carriage return inside a line stops' "$TOP"$'\nRUN a\rb' "$BAD"
image_case 'start: a form feed stops' "$TOP"$'\nCOPY\f--from=busybox:1 /a /b' "$BAD"
image_case 'start: a no-break space stops' "$TOP"$'\nCOPY \xc2\xa0--from=busybox:1 /a /b' "$BAD"
image_case 'start: a no-break space of one byte stops' "$TOP"$'\nCOPY \xa0--from=busybox:1 /a /b' "$BAD"
image_case 'start: an em space before a comment stops' "$TOP"$'\nCOPY \\\n\xe2\x80\x83# \\\n--from=busybox:1 /a /b' "$BAD"
image_case 'start: a line of an em space stops' "$TOP"$'\nRUN true \\\n\xe2\x80\x83\nFROM '"$PIN2 AS x"$'\nCOPY --from=x /a /b' "$BAD"
image_case 'start: a letter that is not ASCII in a flag stops' "$TOP"$'\nCOPY --chown=\xc3\xa0--from=busybox:1 /a /b' "$BAD"
image_case 'start: a byte order mark stops' $'\xef\xbb\xbf'"$TOP" "$BAD"
image_case 'start: a control character is not printed' "$TOP"$'\nRUN a \e[2K' 'RUN a ?[2K'
image_case 'start: a control character of two bytes is not printed' "$TOP"$'\nRUN a \xc2\x9b2K' 'RUN a ??2K'
image_case 'a last line of blanks and a line break is no instruction' "$TOP"$'\n  \\' started
image_case 'a comment that is not ASCII starts' $'# \xd0\xb4\xd0\xb0\n'"$TOP" started
image_case 'the four ways with a tag and a digest start' "# syntax=$PIN2"$'\n'"$TOP"$'\n'"COPY --from=$PIN2 /a /b"$'\n'"RUN --mount=type=bind,from=$PIN2,target=/b true" started
image_case 'an earlier stage, a stage number and scratch need no digest' \
  "$TOP AS Build"$'\nFROM scratch\nCOPY --from=build /a /b\nCOPY --from=0 /a /b\nRUN --mount=type=bind,from=build,target=/b true\nRUN --mount=type=cache,target=/c true' started
fresh
job "$OK"
printf '%s\nRUN a \\\0\nFROM busybox:1\n' "$TOP" > "$J/Dockerfile" && sums
start
check 'start: a NUL character in the Dockerfile stops' stopped 'holds a NUL character'
printf '%s\n' "$DOCKERFILE" > "$WORK/Dockerfile"
link=$(printf '%s' "$(host "$WORK/Dockerfile")" | git -C "$R" hash-object -w --stdin)
git -C "$R" update-index --add --cacheinfo "120000,$link,linkfile" && git -C "$R" commit -q -m link
fresh
job "{\"name\":\"demo\",\"minutes\":5,\"memory_gb\":8,\"commit\":\"$(git -C "$R" rev-parse HEAD)\",\"dockerfile\":\"linkfile\"}"
start
check 'start: a Dockerfile that links out of the commit stops' eval \
  'stopped "a symlink out of the build context" || stopped "is no instruction"'
fresh
job '{"name":"demo","minutes":5,"memory_gb":8,"dockerfile":"none"}'
start
check 'start: an absent Dockerfile stops' stopped 'absent from the build context'

fresh
job "$OK"
: > "$STATE/images"
start
check 'start: an image that is not on the computer stops' eval 'stopped "no --pull" && ! called pull'
start --pull
check 'start: --pull pulls it with docker pull' eval 'started && holds "pull $PIN" "$STATE/calls"'
fresh
start --pull
check 'start: --pull pulls no image that is there' eval 'started && ! called pull'
fresh
: > "$STATE/images"
mode pullfail
start --pull
check 'start: a failed docker pull stops' stopped 'docker pull'

fresh
mode buildfail
start
check 'start: a failed build stops and keeps build.log' eval 'stopped "docker build -> failed" && holds "build step failed" "$RUN/build.log"'
mode ''
start
check 'start: a good start after a failed build' started

for step in create start; do
  fresh
  mode "${step}fail"
  start
  check "start: a failed docker $step stops, with no container and no out/" \
    eval '[ "$code" -eq 2 ] && tail -n 2 "$WORK/out" | head -n 1 | grep -qF "docker $step" && [ ! -e "$STATE/container.json" ] && [ ! -e "$RUN/out" ]'
  mode ''
  start
  check "start: a good start after a failed docker $step" started
done
fresh
printf '[{"Id":"other"}]\n' > "$STATE/container.json"
start
check 'start: a container of the same name that is there already stays' eval '[ "$code" -eq 2 ] && [ -f "$STATE/container.json" ]'

fresh
mkdir -p "$RUN/job" && printf 'data\n' > "$RUN/job/own"
start
check 'start: a job/ that holds no job folder stops and stays' eval 'stopped "no job folder was kept" && [ -f "$RUN/job/own" ]'

fresh
mode mkdirfail
start
check 'start: an out/ that mkdir makes and still fails on stops, with no out/ left' eval 'stopped "out -> not created" && [ ! -e "$RUN/out" ]'
mode nomode
start
check 'start: a computer that sets no mode on a folder starts the job' eval 'started && [ -d "$RUN/out" ]'

fresh
mode otherstart
start
check 'start: an out/ that another start makes during the build stays' eval 'stopped "out -> exists" && [ -d "$RUN/out" ]'

fresh
start
rmdir "$RUN/out" && rm "$STATE/container.json"
run start "$R" "$RUN/job" "$SUM"
check 'start: the recorded copy of a job folder is a job folder' eval 'started && diff -r "$J" "$RUN/job"'

own_label() {
  local f
  for f in build run create; do
    holds harness.task=gpu-job-demo "$STATE/$f" && ! grep -qE 'harness.session|other-task|some-session' "$STATE/$f" || return 1
  done
}

DATA=$(host "$WORK/data set")
fresh
job "{\"name\":\"demo\",\"minutes\":7,\"memory_gb\":3,\"out\":\"/work/runs\",\"args\":[\"--title\",\"two words\",\"\",\"a\\\"b\"],\"inputs\":[{\"path\":\"$DATA\",\"at\":\"/data in\"}]}"
printf '{"Entrypoint":["python3","-u"],"Cmd":["dropped"]}\n' > "$STATE/config.json"
export GPU_JOB_CANARY=host-value
start
{
  printf '%s\n' create --name gpu-job-demo --label harness.task=gpu-job-demo --init --gpus all --network none --cap-drop ALL \
    --security-opt no-new-privileges --pids-limit 4096
  for v in HTTP_PROXY HTTPS_PROXY FTP_PROXY NO_PROXY ALL_PROXY; do printf '%s\n' --env "$v=" --env "${v,,}="; done
  printf '%s\n' --memory 3g --shm-size 3g --mount "type=bind,readonly,src=$DATA,dst=/data in" \
    --mount "type=bind,src=$(host "$RUN/out"),dst=/work/runs" \
    --entrypoint timeout gpu-job-demo -k 30s 7m python3 -u --title 'two words' '' 'a"b'
} > "$WORK/expected"
check 'the container: its limits, one writable folder, no variable, the time limit and an argument with a space' \
  eval 'started && diff "$WORK/expected" "$STATE/create"'
check 'the container that lists the packages has no network and no folder of the computer' \
  eval 'grep -A 1 -xF -- --network "$STATE/run" | grep -qxF none && ! grep -qE "^(-v|--volume|--mount)" "$STATE/run"'
check 'the build gets no proxy setting of the computer' eval 'holds HTTPS_PROXY= "$STATE/build" && holds https_proxy= "$STATE/build"'
check 'labels: the job carries its task label and no session label' own_label
fresh
job "$OK"
start
check 'without args the command is that of the image' eval 'started && [ "$(tail -n 3 "$STATE/create")" = "5m"$'"'\n'"'"python3"$'"'\n'"'"run me.py" ]'
fresh
printf '{"Entrypoint":null,"Cmd":null}\n' > "$STATE/config.json"
start
check 'start: an image without a command stops' stopped 'has no command'

ended() { "$REAL_JQ" "$1" "$STATE/container.json" > "$STATE/new.json" && mv "$STATE/new.json" "$STATE/container.json"; }
records() {
  [ "$(cd "$RUN" && find . -type f ! -path './job/*' | LC_ALL=C sort | tr '\n' ' ')" = \
    './SHA256SUMS ./build.log ./container.json ./container.log ./host.txt ./images.json ./out/result.csv ./packages.txt ' ] &&
    (cd "$RUN" && sha256sum -c SHA256SUMS >/dev/null) &&
    [ "$(wc -l < "$RUN/SHA256SUMS")" -eq "$(find "$RUN" -type f ! -path "$RUN/SHA256SUMS" | wc -l)" ]
}
saved() {
  [ "$code" -eq 0 ] && [ "$(tail -n 1 "$WORK/out")" = "gpu-job -> saved in $(host "$R")/runs/demo" ] && records &&
    grep -qF "state exited, exit $1, out of memory false, started T1, ended T2" "$WORK/out" &&
    [ "$(grep -cE '^[0-9a-f]{64}  ' "$WORK/out")" -eq "$(wc -l < "$RUN/SHA256SUMS")" ]
}
removed() {
  [ ! -e "$STATE/container.json" ] && ! holds gpu-job-demo "$STATE/images" && holds "$PIN" "$STATE/images" &&
    ! grep -q 'removed before' "$STATE/calls"
}
begin() {
  fresh
  printf '%s\n' "$RUN/SHA256SUMS" > "$STATE/sums"
  start
  printf 'a,b\n' > "$RUN/out/result.csv"
}

begin
(cd "$R/runs" && find . -exec ls -ld {} +) > "$WORK/before"
run save "$R" demo
check 'save: a running container exits 3 and changes nothing' \
  eval '[ "$code" -eq 3 ] && (cd "$R/runs" && find . -exec ls -ld {} +) | diff "$WORK/before" - && [ -f "$STATE/container.json" ] && holds gpu-job-demo "$STATE/images"'
ended '.[0].State.Status = "exited"'
run save "$R" demo
check 'save: an ended container keeps its records' eval 'saved 0 && removed'
check 'save: container.log holds both streams, with times' \
  eval 'holds "T1 to stdout" "$RUN/container.log" && holds "T1 to stderr" "$RUN/container.log" && holds -t "$STATE/logs"'
run save "$R" demo
check 'save: a container that is gone stops' eval '[ "$code" -eq 2 ] && records'

begin
ended '.[0].State |= (.Status = "exited" | .ExitCode = 1)'
[ "$links" = no ] || MSYS=winsymlinks:nativestrict ln -s "$WORK/gitconfig" "$RUN/out/latest"
run save "$WORK/linked" demo
[ "$links" = no ] || check 'save: a link in out/ is named' eval 'grep -q "^out/ -> holds links.*latest" "$WORK/out" && rm "$RUN/out/latest"'
check 'save: a job that failed keeps its records, from a linked worktree too' eval 'saved 1 && removed'

begin
ended '.[0].State.Status = "exited" | .[0].Config.Labels = {"harness.task": "gpu-job-other"}'
run save "$R" demo
check 'save: a container without the label stops' \
  eval '[ "$code" -eq 2 ] && grep -qF "lacks the label harness.task=gpu-job-demo" "$WORK/out" && [ -f "$STATE/container.json" ] && [ ! -e "$RUN/container.log" ]'

begin
ended '.[0].State.Status = "exited"'
mode logsfail
run save "$R" demo
check 'save: a log that cannot be read stops before the removal' \
  eval '[ "$code" -eq 2 ] && [ -f "$STATE/container.json" ] && holds gpu-job-demo "$STATE/images"'
mode ''
printf '[{"Id":"c0"}]\n' > "$RUN/container.json"
run save "$R" demo
check 'save: the records of another container stay' eval '[ "$code" -eq 2 ] && grep -q c0 "$RUN/container.json" && [ -f "$STATE/container.json" ]'
git init -q "$WORK/other" && mkdir -p "$WORK/other/runs/demo/out" && printf '[{"Id":"sha256:old"}]\n' > "$WORK/other/runs/demo/images.json"
run save "$WORK/other" demo
check 'save: a repository with another job of that name stops' eval 'stopped "not the image of container" && [ -f "$STATE/container.json" ] && [ ! -e "$WORK/other/runs/demo/container.log" ]'
rmdir "$WORK/other/runs/demo/out" && printf '[{"Id":"sha256:fake"}]\n' > "$WORK/other/runs/demo/images.json"
run save "$WORK/other" demo
check 'save: a repository where the start failed stops' eval 'stopped "holds no out/" && [ -f "$STATE/container.json" ]'

fresh
job "{\"name\":\"demo\",\"minutes\":5,\"memory_gb\":8,\"commit\":\"$COMMIT\",\"args\":[\"two words\"],\"inputs\":[{\"path\":\"$DATA\",\"at\":\"/data\"}]}"
mode crlf
printf '%s\n' "$RUN/SHA256SUMS" > "$STATE/sums"
start
check 'start: a jq that writes CRLF changes nothing' eval 'started && [ "$(tr -dc "\r" < "$STATE/create" | wc -c)" -eq 0 ]'
printf 'a,b\n' > "$RUN/out/result.csv"
ended '.[0].State.Status = "exited"'
run save "$R" demo
check 'save: a jq that writes CRLF changes nothing' eval 'saved 0 && removed'

check 'no temporary folder is left after a run' [ "$leaks" -eq 0 ]
fresh
mode hang
: > "$STATE/calls"
TMPDIR="$WORK/tmp" PATH="$BIN:$PATH" "$BASH" "$RUNNER" start "$R" "$J" "$SUM" > "$WORK/out" 2>&1 &
pid=$!
for _ in $(seq 100); do [ -f "$STATE/started" ] && break; sleep 0.1; done
held=$(ls -A "$WORK/tmp")
kill -TERM "$pid"
: > "$STATE/release"
wait "$pid"
check 'no temporary folder is left after an interrupted run' eval '[ -n "$held" ] && [ -z "$(ls -A "$WORK/tmp")" ] && ! called create'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
