#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/config/CLAUDE.md}
ROWS=${2:-$ROOT/config/plugins.tsv}
fails=0

BULLET=$(awk '/^## /{on = ($0 == "## Harness")} on && /^\* Diagrams, /' "$PAYLOAD" 2>/dev/null)
[ -n "$BULLET" ] || { echo "Diagrams bullet in the Harness section of $PAYLOAD -> absent"; echo "fail -> not run"; exit 1; }

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
in_bullet() { grep -q -F -- "$1" <<<"$BULLET"; }
one_row() { [ "$(grep -i -E 'meklon|diagrams@' "$ROWS" 2>/dev/null)" = "$(printf 'meklon/meklon_skills\tdiagrams@meklon-skills')" ]; }

check 'one plugins.tsv row, of two fields and no ref' one_row
check 'the plugin and its rank' in_bullet '* Diagrams, the `diagrams@meklon-skills` plugin, ranks below this file, the `my-harness` plugin'"'"'s skills, ECC, ponytail and humanizer.'
check 'the skill is invoked by name for a static picture' in_bullet 'For a task that asks for a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up, a session invokes `diagrams:illustration` by name, whatever the skill listing shows.'
check 'a Mermaid diagram and a web page are excluded' in_bullet 'A Mermaid diagram in a document people edit, and a web page, are not such pictures.'
check 'the session that owns a picture draws it itself' in_bullet 'The session that owns a picture draws it itself: a nested session draws a picture committed to a repository, and the main session draws a picture handed to the user.'
check 'without nested sessions, the session owning the files draws' in_bullet 'Where no nested-session tool exists, the session that does the part owning the picture'"'"'s files draws it, the main session or the executor whose brief owns them, and no other subagent is started to draw.'
check 'no model question and no drawing subagent' in_bullet 'The skill'"'"'s model question and its drawing subagent do not apply.'
check 'the language of a picture' in_bullet 'A picture committed to a repository follows Language'"'"'s rule for repository files, and a picture handed to the user follows the user'"'"'s language.'
check 'the hand-over, with no upload' in_bullet 'A picture reaches a pull request or an issue only as a file committed in the repository and linked from it, or is named by its path in the reply; it is never uploaded to another host.'
check 'the committed form' in_bullet 'A picture committed to a repository goes in as its PNG and its SVG; its `gen.py`, which holds the absolute path of the plugin cache, is not committed: it goes in `.harness-scratch/` at the worktree'"'"'s root, and the reply says that it is removed with the worktree.'
check 'a picture replaces no documentation text' in_bullet 'A picture in documentation illustrates text that states the same facts, and replaces none of that text.'
check 'the cap of six renders' in_bullet 'A picture gets at most six renders; after the sixth, it is handed over with each remaining ERROR and WARN named.'
check 'the interpreter order' in_bullet 'The kit runs with the first of `python3`, `python` and `py -3` that reports 3.10 or later and imports Pillow.'
check 'no Python with Pillow draws nothing' in_bullet 'Where no Python 3.10 or later with Pillow is found, the session draws nothing and says so.'
check 'no renderer leaves the SVG' in_bullet 'Where no renderer is found, the SVG is the result, and the reply says that there is no PNG and that the visual checklist was not walked.'
check 'any other unmet rule stops the session' in_bullet 'Where any other of these rules cannot be met, the session stops and asks.'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
