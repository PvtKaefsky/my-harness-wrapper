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
row() { echo "| [ADR-TST-$1](ADR-TST-$1-$2.md) | $(pull "$1") | 2026-01-01 | Принято | | Тема |"; }
adr() {
  printf '%s\n' "# ADR-TST-$1: тема" '' '- Статус: Принято' '- Дата: 2026-01-01' "- Pull request: $(pull "$1")" \
    '- Задачи: нет' '- Ответственный: t' '' '## Контекст' '' 'Текст.' '' '## Решение' '' '- Решение (агент).' '' \
    '## Последствия' '' 'Текст.' > "$A/ADR-TST-$1-$2.md"
  row "$1" "$2" >> "$I"
}
save() { git add -A && git commit -q -m "${1:-case}"; }
from() { git checkout -q -f -B case "$1"; }
edit() { from "$1" && sed -i "$3" "$2" && save; }
body() { printf '%s\n' "$@" > "$BODY"; }
link() { echo "ADR: $URL/blob/release/topic/$A/$1"; }

expect() {
  local label=$1 want=$2 out got verdict=pass line start part last listed=0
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
      *' -> FAIL'*) listed=$((listed + 1)); grep -F -- "$start, " <<<"$out" | grep -q -F -- "$part" ;;
      *' ... '*) grep -F -- "$start" <<<"$out" | grep -q -F -- "$part" ;;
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

printf '%s\n' '# Записи решений' '' 'Акроним: TST' '' '| Решение | Pull request | Дата | Статус | Родительское решение | О чём |' \
  '| --- | --- | --- | --- | --- | --- |' > "$I"
adr 1 first && save main
git checkout -q -b single && adr 2 single && save single
git checkout -q -b children main && adr 3 child-a && adr 5 child-b && save children
git checkout -q -b combined && adr 4 topic
printf '%s\n' '' '## Дочерние решения' '' '| Решение | Pull request |' '| --- | --- |' "$(row 3 child-a)" "$(row 5 child-b)" >> "$A/ADR-TST-4-topic.md"
sed -i '/^- Статус/a - Родительское решение: [ADR-TST-4](ADR-TST-4-topic.md)' "$A"/ADR-TST-[35]-*.md
save combined
git checkout -q -b ahead main && sed -i 's/^- Статус: .*/- Статус: Черновик/' "$A/ADR-TST-1-first.md" && save ahead
git checkout -q --orphan unrelated && save unrelated
S=$A/ADR-TST-2-single.md
C=$A/ADR-TST-4-topic.md

body "$(link ADR-TST-2-single.md)" '' 'Text.'
expect 'a valid single ADR' 0 "$R" main single "$BODY" 2 -- 'index acronym -> pass' "$S name -> pass" "$S header -> pass" \
  "$S status -> pass" "$S sections -> pass" "$S children -> pass" "$S index row -> pass" \
  "$A/ADR-TST-1-first.md index row -> pass" 'pull request body -> pass' "! $A/ADR-TST-1-first.md name"
expect 'a valid child before its combined ADR' 0 "$R" main children -- "$A/ADR-TST-3-child-a.md children -> pass"
expect 'a valid child with its parent line' 0 "$R" children combined -- "$A/ADR-TST-3-child-a.md name -> pass" "$A/ADR-TST-3-child-a.md children -> pass"
body "$(link ADR-TST-4-topic.md)"
expect 'a valid combined ADR' 0 "$R" main combined "$BODY" 4 -- "$C children -> pass" 'pull request body -> pass'
from single && echo x > code.txt && save
cr=$'\r'
body "$(link ADR-TST-2-single.md)$cr" ''
expect 'a mechanical body with CRLF lines linking its parent' 0 "$R" single case "$BODY" 2 -- 'pull request body -> pass' "! $S name"
expect 'a base that moved after the merge base' 0 "$R" ahead single -- "$S status -> pass" "! $A/ADR-TST-1-first.md status"
from main && git rm -q "$A/ADR-TST-1-first.md" && sed -i '/ADR-TST-1/d' "$I" && save
expect 'a deleted ADR' 0 "$R" main case -- "! $A/ADR-TST-1"
from single && rm -rf docs
expect 'a working tree without the files at head' 0 "$R" main single -- "$S sections -> pass"

for name in Контекст Решение Последствия; do
  edit single "$S" "/^## $name/d"
  expect "a missing section $name" 1 "$R" main case -- "$S sections -> FAIL ... $name"
  edit single "$S" "s/^## $name/\`\`\`\`\n\`\`\`\n&\n\`\`\`\`/"
  expect "a section $name only in a code block" 1 "$R" main case -- "$S sections -> FAIL ... $name"
