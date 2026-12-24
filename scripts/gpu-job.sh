#!/bin/bash
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/docker-lib.sh"

SCRATCH="" CID="" OUT="" PULL=no
CLOSED=(--network none --cap-drop ALL --security-opt no-new-privileges --pids-limit 4096) BUILD_ARGS=()
for v in {HTTP,HTTPS,FTP,NO,ALL}_PROXY; do
  CLOSED+=(--env "$v=" --env "${v,,}=")
  BUILD_ARGS+=(--build-arg "$v=" --build-arg "${v,,}=")
done

cleanup() {
  [ -z "$CID" ] || dk rm -f -v "$CID" >/dev/null 2>&1
  [ -z "$OUT" ] || rmdir -- "$OUT" 2>/dev/null
  [ -z "$SCRATCH" ] || rm -rf -- "$SCRATCH"
}
trap cleanup EXIT

stop() {
  echo "${1//[[:cntrl:]]/?}"
  echo "gpu-job -> stopped"
  exit 2
}
js() { MSYS_NO_PATHCONV=1 jq "$@" | tr -d '\r'; }
wrong() { stop "wrong call, usage: gpu-job.sh start <repo> <job folder> <sha256 of its SHA256SUMS> [--pull] | gpu-job.sh save <repo> <job>"; }

tools() {
  local tool
  for tool in git jq docker sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || stop "command -v $tool -> none"
  done
  dk info --format '{{.ServerVersion}}' >/dev/null || stop "docker info -> failed, the Docker daemon does not answer"
}

places() {
  MAIN=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir) || stop "$1 -> not a git repository"
  MAIN=$(dirname "$MAIN")
  RUN="$MAIN/runs/$2" NAME="gpu-job-$2" LABEL="harness.task=gpu-job-$2"
}

same_form() { sed -E 's/^([0-9a-f]{64}) [ *](\.\/)?/\1  /' | LC_ALL=C sort -k 2; }
hashes() { (cd -- "$1" && find . -type f ! -path ./SHA256SUMS -exec sha256sum {} +) | same_form; }
names() { cut -c 67- <<< "$1" | LC_ALL=C sort; }

links() { find "$1" ! -type f ! -type d; }

take_folder() {
  local sum listed found odd
  [ -d "$1" ] || stop "$1 -> no job folder"
  JOB_DIR="$SCRATCH/job"
  cp -R "$1/." "$JOB_DIR" || stop "cp $1 -> failed"
  odd=$(links "$1/" && links "$JOB_DIR/") || stop "find $1 -> failed"
  [ -z "$odd" ] || stop "job folder -> holds a symlink or a special file: ${odd//$'\n'/, }"
  [ -f "$JOB_DIR/SHA256SUMS" ] || stop "$1/SHA256SUMS -> absent"
  sum=$(sha256sum < "$JOB_DIR/SHA256SUMS")
  [ "${sum%% *}" = "$2" ] || stop "SHA256SUMS -> its hash is ${sum%% *}, not the one given"
  listed=$(same_form < "$JOB_DIR/SHA256SUMS")
  found=$(hashes "$JOB_DIR") || stop "sha256sum in $1 -> failed"
  odd=$(LC_ALL=C comm -3 <(names "$listed") <(names "$found") | tr -d '\t')
  [ -z "$odd" ] || stop "job folder -> its files differ from the list in SHA256SUMS: ${odd//$'\n'/, }"
  odd=$(LC_ALL=C comm -13 <(LC_ALL=C sort <<< "$listed") <(LC_ALL=C sort <<< "$found") | cut -c 67-)
  [ -z "$odd" ] || stop "job folder -> a file differs from its hash in SHA256SUMS: ${odd//$'\n'/, }"
}

