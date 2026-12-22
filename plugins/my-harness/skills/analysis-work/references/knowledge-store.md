# The knowledge store

The knowledge store holds a Claude Code Project's state between changes. It is
kept in both stores a Project has: project memory and the project files.
Analysis threads curate it. A Cowork chat keeps none.

## Layout

| Store | Path | Holds |
| --- | --- | --- |
| Project memory | `MEMORY.md` | the index the product keeps, which points to each `kb-*` file |
| Project memory | `kb-state.md` | the current state: merges, deployed versions, open loose ends and the user's pending steps, and a one-line history entry per merge |
| Project memory | `kb-decisions.md` | the user's decisions, each with its date and where the user made it |
| Project memory | `kb-architecture.md` | an architecture map that points to repository paths at a named commit |
| Project memory | `kb-questions.md` | open questions, each with who can answer it |
| Project files | `kb/INDEX.md` | one row per folder and file under `kb/active/`, with its path and one line on what it holds, and one row for `kb/archive/` as a whole, marked not to load |
| Project files | `kb/active/<slug>/` | the full prompts, reports, verification records and packages of one change or analysis in progress |
| Project files | `kb/archive/<date>-<slug>/` | the working files of a finished change or analysis |

- In project memory, the store keeps `MEMORY.md`, the index the product keeps, and memory files named `kb-*`, which the store owns.
- `MEMORY.md` stays under 200 lines and 25 KB.
- A `kb-*` file holds curated summaries; the full documents live under `kb/`.
- `<slug>` names the change or the analysis. `<date>` is `YYYY-MM-DD`.
- An analysis thread that writes a new `kb/active/<slug>/` adds its row to `kb/INDEX.md` in the same step.
- A cloud thread reads the project files under `/mnt/project-files`, and a thread on the user's computer reads them through the project's file tools.

## Retrieval

- In a cloud thread, retrieval goes from `MEMORY.md` to the `kb-*` files to `kb/INDEX.md`, plus `grep` over `/mnt/project-files`.
- In a thread on the user's computer, retrieval goes through the project's file tools, from `kb/INDEX.md` to each `kb/active/<slug>/` the thread needs.
- A thread on the user's computer retrieves nothing from project memory (`MEMORY.md`, the `kb-*` files and the other notes), which only cloud threads have. The computer's own memory folder is no part of the store.
- No search tool is documented, so no thread assumes one.

## Ownership

- Only analysis threads write the knowledge store's own files, which are the `kb-*` memory files, their pointer lines in `MEMORY.md` and the files under `kb/`: the coordinator, a combinator thread, a task thread, the deslop thread and a test thread add, change, move and delete none of them. A note in project memory outside those files is not the store's.
- The store changes, moves and deletes only `kb-*` memory files and files under `kb/`. Nothing outside the store's own files is moved or deleted.
- The store reads other memory notes and the files the user uploaded, and never changes them. A conflict with one is reported to the user.
- One exception: a curation pass adds, updates or removes its own `kb-*` pointer lines in `MEMORY.md`, and leaves every other line alone.

## Facts about code

- Every entry about code names its source path and the commit read.
- The store copies no code and is never a source for code, which is read from the forge.

## When the store is curated

- After a merge into the default branch, whether combined or standalone.
- After each analysis deliverable.
- On the user's request.
- By no scheduled task.
- One curation pass runs at a time, while several analysis threads may run at once.

## The archive

- When a change merges, its `kb/active/<slug>/` moves to `kb/archive/<merge date>-<slug>/`, and `kb-state.md` gets a one-line history entry with the pull request, the merge commit, the outcome and the open ends.
- A folder that holds a task prompt stays in `kb/active/` until its change merges or the user drops it. A user's drop moves it to `kb/archive/<date of the drop>-<slug>/`, with the same one-line entry, its outcome in place of the merge.
- A question's or a report's folder ends when its deliverable is delivered, and moves to `kb/archive/<date it was delivered>-<slug>/` with the same one-line entry.
- A curation pass deletes archive folders older than 30 days, by the date in the folder's name.
- A file under `kb/` that no index entry names moves to the archive with a note saying so: `kb/archive/<date of the pass>-unindexed/`, beside a `NOTE.md` that names each file and its former path. `kb/INDEX.md` itself is exempt. Whether a file is indexed is judged against `kb/INDEX.md` as it stands when the pass starts.
- The archive is indexed only by the one row for `kb/archive/`, so the index does not load it.

## The curation pass

A curation pass runs these steps in order:

1. Archive: move each unindexed file, judged against `kb/INDEX.md` as it stands when the pass starts, and each `kb/active/<slug>/` that has ended, under "The archive".
2. Delete what has passed its age: each archive folder older than 30 days.
3. Rebuild `kb/INDEX.md` from the folders and files left under `kb/active/`, and update the `kb-*` summaries and their pointer lines in `MEMORY.md`. A pass never removes a decision from `kb-decisions.md` or a history entry from `kb-state.md`.
4. Check the store:
   - every index entry resolves to a file or folder that exists;
   - every `kb/` file is indexed, a file under `kb/archive/` through the archive's row;
   - every fact about code names its commit;
   - `MEMORY.md` stays within its budget, under 200 lines and 25 KB, and points to each `kb-*` file.
5. Report each check's result, and each change the pass made.

A check that fails is fixed in the same pass where the fix lies in the store's own files or its pointer lines in `MEMORY.md`; otherwise the pass reports it to the user.

## Seeding

The first curation pass builds the store from the default branch `main`, its documents and the uploaded instruction file, and imports nothing else. Each entry it writes about code names the commit of `main` it read.

## Where a step cannot be done

The project memory tools list, read, write, append, replace and delete. They have no search and no rename, and a size cap whose number they do not state. Two refusals are known:

- a write of a file as new where the file exists;
- a deletion with an outdated version of the file.

After either refusal, the thread reads the file again and works from its current version. Where any other write, move or deletion is refused, the thread does what it can and lists for the user what it could not do: the files to write, move or delete by hand, each with its path and its intended content or destination.
