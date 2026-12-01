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
PROBE=$(section "$PAYLOAD" '## A/B probes')
SKILL=$(sentences < "$RECORDS/SKILL.md")
ORDER=$(section "$RECORDS/SKILL.md" '## Order of work')
TD_RECORDS=$(section "$DELEGATION" '### Decision records')
TD_DECOMPOSE=$(section "$DELEGATION" '### 1. Decompose')
TD_BRIEF=$(section "$DELEGATION" '### 3. Brief each nested session')
TD_VERIFY=$(section "$DELEGATION" '### 5. Verify each nested pull request')
TD_COMBINED=$(section "$DELEGATION" '### 8. The combined pull request')
TD_REPORT=$(section "$DELEGATION" '### Report')
TD_SUBAGENT=$(section "$DELEGATION" '### 2. Give each subtask what it owns')
for s in LANG_SEC DOCS HARNESS GIT PROBE SKILL ORDER TD_RECORDS TD_DECOMPOSE TD_BRIEF TD_VERIFY TD_COMBINED TD_REPORT TD_SUBAGENT; do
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
one_acronym_line() { [ "$(grep -c '^Акроним:' "$RECORDS/templates/README.md" 2>/dev/null)" = 1 ]; }
parent_column() { grep -q '^| Решение | Pull request |.* Родительское решение |' "$RECORDS/templates/README.md" 2>/dev/null; }

MECHANICAL='one that holds only a version bump, one that syncs a branch or resolves a conflict, or one that fixes a review, deslop, ponytail or probe finding'
BEFORE_READY='pull request leaves draft or is reported ready'
TEMPLATE_EXCEPTION='creates `docs/adr/` and its index, an exception to the rule that an existing repository gets a template only on the user'"'"'s request'
INDEX_LIST='one line, `Акроним: <ACR>`, then lists every ADR, newest first, with a column naming each child'"'"'s parent'
AFTER_MERGE='fter its merge into the default branch, an ADR changes only in its `Статус` line'
COMBINED_NAME='The combined ADR takes the combined pull request'"'"'s number and the combined branch'"'"'s words'

