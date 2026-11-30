---
name: decision-records
description: Sets how a pull request records why its change was made, in a Russian decision record (ADR) under docs/adr/, with its ID, sections, statuses, index and link line, and holds the ADR and index templates. Use before a pull request leaves draft or is reported ready, including when a staged change is prepared for a pull request, and when a fix changes a recorded decision; not for a question about code.
---

# Decision records

A decision record (ADR) states why a pull request's change was made. In this
skill, `<ACR>` is the repository's acronym, and `<n>` is the number of the
ADR's own pull request. Where this skill and the session's instructions
conflict, the instructions win.

## When it applies

- Every pull request a session opens carries its own ADR, except a mechanical one.
- A mechanical pull request is one that holds only a version bump, one that syncs a branch or resolves a conflict, or one that fixes a review, deslop, ponytail or probe finding. It links its parent's ADR, except as "Statuses" states.
- A fix that changes a recorded decision updates that ADR in the same pull request, unless the ADR has merged into the default branch. "Statuses" covers that case.
- The rules cover pull requests opened after they merge. No earlier pull request gets an ADR.
- A repository with its own ADR convention keeps it, and this skill's forms do not apply there.
- In a major change, `my-harness:task-delegation` decides who writes each ADR and the combined one.
- Where an ADR rule cannot be met, as where the check cannot run, the session stops and asks, and an open pull request stays a draft.

## Language

ADR headings and prose are Russian in every repository, an exception to the
Language rule for repository files. Pull request bodies, commits and code stay
English. The session invokes `my-harness:edit-russian-technical-text` by name
and checks the ADR's prose under it.

## Order of work

1. Push the first commit and open the pull request as a draft. Its number is `<n>`.
2. Take the acronym from the index, or set it as "The acronym" states.
3. Copy `templates/adr.md`, replace every placeholder, and delete each optional section and field that does not apply. Add the ADR's row at the top of the index table. Commit both through the review gate and push.
4. Set the pull request body's first line, as "The link line" states.
5. Run the check, as "The check" states, and fix what it fails.
6. Take the pull request out of draft or report it ready.

## Name, acronym and index

- The ID is `ADR-<ACR>-<n>`. The file is `docs/adr/ADR-<ACR>-<n>-<words>.md`, with no subdirectory, where `<words>` are the words of the pull request's branch, without its prefix and issue number.
- The combined ADR takes the combined pull request's number and the combined branch's words.
- `docs/adr/README.md`, copied from `templates/README.md`, declares the acronym on exactly one line, `Акроним: <ACR>`, then lists every ADR, newest first, with a column naming each child's parent. It is a log, exempt from the Documentation rule's ten-entry cap.
- Each ADR's pull request adds its index row. A child's parent cell stays empty until the combined ADR's part fills it.
- The first ADR creates `docs/adr/` and its index, an exception to the rule that an existing repository gets a template only on the user's request.

### The acronym

- The first ADR derives it: the first letter of each word of the repository's name, split on `-`, `_` and `.`, in upper case. A one-word name gives its first three letters in upper case. `my-harness-wrapper` gives `MHW`, and `rfcs` gives `RFC`.
- Every later ADR takes it from the index, so a renamed repository keeps its IDs.
- Where other repositories of the project are attached to the session, the session writing the first ADR reads the acronyms their indexes declare. On a clash it stops and asks. Otherwise its reply names the acronym for the user to confirm.

## Header

Each field is a line `- <field>: <value>` before the first `##` heading.

| Field | Value |
| --- | --- |
| `Статус` | One of the three under "Statuses" |
| `Дата` | The date the ADR was written, as `YYYY-MM-DD` |
| `Pull request` | `[#<n>](<pull request URL>)` |
| `Задачи` | The issues, such as `#12`, or `нет` where there is none |
| `Ответственный` | The `HARNESS_ASSIGNEE` login; where the variable is unset or empty, the session asks for it |
| `Родительское решение` | `[ADR-<ACR>-<n>](<file name>)`, the combined ADR's; in a child's ADR only, added by the combined ADR's part |

An ADR carries no model name and no session link.

## Sections

| Section | Include it |
| --- | --- |
| `Контекст` | Always: the problem and the facts the decision rests on |
| `Ограничения` | Where a constraint fixes the decision |
| `Решение` | Always: each decision, with who made it |
| `Последствия` | Always: what changes as a result |
| `Альтернативы` | Where more than one shape was considered, including each prompt default with its alternative |
| `Проверка` | For a measured claim: the metric, its baseline and new values, and the conditions of the run, as the Claims rule requires |
| `Риски и непроверенное` | For what was not checked |
| `Развёртывание` | For the steps the user must take |
| `Совместимость` | For a `BREAKING CHANGE` |
| `Исследование` | For the `HYP-<n>` and links to its records |
| `Дочерние решения` | In the combined ADR only: one table row per child, with `[ADR-<ACR>-<n>](<file name>)` in the first cell and `[#<n>](<pull request URL>)` in the second, each with the child's number |
| `Связанные решения` | Optional: links to other ADRs |
| `Открытые вопросы` | Optional: what is not decided yet |

In `Решение`, each decision ends with `(пользователь)` or `(агент)`, for who
made it. A task prompt's "Decided by the user" items are the user's, and its
defaults are the agent's.

## Statuses

| Status | Meaning |
| --- | --- |
| `Принято` | Set from the ADR's first commit, since the merge is the acceptance |
| `Заменено ADR-<ACR>-<n>` | Replaced by the ADR numbered `<n>` |
| `Отменено ADR-<ACR>-<n>` | Cancelled by the ADR numbered `<n>` |

After its merge into the default branch, an ADR changes only in its `Статус`
line. A later ADR's pull request sets that line and the `Статус` cell of its
index row. A fix that changes a decision in such an ADR carries its own ADR,
even where it would be mechanical.

## The link line

- The body links the ADR as the source of truth for why the change was made. Its first line is `ADR: <URL>`, the URL of the ADR's path on the pull request's base branch.
- A mechanical pull request links its parent's ADR there. Where the parent will have an ADR that is not yet at the mechanical pull request's head, the line links the path that ADR will have. Where the parent pull request is not open yet, the line is added once it opens.
- The combined-ADR part's pull request carries the combined ADR in place of its own, and its body links the combined ADR.

## The check

Before a pull request leaves draft or is reported ready, the session fetches
its base branch, saves the body the forge stores to a file outside the
repository, and runs this script from the deployed harness copy:

```bash
scripts/adr-check.sh <repo> <base> <head> [<pr body file> <pr number>]
```

| Pull request | Run |
| --- | --- |
| With its own ADR | With the body and its own number |
| Mechanical | With the body and its parent's number |
| The combined-ADR part's | With the body and the combined pull request's number |
| Mechanical, where the parent will have an ADR that is not yet at its head | Without a body and a number; not run where `docs/adr/README.md` is not at its head either |
| Mechanical, where the parent was opened before the rules merged and has no ADR to link | Not run |
| In a repository with its own ADR convention | Not run |

Exit 0 is a pass, 1 a failed check, and 2 a check that did not run. After exit 2, the session corrects the cause the script prints and runs the check again; where that cannot be done, the session stops and asks.

## Specs, research records and sources

- A spec states the current behaviour and changes with it. An ADR states why one change was made, and links the spec sections that change. The session's instructions on specs still apply.
- Scientific decisions are the researcher's, and `my-harness:research-workflow` governs their records. An ADR links those records in `Исследование` and duplicates none of them.
- An ADR links its sources. It copies no attached document or tracker text, under the Attached documents rule.
