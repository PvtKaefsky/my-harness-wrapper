#!/bin/bash
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/adr-check.sh"
fails=0

echo "test -f $SCRIPT -> $([ -f "$SCRIPT" ] && echo yes || echo no)"
echo "command -v git -> $(command -v git || echo none)"
if [ ! -f "$SCRIPT" ] || ! command -v git >/dev/null 2>&1; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
: > "$WORK/gitconfig"
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$WORK"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

R="$WORK/fixture"
URL=https://example.invalid/o/r
A=docs/adr
I=$A/README.md
BODY="$WORK/body.md"
git init -q -b main "$R" && cd "$R" && mkdir -p "$A" || { echo "git init -> failed, not run"; exit 1; }

pull() { echo "[#$1]($URL/pull/$1)"; }
row() { echo "| [ADR-TST-$1]($3/ADR-TST-$1-$2.md) | $(pull "$1") | 2026-01-01 | Принято | Тема |"; }
adr() {
  local dir=${3:-ADR-TST-$1-$2}
  mkdir -p "$A/$dir"
  local task=('## Постановка задачи' '' 'Текст.' '')
  [ -z "${3:-}" ] || task=()
  printf '%s\n' "# ADR-TST-$1: тема" '' '- Статус: Принято' '- Дата: 2026-01-01' "- Pull request: $(pull "$1")" \
    '- Задачи: нет' '- Ответственный: t' '' "${task[@]}" '## Контекст' '' 'Текст.' '' '## Решение' '' '- Решение.' '' \
    '## Последствия' '' 'Текст.' > "$A/$dir/ADR-TST-$1-$2.md"
  [ -n "${3:-}" ] || row "$1" "$2" "$dir" >> "$I"
}
save() { git add -A && git commit -q -m "${1:-case}"; }
from() { git checkout -q -f -B case "$1"; }
edit() { from "$1" && sed -i "$3" "$2" && save; }
body() { printf '%s\n' "$@" > "$BODY"; }
link() { echo "ADR: $URL/blob/release/topic/$1"; }

expect() {
  local label=$1 want=$2 out got verdict=pass line start part last sel listed=0
  shift 2
  local args=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do args+=("$1"); shift; done
  shift
  out=$(bash "$SCRIPT" "${args[@]}" 2>&1); got=$?
  case $want in 0) last='adr-check -> pass' ;; 1) last='adr-check -> fail' ;; *) last='adr-check -> not run' ;; esac
  [ "$got" -eq "$want" ] && [ "${out##*$'\n'}" = "$last" ] || verdict=FAIL
  for line in "$@"; do
    start=${line%%' ... '*} part=
    [ "$start" = "$line" ] || part=${line#*' ... '}
    case $line in
      '! '*) ! grep -q -F -- "${line#! }" <<<"$out" ;;
      *' -> FAIL'*) listed=$((listed + 1)); sel=$(grep -F -- "$start, " <<<"$out") && grep -q -F -- "$part" <<<"$sel" ;;
      *' ... '*) sel=$(grep -F -- "$start" <<<"$out") && grep -q -F -- "$part" <<<"$sel" ;;
      *) grep -q -x -F -- "$line" <<<"$out" ;;
    esac || { verdict=FAIL; label="$label, line [$line]"; }
  done
  if [ "$(grep -c -e ' -> FAIL, ' <<<"$out")" -ne "$listed" ]; then verdict=FAIL; label="$label, $listed FAIL lines"; fi
  if [ "$verdict" = FAIL ]; then
    fails=$((fails + 1))
    printf '%s\n' "$out" | sed 's/^/  | /'
  fi
  echo "$label -> expected exit=$want, actual exit=$got, $verdict"
}