check 'payload: an ADR is Russian, and a repository keeps its own convention' states LANG_SEC 'headings and prose are Russian in every repository' 'its own ADR convention'
check 'payload: descriptions, commits and code stay English' states LANG_SEC 'commits and code stay' 'English'
check 'payload: an ADR may record reasoning' states DOCS 'ADR' 'why' 'pull request'"'"'s change was made'
check 'payload: every pull request but a mechanical one carries an ADR' states DOCS 'very pull request a session opens carries its own ADR' 'mechanical' "$MECHANICAL"
check 'payload: the combined ADR replaces its pull request'"'"'s own' states DOCS 'combined ADR' 'pull request' 'carries' 'in place of'
check 'payload: a fix updates an unmerged ADR' states DOCS 'A fix that changes a' 'not merged into the default branch' 'updates that ADR in the same pull request'
check 'payload: no earlier pull request gets an ADR' states DOCS 'rules cover pull requests opened after' 'no earlier pull request gets an ADR'
check 'payload: the skill holds the templates and the catalogue' states DOCS 'templates' 'the section catalogue' '`my-harness:decision-records`'
check 'payload: an ADR rule that cannot be met stops and asks' states DOCS 'Where an ADR rule cannot be met, as where' 'the session stops and asks, and an open pull request stays a draft'
check 'payload: the ADR path, ID and words' states DOCS '`docs/adr/ADR-<ACR>-<n>-<words>.md`, with no subdirectory' 'ID is `ADR-<ACR>-<n>`' '`<words>`' 'pull request'"'"'s branch'
check 'payload: the combined ADR is named from the combined pull request' states DOCS 'The combined ADR takes' 'the combined pull request'
check 'payload: the index' states DOCS '`docs/adr/README.md` declares the acronym on '"$INDEX_LIST"
check 'payload: the index is a log' states DOCS 't is a log, exempt from the' 'ten-entry'
check 'payload: the index row and the parent cell' states DOCS 'Each ADR'"'"'s pull request adds its' 'row' 'a child'"'"'s parent cell stays empty until the combined ADR'"'"'s part fills it'
check 'payload: the first ADR creates the directory' states DOCS "$TEMPLATE_EXCEPTION"
check 'payload: a repository keeps its own ADR convention' states DOCS 'repository with its own ADR convention keeps it'
check 'payload: the first status' states DOCS '`Принято` from its first commit, since the merge is the acceptance'
check 'payload: the other two statuses' states DOCS 'other statuses are `Заменено ADR-<ACR>-<n>` and `Отменено ADR-<ACR>-<n>`' 'another ADR'"'"'s number'
check 'payload: a merged ADR changes only in its status' states DOCS "$AFTER_MERGE, which a later ADR's pull request sets"
check 'payload: a fix to a merged ADR carries its own' states DOCS "$AFTER_MERGE" 'fix that changes a decision recorded' 'carries its own ADR' 'even where' 'would be mechanical'
check 'payload: the skill trigger' states HARNESS 'by name' '`my-harness:decision-records`' "before a $BEFORE_READY, and when a fix changes a recorded decision" '`my-harness:edit-russian-technical-text`' 'ADR prose'
check 'payload: the first line and the mechanical link' states GIT 'first line is `ADR: <URL>`, the URL of' 'ADR'"'"'s path on the pull request'"'"'s base branch' 'the source of truth for why the change was made' 'a mechanical pull request links' 'parent'
check 'payload: the order of work' states GIT 'For a pull request with its own ADR, the session pushes its first commit, opens the pull request as a draft, commits the ADR under the pull request'"'"'s number, then sets the' 'first line'
check 'payload: the check runs before ready' states GIT 'he session runs `scripts/adr-check.sh`' "$BEFORE_READY"
check 'payload: where the check is not run' states GIT 'in a repository with its own ADR convention' 'nor on a mechanical pull request whose parent was opened before the' 'rules merged and has no ADR to link'
check 'payload: the line for an ADR not yet written' states GIT 'will have an ADR that is not yet at' 'the first line links the path that ADR will have' 'is added once' 'not open yet'
check 'payload: the check for an ADR not yet written' states GIT 'run without a body and a number, and is not run where `docs/adr/README.md` is not at' 'head either'
check 'payload: the combined pull request opens after the first merge' states PROBE 'he combined pull request is opened as a draft once the first nested pull request has merged into the combined branch'

