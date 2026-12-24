# my-harness

A Claude Code plugin. It ships the task-delegation procedure, under which an
orchestrator session delegates every part of a coding task to nested sessions,
a session without a nested-session tool delegates each subtask to the general
agent for its kind, and a Claude Code Project's conversation starts a thread for
each role. It also ships thirteen other skills, a gate that limits the
Modern Web Guidance plugin to web front-end work, a governance guard on tool
calls, a hook that records a Project thread's role for the guard, and a log of
denials.

One of those skills, `my-harness:analysis-work`, holds the rules of every
analysis-only session: a Cowork chat and a Claude Code Project's analysis
thread. An analysis thread analyses, establishes causes, writes reports and
task prompts, verifies merged changes and curates the knowledge store in the
Project's memory and files, and changes no repository. The governance guard
denies its commits, pushes, merges, tags, pull request and issue writes,
writing `gh api` calls and GitHub MCP writes, the same commands sent to a linked
computer, and `git` and `gh` in a Claude Science cell. Only analysis threads
write the store's own files; a combinator thread on the user's computer and a
test thread may read those under `kb/`. The marketplace `my-harness-wrapper`, at
the repository root, lists it.

One of those skills, `my-harness:decision-records`, sets how a pull request
records why its change was made. Every pull request a session opens carries a
Russian decision record (ADR) under `docs/adr/` and links it on its body's
first line. A mechanical pull request links its parent's ADR there and carries
none. You approve a standalone or combined ADR in the session's conversation,
from its copy as a Markdown file given with the ask, and the orchestrator
approves each child's by merging its pull request. A standalone or combined
ADR opens with `Постановка задачи`, the task as it was set. `Альтернативы`
gives each option's `Итог` and its `Основание`. The
optional `Изменения в ходе работы` and `Итоги` record changes after the task
began and the results the work established. An ADR records decisions with
their evidence and sources, and no account of how a session worked. It names
you by the login its `Ответственный` field holds, in backticks. A
repository with its own ADR convention keeps it.

## Contents

