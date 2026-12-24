---
name: baseline-selection
description: Sets how an agent finds candidate control runs, shows them with their differences and waits for the researcher to choose one before any comparative table, figure or conclusion. Use when a result is to be compared with earlier runs, a baseline or a previous version of the code; not for plotting or reporting a single run.
---

# Baseline selection

This skill governs the choice of the control run a report compares a result
with. Where this skill and the session's instructions conflict, the
instructions win. The researcher owns the choice, as
`my-harness:research-workflow` states for every scientific decision.

## Before the choice

Until the researcher chooses a control run, the agent may:

- read configurations and metrics;
- show single values of one run;
- gather material that does not depend on the choice.

It makes no comparative computation, table, figure or conclusion.

## Candidates

| Source | What it gives |
| --- | --- |
| The experiment's records under `research/HYP-<n>-<slug>/` | the runs the protocol names |
| `runs/` | each run's `config.yaml` and `metadata.json` |
| `research/infrastructure/baselines/<name>/` | baselines that are their own point of reference, each with its own configuration |

- The agent compares concrete runs, read from their configuration and
  metadata, never directory names alone.
- A link in a hypothesis document is a hint, never the choice.

## Comparability

A direct comparison needs the same:

- data and split;
- evaluation protocol;
- metric definition, direction and aggregation.

A resource measurement, such as time or memory, also needs the same hardware,
load and conditions.

- The agent lists each critical difference and each unknown. An unknown never
  counts as a match.
- An unfinished or incomparable run appears only as a reference.

## Shortlist

The shortlist uses three independent grounds. A run that meets several appears
once, with each ground it meets.

| Ground | Rule |
| --- | --- |
| Most matching parameters | Confirmed matches out of the fields checked, leaving out the experiment's own factor and fields that do not apply, with the key differences and unknowns. Many matching minor settings never offset an incompatible split or protocol. |
| Best on a metric fixed in advance | On a development or validation split, never on the test split the final claim rests on. A test-only result is a reference, and the agent states the risk of selecting after the fact. |
| The version before the change | A finished run whose `metadata.json` commit precedes the change. A revision with no finished run is only a source for a future control: the agent starts no run and switches no branch to find one. |

## Options

For each experiment, the agent shows:

| Column | Content |
| --- | --- |
| ID | a short ID for this choice |
| Path | the run's output path or baseline entry |
| Ground | the shortlist ground or grounds it meets |
| Difference or limit | the main difference, unknown or limit |

Below the options it gives a one-sentence recommendation and the question the
comparison serves.

Where no valid control exists, it says what did not match, and offers two
ways on: a report with no comparison, or getting the missing control first.

## The researcher's choice

- The agent asks the researcher to choose one or more IDs for each experiment,
  even when only one option is valid.
- An explicit, unambiguous choice the researcher already made for this report
  counts.
- Old runs the request names for the comparison are such a choice, and the agent
  compares with them without asking again. A named run that allows no direct
  comparison stays a reference, with no difference and no claim of an effect.
- These do not count: silence, the agent's own recommendation, a link in the
  hypothesis document, or a choice made for an earlier report.
- After a partial answer, only the confirmed comparisons go ahead.
- A chosen run that does not allow a direct comparison gets a reference format
  the researcher agrees to, never a claim of an effect.
- In a Claude Code Project, the choice counts only in the user's own words, in
  the thread that asks or as the app's copy the coordinator passes on, under
  the rule an ADR's approval follows. A paraphrase by the coordinator or the
  combinator never counts.

## After the choice

The report names, for each comparison:

- the chosen ID;
- its output path or revision;
- the metric;
- the limits of the comparison.

By default the agent edits no hypothesis document, run output or baseline
entry.
