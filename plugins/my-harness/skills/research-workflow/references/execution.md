# Execution: S3 and S4

Each section gives the stage's actions grouped by mode, then the agent's
rules. The modes are defined in `SKILL.md`.

## S3 Implementation

| Mode | Actions |
| --- | --- |
| Human-owned | The algorithm's mathematics; any change to it |
| AI-assisted | Drafting `design.md`; the implementation plan |
| AI-executable | Writing the code and its unit and integration tests; checking the code against `design.md`; restructuring code without changing semantics |
| Human-verified | The algorithm's central steps; that the code matches the mathematics and the hypothesis |

Rules:

- Before coding, the agent lists the requirements `design.md` sets.
- Where `design.md` is ambiguous, the agent asks; it never picks the reading
  that is easiest to implement.
- The agent adds no normalisation, regularisation, heuristic or other change
  to the algorithm without the researcher's approval.
- Every deviation from `design.md` is recorded in the report and in the
  hypothesis's `history.md`.
- The agent reports every contradiction between `design.md`, the existing code
  and the mathematics.
- An optimisation keeps the algorithm's semantics.
- A hypothesis exposes one or two hyperparameters. A new hyperparameter is an
  experimental change and goes to the researcher as a proposal.
- The module docstring of hypothesis code names its `HYP-<n>`.
- Key computations are checked on small examples with expected values.
- Code and tests carry the IDs of the hypothesis they serve.
- The module docstring of each experiment's entry module states:
  - what it computes and why;
  - the data and conditions;
  - what is compared;
  - the metrics and the output files;
  - how to run it;
  - its `HYP-<n>`.
- That docstring is updated whenever the module's behaviour changes.

## S4 Protocol and runs

| Mode | Actions |
| --- | --- |
| Human-owned | The experimental conditions; the metrics and how they are read |
| AI-assisted | Drafting `evaluation.md`; the depth of control over randomness |
| AI-executable | Logging; experiment configurations; launching runs and collecting results; reproducing the baseline; running the approved grid |
| Human-verified | The protocol; that the baseline matches its published result |

Rules:

- The agent never changes approved experimental conditions.
- Every run saves its configuration; a run that overrides a parameter logs
  the override.
- Failed and interrupted runs are kept and recorded with their status.
- No outlier or result is removed without a rule written in `evaluation.md`.
- The agent compares the runs executed with the runs planned and reports
  every gap.
- The agent reports every difference between expected and observed behaviour.
- Each configuration runs at least three times. Three runs estimate spread;
  they do not establish statistical significance.
- At least one state-of-the-art baseline is reproduced to its published
  result. Every comparison and claim is made against the baseline.
- A modification is compared with the existing approach on the best
  configuration of each side, so neither side is under-elicited.
- Each run records every metric it can, since a metric added later costs
  new runs.
- Each metric in `evaluation.md` states what it measures, how, and how it is
  read.
- Where no logging framework or format is agreed, the agent asks.
- For a new or materially changed protocol, the agent asks the researcher
  for:
  - the factors varied and those held fixed;
  - the control;
  - the primary metric;
  - the unit of observation;
  - the repetition budget, at least three runs per configuration.
- The agent neither implements nor runs that protocol until the researcher
  answers.
- A protocol that needs a published baseline records each difference from the
  publication, and keeps the data, the evaluation and the tuning budget
  comparable.
- The resolved configuration of each run names the data version.
- Runs can be found by their parameters.
- A baseline that is its own point of reference lives in
  `research/infrastructure/baselines/<name>/` with its own configuration. The
  "Baselines" section of each `evaluation.md` that uses it links to it with a
  working relative link, and says what is taken for comparison. No baseline
  entry is created for a computation that is not a baseline.
- In a research task's decomposition, each experiment that needs a change to
  the project's core, meaning an algorithm, a model, a public interface or a
  shared pipeline, is its own part with its own pull request. A core change
  several experiments share is one part they depend on. A change only to
  experiment configurations, records or documentation needs no part of its
  own under this rule.

The main algorithm's hyperparameter grid widens only on the researcher's
approval, and only in two cases:

1. the hypothesis was not confirmed well enough, and executed runs give
   evidence that the modification moved the optimal configurations;
2. the result is already good and the claim needs strengthening.

## Control runs and status questions

In S3 and S4:

- the choice of a control run for a report goes to
  `my-harness:baseline-selection`;
- a question about the status of running or recently finished runs goes to
  `my-harness:experiment-monitoring`.
