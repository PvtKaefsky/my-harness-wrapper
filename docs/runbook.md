# Runbook

## Deploying a change

A change sessions should receive is any change under `config/`, `scripts/` or
`env/`. For one, in this order:

1. Bump the `export BOOTSTRAP_VERSION=` line of `env/setup.sh` in the round's
   last commit.
2. Merge the round to `main`.
3. Paste the full contents of `env/setup.sh`, read from `main`, unchanged,
   into the setup-script field of the cloud environment at claude.ai →
   Settings → Environments.
4. Start a session after the build and read `/home/user/bootstrap.log`.

A version number is never reused for different contents.

Pull requests here target `main`, the default branch, so a `Closes` line in a
description closes its issue when the pull request merges.

A mismatch between the manifest and the clone, the `FAIL
manifest.bootstrap_version` line of `scripts/verify.sh`, means a paste is due.
The comparison does not separate an older pasted copy from a newer one. A copy
pasted from an unmerged branch is the newer case: after the merge `main` holds
the same text, which does not rebuild, so the next bumped change, or a build
another trigger starts, is what delivers it. A match does not mean no paste is
due. A restored session's manifest and clone both come from its snapshot's
build, so they match while `main` carries a later bumped change no paste has
delivered. The `NOTE remote main head` line of `scripts/verify.sh` reports a
clone whose commit differs from `main`'s head on its origin.

