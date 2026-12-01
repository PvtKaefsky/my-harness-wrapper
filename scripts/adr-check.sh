#!/bin/bash
set -uo pipefail
export LC_ALL=C GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1

USAGE='usage: adr-check.sh <repo> <base> <head> [<pr body file> <pr number>]'
DIR=docs/adr
INDEX=$DIR/README.md
NUMBER='[1-9][0-9]*'
WORDS='[A-Za-z0-9][A-Za-z0-9._-]*'
PR="\[#($NUMBER)\]\((https?://[^[:space:]()|]+)\)"
ROW="^ {0,3}\|[[:blank:]]*\[(ADR-[A-Z0-9]+-$NUMBER)\]\(([^[:space:]()|/]+)\)[[:blank:]]*\|[[:blank:]]*($PR)[[:blank:]]*(\||\$)"
FIELD='^- (Статус|Дата|Pull request|Задачи|Ответственный|Родительское решение):([[:blank:]]+(.*[^[:blank:]]))?[[:blank:]]*$'
VISIBLE='
  fence == "" && !comment && /^ ? ? ?<!--/ { comment = 1 }
  comment { if (/-->/) comment = 0; next }
  match($0, /^ ? ? ?(```+|~~~+)/) {
    mark = substr($0, 1, RLENGTH)
    rest = substr($0, RLENGTH + 1)
    gsub(/ /, "", mark)
    if (fence == "" && (mark ~ /~/ || rest !~ /`/)) { fence = mark; next }
    if (fence != "" && index(mark, fence) == 1 && rest ~ /^[ \t]*$/) { fence = ""; next }
  }
  fence == ""'

notrun() {
  echo "$1"
  echo "adr-check -> not run"
  exit 2
}

fails=0
report() {
  if [ -z "$2" ]; then
    echo "${1//[^ -~]/?} -> pass"
  else
    echo "${1//[^ -~]/?} -> FAIL, $2"
    fails=$((fails + 1))
  fi
}

g() { git -C "$REPO" "$@"; }

commit() {
  g rev-parse --verify --quiet --end-of-options "$1^{commit}" 2>/dev/null
}