FD=$A/ADR-TST-1-first
F=$FD/ADR-TST-1-first.md
SD=$A/ADR-TST-2-single
S=$SD/ADR-TST-2-single.md
CD=$A/ADR-TST-4-topic
C=$CD/ADR-TST-4-topic.md
K=$CD/nested/ADR-TST-3-child-a.md
L=$A/ADR-TST-9-later/ADR-TST-9-later.md
printf '%s\n' '# Записи решений' '' 'Акроним: TST' '' '| Решение | Pull request | Дата | Статус | О чём |' \
  '| --- | --- | --- | --- | --- |' > "$I"
adr 1 first && save main
git checkout -q -b single && adr 2 single && save single
git checkout -q -b children main && adr 3 child-a ADR-TST-4-topic/nested && adr 5 child-b ADR-TST-4-topic/nested
sed -i '/^- Статус/a - Родительское решение: [ADR-TST-4](../ADR-TST-4-topic.md)' "$CD"/nested/*.md
save children
git checkout -q -b combined && adr 4 topic
printf '%s\n' '' '## Дочерние решения' '' '| Решение | Pull request |' '| --- | --- |' \
  "$(row 3 child-a nested)" "$(row 5 child-b nested)" >> "$C"
save combined
git checkout -q -b ahead main && sed -i 's/^- Статус: .*/- Статус: Черновик/' "$F" && save ahead
git checkout -q --orphan unrelated && save unrelated

body "$(link "$S")" '' 'Text.'
expect 'a valid standalone folder' 0 "$R" main single "$BODY" 2 -- 'index acronym -> pass' "$SD layout -> pass" "$S name -> pass" \
  "$S header -> pass" "$S status -> pass" "$S sections -> pass" "$S children -> pass" "$S index row -> pass" 'index rows -> pass' \
  "$FD layout -> pass" "$F children -> pass" "$F index row -> pass" 'pull request body -> pass' "! $F name" '! parent' '! approved'
body "$(link "$K")"
expect 'valid children before their combined ADR' 0 "$R" main children "$BODY" 3 -- "$CD layout -> pass" "$K name -> pass" \
  "$K parent -> pass" 'pull request body -> pass' "! $K index row" "! $K children" "! $C"
body "$(link "$C")"
expect 'a valid combined folder with nested/' 0 "$R" main combined "$BODY" 4 -- "$CD layout -> pass" "$C name -> pass" \
  "$C children -> pass" "$C index row -> pass" "$K parent -> pass" 'index rows -> pass' 'pull request body -> pass'
expect 'an unchanged combined folder' 0 "$R" combined combined -- "$CD layout -> pass" "$C children -> pass" "$C index row -> pass" \
  "$K parent -> pass" "! $C name" "! $K name"
from single && echo x > code.txt && save
cr=$'\r'
body "$(link "$S")$cr" ''
expect 'a mechanical body with CRLF lines linking its parent' 0 "$R" single case "$BODY" 2 -- 'pull request body -> pass' "! $S name"
body "ADR: $URL/blob/release/282-adr-operator-login/$S" '' 'Text.'
expect 'a body linking its ADR on a working branch with a / in its name' 0 "$R" main single "$BODY" 2 -- 'pull request body -> pass'
expect 'a base that moved after the merge base' 0 "$R" ahead single -- "$S status -> pass" "! $F status"
from main && git rm -q "$F" && sed -i '/ADR-TST-1/d' "$I" && save
expect 'a deleted ADR' 0 "$R" main case -- "! $A/ADR-TST-1"
from single && rm -rf docs
expect 'a working tree without the files at head' 0 "$R" main single -- "$S sections -> pass"

for name in 'Постановка задачи' Контекст Решение Последствия; do
  edit single "$S" "/^## $name/d"
  expect "a missing section $name" 1 "$R" main case -- "$S sections -> FAIL ... $name"
  edit single "$S" "s/^## $name/\`\`\`\`\n\`\`\`\n&\n\`\`\`\`/"
  expect "a section $name only in a code block" 1 "$R" main case -- "$S sections -> FAIL ... $name"