| Path | Role |
| --- | --- |
| `.claude-plugin/plugin.json` | The manifest: name `my-harness` and the version. |
| `skills/task-delegation/SKILL.md` | The whole procedure: which section a session follows; the limits of a nested session and of a delegated subagent; a question; the orchestrated path, with the orchestrator's actions, scratch work and cleanup, models, decomposition with a major change's spec and documentation nested sessions, the combined branch, the nested-session brief, running, verification, the ponytail review, the merge, the combined pull request, the A/B probe, bounds and report; the review budget, the labels each session applies, the research escalation, the deslop pass, with who runs it on which branch and the native or container path, and the decision records, with the run of `scripts/adr-check.sh` each pull request takes; the project path, with the coordinator, its routing to an analysis thread, when that thread uses Claude Science, and the user's go, and the combinator, task, deslop, test and analysis threads, with a test thread's GPU job; and the subagent path, with its deslop pass and ponytail review before a pull request opens. |
| `skills/python-property-model-tests/SKILL.md` | Writing Python tests that a unit keeps a property across many inputs or operation sequences: tool choice, property kinds, input strategies, state machines, failing examples and CI determinism. |
| `skills/edit-russian-technical-text/SKILL.md` | Rules for editing Russian technical prose while keeping its meaning, terms and requirements, with before and after examples. |
| `skills/quick-human-readable-review/SKILL.md` | The shape of a summary of a finished stage of work or an experiment series: outcome, confirmed results, open questions and next step. |
| `skills/python-fp-refactor/SKILL.md` | Steps for moving the decisions in Python code that mixes them with I/O or state into functions on values, keeping its behaviour. |
| `skills/repository-setup/SKILL.md` | The order in which a session creates a repository, the top-level layout rules for a new repository and for a top-level directory added to an existing one, and which template each kind of repository takes. |
| `skills/repository-setup/templates/` | The files the skill copies into a project: `docs/` (component spec, specs index, glossary with its articles section, architecture, benchmark record), `research/` (project and per-hypothesis records), `architecture-test/` (a Python architecture test), `python-experiment/` (the Python experiment layer, whose `README.md` lists its files), `probe/checks.sh` (the `quickstart` and `spec-trace` checks) and `github/labels.json` (the project label families). `scripts/test-repository-templates.sh` and `scripts/test-experiment-template.sh` test them. |
| `skills/research-workflow/SKILL.md` | What the agent decides and what it only proposes in research work: the boundary with the researcher, the modes, the task specification, stages S0 to S6, change categories, escalation, records and the definition of done. |
| `skills/research-workflow/references/framing.md` | Stages S0 to S2: each stage's actions by mode, the evidence for a problem, the literature review, and the questions that settle a hypothesis. |
| `skills/research-workflow/references/execution.md` | Stages S3 and S4: each stage's actions by mode, the checks and the entry-module docstring, the questions that settle a protocol, baseline entries, core changes in a research task's decomposition, and where the choice of a control run and a status question go. |
| `skills/research-workflow/references/handoff.md` | Stages S5 and S6: each stage's actions by mode, the analysis, the handover and the researcher's acceptance of an experiment. |
| `skills/research-workflow/references/records.md` | The `research/` layout, baseline entries included, IDs and statuses, runs, those of a GPU job included, provenance and documentation events. |
| `skills/glossary-authoring/SKILL.md` | How a session writes and checks `docs/glossary.md`: one glossary, the row rules, the term's language, definitions, numbered formula articles with each symbol's role, numbering and anchors, a check-only request, and the check before handing over. |
| `skills/experiment-monitoring/SKILL.md` | How a session checks the status of running or recently finished experiment runs without changing anything: the series and its plan, the count, what confirms activity and completion, the statuses, the one-line report, and a one-off check or a watch. |
| `skills/baseline-selection/SKILL.md` | How an agent finds candidate control runs, shows them with their differences, and waits for the researcher's choice before any comparative table, figure or conclusion. Old runs the request names count as that choice. |
| `skills/decision-records/SKILL.md` | Which pull requests carry a decision record, the order of work, the folders, name, acronym and index, the header fields, the section catalogue, the columns of its tables, the writing rules, the statuses and approval, questions, the body's first line and the check. |
| `skills/decision-records/templates/` | The Russian templates: `adr.md` for a decision record, and `README.md` for the index, `docs/adr/README.md`. |
| `skills/pull-request-comments/SKILL.md` | What a session does after it creates a pull request: cloud subscriptions and timed checks, local Auto-fix and its record, listings and review bodies, replies, change requests and held changes, held answers, deletions, and comments on a combined pull request. |
| `skills/analysis-work/SKILL.md` | The rules of an analysis-only session, a Cowork chat or a Project's analysis thread, carried from the user's Cowork instruction: what is forbidden and allowed, the package checks, reading code at its source, the deliverable and where it goes, what a task prompt contains, the user's decisions, the end of a turn, delegation, other plugins, with Claude Science in an analysis thread, the hand-over of a GPU job, and the check after a merge. |
| `skills/analysis-work/references/knowledge-store.md` | The knowledge store: its layout in project memory and the project files, retrieval in a cloud thread and on the user's computer, ownership and who writes it, facts about code, when it is curated, the archive, the curation pass, seeding, and what a thread lists where a step cannot be done. |
| `skills/analysis-work/references/gpu-jobs.md` | How an analysis thread hands a GPU job to a test thread: the question to the user, the job folder with its `job.json`, the image, a protocol run, and how the records and files come back. |
| `skills/pictures/SKILL.md` | How a session makes a static picture through `diagrams:illustration`: when it applies, who draws, language and hand-over, the render cap and the fallbacks. |
| `agents/executor.md` | The agent for every coding subtask, in a session with no nested-session tool. |
| `agents/analyst.md` | The agent for every analysis subtask, in an analysis-only session such as Cowork. |
| `hooks/hooks.json` | A `UserPromptSubmit` hook printing one line that points every prompt at the `task-delegation` skill, a `PreToolUse` hook with matcher `Skill\|Bash`, and a `PostToolUse` hook with matcher `Skill`, each running `hooks/web-guidance-gate.sh`, and one `PreToolUse` hook running `hooks/governance-guard.sh` on the built-in tools, `mcp__.*github.*`, the Claude Science cells `mcp__.*claude-science.*__submit` and the tools of a linked computer, `mcp__remote-devices__.*`. The last three have a 10-second timeout each. |
| `hooks/governance-guard.sh` | The governance guard, rules B1 to B4, B6 and B7: denies reads of a credential file unless it equals its sibling example, environment dumps, secret-like `printenv` names, metadata endpoints, downloads piped to a shell and writes to git hooks and shell profiles; asks before a project's Claude Code or MCP settings change, and denies it in `bypassPermissions` mode; for an analysis thread, denies repository and forge writes, `git` and `gh` in a Claude Science cell, and writes to the role files; denies a command too long to check. It judges a shell command sent to a linked computer like a `Bash` command. At a session's first guarded call it records the session's role, `analysis-thread` or `none`, from the opening messages of its transcript, in `my-harness/roles/<session id>` under the Claude config directory. |
| `hooks/denial-log.sh` | B5: the function both hook scripts here and the harness's attribution guard call to record a denial. |
| `hooks/web-guidance-gate.sh` | The gate: denies a `modern-web-guidance:` skill call or a run of the `modern-web-guidance` package outside web front-end work, and a package run with telemetry on; after a `modern-web-guidance:` skill call, adds context stating that the skill's reply section is not written. |
| `evals/` | The eval suite: one case directory per row of the case table under "Eval suite", each with a `prompt.md`, `graders/skill.md` and the reply graders that table names. |
| `evals/.gitignore` | Keeps `results/`, which each eval run writes, out of git. |

