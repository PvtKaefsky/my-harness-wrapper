---
name: experiment-monitoring
description: Sets how a session checks the status of running or recently finished experiment runs, meaning progress, epochs, folds, a queue or a failure, and reports it one line per series without changing anything. Use when the user asks how far a series or run has got, whether it is still running, or why it stopped; not for the outcome or summary of a finished series, which quick-human-readable-review covers.
---

# Experiment monitoring

This skill governs a status check on experiment runs that are running or have
recently finished. Where this skill and the session's instructions conflict,
the instructions win. The outcome or summary of a finished series goes to
`my-harness:quick-human-readable-review`.

## Read only

A status check only reads. It starts, resumes and stops no run, and changes no
configuration, run output or record. A change the check shows is needed is a
proposal in the reply.

## The series and its plan

The check first fixes which series it reports on and what one unit of progress
is: an epoch, a fold, a configuration or a job.

| Order | Source of the plan |
| --- | --- |
| 1 | The "Planned grid" of the hypothesis's `evaluation.md` and its `experiments/<name>.yaml` |
| 2 | The series' runs under `runs/`: each run's `config.yaml` and `metadata.json` |
| 3 | A queue or a tracker that holds the series |

- An archived run, a pilot, a cancelled run or a run under another protocol
  does not stand for the current series.
- Where several paths could hold the series, the check matches them by run ID,
  configuration and start time before counting.

## Counting

- The check counts the unique units the plan sets against the units with a
  confirmed success. A retried unit counts once.
- Stages with different denominators, such as tuning and the final evaluation,
  are counted apart, each with its own denominator.
- A count whose denominator is unknown gets no percentage.
- A last line that is still being written is read again later, before it
  counts.

## Confirmation

| State | Confirmed by | Never confirmed by alone |
| --- | --- | --- |
| Active | the queue's status for the series, a process matched to the series, or the series' own log changing | a busy GPU, or a file that exists |
| Completed | the protocol's signs together: the plan covered, a final status in `metadata.json`, the metrics and every required output | a `best` checkpoint, which can appear before the run ends |

## Statuses

| Status | Meaning |
| --- | --- |
| queued | waiting in a queue for the series |
| running | active, as confirmed above |
| completed | completed, as confirmed above |
| interrupted or failed | stopped before the plan was covered; the exact error is given where one is kept |
| will not continue | stopped, and the researcher or the queue shows that nothing will resume it |
| unconfirmed | the evidence settles none of the above |

- A machine that is offline, or a log that has gone quiet, proves no stop.
  Without other evidence, the status is unconfirmed.
- The report gives the time of the last confirmed check.
- A lack of progress is judged against the interval at which the series
  usually writes, never against a fixed threshold.

## The report

The report gives one line per series:

```
<project> / <run or series>: <status>; <done>/<planned> <unit>; <what changed, or what blocks it>
```

- A line may add a link or a short path to the evidence behind it.
- Each stage with its own denominator gets its own count in the line.
- The report gives no time estimate unless the series has a stable speed that
  is comparable across its units.
- The report gives no raw logs or data where a count and a cause are enough.
- A one-off check reports even when nothing changed. Where no active run is
  confirmed, the report says so.

## Where the check runs

- A status check runs once, unless the user asks for a recurring watch.
- A run on the user's computer is checked by a test thread on that computer,
  since a cloud thread cannot see it.
- In a Claude Code Project, a decision this skill asks the researcher for
  follows the rule `my-harness:task-delegation` sets on the project path for a
  researcher decision.

## A recurring watch

- A watch starts only when the user asks for one.
- A watch is never a scheduled job or `/loop` in a session that starts nested
  sessions over Remote Control.
- A watch reports only to the conversation.
- A watch keeps its last confirmed report and does not send it again
  unchanged.
- A watch reports only material progress, completion, a confirmed failure or a
  new obstacle.
- A watch ends when every watched run has a final status or the user cancels
  it.
