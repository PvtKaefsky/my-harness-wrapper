#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/config/CLAUDE.md}
ROWS=${2:-$ROOT/config/plugins.tsv}
SKILL_FILE=${3:-$ROOT/plugins/my-harness/skills/pictures/SKILL.md}
fails=0

BULLET=$(awk '/^## /{on = ($0 == "## Harness")} on && /^\* Diagrams, /' "$PAYLOAD" 2>/dev/null)
[ -n "$BULLET" ] || { echo "Diagrams bullet in the Harness section of $PAYLOAD -> absent"; echo "fail -> not run"; exit 1; }
SKILL=$(awk 'NR > 1 && /^---$/ {body = 1; next} body' "$SKILL_FILE" 2>/dev/null | tr '\n' ' ' | tr -s ' ')
[ -n "$SKILL" ] || { echo "body of $SKILL_FILE -> absent"; echo "fail -> not run"; exit 1; }
DESCRIPTION=$(sed -n 's/^description: //p' "$SKILL_FILE")

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
in_bullet() { grep -q -F -- "$1" <<<"$BULLET"; }
in_skill() { grep -q -F -- "$1" <<<"$SKILL"; }
in_description() { grep -q -F -- "$1" <<<"$DESCRIPTION"; }
bullet_lacks() { local marker; for marker; do ! grep -q -F -- "$marker" <<<"$BULLET" || return 1; done; }
one_row() { [ "$(grep -i -E 'meklon|diagrams@' "$ROWS" 2>/dev/null)" = "$(printf 'meklon/meklon_skills\tdiagrams@meklon-skills')" ]; }

check 'one plugins.tsv row, of two fields and no ref' one_row
check 'the plugin and its rank' in_bullet '* Diagrams, the `diagrams@meklon-skills` plugin, ranks below this file, the `my-harness` plugin'"'"'s skills, ECC, ponytail and humanizer.'
check 'the payload invokes the pictures skill by name for a static picture' in_bullet 'For a task that asks for a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up, a session invokes `my-harness:pictures` by name, whatever the skill listing shows, and follows it; a Mermaid diagram in a document people edit, and a web page, are not such pictures.'
check 'the payload bullet holds no moved rule' bullet_lacks 'diagrams:illustration' 'gen.py' 'six renders' 'Pillow' 'renderer' 'nested-session tool'
check 'the skill name' grep -q -x -F 'name: pictures' "$SKILL_FILE"
check 'the description names the picture requests' in_description 'a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up'
check 'the description excludes a Mermaid diagram and a web page' in_description 'not for a Mermaid diagram in a document people edit, and not for a web page.'
check 'the skill ranks the plugin below the harness' in_skill 'That plugin ranks below the session'"'"'s instructions, the `my-harness` plugin'"'"'s skills, ECC, ponytail and humanizer'
check 'the skill invokes diagrams:illustration by name for a static picture' in_skill 'For a task that asks for a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up, a session invokes `diagrams:illustration` by name, whatever the skill listing shows.'
check 'a Mermaid diagram and a web page are excluded' in_skill 'A Mermaid diagram in a document people edit, and a web page, are not such pictures.'
check 'the session that owns a picture draws it itself' in_skill 'The session that owns a picture draws it itself: a nested session draws a picture committed to a repository, and the main session draws a picture handed to the user.'
check 'without nested sessions, the session owning the files draws' in_skill 'Where no nested-session tool exists, the session that does the part owning the picture'"'"'s files draws it, the main session or the executor whose brief owns them, and no other subagent is started to draw.'
check 'no model question and no drawing subagent' in_skill 'The model question and the drawing subagent of `diagrams:illustration` do not apply.'
check 'the language of a picture' in_skill 'A picture committed to a repository follows Language'"'"'s rule for repository files, and a picture handed to the user follows the user'"'"'s language.'
check 'the hand-over, with no upload' in_skill 'A picture reaches a pull request or an issue only as a file committed in the repository and linked from it, or is named by its path in the reply; it is never uploaded to another host.'
check 'the committed form' in_skill 'A picture committed to a repository goes in as its PNG and its SVG; its `gen.py`, which holds the absolute path of the plugin cache, is not committed: it goes in `.harness-scratch/` at the worktree'"'"'s root, and the reply says that it is removed with the worktree.'
check 'a picture replaces no documentation text' in_skill 'A picture in documentation illustrates text that states the same facts, and replaces none of that text.'
check 'the cap of six renders' in_skill 'A picture gets at most six renders; after the sixth, it is handed over with each remaining ERROR and WARN named.'
check 'the interpreter order' in_skill 'The kit runs with the first of `python3`, `python` and `py -3` that reports 3.10 or later and imports Pillow.'
check 'no Python with Pillow draws nothing' in_skill 'Where no Python 3.10 or later with Pillow is found, the session draws nothing and says so.'
check 'no renderer leaves the SVG' in_skill 'Where no renderer is found, the SVG is the result, and the reply says that there is no PNG and that the visual checklist was not walked.'
check 'any other unmet rule stops the session' in_skill 'Where any other of these rules cannot be met, the session stops and asks.'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