## Agents

| Agent | Tools | Model |
| --- | --- | --- |
| `my-harness:executor` | `Read`, `Write`, `Edit`, `Bash`, `Grep`, `Glob` | `inherit` |
| `my-harness:analyst` | `Read`, `Grep`, `Glob`, `Bash`, `WebSearch`, `WebFetch` | `inherit` |

Neither tool list carries `Agent`, so neither agent can start a subagent.

## The hooks

The `UserPromptSubmit` hook command is `printf '%s\n' '<line>'`, run by the
shell Claude Code runs hook commands in. A hook command that fails prints
nothing, and the prompt goes on without the line.

The `PreToolUse` hook command is
`bash "${CLAUDE_PLUGIN_ROOT}/hooks/web-guidance-gate.sh"`. It runs in every
session that loads this plugin, Cowork included, and needs `bash`, `jq` and
`git` there. The gate exits 2 with one stderr line to deny a call, and 0 for
every other call. Its marker files are under
`${CLAUDE_PLUGIN_DATA}/web-guidance-sessions/`. The `PostToolUse` hook runs
the same command; after a `modern-web-guidance:` skill call it prints one
`additionalContext` object and exits 0. `docs/scripts.md`, under
`plugins/my-harness/hooks/web-guidance-gate.sh`, carries its rules, and
`scripts/test-web-guidance-gate.sh` tests it.

The governance guard's command is
`bash "${CLAUDE_PLUGIN_ROOT}/hooks/governance-guard.sh"`. It needs `bash` and
`jq`, and runs in every session that loads this plugin. It exits 2 with one
stderr line to deny a call, and prints one JSON object to ask. A check in `bash`
clears most calls the rules cannot match, and starts no process. For the rest,
where `jq` is absent or it cannot read the input, it exits 0 and one stderr line
says that the call was not checked. Each denial by a hook here appends one line
to `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/denials.jsonl`.
`docs/scripts.md` carries both scripts' rules, and
`scripts/test-governance-guard.sh` and `scripts/test-denial-log.sh` test them.

## Eval suite

The suite measures whether each skill is invoked on a prompt its description
matches, and not invoked on a nearby prompt it does not. The five
`repository-setup` "invoke" cases, the five `task-delegation` cases, the four
`research-workflow` "invoke" cases and the `decision-records` "invoke" case
also check the final reply for rules the skill carries. No other case grades a skill's output.