done
edit single "$S" 's/^## Решение/<!--\n&\n-->/'
expect 'a section only in an HTML comment' 1 "$R" main case -- "$S sections -> FAIL ... Решение"
from single && printf '\n## %s\n\nТекст.\n\n### Другое\n' Ограничения Альтернативы Проверка 'Риски и непроверенное' Развёртывание \
  Совместимость Исследование 'Дочерние решения' 'Связанные решения' 'Изменения в ходе работы' Итоги >> "$S" && save
expect 'every optional section of the catalogue' 0 "$R" main case -- "$S sections -> pass"
edit combined "$C" '/^## Постановка задачи/d'
expect 'a combined ADR without Постановка задачи' 1 "$R" main case -- "$C sections -> FAIL ... Постановка задачи"
for heading in '## Постановка задачи' '  ## Постановка задачи'; do
  from combined && printf '\n%s\n\nТекст.\n' "$heading" >> "$K" && save
  expect "a child's ADR with the heading [$heading]" 1 "$R" main case -- "$K sections -> FAIL ... Постановка задачи"
done
table=('| Вариант | Итог | Основание |' '| --- | --- | --- |')
from single && printf '%s\n' '' '## Альтернативы' '' "${table[@]}" '| А | принят | Текст. |' '| Б | отклонён | не указано |' \
  '|В|  отложен  |Текст.|' '| Е \| Ж | принят | Текст. |' '' 'Текст.' '' "${table[@]}" '| Г | отклонён | Текст. |' '' '## Связанные решения' '' "${table[@]}" \
  '| Д | другое | Текст. |' >> "$S" && save
expect 'Альтернативы rows whose Итог is принят, отклонён or отложен' 0 "$R" main case -- "$S sections -> pass"
for line in '| Д | принято | Текст. |' '| Д | отклонен | Текст. |' '| Д |  | Текст. |' '| Д |' '| Д \| принят | другое | Текст. |' \
  '    | Д | другое | Текст. |'; do
  from single && printf '%s\n' '' '## Альтернативы' '' "${table[@]}" '| А | принят | Текст. |' "$line" >> "$S" && save
  expect "the Альтернативы row [$line]" 1 "$R" main case -- "$S sections -> FAIL ... row 2 of Альтернативы"
done
for heading in '## Открытые вопросы' '   ##  Открытые вопросы '; do
  from single && printf '\n%s\n\nТекст.\n' "$heading" >> "$S" && save
  expect "the heading [$heading]" 1 "$R" main case -- "$S sections -> FAIL ... catalogue"
done

for byte in '\000' '\r'; do
  edit single "$S" "/^## Решение/d" && printf "#$byte# Решение\n" >> "$S" && save
  expect "a section heading holding the byte $byte" 1 "$R" main case -- "$S sections -> FAIL ... Решение"
done
from single && git update-index --cacheinfo "120000,$(git rev-parse "single:$S"),$S" && git commit -q -m case
expect 'an ADR that is a symlink' 1 "$R" main case -- "$SD layout -> FAIL" "$S name -> FAIL" "$S header -> FAIL" "$S status -> FAIL" \
  "$S sections -> FAIL"
from single && git update-index --cacheinfo "120000,$(git rev-parse "single:$I"),$I" && git commit -q -m case
expect 'an index that is a symlink' 1 "$R" main case -- 'index acronym -> FAIL' "$FD layout -> FAIL" "$SD layout -> FAIL" \
  "$S name -> FAIL" "$S index row -> FAIL" "$F index row -> FAIL"

for name in Дата Задачи Ответственный; do
  edit single "$S" "/^- $name:/d"
  expect "a missing header field $name" 1 "$R" main case -- "$S header -> FAIL ... $name"
  edit single "$S" "s/^- $name:.*/- $name: /"
  expect "an empty header field $name" 1 "$R" main case -- "$S header -> FAIL ... $name"
done
for change in '/^- Статус:/d' 's/^- Статус:.*/- Статус:/'; do
  edit single "$S" "$change"
  expect "Статус under $change" 1 "$R" main case -- "$S header -> FAIL ... Статус" "$S status -> FAIL"
