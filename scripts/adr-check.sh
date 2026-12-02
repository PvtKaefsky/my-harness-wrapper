#!/bin/bash
set -uo pipefail
export LC_ALL=C GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1

USAGE='usage: adr-check.sh [--approved] <repo> <base> <head> [<pr body file> <pr number>]'
DIR=docs/adr
INDEX=$DIR/README.md
ANY='[A-Z0-9]+'
NUMBER='[1-9][0-9]*'
WORDS='[A-Za-z0-9][A-Za-z0-9._-]*'
PR="\[#($NUMBER)\]\((https?://[^[:space:]()|]+)\)"
ROW="^ {0,3}\|[[:blank:]]*\[(ADR-$ANY-$NUMBER)\]\(([^[:space:]()|]+)\)[[:blank:]]*\|[[:blank:]]*($PR)[[:blank:]]*(\||\$)"
CELL='^ {0,3}\|([^|]*)'
LINK='[[<]|://'
TARGET='^[[:blank:]]*\[[^][]*\]\(([^[:space:]()]+)\)[[:blank:]]*$'
HEADING='^ {0,3}##([[:blank:]]+(.*[^[:blank:]]))?[[:blank:]]*$'
SECTIONS='
Постановка задачи
Контекст
Ограничения
Решение
Последствия
Альтернативы
Изменения в ходе работы
Итоги
Проверка
Риски и непроверенное
Развёртывание
Совместимость
Исследование
Дочерние решения
Связанные решения
'
OUTCOMES='
  /^ ? ? ?##?([ \t]|$)/ { on = /^ ? ? ?##[ \t]+Альтернативы[ \t]*$/; rows = 0; next }
  on && /^[ \t]*\|/ {
    if (++rows > 2) { row = $0; gsub(/\\\|/, "", row); split(row, cell, "|"); value = cell[3]; gsub(/^[ \t]+|[ \t]+$/, "", value); print "=" value }
    next
  }
  { rows = 0 }'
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
    [[ $line =~ $HEADING ]] && return
    [[ $line =~ $FIELD ]] || continue
    key="$1 ${BASH_REMATCH[1]}" value=${BASH_REMATCH[3]:-}
    HEADER[$key]+=${HEADER[$key]+$'\n'}$value
  done <<<"$2"
}

adr_path() {
  local name="(ADR-$2-$NUMBER)-$WORDS"
  [[ -n $2 && $1 =~ ^$DIR/($name)/(nested/)?($name)\.md$ ]] || return
  FOLDER=${BASH_REMATCH[1]} FOLDER_ID=${BASH_REMATCH[2]} NESTED=${BASH_REMATCH[3]} ID=${BASH_REMATCH[5]}
  [[ -n $NESTED || $FOLDER == "${BASH_REMATCH[4]}" ]]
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
  [[ $1 == 'На рассмотрении' || $1 == Принято ]] && return
  [[ $1 =~ ^(Заменено|Отменено)\ ADR-([A-Z0-9]+)-($NUMBER)$ ]] || return
  [ "${BASH_REMATCH[2]}" = "$ACR" ] && [ "${BASH_REMATCH[3]}" != "$2" ] && [ -n "${NUMBERED[${BASH_REMATCH[3]}]:-}" ]
}

