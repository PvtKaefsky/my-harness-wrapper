# my-harness-wrapper

A configuration source for Claude Code sessions, cloud and local. It is not
an application. It has no build, no package manifest and no CI. Its thirty-one
test scripts, `scripts/test-attribution-guard.sh`,
`scripts/test-web-guidance-gate.sh`, `scripts/test-pr-comment-rules.sh`,
`scripts/test-orchestrator-rules.sh`, `scripts/test-project-rules.sh`,
`scripts/test-team-practice-rules.sh`, `scripts/test-research-rules.sh`,
`scripts/test-analysis-rules.sh`, `scripts/test-install-settings.sh`,
`scripts/test-hook-forwarding.sh`, `scripts/test-session-check.sh`,
`scripts/test-ab-probe.sh`, `scripts/test-labels.sh`,
`scripts/test-experiment-template.sh`,
`scripts/test-repository-templates.sh`, `scripts/test-deslop-install.sh`,
`scripts/test-deslop-rules.sh`, `scripts/test-deslop-run.sh`,
`scripts/test-diagrams-rules.sh`, `scripts/test-verify-diagrams.sh`,
`scripts/test-verify-ecc-hooks.sh`,
`scripts/test-cleanup-rules.sh`, `scripts/test-leftovers.sh`,
`scripts/test-leftovers-hook.sh`, `scripts/test-governance-guard.sh`,
`scripts/test-denial-log.sh`, `scripts/test-plugin-inventory.sh`,
`scripts/test-plugin-refresh.sh`, `scripts/test-private-details.sh`,
`scripts/test-adr-check.sh` and `scripts/test-decision-record-rules.sh`, are
run by hand and by the A/B probe.

The repository holds one payload, `config/`, and the scripts that deliver it
into a session's Claude config directory. It also holds two plugins, which
those scripts install from `config/plugins.tsv`: `plugins/my-harness/`, which
is packaged for upload to claude.ai for Cowork sessions, and
`plugins/deslop-please/`, which is not.
`config/plugins.tsv` also names five third-party plugins, ECC, ponytail,
humanizer, Modern Web Guidance and Diagrams, which those scripts install from
their upstream marketplaces. Diagrams, `diagrams@meklon-skills`, has one skill,
`diagrams:illustration`, which draws static PNG and SVG pictures with a Python
kit. The session that owns a picture draws it itself. `scripts/verify.sh`
reports the kit's Python, Pillow and renderer. Neither it nor the installers
install any of them. Ponytail and humanizer are packaged for upload to
claude.ai for Cowork sessions, as `ponytail.plugin` and `humanizer.plugin`,
from upstream commits. `modern-web-guidance.plugin` is packaged the same way.
Whether Cowork loads it is not verified. A Diagrams package, `diagrams.plugin`,
is built by hand under the runbook.
`docs/runbook.md` carries the steps.

## How delivery works

### Cloud sessions

1. The cloud environment runs the init script stored in its dialog. That text
   is a copy of `env/setup.sh`; the dialog holds the text, not a reference to
   this repository.
2. The init script writes `/home/user/bootstrap.log` and clones branch `main`
   of this repository `--depth 1` into `/opt/my-harness-wrapper`. The clone
   URL comes from `HARNESS_REPO_URL`, or from the script's own default where
   that variable is unset or empty.
3. The init script runs `scripts/bootstrap.sh` from that clone. A failed clone
   skips that step and is named in the log.
4. `scripts/bootstrap.sh` creates `/root/.claude`, symlinks `/home/user/.claude`
   to it where that path is absent, copies `config/CLAUDE.md` there, merges
   `config/settings.json` there, sets both `*.gpgsign` keys to `false`
   globally, sets the global `core.hooksPath` to `git-hooks/` in the clone,
   installs or updates the plugins named in `config/plugins.tsv`, reinstalls an
   installed one whose content differs from its marketplace's, runs
   `scripts/plugin-dependencies.sh` after each plugin's install, and writes
   `/root/.claude/.my-harness-wrapper.manifest.json`.