done
for change in '/^- Pull request:/d' 's/^- Pull request:.*/- Pull request:/'; do
  edit single "$S" "$change"
  expect "Pull request under $change" 1 "$R" main case -- "$S header -> FAIL ... Pull request" "$S name -> FAIL"
done
edit single "$S" 's/^- Pull request:.*/- Pull request: #2/'
expect 'a Pull request field that is not a link' 1 "$R" main case -- "$S name -> FAIL"
edit single "$S" 's/^- Дата:.*//; s/^## Решение/&\n\n- Дата: 2026-01-01/'
expect 'a header field after the first heading' 1 "$R" main case -- "$S header -> FAIL ... Дата"
edit single "$S" 's|^- Дата:|   ## Контекст\n&|'
expect 'header fields after an indented heading' 1 "$R" main case -- "$S header -> FAIL ... Дата" "$S name -> FAIL"
edit single "$S" 's|^- Статус:|- Статус:\n&|'
expect 'an empty Статус before a known one' 1 "$R" main case -- "$S status -> FAIL"
edit single "$S" 's|^- Дата:.*|- Дата:\n- Дата:|'
expect 'an empty header field given twice' 1 "$R" main case -- "$S header -> FAIL ... Дата"

for status in 'На рассмотрении' 'Заменено ADR-TST-1' 'Отменено ADR-TST-1'; do
  edit single "$S" "s/^- Статус:.*/- Статус: $status/"
  expect "the status $status" 0 "$R" main case -- "$S status -> pass"
done
for status in Черновик 'Заменено' 'Заменено ADR-TST-2' 'Отменено ADR-TST-9' 'Заменено ADR-XYZ-1'; do
  edit single "$S" "s/^- Статус:.*/- Статус: $status/"
  expect "the unknown status $status" 1 "$R" main case -- "$S status -> FAIL"
done

from single && git mv "$SD" "$A/ADR-XYZ-2-single" && git mv "$A/ADR-XYZ-2-single/ADR-TST-2-single.md" "$A/ADR-XYZ-2-single/ADR-XYZ-2-single.md" &&
  sed -i 's/ADR-TST-2/ADR-XYZ-2/g' "$I" && save
expect 'a wrong acronym' 1 "$R" main case -- "$A/ADR-XYZ-2-single layout -> FAIL" "$A/ADR-XYZ-2-single/ADR-XYZ-2-single.md name -> FAIL"
from single && git mv "$SD" "$A/ADR-TST-2-" && git mv "$A/ADR-TST-2-/ADR-TST-2-single.md" "$A/ADR-TST-2-/ADR-TST-2-.md" &&
  sed -i '/ADR-TST-2/d' "$I" && save
expect 'a name without words' 1 "$R" main case -- "$A/ADR-TST-2- layout -> FAIL" "$A/ADR-TST-2-/ADR-TST-2-.md name -> FAIL"
edit single "$S" "s|^- Pull request:.*|- Pull request: $(pull 7)|"
expect 'a name whose number differs from the Pull request field' 1 "$R" main case -- "$S name -> FAIL"
from single && git mv "$S" "$A/" && sed -i '/ADR-TST-2/d' "$I" && save
expect 'an ADR directly under docs/adr' 1 "$R" main case -- "$SD.md layout -> FAIL" "$SD.md name -> FAIL"
from single && git mv "$S" "$SD/ADR-TST-2-other.md" && sed -i '/ADR-TST-2/d' "$I" && save
expect 'an ADR whose name differs from its folder' 1 "$R" main case -- "$SD layout -> FAIL" "$SD/ADR-TST-2-other.md name -> FAIL"
from combined && git mv "$K" "$CD/" && save
expect 'a child outside nested/' 1 "$R" main case -- "$CD layout -> FAIL ... ADR-TST-3-child-a.md" \
  "$CD/ADR-TST-3-child-a.md name -> FAIL" "$C children -> FAIL ... ADR-TST-3"