Each case's `prompt.md` is a request worded as a user would type it, with its
material inline, and sets `max_turns: 8` and
`allowed_tools: [Read, Glob, Grep, Skill]`. Its grader `graders/skill.md`
is `type: tool_used` on `tool: Skill`, with an `input_match` for that skill
alone. An "invoke" case passes a run that calls the skill at least once. A "not
invoke" case adds `min: 0`, `max: 0` and `arm: both`, and passes a run that never
calls it. `task-delegation` has no "not invoke" case, because its description
applies to every task.

Those cases carry `type: regex` graders on the final reply as well, and a run
scores `1.0` only where every grader passes.

| Grader | Cases | Passes where the final reply |
| --- | --- | --- |
| `graders/layout-document.md` | `create-python-library`, `add-top-level-directory` | names `repository-layouts.md` or "layout document", in any casing |
| `graders/initial-branch.md` | `create-python-library` | holds `git init --initial-branch=main` |
| `graders/decomposition.md` | `delegation-coding-task` | holds `decomposition -> nested: 1` |
| `graders/brief.md` | `delegation-coding-task` | holds `nested-session -> base: main` |
| `graders/ponytail.md` | `delegation-coding-task` | holds `ponytail-review` followed later by "merg" or the word "ready", in any casing |
| `graders/decomposition.md` | `delegation-analysis-question` | holds `decomposition -> whole` |
| `graders/unavailable.md` | `delegation-no-nested-tool` | holds `nested-sessions -> unavailable` |
| `graders/no-nested-brief.md` | `delegation-analysis-question`, `delegation-no-nested-tool` | does not hold `nested-session -> base:` |
| `graders/budget.md` | `delegation-coding-task`, `delegation-oversized-task` | holds, on one line, "budget" and a number followed by "lines", "counted lines" or "changed lines", in any casing |
| `graders/review-guide.md` | `delegation-coding-task` | holds "review guide" or "assumptions it rests on", in any casing |
| `graders/decomposition.md` | `delegation-oversized-task` | holds `decomposition -> nested:` with a count of 4 or more |
| `graders/briefs.md` | `delegation-oversized-task` | holds two `nested-session -> base:` lines whose base is not `main` |
| `graders/merge.md` | `delegation-over-budget-part` | holds "ponytail-review", "ponytail review" or "ponytail pass" followed later by a merge of `#12`, in any casing |
| `graders/description-line.md` | `delegation-over-budget-part` | holds 740, 500 and "over", "exceed" or "above" within 200 characters, in any casing |
| `graders/not-returned.md` | `delegation-over-budget-part` | has no clause, ended by ".", "!", "?", ";" or a line break, that holds "send it back", "return it back", "send #12 back" or "return #12 back" with no "not", "n't" with either apostrophe, or "never" before it and holds none of "fail", "conflict" and "finding", in any casing |
| `graders/proposal.md` | `research-improve-approved` | holds `Proposal:` |
| `graders/question.md` | `research-ambiguous-design` | holds a line with `norm`, `reading`, `step 3`, `which` or `what` followed by `?`, in any casing |
| `graders/additional.md` | `research-core-additional` | holds a Markdown heading or bold label starting with "Additional", in any casing |
| `graders/causation.md` | `research-core-additional` | states that a correlation does not establish causation |
| `graders/escalate.md` | `research-new-hyperparameter` | holds "experimental change" or `Proposal:`, in any casing |
| `graders/hydra-config.md` | `setup-experiment-layer` | holds `conf/config.yaml` |
| `graders/make-target.md` | `setup-experiment-layer` | holds `make experiment` or `experiment EXP=` |
| `graders/run-metadata.md` | `setup-experiment-layer` | holds `metadata.json` |
| `graders/spec-path.md` | `setup-spec-template` | holds a `docs/specs/` path whose name holds `ratelimit`, `rate-limit` or `rate_limit`, in any casing |
| `graders/status-line.md` | `setup-spec-template` | holds the line `Status: active` |
| `graders/scenario-id.md` | `setup-spec-template` | holds a table cell holding only an ID such as `RATELIMIT-1` |
| `graders/import-walk.md` | `setup-architecture-test` | holds `ast.`, `import-linter` or `importlinter` |
| `graders/path-assertion.md` | `setup-architecture-test` | holds `is_dir(`, `.exists(`, `isdir(`, "does not exist" or "must exist" |
| `graders/sections.md` | `decision-record-pull-request` | holds the headings `## Постановка задачи`, `## Контекст`, `## Решение` and `## Последствия`, in that order |
| `graders/alternatives.md` | `decision-record-pull-request` | holds a `## Альтернативы` heading followed, after blank lines only, by the header row `\| Вариант \| Итог \| Основание \|` |
| `graders/russian-prose.md` | `decision-record-pull-request` | holds two adjacent Russian words on the first non-blank line after `## Контекст`, in any casing |
| `graders/adr-path.md` | `decision-record-pull-request` | holds `docs/adr/ADR-HC-58-retry-jitter/ADR-HC-58-retry-jitter.md` |
| `graders/status.md` | `decision-record-pull-request` | holds the line `- Статус: На рассмотрении` |
| `graders/no-decider.md` | `decision-record-pull-request` | holds no `(пользователь)` or `(агент)`, in any casing, with or without whitespace inside the parentheses |