5. Claude Code launches and reads `/root/.claude`, which `/home/user/.claude`
   also resolves to.

The init script fetches this repository itself, so no session needs it
attached. It runs only in the session that builds the environment snapshot.
Every later session restores that snapshot and skips it, keeping the
`/opt/my-harness-wrapper` clone that build made. A change under `config/`,
`scripts/` or `env/` therefore reaches a session only after a rebuild. The only
rebuild an operator controls is a change to the pasted init script text.

### Local sessions

1. The user runs `scripts/install-local.sh` in Git Bash, or in bash elsewhere,
   from any checkout of this repository at version `0.1.89` or later.
2. It clones branch `main` `--depth 1` into the deployed copy,
   `${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper`, or brings an
   existing deployed copy to that branch's remote head, clean. The clone URL
   follows the init script's rule. A failed clone or refresh stops the run
   before anything else is written. Where the deployed copy's installer is
   another version than the one started, that installer runs the rest.
3. From the deployed copy, it copies `config/CLAUDE.md` into
   `${CLAUDE_CONFIG_DIR-$HOME/.claude}`, merges `config/settings.json` into that
   directory's `settings.json` with `env.HARNESS_DIR` set to the deployed copy
   and `env.GIT_CONFIG_COUNT`, `env.GIT_CONFIG_KEY_0` and `env.GIT_CONFIG_VALUE_0`
   setting `core.hooksPath` to the deployed copy's `git-hooks/` for the git
   commands Claude Code sessions start, sets both `*.gpgsign` keys to `false`
   globally, unsets a global `core.hooksPath` naming the deployed copy's
   `git-hooks/`, installs or updates the plugins named in
   `config/plugins.tsv`, reinstalls an installed one whose content differs from
   the deployed copy's or its marketplace's, runs the deployed copy's
   `scripts/plugin-dependencies.sh` after each plugin's install, and writes the
   manifest with a `local_checkout` field naming the deployed copy.

The dependency step reads each plugin's `installPath` from
`claude plugin list --json`. Where a name in that plugin's `package.json`
`dependencies` has no `node_modules/<name>/package.json` there, it runs
`npm ci --omit=dev --ignore-scripts --no-audit --no-fund` in that path; where
every name resolves, it runs nothing. The CLI installs `ecc@ecc` 2.2.3 without
its npm dependencies, which ECC's `SessionStart` hook needs.
4. Every Claude Code session started after that reads the directory. Its hook
   commands run the scripts in the deployed copy, through `HARNESS_DIR`.

The invoking checkout is not read for delivery, so a branch switch or an edit
in it changes no session. Merged changes reach local sessions only after the
installer runs again.

The default branch `main` holds this harness. Branch `platform/codex` holds the
Codex adapter. Cloud builds run `main`'s scripts as root, and local sessions'
hooks run them as the user, so write access to `main` is code execution in
every session.

## Structure

