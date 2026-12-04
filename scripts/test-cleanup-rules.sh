#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/config/CLAUDE.md}
fails=0

section() { awk -v h="## $1" '/^## /{on = ($0 == h)} on' "$PAYLOAD" 2>/dev/null; }
flat() { tr '\n' ' ' < "$1" 2>/dev/null | tr -s ' '; }
HARNESS=$(section Harness)
GIT=$(section 'Git workflow')
[ -n "$HARNESS" ] && [ -n "$GIT" ] || { echo "sections Harness and Git workflow in $PAYLOAD -> absent"; echo "fail -> not run"; exit 1; }
TD=$(flat "$ROOT/plugins/my-harness/skills/task-delegation/SKILL.md")
DESLOP=$(flat "$ROOT/plugins/deslop-please/skills/deslop-please/SKILL.md")
SESSIONCHECK=$(cat "$ROOT/scripts/session-check.sh" 2>/dev/null)
IGNORE=$(cat "$ROOT/.gitignore" 2>/dev/null)
CACHES=$(cat "$ROOT/config/declared-caches.txt" 2>/dev/null)

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
in_section() { grep -q -F -- "$2" <<<"${!1}"; }
not_in_section() { ! grep -q -F -- "$2" <<<"${!1}"; }

check 'scratch work runs in a container' in_section HARNESS 'A session'"'"'s scratch work, its verification clones, test runs, reproductions and probe results included, runs in a Docker container.'
check 'a host check runs in a temporary worktree' in_section HARNESS 'A check that must run on the host, such as a native Windows test or a headless `claude -p` run, runs in a temporary git worktree of the ref under test, removed at the check'"'"'s end.'
check 'no Docker uses a worktree and is reported' in_section HARNESS 'Where Docker is not available, scratch work runs in such a worktree, and the report states that Docker was not available.'
check 'no folder outside a worktree and no scratchpad' in_section HARNESS 'A session creates no folder outside a worktree, and writes nothing to Claude Code'"'"'s per-session scratchpad folder; its notes go in its reply.'
check 'scratch files go in .harness-scratch' in_section HARNESS 'Scratch files inside a worktree go in the `.harness-scratch/` folder at its root, and are removed with the worktree; a host check'"'"'s scratch `HOME` and `CLAUDE_CONFIG_DIR` live there.'
check 'an unlisted .harness-scratch goes to info/exclude' in_section HARNESS 'Where the repository'"'"'s `.gitignore` does not list `.harness-scratch/`, the session lists it in the file `git rev-parse --git-path info/exclude` names, which no commit carries.'
check 'this repository ignores .harness-scratch' grep -q -x -F '.harness-scratch/' <<<"$IGNORE"
check 'a session removes what it created' in_section HARNESS 'Before a session reports its work done, and when it stops early or fails, it removes every Docker container, image, volume and network it created, except the most recently created image of each declared cache, and every git worktree it added, through `scripts/leftovers.sh` in the deployed harness copy.'
check 'a declared cache is listed' in_section HARNESS 'A declared cache is an image a harness script names as its cache, listed in `config/declared-caches.txt` of the deployed harness copy: today the deslop-please runner image.'
check 'the declared cache list names deslop-please' grep -q -x -F 'deslop-please' <<<"$CACHES"
check 'every other object carries both labels' in_section HARNESS 'Every other container, image, volume and network a session creates carries `--label harness.task=<task label>` and `--label harness.session=<session id>`'
check 'the task label and session id' in_section HARNESS 'the task label is the combined branch, or for a change that does not split the label its brief names, and the session id is `CLAUDE_CODE_SESSION_ID`.'
check 'a session sets HARNESS_TASK' in_section HARNESS 'A session sets `HARNESS_TASK` to its task label, which the harness scripts read for their labels.'
check 'a session marks its worktrees' in_section HARNESS 'A session marks each worktree it adds with `leftovers.sh --mark <worktree> --task <task label> --session <session id>`.'
check 'removal acts only on its own label' in_section HARNESS 'Removal of containers, volumes, networks and worktrees acts only on what carries the session'"'"'s own label or marker, never on another running task'"'"'s objects or the user'"'"'s own.'
check 'baseline image removal is stated' in_section HARNESS 'Image removal at the task'"'"'s end also takes the images new since the baseline, an image the user pulled during the task among them, and the report lists each image removed.'
check 'a host check guards the shared .git' in_section HARNESS 'Such a worktree shares the repository'"'"'s `.git`: before a host check, the session records `git config --list --show-origin`, the files in the folder `git rev-parse --git-path hooks` names and the `harness-leftovers` markers, and compares them after the check, before removing the worktree or running any other git command; where any of them changed, it stops and asks before running another git command in that repository.'
check 'delegation guards the shared .git' in_section TD 'before removing the worktree or running any other git command; where any of them changed, it stops and asks before running another git command in that repository.'
check 'delegation states baseline image removal' in_section TD 'image removal by `--task` also takes an image the user pulled during the task, and the report lists each image removed.'
check 'delegation states what --task removes' in_section TD '`leftovers.sh --task` removes what carries the task label, the worktrees marked for the task, and every image new since the baseline'
check 'delegation names the Windows Permission denied' in_section TD 'fails with `Permission denied` after deleting the worktree'"'"'s files'
check 'delegation falls back without leftovers.sh' in_section TD 'Where `leftovers.sh` cannot run, the session removes its own labelled objects with `docker` and its worktrees with `git worktree remove`, and the report says so.'
check 'the deslop baseline worktree is marked' in_section DESLOP '"$harness/scripts/leftovers.sh" --mark "$scratch/base" --task "${HARNESS_TASK:-}" --session "$CLAUDE_CODE_SESSION_ID"'
check 'an exit-2 rerun adds the baseline again' in_section DESLOP 'A baseline run again, under "Exit 2", adds it again the same way.'
check 'the deslop pass removes its scratch folder' in_section DESLOP 'At the pass'"'"'s end, `rm -rf "$scratch"` removes the allowlist.'
check 'the orchestrator records the baseline' in_section HARNESS 'The orchestrator runs `leftovers.sh --baseline --task <task label>` at the task'"'"'s start, which records the image IDs present.'
check 'the orchestrator removes nested worktrees' in_section HARNESS 'It removes each nested session'"'"'s worktree once that session'"'"'s pull request has merged or closed.'
check 'the orchestrator reads the log and cleans the task' in_section HARNESS 'At the task'"'"'s end it reads `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/leftovers.jsonl`, the log the `SessionEnd` hook writes, and runs `leftovers.sh --task <task label>`, which removes what carries the task label and every image new since the baseline that carries no other running task'"'"'s label and is not a declared cache; its report names what is left.'
check 'a nested session cleans its session' in_section HARNESS 'A nested session runs `leftovers.sh --session <session id>` before it reports, and its report carries the output.'
check 'check lists without removing' in_section HARNESS '`leftovers.sh --check` with `--task` or `--session` lists without removing.'
check 'a refused removal is left and reported' in_section HARNESS 'An object Docker or git refuses to remove, such as an image a container still uses or a worktree holding uncommitted or untracked files, is left, and the report names it.'
check 'cleanup is bounded' in_section HARNESS 'Cleanup runs once at each session'"'"'s end and once at the task'"'"'s end.'
check 'a missing leftovers.sh falls back' in_section HARNESS 'Where `leftovers.sh` cannot run, the session removes its labelled objects and its worktrees with `docker` and `git worktree remove`, and the report says so.'
check 'the bullets govern coding sessions' in_section HARNESS 'This bullet and the one before it govern coding sessions; a Cowork chat follows its Project instruction.'
check 'the orchestrator actions include cleanup' in_section HARNESS 'recording the image baseline, removing nested sessions'"'"' worktrees and cleaning up the task, under the cleanup bullet;'
check 'the deslop pass runs without a scratch clone' in_section HARNESS 'and a native run, in a temporary git worktree of the head, keeps its `env -i` form with its scratch `HOME` under that worktree'"'"'s `.harness-scratch/`.'
check 'the ponytail pass runs in a container' in_section GIT 'The orchestrator runs the pass in a Docker container, or in a temporary git worktree of the branch where Docker is not available'
for p in 'scratch clone' 'scratch checkout' 'outside every working tree'; do
  check "the payload names no $p" not_in_section HARNESS "$p"
  check "the delegation skill names no $p" not_in_section TD "$p"
  check "the deslop skill names no $p" not_in_section DESLOP "$p"