done
edit single "$S" 's/^## Решение/<!--\n&\n-->/'
expect 'a section only in an HTML comment' 1 "$R" main case -- "$S sections -> FAIL ... Решение"

for byte in '\000' '\r'; do
  edit single "$S" "/^## Решение/d" && printf "#$byte# Решение\n" >> "$S" && save
  expect "a section heading holding the byte $byte" 1 "$R" main case -- "$S sections -> FAIL ... Решение"
done
from single && git update-index --cacheinfo "120000,$(git rev-parse "single:$S"),$S" && git commit -q -m case
expect 'an ADR that is a symlink' 1 "$R" main case -- "$S name -> FAIL" "$S header -> FAIL" "$S status -> FAIL" "$S sections -> FAIL"
from single && git update-index --cacheinfo "120000,$(git rev-parse "single:$I"),$I" && git commit -q -m case
expect 'an index that is a symlink' 1 "$R" main case -- 'index acronym -> FAIL' "$S name -> FAIL" "$S index row -> FAIL" \
  "$A/ADR-TST-1-first.md index row -> FAIL"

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

for status in 'Заменено ADR-TST-1' 'Отменено ADR-TST-1'; do
  edit single "$S" "s/^- Статус:.*/- Статус: $status/"
  expect "the status $status" 0 "$R" main case -- "$S status -> pass"
done
for status in Черновик 'Заменено' 'Заменено ADR-TST-2' 'Отменено ADR-TST-9' 'Заменено ADR-XYZ-1'; do
  edit single "$S" "s/^- Статус:.*/- Статус: $status/"
  expect "the unknown status $status" 1 "$R" main case -- "$S status -> FAIL"
done

from single && git mv "$S" "$A/ADR-XYZ-2-single.md" && sed -i 's/ADR-TST-2/ADR-XYZ-2/g' "$I" && save
expect 'a wrong acronym' 1 "$R" main case -- "$A/ADR-XYZ-2-single.md name -> FAIL"
from single && git mv "$S" "$A/ADR-TST-2-.md" && sed -i 's/ADR-TST-2-single/ADR-TST-2-/' "$I" && save
expect 'a name without words' 1 "$R" main case -- "$A/ADR-TST-2-.md name -> FAIL"
edit single "$S" "s|^- Pull request:.*|- Pull request: $(pull 7)|"
expect 'a name whose number differs from the Pull request field' 1 "$R" main case -- "$S name -> FAIL"
from single && mkdir "$A/sub" && git mv "$S" "$A/sub/" && save
expect 'an ADR in a subdirectory' 1 "$R" main case -- "$A/sub/ADR-TST-2-single.md name -> FAIL" "$A/sub/ADR-TST-2-single.md index row -> FAIL"

edit combined "$C" '/^| \[ADR-TST-3\]/d'
expect 'a child missing from the combined table' 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-3-child-a.md"
edit combined "$C" 's/^## Дочерние решения/## Другое/'
expect 'a table outside the children section' 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-5-child-b.md"
edit combined "$C" "\$a $(row 8 absent)"
expect 'a child row whose file is absent' 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-8-absent.md"
edit combined "$C" "s|$URL/pull/3)|$URL/pull/6)|; s|\[#3\]|[#6]|"
expect "a child row whose pull request differs from the child's field" 1 "$R" main case -- "$C children -> FAIL ... ADR-TST-3"

edit single "$I" '/ADR-TST-2/d'
expect 'an added ADR missing from the index' 1 "$R" main case -- "$S index row -> FAIL"
edit single "$I" '/ADR-TST-1/d'
expect 'an unchanged ADR missing from the index' 1 "$R" main case -- "$A/ADR-TST-1-first.md index row -> FAIL"
edit single "$I" 's|\[#2\]|[#7]|; s|pull/2)|pull/7)|'
expect "an index row with another pull request's number" 1 "$R" main case -- "$S index row -> FAIL"
edit single "$I" 's/\[ADR-TST-2\]/[ADR-TST-7]/'
expect "an index row with another ADR's ID" 1 "$R" main case -- "$S index row -> FAIL"
from single && git rm -q "$I" && save
expect 'an absent index' 1 "$R" main case -- 'index acronym -> FAIL ... README.md' "$S name -> FAIL" "$S index row -> FAIL" \
  "$A/ADR-TST-1-first.md index row -> FAIL"