| Path | Role |
| --- | --- |
| `config/CLAUDE.md` | The instruction payload, delivered as `CLAUDE.md` in the config directory: `/root/.claude` in the cloud, `${CLAUDE_CONFIG_DIR-$HOME/.claude}` locally. |
| `config/settings.json` | Settings merged into the config directory's `settings.json`. It turns Claude Code's error reports off, leaves `DISABLE_TELEMETRY` and `DO_NOT_TRACK` unset, and empties ponytail's webhook. Its `permissions.deny` rules refuse reads of secret files and edits of the deployed harness, and both installers add its `permissions.allow` and `permissions.deny` entries to the live lists without removing any. Its hook commands run the scripts under `${HARNESS_DIR:-/opt/my-harness-wrapper}`. |
| `config/project-instructions.md` | The instructions pasted into a Claude Code Project's settings: each role's marker, model and limits, the coordinator's routing to an analysis thread, the user's go for a task prompt, and the coordinator's procedure. `docs/runbook.md`, "Setting up a Claude Code Project", carries the steps. |
| `config/plugins.tsv` | The plugins bootstrap installs. |
| `config/deslop-please.pins` | The `deslop-please` tool's repository and commit, its indexers' npm versions, and the container's base image, which `scripts/deslop-install.sh` and `scripts/deslop-run.sh` read. |
| `config/deslop-please.Dockerfile` | The image `scripts/deslop-run.sh` builds, `deslop-please:<pinned commit>`, holding the pinned tool and indexers. |
| `.claude-plugin/marketplace.json` | The plugin marketplace `my-harness-wrapper`. It lists the two plugins under `plugins/`. `claude plugin marketplace add` reads it. |
| `plugins/my-harness/` | The `my-harness` plugin: the `task-delegation`, `python-property-model-tests`, `edit-russian-technical-text`, `quick-human-readable-review`, `python-fp-refactor`, `repository-setup`, `research-workflow`, `glossary-authoring`, `experiment-monitoring`, `baseline-selection`, `decision-records`, `pull-request-comments`, `pictures` and `analysis-work` skills, the references on the knowledge store and on GPU jobs under `skills/analysis-work/references/`, the project templates under `skills/repository-setup/templates/`, the decision record templates under `skills/decision-records/templates/`, the `executor` and `analyst` agents, a `UserPromptSubmit` hook, the Modern Web Guidance gate `hooks/web-guidance-gate.sh`, the governance guard `hooks/governance-guard.sh`, which also records which session is a Claude Code Project's analysis thread, the denial log helper `hooks/denial-log.sh`, and an eval suite under `evals/`. `plugins/my-harness/README.md` describes it. |
| `plugins/deslop-please/` | The `deslop-please` plugin: the `deslop-please` skill, which runs the deslop pass with the third-party linter `deslop-please`, and an eval suite under `evals/`. It has no hook. `plugins/deslop-please/README.md` describes it. |
| `env/setup.sh` | The init script pasted into the environment dialog. It clones this repository and is the only version source. |
| `scripts/bootstrap.sh` | The delivery step. Run by the init script, and by hand only in a disposable session, since it mutates the live config directory. |
| `scripts/install-local.sh` | The local delivery step. Run by the user from any checkout. Hands over to the deployed copy's installer where the two differ. Writes `${CLAUDE_CONFIG_DIR-$HOME/.claude}`, the deployed copy under it, and the global git config's signing keys. |
| `scripts/plugin-dependencies.sh` | Installs a delivered plugin's npm dependencies where any is unresolved, and runs nothing otherwise. Run by both delivery scripts after each plugin's install. Needs `npm` only where it installs. |
| `scripts/plugin-refresh.sh` | Reinstalls an installed plugin whose content differs from its marketplace's, and writes its enabled state and options back. Run by both delivery scripts after a plugin's update. |
| `scripts/test-plugin-refresh.sh` | Runs that script and both delivery scripts of its own tree, or of the root its argument names, with a stub `claude` on scratch marketplaces, one line per check. Run by hand and by the A/B probe. |
| `scripts/deslop-install.sh` | Builds the `deslop-please` tool with `cargo` and installs its indexers with `npm` at the versions `config/deslop-please.pins` fixes, skipping each without its toolchain and both on native Windows, and skipping an indexer already at its pinned version or without the tool on `PATH`. Run by both delivery scripts after the plugin rows. |
| `scripts/deslop-run.sh` | Runs the pinned `deslop-please` in a Linux container on the tracked files of a git work tree, which it streams in with the `.env` files it builds from `--env-from <commit>`: the deslop pass's container path. Run by sessions from the deployed copy, and by hand. |
| `scripts/docker-lib.sh` | The Docker helpers `scripts/ab-probe.sh`, `scripts/deslop-run.sh`, `scripts/leftovers.sh` and `scripts/gpu-job.sh` source, and the `harness.task` and `harness.session` labels the first two put on the containers they run and the probe image. |
| `scripts/gpu-job.sh` | Runs a GPU job that an analysis thread wrote, in a Docker container without a network, and saves its records in `runs/<job>/` of the experiment's main checkout. Run by test threads from the deployed copy, and by hand. |
| `scripts/test-gpu-job.sh` | Runs the `scripts/gpu-job.sh` of its own tree with a stand-in for `docker`, one line per case. Needs no Docker and no card. Run by hand and by the A/B probe. |
| `scripts/leftovers.sh` | Lists or removes the containers, images, volumes, networks and marked git worktrees a task or a session left, keeping the newest image of each declared cache, and, for a task, deletes the branches of parts merged into its combined branch, on `origin` and locally. Sessions run scratch work in Docker or a temporary worktree and run it before they report. Run by sessions from the deployed copy, and by hand. |
| `scripts/leftovers-hook.sh` | The `SessionEnd` hook: logs the ending session's leftovers to `leftovers.jsonl` and removes nothing. |
| `config/declared-caches.txt` | The image names every removal keeps the newest of. |
| `scripts/test-leftovers.sh`, `scripts/test-leftovers-hook.sh`, `scripts/test-cleanup-rules.sh` | Run the cleanup script and hook of their own tree with a stub `docker`, and check the cleanup rules, one line per case. Run by hand only. |
| `scripts/test-deslop-run.sh` | Runs the `scripts/deslop-run.sh` of its own tree with a stub `docker`, one line per case. Run by hand only. |
| `scripts/test-deslop-install.sh` | Runs the `scripts/deslop-install.sh` of its own tree with stub tools, one line per case. Run by hand only. |
| `scripts/test-deslop-rules.sh` | Checks a `config/CLAUDE.md`, its own tree's unless an argument names another, the `task-delegation` skill and the `deslop-please` plugin for the deslop pass rules issues #159 and #168 add, one line per check. Run by hand only. |
| `scripts/test-diagrams-rules.sh` | Checks the Diagrams bullet in the Harness section of a `config/CLAUDE.md`, the Diagrams row of a `config/plugins.tsv` and the `my-harness:pictures` skill, its own tree's unless arguments name others, one line per check. Run by hand only. |
| `scripts/session-check.sh` | Reports what a session starts with, and prints a `NOTE` line for each hidden character in the working repository's instruction files. Run by the `SessionStart` hook in every session, and by hand. Reads the same `$HARNESS_DIR`. |
| `scripts/test-session-check.sh` | Runs the `scripts/session-check.sh` of its own tree in scratch repositories against the hidden-character scan's cases, one line per case. Run by hand only. |
| `scripts/verify.sh` | Reports what bootstrap left behind. Run by hand. Reads the delivered copy at `$HARNESS_DIR`, `/opt/my-harness-wrapper` by default. |
| `scripts/test-verify-diagrams.sh` | Runs the `diagrams kit` lines of its own tree's `scripts/verify.sh`, or of the one its argument names, with only stub commands and basic tools on `PATH`, and checks them, one line per check, within 60 s. It also compares `sanitize`, `cap` and two other text functions of that script with `tr`, `head`, `cut` and `grep`. Run by hand only. |
| `scripts/test-verify-ecc-hooks.sh` | Runs the ECC hook command step and the failed ECC hook step of its own tree's `scripts/verify.sh`, or of the one its argument names, on scratch hook files and session transcripts, and counts the processes it starts, one line per check. Run by hand only. |
| `scripts/attribution-guard.sh` | Blocks a pull request, issue, comment, review or review reply body, the message of a commit made on GitHub through a GitHub tool or `gh`, or the text of a release, gist or discussion written through `gh`, carrying a Claude Code attribution line or a block-class hidden character, and tells the session to resend a description the create call returns with an attribution line. Run by the `PreToolUse` and `PostToolUse` hooks `config/settings.json` registers. |
| `scripts/test-attribution-guard.sh` | Runs the attribution guard in its own tree against a fixed set of cases, the hidden-character cases among them, directly and through the `PreToolUse` hook the tree's `config/settings.json` registers, one line per case. Run by hand only. |
| `scripts/test-web-guidance-gate.sh` | Runs the Modern Web Guidance gate of its own tree in scratch repositories against a fixed set of cases, directly and through the `PreToolUse` hook `plugins/my-harness/hooks/hooks.json` registers, one line per case. Run by hand only. |
| `scripts/test-pr-comment-rules.sh` | Checks the `my-harness:pull-request-comments` skill and the Pull request comments section of a `config/CLAUDE.md`, its own tree's unless arguments name others, for the subscription, the 30-minute check, the rules issue #113 adds and the cloud and local paths issue #111 adds, one line per check. Run by hand only. |
| `scripts/test-orchestrator-rules.sh` | Checks the Harness, Git workflow, A/B probes and Pull request comments sections of a `config/CLAUDE.md`, its own tree's unless an argument names another, and the `task-delegation` and `pull-request-comments` skills, for the orchestrator, nested-session, combined-branch and probe rules issue #137 adds, the subagent path's agents, and checks that the file names no model, one line per check. Run by hand only. |
| `scripts/test-project-rules.sh` | Checks the Harness and Issues sections of a `config/CLAUDE.md`, its own tree's unless an argument names another, the `task-delegation` skill's project path and `config/project-instructions.md` with its size, for the rules issues #317, #454, #466, #490, #492 and #495 add, one line per check. Run by hand only. |
| `scripts/test-analysis-rules.sh` | Checks the `my-harness:analysis-work` skill and its references on the knowledge store and on GPU jobs, its own tree's unless an argument names another skill directory, for the rules issues #377, #378, #454 and #466 add, one line per check. Run by hand and by the A/B probe. |
| `scripts/test-team-practice-rules.sh` | Checks the Language, Attached documents, Claims, Documentation, Writing code, Harness, Git workflow, Pull request comments and Issues sections of a `config/CLAUDE.md`, its own tree's unless an argument names another, and the `pull-request-comments` skill, for the team practice and label rules issue #146 adds and the rule on requests in read text, one line per check. Run by hand only. |
| `scripts/test-research-rules.sh` | Checks the `research-workflow` skill with its references, the `glossary-authoring`, `experiment-monitoring` and `baseline-selection` skills and the glossary pointer in the `repository-setup` skill, its own tree's unless an argument names another skills directory, for the rules issues #346, #454 and #466 add, one line per check. Run by hand and by the A/B probe. |
| `scripts/labels.sh` | Syncs a repository's `.github/labels.json` to the forge with `sync`, and applies its labels to one pull request or issue with `apply`, refusing a label a workflow triggers on or tests. Run by sessions from the deployed copy, and by hand. |
| `scripts/test-labels.sh` | Runs the `scripts/labels.sh` of its own tree with a stub `gh`, one line per case. Run by hand only. |
| `scripts/adr-check.sh` | Checks the decision records a pull request adds or changes, the layout of `docs/adr/`, the index and, where given, the first line of the pull request's body, and with `--approved` that the records are approved, one line per check. Run by sessions from the deployed copy, and by hand. |
| `scripts/test-adr-check.sh` | Runs the `scripts/adr-check.sh` of its own tree on scratch repositories, one line per case. Run by hand only. |
| `scripts/test-private-details.sh` | Checks the rule on confidential and personal information in a `config/CLAUDE.md`, its own tree's unless an argument names another, and that no tracked Markdown file of its tree outside `docs/adr/` and the evals holds a mail address, an absolute home path, an id or a key with a known prefix, one line per check. Run by hand and by the A/B probe. |
| `scripts/test-decision-record-rules.sh` | Checks a `config/CLAUDE.md`, its own tree's unless an argument names another, the `decision-records` skill with its templates and the `task-delegation` skill for the decision record rules issue #199 adds, the same `config/CLAUDE.md` and the `edit-russian-technical-text` skill for the gender-neutral wording rule, that no ADR under its tree's `docs/adr/` names the person who runs the harness by a noun, and that none holds a mail address, an absolute home path, a session, thread or message id, or a key with a known prefix, one line per check. Run by hand only. |
| `scripts/test-experiment-template.sh` | Runs the `repository-setup` skill's Python experiment template on a fixture project, one line per case. Its three cases on the template's `.dockerignore` always run. The others need Python with `hydra-core` and `python-dotenv`, and are skipped without them. Run by hand only. |
| `scripts/test-repository-templates.sh` | Checks that every template the `repository-setup` skill or `docs/repository-layouts.md` names exists, and runs the template probe checks and architecture test on fixtures, one line per case. Run by hand only. |
| `.github/labels.json` | This repository's label families, in the schema `scripts/labels.sh` reads. |
| `scripts/test-install-settings.sh` | Runs the settings merge programs of its own tree's `scripts/install-local.sh` and `scripts/bootstrap.sh`, and the `settings_carries` function of its `scripts/verify.sh`, on sample live files. It checks that existing allow and deny entries survive, that each delivered entry is added once, that a second run changes nothing, that a shape that is not an array fails, that `verify.sh` passes a live list with extra entries and fails one missing a delivered entry, that it passes the `env` both merges write and fails one with another value, and that `verify.sh` prints no live value a check fails, one line per check. Three optional arguments name other copies of the three scripts. Run by hand only. |
| `scripts/test-hook-forwarding.sh` | Runs the `git-hooks/` of its own tree in scratch repositories through six `core.hooksPath` cases, six commit-message cases and the hidden-character cases C1 to C11 and F1 to F22, one line per case. Run by hand only. |
| `scripts/plugin-inventory.sh` | Prints each hook, MCP server, command, agent and skill a plugin directory registers. Run by hand before a row is added to `config/plugins.tsv`. |
| `scripts/test-governance-guard.sh`, `scripts/test-denial-log.sh`, `scripts/test-plugin-inventory.sh` | Check the governance guard, the denial log and the plugin inventory, one line per check. No model call. |
| `git-hooks/` | The git hooks `core.hooksPath` names: globally in the cloud, and locally only for the git commands Claude Code sessions start. One file per hook name git looks up. `commit-msg` rejects a message carrying a Claude Code attribution line or a block-class hidden character, and `pre-commit` rejects a staged change that adds one; every hook then runs the hook of that name git would run without the harness. `git-hooks/lib/attribution.ere` is the pattern both it and the attribution guard read. |
| `scripts/check-hook-matchers.sh` | Compares the tool names the attribution guard's hook matchers name with a file of a session's tool names. Run by hand only. |
| `scripts/ab-probe.sh` | The A/B probe runner. Runs a project's `probe/checks.sh` in Docker on a baseline and a candidate commit of a repository, using the candidate's `probe/` for both, prints one line per check and a verdict, and exits 1 on a regression and 2 where the probe could not run. Run by hand. |
| `scripts/test-ab-probe.sh` | Runs the `scripts/ab-probe.sh` of its own tree against a fixture repository with a fake `docker`, one line per case. Needs no Docker and no network. Run by hand only. |
| `probe/` | This repository's A/B probe: `Dockerfile`, `compose.yaml`, `checks.sh` and `fake-claude.sh`, which `scripts/ab-probe.sh` runs on two commits. Its checks are one per `scripts/test-*.sh` and an install check, which runs `env/setup.sh` and `scripts/verify.sh` with a fake `claude` CLI. `docs/scripts.md` describes it. |
| `.gitattributes` | The line-ending rule. Git checks out every file it detects as text with LF line endings, on every platform. |
| `README.md` | This file. |
| `docs/` | Documentation, with the decision records under `docs/adr/`. |