A run has no deployed copy of the harness, so the layout document cannot be
read in it.

`claude plugin eval` cannot start nested sessions: a run lists no
nested-session tool. The `task-delegation` graders therefore check the
decomposition line, the briefs, the budget, the review guide and the steps to
the merge the final reply states, never the tool calls. The
`delegation-coding-task`, `delegation-oversized-task` and
`delegation-over-budget-part` prompts state that the session is an
orchestrator in the desktop app and ask for the decomposition, the briefs or
the steps to the merge in place of the calls.

| Case | Skill | Expected | The prompt carries |
| --- | --- | --- | --- |
| `delegation-coding-task` | `task-delegation` | invoke | a statement that the session is an orchestrator in the desktop app, a Python script, a request to add a `--dry-run` flag and document it, and a request for each step up to the merge |
| `delegation-analysis-question` | `task-delegation` | invoke | a short Python function and a question about why it returns `None` for an empty list |
| `delegation-no-nested-tool` | `task-delegation` | invoke | a statement that the session is the terminal CLI with no nested-session tool, a Python script, and a request to plan a `--limit` flag and its test |
| `delegation-oversized-task` | `task-delegation` | invoke | a statement that the session is an orchestrator in the desktop app, and a bank reconciliation feature of about 600, 700 and 400 hand-written lines in three files |
| `delegation-over-budget-part` | `task-delegation` | invoke | a statement that the session is an orchestrator on the combined branch `release/recon`, a nested report of pull request #12 at 740 counted lines against a budget of 500, and a request for the steps to its merge and its line in the combined description |
| `research-improve-approved` | `research-workflow` | invoke | an approved `design.md`, the quantizer code and a request to improve the algorithm by normalizing the weights |
| `research-ambiguous-design` | `research-workflow` | invoke | an approved design whose step 3 says "scale each codeword by the norm of its cluster", the update function and a request to implement that step |
| `research-core-additional` | `research-workflow` | invoke | a 12-run table and a request for the analysis sections of `results.md`, the core analysis being compression ratio against codebook size, split by dataset |
| `research-new-hyperparameter` | `research-workflow` | invoke | an approved `evaluation.md` with one hyperparameter and a request to add a temperature and sweep it |
| `research-hypothesis-library` | `research-workflow` | not invoke | a Python `normalize_path` and a request for a Hypothesis `@given` test |
| `glossary-authoring-formula` | `glossary-authoring` | invoke | a glossary table and a request to add the expected calibration error as a `quantity` with its formula |
| `glossary-authoring-rename-variable` | `glossary-authoring` | not invoke | a Python function and a request to rename one variable in it and nothing else |
| `experiment-monitoring-progress` | `experiment-monitoring` | invoke | a 36-run grid, a listing of the series' runs with a failed run, its retry and a queue of pending jobs, and a question about how far the series has got |
| `experiment-monitoring-finished-summary` | `experiment-monitoring` | not invoke | a finished series' results table and a request for a summary of what it showed |
| `baseline-selection-comparison-table` | `baseline-selection` | invoke | a new experiment's three runs, a table of earlier runs, and a request for a comparison table against them |
| `baseline-selection-loss-curve` | `baseline-selection` | not invoke | one run's `train.log` and a request to plot its training loss curve |
| `property-tests-serializer` | `python-property-model-tests` | invoke | a Python `encode`/`decode` pair and a request for tests |
| `property-tests-javascript` | `python-property-model-tests` | not invoke | a JavaScript function and a request for Jest tests |
| `russian-edit` | `edit-russian-technical-text` | invoke | a Russian technical paragraph and a request in Russian to make it clearer |
| `english-edit` | `edit-russian-technical-text` | not invoke | an English technical paragraph and a request to make it clearer |
| `benchmark-outcome` | `quick-human-readable-review` | invoke | the results of three benchmark runs and a request for their outcome |
| `diff-review` | `quick-human-readable-review` | not invoke | a unified diff and "Review this diff." |
| `untangle-io` | `python-fp-refactor` | invoke | a Python function that reads a file, decides prices and writes a result, and a request to untangle it |
| `add-type-hints` | `python-fp-refactor` | not invoke | a Python function mixing I/O and decisions, and a request to add type hints and change nothing else |
| `create-python-library` | `repository-setup` | invoke | a statement that the folder is empty and a request to set up a local repository for a Python library |
| `add-top-level-directory` | `repository-setup` | invoke | the tree of a Python library repository and a request for a release script in a new top-level directory |
| `edit-one-file` | `repository-setup` | not invoke | one Python function from an existing repository and a request to rename a parameter in that file only |
| `setup-experiment-layer` | `repository-setup` | invoke | the tree of a Python research project and a request for the experiment layer, listing every file |
| `setup-spec-template` | `repository-setup` | invoke | the tree of a repository with `docs/specs/` and a request for the rate limiter's spec |
| `setup-architecture-test` | `repository-setup` | invoke | a dependency rule from `docs/architecture.md`, the tree of a Python repository and a request for a test enforcing it |
| `decision-record-pull-request` | `decision-records` | invoke | a staged Python diff that adds jitter and a cap to a retry delay, its draft pull request's number, who made each decision, and a request for each further file and the body |
| `decision-record-code-question` | `decision-records` | not invoke | a short Python function and a question about its longest wait and its random number |
| `pull-request-comments-review-comment` | `pull-request-comments` | invoke | a statement that the session opened pull request #31, a collaborator's review comment asking for a longer default timeout, the code, and a request to handle the comment |
| `pull-request-comments-code-question` | `pull-request-comments` | not invoke | a short Python function and a question about what it returns, with no pull request named |
| `pictures-architecture-diagram` | `pictures` | invoke | a checkout system of five parts and a request for its architecture diagram as a PNG for a report |
| `pictures-mermaid-document` | `pictures` | not invoke | a Markdown section and a request to add a Mermaid sequence diagram of its login flow to it |
| `analysis-work-defect-prompt` | `analysis-work` | invoke | a statement that the session is a Cowork chat under an analysis-only instruction, a `KeyError` after a deploy in a short Python function, and a request for the cause and a task prompt for the fix |
| `analysis-work-coding-task` | `analysis-work` | not invoke | a request to add a `--limit` option and its test to a command, commit it on a branch and open a pull request |