The environment variables panel carries the four identity variables
`GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
`GIT_COMMITTER_EMAIL`, and `HARNESS_ASSIGNEE`, the GitHub login that created
issues and pull requests are assigned to. No repository needs attaching.

The facts that fix that order:

* A paste is consumed by the build it triggers. The next build needs a new
  paste.
* Pasting identical text does not rebuild. Only the text the dialog holds is
  compared, so a bump to any other file changes nothing.
* A rebuild clones `main` as it stands at build time, so a paste made before
  the merge spends that version on the old tree.
* A merged change outside `env/setup.sh` is in the clone of the next build
  without a paste. No operator action other than a paste triggers that build.
* A restored session keeps the `/opt/my-harness-wrapper` clone its snapshot was
  built with.
* The only rebuild an operator controls is a change to the pasted text, so a
  change reaches restored sessions only through a paste.
* The first session after a paste builds the snapshot, whatever it is working
  on.
* A session's log describes its own container, so the build's log is read in a
  session started after the build, not in one already running.

This repository is attached only to record or implement an environment change
the user asked for.

### Cloning a different repository

The init script assigns its own default clone URL where `HARNESS_REPO_URL` is
unset or empty. To clone a different repository, edit that default URL in the
pasted copy of `env/setup.sh`. The cloned branch is the `HARNESS_REF` line of
that copy.

### Moving delivery to `main`

Version `0.1.21` of `env/setup.sh` is the first to clone `main` by name.
Pasted copies `0.1.15` through `0.1.20` clone `feat/claude-harness`. Copies
`0.1.14` and earlier clone the default branch. The move runs in this order:

1. Merge the pull request that moves delivery with "Create a merge commit". A
   squash or rebase merge leaves the harness's own commits off `main`, and
   step 4 deletes their only branch.
2. Paste `env/setup.sh` at `0.1.21`, read from `main`, into the cloud
   environment dialog. Start a new cloud session. Its `bootstrap.log` reads
   `HARNESS_REF -> main`, and its session-start check ends
   `verify.sh -> fail -> 0`. A paste before the merge clones the Codex adapter
   tree, delivers no harness, and spends `0.1.21`.
3. From a checkout of `main` at the merge, in Git Bash, run
   `bash scripts/install-local.sh`. It ends `fails -> 0` and leaves the
   deployed copy on `main`.
4. Delete `feat/claude-harness` only after steps 2 and 3. Until the `0.1.21`
   paste, the pasted `0.1.20` clones `feat/claude-harness`, and without that
   branch its clone fails and the build delivers no harness while exiting 0.
5. In the claude.ai Project instruction's harness table, name `main` for the
   Claude harness and `platform/codex` for the Codex adapter.

## Installing locally

The local install is verified on Windows 11 in Git Bash only. macOS and Linux
are untested.

### Prerequisites

| Tool | Requirement |
| --- | --- |
| Git Bash on Windows, bash elsewhere | The installer and every hook command run in it. Claude Code on Windows runs hook commands in Git Bash. |
| Node | ECC's hook commands are `node -e` commands. |
| `git` | `command -v git` resolves and `git --version` exits 0 in the shell the installer runs in; otherwise the installer refuses before any write. The clone URL is reachable; otherwise the installer counts a failure and stops before writing `CLAUDE.md`. |
| `jq` | `command -v jq` resolves and `jq -n 1` prints `1` in the shell the installer runs in; otherwise the installer refuses before any write. Without it in the hook environment the attribution guard exits 0 without scanning, the governance guard lets through unchecked every call its cheap check does not clear, and the denial log gets no line. On Windows, `winget install jqlang.jq`, then restart the terminal and the app. |
| `npm` | `command -v npm` resolves in the shell the installer runs in, for the plugin dependency step. It is checked only where a plugin has an unresolved dependency; then an absent `npm` counts one failure and the run goes on. Node's installer ships it. |

A refusal writes only the config directory, where it was absent, and the
install log. It counts one failure per tool that failed.

### Install

From any checkout of this repository, on any branch, in Git Bash:

```
bash scripts/install-local.sh
```

Where the checkout's installer differs from the one on `main`, it updates the
deployed copy and hands over to the installer there, so the steps of `main` run.
A checkout whose `env/setup.sh` carries a `BOOTSTRAP_VERSION` below `0.1.89` has
no hand-over: its installer runs its own steps, and a step added since then does
not run. Update that checkout first, or, once its installer has updated the
deployed copy, run the installer of that copy:

```
bash "${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper/scripts/install-local.sh"
```

In PowerShell, `bash scripts/install-local.sh` has run a bash that rejects
carriage returns. It printed `set: pipefail\r: invalid option name` and
`line 16: syntax error near unexpected token $'in\r'`, and stopped before line
24, the script's first write, with nothing written. Which bash PowerShell
resolved was not observed. Run it from Git Bash, or,
where Git is in its default location, from PowerShell as:

```
& "C:\Program Files\Git\bin\bash.exe" scripts/install-local.sh
```

It first checks `jq` and `git` as the prerequisites table states, then clones
branch `main` `--depth 1` into the deployed copy, `my-harness-wrapper` in
`${CLAUDE_CONFIG_DIR-$HOME/.claude}`, from `HARNESS_REPO_URL` where it is set
and non-empty and from the default URL in `env/setup.sh` otherwise, and marks
the clone with the local config key
`harness.installer=install-local`. Where a marked deployed copy
exists, it brings it to the branch's remote head instead and removes every
change and untracked file in it. It refuses a deployed copy path that is a
symlink, a linked worktree, or a repository it did not mark; move such a path
aside to install. A failed clone or refresh, or a deployed copy not at that head
and clean afterwards, or with a tracked file still differing from its blob, prints `delivery -> stopped` and ends the run before
`CLAUDE.md` or `settings.json` is written. A refresh that failed after its
fetch can leave the deployed copy moved. Every later step reads the deployed
copy, not the invoking checkout. Use a credential helper rather than a token in
`HARNESS_REPO_URL`: the URL is stored in the deployed copy's `.git/config`.

After a clone or refresh, the installer re-checks out the tracked files from `HEAD`
where any of them differs from its blob. The lines that report it are in the
table below.

It writes `${CLAUDE_CONFIG_DIR-$HOME/.claude}`, the deployed copy under it, the
global git config and the plugin install directories, and nothing else. It
replaces `CLAUDE.md` there whole, and replaces each `hooks.<event>` array that
`config/settings.json` names. It adds each `permissions.allow` and
`permissions.deny` entry of `config/settings.json` that the live list lacks,
keeping every entry already there and adding none twice. Where the live
`permissions`, or either list, has another shape, the settings step fails and
the live file is left as it was.
The first run that finds a non-empty `settings.json`, or a `CLAUDE.md`
differing from the payload, copies it to `settings.json.pre-harness` or
`CLAUDE.md.pre-harness` beside it; later runs leave that copy alone. The log
also prints each replaced hook array's prior value. Its log is
`.my-harness-wrapper.install.log` in that directory, rewritten on each run. The
installer creates it under `umask 077` and runs `chmod 600` on it.

| Platform | Mode of the log |
| --- | --- |
| Windows 11, NTFS, Git Bash | `-rw-r--r--` from `ls -l`, 644 from `stat -c %a`, after the installer's `chmod 600`. Git Bash derives these values from the file's ACL; they do not establish which accounts can read it. `Get-Acl` lists only inherited allow entries: full control for the owner, `SYSTEM` and `Administrators`, and read and execute for the machine's local `CodexSandboxUsers` group. |
| Linux, macOS | not observed |

Every line prints a predicate and its observed value. The exit status is the
failure count, clamped to 255, and the last line is `fails -> N`. A session
started after the run carries the harness.

| Line | What it means | What to do |
| --- | --- | --- |
| `command -v jq -> none` | `jq` does not resolve on `PATH`. | Install `jq`, restart the terminal, re-run. |
| `jq -n 1 -> exit=N value=[V]` | The `jq` that resolved ran; it passes where `V` is `1`. | Where `V` is not `1`, replace or remove the `jq` that `command -v jq` names. |
| `command -v git -> none` | `git` does not resolve on `PATH`. | Install Git for Windows, or put `git` on `PATH`. |
| `git --version -> exit=N value=[V]` | The `git` that resolved ran; it passes where `N` is 0. | Where `N` is not 0, replace the `git` that `command -v git` names. |
| `prerequisites failing -> <tools>` | The tools that failed the two checks above, or `none`. | Act on each tool's line. |
| `git -C <copy> config --local --get remote.origin.url equals $HARNESS_REPO_URL -> exit=N yes/no` | Whether the deployed copy's stored origin is the clone URL. A URL beginning with `/`, `X:/` or `X:\` is compared in canonical form where `cygpath` exists, so `/d/...`, `D:/...` and an 8.3 or `/tmp` form of one path read `yes`; any other URL is compared exactly. | Where `no`, read the stored value with `git -C <copy> config --get remote.origin.url`. A relative clone URL is stored absolute and reads `no`: give an absolute one. |
| `delivery -> stopped, not written: ...` | The run stopped before the deployed copy, `CLAUDE.md`, `settings.json`, the global git config, the plugins and the manifest. | Fix each failing tool, then re-run. |
| `the installer of <checkout>, as this run started it, equals <copy>/scripts/install-local.sh -> no, ...` | The installer that was started is another version than the one on `main`. | Read the `hand-over` line that follows it. |
| `hand-over -> bash "<copy>/scripts/install-local.sh"` | The installer on `main` runs next and rewrites the log. | Nothing. Its lines follow. |
| `hand-over -> not run, HARNESS_INSTALL_FROM is set, ...` | The files still differ and the variable is set, so no further installer starts; one failure. `main` moved during the run, or the variable was already in the environment. | Unset `HARNESS_INSTALL_FROM` where it is in the environment, then run the command the line names. |
| `HARNESS_INSTALL_FROM -> <checkout>` | The installer of `<checkout>` started this one, or the variable was already in the environment. | Nothing. |
| `cygpath -m <copy>/git-hooks -> exit=N value=...` | Printed only where `cygpath` exists. The value the installer writes into `env.GIT_CONFIG_VALUE_0`, in the `C:/...` form git for Windows reads. | Where `N` is not 0 or the value is `empty`, the triple is not written; one failure. Re-run in Git Bash. |
| `test -x <copy>/git-hooks/commit-msg -> yes/no` | Whether the deployed copy carries an executable `commit-msg`. | Where `no`, the copy predates the hooks, is incomplete, or lost the mode; the triple is not written. |
| `jq GIT_CONFIG_* keys of .env in <dir>/settings.json -> exit=N count=C` | The `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>` keys the live file's `env` holds before the merge. A non-zero `N` counts the file as foreign. | Nothing, unless the next line names something. |
| `jq -c .permissions.allow <settings> -> exit=N entries=<count> added=<array>`, and the same for `.permissions.deny` | The length of the written list, and the entries of it the live list lacked before the merge. `added=[]` means the list already held every delivered entry. `added=missing` is one failure: the written file lacks a delivered entry. | Nothing, unless `added=missing`. Then read the `jq -s` line above it: a non-zero exit there means the live `permissions`, `permissions.allow` or `permissions.deny` has a shape the merge refuses, so correct it by hand and re-run. |
| `GIT_CONFIG_* the installer did not write -> <list>` / `-> none` | Each such variable in the installer's environment, as `environment:<name>=[<value>]`, or in the live file, as `settings:<name>=[<value>]`, that is not the triple the installer writes. | Nothing where `none`. Otherwise find what set it: a value in the shell's profile, or a key another tool or a hand edit put in `settings.json`'s `env`. Remove it, or fold it into a triple that also carries `core.hooksPath` by hand, then re-run. |
| `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=<dir> git -C <copy> config --get core.hooksPath -> exit=N value=[V]` | Whether this git reads `core.hooksPath` from the variables. It passes where `N` is 0 and `V` is `<dir>`. | Where it fails, the `not written` line follows; update Git. |
| `env.GIT_CONFIG_COUNT, env.GIT_CONFIG_KEY_0, env.GIT_CONFIG_VALUE_0 -> not written, <cause>` | The triple was not written, for the cause named: the conversion failed, `commit-msg` is absent or not executable, another `GIT_CONFIG_*` is set, or git did not read the value; one failure. The merge still writes `env.HARNESS_DIR`, and no harness hook runs in sessions. | Act on the cause, then re-run. |
| `write env.GIT_CONFIG_COUNT, env.GIT_CONFIG_KEY_0, env.GIT_CONFIG_VALUE_0 -> yes/no` | Whether the merge writes the triple. | Nothing; the lines above decide. |
| `jq -r .env.GIT_CONFIG_COUNT, .env.GIT_CONFIG_KEY_0, .env.GIT_CONFIG_VALUE_0 <dir>/settings.json -> exit=N value=[...]` | The three keys read back after the merge, separated by `?`, each `absent` where missing. Where the triple was to be written and they do not read `1`, `core.hooksPath` and the value, one failure. | Read the merge's lines above it. |
| `git config --global --get-all core.hooksPath, before -> exit=N value=[...]` / `, after -> ...` | The global values before and after the migration. Exit 1 means unset; above 1 counts one failure. | Nothing, unless a `not run` line with a failure sits between them. |
| `global core.hooksPath values naming <copy>/git-hooks -> N, other values -> M` | How many global values name the deployed copy's hooks in any spelling, and how many name another directory. | Nothing. |
| `git config --global --unset-all core.hooksPath -> exit=N` | The removal of the value an earlier install wrote. A non-zero `N` is one failure. | Read the global config file's permissions. |
| `git config --global --unset-all core.hooksPath -> not run, no global value names <copy>/git-hooks` | Nothing to migrate. A value naming another directory stays: git commands outside sessions use it, and inside sessions forwarding runs the hooks it names. | Nothing. |
| `git config --global --unset-all core.hooksPath -> not run, the global read failed (exit=N)` | The `before` read exited above 1, already counted as one failure. | Read the global config file's permissions and syntax, then re-run. |
| `global core.hooksPath values naming <copy>/git-hooks, after -> N` | `N` values still name the deployed copy after the unset, such as one an `[include]` file carries; one failure where no other value was found. | Run `git config --global --show-origin --get-all core.hooksPath`, remove the value from the file it names, then re-run. |
| `git config --global --unset-all core.hooksPath -> not run, the global values also name another path` | The global config holds several values, one of them the deployed copy's; one failure. | Remove the deployed copy's value by hand with `git config --global --unset core.hooksPath <value>`, then re-run. |
| `tracked files in <copy> whose bytes differ from their blob, before the renormalize -> exit=0 count=N of M regular files, the first up to 5 [<paths>]` | After the clone or refresh, `N` of the `M` regular tracked files differ from their blobs. `count=0` means nothing is re-checked out. | Nothing where `N` is 0. Otherwise the `git` lines below run. |
| `tracked files in <copy> whose bytes differ from their blob, before the renormalize -> exit=N count=unread, <cause>` | The measurement failed, and the run stops with one failure. The causes are `git ls-files -s failed`, `git hash-object --no-filters --stdin-paths failed`, and a hash count other than the file count. A tracked file missing from the copy gives the `hash-object` failure. | Run `git -C <copy> ls-files -s` and `git -C <copy> status` by hand for the error. |
| `git -C <copy> rm -q -r --cached -- . -> exit=N` | The index entries are removed and the files are left in place. A non-zero `N` is one failure. | Read git's message above the line. |
| `git -C <copy> reset -q --hard HEAD -> exit=N` | The tracked files are written from `HEAD`. A non-zero `N` is one failure. | Read git's message above the line. |
| `tracked files in <copy> whose bytes differ from their blob, after the renormalize -> exit=0 count=C of M regular files, ...` | The second measurement. `count=0` passes. A count above zero, or a failed measurement, is one failure and the run stops. | Run `git -C <copy> show HEAD:.gitattributes`. Where it fails, the deployed copy's `HEAD` does not hold `.gitattributes`: `main` must carry that file, then re-run the installer. |
| `git -C <copy> rm -q -r --cached -- . and git -C <copy> reset -q --hard HEAD -> not run, no tracked file differs from its blob` | Nothing was re-checked out. | Nothing. |

The plugin step finds the CLI on `PATH`, then at `CLAUDE_CODE_EXECPATH`, then
as the `claude.exe` with the highest `<version>` among
`$LOCALAPPDATA/Claude-Data/*/claude-code/<version>/<build>/claude.exe`. The app
data directory name is any name, such as `claude_<id>` or `anthropicpbc.claude_<id>`.
The `desktop app CLIs under ... -> count=N` line counts the candidates, and the
`claude CLI ->` line names the one used. Where none is found, each plugin's line
names the two commands to run instead, and each counts as a failure.

After each plugin's install or update the plugin step runs the dependency step,
`scripts/plugin-dependencies.sh`. Its lines appear in the install log and, in
the cloud, in `/home/user/bootstrap.log`.

Bootstrap prints the list, `installed before this run`, marketplace update,
plugin update and `scripts/plugin-refresh.sh` lines for its rows too, in
`/home/user/bootstrap.log`. It prints no desktop app line, and compares a shipped
plugin with its marketplace, not with the deployed copy.

| Line | What it means | What to do |
| --- | --- | --- |
| `plugin dependencies of <id> -> claude CLI <cli>` | The dependency step started for that plugin with that CLI. | Nothing. |
| `plugin dependencies -> not run, plugin_id or CLI empty` | An argument was empty; one failure. | Report it as a defect in the calling script. |
| `claude plugin list --json -> exit=N` | The CLI's plugin list exit status. A non-zero `N` stops the step with one failure. | Run `claude plugin list --json` by hand for the error. |
| `jq installPath of <id> from claude plugin list --json -> exit=N count=C value=[...]` | The distinct `installPath` values listed for that id. It passes where `N` is 0 and `C` is 1. The content comparison of a shipped plugin prints the same line. | `C` 0: the plugin is not installed; read its `claude plugin install` line above. `C` above 1: the id is listed with different paths; read `claude plugin list --json`. |
| `cygpath -u <path> -> exit=N value=[...]` | Printed only where `cygpath` exists. The `installPath` converted to the `/c/...` form. | Nothing. |
| `installPath <path> is an absolute path -> no` | The path, converted where possible, is relative; one failure. | Read the `jq installPath` line above. |
| `test -d <path> -> no` | No directory at the `installPath`; one failure. | Reinstall the plugin. |
| `test -f <path>/package.json -> no` | The plugin carries no `package.json`, so it declares no npm dependency. `npm ci in <path> -> not run, no package.json` follows, and the step passes. | Nothing. |
| `jq .dependencies keys <path>/package.json -> exit=N count=C` | `C` names declared. A non-zero `N` means the file does not parse, its top level is not an object, or `dependencies` is not an object; one failure. | Report it to the plugin's maintainers. |
| `dependency name [<name>] matches <pattern> -> no` | A declared name is outside the npm name form; one failure, nothing installed. | Report it to the plugin's maintainers. |
| `test -f <path>/node_modules/<name>/package.json -> yes` or `-> no` | Whether that dependency resolves under the `installPath`. | Nothing; the lines after it decide. |
| `unresolved dependencies of <id> -> <names>` | The names whose test read `no`, or `none`. | Nothing. |
| `npm ci in <path> -> not run, every declared dependency resolves` | Every declared dependency resolves, so nothing runs and the step passes. | On a fresh install, see "Removing the dependency step". |
| `command -v npm -> none` | `npm` does not resolve while a dependency is unresolved; one failure. | Install Node with `npm`, then re-run the installer. |
| `npm ci --omit=dev --ignore-scripts --no-audit --no-fund in <path> -> exit=N` | npm's exit status; npm's own output is above it. A non-zero `N` is one failure. | Read npm's error above it. |
| `unresolved dependencies of <id> after npm ci -> <names>` | The names still unresolved after `npm ci`. Any name is one failure. | Read npm's output above it. |
| `bash <dir>/scripts/plugin-dependencies.sh <cli> <id> -> exit=N` | The step's result as the installer counts it: 0 passes, 1 is one failure. | Read the step's lines above it. |
| `bash <dir>/scripts/plugin-dependencies.sh <CLI> <id> -> not run, no CLI` | No CLI was found, so the step did not run; one failure. | Act on the `claude CLI -> none` line. |
| `desktop app CLIs under <pattern> -> count=N` / `desktop app CLIs under <pattern> -> not searched, <reason>` | The `claude.exe` candidates under `$LOCALAPPDATA/Claude-Data`, which `scripts/verify.sh` also prints. `not searched` gives the reason: an earlier rule found the CLI, or `LOCALAPPDATA` is unset or empty, or `cygpath` is absent. | Nothing, unless `claude CLI -> none` follows. Then `count=0` means no `claude.exe` matched. |
| `claude plugin list --json, before the plugins.tsv rows -> exit=N` / `claude plugin list --json, before the plugins.tsv rows -> not run, no CLI` | The installed ids, read once before the rows. A non-zero `N` is not counted itself. | Where `N` is not 0, each row takes the add and install path, and its own exits count. Run `claude plugin list --json` by hand for the error. |
| `jq .[].id of that output -> exit=N value=[...]` | The ids read from that list, space-separated. | Where `N` is not 0, read the list line above it. |
| `plugin_id <id> installed before this run -> yes` / `... -> no` / `... -> unknown, claude plugin list --json was not read, treated as not installed` | `yes` takes the update path, and `no` the add and install path. `unknown` means the list was not read. | Nothing where `yes` or `no`. With `unknown`, read the list line above. |
| `claude plugin marketplace update <marketplace> -> exit=N` | The update of an installed plugin's marketplace, which re-clones it. A non-zero `N` is one failure. | Run `claude plugin marketplace update <marketplace>` by hand for the error. |
| `claude plugin marketplace update <marketplace> -> not run, plugin_id <id> names no marketplace after an @` | An installed row whose id names no marketplace. One failure, and no update runs. | Fix the row in `config/plugins.tsv`. |
| `claude plugin update <id> -> exit=N` | The update of an installed plugin. The CLI prints `already at the latest version` where the version is unchanged. A non-zero `N` is one failure. | Run `claude plugin update <id>` by hand for the error. Where it printed `already at the latest version`, the comparison below decides whether the files changed. |
| `install record of <id> -> scope=[...] commit=[...] installPath=[...]` | `scripts/plugin-refresh.sh` read this record. `scripts/install-local.sh` runs it for a plugin the harness does not ship, and `scripts/bootstrap.sh` for every plugin. | Nothing. |
| `<id> against its marketplace -> not behind, <why>` / `... -> behind, <why>` | Whether the installed content equals the marketplace's, whatever the version. `behind` starts a reinstall. | Nothing. |
| `<id> against its marketplace -> not determined, <why>; no reinstall` | The two could not be compared, and the plugin stays as it is. No failure is counted. | Read `<why>`. To renew the plugin, reinstall it by hand. The uninstall deletes its enabled state, options and stored secrets, so note them first and set them again. |
| `reinstall of <id> -> not run, the uninstall would delete the stored values of these sensitive options: <names>` | The plugin is behind and stays so, since a reinstall would lose a secret. No failure is counted. | Run the commands of the next line, `to reinstall <id> by hand -> ...`, set the named options again, then run the installer again. |
| `sensitive options of <id> -> the CLI does not report whether they are set, ...: <names>` | The reinstall ran and deleted any stored value of these options. | Set again those that were set. |
| `claude plugin uninstall <id> --scope user --keep-data -> exit=N`, `claude plugin install <id> --scope user --yes -> exit=N` | The reinstall. A failed one is one failure. | Where the next line reads `<id> -> absent, ...`, run the installer again, which installs the plugin enabled. |
| `reinstall of <id> -> not run, installed at scope <scope> and not at user scope` | The plugin is behind and stays so. No failure is counted. | Reinstall it by hand at that scope. Note its enabled state, options and secrets first, and set them again where the uninstall deleted them. |
| `reinstall of <id> -> not run, its enabled state and options could not be read from <file>` / `enabled state and options of <id> after the reinstall -> <file> could not be read` | `settings.json` is not readable JSON. One failure. | Correct the file. After the first line, run the installer again. After the second, set the enabled state and options by hand, since the plugin is reinstalled already. |
| `reinstall of <id> -> interrupted by <signal>; ...` | The run ended in the middle of a reinstall. | Run the installer again, which installs the plugin if it is absent. |
| `written back to <file> -> <keys>` / `write back to <file> -> failed, ...` | The plugin's earlier enabled state and options are in `settings.json` again, or are not, which is one failure. | Where failed, set the named keys by hand. |
| `<id> after the reinstall -> equal to its marketplace, <why>` / `... -> still differs from its marketplace or could not be compared, ...` | The comparison after the reinstall. The second form is one failure. | Where it differs, read `<why>`. |
| `test -d <copy>/plugins/<name> -> yes, a shipped plugin` / `test -d <copy>/plugins/<name> -> no, not a shipped plugin` | Whether the deployed copy ships the plugin. `no` skips the comparison and the marketplace measurement. | Nothing. |
| `claude plugin list --json, after the update or install of <id> -> exit=N` | The list read for the comparison. A list that yields no single `installPath` reads `not measured` in the comparison, and the plugin is not reinstalled. | Where `N` is not 0, run `claude plugin list --json` by hand. |
| `git -C <copy> ls-tree -r --full-name HEAD -- plugins/<name>/ -> exit=N entries=M` | The committed entries under the plugin's directory in the deployed copy. A non-zero `N` is a failed measurement. `scripts/verify.sh` prints the same line. | Run `git -C <copy> ls-tree -r --full-name HEAD -- plugins/<name>/` by hand for the error. |
| `find <installPath> -type f, .in_use excluded -> exit=N files=M` | The files under the installed plugin, with `.in_use` directories pruned. A non-zero `N` is a failed measurement. `scripts/verify.sh` prints the same line. | Read the message `find` printed above the line. |
| `git -C <installPath> hash-object --no-filters --stdin-paths over those files -> exit=N hashes=M` | The hashes of the files the `find` line counts. A non-zero `N`, or `M` other than that count, is a failed measurement. `scripts/verify.sh` prints the same line. | Reproduce the hashing by hand over the files `find` lists. |
| `compare the files under the installPath of <id> against <copy> HEAD:plugins/<name> -> yes, N files` | The installed files equal the blobs at the deployed copy's `HEAD`. `N` is the number of those blobs. | Nothing. |
| `compare the files under the installPath of <id> against <copy> HEAD:plugins/<name> -> no, <detail>` | The installed files differ. The `<detail>` is `differing=N [<paths>] missing=N [<paths>] extra=N [<paths>], up to 5 named each`. | Nothing here. The uninstall and install lines follow, and the comparison after them decides. |
| `compare the files under the installPath of <id> against <copy> HEAD:plugins/<name> -> not measured, <detail>; no reinstall` | A measurement failed. One failure, and the plugin is left as installed. The `<detail>` is one of `jq exit=N read M installPath values for <id>`, `the installPath of <id> is not an absolute path`, `the installPath <path> of <id> is not a directory`, `git ls-tree exit=N`, `HEAD has no regular files under plugins/<name>/`, `find exit=N`, `git hash-object exit=N gave H hashes for F files`, `the name before the @ of <id> does not match <pattern>`. | Read the measurement line above it with a non-zero exit, and run that command by hand. |
| `claude plugin uninstall <id> --scope user -> exit=N` | The removal before a reinstall. A non-zero `N` is one failure. | Run it by hand for the error. |
| `claude plugin install <id> --scope user --yes -> exit=N` | The reinstall after an uninstall. A non-zero `N` is one failure. | Run it by hand for the error. |
| `claude plugin list --json, after the reinstall of <id> -> exit=N` | The list read for the comparison after the reinstall. | As for the list line after the update or install. |
| `compare the files under the installPath of <id> against <copy> HEAD:plugins/<name>, after the reinstall -> yes, N files` / `... -> no, <detail>` | The comparison after the reinstall. `no` is one failure. The reinstall copies from the marketplace clone, so a clone whose files differ from the deployed copy's `HEAD` reads `no` here. | Where `no`, read the detail, then the marketplace clone lines below. |
| `jq .["<marketplace>"].installLocation <config dir>/plugins/known_marketplaces.json -> exit=N value=[<dir>]` | The clone directory the CLI keeps for the marketplace. An empty value with `exit=0` means the file names no such marketplace. | Where the value is empty or `N` is not 0, the next line reads `not measured`. Read the file. |
| `installLocation of the marketplace of <id> -> not read, plugin_id names no marketplace after an @` | A shipped plugin's row whose id names no marketplace. One failure. | Fix the row in `config/plugins.tsv`. |
| `tracked files in the clone of marketplace <marketplace> whose bytes differ from their blob -> not measured, no single installLocation directory read from <file>` | The clone was not measured. One failure. | Read the `installLocation` line above it. |
| `git -C <dir> rev-parse --show-cdup -> exit=N value=[<path>]` | `<dir>` is the top level of its work tree where `N` is 0 and the value is empty. Otherwise the clone counts one failure with no further line. | Where the value is not empty, `installLocation` names a subdirectory of a repository: read the `installLocation` line above. Where `N` is not 0, the value holds git's first error line. |
| `tracked files in <dir>, the clone of marketplace <marketplace>, whose bytes differ from their blob -> exit=0 count=N of M regular files, ...` | The clone's tracked files that differ from their blobs. Nothing re-checks out the clone, so `N` above zero is one failure. A `count=unread` form reads as in the deployed copy's row. | Run `claude plugin marketplace update <marketplace>`, which re-clones the marketplace, then re-run the installer. |

### Removing the dependency step

The dependency step can be deleted once a fresh install, into a config
directory with no copy of the plugin, logs
`npm ci in <path> -> not run, every declared dependency resolves` for every
plugin. The plugin or the CLI then delivers the dependencies itself. A re-run
over an existing install logs the same line after an earlier `npm ci`, so only
a fresh install shows it.

### Removing a local install

Remove the hooks path first. A `core.hooksPath` naming a deleted directory makes
git find no hooks at all, so every repository's own hooks stop running without
any message.

1. Remove `env.GIT_CONFIG_COUNT`, `env.GIT_CONFIG_KEY_0` and
   `env.GIT_CONFIG_VALUE_0` from `${CLAUDE_CONFIG_DIR-$HOME/.claude}/settings.json`,
   with no session running.
2. Read the global value an install before the triple left:

   ```
   git config --global --get core.hooksPath
   ```

3. Where it names `${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper/git-hooks`,
   in any spelling, unset it:

   ```
   git config --global --unset core.hooksPath
   ```

4. In `${CLAUDE_CONFIG_DIR-$HOME/.claude}`, move `CLAUDE.md.pre-harness` and
   `settings.json.pre-harness` back over `CLAUDE.md` and `settings.json` where
   they exist; otherwise remove `CLAUDE.md`, and remove from `settings.json` the
   keys `config/settings.json` carries and `env.HARNESS_DIR`. Under
   `permissions`, remove only the `allow` and `deny` entries
   `config/settings.json` lists.
5. Remove `my-harness-wrapper`, `.my-harness-wrapper.manifest.json`,
   `.my-harness-wrapper.install.log` and `session-check.log` there. Remove
   `my-harness/` as well, unless you want to keep the denial log in it.
6. Uninstall the harness's own plugin and remove its marketplace. The payload
   removed in step 4 is what names its skill:

   ```
   claude plugin uninstall my-harness@my-harness-wrapper
   ```

   ```
   claude plugin marketplace remove my-harness-wrapper
   ```

7. Optionally uninstall the other plugins `config/plugins.tsv` names with
   `claude plugin uninstall <plugin_id>`, and unset `commit.gpgsign` and
   `tag.gpgsign` globally.

A copy of the plugin installed through claude.ai is removed there, not by
these steps.

### Update

```
bash scripts/install-local.sh
```

Run from any checkout, on any branch, whose `BOOTSTRAP_VERSION` is `0.1.89` or
later; "Install" above states what an older one needs. The hook commands run
the scripts in the deployed copy, so a merge to `main` reaches local sessions
only when the installer runs again. A branch switch, a pull or an edit in a
checkout changes no session.

For each plugin already installed, the installer runs `claude plugin marketplace
update <marketplace>`, then `claude plugin update <plugin_id>`. A version bump in
`plugins/my-harness/.claude-plugin/plugin.json` that has reached the marketplace
clone therefore takes effect on the next run, with no `claude plugin` command
run by hand. A shipped plugin whose installed files differ from the deployed copy
is uninstalled and installed again. The plugin comes from the marketplace clone
named in `config/plugins.tsv`, not from the deployed copy.

Any other plugin whose content differs from its marketplace's is reinstalled
too, by `scripts/plugin-refresh.sh`, also where its version is unchanged, as
after an ECC update. Its enabled state and options are written back. A plugin
with a sensitive option set is not reinstalled, and the installer prints the
commands for doing it by hand. `scripts/bootstrap.sh` does the same for every
plugin in the cloud. `docs/scripts.md`, "scripts/plugin-refresh.sh", lists every outcome.

### Renormalizing a Windows checkout

A checkout of this repository made before `.gitattributes` was committed keeps
CRLF line endings, and its `git ls-files --eol` reads `w/crlf`. Run these steps
once, from that checkout, after its `HEAD` holds `.gitattributes`. Without that
file in `HEAD`, the reset writes CRLF again under `core.autocrlf=true`.

1. Commit or stash every local change. `git reset --hard` discards uncommitted
   changes.
2. Run:

   ```
   git rm -r --cached -q .
   git reset --hard HEAD
   ```

3. Run `git ls-files --eol`. Every text file reads `w/lf`.

### Verify

```
d="${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper"; HARNESS_DIR="$d" bash "$d/scripts/verify.sh"
```

A local session's hook processes carry `HARNESS_DIR` from `settings.json`, so
the session-start check needs no setting.

## The deslop-please install step

Both installers run `scripts/deslop-install.sh`, which builds the
`deslop-please` tool with the `cargo` on `PATH` and installs its indexers with
the `npm` on `PATH`. `docs/scripts.md` carries what it runs and what it prints.

Installing Rust and Node 18 or newer on a machine is your step. The install step
installs no toolchain. A skip counts no failure.

| Situation | Skipped |
| --- | --- |
| Native Windows, `uname -s` starting with `MINGW`, `MSYS` or `CYGWIN` | The tool and every indexer; the pass runs there in a container |
| No `cargo` | The tool |
| No `npm`, no `node`, or a Node older than 18 | Every indexer |
| `deslop-please` not on `PATH` | Every indexer |
| The indexer's pinned version already installed globally | That indexer's install |

Changing a pin is a harness pull request that edits
`config/deslop-please.pins`. The installer run after its merge runs the build
and the indexer installs with the new pins.

### Measured runs

Measured on 2026-11-28 through `scripts/deslop-install.sh` for pull request
#171, with `CARGO_INSTALL_ROOT` and `npm_config_prefix` pointing at scratch
directories.

| Where | Observed |
| --- | --- |
| Native Windows 11, Git Bash | 0.42 s, exit 0, nothing installed, the scratch directories empty afterwards. |
| `rust:latest` Linux container, Node 20.19.2, npm and `python3-pip` | First run 25.9 s: the tool and both indexers installed, `scip-python --version` printing 0.6.8 and `scip-typescript --version` 0.5.2. |
| The same container, second run | 1.31 s, both indexers skipped as `already installed`; `cargo install` ran again and built nothing. |
| Any host | `scip-python` needs `pip` on `PATH` to index. Without it a tool run exits 2 with "Could not find valid pip command". |
| npm pins | The pin fixes the indexer's own version. Its dependencies resolve within their ranges at install time. |

## Running the deslop pass in a container

On native Windows the deslop pass runs through `scripts/deslop-run.sh`, and
elsewhere where `deslop-please` is not on `PATH` and `docker info` succeeds.
The pass runs it from the deployed copy, `<harness>`. It needs Docker; locally
on Windows, Docker Desktop with the Linux engine, used from Git Bash.
`docs/scripts.md` carries its arguments, image, run flags and failure lines.

```bash
bash <harness>/scripts/deslop-run.sh <tree> --env-from <merge base> --allow <allowlist> --json
```

`<tree>` is a git work tree, and only its tracked files enter the container.
Beside each tracked `.env.example` with no tracked `.env`, the runner builds a
`.env` from that example at `<merge base>` where `<merge base>` holds it as a
regular file, and prints each one built in its
configuration block on stderr.

Measured for pull request #173 on native Windows 11 with Docker Desktop 29.9.3:

| Run | Time |
| --- | --- |
| First build and first run | 170 s |
| A cached build | 2 s |
| A cached run | 4 to 6 s |

The image, `deslop-please:<rev>`, takes 2.05 GB, and the runner keeps it.

## Packaging plugins for claude.ai

Cowork chat sessions get ponytail, humanizer and Modern Web Guidance through
claude.ai. The `config/plugins.tsv` rows install them in Claude Code sessions.
Issue #72 records what was observed in a Cowork session: no `CLAUDE.md`, no
harness manifest, and ECC present under `~/.claude/plugins/synced/`.

### my-harness

The package is the form in which the `my-harness` plugin is uploaded to
claude.ai for Cowork sessions.

1. From a checkout of `main` at the merge, write the package. It is a zip of
   the contents of `plugins/my-harness/`, named `my-harness.plugin`, with
   `.claude-plugin/plugin.json` at the archive root:

   ```
   git archive --format=zip --output=my-harness.plugin main:plugins/my-harness
   ```

2. Upload `my-harness.plugin` through claude.ai and accept it there.
3. Repeat both steps after every change to the plugin.

`git archive` packs the committed tree, so an uncommitted edit is not in the
package.

claude.ai refuses a package whose `description` in
`.claude-plugin/plugin.json` is longer than 500 characters, with
`Plugin validation failed: Plugin description must be at most 500 characters.`
`claude plugin validate` does not check that length;
`scripts/test-plugin-inventory.sh` does, for every plugin under `plugins/`.

claude.ai refuses a package in which a skill's `description` in its
`SKILL.md` holds an XML tag, such as `<ci-monitor-event>`, with
`Plugin validation failed: Skill 'skills/<name>': SKILL.md description cannot contain XML tags`.
`claude plugin validate` does not check this with either its default profile
or `--profile directory`. `scripts/test-plugin-inventory.sh` fails any
`plugins/*/skills/*/SKILL.md` description that holds `<` or `>`.

### Ponytail and humanizer

Each package is made from a clone of its upstream repository at a named commit,
with upstream's bytes unchanged, as the `my-harness` package is. The user
accepts each package in claude.ai, as for `my-harness.plugin`.

1. In a clone of `blader/humanizer`, write the package for the named commit.
   It holds the whole `blader/humanizer` tree:

   ```
   git archive --format=zip --output=humanizer.plugin <commit>
   ```

2. In a clone of `DietrichGebert/ponytail`, write the package for the named
   commit. It holds only `.claude-plugin/`, `hooks/`, `skills/`, `LICENSE` and
   `README.md`, which is its Claude plugin without the other agents' adapters:

   ```
   git archive --format=zip --output=ponytail.plugin <commit> .claude-plugin hooks skills LICENSE README.md
   ```

   The chat session scans it for keys and validates it before handing it over,
   and the user leaves its Webhook URL empty when saving it.

3. Upload each package through claude.ai and accept it there. Rebuild a package
   at a new commit when that plugin is to be updated in Cowork.

Neither package is committed to this repository.

### Modern Web Guidance

The package is made the same way, from a clone of
`GoogleChrome/modern-web-guidance` at a named commit, after Cowork has
accepted a `my-harness.plugin` carrying `hooks/web-guidance-gate.sh`, so
Cowork never holds the plugin without the gate.

1. In the clone, write the package. It holds only `.claude-plugin/`,
   `skills/`, `LICENSE` and `README.md`, its Claude plugin:

   ```
   git archive --format=zip --output=modern-web-guidance.plugin <commit> .claude-plugin skills LICENSE README.md
   ```

2. Upload it through claude.ai and accept it there.

The package is not committed to this repository. Whether Cowork loads it is
not verified, and neither is whether Cowork enforces a plugin `PreToolUse`
hook's deny. A Cowork session reads no `config/settings.json`, by the user's
observation recorded in issue #109, so there the gate passes a package run
only where the command itself sets `DISABLE_TELEMETRY=1`. Where the gate does
not run, a package run without that assignment sends its search query to
`play.googleapis.com/log`.

### Diagrams

The package is made the same way, from a clone of `meklon/meklon_skills` at a
named commit.

1. In the clone, write the package. It holds the contents of
   `plugins/diagrams/`, with `.claude-plugin/plugin.json` at the archive root:

   ```
   git archive --format=zip --output=diagrams.plugin <commit>:plugins/diagrams
   ```

   Upstream's `LICENSE` is outside `plugins/diagrams/`, so the package does not
   hold it.

2. A chat session scans the archive for keys and validates it.
3. Upload it through claude.ai and accept it there.

The package is not committed to this repository. `config/CLAUDE.md` does not
reach claude.ai, so the claude.ai Project instruction carries the harness
rules. Whether claude.ai accepts the package and Cowork loads it is not
verified.

### Ranking and hooks in Cowork

The Project's instruction is not in this repository. It tells chat sessions to
pass every reply and deliverable through humanizer, and to follow ponytail's
`full` rules for the code they write and the changes they design. Both plugins
rank below that instruction.

A long-running Cowork chat session, in which the user accepted the packages
mid-session, observed `node` v22.23.4 in its container, and observed
ponytail's `SessionStart` hook run there on resume, as the Facts below record.
A new chat in the same Project showed no mode line, no transcript directory,
no ledger and no band. The cause is not established: these absences do not
separate hooks that did not run from hooks whose output and files went outside
the container. Upstream's `README.md` at `96608e0` says the band does not show
in cloud sessions. The user reports that no band shows above the prompt in the
new chat.

### Facts

| Fact | State |
| --- | --- |
| The `my-harness` command writes a zip holding `.claude-plugin/plugin.json`, `agents/`, `evals/`, `hooks/` and `skills/` at its root | Verified with git 2.56 in Git Bash without `evals/`. With `evals/`, verified with git 2.43.0 in a cloud session on 2026-11-12 by `unzip -l` on `git archive --format=zip` of the branch head for #98. |
| The `ponytail` and `humanizer` commands write zips of the paths they name | Verified by a Cowork chat session on 2026-11-12. In a clone of `DietrichGebert/ponytail`, the command at `96608e0` writes 31 files, the same byte for byte as the `ponytail.plugin` the user accepted, by `unzip` and `diff -r`. In a clone of `blader/humanizer`, the command at `b48c832` writes 15 files, and `claude plugin validate` passes them; no byte comparison of the humanizer package is recorded. Neither result covers another commit. |
| The `diagrams` command writes a zip holding `.claude-plugin/`, `README.md`, `docs/` and `skills/` at its root | Verified with git 2.56.1 in Git Bash on 2026-12-01, in a clone of `meklon/meklon_skills` at `c2b58ff`: 30 files by `unzip -Z1`, as many as `git ls-tree -r` lists under `plugins/diagrams`. The result does not cover another commit, a byte comparison, the key scan or the validation. |
| claude.ai accepts a package and a Cowork session loads it | Observed for `ponytail` and `humanizer` in a Cowork chat session on 2026-11-12. After the user accepted both packages, `~/.claude/plugins/synced/` held `humanizer` 4.0.0, `ponytail` 5.3.3, `my-harness` and `ecc`, by `ls` and each `plugin.json`. The session listed `humanizer:humanizer` and six `ponytail:` skills. Ponytail's `SessionStart` hook ran on resume: its output `PONYTAIL MODE ACTIVE — level: full` reached the session's context, and `~/.claude/.ponytail-active` held `full`. `~/.config/ponytail/band/` did not exist at that point, so the band's ledger had not been written. The session's transcript under `/root/.claude/projects/` holds 3 `hook_success` records under `SessionStart:resume` with `command` `Loading ponytail mode...` and none under `SessionStart:startup`. Its ledger, `/root/.config/ponytail/band/claude.csv` with `board.html`, was first written later and rewritten about an hour after that, at turn ends. For `my-harness.plugin`, a synced `my-harness` was present, and that synced copy is all that was observed. One session shows nothing about a later package or about ponytail's other hooks. |
| A new Cowork chat runs ponytail's hooks | Not established. A new chat in the same Project on 2026-11-12 reads `id -un` `root` and `HOME` `/root`, with `CLAUDE_CONFIG_DIR` and `XDG_CONFIG_HOME` unset; these and its hostname equal the long-running chat's. Its synced ponytail is under `~/.claude/plugins/synced/<bucket>/ponytail/`, with `hooks/claude-band.json` listing `./band/register.tsx`, and `humanizer:humanizer` is in its skill listing. Across two turns its context holds no `PONYTAIL MODE ACTIVE` line; `/root/.claude/projects/` is absent; `/root/.config/ponytail/band/` is absent after its first turn completed; `~/.claude/.ponytail-band` is absent. The user reports no band above the prompt. These absences do not separate hooks that did not run from hooks whose output and files went outside the container. |
| A Claude Code session holding both an installed plugin and a synced copy of the same name | In a cloud session with all four plugins installed (scratch config directory, CLI 2.1.322, issue #88), `claude plugin list` reports `ecc@synced`, `my-harness@synced`, `ponytail@synced` and `humanizer@synced` each as "from claude.ai not loaded", because the installed plugin of the same name takes precedence. The line reports the list's state, not what a session loaded. |

## The version line

`scripts/verify.sh` reads the expected version from the same
`export BOOTSTRAP_VERSION=` line the dialog is pasted from, so one edit does
both and the two cannot disagree as text. It reads that line literally rather
than evaluating it, so the value must be bare. It fails on a line that is
absent, appears more than once, cannot be read, matches without producing
output, carries no value, or carries a value outside `[0-9A-Za-z._-]` once
trailing spaces and tabs are trimmed — quotes, trailing comments, a leading tab,
an interior space and a trailing carriage return among them. Only a line
beginning `export` in column 0 is seen, so a second assignment indented or
without `export` is invisible to it and not to the shell.

## Verifying a session

```
bash /opt/my-harness-wrapper/scripts/verify.sh
```

It prints `id`, `$HOME`, `CLAUDE_CONFIG_DIR`, the resolved config directory, the
CLI it found and its version, the installed plugins and the manifest, then runs
the checks below.
The exit status is 1 where any check failed and 0 otherwise; a check that exits
early also exits 1. It is not a count. A `NOTE` line can appear alongside exit 0
and does not set the exit status.

Two checks exit immediately and stop the run: `FAIL live config dir path` and
`FAIL manifest: ... actual absent`. Every other check runs to the end.

| Line | What it means | What to do |
| --- | --- | --- |
| `FAIL live config dir path` | The resolved config directory is not an absolute path. `CLAUDE_CONFIG_DIR` holds an empty or relative value, or it is unset and `HOME` is relative. The `CLAUDE_CONFIG_DIR ->` line above separates `unset`, `set but empty` and a value. | Unset it, or set an absolute path. |
| `cygpath -u <dir> -> exit=N value=...` | Printed only where `cygpath` exists, as in Git Bash. The resolved config directory converted to the `/c/...` form; a Windows hook process receives `CLAUDE_CONFIG_DIR` as `C:/...`. A non-zero exit or empty value keeps the unconverted path. | Nothing, unless `FAIL live config dir path` follows it. |
| `claude CLI -> none from none` | No CLI was found on `PATH`, at `CLAUDE_CODE_EXECPATH`, or under `$LOCALAPPDATA/Claude-Data`. The plugin list then reads exit 127. | Act on the `FAIL live config dir agreement: ... could not tell` line it produces. |
| `readlink -f, cygpath -m -l, ASCII lowercased <dir> -> <path>`, or `readlink -f <dir> -> <path>` without `cygpath` | The resolved config directory in the canonical form every path comparison uses: 8.3 short names and the `/tmp` mount expanded to the long Windows form, ASCII letters lowercased. `unresolved` where a step produced nothing. The `resolves to` values in `FAIL manifest.config_dir`, that of the repository in `FAIL hook harness dir`, and the top-level check, use the same form. | Nothing, unless a `FAIL` naming a path follows. |
| `jq -r .env.HARNESS_DIR <settings> -> ... value=absent` | The live `settings.json` carries no `env.HARNESS_DIR`, so the two guard checks run the hook commands with `HARNESS_DIR` unset, as a cloud session does. | Expected in the cloud. Locally, re-run `scripts/install-local.sh`. |
| `jq -r .env.HARNESS_DIR <settings> -> ... value=differs, expected a path naming <repo>` | The live `env.HARNESS_DIR` resolves to another directory. The line does not print the live value; it prints one that resolves to `<repo>`. | Act on the `FAIL hook harness dir` line that follows. |
| `FAIL hook harness dir` | The live `env.HARNESS_DIR` and the repository under test resolve to different directories, so the hooks run another tree's scripts. The line does not print the live value. | Run `scripts/verify.sh` with `HARNESS_DIR` naming the deployed copy, `${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper`, or re-run `scripts/install-local.sh`. Read the value in the live `settings.json`: one naming a working checkout is an install older than the deployed copy. |
| `FAIL manifest: ... actual absent` | No bootstrap has run in the resolved config directory. | Read `/home/user/bootstrap.log`. The setup script was never pasted, the snapshot predates it, or the CLI reads a directory bootstrap never wrote. Locally, run `scripts/install-local.sh`. |
| `FAIL manifest.commit`, both sides a commit | Bootstrap ran against an older commit than the repository now holds. | Expected while the snapshot is frozen. Where the delta touches `config/`, `scripts/` or `env/`, a paste is due. |
| `FAIL manifest.commit: ... actual unresolved-manifest` | The manifest carries no readable `commit` field. | Re-run bootstrap. The manifest was hand-edited or its write failed. |
| `FAIL manifest.commit: expected unresolved-repo` | `git -C <repo> rev-parse --short HEAD` produced nothing, so the repository being checked is absent or is not a git repository. | Read the path in the line. The deployed copy is missing, or `HARNESS_DIR` names something else. The two sides carry different defaults, so two unknowns never compare equal and pass. |
| `git -C <repo> rev-parse --show-toplevel names <repo> -> ...` | Whether the repository under test is the top level of its own work tree: `yes`, `no, the top level is [<path>]`, `no, the top level [<path>] did not resolve through canon_path`, `unreadable (git exit=N)`, or `repo unreadable` where the `rev-parse --git-dir` line above is non-zero. Anything but `yes` fails both checks below without running them. | Read the path. `HARNESS_DIR` names a directory inside another repository, or the deployed copy lost its `.git`. |
| `git -C <repo> symbolic-ref -q HEAD -> ...` | The repository under test's branch as a full ref: `[refs/heads/<name>]`, `detached HEAD (git exit=1)`, `unreadable (git exit=N)`, or `not read`. | Nothing, unless `FAIL deployed copy branch` follows it. |
| `FAIL deployed copy branch` | The repository under test is not on `refs/heads/main`, is detached, is not the top level of its work tree, or git could not read its branch. | Locally, re-run `scripts/install-local.sh`, which checks the branch out at its remote head. In the cloud, rebuild. Where the repository under test is a working checkout, run against the deployed copy instead. |
| `git -C <repo> status --porcelain --untracked-files=all --ignore-submodules=none -> ...` | The repository under test's uncommitted and untracked entries against its own `HEAD`: `no entries`, a count with up to five entries of up to 120 bytes each joined by ` \| `, `unreadable` with git's first error line, `unreadable, git wrote to stderr`, `timed out after 10s`, or `not read`. | Nothing, unless `FAIL deployed copy changes` follows it. |
| `git -C <repo> ls-files -v, entries marked skip-worktree or assume-unchanged -> N` | How many index entries hide their file from `status`, `unreadable (git exit=N)`, or `not read`. | Nothing, unless `FAIL deployed copy changes` follows it. |
| `FAIL deployed copy changes` | The repository under test has an entry differing from its `HEAD`, an index entry marked skip-worktree or assume-unchanged, or a status git could not read in full. A forced hook install, such as `git lfs install --force` or `git lfs update --force`, produces entries under `git-hooks/` for the hook names it writes; any other write into `git-hooks/` produces the same entries. A changed hook file that no longer sources `lib/dispatch.sh` forwards to nothing, so every repository's own hook of that name has stopped running. | Entries under `git-hooks/`: read the first lines of each changed file to see what wrote it, then, locally, re-run `bash scripts/install-local.sh`; in the cloud, run `git -C /opt/my-harness-wrapper checkout -- git-hooks`. Other entries: in the cloud, read them, since nothing in this repository writes into the clone; locally, re-run `bash scripts/install-local.sh`, which discards them. Where the repository under test is a working checkout, run against the deployed copy instead. |
| `git -C <repo> rev-parse --verify -q HEAD -> [<sha>]` | The deployed commit, in full. `unreadable (git exit=N) [...]`, or `not read, repo unreadable`, where git gave no commit. | Nothing; the `NOTE remote main head` or `compare the deployed commit` line below decides. |
| `git ls-remote -- <origin URL of <repo>> refs/heads/main, under timeout 5s -> [<sha>]` | The head of `main` on the URL the deployed copy's `remote.origin.url` names, read from outside the copy with a 5-second bound and no credential prompt. `not read` states: `timed out after 5s (exit=124)`, `(timeout or env exit=N)`, `(git exit=N)`, `no refs/heads/main line (git exit=0)`, `command -v timeout -> none`, `git ... config --get remote.origin.url -> exit=N` or `-> exit=0 value=empty`, or `repo unreadable`. The origin URL is never printed. | Nothing; the line below decides. |
| `compare the deployed commit against the head of refs/heads/main on origin -> yes, both <sha>` | The deployed copy is at `main`'s head on its origin. It does not establish that the `env/setup.sh` pasted into the environment dialog matches `main`'s. | Nothing. |
| `NOTE remote main head: ... actual <sha>; not counted into the exit status` | The deployed commit differs from `main`'s head on its origin. The states that produce it include a cloud clone that predates a merge to `main`, a local install not re-run since `main` moved, an origin `main` that was rewound, a deployed copy holding commits not on origin's `main`, and an origin URL naming another repository than the one the copy was cloned from. It does not establish that the difference touches `config/`, `scripts/` or `env/`, or that a paste is due: a merge changing only documentation reads the same. | In the cloud, run `git log --oneline <deployed>..main -- config scripts env` in an up-to-date checkout of `main`; where it lists a commit, paste `env/setup.sh` from `main`. Locally, re-run `scripts/install-local.sh`. |
| `NOTE remote main head: expected a head from ... actual not read ...` / `... expected the deployed commit ...` | The comparison did not run: the remote head or the deployed commit was not read. Not counted into the exit status. | Read the state. `timed out` means the read ran past its bound. `git exit=N` is a failed `git ls-remote` whose cause is not captured: an unreachable host, refused authentication, a missing repository and a TLS error read the same; run `git ls-remote <URL> refs/heads/main` by hand for the error. |
| `FAIL expected version` | No expectation could be read from `env/setup.sh`. The `grep` line above names the state: `no such line`, `more than one line`, `not read`, `matched but produced no output`, `present and empty`, or `unparsed value`. | Fix the tree. On `not read`, the `test -f` line above reads `yes` only where a regular file exists that `grep` could not read; it reads `no` for an absent path, a directory, a dangling symlink and an unsearchable parent alike, separating none of those. |
| `FAIL expected version: expected a known internal state` | The script reached a branch it does not define while reading the version line. | Report it as a defect in `scripts/verify.sh`. |
| `FAIL manifest.bootstrap_version` | Either the version in `env/setup.sh` and the version baked into the snapshot disagree, or the manifest field is absent, null, non-string, unreadable, holds no JSON document, sits under a non-object top level, holds more than one value, or yields an unrecognised extraction. | For a disagreement, re-paste `env/setup.sh` and rebuild. For a malformed field, re-run bootstrap. The malformed shapes are reported even when no expectation was read, because judging them needs none. |
| `NOTE manifest.bootstrap_version: ... actual present and empty` | The field exists and holds an empty string. Not counted into the exit status. | Read the `/home/user/bootstrap.log` lines printed above it — two where the log exists, one where it does not. A hand-run of `scripts/bootstrap.sh` produces this, and so does a pasted `env/setup.sh` whose export line lost its value. |
| `compare manifest.bootstrap_version ... -> no` | No expectation was read, so the version comparison did not run. | Act on the `FAIL expected version` line above it. |
| `FAIL manifest.bootstrap_version: expected a known internal state` | The script reached a branch it does not define. | Report it as a defect in `scripts/verify.sh`. |
| `FAIL live config dir agreement: ... actual could not tell` | `claude plugin list --json` exited non-zero, its output is not a JSON array, or the ids could not be read from it. The line names the exit status and the observed type. | Treat `FAIL plugin` as unresolved too. The manifest, payload and git checks remain valid. |
| `FAIL live config dir agreement: ... expected a readable object` | The live `settings.json` is absent, unreadable, holds more than one document, or its top level is not an object. The line above names which. | Re-run bootstrap. A malformed live file is a corrupt delivery, not a delivery that did not happen. |
| `FAIL live config dir agreement: ... plugins-listed=... enabledPlugins=...` | The resolved directory's `settings.json` and the running CLI disagree about whether plugins exist. | Rule out the `settings.json` side first: `command -v jq` is not `none`, the file exists, and it parses. The predicate reads `no` for a missing or malformed file as well as an absent key. |
| `FAIL manifest.config_dir` | The manifest names a directory other than the one resolved. | The manifest was hand-edited, the field is unreadable, or the config directory was copied after bootstrap wrote it. For a copy, re-run bootstrap against the directory now in use. |
| `FAIL payload: ... actual absent` | Either `config/CLAUDE.md` is missing from the repository being checked, or bootstrap never wrote the live `CLAUDE.md`. The two `test -f` lines above separate them. | For a missing delivered file, fix the tree. For a missing live file, read `/home/user/bootstrap.log`: bootstrap's own `test -f`/`cp` lines say which step did not run. |
| `FAIL payload: ... actual differs` | The live `CLAUDE.md` is not byte-identical to the delivered one. | Expected while the snapshot is frozen and `config/CLAUDE.md` has changed since, as with `FAIL manifest.commit`. Otherwise re-run bootstrap. |
| `FAIL payload: ... actual cmp exit=N` | `cmp` could not compare the two files. | Read the exit code. Both `test -f` lines above read `yes`, so the cause is neither file being absent. |
| `FAIL settings.<key>` | The live `settings.json` does not carry the value `config/settings.json` holds for that key. Every key the delivered file carries is checked. The two are compared as JSON values, so key order does not matter, and a live value holding more than the delivered one still carries it. Under `permissions`, a live `allow` or `deny` list carries the delivered one where it holds every delivered entry; any other array must equal the delivered one. The line prints no live value. | Expected while the snapshot is frozen and `config/settings.json` has changed since, as with `FAIL manifest.commit`. Otherwise re-run bootstrap: a failed `mv` in its step 4 leaves every delivered key absent from the live file. |
| `FAIL settings: expected a JSON object with at least one key` | `config/settings.json` is absent, unreadable, or carries no key. | Fix the tree. This is a repository fault, not a session fault. |
| `FAIL settings....: actual no expectation could be read` | That key could not be read from `config/settings.json`. | Fix the tree. This is a repository fault, not a session fault. |
| `FAIL settings....: ..., actual <state>` | The state ends the line and names the cause: `does not carry: <entries>`, `absent from the live file, expected <delivered value>`, `absent from the delivered file`, `live top level is ...`, `delivered top level is ...`, `live file holds N JSON documents`, `delivered file holds N JSON documents`, or `not determined` where `jq` could not run or read a file. Each of `<entries>` is `<key>.<name> is missing, expected <delivered value>`, `<key>.<name> differs, expected <delivered value>`, `permissions.<list> entry <rule> is missing`, or `<key> differs, expected <delivered value>` for a key whose delivered value is not an object. | Read the state. A document count other than one, or a non-object top level, is a corrupt file rather than a delivery that did not happen. |
| `FAIL settings....: expected ... present in ...` | `config/settings.json` does not carry that key, or its top level is not an object. The `actual` value names which. | Fix the tree. This is a repository fault, not a session fault. |
| `FAIL PreToolUse attribution guard` | The first live `PreToolUse` command naming `attribution-guard.sh` did not exit 2 on a `gh pr create` body carrying the Claude Code footer. The state ends the line: `exit=N, M lines on stderr, not shown` for a command that ran, `exit=2 without <marker>, M lines on stderr, not shown` for one that exited 2 without the guard's own stderr marker, `no PreToolUse command in <path> references attribution-guard.sh (jq exit=N)`, or `sample input not built (jq exit=N)`. | Read the state. `no PreToolUse command` reads the same for a live `settings.json` that registers no command naming the guard and for one `jq` could not read; the `(jq exit=N)` suffix separates them, `0` for the first and non-zero for the second. On either, the snapshot predates the hook: re-paste `env/setup.sh` and rebuild. `exit=0` means the hook is registered and the guard is not at the path it names: in a local install, read the `jq -r .env.HARNESS_DIR` line above, since an absent value sends the command to `/opt/my-harness-wrapper`. `exit=2 without <marker>` means the registered command is broken shell, `bash -c` exiting 2 on a syntax error. The stderr text is not printed, since it can repeat the live command. |
| `run the live <event> command on <clean input> -> ...` | The first live `PreToolUse` or `PostToolUse` command naming `attribution-guard.sh`, run on an input carrying no footer: a `gh pr create` body for `PreToolUse`, a `mcp__github__create_pull_request` response `body` for `PostToolUse`. `exit=0`, or `exit=N, M lines on stderr, not shown`, or one of the two not-run states the footer check prints. | Nothing, unless `FAIL <event> attribution guard: expected exit=0` follows it. |
| `FAIL PreToolUse attribution guard: expected exit=0 ... on a gh pr create body without the footer` / `FAIL PostToolUse attribution guard: expected exit=0 ... on a create response whose body carries no footer` | That command did not exit 0 on the clean input the line names. A command that blocks every input fails here while passing the footer check. | Read the state. `exit=2` means the registered command is broken shell, or it or the guard it runs blocks clean bodies: compare the live hook command with `config/settings.json`, and the guard at the path it names with `scripts/attribution-guard.sh`. The not-run states read as for the footer check. |
| `FAIL PostToolUse attribution guard` | The first live `PostToolUse` command naming `attribution-guard.sh` did not exit 2 on a `mcp__github__create_pull_request` response whose `body` carries the Claude Code footer. The state ends the line in the same four forms as `FAIL PreToolUse attribution guard`, the marker being `attribution-guard: matched line in the response body ->`. The guard prints that marker only on a footer match, so exit 2 from its size cap or from a response with no `body` fails the check. | Read the state as for `FAIL PreToolUse attribution guard`. `exit=0` also means the guard at the path the command names predates its `PostToolUse` path: re-paste `env/setup.sh` and rebuild. |
| `FAIL config/plugins.tsv` | No file at that path under the repository being checked. | Read the `test -f` line above it. The deployed copy is absent, incomplete, or `HARNESS_DIR` names another tree. |
| `FAIL plugin: ... among the installed ids` | A plugin named in `config/plugins.tsv` is not among the ids `claude plugin list --json` reports. | Read the `claude plugin install ... -> exit=` line in `/home/user/bootstrap.log`, then re-run the install by hand for the current error. |
| `FAIL plugin: ... expected an id list` | No id list could be read, so the plugin could not be tested. | Act on the `FAIL live config dir agreement` line above it. |
| `jq installPath of <id> from claude plugin list --json -> exit=N count=C value=[...]` | Printed for each listed `config/plugins.tsv` plugin, and again by the content comparison of a shipped plugin: the distinct `installPath` values the list carries for it. | Nothing, unless `FAIL plugin installPath` follows it. |
| `FAIL plugin installPath: expected one installPath` | The list carries no `installPath` for that id, or several different ones, or `jq` could not read it. | Read `claude plugin list --json` by hand. Re-run the installer, or rebuild in the cloud. |
| `FAIL plugin installPath: expected an absolute installPath` | The `installPath`, converted with `cygpath -u` where it exists, is relative. | Read `claude plugin list --json` by hand. |
| `test -d <path> -> yes` or `-> no` | Whether a directory exists at the `installPath`. | Nothing, unless `FAIL plugin installPath` follows it. |
| `FAIL plugin installPath: expected a directory` | The CLI lists the plugin at a path that does not exist. | Re-run the installer, or rebuild in the cloud. |
| `test -f <path>/package.json -> yes` or `-> no` | Whether the plugin carries a `package.json`. `no` means it declares no npm dependency, and nothing further is checked for it. | Nothing. |
| `jq .dependencies keys <path>/package.json -> exit=N count=C` | `C` dependency names declared. | Nothing, unless `FAIL plugin dependencies` follows it. |
| `FAIL plugin dependencies: expected an object or no dependencies key` | The plugin's `package.json` does not parse, its top level is not an object, or its `dependencies` is not an object. | Report it to the plugin's maintainers. |
| `FAIL plugin dependency: expected a package name matching` | A declared name is outside the npm name form, so no path was tested for it. | Report it to the plugin's maintainers. |
| `test -f <path>/node_modules/<name>/package.json -> yes` | That declared dependency resolves under the `installPath`. | Nothing. |
| `test -f <path>/node_modules/<name>/package.json -> no` | That declared dependency does not resolve. `FAIL plugin dependency` follows it. | Act on the `FAIL` line. |
| `FAIL plugin dependency: expected <name>, declared by <id>, to resolve` | No `node_modules/<name>/package.json` under the `installPath`; the plugin's code that requires it fails to load, ECC's `SessionStart` hook among it. | Locally, re-run `scripts/install-local.sh` and read its dependency step lines. In the cloud, read those lines in `/home/user/bootstrap.log`, then rebuild. |
| `jq enabled of <id> from claude plugin list --json -> exit=N value=[...]` | Printed for each listed `config/plugins.tsv` plugin: the distinct `enabled` values the list carries for it, space-separated. | Nothing, unless `FAIL plugin enabled` follows it. |
| `FAIL plugin enabled` | The plugin is installed and an entry for it does not carry `enabled` true: it is disabled at some scope, the field is absent, or `jq` could not read the list. | Run `claude plugin enable '<id>'`, then start a new session. |
| `test -d <repo>/plugins/<name> -> yes` or `-> no` | Whether the repository under test ships that plugin. `no` means it ships none, as for `ecc@ecc`, and no version is compared. | Nothing. |
| `test -f <repo>/plugins/<name>/.claude-plugin/plugin.json -> yes` or `-> no` | Whether the shipped plugin directory holds a manifest. | Nothing, unless `FAIL plugin version: expected a manifest` follows it. |
| `FAIL plugin version: expected a manifest` | The repository under test holds `plugins/<name>` without `.claude-plugin/plugin.json`. | Fix the tree. This is a repository fault, not a session fault. |
| `jq .version <manifest> -> exit=N value=[...]` | The version the repository under test ships for that plugin. | Nothing, unless `FAIL plugin version: expected one non-empty string version` follows it. |
| `FAIL plugin version: expected one non-empty string version` | The shipped `plugin.json` does not parse, its top level is not an object, or its `version` is absent, empty or not a string. | Fix the tree. This is a repository fault, not a session fault. |
| `jq version of <id> from claude plugin list --json -> exit=N count=C value=[...]` | The distinct installed versions the list carries for that id. | Nothing, unless `FAIL plugin version: expected one installed version` follows it. |
| `FAIL plugin version: expected one installed version` | An entry for that id carries a version that is not a string, the entries carry several different versions, or `jq` could not read the list. `count=0` with a non-zero exit is the first or the last. | Read `claude plugin list --json` by hand. |
| `FAIL plugin version: expected <id> installed at version` | The installed plugin's version differs from the one the repository under test ships. The states that produce it include an installer run that predates a version bump, and a repository under test older than the installed plugin. | Locally, re-run `scripts/install-local.sh`, which updates the installed plugin, then start a new session. Where the versions still differ, read `claude plugin list --json` by hand. In the cloud, rebuild. |
| `FAIL plugin version: expected the name` | The id's part before `@` falls outside `[A-Za-z0-9][A-Za-z0-9._-]*`, so no manifest path was built from it. | Fix the row in `config/plugins.tsv`. |
| `compare the installed version of <id> against <manifest> -> yes, both <version>` | The installed plugin and the repository under test carry the same version. Their files are compared by the content check below. | Nothing. |
| `compare the files under the installPath of <id> against <repo> HEAD:plugins/<name> -> yes, N files` | The files under the installed plugin equal the blobs at `$REPO` HEAD, `N` in number. | Nothing. |
| `FAIL plugin contents: expected the files under the installPath of <id> to equal <repo> HEAD:plugins/<name>, actual <detail>` | The installed files differ from the blobs at `$REPO` HEAD, a file is missing or extra, or a measurement failed. The `<detail>` has the forms listed under `scripts/install-local.sh`'s plugin table. Shipped plugins only. | Locally, re-run `scripts/install-local.sh`, which reinstalls the plugin. In the cloud, rebuild. |
| `git -C <repo> ls-tree ...`, `find <installPath> ...`, `git -C <installPath> hash-object ...` | The measurements behind the content check, with the same meaning as in the `scripts/install-local.sh` plugin table. | Nothing, unless `FAIL plugin contents` follows. |
| `FAIL ECC hooks: expected no ECC hooks that failed with a SyntaxError ..., actual <N> sessions, <M> records, CLI <versions>, the newest at <UTC time>; <T> transcripts read; a newest time before the last ECC reinstall needs no action` | In `<N>` sessions of the last 24 hours, `<M>` ECC hook runs ended in a `SyntaxError`, so those hooks did nothing there. The line names no cause. `unknown` among the versions stands for a record whose version is missing, longer than 32 characters or of another form. The same check prints `-> none` where no such record exists, and `NOTE ECC hooks ... -> not determined` where the transcripts could not be read. Symbolic links below `<config dir>/projects` are not followed or counted. | List the transcripts with `grep -rl --include='*.jsonl' hook_non_blocking_error <config dir>/projects`, which also lists a transcript that only quotes the name. Each file is named after its session. Compare the CLI versions with the version `claude --version` prints, start a new session with that version and run `scripts/verify.sh` again: a newest time that has not moved means that session added no failure. Where the newest time is before the last reinstall of ECC, do nothing: the line goes 24 hours after the newest record. |
| `ECC hook commands in hooks/hooks.json of the installed ecc@ecc -> as expected` | The installed hook commands hold no four backslashes in a row. | Nothing. |
| `FAIL ECC hook commands: expected none with four backslashes in a row, ...` | The installed ECC carries the old hook text, whose hooks end in a `SyntaxError` on Windows. | Run the installer the line names, which reinstalls ECC, then start a new session. In the cloud, rebuild. |
| `NOTE ECC hook commands ... -> not read (exit=N); not counted into the exit status` | `hooks/hooks.json` of the installed ECC is absent or no JSON, or ECC is not installed. | Read the plugin lines for `ecc@ecc`. |
| `NOTE ECC hook commands ... -> none holds resolve-ecc-root, ...` | `scripts/verify.sh` cannot recognise the records of this ECC version's hooks, so `ECC hooks ... -> none` proves nothing. | Change the text `ecc_hooks_check` looks for in `scripts/verify.sh`. |
| `FAIL git AUTHOR variables` / `FAIL git COMMITTER variables` | That role's `GIT_*_NAME` or `GIT_*_EMAIL` is unset or empty. The line above names which, and separates the two. | Set both in the environment variables panel. Nothing in this repository supplies an identity. |
| `FAIL git AUTHOR identity` / `FAIL git COMMITTER identity`, `... expected an identity of the form Name <email>` | `git var` returned nothing usable for that role. | Read the state on the line above. An empty `GIT_*_NAME` exits 128; a repository git will not read is reported as such. |
| `FAIL git AUTHOR identity` / `FAIL git COMMITTER identity`, `... from that role's GIT_*_NAME and GIT_*_EMAIL` | Git did not resolve that role to the pair the session was given. | Check for a `GIT_CONFIG_KEY_n` overlay or a repository-local `user.*`. |
| `FAIL git AUTHOR identity` / `FAIL git COMMITTER identity`, `... other than the harness default` | The identity is the harness's own, not the operator's. | The panel pair is absent or holds that address, so `git var` fell through to `/root/.gitconfig`. Set the four variables in the panel. |
| `GIT_AUTHOR_EMAIL address form -> yes` / `GIT_COMMITTER_EMAIL address form -> yes` | That variable is set and holds the address form. | Nothing. |
| `FAIL git AUTHOR email` / `FAIL git COMMITTER email` | That role's `GIT_*_EMAIL` is set and is not an address. The line ends with the value and each cause: `<N> @ signs`, an empty local part, whitespace, `<` or `>` in the local part, a domain of a single label, an empty domain label, a label longer than 63 characters, a label carrying a character other than an ASCII letter, digit or hyphen, or a label with a leading or trailing hyphen. | Correct the variable in the environment variables panel. Every commit made before the correction carries the invalid email. |
| `FAIL git identity agreement` | Author and committer name different identities. | Set all four panel variables to one pair. |
| `compare GIT_AUTHOR_IDENT ... -> not run` | One role produced no usable identity, so the agreement test did not run. | Act on that role's `FAIL git ... identity` line above it. |
| `FAIL HARNESS_ASSIGNEE: ... set and non-empty` | `HARNESS_ASSIGNEE` is unset or empty. The `actual` value separates `unset` and `set but empty`. | Set it in the environment variables panel to the GitHub login that issues and pull requests are assigned to. |
| `FAIL HARNESS_ASSIGNEE: ... a GitHub login of at most 39 ...` | The value is not a login's form. The line ends with each cause: a character other than a letter, digit or hyphen, a leading or trailing hyphen, consecutive hyphens, or its length in bytes. | Correct the value in the panel. |
| `FAIL git commit.gpgsign` / `FAIL git tag.gpgsign` | The effective value inside the clone is not `false`. | Read as `actual [true]`, something re-enabled signing; `docs/environment.md` records what is known about signing here and what is not. Read as `unset`, bootstrap's write did not reach this session. |
| `git hooks delivery -> local` / `-> cloud` | Local where the manifest's `local_checkout` is non-empty. Local runs the three rows below and the commit checks under the live file's triple. | Nothing. |
| `FAIL manifest.local_checkout` | `jq` could not read the manifest to take the delivery from, so the run took cloud delivery. | Read `cat <manifest>` above; re-run the installer to rewrite it. |
| `git config --global --get-all core.hooksPath -> ...` | Printed under local delivery only. The global values, or `unset (git exit=1)`, or `unreadable (git exit=N)`. | Nothing, unless `FAIL global core.hooksPath` follows it. |
| `FAIL global core.hooksPath` | Under local delivery, a global value still names the deployed copy's hooks, so the harness hooks run for every git command on the machine; or the global config could not be read. | Re-run `scripts/install-local.sh` and read its migration lines, or unset the value as "Removing a local install" step 3 does. |
| `jq .env.GIT_CONFIG_COUNT, .env.GIT_CONFIG_KEY_0, .env.GIT_CONFIG_VALUE_0 <dir>/settings.json -> exit=N value=[...] [...] [...] (resolves to ...)`, or `-> exit=N, expected ..., actual ...` | Printed under local delivery only. The first form gives the live file's three keys and the value's canonical form, where they are the expected ones. The second gives the expected values and, for each key, `as expected`, `differs` or `absent`, or the state of a live file that is not one readable JSON object. It prints no live value. | Nothing, unless `FAIL settings git hooks triple` follows it. |
| `FAIL settings git hooks triple` | The live file does not carry `GIT_CONFIG_COUNT` `1`, `GIT_CONFIG_KEY_0` `core.hooksPath`, and a `GIT_CONFIG_VALUE_0` naming `<repo>/git-hooks`, so a session started now runs no harness hook. The line names each key as `as expected`, `differs` or `absent`, or the state of the live file, and prints no live value. | Re-run `scripts/install-local.sh` and read its `GIT_CONFIG_*` lines. |
| `git -C <repo> config --get core.hooksPath -> ...` | The effective value inside the clone and its canonical form where it names the delivered hooks, and otherwise `differs, not shown`, `unset (git exit=1)`, `unreadable (git exit=N)`, `present with empty value`, or `repo unreadable`. Under local delivery the line names the live file's triple it ran under, or `with no GIT_CONFIG_* triple`, and a match reads `as expected, not shown` where `FAIL settings git hooks triple` was printed. | Nothing, unless `FAIL core.hooksPath` follows it. |
| `compare core.hooksPath against <repo>/git-hooks -> yes` | The effective value names the delivered hook directory. | Nothing. |
| `FAIL core.hooksPath` | The effective value does not resolve to `<repo>/git-hooks`. | Under local delivery, act on `FAIL settings git hooks triple` first. Read as `unset`, the install's write did not happen or did not survive: read the install log's `GIT_CONFIG_*` lines, or in the cloud `/home/user/bootstrap.log`'s `core.hooksPath` lines; in the cloud the value may also have been lost to a rewrite of `/root/.gitconfig`. Read as `differs, not shown`, a global or system value the installer left, or a repository-local value in the clone, is in force: `git -C <repo> config --show-origin --get core.hooksPath` names the file. |
| `git commit through the effective core.hooksPath, <case> -> exit=N [<line>]` | The result of one commit in a temporary repository: `<case>` is `a message carrying a Co-Authored-By: Claude trailer`, `a clean message`, or one of the two `hook forwarding` cases below. `not run, <cause>` where the temporary repository could not be made. `<line>`, and git's output in `<cause>`, read `output not shown while the GIT_CONFIG_* triple fails` where `FAIL settings git hooks triple` was printed, and `output not shown while core.hooksPath is not confirmed` where `FAIL core.hooksPath` was printed, `git init` failed or the temporary repository uses another path. | Nothing, unless `FAIL commit-msg hook` follows it. |
| `FAIL commit-msg hook, a message carrying a Co-Authored-By: Claude trailer` | The commit was not refused with `harness commit-msg: matched line ->`. | Act on `FAIL core.hooksPath` first. With the path correct, read the line: `exit=0` means the hook did not run or did not match, so compare `<repo>/git-hooks/commit-msg`, its mode and `lib/attribution.ere` with the repository; a `harness commit-msg:` line other than the marker names the hook's own failure. |
| `FAIL commit-msg hook, a clean message` | A commit with a clean message failed. | Read the line. A `harness <name>:` line is the hooks' own refusal; any other is git's, such as an identity or signing failure. |
| `FAIL commit-msg hook, <case>: ... not run, <cause>` / `FAIL hook forwarding, <case>: ... not run, <cause>` | `mktemp -d`, `git init`, `git add`, the write of `.git/hooks/pre-commit` or `.githooks/pre-commit`, or the `git config core.hooksPath .githooks` write failed, so the commits after it did not run. | Read the cause. A `harness reference-transaction:` cause is the hooks refusing `git init`. |
| `FAIL hook forwarding, a repository's own pre-commit hook exiting 1` | A commit in a repository whose own `pre-commit` prints a marker and exits 1 was not stopped with that marker, so repositories' own hooks do not run through the harness hooks. | Act on `FAIL core.hooksPath` first. Then compare `<repo>/git-hooks/pre-commit` and `lib/dispatch.sh` with the repository. |
| `FAIL hook forwarding, a repository whose own core.hooksPath names its pre-commit hook exiting 1` | A commit in a repository whose local `core.hooksPath` is `.githooks` was not stopped by `.githooks/pre-commit`'s marker. An `actual` line carrying the previous case's marker means forwarding ran `.git/hooks/pre-commit` instead. | Act on `FAIL core.hooksPath` first. Then compare `lib/dispatch.sh`'s `hook_configured_dir` with the repository. |
| `rm -rf <temporary repository> -> exit=N` | The temporary repository's removal. | Nothing, unless `FAIL commit-msg hook cleanup` follows it. |
| `FAIL commit-msg hook cleanup` | The temporary repository could not be removed. | Remove the `mktemp -d` directory under the temporary directory by hand. |

In the session that first creates these files, verify fails on the missing
manifest. That is the correct result.

## Checking the hook matchers

The attribution guard's hooks name GitHub tools exactly, so a tool renamed in a
session drops out of the guard without a `FAIL`. To check a session's tool
names against the matchers:

1. In the session to check, have it write the name of every tool it has, one
   per line, to a file, for example `/tmp/tool-names.txt`.
2. Run the script from the tree whose matchers are to be checked, the deployed
   copy for a delivered session:

   ```
   bash /opt/my-harness-wrapper/scripts/check-hook-matchers.sh /tmp/tool-names.txt
   ```

   Locally, use `${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper` in
   place of `/opt/my-harness-wrapper`.
3. Read the result.

| Line | What to do |
| --- | --- |
| `MISSING <name>` | The file lacks that name. Where the file holds the tool under a new name, replace the name in `config/settings.json`'s matcher and in `docs/scripts.md`'s tool table under `scripts/attribution-guard.sh`. Where it holds none, change nothing: confirm the session listed every tool, deferred ones included, and that its GitHub MCP server is connected, then re-run. Never remove a name from a matcher on this check alone. |
| `UNMATCHED <name>` | Decide whether that tool writes a pull request, issue, comment or review body, or makes a commit. Where it does, add it to the `PreToolUse` matcher and to that tool table. |
| `missing -> not run` | Act on the line above it that failed: `tool names file argument -> absent`, a `test -f` or `test -r ... -> no`, `command -v jq -> none`, a `jq ... matchers ... -> exit=N` with its error, `count=0`, `<event> entries -> 0`, or `distinct tool names ... -> 0`. |
| `uncompared -> N`, `N` above 0 | A matcher alternative is not a literal tool name, so the tools it matches were not checked. Read its `not compared` line and check that matcher by hand. |

The file is the session's own report. A name in it that equals a matcher name
reads as present whether or not the session has the tool. Only names it omits
are detected. A renamed tool outside `mcp__github__` produces no `UNMATCHED`
line.

## Reading a git hook's output

The hooks in `git-hooks/` run in every repository whose effective
`core.hooksPath` names them, and print on stderr only. In the cloud that is
every git command; locally it is only the git commands Claude Code sessions
start, so these lines appear only inside a session. A commit a hook rejects
is made again without the rejected line; no hook is bypassed with
`--no-verify`.

| Line | What it means | What to do |
| --- | --- | --- |
| `harness commit-msg: matched line -> <line>` | The commit message carries that attribution line, and the commit was refused. | Remove the line, then commit again. |
| `harness commit-msg: <path>/attribution.ere holds no single pattern line, ...` | The pattern file is absent, empty or several lines, so every commit is refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness commit-msg: awk could not read the message file ...` / `... grep could not apply ...` | The check could not run, so the commit was refused. | Read the exit status; report it as a defect in `git-hooks/lib/dispatch.sh`. |
| `harness commit-msg: hidden character -> <code point> on line <n> of the commit message` | The message carries that block-class character on that line of the cleaned message, and the commit was refused. | Remove the character, then commit again. |
| `harness commit-msg: <path> could not be read, so the message was not checked; ...` | `lib/hidden-chars.sh` is absent or unreadable, so the commit was refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness commit-msg: <path> could not be applied (exit=2), so the message was not checked; ...` | `lib/hidden-chars.tsv` is absent, empty, holds a malformed row, or its scan fails, so the commit was refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness pre-commit: hidden character -> <code point> at <path>:<line>` | The staged change adds that block-class character on that line of that file, and the commit was refused. One line prints for each reported character. | Remove each character from the staged file, then commit again. |
| `harness pre-commit: zero-width character <code point> at <path>:<line>, committed as staged.` | The staged change adds that warn-class character on that line, and the commit went ahead. | Remove the character if it was not meant to be there. |
| `harness pre-commit: <path> could not be read, so the staged changes were not checked; ...` | `lib/hidden-chars.sh` is absent or unreadable, so the commit was refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness pre-commit: <path> could not be applied, so the staged changes were not checked; ...` | `lib/hidden-chars.tsv` is absent, empty, holds a malformed row, or its scan fails, so the commit was refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness pre-commit: git diff --cached could not be read, so the staged changes were not checked.` | git did not print the staged diff, so the commit was refused. | Run `git diff --cached` in the repository for git's error. |
| `harness pre-commit: git diff --cached could not be mapped to files, so the staged changes were not checked.` | The reported lines did not map to a file and line, so the commit was refused. | Report it as a defect in `git-hooks/lib/dispatch.sh`. |
| `harness <name>: the repository's git directory was not found from <dir>, and git rev-parse --git-common-dir -> exit=N, ...` | The hook could not find the repository, so it refused rather than skip the repository's own hook. | Run the git command from inside the repository. A `.git` file whose first line is not `gitdir: <path>` also leads here. |
| `harness <name>: git config --show-scope --type=path --get-all core.hooksPath -> exit=N, ...` | The lookup of the hooks directory git would use without the harness failed, so the hook refused rather than skip the repository's own hook. | Run `git config --show-scope --get-all core.hooksPath` in the repository for git's error, such as an unreadable config file or a `~user` path naming no user, and correct it. |
| `harness <name>: <path> was not run, it is not executable.` | The repository's own hook exists without the executable bit, which git also skips. | `chmod +x <path>` where it should run. |
| `harness <name>: <dir>/lib/dispatch.sh could not be read; ...` | The hook directory is incomplete, so the hook refused. | Re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `harness push-to-checkout: Working directory has unstaged changes` and git's other `updateInstead` refusals | The repository has no `push-to-checkout` hook, and git's default refused the push. | As without the harness: clean the target repository's working tree. |
| `harness proc-receive: the repository has no executable proc-receive hook at <path>.` | `receive.procReceiveRefs` is set and the repository has no hook to serve it. | As without the harness: install the hook, or unset the key. |
| `Hook already exists: pre-push`, from `git lfs install` or `git lfs update`, in the cloud or locally inside a Claude Code session | git-lfs found the harness hooks in the directory `core.hooksPath` names and installed nothing, so the repository has no LFS hooks unless it already had them. | Locally, run `git lfs install` in a terminal outside the session: it reads no triple and installs into the repository's own hooks, which the harness hooks forward to inside sessions. In the cloud, take each hook's contents from `git lfs update --manual`, and write them into the repository's own `<common dir>/hooks`, `.git/hooks` in a plain clone, not into the path it names, which is the harness directory; the harness hooks forward to them. Never run the suggested `--force`: it overwrites the harness hooks in the deployed copy for every repository, as `FAIL deployed copy changes` then shows. |
| `attribution-guard: <path> holds no single pattern line, so the body was not checked.` | The attribution guard found no usable pattern file in the harness tree, so it blocked the write. | Restore the tree: re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `attribution-guard: hidden character -> <code point> on line <n>` | The body, or the text of a write command, carries that block-class character on that line of the scanned text, and the write was blocked with exit 2. | Remove the character, then retry. |
| `attribution-guard: <path> could not be read, so the body was not checked.` | `git-hooks/lib/hidden-chars.sh` is absent or unreadable, so the write was blocked. | Restore the tree: re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `attribution-guard: <path> could not be applied, so the body was not checked.` | `git-hooks/lib/hidden-chars.tsv` is absent, empty, holds a malformed row, or its scan fails, so the write was blocked. | Restore the tree: re-run `scripts/install-local.sh`, or rebuild in the cloud. |
| `attribution-guard: zero-width character <code point> on line <n> of the body; it was sent as written.`, in `additionalContext` on stdout | The body carries that warn-class character, and the write went ahead. | Remove the character if it was not meant to be there. |

## Reading the session-start check

```
bash /opt/my-harness-wrapper/scripts/session-check.sh
```

The `SessionStart` hook runs it at every session start, and its output arrives
beside the first prompt. It exits 0 in every case.

In a cloud session it prints whether `/home/user/bootstrap.log`'s mtime is at or
after the boot time, and each repository under `/home/user` with its branch and
short HEAD. In a local session, one whose manifest carries `local_checkout`, it
names that deployed copy, the installer's log and the log's mtime instead. In
both it names `verify.sh`'s result: every `FAIL` and `NOTE` line, or the
`fail -> N` tally where there are none, or, where it printed neither, its
output lines prefixed `verify.sh |` up to `SESSION_CHECK_OUT_LINE_CAP` of them.
A `FAIL` line is decoded by the table above.

The `verify.sh` run is stopped at `SESSION_CHECK_VERIFY_TIMEOUT`, 75 seconds by
default, and killed `SESSION_CHECK_VERIFY_KILL_AFTER`, 5 seconds by default,
later, inside the `SessionStart` hook timeout of 90 seconds that
`config/settings.json` sets.

| Line | What it establishes | What it does not establish |
| --- | --- | --- |
| `verify.sh -> timed out after <N>s, process group killed (exit=124)`, or `(exit=137)` | `verify.sh` ran past `SESSION_CHECK_VERIFY_TIMEOUT`, default 75 seconds, and its process group was killed after `SESSION_CHECK_VERIFY_KILL_AFTER`, default 5 seconds. | Which check was slow. |
| `log mtime >= boot time -> yes` | `/home/user/bootstrap.log` was last written at or after `uptime -s`'s boot time. | That this session built the snapshot: any write to the log after boot, such as a hand-run of the init script, also reads `yes`. |
| `log mtime >= boot time -> no` | The log was last written before the boot time. | That this session restored a snapshot: any log last written before the boot time reads `no`, whatever wrote it. |
| `git -C <dir> config --show-origin --get core.hooksPath -> exit=N value=[<origin> <value>]` | The value git uses in that repository and the file that sets it. In the cloud, an origin inside the repository's own `.git/config` means the harness hooks do not run there. Locally, the origin `command line:` is the session's `GIT_CONFIG_*` triple, which outranks the repository's own value. | That the directory it names holds the harness hooks, or that they work. `scripts/verify.sh` checks that for the deployed copy only. |
| `NOTE hidden character U+<code point> at <path>:<line>`, or `NOTE zero-width character ...` | That file of the working repository, one of `CLAUDE.md` or `AGENTS.md` at any depth, a Markdown file under `.claude/`, or `.mcp.json`, carries that character, first on that line. Open the file in an editor that shows the character before trusting its text. | That the character was planted, that the line holds no second one, or that a file with no `NOTE` is safe: characters outside the classes of `git-hooks/lib/hidden-chars.tsv` are not reported. |
| `NOTE hidden-character scan stopped at the cap of 200 files`, or `of 5242880 bytes (5 MiB)` | The scan stopped before the file the line names. | Anything about that file or the files git lists after it. |
| `NOTE hidden-character scan stopped at the cap of 50 NOTE lines, in <path>` | That file and the files before it gave 50 `NOTE` lines, and the scan stopped. | Anything about the rest of that file or the files after it. |
| `NOTE hidden-character scan stopped at the cap of <N>s (exit=124)`, or `(exit=137)` | The scan ran past its time bound, 85 seconds less the time the check had already run, and was killed, 2 seconds later where the status is 137. | Anything about a file with no `NOTE` above the line. |
| `hidden-character scan <top> -> git ls-files exit=0 files=N bytes=N notes=0` | The scan read N files of that repository and found no character of the classes. | That the repository has no other instruction file: an ignored file, a submodule's file and a file under another name are not scanned. |
| `git -C <dir> rev-parse --show-toplevel -> exit=N, hidden-character scan not run`, or `hidden-character scan -> not run, ...` | Nothing was scanned: git names no work tree for the working directory, or the scanner, the pattern file, a file size or a line count could not be read. | That the instruction files are clean. |

`/home/user/session-check.log` holds every run's output, appended. Locally the
file is `session-check.log` in the config directory.

`config/CLAUDE.md` requires a session whose check reports a `FAIL` to name it in
its first reply. A hidden-character `NOTE` is never a `FAIL`.

## Auto-fix on pull requests

Do not switch on Claude Code's Auto-fix or run `/autofix-pr` for a pull request
a cloud harness session created: that session already watches it, and a second
watcher answers the same comments. This does not hold where that session's
reply says it has no subscription tool and schedules no check: nothing watches
that pull request.

For a pull request a local harness session created, Auto-fix is the harness's
own path. The session switches it on with `mcp__ccd_pr__set_monitor`, or gives
you the `/autofix-pr` command to run where it has no such tool. Where it switched
Auto-fix on, tell that session in chat after you post a comment on that pull
request. A comment by the
pull request's author raises no event. The probe on pull request #112 could not
tell the author from the repository owner or the account `gh` is signed in
with, which were one account. Tell a local session when its pull request merges
or closes: no event reported a merge or a close when probed. Claude Code's auto
mode classifier refused the `set_monitor` call when probed, so
`config/settings.json` lists `mcp__ccd_pr__set_monitor` under
`permissions.allow`, and the local install adds it to the live list, keeping
every entry already there.

## Permission deny rules

`config/settings.json` delivers these `permissions.deny` rules. They are
defence in depth. The rules in `config/CLAUDE.md` stay the primary control.

| Rule | Matches |
| --- | --- |
| `Read(**/.env)` | A file named `.env` in the session's current directory or any directory under it. |
| `Read(**/.env.local)` | A file named `.env.local` there. |
| `Read(**/.env.*.local)` | A file there whose name starts with `.env.` and ends with `.local`, such as `.env.production.local`. |
| `Read(**/*.pem)`, `Read(**/*.key)` | A file there whose name ends with `.pem` or `.key`. |
| `Read(**/id_rsa*)`, `Read(**/id_ed25519*)` | A file there whose name starts with `id_rsa` or `id_ed25519`, the `.pub` files included. |
| `Read(~/.ssh/**)` | Every file under `.ssh` in the home directory. |
| `Read(~/.aws/credentials)` | That file in the home directory. |
| `Read(~/.config/gh/hosts.yml)` | That file in the home directory. |
| `Edit(~/.claude/settings.json)`, `Edit(~/.claude/CLAUDE.md)` | The live settings file and the live payload. |
| `Edit(~/.claude/my-harness-wrapper/**)` | Every file of a local install's deployed copy. |
| `Edit(//opt/my-harness-wrapper/**)` | Every file of the cloud clone, by its absolute path. |

`.env.example` and `.env.sample` match no rule. Neither does any other
`.env.<name>` file that does not end in `.local`, such as `.env.production`.
No rule names `settings.local.json` or a project's `.claude` directory. The
first seven rules anchor at
the session's current directory, so they match no file in a parent directory
or in another project. On Windows, `gh` keeps its `hosts.yml` under
`%AppData%\GitHub CLI`, which no rule names.

A `Read` rule refuses the Read tool, and also the Edit and Write tools on the
same path. An `Edit` rule refuses every built-in tool that edits files. In a
Bash command, both apply to redirection targets and to the file commands Claude
Code recognizes, such as `cat`, `head`, `tail`, `sed` and `tee`. They do not
apply to a command that reads a file without naming it, to a program called by
its path, to a command inside `sh -c`, or to a script that opens the file
itself. Source: `https://code.claude.com/docs/en/permissions`, read on
2026-11-23.

A session therefore cannot change the live `settings.json` or `CLAUDE.md` with
its file tools. Change `config/` in a checkout and run the installer, or edit
the live file by hand.

Observed on 2026-11-23 with Claude Code 2.1.317 on Windows 11, in `claude -p`
runs with `--settings` naming a file that held these rules and one more `Edit`
rule, of the `~/` form, for a stand-in settings file:

| Action | Result |
| --- | --- |
| Read tool on `.env` and on `key.pem` | refused, `File is in a directory that is denied by your permission settings.` |
| `cat .env`, `head -1 .env` | refused, `Permission to use Bash with command ... has been denied.` |
| Read tool on `.env.example`, `cat .env.example` | the file's text |
| Edit tool on the stand-in file | refused, with the Read tool's message |
| Edit tool on another file in the stand-in's directory | edited |
| `cp <file> <stand-in>`, `echo x > <stand-in>` | refused, with the Bash message |
| `sh -c "cat .env"`, `/usr/bin/cat .env`, `grep -r PROBE_VALUE .` | the file's text |

## Governance guard and denial log

| What you see | What it means | What to do |
| --- | --- | --- |
| A refused call with `governance-guard: B1 ...` to `B4 ...` | The guard denied the call. The line names the rule, what matched and the next step. | Do the step the line names yourself, if it is needed. `docs/environment.md`, "Native governance controls", lists the known false blocks. |
| `governance-guard: B7 command size, Bash call: the command is too long to check. Split it, or write its text with the Write tool.` | The command is too long to judge within the hook's 10 seconds. No other rule has read it. | Nothing. The session splits the command or writes the text with the Write tool. |
| An approval prompt with `governance-guard: B4 settings write, ...` | A session is about to write a project's `.claude/settings.json`, `.claude/settings.local.json` or `.mcp.json`. | Read the change, then approve or refuse it. |
| The same line as a tool error in a headless session | Claude Code denied the `"ask"`. | Make the change yourself, if it is needed. |
| A tool error with `governance-guard: B4 settings write, ...` in a `bypassPermissions` session | The guard denies a write to a project's `.claude/settings.json`, `.claude/settings.local.json` or `.mcp.json` in `bypassPermissions` mode. | Make the settings change yourself, or run the step in a session that asks. |
| `governance-guard: jq is not on PATH, ...` or `could not read the hook input, ...` | That call was not checked. | Install `jq`, or report the input. |
| A refused call with `governance-guard: B6 analysis thread write, ...` | The session is recorded as an analysis thread, which changes no repository and no forge, and the guard denied a commit, push, merge, tag, pull request or issue write, a writing `gh api` call, a GitHub MCP write, a Claude Science cell that uses `git` or `gh`, or a call naming the role files. A command sent to a linked computer is refused like a `Bash` command. | Have the coordinator start a thread that may make the step. Where the session is not an analysis thread, its role file under `my-harness/roles/` in the Claude config directory says `analysis-thread`; report it. |

What an `"ask"` does in a nested desktop session is not established.

The denial log holds one line per denial by the governance guard, the web gate
and the attribution guard. It holds no line for an `"ask"`. The `rule` values
are in `docs/scripts.md`, in each hook's section.

Show the last ten denials:

```
tail -n 10 "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/denials.jsonl"
```

Count the denials by hook and rule:

```
jq -r '[.hook, .rule] | join(" ")' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/denials.jsonl" | sort | uniq -c
```

An absent file does not show that nothing was denied: the log also gets no line
where `jq` is absent or the directory cannot be written. The log has no
rotation. Delete the file when you no longer need it, and the next denial
creates it again.

## Merging a combined branch

A major change, one the orchestrator splits into two or more pull requests,
lands through a combined branch, `release/<words>` or `release/<n>-<words>`.

1. Before the first brief, the orchestrator creates the combined branch from
   `main` with one empty commit, pushes it, and opens the combined pull request
   against `main` as a draft, with the closing footers.
   Where the repository tracks `.github/labels.json`, it runs
   `bash <harness>/scripts/labels.sh sync` from the project checkout once,
   before the first brief, `<harness>` being the deployed harness copy.
2. Each nested session works in its own worktree, cut from the combined branch,
   and opens its pull request against the combined branch with `Refs:` lines
   and no closing keyword. It labels that pull request with
   `bash <harness>/scripts/labels.sh apply pr <n> --areas --add type/<type> --add size/<band>`,
   adding `size/over-budget` when over its review budget. For a pull request
   with its own decision record (ADR), the session pushes its first commit,
   opens the pull request as a draft, commits the ADR under the pull request's
   number, then sets the body's first line, `ADR: <URL>`, to the ADR's path
   on its own head branch. That ADR goes into
   `nested/` in the combined ADR's folder, which the brief names. From its
   first commit its status is `На рассмотрении`, and its `Родительское решение`
   links the combined ADR. It gets no index row. The first line of a
   mechanical pull request's body links its parent's ADR. Before a pull
   request leaves draft or is reported ready, the session asks you each open
   question in its conversation and records each answer in the ADR's
   `Решение`. By then, `scripts/adr-check.sh` also exits 0 on the pull
   request, where the `my-harness:decision-records` skill gives it a run. No
   nested pull request bumps `export BOOTSTRAP_VERSION=` in `env/setup.sh`,
   except the one in step 5.
   No nested session runs the deslop pass except the deslop session of
   step 6. The spec's requirement lines are one
   nested session, which merges first. Documentation more than one part
   changes is one documentation nested session, which starts after those parts
   have merged and merges before the bump of step 5; documentation one part
   changes stays in that part.
3. The orchestrator verifies each nested pull request under the
   `my-harness:task-delegation` skill, which includes its run of
   `scripts/adr-check.sh`, runs `ponytail:ponytail-review` on its diff, has its
   nested session fix every finding, and merges it into the combined branch at
   the head commit it verified, once it merges without conflict. The
   verification and the merge approve the child's ADR. Right after the merge,
   the orchestrator switches that pull request's first line to the ADR's path
   on the combined branch. A conflict resolution
   goes to a nested session.
4. Once every nested pull request but the version bump is merged, the
   documentation one included, one nested session writes the combined ADR
   under the combined pull request's number, with its index row. It also sets
   the status of every merged child's ADR to `Принято`. Its pull request
   carries the combined ADR in place of its own, and the orchestrator merges
   it, then switches its first line to the ADR's path on the combined branch.
   The first line of the combined pull request's body links that ADR.
5. Once every other nested pull request is merged, one nested session opens a
   pull request against the combined branch holding only the
   `BOOTSTRAP_VERSION` bump, and the orchestrator merges it. No later commit
   changes the version line.
6. Where the `deslop-please` tool finds a Rust, Python, TypeScript or
   JavaScript project and the combined branch's diff against `main` changes a
   Rust, Python, TypeScript or JavaScript file, the orchestrator starts the
   deslop session, under the `my-harness:task-delegation` skill's "Deslop
   pass". It cuts its branch from the combined branch's head, runs the pass,
   fixes every new finding, runs the pass a second time, and opens a pull
   request against the combined branch, which the orchestrator verifies and
   merges. The orchestrator runs no deslop pass itself.
7. The orchestrator runs `ponytail:ponytail-review` on the combined branch's
   diff against `main`. A nested session fixes every finding in a pull request
   against the combined branch.
8. The orchestrator runs the A/B probe on the combined branch's resulting head.
   A blocked verdict goes to a nested session as a fix, and the probe runs
   again after that fix merges.
9. Once the verdict is not blocked and `scripts/adr-check.sh` exits 0 on the
   probed commit, the combined pull request leaves draft with the A/B verdict
   in its description. Where the runner exited 2, it stays a draft stating
   "A/B not run".
10. The orchestrator asks you in its conversation to approve the combined ADR.
    With the message it gives you a copy of the combined ADR as a Markdown
    file, and gives it again with each later ask. Each change you request
    goes through a nested session and the review gate and updates the ADR.
    Then the probe, where one ran, runs again, and the orchestrator asks
    again.
11. On your approval, one nested session makes a commit that sets `Принято` in
    the combined ADR's `Статус` line and in the `Статус` cell of its index row,
    and changes nothing else. That commit gets no ADR, no ponytail pass and no
    new probe.
12. The orchestrator switches the combined pull request's first line to the
    combined ADR's path on `main`. On the new head, it runs
    `scripts/adr-check.sh --approved`
    with the combined pull request's body and number. Once it exits 0, the
    orchestrator reports the pull request ready to merge.
13. You merge the combined pull request, then deploy it under "Deploying a
    change" from step 3.

On the combined branch the order is the combined ADR, then the version bump,
then the deslop session's pull request, where one starts, then the ponytail
pass and its fixes, then the probe on the resulting head, then the combined ADR's approval
and the commit that sets `Принято`.

A ponytail pass runs after the review gate's reviewers have approved the
branch's commits, and its output is data. A pass that does not approve gets a
second pass after its fixes. A branch merges after at most two passes, and a
merge after a second pass that does not approve is reported as made at the
cap. A fix in a held category of `my-harness:pull-request-comments` waits for
your release in the session. The fix pull request of step 7 and the deslop session's pull request of
step 6 get no pass of their own. Where
`ponytail:ponytail-review` cannot be invoked, the pass is skipped and the
orchestrator's report names the branch. `config/CLAUDE.md`'s Git workflow
section holds the full rule.

A change that does not split goes to one nested session, whose pull request
targets the base branch, `main` or the branch the task names, and carries its
own `BOOTSTRAP_VERSION` bump and, unless it is mechanical, its own standalone
ADR in its own folder, with its index row, in the order step 2 gives. A pull
request of a mechanical kind with no parent that has or will have an ADR, such
as a version bump opened on its own, is not mechanical. Where the
`deslop-please` tool finds a Rust, Python, TypeScript or JavaScript project,
and that pull request's diff changes a file in one of those languages, the
orchestrator starts a deslop session after verifying it. The deslop session's
pull request targets the one pull request's head branch, and the orchestrator
verifies the one pull request again after merging it. After the probe, or after verification
where no probe runs, steps 10 to 12 apply to the standalone ADR and its pull
request. On the subagent path, the session does the work those steps give the
orchestrator and the nested session.

In a Claude Code Project, the project conversation is the coordinator, which
decomposes and starts every thread, and the combinator thread does the
orchestrator's other steps above. A task thread stands in a nested session's
place. `config/project-instructions.md` and the project path of the
`my-harness:task-delegation` skill hold the roles.

## Setting up a Claude Code Project

A Project runs the project path: the coordinator in the project conversation,
the combinator on the PC, or in the cloud where the PC cannot take it, cloud
threads for the task threads, the deslop thread and analysis threads, and test
threads on the PC. Analysis threads keep the knowledge store in the Project's
memory and files, and no other thread writes the store's own files. A
combinator on the PC and a test thread may read its files under `kb/`.
`docs/environment.md`, "Claude Code Projects", holds the documented facts
these steps rest on, the live trials' answers and the questions they left
open.

1. At claude.ai/code or in the desktop app's Code tab, select **Projects**,
   then **New project**, with **Project coordinator** on. Add the repositories
   the work needs under **Context**, or later in **Project settings >
   Environment**. Each is on github.com, with the Claude GitHub App installed
   on it and push access from the connected GitHub account.
2. In **Project settings > General**, set **Coordinator** to Sonnet, and
   **Threads** to Sonnet at effort `high`. The Projects page names no effort
   setting for the coordinator. Its conversation runs at `low` at most, by the
   app's answer of 2026-12-31 in one Project, and nothing is left to set for
   it. The coordinator asks for each thread at the alias and effort of its role's
   row in `config/project-instructions.md`, `fable` at `medium` for the
   combinator thread. It asks again by the full id where the thread tool
   refuses the alias, and stops where the tool accepts no model of that family
   or refuses the effort.
3. Paste the whole of `config/project-instructions.md`, read from `main`, into
   **Project settings > General > Project instructions**, before the project
   conversation's first message. In the live trial, instructions set after it
   reached the coordinator cut off; whether instructions set before it arrive
   whole is not shown, and a coordinator with a cut-off copy reads the whole
   text from the project settings. Paste it again after
   each change to the file merges. The field takes up to 32,768 characters
   by the report of 2026-12-17 in `docs/environment.md`, while the Projects
   page states 16,000, and `scripts/test-project-rules.sh` checks the file's
   size against 32,768.
4. In **Project settings > Environment**, pick the cloud environment whose
   setup script is `env/setup.sh`, kept under "Deploying a change".
   Turn memory on in the claude.ai settings: with it off, no thread reads or
   saves project memory, and the knowledge store has no index. Upload
   `project-instruction.md`, your Cowork instruction, to the Project's
   **Context** tab, where cloud threads read it at
   `/mnt/project-files/project-instruction.md`.
5. On the PC, in the desktop app, set the Remote Control dropdown to
   **Continue and start new sessions** or **Only start new sessions**, add to
   the app's **Folders** list the folder of every repository the Project
   changes or tests, not only the harness's, with **Worktree** on in each
   folder's options, and set **Keep computer awake for Claude Code** to
   **While Remote Control is on** in **Settings > Code**. Keep the app open.
   In **Project settings > Environment**, add the same folders to **Folders
   Claude can use without asking**: a start in any other folder waits on an
   **Allow Claude to work in a folder on your computer** card, and the
   coordinator then starts the combinator in the cloud. A combinator in the
   cloud moves back to the PC only when a thread's report or a message wakes
   the coordinator; with nothing reporting, no timer moves it. A thread on the
   PC loads the harness installed there, so a PC whose install is older than the
   pasted instructions follows the instructions for what its skill lacks; run
   `scripts/install-local.sh` after each merge. In a terminal instead, run
   `claude remote-control --spawn worktree` in each repository folder and
   leave it running. Claude Code on the PC is v2.1.302 or later. Where the
   organization requires Trusted Devices, Remote Control is unavailable while
   `DISABLE_TELEMETRY` or `DO_NOT_TRACK` is set; the harness sets neither.
   In the live trial, the coordinator reported that Claude Code on the PC
   refused a test thread while both were set. A PC whose installed harness set
   them runs `scripts/install-local.sh` once this change has merged, before
   its first test thread. In the trial, the test thread started once both were
   removed, without a restart of the desktop app. A test thread's Docker test
   clones the ref inside the container or with `core.autocrlf=input`: a
   Windows checkout's CRLF endings broke scripts in the Linux container, and
   `core.autocrlf=false` still writes CRLF under a `text` attribute.
6. In the project conversation, send the task: the issue or the change, the
   repository, and the base branch where it is not `main`. A question, a
   change request, a pasted report or a reported merge goes to an analysis
   thread, which answers or writes a task prompt. The coordinator starts a
   combinator for a task prompt only after you name that prompt and tell it to
   start, in your own words in the project conversation.
7. It worked where the combinator thread's brief opens with `combinator-thread
   -> base: <base branch>`, the combinator's first report names its model,
   where it runs and the code facts, the coordinator's reply then carries
   `decomposition -> nested: <count>, base <base branch>`, and the
   combinator reports the combined branch and its draft pull request, or the
   base branch for a change that does not split.
8. Approve an ADR in the combinator thread or in the project conversation,
   where the coordinator puts the combinator's ask to you; the coordinator
   passes your message on to the combinator. Release a held change in your own
   words in the combinator thread. A permission prompt waits inside its own
   thread, and a message to the coordinator does not answer it.

A part that fails its verification twice, or whose thread stops without a pull
request, goes to one fallback thread before you are asked. The rules are in
`config/project-instructions.md`, "The fallback thread".

No live trial has run task threads on Sonnet. In the first changes, read the
first Russian ADR from such a thread closely, and count the parts that pass
their verification on the first try. Where fewer than 8 of the first 10 do, set
task threads back to `opus` at `medium`, as a change to the harness.
`docs/environment.md`, "The test of the role models", holds the test behind the
models and what it does not show.

### Trying a branch before it merges

1. Create a separate cloud environment for the trial, and paste
   `env/setup.sh` into its setup script with the `HARNESS_REF` line set to the
   branch.
2. Add these lines to that setup script after the `scripts/bootstrap.sh` call
   and before its final `exit 0`, since lines after `exit 0` never run. They
   copy the deployed clone, give its `my-harness` a version with a trial suffix,
   replace the marketplace `my-harness-wrapper` with the copy, and install
   `my-harness` and `deslop-please` from it:

   ```bash
   TRIAL_PLUGIN=/opt/my-harness-trial-plugin
   MANIFEST=plugins/my-harness/.claude-plugin/plugin.json
   cp -a "$HARNESS_DIR" "$TRIAL_PLUGIN"
   TRIAL_VERSION="$(jq -r .version "$TRIAL_PLUGIN/$MANIFEST")-trial.1"
   jq --arg v "$TRIAL_VERSION" '.version = $v' "$TRIAL_PLUGIN/$MANIFEST" > /tmp/trial-manifest.json && cp /tmp/trial-manifest.json "$TRIAL_PLUGIN/$MANIFEST"
   claude plugin uninstall my-harness@my-harness-wrapper --scope user --yes
   claude plugin marketplace remove my-harness-wrapper
   claude plugin marketplace add "$TRIAL_PLUGIN"
   for p in my-harness deslop-please; do claude plugin install "$p@my-harness-wrapper" --scope user --yes; done
   ```

   A cloud thread's session-start check then prints the `FAIL plugin version`
   line of the table below.

3. Create a Project for the trial under the steps above, with that
   environment in step 4 and the branch's own `config/project-instructions.md`
   in step 3.
4. Delete the trial environment when the trial ends.

The normal environment is not edited for a trial, and `env/setup.sh` in the
repository does not change. Raise the trial suffix for each new trial.

A trial tests the branch's payload, pasted instructions and skills. A thread
loads the installed trial plugin in place of the claude.ai account's copy. The
coordinator's skills come from the account, so a trial does not show the
branch's skills in the coordinator. `verify.sh` prints three lines this setup
causes:

| Line | Cause |
| --- | --- |
| `FAIL plugin version: expected my-harness@my-harness-wrapper installed at version [<version>] …, actual [<version>-trial.<n>]` | the trial suffix |
| `FAIL plugin contents: expected the files under the installPath of …` | the changed `plugin.json` |
| `FAIL deployed copy branch: expected [refs/heads/main] …, actual [refs/heads/<branch>]` | the deployed copy is on the branch |

## Before every commit

Hand-run `scripts/bootstrap.sh`, `scripts/verify.sh` and
`scripts/session-check.sh` before committing a change to them. Hand-run
`scripts/install-local.sh` against a copy of the config directory, with
`CLAUDE_CONFIG_DIR` naming the copy, never against the live one. That run
exercises `scripts/plugin-dependencies.sh` through a deployed copy cloned from a
local repository whose `main` carries the change, named in `HARNESS_REPO_URL`.
Without that variable, a changed installer hands over to the one on `main`, and
its later steps do not run.
Run
`scripts/test-attribution-guard.sh` before committing a change to
`scripts/attribution-guard.sh`, to `git-hooks/lib/hidden-chars.sh` or
`git-hooks/lib/hidden-chars.tsv`, or to the test script itself; it exits 0 only
where every case passes. Run `scripts/test-web-guidance-gate.sh` before
committing a change to `plugins/my-harness/hooks/web-guidance-gate.sh`, to
`plugins/my-harness/hooks/hooks.json` or to the test script itself; it exits 0
only where every case passes. Run `scripts/test-pr-comment-rules.sh` before
committing a change to `config/CLAUDE.md`'s Pull request comments section, to
the `pull-request-comments` skill or to the test script itself; it exits 0 only where every check passes. Run
`scripts/test-orchestrator-rules.sh` before committing a change to
`config/CLAUDE.md`'s Harness, Git workflow, A/B probes or Pull request comments
section, to the `task-delegation` or `pull-request-comments` skill or to the
test script itself; it exits 0 only where every check passes.
Run `scripts/test-team-practice-rules.sh` before committing a change to
`config/CLAUDE.md`'s Language, Attached documents, Claims, Documentation,
Writing code, Harness, Git workflow, Pull request comments or Issues section,
to the `pull-request-comments` skill or to the test script itself; it exits 0
only where every check passes. Run
`scripts/test-adr-check.sh` before committing a change to
`scripts/adr-check.sh` or to the test script itself, and
`scripts/test-decision-record-rules.sh` before committing a change to
`config/CLAUDE.md`'s Language, Documentation, Harness, Git workflow or A/B
probes section, to the `decision-records` skill or its templates, to the
`task-delegation` skill, to an ADR under `docs/adr/` or to the test script
itself; each exits 0 only where every case or check passes. Run `scripts/test-labels.sh`
before committing a change to `scripts/labels.sh`, to `.github/labels.json` or
to the test script itself; it exits 0 only where every case passes. Run
`scripts/test-repository-templates.sh` before committing a change to
`plugins/my-harness/skills/repository-setup/`, to `docs/repository-layouts.md`
or to the test script itself, and `scripts/test-experiment-template.sh` before
committing a change to the `python-experiment/` template, to `probe/Dockerfile`
or to the test script itself, in the probe image where the host lacks Python
with `hydra-core` and `python-dotenv`; each exits 0 only where every case it
runs passes.
Run `scripts/test-install-settings.sh` before committing a change to the settings
merge of `scripts/install-local.sh` or `scripts/bootstrap.sh`, to
`hook_run` or the `core.hooksPath` checks in `scripts/verify.sh`, or to the test script
itself; it exits 0 only where every check passes.

Before committing a change to
a file in the first column, or to the test script itself, run the test script in
the second. Each exits 0 only where every check passes.

| Change | Test script |
| --- | --- |
| `plugins/my-harness/hooks/governance-guard.sh` or `hooks.json` beside it, or `permissions.deny` in `config/settings.json` | `scripts/test-governance-guard.sh` |
| `scripts/plugin-refresh.sh`, the plugin step of `scripts/bootstrap.sh` or `scripts/install-local.sh`, or the hand-over of `scripts/install-local.sh` | `scripts/test-plugin-refresh.sh` |
| `ecc_text_check` or `ecc_hooks_check` in `scripts/verify.sh` | `scripts/test-verify-ecc-hooks.sh` |
| A tracked `*.md` file, the rule on private details in `config/CLAUDE.md` or `config/project-instructions.md`, or `scripts/test-decision-record-rules.sh`, which holds the patterns | `scripts/test-private-details.sh` |
| `plugins/my-harness/hooks/denial-log.sh` | `scripts/test-denial-log.sh`, `scripts/test-governance-guard.sh`, `scripts/test-web-guidance-gate.sh` and `scripts/test-attribution-guard.sh` |
| `scripts/plugin-inventory.sh`, or the inventory rule of `docs/environment-changes.md` | `scripts/test-plugin-inventory.sh` |
| `config/project-instructions.md`, `config/CLAUDE.md`'s Harness section, or the `task-delegation` skill | `scripts/test-project-rules.sh` |
| The `analysis-work` skill, its `references/knowledge-store.md` or its `references/gpu-jobs.md` | `scripts/test-analysis-rules.sh` |
| `scripts/gpu-job.sh` | `scripts/test-gpu-job.sh` |

Run `scripts/test-session-check.sh` before
committing a change to `scripts/session-check.sh`, to
`git-hooks/lib/hidden-chars.sh` or `git-hooks/lib/hidden-chars.tsv`, or to the
test script itself; it exits 0 only where every case passes. Run
`scripts/test-deslop-install.sh` before committing a change to
`scripts/deslop-install.sh`, to `config/deslop-please.pins` or to the test
script itself; it exits 0 only where every case passes. Run
`scripts/test-deslop-run.sh` before committing a change to
`scripts/deslop-run.sh`, to `scripts/docker-lib.sh`, to
`config/deslop-please.Dockerfile`, to `config/deslop-please.pins` or to the
test script itself, and `scripts/test-ab-probe.sh` and
`scripts/test-gpu-job.sh` as well for a change to `scripts/docker-lib.sh`; each exits 0 only where every case passes. Run
`scripts/test-deslop-rules.sh` before committing a change to
`config/CLAUDE.md`'s Documentation, Harness, Git workflow or A/B probes
section, to the `task-delegation` skill, to `plugins/deslop-please/`, to
`.claude-plugin/marketplace.json`, to `config/plugins.tsv` or to the test
script itself; it exits 0 only where every check passes. Run
`scripts/test-diagrams-rules.sh` before committing a change to the Diagrams
bullet of `config/CLAUDE.md`, to the `pictures` skill, to `config/plugins.tsv`
or to the test script itself, and `scripts/test-verify-diagrams.sh` before committing a change to
`scripts/verify.sh` or to the test script itself; each exits 0 only where
every check it runs passes. Run
`scripts/test-hook-forwarding.sh` before committing a change to `git-hooks/`
or to that script. It exits 0 only where every case passes, and it needs a
checkout holding commit `5f3f87a`. `bash -n` is not
a gate here: it accepts invalid parameter expansion that fails at runtime.
`shellcheck` is not installed in this sandbox. Never execute `env/setup.sh`; run
`bash -n` on it, and exercise the branches a change touches by extracting them
into a scratch script.

Stage the change and invoke every applicable reviewer on the staged diff.
`config/CLAUDE.md`'s Harness section carries the table that decides when a round
ends and what to do, and travels to every session, so it is not restated here.

## Running the A/B probe by hand

`scripts/ab-probe.sh` compares a baseline and a candidate commit of a project
whose candidate carries `probe/`. `docs/scripts.md` carries the contract a
project's `probe/` meets. For a combined branch, the candidate is its head
after the version bump, the deslop session's pull request where one starts,
and the combined branch's ponytail fixes have merged.

1. Start Docker. Locally on Windows, Docker Desktop with the Linux engine, used
   from Git Bash.
2. Run the runner from a harness checkout, naming the project's clone or
   worktree and the two refs:

   ```
   bash scripts/ab-probe.sh <repo> <baseline-ref> <candidate-ref>
   ```

   Add `--runs 3` where a check is suspected of flaking: a check that passes in
   any baseline run and fails in any candidate run reads as a regression.
3. Read the result.

| Exit | Last line | What to do |
| --- | --- | --- |
| 0 | `verdict -> no regression, ...` | Nothing blocks. `shown` lines are the checks the change adds or fixes; `failing on both` and `not passing` lines are reported in the pull request. |
| 1 | `verdict -> blocked, ...` | Fix each `regression` check on the candidate, then run again. |
| 2 | `verdict -> not run` | Act on the line above it. A failed build prints the last 20 lines of the build log first. |

Where no Docker is available, as in a cloud session, the runner exits 2 with
`docker info -> exit=N, probe not run` or `command -v docker -> none, probe not
run`. The combined pull request then stays a draft whose description states
"A/B not run", and the user runs the committed probe by hand with the
command above on a machine that has Docker.

## GPU jobs by hand

A test thread runs a GPU job with `scripts/gpu-job.sh`. The same script repeats a
job by hand, in Git Bash on Windows, with Docker running. `docs/scripts.md`
describes its output. The commands below need the path of the deployed copy, which
a plain Git Bash window does not have:

```
HARNESS_DIR="${CLAUDE_CONFIG_DIR-$HOME/.claude}/my-harness-wrapper"
```

### Repeating a job

A job's name is used once, because `start` stops where `runs/<job>/out` exists.
On the computer that holds the records:

1. Copy `runs/<job>/job/` to a folder outside `runs/`.
2. Put a new name into `job.json` and `job.md` of the copy.
3. Write the copy's `SHA256SUMS` again, and print its hash:

   ```
   cd <copy>
   find . -type f ! -path ./SHA256SUMS -exec sha256sum {} + > SHA256SUMS
   sha256sum < SHA256SUMS
   ```

4. Start the job, with `<repo>` the experiment's repository:

   ```
   bash "$HARNESS_DIR/scripts/gpu-job.sh" start <repo> <copy> <hash>
   ```

   Where it stops because an image is not on the computer, add `--pull` to
   download it.

5. Once the container has ended, save the records:

   ```
   bash "$HARNESS_DIR/scripts/gpu-job.sh" save <repo> <new name>
   ```

   Exit 3 means that the job is still running. `docker logs gpu-job-<new name>`
   shows its output so far.

The same seed can give other random numbers on another model of card, so a hash
of the results can differ there.

### Reading a job's records

The records are in `runs/<job>/` of the repository's main checkout.

| Question | File |
| --- | --- |
| What ran | `job/`, the job folder with its code, and `images.json` |
| How it ended | `container.json`, under `State`. `ExitCode` 124 is the time limit. |
| What it printed | `container.log` |
| Its results | `out/` |
| Why the build failed | `build.log` |
| The packages, the card and its driver | `packages.txt` and `host.txt` |

The records are never pushed. `host.txt` holds the computer's name.
`git clean -x` in the main checkout deletes them.

### Removing a job that was given up

`save` removes the container and the image of an ended job. For a job that was
given up, run this inside the experiment's repository:

```
bash "$HARNESS_DIR/scripts/leftovers.sh" --task gpu-job-<job>
```

It removes the container even while the job runs. It leaves `runs/<job>/`, which
is removed by hand.

## Leftovers after a task

A session runs its scratch work in a Docker container, or in a temporary git
worktree where the check must run on the host. Its scratch files go in
`.harness-scratch/` at the worktree's root, which `.gitignore` lists.
Containers, images, volumes and networks carry the labels
`harness.task=<combined branch>` and `harness.session=<session id>`.
`scripts/leftovers.sh` removes them at the task's end, with the branches of
the parts merged into the combined branch, on `origin` and in the clone that
runs it. `docs/scripts.md` describes what it selects.

### What stays on the PC

| Item | Why it stays |
| --- | --- |
| The most recently created image of each declared cache | Every removal keeps it, so the next run hits Docker's build cache. |
| Branches no merged part headed | `--task` deletes only the head branches of pull requests merged into the task label, and never the default branch, a `release/*` branch, a head of a pull request into the default branch, or the base or head of an open pull request. |
| A part's branch whose tip moved after its merge, or that a worktree has checked out | Printed as `left ->`. |
| Branches, with no `gh` on `PATH`, no GitHub `origin` or a failed listing | `--task` skips branches and prints a `gh ->` or `branches -> skipped` line. A failed listing makes removal exit 1. |
| Branches, after `--session` | `--session` deletes no branch. |
| An item printed as `left ->` | Docker refused it, as for an image a container uses, or git refused a worktree holding uncommitted or untracked files. |
| `runs/<job>/` of a GPU job | The records of the job. No script removes them. |
| The container and the image of a GPU job without a `save` | They carry the label `harness.task=gpu-job-<job>` and no session label, so only `--task gpu-job-<job>` removes them. |
| The base images of GPU jobs | They carry no harness label, and later jobs use them. Docker lists an image pulled by tag and digest with the tag `<none>`. |
| Objects of another running task or session | They carry another label or marker. |
| Unlabelled containers, images, volumes, networks and worktrees | Removal needs the object's own label or marker. |

### Reading leftovers.jsonl

The `SessionEnd` hook appends one line per leftover of the ending session to
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/leftovers.jsonl`. The hook
only appends to the file.

```
{"time":"2026-12-04T10:00:00Z","session":"<id>","task":"release/249-docker-worktree-cleanup","kind":"container","name":"<name>"}
```

`task` names the task label the item carries, and is empty for an unlabelled
item. A line records a check, not a removal: the item may have been removed
since.

### Removing a task's leftovers by hand

From a checkout of the repository the task ran in, list what the removal
would remove:

```
bash "$HARNESS_DIR/scripts/leftovers.sh" --check --task <combined branch>
```

Then remove it:

```
bash "$HARNESS_DIR/scripts/leftovers.sh" --task <combined branch>
```

Exit 0 means nothing is left among the kinds it examined. A `docker ->` or
`docker info ->` line means Docker objects were not examined, and a `gh ->`
or `branches -> skipped` line means branches were not examined. Branch
deletion needs `gh` signed in and push access to `origin`. For each `left ->`
line, act on what was refused: stop the container using the image, commit or
delete the worktree's files, remove the worktree that has a `branch` line's
branch checked out, or, for a branch whose tip moved, inspect the commits
added after the merge and delete the branch by hand where they are not
needed. A refused deletion needs `gh` signed in and push access. Then run
the removal again. `--session <id>` in place of
`--task` acts on one session's items.

## Where a change belongs

| Change | Repository | File |
| --- | --- | --- |
| A rule governing every project | this one | `config/CLAUDE.md` |
| A setting or plugin for every session | this one | `config/settings.json`, `config/plugins.tsv` |
| A rule for one project only | that project | its own `CLAUDE.md` |
| A project's lint config, hooks or CI | that project | its own files |
