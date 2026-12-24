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
gpu_job_exceptions() {
  in_section TD 'The records of a GPU job in `runs/<job>/` of the main checkout are no scratch folder and stay.' &&
    in_section TD 'The image and containers of `scripts/gpu-job.sh` stay until `gpu-job.sh save` removes them.' &&
    in_section TD 'The image and containers of `scripts/gpu-job.sh` carry only their own task label, `harness.task=gpu-job-<job>`.'
}
harness_lacks() { local marker; for marker; do ! grep -q -F -- "$marker" <<<"$HARNESS" || return 1; done; }

check 'the payload invokes the skill for scratch work and cleanup' in_section HARNESS '* For its scratch work, and for removing the Docker containers, images, volumes, networks and git worktrees it created and the branches of parts merged into a combined branch, a session invokes `my-harness:task-delegation` by name, whatever the skill listing shows, and follows its "Scratch work and cleanup" section;'
check 'the payload falls back where the skill cannot be invoked' in_section HARNESS 'section; where it cannot invoke the skill, it runs its scratch work in a Docker container, or in a temporary git worktree of the ref under test where Docker is not available, removes every container, image, volume, network and worktree it created before it reports, and says in its reply that the skill could not be invoked.'
check 'the payload holds no moved rule' harness_lacks 'leftovers.sh --' 'harness.task=' 'scratchpad' 'declared cache' 'info/exclude' 'Cowork chat' 'Such a worktree shares'
check 'delegation counts verification clones as scratch work' in_section TD 'notes, verification clones included.'
check 'delegation scopes the rules to coding sessions and Cowork' in_section TD 'These rules govern coding sessions and every session this skill starts; a Cowork chat follows its Project instruction.'
check 'delegation removes a scratch file with the worktree' in_section TD 'which `.gitignore` or the repository'"'"'s `info/exclude` lists, and is removed with the worktree.'
check 'delegation lists an unlisted .harness-scratch in info/exclude' in_section TD 'Where the repository'"'"'s `.gitignore` does not list `.harness-scratch/`, the session lists it in the file `git rev-parse --git-path info/exclude` names, which no commit carries.'
check 'delegation: a session removes what it created' in_section TD 'Before a session reports its work done, and when it stops early or fails, it removes every Docker container, image, volume and network it created, except the most recently created image of each declared cache, and every git worktree it added, through `leftovers.sh`.'
check 'delegation defines a declared cache' in_section TD 'A declared cache is an image a harness script names as its cache: today the deslop-please runner image.'
check 'delegation labels every object' in_section TD 'Every container, image, volume and network a session creates carries `--label harness.task=<task label>` and `--label "harness.session=$CLAUDE_CODE_SESSION_ID"`, images it builds included.'
check 'delegation sets HARNESS_TASK for the scripts'"'"' labels' in_section TD 'Every session sets `HARNESS_TASK` to it, which the harness scripts read for their labels.'
check 'delegation removes only what carries the session'"'"'s own label or marker' in_section TD 'Removal of containers, images, volumes, networks and worktrees acts only on what carries the session'"'"'s own label or marker, and never touches another running task'"'"'s objects or the user'"'"'s own.'
check 'delegation marks each worktree' in_section TD 'A session marks each worktree it adds with `leftovers.sh --mark <worktree> --task <task label> --session <session id>`.'
check 'delegation: check lists without removing' in_section TD '`--check` with either lists without removing.'
check 'delegation bounds cleanup' in_section TD 'Cleanup runs once at each session'"'"'s end and once at the task'"'"'s end.'
check 'the orchestrator actions include cleanup' in_section HARNESS 'removing nested sessions'"'"' worktrees and cleaning up the task, under the "Scratch work and cleanup" section of `my-harness:task-delegation`;'
check 'the deslop pass keeps its scratch directory in .harness-scratch' in_section TD 'in a temporary git worktree of the head, with its scratch directory in `.harness-scratch/`.'
check 'this repository ignores .harness-scratch' grep -q -x -F '.harness-scratch/' <<<"$IGNORE"
check 'the declared cache list names deslop-please' grep -q -x -F 'deslop-please' <<<"$CACHES"
check 'delegation guards the shared .git' in_section TD 'before removing the worktree or running any other git command; where any of them changed, it stops and asks before running another git command in that repository.'
check 'delegation states what --task removes' in_section TD '`leftovers.sh --task` removes what carries the task label and the worktrees marked for the task, then deletes the branches of parts merged into the task label, remote and local:'
check 'delegation bounds the branches --task deletes' in_section TD 'where its tip is the head commit that merged and no worktree has it checked out. It never deletes the default branch, a combined branch, a branch that heads a pull request into the default branch, the base or head of an open pull request or a fork'"'"'s head branch.'
check 'delegation: --task deletes no branch for a change that does not split' in_section TD 'For a change that does not split, no pull request merges into its task label, and no branch is deleted.'
check 'delegation skips branches without gh' in_section TD 'Branches need `gh` on `PATH`; without it, they are skipped and the output says so.'
check 'delegation: --session deletes no branch' in_section TD 'what carries the session label and the worktrees marked for the session, and deletes no branch.'
check 'delegation names the Windows Permission denied' in_section TD 'fails with `Permission denied` after deleting the worktree'"'"'s files'
check 'delegation falls back without leftovers.sh' in_section TD 'Where `leftovers.sh` cannot run, the session removes its own labelled objects with `docker` and its worktrees with `git worktree remove`, and the report says so.'
check 'the deslop baseline worktree is marked' in_section DESLOP '"$harness/scripts/leftovers.sh" --mark "$scratch/base" --task "${HARNESS_TASK:-}" --session "$CLAUDE_CODE_SESSION_ID"'
check 'an exit-2 rerun adds the baseline again' in_section DESLOP 'A baseline run again, under "Exit 2", adds it again the same way.'
check 'the deslop pass removes its scratch folder' in_section DESLOP 'At the pass'"'"'s end, `rm -rf "$scratch"` removes the allowlist.'
check 'the ponytail pass runs in a container' in_section GIT 'The orchestrator runs the pass in a Docker container, or in a temporary git worktree of the branch where Docker is not available'
for p in 'scratch clone' 'scratch checkout' 'outside every working tree'; do
  check "the payload names no $p" not_in_section HARNESS "$p"
  check "the delegation skill names no $p" not_in_section TD "$p"
  check "the deslop skill names no $p" not_in_section DESLOP "$p"