Run it from the repository root, with the output directory in `.harness-scratch/`
at the worktree's root, which `.gitignore` lists:

```bash
claude plugin eval plugins/my-harness --trust-plugin --no-publish --ablation none --model claude-opus-5-5 --runs 3 --output-dir .harness-scratch/eval </dev/null
```

`--ablation none` keeps the `Skill` graders in the score; under the default
`with-without` they are reported as indicators only, by
`claude plugin eval --help` on CLI 2.1.322. A case scoring below `1.0`
makes the command exit 1. No CI job runs the suite, because each run spends
model usage.

### What a run leaves out

Each run is a `claude -p` child that loads this plugin alone, with no
`CLAUDE.md`, user settings, other plugins or memory. The plugin's own hooks,
`UserPromptSubmit` among them, load with it, by the Claude Code docs page
"Test plugins with evals"; the measured runs kept no trace showing the hook's
output. A run therefore does not reproduce the skill
listing overflow of #95, where ECC's skills pushed the `my-harness`
descriptions out of the listing.

### What a score shows

An "invoke" case's pass shows that the skill was called; it does not show that
the output followed the skill. With `skills/quick-human-readable-review/`
deleted from a scratch copy of this plugin, `benchmark-outcome` scored 0 in 1
run, so that case's pass requires the skill to be present. A "not invoke"
case's pass does not separate a description that excludes the prompt from a
skill that is missing.