check 'skill: the triggers' states SKILL "before a $BEFORE_READY" 'when a fix changes a recorded decision' 'question about code'
check 'skill: every pull request but a mechanical one carries an ADR' states SKILL 'Every pull request a session opens carries its own ADR, except a mechanical one'
check 'skill: the mechanical pull requests' states SKILL 'mechanical' "$MECHANICAL"
check 'skill: a fix updates an unmerged ADR' states SKILL 'A fix that changes a recorded decision updates that ADR in the same pull request' 'unless' 'merged into the default branch'
check 'skill: a fix to a merged ADR carries its own' states SKILL 'A fix that changes a decision' 'carries its own ADR' 'even where' 'would be mechanical'
check 'skill: the rules cover later pull requests' states SKILL 'rules cover pull requests opened after they merge'
check 'skill: no earlier pull request gets an ADR' states SKILL 'o earlier pull request gets an ADR'
check 'skill: a repository keeps its own ADR convention' states SKILL 'repository with its own ADR convention keeps it'
check 'skill: an ADR rule that cannot be met stops and asks' states SKILL 'Where an ADR rule cannot be met, as where the check cannot run, the session stops and asks, and an open pull request stays a draft'
check 'skill: an ADR is Russian' states SKILL 'headings and prose are Russian in every repository, an exception to the Language rule for repository files'
check 'skill: bodies, commits and code stay English' states SKILL 'ull request bodies, commits and code stay English'
check 'skill: the Russian text skill' states SKILL '`my-harness:edit-russian-technical-text`' 'prose'
check 'skill: the order of work' in_order ORDER 'ush' 'first commit' 'open' 'the pull request as a draft' 'row at the top' 'ommit' 'body'"'"'s first line' 'un the check' 'out of draft'
check 'skill: the ID' states SKILL 'ID is `ADR-<ACR>-<n>`'
check 'skill: the file name' states SKILL 'file is `docs/adr/ADR-<ACR>-<n>-<words>.md`, with no subdirectory' '`<words>`' 'pull request'"'"'s branch'
check 'skill: the combined ADR'"'"'s name' states SKILL "$COMBINED_NAME"
check 'skill: the index' states SKILL '`docs/adr/README.md`' "$INDEX_LIST"
check 'skill: the index is a log' states SKILL 't is a log, exempt from the Documentation rule'"'"'s ten-entry cap'
check 'skill: the index row' states SKILL 'Each ADR'"'"'s pull request adds its index row'
check 'skill: the parent cell' states SKILL 'child'"'"'s parent cell stays empty until the combined ADR'"'"'s part fills it'
check 'skill: the first ADR creates the directory' states SKILL "$TEMPLATE_EXCEPTION"
check 'skill: the acronym of several words' states SKILL 'the first letter of each word of the repository'"'"'s name, split on `-`, `_` and `.`, in upper case'
check 'skill: the acronym of one word' states SKILL 'one-word name' 'first three letters in upper case'
check 'skill: the acronym examples' states SKILL '`my-harness-wrapper` gives `MHW`' '`rfcs` gives `RFC`'
check 'skill: later ADRs take the acronym from the index' states SKILL 'very later ADR takes it from the index, so a renamed repository keeps its IDs'
check 'skill: the acronyms of attached repositories' states SKILL 'here other repositories of the project are attached to the session, the session writing' 'first ADR reads'
check 'skill: an acronym clash' states SKILL 'n a clash' 'stops and asks'
check 'skill: the user confirms the acronym' states SKILL 'therwise its reply names the acronym for the user to confirm'
check 'skill: the header form' states SKILL 'a line `- <field>: <value>` before the first `##` heading'
for name in Статус Дата 'Pull request' Задачи Ответственный 'Родительское решение'; do
  check "skill: the header field $name" states SKILL "| \`$name\` |"
