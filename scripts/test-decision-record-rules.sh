#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/config/CLAUDE.md}
RECORDS=$ROOT/plugins/my-harness/skills/decision-records
DELEGATION=$ROOT/plugins/my-harness/skills/task-delegation/SKILL.md
fails=0

sentences() {
  awk '
    function flush() { gsub(/\. /, ".\n", unit); if (unit != "") print unit; unit = "" }
    /^ *(\||#|[-*] |[0-9]+\. |$)/ { flush(); unit = $0; next }
    { sub(/^ +/, ""); unit = unit (unit == "" ? "" : " ") $0 }
    END { flush() }'
}
section() { awk -v h="$2" '/^#+ /{on = ($0 == h)} on' "$1" 2>/dev/null | sentences; }
LANG_SEC=$(section "$PAYLOAD" '## Language')
DOCS=$(section "$PAYLOAD" '## Documentation')
HARNESS=$(section "$PAYLOAD" '## Harness')
GIT=$(section "$PAYLOAD" '## Git workflow')
SKILL=$(sentences < "$RECORDS/SKILL.md")
ORDER=$(section "$RECORDS/SKILL.md" '## Order of work')
CATALOGUE=$(section "$RECORDS/SKILL.md" '## Sections')
STATUSES=$(section "$RECORDS/SKILL.md" '## Statuses')
APPROVAL=$(section "$RECORDS/SKILL.md" '## Approval')
TD_NESTED=$(section "$DELEGATION" '## A nested session')
TD_RECORDS=$(section "$DELEGATION" '### Decision records')
TD_DECOMPOSE=$(section "$DELEGATION" '### 1. Decompose')
TD_PREPARE=$(section "$DELEGATION" '### 2. Prepare')
TD_BRIEF=$(section "$DELEGATION" '### 3. Brief each nested session')
TD_VERIFY=$(section "$DELEGATION" '### 5. Verify each nested pull request')
TD_COMBINED=$(section "$DELEGATION" '### 8. The combined pull request')
TD_APPROVAL=$(section "$DELEGATION" '### 10. Approval of the ADR')
TD_REPORT=$(section "$DELEGATION" '### Report')
TD_SUBAGENT=$(section "$DELEGATION" '### 2. Give each subtask what it owns')
LINK=$(section "$RECORDS/SKILL.md" '## The link line')
TD_ACTIONS=$(section "$DELEGATION" '### Orchestrator actions')
TD_MERGE=$(section "$DELEGATION" '### 7. Merge into the combined branch')
TD_BOUNDS=$(section "$DELEGATION" '### Bounds')
SPEC=$(sentences < "$ROOT/docs/requirements.md")
for s in LANG_SEC DOCS HARNESS GIT SKILL ORDER CATALOGUE STATUSES APPROVAL TD_NESTED TD_RECORDS TD_DECOMPOSE TD_PREPARE TD_BRIEF TD_VERIFY TD_COMBINED TD_APPROVAL TD_REPORT TD_SUBAGENT LINK TD_ACTIONS TD_MERGE TD_BOUNDS SPEC; do
  [ -n "${!s}" ] || { echo "section $s -> absent"; echo "fail -> not run"; exit 1; }
done

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
states() {
  local lines=${!1} phrase
  shift
  for phrase; do
    lines=$(grep -F -- "$phrase" <<<"$lines") || return 1
  done
}
in_order() {
  local text=${!1} phrase
  shift
  for phrase; do
    [[ $text == *"$phrase"* ]] || return 1
    text=${text#*"$phrase"}
  done
}
holds_lines() {
  local file=$1 line
  shift
  for line; do
    [ "$(grep -c -x -F -- "$line" "$file" 2>/dev/null)" = 1 ] || return 1
  done
}
holds_fields() {
  local name
  for name in Статус Дата 'Pull request' Задачи Ответственный 'Родительское решение'; do
    [ "$(grep -c "^- $name: ." "$RECORDS/templates/adr.md" 2>/dev/null)" = 1 ] || return 1
  done
}
operator_nouns() {
  [ -d "$1" ] || { echo "test -d $1 -> no"; return; }
  find "$1" -name '*.md' -exec awk '{ l = $0; gsub(/`[^`]*`/, "", l) }
    l ~ /(П|п)ользовател|(^|[^A-Za-z0-9_])[Uu]ser([^A-Za-z0-9_]|$)/ { print FILENAME ":" FNR ": " $0 }' {} +
}
no_operator_noun() {
  local hits
  hits=$(cd "$ROOT" && operator_nouns docs/adr)
  [ -z "$hits" ] || { echo "$hits"; return 1; }
}
one_acronym_line() { [ "$(grep -c '^Акроним:' "$RECORDS/templates/README.md" 2>/dev/null)" = 1 ]; }
lacks() { [ -s "$1" ] && ! grep -qE -- "$2" "$1"; }
holds_only() { [ "$(sort)" = "$(printf '%s\n' "$@" | sort)" ]; }
first_cells() { sed -n 's/^| `\([^`]*\)` |.*/\1/p' <<<"${!1}"; }

MECHANICAL='one that holds only a version bump, one that only sets an ADR'"'"'s approved status, one that syncs a branch or resolves a conflict, or one that fixes a review, deslop, ponytail or probe finding or what a review comment asks for'
NO_PARENT='A pull request of a mechanical kind with no parent that has or will have an ADR, such as a version bump opened on its own, is not treated as mechanical: it carries its own standalone ADR'
REVIEW_FIX='one a review comment asks for included'
BEFORE_READY='pull request leaves draft or is reported ready'
TEMPLATE_EXCEPTION='creates `docs/adr/` and its index, an exception to the rule that an existing repository gets a template only on the user'"'"'s request'
FOLDERS='`docs/adr/` holds one folder per standalone or combined ADR, with the name of that ADR'"'"'s file without `.md`'
COMBINED_FOLDER='ombined folder holds the combined ADR and a folder `nested/`, which holds the children'"'"'s ADRs, each named after its own pull request'
NO_README='ADR folders and `nested/` carry no `README.md`, an exception to the'
INDEX_LIST='one line, `Акроним: <ACR>`, then lists one row per folder, for its standalone or combined ADR, newest first, with a `Статус` column and no column for a parent'
CHILDREN='hildren are listed only in their combined ADR'"'"'s `Дочерние решения` table, which is the index of `nested/`'
INDEX_ROW='he pull request that adds a standalone or combined ADR adds its index row'
CHILD_ROW='child'"'"'s pull request adds none'
USER_APPROVES='in the session'"'"'s conversation, with requested changes or without'
AFTER_PROBE='fter the probe, or after verification where no probe runs'
ASK_FILE='a copy of the ADR as a Markdown file: the ADR'"'"'s own `.md` file as it reads at the head the approval is asked about, unchanged'
NO_FILE_TOOL='where the session has no tool that sends a file to the user, the message carries the ADR'"'"'s full text instead and says so'
NO_CHILD_SENT='a child'"'"'s ADR is not sent'
NO_FURTHER='carries no ADR of its own, no ponytail pass and no new probe, and may follow the version bump'
READY_TO_MERGE='ready to merge only after that commit and a pass'
SECTIONS=('Постановка задачи' Контекст Ограничения Решение Последствия Альтернативы 'Изменения в ходе работы' Итоги Проверка 'Риски и непроверенное' Развёртывание Совместимость Исследование 'Дочерние решения' 'Связанные решения')
AFTER_MERGE='fter its merge into the default branch, an ADR changes only in its `Статус` line'
COMBINED_NAME='The combined ADR takes the combined pull request'"'"'s number and the combined branch'"'"'s words'
RECORDS_ONLY='records decisions, the evidence behind them and their sources, and no account of a session'"'"'s working process'
TASK_SET='the task as it was set at its start, its goal, scope and known constraints, paraphrased from the issue and the task with links to them'
BASIS='`Основание` gives the evidence or the stated reason with its source, or `не указано` where no reason was given; no reason is invented'
REPLACED='decision replaced during the task stays as a row whose `Итог` is `отклонён` and whose `Основание` names what replaced it'
CHANGED='here the scope, a constraint or a decision changed after the task began, changes the user requested at approval included'
BY_TOPIC='organised by topic, not by the order of events'
ON_ITS_OWN='reads on its own, without the conversation or the task prompt'
NO_EMPTY='no empty field, no empty section, and nothing repeated across sections'
BY_LOGIN='by the login its `Ответственный` field holds, in backticks, as in `` `PvtKaefsky` ``, and never as `пользователь`, `user` or another noun for that person'
ROLE_LOGIN='utside the sections worded without a name, a mention of the role of the person who runs the harness in general, where no particular person is meant, takes the login as well, and no other noun or descriptive phrase stands for that person'
LOGIN_SOURCE='`HARNESS_ASSIGNEE`, or, where that variable is unset or empty, the login the session asks for'
EXISTING_LOGIN='n existing ADR takes the login in its own `Ответственный` field'
NO_NAME='`Изменения в ходе работы`, and `Решение` where it states who made a decision, are worded without a name'
OTHER_ROLE='mention of that person in another role, such as who approves or who deploys, takes the login'
QUOTED='quoted word stays as quoted: `пользователь` in backticks, as the name of a rejected decision mark or as a word a check or a grader searches for, is not a mention of the person'
ADR_TEMPLATE=$(cat "$RECORDS/templates/adr.md" 2>/dev/null)

check 'payload: an ADR is Russian, and a repository keeps its own convention' states LANG_SEC 'headings and prose are Russian in every repository' 'its own ADR convention'
check 'payload: descriptions, commits and code stay English' states LANG_SEC 'commits and code stay' 'English'
check 'payload: an ADR may record reasoning' states DOCS 'ADR' 'why' 'pull request'"'"'s change was made'
check 'payload: every pull request but a mechanical one carries an ADR' states DOCS 'very pull request a session opens carries its own ADR' 'mechanical' "$MECHANICAL"
check 'payload: a mechanical kind with no parent carries its own ADR' states DOCS "$NO_PARENT"
check 'payload: the combined ADR replaces its pull request'"'"'s own' states DOCS 'combined ADR' 'pull request' 'carries' 'in place of'
check 'payload: a fix updates an unmerged ADR' states DOCS 'A fix that changes a' 'not merged into the default branch' "$REVIEW_FIX" 'updates that ADR in the same pull request'
check 'payload: no earlier pull request gets an ADR' states DOCS 'rules cover pull requests opened after' 'no earlier pull request gets an ADR'
check 'payload: the skill holds the templates and the catalogue' states DOCS 'templates' 'the section catalogue' '`my-harness:decision-records`'
check 'payload: an ADR rule that cannot be met stops and asks' states DOCS 'Where an ADR rule cannot be met, as where' 'the session stops and asks, and an open pull request stays a draft'
check 'payload: the ID, the file name and the words' states DOCS 'ID is `ADR-<ACR>-<n>`' 'file is named `ADR-<ACR>-<n>-<words>.md`' '`<words>` the words of' 'pull request'"'"'s branch'
check 'payload: one folder per standalone or combined ADR' states DOCS "$FOLDERS"
check 'payload: a standalone folder holds its one ADR' states DOCS 'tandalone folder holds its one ADR'
check 'payload: a combined folder and nested/' states DOCS "$COMBINED_FOLDER"
check 'payload: no README.md in the folders' states DOCS "$NO_README" 'ule that every documentation directory has one'
check 'payload: the combined ADR is named from the combined pull request' states DOCS 'The combined ADR takes' 'the combined pull request'
check 'payload: the index' states DOCS '`docs/adr/README.md` declares the acronym on '"$INDEX_LIST"
check 'payload: the index is a log' states DOCS 't is a log, exempt from the' 'ten-entry'
check 'payload: children are listed only in their combined ADR' states DOCS "$CHILDREN"
check 'payload: a standalone or combined ADR adds its index row' states DOCS "$INDEX_ROW"
check 'payload: a child adds no index row' states DOCS "$CHILD_ROW"
check 'payload: the first ADR creates the directory' states DOCS "$TEMPLATE_EXCEPTION"
check 'payload: a repository keeps its own ADR convention' states DOCS 'repository with its own ADR convention keeps it'
check 'payload: the first status' states DOCS '`На рассмотрении` from its first commit' '`Принято` once' 'approved'
check 'payload: who approves a standalone or combined ADR' states DOCS 'he user approves a standalone or combined ADR' "$USER_APPROVES"
check 'payload: who approves a child' states DOCS 'he orchestrator approves a child'"'"'s ADR by verifying and merging the child'"'"'s pull request'
check 'payload: the combined-ADR part sets each child to Принято' states DOCS 'combined ADR' 'sets the `Статус` of every merged child'"'"'s ADR to `Принято`'
check 'payload: when the approval is asked for' states DOCS "$AFTER_PROBE" 'the orchestrator, or the session on the subagent path, asks the user'
check 'payload: the approval ask comes with the ADR file' states DOCS "$ASK_FILE" "$NO_FILE_TOOL" "$NO_CHILD_SENT"
check 'payload: a change the user requests' states DOCS 'ach change the user requests there goes through a nested session and the review gate and updates the ADR' 'then the probe, where one ran, runs again' 'asked for again'
check 'payload: the status-only commit' states DOCS 'n approval, one nested session, or the session itself on the subagent path, makes a commit that sets `Принято`' '`Статус` line' 'the `Статус` cell of its index row' 'changes nothing else'
check 'payload: what the status-only commit skips' states DOCS "That commit $NO_FURTHER"
check 'payload: the approved check before ready to merge' states DOCS "$READY_TO_MERGE" '`scripts/adr-check.sh --approved`' 'on the new head' 'the pull request'"'"'s body and number'
check 'payload: no question in an ADR, and its answer enters Решение' states DOCS 'n ADR holds no question: the session asks each one in its conversation with the user before its '"$BEFORE_READY"', and the answer enters `Решение` as a decision'
check 'payload: no maker is named in Решение' states DOCS '`Решение` lists an ADR'"'"'s decisions without naming who made each'
check 'payload: the operator is named by the login' states DOCS "n ADR names the person who runs the harness $BY_LOGIN"
check 'payload: a general mention of the role takes the login' states DOCS "$ROLE_LOGIN"
check 'payload: where the login comes from' states DOCS "$LOGIN_SOURCE" "$EXISTING_LOGIN"
check 'payload: worded without a name, and another role takes the login' states DOCS "$NO_NAME" "$OTHER_ROLE"
check 'payload: a quoted word stays' states DOCS "$QUOTED"
check 'payload: what an ADR records' states DOCS "n ADR $RECORDS_ONLY"
check 'payload: Постановка задачи is not in a child'"'"'s ADR' states DOCS 'standalone or combined ADR has `Постановка задачи`, and a child'"'"'s ADR does not'
check 'payload: what Постановка задачи states' states DOCS "$TASK_SET" 'is not rewritten to match the outcome'
check 'payload: the columns and outcomes of Альтернативы' states DOCS '`Альтернативы` is a table with the columns `Вариант`, `Итог` and `Основание`' 'each `Итог` is `принят`, `отклонён` or `отложен`'
check 'payload: Основание' states DOCS "$BASIS"
check 'payload: a rejected or replaced option stays' states DOCS 'significant rejected option stays in `Альтернативы`' "$REPLACED"
check 'payload: Изменения в ходе работы' states DOCS "$CHANGED" '`Изменения в ходе работы` records each change in a table with the columns `Изменение` and `Что оно поменяло в решении`, and names no one'
check 'payload: Итоги' states DOCS 'here the work established a result, a standalone or combined ADR has `Итоги`, a table with the columns `Результат`, `Подтверждение` and `Источник`' 'what was not verified goes under `Риски и непроверенное`' 'follow-up work appears in `Итоги` only as links to registered issues'
check 'payload: by topic, and read on its own' states DOCS "$BY_TOPIC" "$ON_ITS_OWN"
check 'payload: facts with sources, apart from conclusions' states DOCS 'observed facts, each with its source as a link, a command or a run, apart from the conclusions drawn from them'
check 'payload: tables and prose' states DOCS 'uses tables to compare, classify or report results, and states the logic of a decision in prose'
check 'payload: nothing empty or repeated' states DOCS "$NO_EMPTY"
check 'payload: the other two statuses' states DOCS 'other statuses are `Заменено ADR-<ACR>-<n>` and `Отменено ADR-<ACR>-<n>`' 'another ADR'"'"'s number'
check 'payload: a merged ADR changes only in its status' states DOCS "$AFTER_MERGE, which a later ADR's pull request sets"
check 'payload: a fix to a merged ADR carries its own' states DOCS "$AFTER_MERGE" 'fix that changes a decision recorded' 'carries its own ADR' 'even where' 'would be mechanical'
check 'payload: the skill trigger' states HARNESS 'by name' '`my-harness:decision-records`' "before a $BEFORE_READY, and when a fix changes a recorded decision" '`my-harness:edit-russian-technical-text`' 'ADR prose'
check 'payload: the first line and the mechanical link' states GIT 'first line is `ADR: <URL>`, the URL of its ADR'"'"'s path, as the source of truth for why the change was made' 'on the working branch, which holds the ADR, until the ADR is approved, and on the pull request'"'"'s base branch from its approval on' 'a mechanical pull request links the ADR of its parent' 'on the branch that holds that ADR'
check 'payload: the skill sets the branches and the switch' states GIT '`my-harness:decision-records` sets each branch, when the line switches and who switches it'
check 'payload: the first line names the head branch' states GIT 'then sets the description'"'"'s first line to the ADR'"'"'s path on its own head branch'
check 'payload: the switch on approval' states DOCS 'After that commit and before the check below, the session that asked for the approval switches the description'"'"'s first line to the pull request'"'"'s base branch'
check 'payload: the switch after a child merges' states DOCS 'approves a child'"'"'s ADR by verifying and merging the child'"'"'s pull request, switches that pull request'"'"'s first line to its base branch right after the merge'
check 'payload: the orchestrator may switch the line' states HARNESS 'switching a pull request description'"'"'s first line to its base branch on its ADR'"'"'s approval'
check 'spec: the working branch and the target branch' states SPEC 'for a pull request that carries the ADR, the URL names the working branch, its own head branch, until the ADR is approved, and on approval it names the target branch'
check 'spec: a mechanical pull request'"'"'s branch' states SPEC 'mechanical pull request links its parent'"'"'s ADR on the working branch' 'its line does not switch on approval'
check 'spec: who switches the line, and when' states SPEC 'the session that asks for its approval switches' 'after the commit that sets `Принято` and before the check with `--approved`' 'the orchestrator switches the child'"'"'s pull request'"'"'s line' 'right after it merges that pull request'
check 'payload: the order of work' states GIT 'For a pull request with its own ADR, the session pushes its first commit, opens the pull request as a draft, commits the ADR under the pull request'"'"'s number, then sets the' 'first line'
check 'payload: the check runs before ready' states GIT 'he session runs `scripts/adr-check.sh`' "$BEFORE_READY"
check 'payload: where the check is not run' states GIT 'not run in a repository with its own ADR convention'
check 'payload: the line for an ADR not yet written' states GIT 'will have an ADR that is not yet at' 'the first line links the path that ADR will have' 'is added once' 'not open yet'
check 'payload: the check for an ADR not yet written' states GIT 'run without a body and a number, and is not run where `docs/adr/README.md` is not at' 'head either'
check 'payload: the empty commit and the draft before the first brief' states GIT 'he orchestrator creates the combined branch with one empty commit, which changes no file, and opens the combined pull request as a draft before the first brief'

check 'skill: the triggers' states SKILL "before a $BEFORE_READY" 'when a fix changes a recorded decision' 'question about code'
check 'skill: every pull request but a mechanical one carries an ADR' states SKILL 'Every pull request a session opens carries its own ADR, except a mechanical one'
check 'skill: the mechanical pull requests' states SKILL 'mechanical' "$MECHANICAL"
check 'skill: a mechanical kind with no parent carries its own ADR' states SKILL "$NO_PARENT"
check 'skill: a fix updates an unmerged ADR' states SKILL 'A fix that changes a recorded decision' "$REVIEW_FIX" 'updates that ADR in the same pull request' 'unless' 'merged into the default branch'
check 'skill: a fix to a merged ADR carries its own' states SKILL 'A fix that changes a decision' 'carries its own ADR' 'even where' 'would be mechanical'
check 'skill: the rules cover later pull requests' states SKILL 'rules cover pull requests opened after they merge'
check 'skill: no earlier pull request gets an ADR' states SKILL 'o earlier pull request gets an ADR'
check 'skill: a repository keeps its own ADR convention' states SKILL 'repository with its own ADR convention keeps it'
check 'skill: an ADR rule that cannot be met stops and asks' states SKILL 'Where an ADR rule cannot be met, as where the check cannot run, the session stops and asks, and an open pull request stays a draft'
check 'skill: an ADR is Russian' states SKILL 'headings and prose are Russian in every repository, an exception to the Language rule for repository files'
check 'skill: bodies, commits and code stay English' states SKILL 'ull request bodies, commits and code stay English'
check 'skill: the Russian text skill' states SKILL '`my-harness:edit-russian-technical-text`' 'prose'
check 'skill: the order of work' in_order ORDER 'ush' 'first commit' 'open' 'the pull request as a draft' 'row at the top' 'ommit' 'body'"'"'s first line' 'un the check' 'out of draft'
check 'skill: each question is asked before the pull request leaves draft' in_order ORDER 'sk the user each question' 'out of draft'
check 'skill: the ID' states SKILL 'ID is `ADR-<ACR>-<n>`'
check 'skill: the file name' states SKILL 'file is named `ADR-<ACR>-<n>-<words>.md`' '`<words>`' 'the words of the pull request'"'"'s branch'
check 'skill: one folder per standalone or combined ADR' states SKILL "$FOLDERS"
check 'skill: a standalone folder holds its one ADR' states SKILL 'tandalone folder holds its one ADR'
check 'skill: a combined folder and nested/' states SKILL "$COMBINED_FOLDER"
check 'skill: no README.md in the folders' states SKILL "$NO_README" 'ule that every documentation directory has one'
check 'skill: the path of a standalone or combined ADR' states SKILL '| Standalone or combined |' '`docs/adr/<folder>/<folder>.md`'
check 'skill: the path of a child'"'"'s ADR' states SKILL '| A child'"'"'s |' '`docs/adr/<folder>/nested/<child>.md`'
check 'skill: the combined ADR'"'"'s name' states SKILL "$COMBINED_NAME"
check 'skill: the index' states SKILL '`docs/adr/README.md`' "$INDEX_LIST"
check 'skill: the index is a log' states SKILL 't is a log, exempt from the Documentation rule'"'"'s ten-entry cap'
check 'skill: children are listed only in their combined ADR' states SKILL "$CHILDREN"
check 'skill: a standalone or combined ADR adds its index row' states SKILL "$INDEX_ROW"
check 'skill: a child adds no index row' states SKILL "$CHILD_ROW"
check 'skill: the first ADR creates the directory' states SKILL "$TEMPLATE_EXCEPTION"
check 'skill: the acronym of several words' states SKILL 'the first letter of each word of the repository'"'"'s name, split on `-`, `_` and `.`, in upper case'
check 'skill: the acronym of one word' states SKILL 'one-word name' 'first three letters in upper case'
check 'skill: the acronym examples' states SKILL '`my-harness-wrapper` gives `MHW`' '`rfcs` gives `RFC`'
check 'skill: later ADRs take the acronym from the index' states SKILL 'very later ADR takes it from the index, so a renamed repository keeps its IDs'
check 'skill: the acronyms of attached repositories' states SKILL 'here other repositories of the project are attached to the session, the session writing' 'first ADR reads' 'acronyms' 'declare'
check 'skill: an acronym clash' states SKILL 'n a clash' 'stops and asks'
check 'skill: the user confirms the acronym' states SKILL 'therwise its reply names the acronym for the user to confirm'
check 'skill: the header form' states SKILL 'a line `- <field>: <value>` before the first `##` heading'
for name in Статус Дата 'Pull request' Задачи Ответственный 'Родительское решение'; do
  check "skill: the header field $name" states SKILL "| \`$name\` |"
done
check 'skill: no issue is нет' states SKILL '| `Задачи` |' '`нет` where there is no'
check 'skill: the responsible login' states SKILL '| `Ответственный` |' 'he `HARNESS_ASSIGNEE` login'
check 'skill: only a child has a parent field, from its first commit' states SKILL '| `Родительское решение` | `[ADR-<ACR>-<n>](../ADR-<ACR>-<n>-<words>.md)`, the combined ADR'"'"'s' 'a child'"'"'s ADR only' 'from its first commit'
for name in Контекст Решение Последствия; do
  check "skill: the required section $name" states SKILL "| \`$name\` | Always"
done
check 'skill: the section Ограничения' states SKILL '| `Ограничения` |' 'here a constraint fixes the decision'
check 'skill: the section Альтернативы' states SKILL '| `Альтернативы` |' 'here more than one shape was considered, including each prompt default with its alternative'
check 'skill: the section Проверка' states SKILL '| `Проверка` |' 'or a measured claim' 'as the Claims rule requires'
check 'skill: the section Риски и непроверенное' states SKILL '| `Риски и непроверенное` |' 'or what was not checked'
check 'skill: the section Развёртывание' states SKILL '| `Развёртывание` |' 'the user' 'steps'
check 'skill: the section Совместимость' states SKILL '| `Совместимость` |' 'or a `BREAKING CHANGE`'
check 'skill: the section Исследование' states SKILL '| `Исследование` |' 'or the `HYP-<n>` and' 'its records'
check 'skill: the section Дочерние решения' states SKILL '| `Дочерние решения` |' 'n the combined ADR only' 'one table row per child' '[ADR-<ACR>-<n>](nested/<child>.md)' '[#<n>](<pull request URL>)' 'each with the child'"'"'s number'
check 'skill: the section Связанные решения' states SKILL '| `Связанные решения` |' 'ptional'
check 'skill: one section has no trigger' [ "$(grep -c '| Optional' <<<"$CATALOGUE")" = 1 ]
check 'skill: the catalogue holds its sections and no other' holds_only "${SECTIONS[@]}" < <(first_cells CATALOGUE)
check 'skill: the catalogue says it holds no other section' states CATALOGUE 'he catalogue holds' 'and no other'
check 'skill: no question in an ADR' states CATALOGUE 'n ADR holds no question'
check 'skill: a question is asked in the conversation, and its answer enters Решение' states CATALOGUE 'he session asks each one in its conversation with the user before its '"$BEFORE_READY" 'the answer enters `Решение` as a decision'
check 'skill: no maker is named in Решение' states CATALOGUE '| `Решение` |' 'without naming who made it'
check 'skill: the section Постановка задачи' states CATALOGUE '| `Постановка задачи` | In every standalone or combined ADR, and never in a child'"'"'s' "$TASK_SET" 'not rewritten to match the outcome'
check 'skill: the section Изменения в ходе работы' states CATALOGUE '| `Изменения в ходе работы` |' "$CHANGED" 'names no one'
check 'skill: the section Итоги' states CATALOGUE '| `Итоги` | In a standalone or combined ADR, where the work established a result'
check 'skill: what an ADR records' states SKILL "n ADR $RECORDS_ONLY"
check 'skill: the columns and outcomes of Альтернативы' states SKILL '| `Альтернативы` | `Вариант`, `Итог`, `Основание` |' '`Итог` is `принят`, `отклонён` or `отложен`'
check 'skill: Основание' states SKILL "$BASIS"
check 'skill: a rejected or replaced option stays' states SKILL 'significant rejected option stays'
check 'skill: a replaced decision stays as a row' states SKILL "$REPLACED"
check 'skill: Изменения в ходе работы' states SKILL '| `Изменения в ходе работы` | `Изменение`, `Что оно поменяло в решении` |' 'names no one'
check 'skill: the columns of Итоги and what is not verified' states SKILL '| `Итоги` | `Результат`, `Подтверждение`, `Источник` |' 'not verified goes under `Риски и непроверенное`'
check 'skill: follow-up work only as issue links' states SKILL 'ollow-up work appears only as links to registered issues'
check 'skill: by topic' states SKILL "$BY_TOPIC"
check 'skill: read on its own' states SKILL "$ON_ITS_OWN"
check 'skill: facts with sources, apart from conclusions' states SKILL 'observed fact carries its source, as a link, a command or a run, and stays apart from the conclusions drawn from it'
check 'skill: tables and prose' states SKILL 'ables compare, classify or report results, and prose states the logic of a decision'
check 'skill: nothing empty or repeated' states SKILL "$NO_EMPTY"
check 'skill: no decision mark' lacks "$RECORDS/SKILL.md" '\((пользователь|агент)\)|агент'
check 'skill: the operator is named by the login' states SKILL "n ADR names the person who runs the harness $BY_LOGIN"
check 'skill: a general mention of the role takes the login' states SKILL "$ROLE_LOGIN"
check 'skill: where a new ADR'"'"'s login comes from' states SKILL "$LOGIN_SOURCE"
check 'skill: an existing ADR'"'"'s login' states SKILL "$EXISTING_LOGIN"
check 'skill: worded without a name' states SKILL "$NO_NAME"
check 'skill: another role takes the login' states SKILL "$OTHER_ROLE"
check 'skill: a quoted word stays' states SKILL "$QUOTED"
check 'skill: Развёртывание names the login' states CATALOGUE '| `Развёртывание` |' 'by the `Ответственный` login'
check 'skill: a requested change names no one' states APPROVAL 'ach change the user requests' '`Изменения в ходе работы`' 'names no one'
check 'skill: no model name and no session link' states SKILL 'n ADR carries no model name and no session link'
check 'skill: the four statuses and no other' holds_only 'На рассмотрении' Принято 'Заменено ADR-<ACR>-<n>' 'Отменено ADR-<ACR>-<n>' < <(first_cells STATUSES)
check 'skill: the first status' states STATUSES '| `На рассмотрении` |' 'from the ADR'"'"'s first commit'
check 'skill: the status Принято' states STATUSES '| `Принято` | Approved'
check 'skill: who approves a standalone or combined ADR' states APPROVAL '| Standalone or combined | The user' "$USER_APPROVES"
check 'skill: who approves a child, and who sets its status' states APPROVAL '| A child'"'"'s | The orchestrator, by verifying and merging the child'"'"'s pull request, after which it switches that pull request'"'"'s link line | The combined-ADR part' 'every merged child'"'"'s ADR'
check 'skill: when the approval is asked for' states APPROVAL "$AFTER_PROBE" 'ask the user to approve the ADR'
check 'skill: the approval ask comes with the ADR file' states APPROVAL "$ASK_FILE" "$NO_FILE_TOOL"
check 'skill: a change the user requests' states APPROVAL 'ach change the user requests' 'the review gate' 'update the ADR'
check 'skill: the probe and the question again' states APPROVAL 'probe again' 'where one ran' 'ask again'
check 'skill: the status-only commit' states APPROVAL 'n approval' 'a commit that sets `Принято`' '`Статус` line' '`Статус` cell of its index row' 'changes nothing else'
check 'skill: what the status-only commit skips' states APPROVAL "It $NO_FURTHER"
check 'skill: the approved check on the new head' states APPROVAL 'n the new head' '`--approved`'
check 'skill: ready to merge' states APPROVAL "$READY_TO_MERGE"
check 'skill: the status Заменено' states SKILL '| `Заменено ADR-<ACR>-<n>` | Replaced by'
check 'skill: the status Отменено' states SKILL '| `Отменено ADR-<ACR>-<n>` | Cancelled by'
check 'skill: a merged ADR changes only in its status' states SKILL "$AFTER_MERGE"
check 'skill: a later ADR sets the status' states SKILL ' later ADR'"'"'s pull request sets'
check 'skill: the body links the ADR' states SKILL 'body links' 'ADR as the source of truth for why the change was made'
check 'skill: the first line' states LINK 'ts first line is `ADR: <URL>`, the URL of the ADR'"'"'s path on a branch'
check 'skill: the working branch until approval' states LINK 'Until its ADR is approved, a pull request that carries the ADR links it on the working branch, its own head branch'
check 'skill: the target branch on approval' states LINK 'On approval, the line names the target branch, the pull request'"'"'s base'
check 'skill: the link answers 404 until the merge' states LINK 'Between approval and the merge' 'answers 404 until the merge'
check 'skill: when a standalone or combined line switches' states LINK 'for a standalone or combined ADR, after the commit that sets `Принято` and before the check with `--approved`, by the session that asks for the approval'
check 'skill: when a child'"'"'s line switches' states LINK 'for a child'"'"'s ADR, right after the orchestrator merges the child'"'"'s pull request, by the orchestrator'
check 'skill: a mechanical pull request links its parent'"'"'s ADR' states LINK ' mechanical pull request links its parent'"'"'s ADR on the working branch, the branch that holds that ADR when the line is set: its base branch where the ADR is there already, otherwise the head branch of the pull request that carries it'
check 'skill: a mechanical line does not switch' states LINK 'Its line does not switch on approval'
check 'skill: the approval step switches the line' in_order APPROVAL 'a commit that sets `Принято`' 'Switch the body'"'"'s first line to the target branch' 'run the check with `--approved`'
check 'skill: the line for an ADR not yet written' states SKILL 'Where the parent will have an ADR that is not yet at' 'line links the path that ADR will have'
check 'skill: the line where the parent is not open' states SKILL 'here the parent pull request is not open yet, the line is added once it opens'
check 'skill: the combined-ADR part'"'"'s link' states SKILL 'combined' 'part'"'"'s' 'pull request carries' 'in place of' 'and its body links'
check 'skill: the check runs before ready' states SKILL "efore a $BEFORE_READY" 'he session' 'runs'
check 'skill: the check'"'"'s usage' states SKILL 'scripts/adr-check.sh [--approved] <repo> <base> <head> [<pr body file> <pr number>]'
check 'skill: the run with its own ADR' states SKILL '| With its own ADR |' 'ith the body and its own number'
check 'skill: the run for a mechanical pull request' states SKILL '| Mechanical |' 'ith the body and its parent'"'"'s number'
check 'skill: the run for the combined-ADR part' states SKILL '| The combined-ADR part'"'"'s |' 'ith the body and the combined pull request'"'"'s number'
check 'skill: the run for an ADR not yet written' states SKILL 'parent will have an ADR that is not yet at its head' 'ithout a body and a number' 'not run where `docs/adr/README.md` is not at its head either'
check 'skill: the run on the approval commit' states SKILL '| With a standalone or combined ADR' '`--approved`, the body and its own number'
check 'skill: no run under another convention' states SKILL '| In a repository with its own ADR convention | Not run |'
check 'skill: the exit codes' states SKILL 'Exit 0 is a pass, 1 a failed check, and 2 a check that did not run'
check 'skill: exit 2 is corrected and rerun first' states SKILL ' 2, the session' 'corrects the cause' 'and runs' 'again' 'stops and asks'
check 'skill: scientific decisions are the researcher'"'"'s' states SKILL 'cientific decisions are the researcher'"'"'s'
check 'skill: no research record is duplicated' states SKILL 'n ADR' 'record' 'duplicates no'
check 'skill: an ADR links its sources' states SKILL 'n ADR links its sources'
check 'skill: no source text is copied' states SKILL 'copies no attached document or tracker text, under the Attached documents rule'

check 'template: the catalogue'"'"'s sections and no other' holds_only "${SECTIONS[@]}" < <(sed -n 's/^## //p' "$RECORDS/templates/adr.md")
check 'template: the table header rows' holds_lines "$RECORDS/templates/adr.md" '| Вариант | Итог | Основание |' '| Изменение | Что оно поменяло в решении |' '| Результат | Подтверждение | Источник |'
check 'template: each header row under its section' in_order ADR_TEMPLATE '## Альтернативы' '| Вариант | Итог | Основание |' '## Изменения в ходе работы' '| Изменение | Что оно поменяло в решении |' '## Итоги' '| Результат | Подтверждение | Источник |' '## Проверка'
check 'template: the header fields' holds_fields
check 'template: the first status' holds_lines "$RECORDS/templates/adr.md" '- Статус: На рассмотрении'
check 'template: the parent link' grep -qE '^- Родительское решение: .*\]\(\.\./' "$RECORDS/templates/adr.md"
check 'template: the child row' grep -qE '^\| \[ADR-[^]]+\]\(nested/[^)]+\) \| \[#[^]]+\]\([^)]+\) \|' "$RECORDS/templates/adr.md"
check 'template: no decision mark' lacks "$RECORDS/templates/adr.md" '\(<?(пользователь|агент)'
check 'template: Развёртывание names the login' in_order ADR_TEMPLATE '## Развёртывание' '`<логин ответственного>`' '## Совместимость'
check 'template: no noun for the operator' lacks "$RECORDS/templates/adr.md" '(П|п)ользовател'
check 'template: one acronym line' one_acronym_line
check 'template: the index columns' grep -qE '^\| Решение \| Pull request \|.* Статус \|' "$RECORDS/templates/README.md"
check 'template: no parent column' lacks "$RECORDS/templates/README.md" '[Рр]одител'
check 'template: the index row' grep -qE '^\| \[ADR-[^]]+\]\([^/)]+/[^/)]+\) \| \[#[^]]+\]\([^)]+\) \|.* На рассмотрении \|' "$RECORDS/templates/README.md"

check 'delegation: a repository keeps its own ADR convention' states TD_RECORDS 'repository with its own ADR convention keeps it'
check 'delegation: the check'"'"'s usage' states TD_RECORDS '`scripts/adr-check.sh [--approved] <repo> <base> <head> [<pr body file> <pr number>]`'
check 'delegation: no run under another convention' states TD_RECORDS 'in a repository with its own ADR convention | none |'
check 'delegation: the run for the combined-ADR part' states TD_RECORDS '| The combined-ADR part'"'"'s | with its body and the combined pull request'"'"'s number |'
check 'delegation: the run with its own ADR' states TD_RECORDS 'with its own ADR' '| with its body and its own number |'
check 'delegation: the run for an ADR not yet written' states TD_RECORDS 'mechanical' 'parent will have an ADR that is not yet at its head | without a body and a number' '`docs/adr/README.md` is not at its head either |'
check 'delegation: the run for a mechanical pull request' states TD_RECORDS 'mechanical' '| with its body and its parent'"'"'s number |'
check 'delegation: exit 0' states TD_RECORDS '| 0 | the check passes |'
check 'delegation: exit 1' states TD_RECORDS '| 1 | the check fails |'
check 'delegation: exit 2 is corrected and rerun first' states TD_RECORDS '| 2 | the check did not run: correct the cause it prints and run it again' 'stop and ask'
check 'delegation: a fix updates an unmerged ADR' states TD_RECORDS 'A fix that changes a' 'not merged into the default branch updates that ADR in the same pull request' "$REVIEW_FIX"
check 'delegation: a fix to a merged ADR carries its own' states TD_RECORDS 'A fix that changes' 'merged' 'carries its own ADR' 'even where' 'would be mechanical'
check 'delegation: the line where the parent is not open' states TD_RECORDS 'mechanical pull request' 'parent' 'not open yet' 'once'
check 'delegation: a nested session writes no question into its ADR' states TD_NESTED 'no question into its ADR'
check 'delegation: a nested session'"'"'s question and its answer' states TD_NESTED "before its $BEFORE_READY" 'enters `Решение` as a decision'
check 'delegation: the orchestrator asks each question' states TD_RECORDS 'he orchestrator asks the user, in its conversation, each question'
check 'delegation: each part owns its ADR' states TD_DECOMPOSE 'Each' 'that is not mechanical' 'owns its ADR'
check 'delegation: a child adds no index row' states TD_DECOMPOSE 'row in `docs/adr/README.md`' 'a child adds none'
check 'delegation: when the combined-ADR part runs' states TD_DECOMPOSE 'major change' 'combined ADR' 'nested session' 'every other part' 'documentation session' 'starts after' 'merges before the version bump'
check 'delegation: what the combined-ADR part owns' states TD_DECOMPOSE 'owns the combined ADR, its index row, and the `Статус` line in each child'"'"'s ADR'
check 'delegation: who approves a child, and who sets its status' states TD_DECOMPOSE 'he orchestrator approves a child'"'"'s ADR by verifying and merging its pull request' 'the part sets the `Статус` of every merged child'"'"'s ADR to `Принято`'
check 'delegation: the combined ADR'"'"'s name' states TD_DECOMPOSE "$COMBINED_NAME"
check 'delegation: the combined-ADR part'"'"'s pull request' states TD_DECOMPOSE 'part'"'"'s own pull request carries it in place of an ADR of its own, and its body links it'
check 'delegation: the empty commit' states TD_PREPARE 'create the combined branch' 'with one empty commit, which changes no file'
check 'delegation: the draft before the first brief' states TD_PREPARE 'open the combined pull request' 'as a draft, before the first brief'
check 'delegation: the brief owns the ADR'"'"'s path' states TD_BRIEF 'own ADR' '`docs/adr/ADR-<ACR>-<n>-<words>/ADR-<ACR>-<n>-<words>.md`' 'for a child' '`docs/adr/<folder>/nested/ADR-<ACR>-<n>-<words>.md`'
check 'delegation: the brief gives a child the combined folder' states TD_BRIEF 'or a child' 'the combined ADR'"'"'s folder and file name'
check 'delegation: the brief gives a child the parent link' states TD_BRIEF 'child'"'"'s ADR carries `Родительское решение` from its first commit' '`../ADR-<ACR>-<n>-<words>.md`'
check 'delegation: the brief gives the acronym and the duty' states TD_BRIEF 'the repository'"'"'s acronym and' 'ADR duty, or, for a mechanical pull request, the parent ADR to link'
check 'delegation: the brief asks for the ADR and the first line' states TD_BRIEF 'ADR'"'"'s path' 'parent ADR' 'for a mechanical pull request' 'body'"'"'s first line'
check 'delegation: the check at verification' states TD_VERIFY '`scripts/adr-check.sh`' 'on its head' 'exits 0' 'where that section has a run for it'
check 'delegation: an index conflict keeps every row' states TD_VERIFY 'a conflict in `docs/adr/README.md`' 'every' 'newest first'
check 'delegation: an index-only return is outside the bound' states TD_VERIFY 'A return whose only cause is a conflict in' 'does not count toward the bound on returns per failed verification'
check 'delegation: the check before the combined pull request leaves draft' states TD_COMBINED 'leaves draft' '`scripts/adr-check.sh`' 'exits 0'
check 'delegation: when the approval is asked for' states TD_APPROVAL "$AFTER_PROBE" 'the orchestrator asks the user in its conversation to approve the standalone or combined ADR'
check 'delegation: the approval ask comes with the ADR file' states TD_APPROVAL "$ASK_FILE" "$NO_FILE_TOOL" "$NO_CHILD_SENT"
check 'delegation: a change the user requests' states TD_APPROVAL 'ach change the user requests there goes through a nested session and the review gate and updates the ADR'
check 'delegation: the probe and the question again' states TD_APPROVAL 'hen the probe, where one ran, runs again, and the orchestrator asks again'
check 'delegation: who makes the status-only commit' states TD_APPROVAL 'n approval, one nested session makes' 'commit'
check 'delegation: what the status-only commit sets' states TD_APPROVAL 'sets `Принято`' '`Статус` line' 'the `Статус` cell of its index row' 'changes nothing else'
check 'delegation: what the status-only commit skips' states TD_APPROVAL "It $NO_FURTHER"
check 'delegation: the approved check on the new head' states TD_APPROVAL 'n the new head, the orchestrator runs `scripts/adr-check.sh --approved`' 'the pull request'"'"'s body and number'
check 'delegation: ready to merge' states TD_APPROVAL 'reports the pull request ready to merge only after' 'commit and a pass'
check 'delegation: the report column' states TD_REPORT '| ADR |' 'ADR'"'"'s path'
check 'delegation: the subagent path assigns the ADR' states TD_SUBAGENT 'he one pull request'"'"'s ADR' 'is a file the decomposition assigns like any other'
check 'delegation: the subagent path runs the check before ready' states TD_SUBAGENT 'he session runs `scripts/adr-check.sh`' "$BEFORE_READY"
check 'delegation: the subagent path asks each question' states TD_SUBAGENT 'asks the user each question' 'the answer enters `Решение` as a decision'
check 'delegation: when the subagent path asks for the approval' states TD_SUBAGENT "$AFTER_PROBE" 'the session'
check 'delegation: the subagent path asks for the approval again' states TD_SUBAGENT 'asks the user to approve the ADR' 'change they request' 'the probe again where one ran, and asks again'
check 'delegation: the subagent path makes the status-only commit and runs the approved check' states TD_SUBAGENT 'n approval, it makes' 'status-only commit, switches the body'"'"'s first line to the target branch, and runs `scripts/adr-check.sh --approved` on the new head'
check 'delegation: the orchestrator may switch the line' states TD_ACTIONS 'switching a pull request body'"'"'s first line to the target branch, under steps 7 and 10'
check 'delegation: the switch after a child merges' in_order TD_MERGE 'Merging a nested pull request that carries a child'"'"'s ADR approves that ADR' 'Right after the merge, the orchestrator switches that pull request'"'"'s body'"'"'s first line to the target branch, the combined branch'
check 'delegation: the switch on approval' in_order TD_APPROVAL 'one nested session makes the status-only commit' 'After that commit, the orchestrator switches the body'"'"'s first line of the pull request that carries the ADR to the target branch' 'the orchestrator runs `scripts/adr-check.sh --approved`'
check 'spec: the combined-ADR part'"'"'s switch' states SPEC 'switches the combined-ADR part'"'"'s pull request'"'"'s line to that pull request'"'"'s base, the combined branch, right after it merges that pull request'
check 'skill: the combined-ADR part'"'"'s switch' states LINK 'Right after the orchestrator merges that pull request into the combined branch, the orchestrator switches its line to its base, the combined branch'
check 'delegation: the combined-ADR part'"'"'s switch' states TD_MERGE 'Right after it merges the combined-ADR part'"'"'s pull request, the orchestrator switches that pull request'"'"'s body'"'"'s first line to the target branch, the combined branch'
check 'payload: the combined-ADR part'"'"'s switch' states DOCS 'Right after the orchestrator merges that nested session'"'"'s pull request, it switches that pull request'"'"'s first line to its base branch as well'
check 'payload: the orchestrator may switch the combined-ADR part'"'"'s line' states HARNESS 'or after merging the pull request that writes the combined ADR'
check 'delegation: the order after approval' states TD_BOUNDS 'then the status-only commit, then the switch of the body'"'"'s first line to the target branch, then `scripts/adr-check.sh --approved`'
check 'delegation: the subagent path'"'"'s ready to merge' states TD_SUBAGENT "$READY_TO_MERGE"

check 'repository: no ADR under docs/adr/ names the operator by a noun outside backticks' no_operator_noun

echo "fail -> $fails"
[ "$fails" -eq 0 ]
