# Handoff: S5 and S6

Each section gives the stage's actions grouped by mode, then the agent's
rules. The modes are defined in `SKILL.md`.

## S5 Analysis

| Mode | Actions |
| --- | --- |
| Human-owned | The questions the results must answer; interpreting the results against the hypothesis; the conclusion |
| AI-assisted | Finding patterns and anomalies; a preliminary interpretation |
| AI-executable | The requested figures; the statistics; additional checks |
| Human-verified | The statistical inferences |

Rules:

- `my-harness:baseline-selection` runs before any comparative computation,
  table, figure or conclusion.
- The core analysis is exactly what the researcher requested.
- The analysis states:
  - the unit of analysis;
  - the dependence between observations;
  - the effect size and its uncertainty.
- A causal claim needs a design that supports it.
- Each exploratory check names the question it tests and what would confirm
  it.
- Additional analysis sits under a Markdown heading that starts with
  `Additional analysis`, and each item names the claim it tests and why it is
  proposed.
- A correlation is never reported as causation.
- Where the data show an association the design does not support as causal,
  the analysis states that the correlation does not establish causation.
- A reply that carries or summarises the draft repeats that heading and that
  statement.
- Statistical significance is never reported as practical significance.
- An unexpected pattern gets proposed checks, never a claim of discovery.
- Every conclusion cites the run IDs it rests on.
- `results.md` cites no run whose metadata marks a dirty tree.
- The conclusion section of `results.md` is the researcher's; the agent
  leaves it empty or carries the researcher's words.

## S6 Handover

| Mode | Actions |
| --- | --- |
| Human-owned | The hypothesis's final status; accepting the handover, by the receiving researcher |
| AI-assisted | The short report |
| AI-executable | Collecting artifact links; appending to `history.md`; checking the package is complete |
| Human-verified | The scientific interpretation |

Rules:

- The agent never rewrites the research history.
- Every material change to the hypothesis or the protocol is recorded.
- Confirmed results, preliminary observations and open questions are kept
  apart.
- The report states which parts of the research were not done.
- The report links the data, configurations, logs and commits.
- Evaluation and acceptance stay marked pending until the researcher has
  checked them.
- A correction to a history file is a new dated entry that says what it
  corrects.
- Every link in the handover resolves.
- The configuration can be restored from the records the handover names.

## Accepting an experiment

The researcher accepts one experiment's result in words that name it by its
ID, by its pull request, or as a direct reply to its report. In a Claude Code
Project, those words count only as the project path of
`my-harness:task-delegation` states. Before that experiment's pull request
leaves draft:

- the checks of the accepted behaviour move into the project's regular test
  suite, without the full experiment, training, datasets or checkpoints;
- a dated entry goes into the hypothesis's `history.md` and into
  `research/history.md`, with the result, its key metric, the comparison's
  conditions, the limits and the links, and the entry does not call the change
  merged.

Merging stays under `my-harness:task-delegation`.