done
check 'skill: no issue is нет' states SKILL '| `Задачи` |' '`нет` where there is no'
check 'skill: the responsible login' states SKILL '| `Ответственный` |' 'he `HARNESS_ASSIGNEE` login'
check 'skill: only a child has a parent field' states SKILL '| `Родительское решение` | `[ADR-<ACR>-<n>](<file name>)`, the combined ADR'"'"'s' 'a child'"'"'s ADR'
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
check 'skill: the section Дочерние решения' states SKILL '| `Дочерние решения` |' 'n the combined ADR only' 'one table row per child' '[ADR-<ACR>-<n>](<file name>)' '[#<n>](<pull request URL>)' 'each with the child'"'"'s number'
check 'skill: the section Связанные решения' states SKILL '| `Связанные решения` |' 'ptional'
check 'skill: the section Открытые вопросы' states SKILL '| `Открытые вопросы` |' 'ptional'
check 'skill: each decision names who made it' states SKILL 'In `Решение`, each decision' 'пользователь' 'агент' 'who made it'
check 'skill: the prompt'"'"'s decisions and defaults' states SKILL ' task prompt'"'"'s "Decided by the user" items are the user'"'"'s, and its defaults' 'the agent'"'"'s'
check 'skill: no model name and no session link' states SKILL 'n ADR carries no model name and no session link'
check 'skill: the status Принято' states SKILL '| `Принято` |' 'first commit, since the merge is the acceptance'
check 'skill: the status Заменено' states SKILL '| `Заменено ADR-<ACR>-<n>` | Replaced by'
check 'skill: the status Отменено' states SKILL '| `Отменено ADR-<ACR>-<n>` | Cancelled by'
check 'skill: a merged ADR changes only in its status' states SKILL "$AFTER_MERGE"
check 'skill: a later ADR sets the status' states SKILL ' later ADR'"'"'s pull request sets'
check 'skill: the body links the ADR' states SKILL 'body links' 'ADR as the source of truth for why the change was made'
check 'skill: the first line' states SKILL 'ts first line is `ADR: <URL>`, the URL of the ADR'"'"'s path on the pull request'"'"'s base branch'
check 'skill: a mechanical pull request links its parent'"'"'s ADR' states SKILL ' mechanical pull request links its parent'"'"'s ADR there'
check 'skill: the line for an ADR not yet written' states SKILL 'Where the parent will have an ADR that is not yet at' 'line links the path that ADR will have'
check 'skill: the line where the parent is not open' states SKILL 'here the parent pull request is not open yet, the line is added once it opens'
check 'skill: the combined-ADR part'"'"'s link' states SKILL 'combined' 'part'"'"'s' 'pull request carries' 'in place of' 'and its body links'
check 'skill: the check runs before ready' states SKILL "efore a $BEFORE_READY" 'he session' 'runs'
check 'skill: the check'"'"'s usage' states SKILL 'scripts/adr-check.sh <repo> <base> <head> [<pr body file> <pr number>]'
check 'skill: the run with its own ADR' states SKILL '| With its own ADR |' 'ith the body and its own number'
check 'skill: the run for a mechanical pull request' states SKILL '| Mechanical |' 'ith the body and its parent'"'"'s number'
check 'skill: the run for the combined-ADR part' states SKILL '| The combined-ADR part'"'"'s |' 'ith the body and the combined pull request'"'"'s number'
check 'skill: the run for an ADR not yet written' states SKILL 'parent will have an ADR that is not yet at its head' 'ithout a body and a number' 'not run where `docs/adr/README.md` is not at its head either'
check 'skill: no run for an earlier parent' states SKILL 'parent was opened before the rules merged and has no ADR to link' '| Not run |'
check 'skill: no run under another convention' states SKILL '| In a repository with its own ADR convention | Not run |'
check 'skill: the exit codes' states SKILL 'Exit 0 is a pass, 1 a failed check, and 2 a check that did not run'
check 'skill: exit 2 is corrected and rerun first' states SKILL ' 2, the session' 'corrects the cause' 'and runs' 'again' 'stops and asks'
check 'skill: scientific decisions are the researcher'"'"'s' states SKILL 'cientific decisions are the researcher'"'"'s'
check 'skill: no research record is duplicated' states SKILL 'n ADR' 'record' 'duplicates no'
check 'skill: an ADR links its sources' states SKILL 'n ADR links its sources'
check 'skill: no source text is copied' states SKILL 'copies no attached document or tracker text, under the Attached documents rule'

check 'template: the required sections' holds_lines "$RECORDS/templates/adr.md" '## Контекст' '## Решение' '## Последствия'
check 'template: the header fields' holds_fields
check 'template: one acronym line' one_acronym_line
check 'template: the parent column' parent_column

