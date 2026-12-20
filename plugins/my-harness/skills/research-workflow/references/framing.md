# Framing: S0 to S2

Each section gives the stage's actions grouped by mode, then the agent's
rules. The modes are defined in `SKILL.md`.

## S0 Opportunity

| Mode | Actions |
| --- | --- |
| Human-owned | Stating the problem; judging its research and practical value |
| AI-assisted | Analysing applications and use cases |
| AI-executable | Finding evidence that the problem exists; finding estimates of its scale; drafting the evidence records |
| Human-verified | The evidence that the problem exists |

Rules:

- The evidence that the problem exists states who meets the problem, under
  which conditions, how its size is measured, and where a solution would
  show.
- The evidence states its own limits.

The problem and its motivation go to `research/project.md`.

## S1 Prior work

| Mode | Actions |
| --- | --- |
| Human-owned | Approving the research direction |
| AI-assisted | Comparing the proposed solution with existing ones; finding directions for novelty; drafting alternative directions |
| AI-executable | Finding relevant work; organising existing approaches |
| Human-verified | The main sources and claims |

Rules:

- The search never rests on keyword matches alone.
- Each related work is compared on its problem, its mechanism and its
  conditions of applicability.
- Finding no results is reported as a search outcome, never as evidence that
  no such work exists.
- Every material claim cites its source in `research/references.bib`.
- Work that could make the hypothesis obsolete is listed in its own section.
- The review uses `ecc:scientific-thinking-literature-review` where the
  session lists it.
- The review states the limits of the search it made.
- The review lists fallback directions.
- The review keeps a published result apart from the project's intended
  contribution.

The review goes to `research/state_of_art.md`.

## S2 Hypothesis

| Mode | Actions |
| --- | --- |
| Human-owned | Formulating the hypothesis; setting its scope |
| AI-assisted | Proposing alternative formulations; decomposing it into sub-hypotheses; finding counterexamples; formalising the mathematics; drafting glossary rows |
| Human-verified | That the formalisation matches the researcher's intent |

Rules:

- The hypothesis is a refutable claim, quantitative or qualitative.
- The agent never replaces the hypothesis with one easier to test, and never
  widens its scope.
- The agent marks which statements follow from the formulation and which are
  added assumptions.
- The agent proposes ways to refute the hypothesis.
- For a new or materially changed hypothesis, the agent asks the researcher
  for:
  - the claim to test;
  - its scope;
  - the observation that would refute it.
- Where the answers are already known, the agent proposes a short
  formulation for the researcher to confirm.
- Until the researcher answers, the agent may read and offer options. It
  approves nothing and starts no design or implementation.
- The agent does not ask again about a decision the researcher has approved
  and that has not changed.
- Glossary rows cover concepts, mathematically distinct quantities and exposed
  hyperparameters, never classes or helper functions, and avoid nonstandard
  terms.
- New terms go through `my-harness:glossary-authoring`, and each names its
  code identifiers where they are known.