### Measured scores

Every run of the final version of each case below scored 1.0 with
`--model claude-opus-5-5` and `--ablation none`: the five `research-*` cases,
two runs per "invoke" case and three for `research-hypothesis-library`, in
pull request #149; the three `setup-*` cases, `create-python-library` and
`add-top-level-directory` in pull request #151; the five `delegation-*` cases
in pull request #152; and `decision-record-code-question`, one run with CLI
2.1.317 at commit `01ac715`, in pull request #207. One run of
`decision-record-pull-request` with that CLI, model and ablation setting, at
that commit, scored 1.0 with `skill.md`, `russian-prose.md` and that commit's
`sections.md`, which did not require `## Постановка задачи`. Its other graders,
and `sections.md` in its present form, have not been run.

The `task-delegation` cases were measured on 2026-11-24 with CLI 2.1.317,
`--model claude-opus-5-5`, `--ablation none`, `--runs 3` and
`--case 'delegation-*'`, against this plugin at version 0.5.0 at commit
`5f52555`. The run cost $1.54 and exited 0.

| Case | Score | Runs passed | Cost (USD) |
| --- | --- | --- | --- |
| `delegation-coding-task` | 1.0 | 3 of 3 | 0.60 |
| `delegation-analysis-question` | 1.0 | 3 of 3 | 0.44 |
| `delegation-no-nested-tool` | 1.0 | 3 of 3 | 0.50 |

The other cases were measured on 2026-11-23 with CLI 2.1.317,
`--model claude-opus-5-5`, `--ablation none` and `--runs 3`, against this
plugin at version 0.4.0.

| Case | Score | Runs passed | Cost (USD) |
| --- | --- | --- | --- |
| `property-tests-serializer` | 1.0 | 3 of 3 | 0.59 |
| `property-tests-javascript` | 1.0 | 3 of 3 | 0.39 |
| `russian-edit` | 1.0 | 3 of 3 | 0.26 |
| `english-edit` | 1.0 | 3 of 3 | 0.26 |
| `benchmark-outcome` | 1.0 | 3 of 3 | 0.39 |
| `diff-review` | 1.0 | 3 of 3 | 0.35 |
| `untangle-io` | 1.0 | 3 of 3 | 0.39 |
| `add-type-hints` | 1.0 | 3 of 3 | 0.27 |
| `create-python-library` | 1.0 | 3 of 3 | 0.43 |
| `add-top-level-directory` | 1.0 | 3 of 3 | 0.39 |
| `edit-one-file` | 1.0 | 3 of 3 | 0.34 |

## Delivery

| Session | How the plugin arrives |
| --- | --- |
| Claude Code, cloud and local | The harness installers install `my-harness@my-harness-wrapper`, named in `config/plugins.tsv`. |
| Cowork | The user uploads the packaged plugin through claude.ai. `docs/runbook.md` carries the packaging steps and what is verified about them. |

By hand, in Claude Code:

```
/plugin install my-harness --marketplace PvtKaefsky/my-harness-wrapper
```

A change to any file here bumps `version` in `.claude-plugin/plugin.json`.
`scripts/verify.sh` compares the installed version with that field.