header() {
  local line key value
  while IFS= read -r line; do
    [[ $line =~ ^##([[:blank:]]|$) ]] && return
    [[ $line =~ $FIELD ]] || continue
    key="$1 ${BASH_REMATCH[1]}" value=${BASH_REMATCH[3]:-}
    HEADER[$key]+=${HEADER[$key]:+$'\n'}$value
    [[ $key == *" Родительское решение" && $value =~ \]\(([^()]+)\) ]] && CHILDREN[${BASH_REMATCH[1]}]+=$1$'\n'
  done <<<"$2"
}

pr_number() {
  [[ $1 =~ ^$PR$ && ${BASH_REMATCH[2]} == */"${BASH_REMATCH[1]}" ]] && echo "${BASH_REMATCH[1]}"
}

rows() {
  local line
  while IFS= read -r line; do
    [[ $line =~ $ROW ]] && echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"
  done <<<"$1"
}

known_status() {
  [ "$1" = Принято ] && return
  [[ $1 =~ ^(Заменено|Отменено)\ ADR-([A-Z0-9]+)-($NUMBER)$ ]] || return
  [ "${BASH_REMATCH[2]}" = "$ACR" ] && [ "${BASH_REMATCH[3]}" != "$2" ] && [ -n "${NUMBERED[${BASH_REMATCH[3]}]:-}" ]
}

[ $# -ge 3 ] && [ -n "$1" ] || notrun "missing argument, $USAGE"
[ $# -le 5 ] || notrun "more than five arguments, $USAGE"
REPO=$1 BODY=${4:-} NUM=${5:-}
[ $# -eq 3 ] || [[ $NUM =~ ^$NUMBER$ ]] || notrun "body file without a pull request number, $USAGE"
g rev-parse --git-dir >/dev/null 2>&1 || notrun "$REPO -> not a git repository"
base=$(commit "$2") || notrun "base $2 -> not a commit"
head=$(commit "$3") || notrun "head $3 -> not a commit"
merge=$(g merge-base "$base" "$head") || notrun "git merge-base $base $head -> none"
first=
if [ $# -eq 5 ]; then
  first=$(head -n 1 2>/dev/null <"$BODY" | tr '\000\r' '?\n') || notrun "body file $BODY -> not readable"
  first=${first%%$'\n'*}
fi

declare -A TEXT=() HEADER=() CHILDREN=() NUMBERED=() INDEXED=()
ADRS=()
index_text= index_at_head=
mapfile -d '' -t entries < <(g ls-tree -r -z --full-tree "$head" -- "$DIR/")
wait "$!" || notrun "git ls-tree $head -> failed"
for entry in "${entries[@]}"; do
  path=${entry#*$'\t'}
  [[ ${path,,} =~ \.(md|markdown)$ && ${entry%%$'\t'*} =~ ^([0-9]+)\ blob\ ([0-9a-f]+)$ ]] || continue
  text=
  if [ "${BASH_REMATCH[1]}" != 120000 ]; then
    text=$(g cat-file blob "${BASH_REMATCH[2]}" | tr '\000\r' '?\n' | awk "$VISIBLE") ||
      notrun "git cat-file blob ${BASH_REMATCH[2]} -> failed"
    [ "$path" != "$INDEX" ] || index_text=$text index_at_head=1
  fi
  [ "$path" != "$INDEX" ] || continue
  ADRS+=("$path")
  TEXT[$path]=$text
  header "$path" "$text"
done
mapfile -d '' -t changed < <(g diff-tree -r -z --name-only --no-relative --diff-filter=d "$merge" "$head" -- ":(top)$DIR/")
wait "$!" || notrun "git diff-tree $merge $head -> failed"

ACR= why=
mapfile -t lines < <(grep '^Акроним:' <<<"$index_text")
if [ -z "$index_at_head" ]; then
  why="$INDEX is absent"
elif [[ ${#lines[@]} -eq 1 && ${lines[0]} =~ ^Акроним:\ ([A-Z0-9]+)[[:blank:]]*$ ]]; then
  ACR=${BASH_REMATCH[1]}
else
  why="$INDEX does not hold exactly one line 'Акроним: <ACR>'"
fi
report 'index acronym' "$why"
for path in "${ADRS[@]}"; do
  [[ -n $ACR && $path =~ ^$DIR/ADR-$ACR-($NUMBER)-$WORDS\.md$ ]] && NUMBERED[${BASH_REMATCH[1]}]+=$path$'\n'
done

for path in "${changed[@]}"; do
  [ -n "${TEXT[$path]+set}" ] || continue
  text=${TEXT[$path]}
  number=$(pr_number "${HEADER[$path Pull request]:-}")

  why=
  [[ -n $ACR && -n $number && $path =~ ^$DIR/ADR-$ACR-$number-$WORDS\.md$ ]] ||
    why="not $DIR/ADR-<ACR>-<n>-<words>.md with the index's acronym [$ACR] and the number in Pull request [$number]"
  report "$path name" "$why"

  why=
  for name in Статус Дата 'Pull request' Задачи Ответственный; do
    [ -n "${HEADER[$path $name]:-}" ] || why+="${why:+; }$name is missing or empty"
  done
  report "$path header" "$why"

  why=
  known_status "${HEADER[$path Статус]:-}" "$number" ||
    why='Статус is not Принято, and not Заменено or Отменено with the ID of another ADR'
  report "$path status" "$why"

  why=
  for name in Контекст Решение Последствия; do
    [[ $'\n'$text$'\n' =~ $'\n'"## $name"[[:blank:]]*$'\n' ]] || why+="${why:+; }no heading ## $name"
  done
  report "$path sections" "$why"

  why=
  declare -A LINKED=()
  while read -r id file pull; do
    child=$DIR/$file
    [[ $file == "$id"-* ]] && LINKED[$child]=1
    if [ -z "${TEXT[$child]+set}" ]; then
      why+="${why:+; }row $id: ${file//[^ -~]/?} is absent"
    elif [ "$pull" != "${HEADER[$child Pull request]:-}" ]; then
      why+="${why:+; }row $id: its pull request differs from Pull request in ${file//[^ -~]/?}"
    fi
  done < <(rows "$(awk '/^##?([ \t]|$)/ { on = /^## Дочерние решения[ \t]*$/ } on' <<<"$text")")
  while IFS= read -r child; do
    [[ -n $child && -z ${LINKED[$child]:-} ]] && why+="${why:+; }no row links ${child//[^ -~]/?}"
  done <<<"${CHILDREN[${path#"$DIR/"}]:-}"
  report "$path children" "$why"
done

while read -r id file pull; do
  number=$(pr_number "$pull")
  [[ -n $number && $id == *-"$number" && $file == "$id"-* ]] && INDEXED[$DIR/$file]=1
done < <(rows "$index_text")
for path in "${ADRS[@]}"; do
  why=
  [ -n "${INDEXED[$path]:-}" ] || why="no row of $INDEX links it"
  report "$path index row" "$why"
done

if [ $# -eq 5 ]; then
  why="the first line is not 'ADR: <URL>' with the path of the ADR numbered $NUM at its end"
  if [[ $first =~ ^ADR:\ https?://[^[:space:]?#]+$ ]]; then
    [[ $first =~ /($DIR/ADR-[A-Z0-9]+-$NUMBER-$WORDS\.md)$ && -z ${TEXT[${BASH_REMATCH[1]}]+set} ]] &&
      why="${BASH_REMATCH[1]} is absent at head"
    while IFS= read -r path; do
      [[ -n $path && $first == */"$path" ]] && why=
    done <<<"${NUMBERED[$NUM]:-}"
  fi
  report 'pull request body' "$why"
fi

if [ "$fails" -gt 0 ]; then
  echo "adr-check -> fail"
  exit 1
fi
echo "adr-check -> pass"