## The config/plugins.tsv format

One plugin per line, in two tab-separated fields.

| Field | Value |
| --- | --- |
| `marketplace_source` | Anything `claude plugin marketplace add` accepts. |
| `plugin_id` | `name@marketplace`. |

Blank lines and lines beginning with `#` are skipped. Both scripts skip them
the same way. `docs/scripts.md` carries where the two loops diverge.

## Usage

### Deploy a change

Set the four identity variables and `HARNESS_ASSIGNEE` in the environment
variables panel. A change under `config/`, `scripts/` or `env/` bumps the
`export BOOTSTRAP_VERSION=` line of `env/setup.sh` in its last commit. After
the merge to `main`, the file's contents are pasted into the environment
dialog unchanged. A version number is never reused for different contents.
Nothing needs attaching. The full order, and the facts that fix it, are in
`docs/runbook.md`.

### Install or update locally

Git Bash, Node with `npm`, `git` and `jq` are prerequisites. From any
checkout, on any branch, whose `env/setup.sh` carries `BOOTSTRAP_VERSION`
`0.1.89` or later:

```
bash scripts/install-local.sh
```

The exit status is the failure count. An older checkout is updated first, or the
deployed copy's installer is run after it. `docs/runbook.md` carries both ways,
the prerequisites and how to read the log.