approved=
[ "${1:-}" != --approved ] || { approved=1; shift; }
[ $# -ge 3 ] && [ -n "$1" ] || notrun "missing argument, $USAGE"
[ $# -le 5 ] || notrun "more than five arguments, $USAGE"
REPO=$1 BODY=${4:-} NUM=${5:-}
[ -z "$approved" ] || [ $# -eq 5 ] || notrun "--approved without a body file and a pull request number, $USAGE"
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

declare -A TEXT=() HEADER=() LAYOUT=() HOLDS=() CHILDREN=() NUMBERED=() MAIN=() LINKS=() INDEXED=()
ADRS=() NAMES=()
index_text= index_at_head=
mapfile -d '' -t entries < <(g ls-tree -r -t -z --full-tree "$head" -- "$DIR/")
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

for entry in "${entries[@]}"; do
  path=${entry#*$'\t'}
  rest=${path#"$DIR/"}
  name=$DIR/${rest%%/*}
  [[ $path == "$DIR"/* && $name != "$INDEX" ]] || continue
  [ -n "${LAYOUT[$name]+set}" ] || { NAMES+=("$name"); LAYOUT[$name]=; }
  [ "$path" = "$name" ] || HOLDS[$name]=1
  case $entry in
    100*) adr_path "$path" "$ACR" ;;
    040000*) [[ -n $ACR && $rest =~ ^ADR-$ACR-$NUMBER-$WORDS(/nested)?$ ]] ;;
    *) false ;;
  esac || LAYOUT[$name]+="${LAYOUT[$name]:+; }${rest//[^ -~]/?} is out of place"
done
for name in "${NAMES[@]}"; do
  why=${LAYOUT[$name]}
  [ -n "$why" ] || [ -n "${HOLDS[$name]:-}" ] || why='it is empty'
  report "$name layout" "$why"
done

for path in "${ADRS[@]}"; do
  adr_path "$path" "$ACR" && NUMBERED[${ID##*-}]+=$path$'\n'
  adr_path "$path" "$ANY" || continue
  if [ -z "$NESTED" ]; then
    MAIN[$path]=1
    continue
  fi
  CHILDREN[$DIR/$FOLDER]+=$path$'\n'
  parent="[$FOLDER_ID](../$FOLDER.md)" why=
  [ "${HEADER[$path Родительское решение]:-}" = "$parent" ] || why="Родительское решение is not $parent"
  report "$path parent" "$why"
done

for path in "${changed[@]}"; do
  [ -n "${TEXT[$path]+set}" ] || continue
  text=${TEXT[$path]}
  number=$(pr_number "${HEADER[$path Pull request]:-}")

  why=
  adr_path "$path" "$ACR" && [ "${ID##*-}" = "$number" ] ||
    why="not $DIR/<folder>/<folder>.md or $DIR/<folder>/nested/<child>.md with the index's acronym [$ACR] and the number in Pull request [$number]"
  report "$path name" "$why"

  why=
  for name in Статус Дата 'Pull request' Задачи Ответственный; do
    [[ ${HEADER[$path $name]:-} =~ [^[:space:]] ]] || why+="${why:+; }$name is missing or empty"
  done
  report "$path header" "$why"

  why=
  known_status "${HEADER[$path Статус]:-}" "$number" ||
    why='Статус is not На рассмотрении or Принято, and not Заменено or Отменено with the ID of another ADR'
  report "$path status" "$why"

  why= count=0 required=(Контекст Решение Последствия) child=
  if adr_path "$path" "$ANY"; then
    [ -n "$NESTED" ] && child=1 || required=('Постановка задачи' "${required[@]}")
  fi
  for name in "${required[@]}"; do
    [[ $'\n'$text$'\n' =~ $'\n'"## $name"[[:blank:]]*$'\n' ]] || why+="${why:+; }no heading ## $name"
  done
  while IFS= read -r line; do
    [[ $line =~ $HEADING ]] || continue
    count=$((count + 1))
    [[ $SECTIONS == *$'\n'"${BASH_REMATCH[2]:-}"$'\n'* ]] || why+="${why:+; }## heading $count is not in the section catalogue"
    [[ -n $child && ${BASH_REMATCH[2]:-} == 'Постановка задачи' ]] && why+="${why:+; }## heading $count is Постановка задачи in a child's ADR"
  done <<<"$text"
  outcomes=$(awk "$OUTCOMES" <<<"$text") || notrun "awk on ${path//[^ -~]/?} -> failed"
  count=0
  while IFS= read -r line; do
    count=$((count + 1))
    [[ $line == =принят || $line == =отклонён || $line == =отложен ]] ||
      why+="${why:+; }row $count of Альтернативы has an Итог other than принят, отклонён or отложен"
  done < <(printf '%s' "$outcomes${outcomes:+$'\n'}")
  report "$path sections" "$why"
done

why= count=0
while IFS= read -r line; do
  [[ $line =~ $CELL ]] || continue
  count=$((count + 1))
  cell=${BASH_REMATCH[1]}
  [[ $cell =~ $LINK ]] || continue
  if [[ $cell =~ $TARGET && -n ${MAIN[$DIR/${BASH_REMATCH[1]}]:-} ]]; then
    LINKS[$DIR/${BASH_REMATCH[1]}]+=1
  else
    why+="${why:+; }table line $count links no standalone or combined ADR at head"
  fi
done <<<"$index_text"
report 'index rows' "$why"

while read -r id file pull; do
  number=$(pr_number "$pull")
  [[ -n $number && $id == *-"$number" && $file == "$id"-* ]] && INDEXED[$DIR/$file]=1
done < <(rows "$index_text")
for path in "${ADRS[@]}"; do
  [ -n "${MAIN[$path]:-}" ] || continue
  folder=${path%/*}

  why=
  declare -A LINKED=()
  while read -r id file pull; do
    child=$folder/$file
    [[ $file == nested/"$id"-* ]] && LINKED[$child]=1
    if [[ $file != nested/* || -z ${TEXT[$child]+set} ]]; then
      why+="${why:+; }row $id: its file is absent from nested/"
    elif [ "$pull" != "${HEADER[$child Pull request]:-}" ]; then
      why+="${why:+; }row $id: its pull request differs from its file's Pull request"
    fi
  done < <(rows "$(awk '/^ ? ? ?##?([ \t]|$)/ { on = /^ ? ? ?##[ \t]+Дочерние решения[ \t]*$/ } on' <<<"${TEXT[$path]}")")
  for child in ${CHILDREN[$folder]:-}; do
    [ -n "${LINKED[$child]:-}" ] || why+="${why:+; }no row links $child"
  done
  report "$path children" "$why"

  why=
  if [ -z "${INDEXED[$path]:-}" ]; then
    why="no row of $INDEX links it"
  elif [ "${LINKS[$path]:-}" != 1 ]; then
    why="more than one row of $INDEX links it"
  fi
  report "$path index row" "$why"
done

if [ $# -eq 5 ]; then
  why="the first line is not 'ADR: <URL>' with the path of the ADR numbered $NUM at its end"
  if [[ $first =~ ^ADR:\ https?://[^[:space:]?#]+$ ]]; then
    linked=$DIR/${first##*"/$DIR/"}
    adr_path "$linked" "$ANY" && [ -z "${TEXT[$linked]+set}" ] && why="$linked is absent at head"
    for path in ${NUMBERED[$NUM]:-}; do
      [[ $first == */"$path" ]] && why=
    done
  fi
  report 'pull request body' "$why"
fi

if [ -n "$approved" ]; then
  why=
  [ -n "${NUMBERED[$NUM]:-}" ] || why="no ADR numbered $NUM is at head"
  for path in ${NUMBERED[$NUM]:-}; do
    [ -n "${MAIN[$path]:-}" ] || why+="${why:+; }$path is a child's ADR"
    for adr in "$path" ${CHILDREN[${path%/*}]:-}; do
      [ "${HEADER[$adr Статус]:-}" = Принято ] || why+="${why:+; }Статус in $adr is not Принято"
    done
  done
  report 'approved ADRs' "$why"
fi

if [ "$fails" -gt 0 ]; then
  echo "adr-check -> fail"
  exit 1
fi
echo "adr-check -> pass"
