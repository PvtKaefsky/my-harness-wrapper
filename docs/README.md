# Documentation

The index of `docs/`. One row per document.

| Path | Contents |
| --- | --- |
| `docs/adr/` | The decision records (ADRs), in Russian: why each pull request's change was made, in one folder per standalone or combined ADR. `docs/adr/README.md` lists the folders, newest first, and each combined ADR lists its children. |
| `docs/environment-changes.md` | The authoring tests a new environment rule must pass, the evidence record each new control gets, and the lookup made before a plugin source is added. |
| `docs/environment.md` | What the sandbox is, and what has been established about it. |
| `docs/requirements.md` | The behaviors a user or caller can observe, one testable line each, with the test behind each. |
| `docs/repository-layouts.md` | The top-level layout of a new repository holding application or library source, per module count and toolchain; the probe directory and its `quickstart` and `spec-trace` checks; the documentation roles with their templates; the `research/` directory; the Python experiment layer; and the sources behind them. |
| `docs/runbook.md` | Deploying a change, moving delivery to `main`, installing and removing a local install, the deslop-please install step with its measured runs, running the deslop pass in a container, packaging plugins for claude.ai, ponytail, humanizer and Modern Web Guidance among them, the version line, verifying a session, checking the hook matchers, reading a git hook's output, reading the session-start check, Auto-fix on pull requests, permission deny rules, merging a combined branch with its decision records, version bump, ponytail passes and A/B probe in order, the before-commit procedure, running the A/B probe by hand, and where a change belongs. |
| `docs/scripts.md` | What each script does, and the facts behind the shape of each step. |