check 'delegation: a repository keeps its own ADR convention' states TD_RECORDS 'repository with its own ADR convention keeps it'
check 'delegation: the check'"'"'s usage' states TD_RECORDS '`scripts/adr-check.sh <repo> <base> <head> [<pr body file> <pr number>]`'
check 'delegation: no run under another convention' states TD_RECORDS 'in a repository with its own ADR convention | none |'
check 'delegation: the run for the combined-ADR part' states TD_RECORDS '| The combined-ADR part'"'"'s | with its body and the combined pull request'"'"'s number |'
check 'delegation: the run with its own ADR' states TD_RECORDS 'with its own ADR' '| with its body and its own number |'
check 'delegation: no run for an earlier parent' states TD_RECORDS 'mechanical' 'parent was opened before the' 'rules merged and has no ADR | none |'
check 'delegation: the run for an ADR not yet written' states TD_RECORDS 'mechanical' 'parent will have an ADR that is not yet at its head | without a body and a number' '`docs/adr/README.md` is not at its head either |'
check 'delegation: the run for a mechanical pull request' states TD_RECORDS 'mechanical' '| with its body and its parent'"'"'s number |'
check 'delegation: exit 0' states TD_RECORDS '| 0 | the check passes |'
check 'delegation: exit 1' states TD_RECORDS '| 1 | the check fails |'
check 'delegation: exit 2 is corrected and rerun first' states TD_RECORDS '| 2 | the check did not run: correct the cause it prints and run it again' 'stop and ask'
check 'delegation: a fix updates an unmerged ADR' states TD_RECORDS 'A fix that changes a' 'not merged into the default branch updates that ADR in the same pull request'
check 'delegation: a fix to a merged ADR carries its own' states TD_RECORDS 'A fix that changes' 'merged' 'carries its own ADR' 'even where' 'would be mechanical'
check 'delegation: the line where the parent is not open' states TD_RECORDS 'mechanical pull request' 'parent' 'not open yet' 'once'
check 'delegation: each part owns its ADR' states TD_DECOMPOSE 'Each' 'that is not mechanical' 'owns its ADR'
check 'delegation: when the combined-ADR part runs' states TD_DECOMPOSE 'major change' 'combined ADR' 'nested session' 'every other part' 'documentation session' 'starts after' 'merges before the version bump'
check 'delegation: what the combined-ADR part owns' states TD_DECOMPOSE 'owns the combined ADR, the `Родительское решение` line in each child' 'and the index rows'
check 'delegation: the combined ADR'"'"'s name' states TD_DECOMPOSE "$COMBINED_NAME"
check 'delegation: the combined-ADR part'"'"'s pull request' states TD_DECOMPOSE 'part'"'"'s own pull request carries it in place of an ADR of its own, and its body links it'
check 'delegation: the brief owns the ADR'"'"'s path' states TD_BRIEF 'own ADR' '`docs/adr/ADR-<ACR>-<n>-<words>.md`'
check 'delegation: the brief gives the acronym and the duty' states TD_BRIEF 'the repository'"'"'s acronym and' 'ADR duty, or, for a mechanical pull request, the parent ADR to link'
check 'delegation: the brief asks for the ADR and the first line' states TD_BRIEF 'ADR'"'"'s path' 'parent ADR' 'for a mechanical pull request' 'body'"'"'s first line'
check 'delegation: the check at verification' states TD_VERIFY '`scripts/adr-check.sh`' 'on its head' 'exits 0'
check 'delegation: an index conflict keeps every row' states TD_VERIFY 'a conflict in `docs/adr/README.md`' 'every' 'newest first'
check 'delegation: an index-only return is outside the bound' states TD_VERIFY 'A return whose only cause is a conflict in' 'does not count toward the bound on returns per failed verification'
check 'delegation: the combined pull request opens after the first merge' states TD_COMBINED 'nce the first nested pull request has merged into the combined branch' 'the combined pull request' 'as a draft'
check 'delegation: the check before the combined pull request leaves draft' states TD_COMBINED 'leaves draft' '`scripts/adr-check.sh`' 'exits 0'
check 'delegation: the report column' states TD_REPORT '| ADR |' 'ADR'"'"'s path'
check 'delegation: the subagent path assigns the ADR' states TD_SUBAGENT 'he one pull request'"'"'s ADR' 'is a file the decomposition assigns like any other'
check 'delegation: the subagent path runs the check before ready' states TD_SUBAGENT 'he session runs `scripts/adr-check.sh`' "$BEFORE_READY"

echo "fail -> $fails"
[ "$fails" -eq 0 ]