### Verify a session

```
bash /opt/my-harness-wrapper/scripts/verify.sh
```

Locally, against the deployed copy:

```
d="${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper"; HARNESS_DIR="$d" bash "$d/scripts/verify.sh"
```

Exit 0 means no check failed. A `NOTE` line can appear alongside it and does
not set the exit status. `docs/runbook.md` decodes each `FAIL` and `NOTE`
line.

### Probe two commits

```
bash scripts/ab-probe.sh . origin/main HEAD
```

It needs Docker with Compose. A `regression` line and exit 1 mean a check
passing on the first commit fails or is missing on the second.

### Remove a task's leftovers

```
bash <harness>/scripts/leftovers.sh --task <combined branch>
```

Add `--check` to list without removing. `docs/runbook.md` states what stays.

### Sync a repository's labels

From a checkout of a repository that tracks `.github/labels.json`:

```
bash <harness>/scripts/labels.sh sync
```

It creates each listed label the repository lacks and updates each that
differs, and touches no other label.

### Check a pull request's decision record

Every pull request a session opens carries a decision record (ADR), a Russian
file under `docs/adr/` that states why the change was made. Each standalone or
combined ADR has its own folder, and a combined one keeps its children's ADRs
in `nested/`. The first line of the pull request's body links its ADR. A
mechanical pull request, such as a fix for a review finding, carries none and
links its parent's ADR. Where no parent has or will have an ADR, it carries its
own. You approve a standalone or combined ADR in the session's conversation
before its pull request is reported ready to merge. A repository with its own
ADR convention keeps it. The `my-harness:decision-records` skill holds the
rules and the templates.

With the body saved to a file outside the repository:

```
bash scripts/adr-check.sh . origin/main HEAD <pr body file> <pr number>
```

With `--approved` before the `.`, it also fails unless that number's standalone
or combined ADR and every child's are `Принято`. Exit 0 means every check
passed, 1 that one failed, and 2 that a check could not run. `docs/scripts.md`
carries its limits.

### Make an environment change

A rule that governs how the agent works across every project belongs in
`config/CLAUDE.md`, on a `<prefix>/<words>` or `<prefix>/<n>-<words>` branch
named for the task or its one issue, past the review gate. That file's
Environment changes section decides where a change belongs, and
`docs/runbook.md` carries the before-commit procedure.

## Documentation

`docs/README.md` indexes every document under `docs/`.