for file in "$A/notes.txt" "$FD/notes.txt" "$FD/ADR-TST-6-second.md" "$FD/README.md" "$FD/nested" "$FD/sub/notes.txt" \
  "$CD/nested/notes.txt" "$CD/nested/README.md" "$CD/nested/sub/notes.txt"; do
  from combined && mkdir -p "${file%/*}" && echo x > "$file" && save
  entry=${file#"$A/"}
  expect "an unchanged file $file" 1 "$R" case case -- "$A/${entry%%/*} layout -> FAIL ... $entry"
done
from combined && git update-index --add --cacheinfo "160000,$(git rev-parse main),$A/ADR-TST-9-module" && git commit -q -m case
expect 'a submodule named as a folder' 1 "$R" main case -- "$A/ADR-TST-9-module layout -> FAIL"

for change in '/^- Родительское решение:/d' 's|](../ADR-TST-4-topic.md)|](ADR-TST-4-topic.md)|' \
  's|](../ADR-TST-4-topic.md)|](../ADR-TST-1-first.md)|' 's|\[ADR-TST-4\](|[ADR-TST-1](|'; do
  edit combined "$K" "$change"
  expect "an unchanged child's parent link under $change" 1 "$R" case case -- "$K parent -> FAIL ... [ADR-TST-4](../ADR-TST-4-topic.md)"
done

edit combined "$C" '/^| \[ADR-TST-3\]/d'
expect 'a child missing from the combined table' 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-3-child-a.md"
expect 'a child missing from an unchanged combined table' 1 "$R" case case -- "$C children -> FAIL ... ADR-TST-3-child-a.md"
edit combined "$C" 's/^## Дочерние решения/## Связанные решения/'
expect 'a table outside the children section' 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-5-child-b.md"
edit combined "$C" 's|^## Дочерние решения|  &|'
expect 'an indented children section' 0 "$R" main case -- "$C children -> pass"
edit combined "$C" "\$a $(row 8 absent nested)"
expect 'a child row whose file is absent' 1 "$R" case case -- "$C children -> FAIL ... ADR-TST-8"
edit combined "$C" "\$a $(row 1 first ../ADR-TST-1-first)"
expect 'a child row whose file is outside nested/' 1 "$R" case case -- "$C children -> FAIL ... ADR-TST-1"
edit combined "$C" "s|$URL/pull/3)|$URL/pull/6)|; s|\[#3\]|[#6]|"
expect "a child row whose pull request differs from the child's field" 1 "$R" case case -- "$C children -> FAIL ... ADR-TST-3"

edit single "$I" '/ADR-TST-2/d'
expect 'an added ADR missing from the index' 1 "$R" main case -- "$S index row -> FAIL"
edit single "$I" '/ADR-TST-1/d'
expect 'an unchanged ADR missing from the index' 1 "$R" main case -- "$F index row -> FAIL"
edit single "$I" '/ADR-TST-1/p'
expect 'an unchanged ADR with two index rows' 1 "$R" main case -- "$F index row -> FAIL ... more than one"
edit single "$I" 's|\[#2\]|[#7]|; s|pull/2)|pull/7)|'
expect "an index row with another pull request's number" 1 "$R" main case -- "$S index row -> FAIL"
edit single "$I" 's/\[ADR-TST-2\]/[ADR-TST-7]/'
expect "an index row with another ADR's ID" 1 "$R" main case -- "$S index row -> FAIL"
edit combined "$I" "\$a $(row 3 child-a ADR-TST-4-topic/nested)"
expect 'an index row for a child' 1 "$R" main case -- 'index rows -> FAIL'
for cell in '[ADR-TST-9](ADR-TST-9-absent/ADR-TST-9-absent.md)' '[ADR-TST-1](ADR-TST-1-first.md)' 'Secret <https://example.invalid/x>'; do
  edit single "$I" "\$a | $cell | x |"
  expect "an unchanged index row whose first cell is $cell" 1 "$R" case case -- 'index rows -> FAIL' "! $cell"
done
from single && git rm -q "$I" && save
expect 'an absent index' 1 "$R" main case -- 'index acronym -> FAIL ... README.md' "$FD layout -> FAIL" "$SD layout -> FAIL" \
  "$S name -> FAIL" "$S index row -> FAIL" "$F index row -> FAIL"
edit single "$I" '/^Акроним:/d'
expect 'a missing acronym line' 1 "$R" main case -- 'index acronym -> FAIL' "$FD layout -> FAIL" "$SD layout -> FAIL" "$S name -> FAIL"
edit single "$I" '/^Акроним:/p'
expect 'a doubled acronym line' 1 "$R" main case -- 'index acronym -> FAIL' "$FD layout -> FAIL" "$SD layout -> FAIL" "$S name -> FAIL"

other() { echo "pull request body -> FAIL ... the first line is not 'ADR: <URL>' with the path of the ADR numbered $1 at its end"; }
absent() { echo "pull request body -> FAIL ... pull request body -> FAIL, $1 is absent at head"; }
for line in 'Text.' '' "$(link "$F")" "ADR: $S" "ADR: $URL/x$S" "ADR: $L" "$(link $A/ADR-TST-9-later.md)" "$(link $A/sub/ADR-TST-9-later.md)" \
  "$(link $A/ADR-tst-9-later/ADR-tst-9-later.md)" "$(link "$A/"'ADR-T$(x)-9-later/ADR-T$(x)-9-later.md')" \
  "$(link $A/ADR-TST-9-later/ADR-TST-9-other.md)" "$(link $A/ADR-TST-9-later/sub/ADR-TST-9-later.md)" "$(link "$L")?q" "x$(link "$L")"; do
  body "$line" "$(link "$S")"
  expect "a body whose first line is [$line]" 1 "$R" main single "$BODY" 2 -- "$(other 2)" '! is absent at head' '! ADR-TST-9'
done
: > "$BODY"
expect 'an empty body' 1 "$R" main single "$BODY" 2 -- "$(other 2)"
for word in $'a\e[31mb' $'a\xe2\x80\xaeb' 'a$(touch${IFS}pwned)' 'a`touch${IFS}pwned`' 'a]b' 'a%0ab' '-a'; do
  body "$(link "$A/ADR-TST-9-$word/ADR-TST-9-$word.md")"
  expect "a linked file name holding $(printf %q "$word")" 1 "$R" main single "$BODY" 9 -- "$(other 9)" '! ADR-TST-9' "! $word"
done
for path in "$A/ADR-XYZ-8-topic/nested/ADR-TST-9-later.md" "$L"; do
  body $'ADR: https://h\e[31m$(touch${IFS}pwned)/'"$path" 'Secret.'
  for number in 2 9; do
    expect "the absent linked ADR $path and the number $number" 1 "$R" main single "$BODY" "$number" -- \
      "$(absent "$path")" '! https:' '! touch' $'! \e' '! Secret.'
  done
done
from main && git rm -q "$I" && save
expect 'an absent linked ADR and an absent index' 1 "$R" main case "$BODY" 9 -- 'index acronym -> FAIL' "$FD layout -> FAIL" \
  "$F index row -> FAIL" "$(absent "$L")"

body "$(link "$S")"
expect 'an approved standalone ADR' 0 --approved "$R" main single "$BODY" 2 -- 'approved ADRs -> pass'
body "$(link "$C")"
expect 'an approved combined ADR and its children' 0 --approved "$R" main combined "$BODY" 4 -- 'approved ADRs -> pass'
for path in "$C" "$K"; do
  edit combined "$path" 's/^- Статус:.*/- Статус: На рассмотрении/'
  expect "the status На рассмотрении in $path without --approved" 0 "$R" main case "$BODY" 4 -- '! approved'
  expect "the status На рассмотрении in $path with --approved" 1 --approved "$R" main case "$BODY" 4 -- "approved ADRs -> FAIL ... $path"
done
body "$(link "$K")"
expect "--approved with a child's number" 1 --approved "$R" main combined "$BODY" 3 -- "approved ADRs -> FAIL ... $K"
body "$(link "$L")"
expect '--approved with the number of no ADR' 1 --approved "$R" main combined "$BODY" 9 -- "$(absent "$L")" 'approved ADRs -> FAIL ... 9'

name=$'$(touch pwned)`touch pwned`]\nadr-check -> pass\n[x]\xe2\x80\xa8.md'
target='ADR-TST-6-a]`touch${IFS}pwned`'
blob=$(printf '%s\n' '- Статус: $(touch pwned)' '- Pull request: a[$(touch pwned)]' \
  '- Родительское решение: [ADR-TST-2](a[`touch${IFS}pwned`])' '## Дочерние решения' \
  "| [ADR-TST-6](nested/$target) | $(pull 6) |" | git hash-object -w --stdin)
from single && echo "| [ADR-TST-6]($target) | $(pull 6) |" >> "$I" && git add "$I"
git update-index --cacheinfo "100644,$blob,$S" && git commit -q -m case
empty=$(git mktree </dev/null)
tree=$({ git ls-tree -z "case:$A"; printf '040000 tree %s\tADR-TST-9-empty\0' "$empty"; printf '100644 blob %s\t%s\0' "$blob" "$name"; } |
  git mktree -z)
tree=$(printf '040000 tree %s\tadr\n' "$tree" | git mktree)
tree=$(printf '040000 tree %s\tdocs\n' "$tree" | git mktree)
hostile=$(git commit-tree -p main -m hostile "$tree")
shown="$A/"'$(touch pwned)`touch pwned`]?adr-check -> pass?[x]???.md'
expect 'an empty folder and a hostile file name, header and rows' 1 "$R" main "$hostile" -- "$A/ADR-TST-9-empty layout -> FAIL" \
  "$shown layout -> FAIL" "$shown name -> FAIL" "$shown header -> FAIL" "$shown status -> FAIL" "$shown sections -> FAIL" \
  "$S name -> FAIL" "$S header -> FAIL" "$S status -> FAIL" "$S sections -> FAIL" "$S children -> FAIL ... ADR-TST-6" \
  'index rows -> FAIL'
verdict=pass
[ -z "$(find "$WORK" -name pwned)" ] || { verdict=FAIL; fails=$((fails + 1)); }
echo "a command in a hostile file name, header or row -> expected not run, $verdict"

body "$(link "$S")"
mkdir "$WORK/plain"
expect 'no arguments' 2 -- 'missing argument ... usage:'
expect 'a missing head' 2 "$R" main -- 'missing argument ... usage:'
expect 'a sixth argument' 2 "$R" main single "$BODY" 2 x -- 'more than five arguments ... usage:'
expect '--approved without a body file and a number' 2 --approved "$R" main single -- '--approved without ... usage:'
expect '--approved with a body file and no number' 2 --approved "$R" main single "$BODY" -- '--approved without ... usage:'
expect 'a number with a leading zero' 2 "$R" main single "$BODY" 02 -- 'body file ... number'
expect 'a body file without a number' 2 "$R" main single "$BODY" -- 'body file ... number'
expect 'a repository that is not one' 2 "$WORK/plain" main single -- 'plain ... not a git repository'
expect 'a base that is not a commit' 2 "$R" nothing single -- 'nothing ... not a commit'
expect 'a head that is not a commit' 2 "$R" main --all -- '--all ... not a commit'
expect 'two commits with no merge base' 2 "$R" unrelated single -- 'merge-base ... none'
expect 'an absent body file' 2 "$R" main single "$WORK/absent.md" 2 -- 'absent.md ... not readable'
expect 'a directory as the body file' 2 "$R" main single "$WORK/plain" 2 -- 'plain ... not readable'

cd "$WORK" || exit 1
echo "fail -> $fails"
[ "$fails" -eq 0 ]