BAD_FIELDS='def path: type == "string" and test("\\A[^,[:cntrl:]]+\\z");
  def whole: type == "number" and . >= 1 and . == floor;
  if length != 1 or (.[0] | type) != "object" then "not one object" else .[0]
  | . as $job
  | def optional(f): . as $k | ($job | has($k) | not) or ($job[$k] | f);
  [ (keys - ["name", "minutes", "memory_gb", "commit", "dockerfile", "args", "out", "inputs"])[],
    ({ name: (.name | type == "string" and test("\\A[a-z0-9][a-z0-9-]{0,62}\\z")),
       minutes: (.minutes | whole),
       memory_gb: (.memory_gb | whole),
       commit: ("commit" | optional(type == "string" and test("\\A([0-9a-f]{40}|[0-9a-f]{64})\\z"))),
       dockerfile: ("dockerfile" | optional(path and (startswith("/") | not) and ([splits("[/\\\\]")] | index("..") | not))),
       args: ("args" | optional(type == "array" and all(.[]; type == "string"))),
       out: ("out" | optional(path and startswith("/"))),
       inputs: ("inputs" | optional(type == "array" and all(.[]; type == "object" and keys == ["at", "path"]
         and (.at | path and startswith("/")) and (.path | path and test("\\A(/|[A-Za-z]:[/\\\\])")))))
     } | to_entries[] | select(.value | not) | .key) ]
  | join(", ") end'