done

check 'delegation has the section' in_section TD '### Scratch work and cleanup Scratch work is verification runs, test runs, reproductions, probe results and notes,'
check 'delegation places scratch work in a container' in_section TD '| Any, where Docker is available | a Docker container |'
check 'delegation places a host check in a worktree' in_section TD '| A check that must run on the host, such as a native Windows test or a headless `claude -p` run | a temporary git worktree of the ref under test, removed at the check'"'"'s end |'
check 'delegation places no-Docker work in a worktree' in_section TD '| Any, where Docker is not available | a temporary git worktree of the ref under test, removed at the check'"'"'s end; the report states that Docker was not available |'
check 'delegation forbids the scratchpad' in_section TD 'No session creates a folder outside a worktree or writes to Claude Code'"'"'s per-session scratchpad folder.'
check 'delegation excepts the declared cache from the labels' in_section TD 'A declared cache image, listed in `config/declared-caches.txt` of the deployed harness copy, carries neither, and removal keeps the most recently created image of each declared cache.'
check 'the records and the label of a GPU job' gpu_job_exceptions
check 'delegation removes nested worktrees' in_section TD '| A nested pull request merged or closed | the orchestrator | removes that nested session'"'"'s worktree |'
check 'delegation cleans each nested session' in_section TD '| Before it reports, or when it stops early or fails | each nested session | `leftovers.sh --session <its session id>`; its report carries the output |'
check 'delegation cleans the task' in_section TD '| The task'"'"'s end | the orchestrator | reads `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/leftovers.jsonl`, runs `leftovers.sh --task <task label>`, which also deletes the branches of parts merged into the task label, remote and local, and reports what is left, quoting its `removed ->` and `left ->` lines |'
check 'delegation names the desktop removal order' in_section TD 'In the desktop app, a nested session'"'"'s worktree is removed in this order: archive the nested session, then `git worktree remove <worktree>` without `--force`, then `git worktree prune`.'
check 'delegation leaves a refused removal' in_section TD 'An object Docker or git refuses to remove, such as an image a container still uses or a worktree holding uncommitted or untracked files, is left, and the report names it.'
check 'delegation lists the cleanup actions' in_section TD 'removing each nested session'"'"'s worktree once its pull request has merged or closed, and running `leftovers.sh --task` at the task'"'"'s end'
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

tracked_executable() { [ "$(git -C "$ROOT" ls-files -s -- "$1" | cut -d' ' -f1)" = 100755 ]; }
named=0
while read -r name; do
  [ -f "$ROOT/scripts/$name" ] || continue
  named=$((named + 1))
  check "scripts/$name, named in a rule text, is tracked with mode 100755" tracked_executable "scripts/$name"
done < <(cat "$ROOT/config/CLAUDE.md" "$ROOT/config/project-instructions.md" "$ROOT"/plugins/*/skills/*/SKILL.md | grep -oE '\b[a-z0-9-]+\.sh\b' | sort -u)
check 'the rule texts name a harness script' test "$named" -gt 0

echo "fail -> $fails"
[ "$fails" -eq 0 ]