done

check 'delegation has the section' in_section TD '### Scratch work and cleanup Scratch work is verification runs, test runs, reproductions, probe results and notes.'
check 'delegation places scratch work in a container' in_section TD '| Any, where Docker is available | a Docker container |'
check 'delegation places a host check in a worktree' in_section TD '| A check that must run on the host, such as a native Windows test or a headless `claude -p` run | a temporary git worktree of the ref under test, removed at the check'"'"'s end |'
check 'delegation places no-Docker work in a worktree' in_section TD '| Any, where Docker is not available | a temporary git worktree; the report states that Docker was not available |'
check 'delegation forbids the scratchpad' in_section TD 'No session creates a folder outside a worktree or writes to Claude Code'"'"'s per-session scratchpad folder.'
check 'delegation excepts the declared cache from the labels' in_section TD 'A declared cache image, listed in `config/declared-caches.txt` of the deployed harness copy, carries neither, and removal keeps the most recently created image of each declared cache.'
check 'delegation records the baseline' in_section TD '| The task'"'"'s start, before the first brief | the orchestrator | `leftovers.sh --baseline --task <task label>`, which records the image IDs present |'
check 'delegation removes nested worktrees' in_section TD '| A nested pull request merged or closed | the orchestrator | removes that nested session'"'"'s worktree |'
check 'delegation cleans each nested session' in_section TD '| Before it reports, or when it stops early or fails | each nested session | `leftovers.sh --session <its session id>`; its report carries the output |'
check 'delegation cleans the task' in_section TD '| The task'"'"'s end | the orchestrator | reads `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/leftovers.jsonl`, runs `leftovers.sh --task <task label>`, and reports what is left |'
check 'delegation names the desktop removal order' in_section TD 'In the desktop app, a nested session'"'"'s worktree is removed in this order: archive the nested session, then `git worktree remove <worktree>` without `--force`, then `git worktree prune`.'
check 'delegation leaves a refused removal' in_section TD 'An object Docker or git refuses to remove, such as an image a container still uses or a worktree holding uncommitted or untracked files, is left, and the report names it.'
check 'delegation lists the cleanup actions' in_section TD 'recording the image baseline at the task'"'"'s start, removing each nested session'"'"'s worktree once its pull request has merged or closed, and running `leftovers.sh --task` at the task'"'"'s end'
check 'a nested session may clean its own label' in_section TD 'before it reports, remove what carries its own session label or marker with `leftovers.sh --session <its session id>`'
check 'a nested session may not clean others' in_section TD 'remove a Docker object or a worktree that carries no label or marker of its own session.'
check 'the brief report carries the cleanup output' in_section TD '- the output of `leftovers.sh --session <its session id>`;'
check 'the orchestrator report carries the cleanup output' in_section TD 'It also quotes the output of `leftovers.sh --task <task label>` at the task'"'"'s end'
check 'the acceptance check runs in a container or worktree' in_section TD 'request'"'"'s head with no credential in reach: in a container, which gets no host variable or credential, or, for a check that must run on the host, in a temporary git worktree of the head'
check 'the acceptance host form adds SystemDrive on Windows' in_section TD 'under `env -i PATH="$PATH" HOME=<scratch directory>`, the scratch directory in that worktree'"'"'s `.harness-scratch/`; where `uname -s` starts with `MINGW`, `MSYS` or `CYGWIN`, the form adds `SystemDrive="$SYSTEMDRIVE"`, and it passes no other variable;'
check 'the subagent snapshot is in .harness-scratch' in_section TD 'save a copy of each listed file in `.harness-scratch/` at the worktree'"'"'s root, as the snapshot'
check 'the subagent report carries the cleanup output' in_section TD 'In a coding session, it quotes the output of `leftovers.sh --session <its session id>`, run before the reply.'
check 'an analysis-only subagent session runs no cleanup' in_section TD 'An analysis-only session runs no `leftovers.sh`.'

check 'the session-start check names no leftovers' not_in_section SESSIONCHECK 'leftovers'
check 'the session-start check runs no docker ps' not_in_section SESSIONCHECK 'docker ps'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