read_job() {
  local bad i
  [ -f "$JOB_DIR/job.json" ] || stop "job.json -> absent"
  bad=$(js -r -s "$BAD_FIELDS" < "$JOB_DIR/job.json") || stop "job.json -> not JSON"
  [ -z "$bad" ] || stop "job.json -> an unknown field, or a value that is missing or not allowed: $bad"
  mapfile -t FIELDS < <(js -r '.name, .minutes + 0, .memory_gb + 0, .commit // "", .dockerfile // "Dockerfile", .out // "/out"' \
    < "$JOB_DIR/job.json")
  mapfile -t INPUTS < <(js -r '.inputs[]? | .path, .at' < "$JOB_DIR/job.json")
  for ((i = 0; i < ${#INPUTS[@]}; i += 2)); do
    [ -d "${INPUTS[i]}" ] || stop "job.json -> inputs: ${INPUTS[i]} is no folder on this computer"
  done
}

ignored() { git -C "$MAIN" check-ignore -q "runs/$JOB/SHA256SUMS"; }

ignore_runs() {
  local file
  ignored && return
  file=$(git -C "$MAIN" rev-parse --path-format=absolute --git-path info/exclude) && mkdir -p "$(dirname "$file")" ||
    stop "git rev-parse --git-path info/exclude -> failed"
  grep -qxF /runs/ "$file" 2>/dev/null || printf '\n/runs/\n' >> "$file" || stop "$file -> not written"
  ignored || stop "git check-ignore runs/$JOB/ -> not ignored, with /runs/ in info/exclude too"
}

use_image() { [[ $STAGES == *" ${1,,} "* ]] || IMAGES+=("$1"); }

read_instruction() {
  local words ins i=0 flag part parts word
  [[ $1 != *'<<'* ]] || stop "Dockerfile -> holds '<<', a longer script goes into a file that COPY brings in"
  read -r -a words <<< "$1"
  [ "${words[0]^^}" != ONBUILD ] || i=1
  ins=${words[i]:-} ins=${ins^^}
  [[ $ins =~ ^[A-Z]+$ ]] || stop "Dockerfile -> '$ins' is no instruction"
  while i=$((i + 1)) && [[ ${words[i]:-} == --* ]]; do
    flag=${words[i]}
    [[ $flag != *[\"\'\\\`]* ]] || stop "Dockerfile -> the flag $flag holds a quote or an escape character"
    case $ins$flag in
      COPY--from=*) [[ ${flag#*=} =~ ^[0-9]+$ ]] || use_image "${flag#*=}" ;;
      RUN--mount=*)
        IFS=, read -r -a parts <<< "${flag#*=}"
        for part in "${parts[@]}"; do [[ ${part,,} != from=* ]] || use_image "${part#*=}"; done ;;
    esac
  done
  [ "$ins" = FROM ] || return 0
  [ "${words[i]:-}" = scratch ] || use_image "${words[i]:-}"
  word=${words[i + 1]:-}
  [ "${word^^}" != AS ] || { word=${words[i + 2]:-} && STAGES+="${word,,} "; }
}

read_images() {
  local line text="" top=yes trimmed LC_ALL=C
  IMAGES=() STAGES=" "
  [ "$(tr -dc '\0' < "$1" | wc -c)" -eq 0 ] || stop "Dockerfile -> holds a NUL character"
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    if [[ $line =~ ^[[:space:]]*#[[:space:]]*([A-Za-z]*)[[:space:]]*(=?)[[:space:]]*([^[:space:]]*) ]]; then
      case ${BASH_REMATCH[1],,}${BASH_REMATCH[2]} in
        escape=) stop "Dockerfile -> holds a # escape= line" ;;
        syntax=) [ "$top" = no ] || IMAGES+=("${BASH_REMATCH[3]}") ;;
      esac
      continue
    fi
    [[ $line != *[![:print:][:blank:]]* ]] || stop "Dockerfile -> a line that is no comment holds a control character or a character that is not ASCII: ${line//[![:print:][:blank:]]/?}"
    trimmed=${line%"${line##*[![:space:]]}"}
    [ -n "$trimmed" ] || continue
    top=no
    if [[ $trimmed == *'\' && $trimmed != *'\\' ]]; then
      text+=${trimmed%'\'}
      continue
    fi
    read_instruction "$text$line"
    text=""
  done < "$1"
  [ -z "${text//[[:blank:]]/}" ] || read_instruction "$text"
}

check_images() {
  local image pinned='^[a-z0-9][a-z0-9._/:-]*:[A-Za-z0-9_][A-Za-z0-9_.-]*@sha256:[0-9a-f]{64}$'
  for image in "${IMAGES[@]}"; do
    [[ $image =~ $pinned ]] || stop "Dockerfile -> the image '$image' lacks a tag or a digest"
  done
  for image in "${IMAGES[@]}"; do
    dk image inspect "$image" >/dev/null 2>&1 && continue
    [ "$PULL" = yes ] || stop "docker image inspect $image -> not on this computer, and no --pull"
    dk pull "$image" || stop "docker pull $image -> failed"
  done
}

record_packages() {
  dk run --rm "${CLOSED[@]}" --memory "$1" --label "$LABEL" --entrypoint timeout "$NAME" -k 30s 5m sh \
    -c 'python3 -m pip freeze || echo "pip freeze -> failed"; dpkg-query -W || echo "dpkg-query -W -> failed"'
}

record_host() {
  uname -n
  dk version --format 'Docker {{.Server.Version}}'
  nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free,utilization.gpu --format=csv
}

COMMAND_OF='((.[0][0].Config.Entrypoint // []) + (.[1].args // .[0][0].Config.Cmd // []))
  | if any(.[]; test("[\u0000\r]")) then error("a NUL or a carriage return in the command") else .[] + "\u0000" end'

start() {
  local context minutes memory commit dockerfile target command options i
  tools
  SCRATCH=$(mktemp -d) || stop "mktemp -d -> failed"
  take_folder "$2" "$3"
  read_job
  JOB=${FIELDS[0]} minutes=${FIELDS[1]} memory=${FIELDS[2]} commit=${FIELDS[3]} dockerfile=${FIELDS[4]} target=${FIELDS[5]}
  places "$1" "$JOB"
  [[ $RUN != *,* ]] || stop "$RUN -> holds a comma, where docker --mount splits its value"
  [ ! -e "$RUN/out" ] || stop "$RUN/out -> exists, a repeat is a new job with a new name"
  [ ! -e "$RUN/job" ] || [ -f "$RUN/job/SHA256SUMS" ] || stop "$RUN/job -> exists, and no job folder was kept in it"
  ignore_runs
  context=$JOB_DIR
  if [ -n "$commit" ]; then
    git -C "$MAIN" cat-file -e "$commit^{commit}" 2>/dev/null || stop "$MAIN -> lacks the commit $commit"
    context="$SCRATCH/context"
    git clone -q --no-checkout -c core.autocrlf=input "$MAIN" "$context" &&
      git -C "$context" checkout -q --detach "$commit" || stop "git clone of $MAIN at $commit -> failed"
  fi
  [ -f "$context/$dockerfile" ] || stop "$dockerfile -> absent from the build context"
  [[ $(realpath "$context/$dockerfile") == "$(realpath "$context")"/* ]] || stop "$dockerfile -> a symlink out of the build context"
  read_images "$context/$dockerfile"
  check_images

  rm -rf -- "$RUN/job" && mkdir -p "$RUN" && cp -R "$JOB_DIR" "$RUN/job" || stop "$RUN/job -> not written"
  if ! dk build --progress plain "${BUILD_ARGS[@]}" --label "$LABEL" -t "$NAME" -f "$(hostpath "$context/$dockerfile")" "$(hostpath "$context")" \
    > "$RUN/build.log" 2>&1; then
    tail -n 20 "$RUN/build.log"
    stop "docker build -> failed, its output is in $RUN/build.log"
  fi
  dk image inspect "$NAME" "${IMAGES[@]}" > "$RUN/images.json" || stop "docker image inspect -> failed"
  record_packages "${memory}g" > "$RUN/packages.txt" 2>&1
  record_host > "$RUN/host.txt" 2>&1
  cat "$RUN/images.json" "$JOB_DIR/job.json" | js -j -s "$COMMAND_OF" > "$SCRATCH/command" ||
    stop "docker image inspect $NAME -> its command was not read"
  mapfile -d '' -t command < "$SCRATCH/command"
  [ ${#command[@]} -gt 0 ] || stop "image $NAME -> has no command, and job.json has no args"

  options=(--init --gpus all "${CLOSED[@]}" --memory "${memory}g" --shm-size "${memory}g")
  for ((i = 0; i < ${#INPUTS[@]}; i += 2)); do
    options+=(--mount "type=bind,readonly,src=$(hostpath "${INPUTS[i]}"),dst=${INPUTS[i + 1]}")
  done
  [ ! -e "$RUN/out" ] || stop "$RUN/out -> exists, another start of this job made it"
  OUT="$RUN/out"
  mkdir "$OUT" || stop "$OUT -> not created"
  chmod 777 "$OUT" 2>/dev/null || echo "chmod 777 $OUT -> failed, the start goes on"
  options+=(--mount "type=bind,src=$(hostpath "$OUT"),dst=$target")
  CID=$(dk create --name "$NAME" --label "$LABEL" "${options[@]}" --entrypoint timeout "$NAME" \
    -k 30s "${minutes}m" "${command[@]}" | tr -d '\r') || stop "docker create $NAME -> failed"
  dk start "$CID" >/dev/null || stop "docker start $NAME -> failed"
  CID="" OUT=""
  echo "gpu-job -> started $JOB, container $NAME, limit $minutes min, records in $RUN"
}

save() {
  local info fields state id odd
  LC_ALL=C grep -qxE '[a-z0-9][a-z0-9-]{0,62}' <<< "$2" || wrong
  tools
  places "$1" "$2"
  info=$(dk container inspect "$NAME") || stop "docker container inspect $NAME -> failed"
  mapfile -t fields < <(js -r '.[0] | .Config.Labels["harness.task"] // "", .State.Status, .Id, .Image,
    "state \(.State.Status), exit \(.State.ExitCode), out of memory \(.State.OOMKilled), started \(.State.StartedAt), ended \(.State.FinishedAt)"' \
    <<< "$info")
  state=${fields[1]:-} id=${fields[2]:-}
  [ "harness.task=${fields[0]:-}" = "$LABEL" ] || stop "container $NAME -> lacks the label $LABEL"
  [ -d "$RUN/out" ] && [ "$(js -r '.[0].Id' < "$RUN/images.json")" = "${fields[3]:-}" ] ||
    stop "$RUN -> holds no out/, or not the image of container $NAME, the job was not started from this repository"
  [ ! -f "$RUN/container.json" ] || [ "$(js -r '.[0].Id' < "$RUN/container.json")" = "$id" ] ||
    stop "$RUN/container.json -> the record of another container"
  case $state in
    exited | dead) ;;
    running | paused | restarting)
      echo "gpu-job -> $2 is still running"
      exit 3 ;;
    *) stop "container $NAME -> state '$state', neither running nor ended" ;;
  esac
  dk logs -t "$id" > "$RUN/container.log" 2>&1 || stop "docker logs $NAME -> failed"
  printf '%s\n' "$info" > "$RUN/container.json" || stop "$RUN/container.json -> not written"
  hashes "$RUN" > "$RUN/SHA256SUMS" || stop "$RUN/SHA256SUMS -> not written"
  odd=$(links "$RUN/out")
  [ -z "$odd" ] || echo "out/ -> holds links or special files, which have no hash: ${odd//$'\n'/, }"
  echo "${fields[4]}"
  cat "$RUN/SHA256SUMS"
  dk rm -v "$id" >/dev/null && dk image rm "$NAME" >/dev/null ||
    stop "docker rm -> failed, the records are saved, leftovers.sh --task $NAME removes the container and the image"
  echo "gpu-job -> saved in $RUN"
}

case ${1:-} in
  start)
    [ $# -eq 4 ] || { [ $# -eq 5 ] && [ "$5" = --pull ] && PULL=yes; } || wrong
    start "$2" "$3" "$4" ;;
  save)
    [ $# -eq 3 ] || wrong
    save "$2" "$3" ;;
  *) wrong ;;
esac