edit single "$I" '/^Акроним:/d'
expect 'a missing acronym line' 1 "$R" main case -- 'index acronym -> FAIL' "$S name -> FAIL"
edit single "$I" '/^Акроним:/p'
expect 'a doubled acronym line' 1 "$R" main case -- 'index acronym -> FAIL' "$S name -> FAIL"

other() { echo "pull request body -> FAIL ... the first line is not 'ADR: <URL>' with the path of the ADR numbered $1 at its end"; }
absent() { echo "pull request body -> FAIL ... pull request body -> FAIL, $A/$1 is absent at head"; }
for line in 'Text.' '' "$(link ADR-TST-1-first.md)" "ADR: $A/ADR-TST-2-single.md" "ADR: $URL/x$A/ADR-TST-2-single.md" \
  "ADR: $A/ADR-TST-9-later.md" "$(link sub/ADR-TST-9-later.md)" "$(link ADR-TST-9-later.md)?q" "x$(link ADR-TST-9-later.md)"; do
  body "$line" "$(link ADR-TST-2-single.md)"
  expect "a body whose first line is [$line]" 1 "$R" main single "$BODY" 2 -- "$(other 2)" '! is absent at head' '! ADR-TST-9'
done
: > "$BODY"
expect 'an empty body' 1 "$R" main single "$BODY" 2 -- "$(other 2)"
for word in $'a\e[31mb' $'a\xe2\x80\xaeb' 'a$(touch${IFS}pwned)' 'a`touch${IFS}pwned`' 'a]b' 'a%0ab' '-a'; do
  body "$(link "ADR-TST-9-$word.md")"
  expect "a linked file name holding $(printf %q "$word")" 1 "$R" main single "$BODY" 9 -- "$(other 9)" '! ADR-TST-9' "! $word"
done
body $'ADR: https://h\e[31m$(touch${IFS}pwned)/'"$A/ADR-TST-9-later.md" 'Secret.'
expect 'an absent linked ADR after other characters in the URL' 1 "$R" main single "$BODY" 9 -- \
  "$(absent ADR-TST-9-later.md)" '! https:' '! touch' $'! \e' '! Secret.'
for number in 2 9; do
  expect "an absent linked ADR and the number $number" 1 "$R" main single "$BODY" "$number" -- "$(absent ADR-TST-9-later.md)"
done
from main && git rm -q "$I" && save
expect 'an absent linked ADR and an absent index' 1 "$R" main case "$BODY" 9 -- 'index acronym -> FAIL' \
  "$A/ADR-TST-1-first.md index row -> FAIL" "$(absent ADR-TST-9-later.md)"

name=$'$(touch pwned)`touch pwned`]\nadr-check -> pass\n[x]\xe2\x80\xa8.md'
blob=$(printf '%s\n' '- Статус: $(touch pwned)' '- Pull request: a[$(touch pwned)]' \
  '- Родительское решение: [ADR-TST-2](a[`touch${IFS}pwned`])' '## Дочерние решения' \
  "| [ADR-TST-6](a]\`touch\${IFS}pwned\`) | $(pull 6) |" | git hash-object -w --stdin)
tree=$({ git ls-tree -z "single:$A"; printf '100644 blob %s\t%s\0' "$blob" "$name"; } | git mktree -z)
tree=$(printf '040000 tree %s\tadr\n' "$tree" | git mktree)
tree=$(printf '040000 tree %s\tdocs\n' "$tree" | git mktree)
hostile=$(git commit-tree -p main -m hostile "$tree")
shown="$A/"'$(touch pwned)`touch pwned`]?adr-check -> pass?[x]???.md'
expect 'a hostile file name, header and row' 1 "$R" main "$hostile" -- "$shown name -> FAIL" "$shown header -> FAIL" \
  "$shown status -> FAIL" "$shown sections -> FAIL" "$shown children -> FAIL ... ADR-TST-6" "$shown index row -> FAIL"
verdict=pass
[ -z "$(find "$WORK" -name pwned)" ] || { verdict=FAIL; fails=$((fails + 1)); }
echo "a command in a hostile file name, header or row -> expected not run, $verdict"

body "$(link ADR-TST-2-single.md)"
mkdir "$WORK/plain"
expect 'no arguments' 2 -- 'missing argument ... usage:'
expect 'a missing head' 2 "$R" main -- 'missing argument ... usage:'
expect 'a sixth argument' 2 "$R" main single "$BODY" 2 x -- 'more than five arguments ... usage:'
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
