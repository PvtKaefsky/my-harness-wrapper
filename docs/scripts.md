# Scripts

This file carries what each script does, and the facts behind the shape of each
step. `docs/runbook.md` carries how to run them and how to read their output.

## scripts/bootstrap.sh

Delivers `config/` into the session config directory. Run as root by
`env/setup.sh`.

It never sets `-e`. Every step logs its own predicate and observation and keeps
going. Every command that changes state outside this script, or produces a
value the manifest carries, reaches `fails`, with one split recorded under
step 7. The
diagnostic reads do not: `id`, the two `command -v` calls, the `test` and
`readlink` predicates, and step 5's pre-write probe. Step 1's `cd` counts itself
and leaves `SRC` empty, which later steps surface again when their own `test -f`
fails. Step 2 has a fourth case, in its own section.

The logged `fails` is the true count. The exit status is that count clamped to
255, an exit status wrapping at 256.

| Step | What it does |
| --- | --- |
| 1 | Resolves the repository root from the script's own location. |
| 2 | Creates `/root/.claude`, and symlinks `/home/user/.claude` to it where that path is absent. |
| 3 | Copies `config/CLAUDE.md` to `/root/.claude/CLAUDE.md`. |
| 4 | Merges `config/settings.json` into `/root/.claude/settings.json`. |
| 5 | Sets `commit.gpgsign` and `tag.gpgsign` to `false` globally, and the global `core.hooksPath` to `git-hooks/` in the clone. |
| 6 | Installs each plugin named in `config/plugins.tsv` that is not installed yet, updates each one that is, then runs `scripts/plugin-dependencies.sh` for it. After the rows it runs `scripts/deslop-install.sh`. |
| 7 | Writes `/root/.claude/.my-harness-wrapper.manifest.json`. |

### Step 2, the config directory

The symlink is created only where `/home/user/.claude` is absent. An existing
directory there, a symlink pointing elsewhere, and a dangling symlink are each
left untouched: the step repairs nothing it did not create.

The invariant is asserted separately, after that conditional and whether or not
it ran. Both paths go through `readlink -f` and the two results are compared; a
mismatch prints `-> no` and counts into `fails`.

The two `readlink -f` defaults differ, `unresolved-link` against
`unresolved-config`, so two unresolvable paths never compare equal and pass.
`test -d` is what separates a dangling symlink from a live one: `readlink -f`
prints the target path for both.

### Step 4, the settings file

Step 4 has three branches. Both files present: the `MERGE` program, run with
`jq -s`, merges the source over the destination with `.[0] * .[1]`.
Destination absent: the source is copied whole. Source absent: `fails` is
incremented.

`MERGE` then sets `permissions.allow` and `permissions.deny` each to the
destination's list followed by every source entry that list lacks, as
`scripts/install-local.sh`'s step 5 does. A `permissions` that is neither
absent, `null` nor an object, or one of the two lists that is neither absent,
`null` nor an array, fails the merge, and the destination is left as it was.
`scripts/test-install-settings.sh` runs this program and compares its
`permissions` with the local installer's.

Step 4 must precede step 6, which rewrites the same file at user scope.

`jq`'s `*` operator recurses only where both sides are objects, and otherwise
takes the right-hand value whole. Arrays are replaced rather than combined, at
any depth. Outside `permissions.allow` and `permissions.deny`, whatever
`config/settings.json` holds at a path is what the merge leaves there, so the
merge cannot add to an array already present.

A destination key absent from the source survives. A nested object keeps the
keys the source omits. A sibling hook event survives. A delivered
`hooks.UserPromptSubmit` array leaves none of the entries already registered
there.

A delivered `hooks` array survives step 6's rewrite. That holds for a copied
destination. A merged file, a later CLI version and a differently shaped key
are not covered.

`mktemp` is counted, and an empty path counts as a failure too.

The temporary file is created beside the destination, not in `/tmp`, so the `mv`
is a same-filesystem rename and the destination is replaced whole or not at all.
A cross-filesystem `mv` writes into the destination path directly, and an
interruption partway leaves invalid JSON there rather than the unmerged file.

The temporary file is set to mode 644 before the rename, `mktemp` creating it
at mode 600 and a rename carrying the temporary file's permissions to the
destination. A failed `chmod` discards the temporary file instead of renaming
it, leaving the previous destination in place, so no path installs a file at
the wrong mode.

The `mv` that installs the merged file is counted. A `jq` that succeeds and an
`mv` that fails leave the destination unchanged and the merged file behind at
its `mktemp` path, and `fails` records the `mv`. The `rm -f` on the discard
branch is counted too, so a `jq` or `chmod` failure whose cleanup also fails
counts twice.

### Step 5, the signing keys

The two values are written globally, not per repository. The snapshot is reused,
and later sessions clone fresh repositories after this script has been skipped,
so only `/root/.gitconfig` reaches them.

Identity is not written here. A value written here does not survive the rewrite
of `/root/.gitconfig`, which `docs/environment.md` records under "Identity", and
`git var` reads a role's environment pair above any config file, so a
`user.name` or `user.email` written here cannot reach a role whose variable is
set.

Neither reason reaches a role the environment leaves unset, where the global
file would still hold what this step wrote. That role is what dropping the write
gives up, wherever nothing above that file supplies it. A repository-local
`user.*` and a `GIT_CONFIG_KEY_n` overlay both outrank that file.
`git config --get` never sees a role's environment pair, so it goes on
reporting whatever config resolves to, step 7's read included.

### Step 5, the hooks path

The step delivers `git-hooks/`, which "git-hooks/" below describes, as the
global `core.hooksPath`. It runs in this order:

1. Prints `test -x <clone>/git-hooks/commit-msg`.
2. Prints the prior global and system values, each with its read's exit status.
   A read exiting above 1 counts one failure.
3. Writes nothing where `git-hooks/commit-msg` is absent or not executable, or
   where either prior value holds a path other than the one it would write; it
   prints which, and counts one failure. A prior value equal to it is written again.
4. Otherwise runs `git config --global core.hooksPath <clone>/git-hooks` and
   counts a non-zero exit.

The value is written globally for the reason the signing keys are: later
sessions clone fresh repositories. A repository whose own config sets `core.hooksPath` overrides it.
Forwarding skips this value, which names `git-hooks/` itself. The manifest's `core_hooks_path` records the
value written, and is empty where the step wrote nothing.

### Step 6, the plugins

The CLI owns `extraKnownMarketplaces` and `enabledPlugins` at user scope.
Neither key is ever hand-written.

The installed ids are read once, before the rows, by `claude plugin list --json`.
The line `claude plugin list --json, before the plugins.tsv rows -> exit=N` gives
its exit status, and `jq .[].id of that output -> exit=N value=[...]` gives the
ids read from it. Where either exit is non-zero, the list's failure is not
counted into `fails`, and each row takes the add and install path below. Each row
prints `plugin_id <id> installed before this run -> yes`, `no`, or `unknown` where
the list was not read.

A row whose `plugin_id` is among those ids runs
`claude plugin marketplace update <marketplace>`, then
`claude plugin update <plugin_id>`, each counted into `fails` where its exit is
non-zero. The marketplace is the text after the first `@`. A row whose id has no
such text counts one failure and runs neither command.

After those two commands, whatever their exit status, the step runs
`bash "$SRC/scripts/plugin-refresh.sh" claude <plugin_id> "$CONFIG_DIR"`, which
reinstalls a plugin whose content differs from its marketplace's. A non-zero
exit counts one failure.

Any other row runs `claude plugin marketplace add <marketplace_source>`, then
`claude plugin install <plugin_id> --scope user --yes`, each counted into `fails`
where its exit is non-zero.

After each plugin's install or update, whatever its exit status, the step runs
`bash "$SRC/scripts/plugin-dependencies.sh" claude <plugin_id>` and counts a
non-zero exit as one failure.

After the rows, the step runs `bash "$SRC/scripts/deslop-install.sh"`, prints
`bash <dir>/scripts/deslop-install.sh -> exit=N`, and adds N to `fails`. N is
that script's own failure count, clamped to 255. It runs whether or not
`config/plugins.tsv` exists.

### Step 7, the manifest

`git_user_email` records what `git config --get user.email` answers inside the
clone. Step 5 does not write that key, so the value is whatever config resolves
to, and may be nothing at all. It need not be the email git writes, because
`git var` resolves a role whose email variable is set from that variable
instead. The field is kept for the record, not as evidence of what took effect.
`scripts/verify.sh` prints it without asserting it.

`core_hooks_path` is the value step 5 wrote, or empty.

The manifest is written the same way step 4 writes the settings file: to a
temporary file beside it, set to mode 644, then renamed. A failed write leaves
the previous manifest intact.

The `test -f` line that follows reports that a manifest is present, not that
this run wrote it. A run whose `jq`, `chmod` or `mv` failed leaves the previous
manifest in place, and the line reads `yes` for each. The exit lines above it
and the `fails` count separate the two.

`rev-parse` and the `date -u` that fills `installed_at` count any non-zero exit
into `fails`. `git config --get user.email` counts only exits above 1. Exit 1 is
git's key-not-found, which is a state this field admits, and a repository git
cannot read is already counted by the `rev-parse` above it.

## scripts/install-local.sh

Delivers `config/` into a local Claude config directory from a deployed copy of
`main`. Run by the user from any checkout, in Git Bash on Windows and bash
elsewhere. It carries bootstrap's steps with the same semantics, minus
the `/home/user/.claude` symlink.

It never sets `-e`. Every step prints its predicate and observed value. Its
output goes to the terminal and to `.my-harness-wrapper.install.log` in the
config directory, which each run creates under `umask 077`, runs `chmod 600`
on, then rewrites, the log carrying prior hook commands. `docs/runbook.md`
carries the mode observed per platform. Every command that changes state, or
produces a value the manifest carries, counts into `fails`. A failed write of
the log counts too. The exit status is `fails`, clamped to 255.

The run's last block is one brace group, so bash has parsed the whole file
before step 3 can rewrite it in a deployed copy the script runs from.

| Step | What it does |
| --- | --- |
| 1 | Resolves the invoking checkout from the script's own location, with `CDPATH` cleared, takes the `cksum` of its own file, and resolves the config directory as `${CLAUDE_CONFIG_DIR-$HOME/.claude}`, converted with `cygpath -u` where `cygpath` exists. A path that is not absolute stops the run with exit 1 and no log. |
| 2 | Creates the config directory, then checks `jq` and `git`. A failing tool ends the run before step 3. |
| 3 | Clones or refreshes the deployed copy, `my-harness-wrapper` in the config directory, then re-checks out its tracked files where their bytes differ from their blobs. A failure ends the run. Where the deployed copy's installer is another version, that one runs steps 4 to 8, as "The hand-over" states. |
| 4 | Copies `config/CLAUDE.md` from the deployed copy to `CLAUDE.md` there, first printing `test -f` or `cmp -s` for the file it replaces, and keeping a differing one as `CLAUDE.md.pre-harness` where no such copy exists. |
| 5 | Merges the deployed copy's `config/settings.json` into `settings.json` there, removing a live `"1"` of `env.DISABLE_TELEMETRY` and `env.DO_NOT_TRACK`, then sets `env.HARNESS_DIR` to the deployed copy, and `env.GIT_CONFIG_COUNT`, `env.GIT_CONFIG_KEY_0` and `env.GIT_CONFIG_VALUE_0` to deliver `core.hooksPath` naming the deployed copy's `git-hooks/`. A non-empty `settings.json` is first kept as `settings.json.pre-harness` where no such copy exists. |
| 6 | Sets `commit.gpgsign` and `tag.gpgsign` to `false` globally, printing each prior value and its read's exit status, then unsets a global `core.hooksPath` naming the deployed copy's `git-hooks/`. |
| 7 | Installs each plugin named in the deployed copy's `config/plugins.tsv` that is not installed yet, updates each one that is, reinstalls a shipped plugin whose files differ from the deployed copy, and runs `scripts/plugin-refresh.sh` for any other installed one. It runs the deployed copy's `scripts/plugin-dependencies.sh` for each, then prints how many rows carried a `plugin_id`. After the rows it runs the deployed copy's `scripts/deslop-install.sh`. |
| 8 | Writes `.my-harness-wrapper.manifest.json` there. |

### Step 2, the prerequisites

| Tool | Present where |
| --- | --- |
| `jq` | `command -v jq` resolves it, and `jq -n 1` prints `1`, a trailing carriage return removed |
| `git` | `command -v git` resolves it, and `git --version` exits 0 |

Each check prints its predicate and value lines, then
`prerequisites failing ->` names the tools that failed, or `none`. Each failing
tool counts one failure. Where any fails, the step prints
`delivery -> stopped, not written:` with the deployed copy, `CLAUDE.md`,
`settings.json`, the global git config, the plugins and the manifest, and the
run ends. By then the run has written only the config directory, where it was
absent, and the install log.

`jq.exe` 1.8.2 prints `1` followed by CRLF, so the carriage return is removed
before the comparison. The `jq` check reads stdout only; its exit status is
printed and not compared.

### Step 3, the deployed copy

The branch is `main`. The clone URL is `HARNESS_REPO_URL` where
it is set and non-empty, and the default URL `env/setup.sh` carries otherwise.
The `HARNESS_REPO_URL ->` line names which, as the init script's does. A URL
beginning with `-` is refused. The step unsets `GIT_DIR`, `GIT_WORK_TREE`,
`GIT_INDEX_FILE`, `GIT_OBJECT_DIRECTORY`, `GIT_COMMON_DIR` and
`GIT_ALTERNATE_OBJECT_DIRECTORIES` first, so `git -C` acts on the deployed copy,
and prints which of them were set.

| State of the deployed copy | What runs |
| --- | --- |
| Absent | `git clone -q -c harness.installer=install-local --depth 1 --branch main`, which writes the marker into the clone's local config in the same step |
| A directory, not a symlink, holding a `.git` directory, at the top level of its work tree, with `harness.installer` set to `install-local` in its local config | `remote set-url origin`, `fetch -q --depth 1` of the branch into `refs/remotes/origin/main`, `checkout -f -B main` at that ref, and `clean -ffdx` |
| Anything else: a symlink, a linked worktree, a plain directory, a directory inside another work tree, or a clone the installer did not make | Nothing; counted as a failure |

The installer owns the copy it marked: a refresh discards every change and
untracked file in it. The refresh prints `HEAD` before it runs.

After either path the step prints the copy's `HEAD`, its remote ref, its branch,
whether its local `remote.origin.url` equals the clone URL, its
`status --porcelain` entry count, the
count of index entries marked skip-worktree or assume-unchanged, whether
`config/CLAUDE.md`, `config/settings.json`, `config/plugins.tsv`,
`config/deslop-please.pins` and `env/setup.sh` are tracked, and `log -1`. A
failed read prints the first line of git's error. The copy is ready where `HEAD`
equals the remote ref, the branch is `main`, `remote.origin.url` equals the
clone URL, the status has no entries, no index entry is marked, and the five
files are tracked. The stored
value is compared, not the `url.<base>.insteadOf` rewrite `remote get-url`
prints, so a rewrite in the user's git config does not fail the check. A clone
URL given as a relative path is stored absolute and fails it.

Git for Windows stores a clone source given as `/d/...` as `D:/...`, and one
under `/tmp` as the `%TEMP%` path, often in 8.3 short form. Where `cygpath`
exists, `url_canon` therefore compares a URL beginning with `/`, `X:/` or `X:\`
in the canonical form `scripts/verify.sh`'s `canon_path` uses: `cygpath -u`,
`readlink -f`, `cygpath -m -l`, ASCII letters lowercased. Every other URL, and
every URL where `cygpath` is absent, is compared exactly. The limits of
`canon_path` under "Comparing paths" apply. A side whose last conversion fails
is compared unconverted, and so reads `no`. The line prints `yes` or `no` only,
never either URL. The check confirms the form git stored the clone URL in. It
does not authenticate the origin: a refresh sets the URL before it fetches.

Where a command fails, or the copy is not ready, the step
counts one failure, prints `delivery -> stopped`, and the run ends before steps
4 to 8. `CLAUDE.md`, `settings.json` and the manifest stay as they were. The
deployed copy does not: a refresh that failed after its `fetch` may have moved
it, and the hooks of the previous install run its scripts from then on.

#### The hand-over

Once step 3 has passed, the installer compares the `cksum` of step 1 with that
of the deployed copy's `scripts/install-local.sh`. The sum of step 1 stands for
the code that runs, also where step 3 has replaced the file it was started from.

| State | What happens |
| --- | --- |
| Equal | Steps 4 to 8 run, and no line names the comparison. A `cksum` that fails in step 1 never counts as equal. |
| Different, `HARNESS_INSTALL_FROM` not set | The installer prints the difference and `hand-over -> bash "<copy>/scripts/install-local.sh"`, then replaces itself with that installer through `exec`. It passes the environment on and adds `HARNESS_INSTALL_FROM`, the path of its own checkout. The exit status is the started installer's. |
| Different, `HARNESS_INSTALL_FROM` set | The installer prints the difference and `hand-over -> not run`, counts one failure, and the run ends before step 4. A started installer reaches this state where `main` moved between the two fetches. |

The started installer prints `HARNESS_INSTALL_FROM -> <path>` and rewrites the
log, so the log holds the lines of the second run only. The manifest's
`git_user_email` is then the one git reads in the deployed copy. A change to
the installer's later steps runs only once it is committed on `main` of the
repository the deployed copy comes from, which `HARNESS_REPO_URL` can name. A
checkout from before `BOOTSTRAP_VERSION` `0.1.89` has no hand-over.

#### A refresh under running sessions

During a refresh, `checkout -f` and `clean` rewrite the deployed copy in place.
A hook firing in a running session in that window can find a script absent, and
its command then exits 0 without running it.

The clone URL is stored in the copy's `.git/config`, and git's own messages,
which reach the log, can carry it. A URL carrying a token keeps it there; a
credential helper keeps it out.

Steps 4 to 8 read only the deployed copy, apart from step 8's `user.email`,
which is read in the checkout the `SRC ->` line names: the invoking one, or,
after a hand-over, the deployed copy.

### Step 3, the line endings

After the clone or refresh, the step lists the tracked files with
`git ls-files -s`, keeps the entries of mode `100644` and `100755`, and hashes
their working-tree bytes with one `git hash-object --no-filters --stdin-paths`
process. Symlinks and submodule entries are not compared. The line
`tracked files in <copy> whose bytes differ from their blob, before the renormalize -> exit=0 count=N of M regular files, the first up to 5 [<paths>]`
gives the count of files whose bytes differ from their blobs.

Where that count is above zero, the step runs `git rm -q -r --cached -- .`,
which removes the index entries and leaves the files, then
`git reset -q --hard HEAD`, which writes the tracked files from `HEAD`. Each
command has a line with its exit status. The step then measures again, and the
line `... after the renormalize -> ...` must read `count=0`. Where the first
count is zero, both commands are skipped, and one line says so.

A measurement reads `count=unread` where `git ls-files -s` exits non-zero, where
`git hash-object` exits non-zero, and where it returns a count of hashes other
than the file count. A tracked file missing from the copy makes `hash-object`
exit 128. Each such failure, a non-zero exit from either command, and a count
above zero after the renormalize counts one failure and ends the run as the
other step 3 failures do.

### Step 5, the settings file

The merge is `jq -s '.[0] * .[1] * {env: {HARNESS_DIR: $h}}'`, the live file
first. A key the live file holds and the delivered file does not is kept; a key
both hold takes the delivered value, recursing into objects as bootstrap's step
4 does. An array is replaced whole, so a live `hooks.<event>` array for an event
the delivered file names is replaced by the delivered one. Before the merge the
step prints the delivered top-level keys whose live value differs, and the live
value of each `hooks.<event>` the delivered file
names, or `"absent"`. Where the live file is absent or empty, the delivered file is
merged over an empty object.

The same program then sets `permissions.allow` and `permissions.deny` each to
the live list followed by every delivered entry that list lacks. Every live
entry keeps its place, and no delivered entry is added twice. A `permissions`
that is neither absent, `null` nor an object, in either file, fails the merge.
So does one of the two lists that is neither absent, `null` nor an array. A
failed merge leaves the live file as it was.
After the write the step prints one line for each of the two lists: `jq -c
.permissions.<list> <file> -> exit=N entries=<count> added=<array>`. `entries`
is the length of the written list. `added` holds the entries of the written
list that the live list lacked before the merge, `[]` where it lacked none.
The line prints no entry the live list already held. It reads `added=missing`
alone, with one failure, where the written file lacks a delivered entry.
`scripts/test-install-settings.sh` runs this program.

The same program removes `env.DISABLE_TELEMETRY` and `env.DO_NOT_TRACK`
where either holds the string `"1"`, and keeps any other value of either. A
value the user set to `"1"` is removed too, since it cannot be told from one
an earlier install delivered. Before the merge the step records which of the
two hold `"1"`, and after the write it prints
`jq -r .env.DISABLE_TELEMETRY, .env.DO_NOT_TRACK <file> -> removed=[...]`,
naming each of them the write removed, `removed=[]` where it removed none, and
`unreadable` where `jq` cannot read the written file.

The program reads every document in both files and fails unless it read
exactly two, so a live file holding more than one document fails the step
instead of displacing the delivered file.

The result goes to a temporary file beside the destination and is renamed over
it, as in bootstrap. The temporary file takes the destination's existing mode,
read with `stat -c %a` or, where that fails, `stat -f %Lp`, and 600 where no
destination exists or no mode is read; the `mode for` line prints it. A failed
`jq`, `chmod` or `mv` leaves the previous file in place.

On Windows, Git Bash converts a `/d/...` path argument to `D:/...` when it
starts the native `jq.exe`, so `env.HARNESS_DIR`, `config_dir` and
`local_checkout` are stored in that form. Git Bash reads either form as the same
path. `jq.exe` also writes CRLF line endings, which every JSON reader here
accepts.

`env.HARNESS_DIR` and the three `GIT_CONFIG_*` keys are the only keys the
installer writes that `config/settings.json` does not carry. The CLI sets each
`env` key in the environment of every hook and tool process, so the hook
commands resolve the scripts in the deployed copy. The lines after the merge
print the values read back.

### Step 5, the hooks path triple

Git reads `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>`
from its environment at command scope, which outranks every config file. The
installer writes `GIT_CONFIG_COUNT=1`, `GIT_CONFIG_KEY_0=core.hooksPath` and
`GIT_CONFIG_VALUE_0=<deployed copy>/git-hooks` into `env`, so `core.hooksPath`
names the harness hooks only in the processes Claude Code starts and those they
start. A git command started elsewhere, such as in a terminal the user opens,
reads no such value. Whether the desktop app's own terminal panel carries the
`env` keys is not established.

Before the merge, `hooks_triple` runs in this order, printing each line:

1. Converts `<deployed copy>/git-hooks` with `cygpath -m` where `cygpath`
   exists, so git for Windows reads a `C:/...` path.
2. Prints `test -x <deployed copy>/git-hooks/commit-msg`.
3. Collects every `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_<n>` and
   `GIT_CONFIG_VALUE_<n>` in the installer's own environment and in the live
   file's `env`. A variable the installer did not write is foreign: any
   `GIT_CONFIG_COUNT` other than `1`, any `GIT_CONFIG_KEY_0` other than
   `core.hooksPath`, any `GIT_CONFIG_VALUE_0` not naming the deployed copy's
   `git-hooks/` by `same_dir`, and any other index. A live file `jq` cannot
   read counts as foreign. The line `GIT_CONFIG_* the installer did not write ->`
   names each, or `none`.
4. Runs `git -C <deployed copy> config --get core.hooksPath` with the triple in
   its environment, and requires the printed value to equal the value to be
   written.

The triple is written where the conversion succeeded, `commit-msg` is
executable, nothing is foreign and git read the value; otherwise the step
prints `-> not written` with the cause, counts one failure, and merges
`env.HARNESS_DIR` alone. A foreign key in the live file is kept by the merge.
After the merge, the step reads the three keys back and counts one failure
where the triple was to be written and they do not read `1`, `core.hooksPath`
and the value.

`same_dir` counts two paths as one directory where the first is absolute,
beginning with `/`, `X:/` or `X:\`, and `test -ef` holds or their `url_canon`
forms are equal, so a deleted directory still compares by spelling. A relative
value never matches, git resolving it per repository.

A broken triple breaks every git command in a session: a scratch
`settings.json` carrying `GIT_CONFIG_COUNT=2` alone made the CLI's own
marketplace clone fail with `error: missing config key GIT_CONFIG_KEY_0`. The
foreign check exists so the installer never adds to a triple it did not write.

### Step 6, the global hooks path

An install before the triple wrote the global `core.hooksPath`. The step reads
`git config --global --get-all core.hooksPath` and prints it, then:

| Global values | What runs |
| --- | --- |
| None | Nothing |
| Every value naming the deployed copy's `git-hooks/` by `same_dir` | `git config --global --unset-all core.hooksPath` |
| One naming it and one naming another directory | Nothing; one failure |
| Only values naming another directory | Nothing |

A `before` read exiting above 1 runs nothing. The step then prints the values
read again, and counts one failure where a value still names the deployed copy
and none names another directory. A read exiting above 1 counts one failure.
The step does not depend on step 5: it unsets the old value where the triple was
not written. A global value naming another directory stays, and every git
command outside a session uses it; inside a session the triple outranks it, and
forwarding runs the hooks it names.

### Step 7, the plugins

The CLI is taken from the first of three sources that yields one: `command -v
claude`, `CLAUDE_CODE_EXECPATH` where it names a file, and the desktop app's
bundled `claude.exe`. Claude Code sets `CLAUDE_CODE_EXECPATH` in the processes it
starts. The desktop app keeps its bundled CLI under `$LOCALAPPDATA` and puts
none on `PATH`. Where no source yields one, each plugin's line names the two
commands to run instead and counts one failure.

The bundled CLI is the `claude.exe` with the highest `<version>` among
`$LOCALAPPDATA/Claude-Data/*/claude-code/<version>/<build>/claude.exe`. The app
data directory name is any name, such as `claude_<id>` or
`anthropicpbc.claude_<id>`. Candidates are ordered by `sort -V` on `<version>`
alone, and equal versions by full path. The line
`desktop app CLIs under <pattern> -> count=N` gives the candidate count, or
`not searched` with its reason. The `claude CLI ->` line names the CLI and its
source, and for the desktop app, its version.

Where a CLI is found, the step reads the installed ids once, before the rows,
with `claude plugin list --json`, as bootstrap's step 6 does. Where none is
found, the line `claude plugin list --json, before the plugins.tsv rows -> not run, no CLI`
is printed instead.

Each row whose `plugin_id` is among those ids runs `"$CLI" plugin marketplace
update <marketplace>`, then `"$CLI" plugin update <plugin_id>`, each counted
where its exit is non-zero. Any other row runs the `marketplace add` and
`install` pair as before. A row whose id has no text after its first `@` counts
one failure and runs neither update. A list read that fails is not counted into
`fails`, and each row then takes the add and install path.

An updated row whose plugin is not shipped, as defined below, then runs
`bash "$DEPLOY/scripts/plugin-refresh.sh" "$CLI" <plugin_id> "$CONFIG_DIR"`, as
bootstrap's step 6 does.

A shipped plugin is one whose name before the `@` is a directory `plugins/<name>`
in the deployed copy. The line `test -d <copy>/plugins/<name> -> yes, a shipped
plugin`, or `-> no, not a shipped plugin`, says which. For a shipped plugin the
step lists the plugins again, with `claude plugin list --json, after the update
or install of <id> -> exit=N`, and compares the files under the plugin's
`installPath` with the blobs at the deployed copy's `HEAD` under
`plugins/<name>/`. Files under a `.in_use` directory are not compared. Only
regular files are compared, by content: symlinks are skipped and file modes are
not read. A `HEAD` with no regular file under `plugins/<name>/` is a failed
measurement. The comparison prints a `jq installPath` line, then `git ls-tree`, `find` and
`git hash-object` lines, and ends with one of these results:

| Result | Line | Then |
| --- | --- | --- |
| Equal | `compare the files under the installPath of <id> against <copy> HEAD:plugins/<name> -> yes, N files` | Nothing. |
| A measurement failed | `... -> not measured, <detail>; no reinstall` | One failure. The plugin is left as installed. |
| Not equal | `... -> no, <detail>` | `"$CLI" plugin uninstall <id> --scope user`, then `"$CLI" plugin install <id> --scope user --yes`, each with its exit line counted where non-zero. The list is read again and the comparison runs again, printing `... after the reinstall -> yes, N files` or `... after the reinstall -> no, <detail>`. The second `no` counts one failure. |

The uninstall and install re-copy the files, and the plugin stays enabled.

For a shipped plugin the step then measures the marketplace clone of the plugin.
The clone directory is the `installLocation` of that marketplace in
`<config dir>/plugins/known_marketplaces.json`, read by the line
`jq .["<marketplace>"].installLocation <file> -> exit=N value=[...]`. The
directory must exist and be the top level of its own work tree, which the line
`git -C <dir> rev-parse --show-cdup -> exit=N value=[...]` shows as an empty
value. Its tracked files are then compared with their blobs as in the
line-endings step, and nothing is renormalized. Each failure to read or measure
the clone counts one failure.

After each plugin's install or update, whatever its exit status, the step runs
`bash "$DEPLOY/scripts/plugin-dependencies.sh" "$CLI" <plugin_id>` with the CLI
it found, and counts a non-zero exit as one failure. Where no CLI is found, the
dependency step is not run and counts one failure of its own.

After the rows, the step runs `bash "$DEPLOY/scripts/deslop-install.sh"`,
prints `bash <dir>/scripts/deslop-install.sh -> exit=N`, and adds N to `fails`,
as bootstrap's step 6 does. It runs whether or not a CLI was found or
`config/plugins.tsv` exists.

### Step 8, the manifest

The fields are bootstrap's, plus `local_checkout`, the deployed copy's path.
`core_hooks_path` is the value step 5 wrote into `env.GIT_CONFIG_VALUE_0` and
read back, or empty. `scripts/verify.sh` takes local delivery from a non-empty
`local_checkout`.
`bootstrap_version` is read from the `export BOOTSTRAP_VERSION=` line of
`env/setup.sh` in the deployed copy, with the shapes `scripts/verify.sh` rejects
counted as a failure and written empty. `config_dir` is the converted path from
step 1. `scripts/session-check.sh` takes the local branch on a non-empty
`local_checkout`.

## scripts/plugin-dependencies.sh

Installs a delivered plugin's npm dependencies where its install left any
unresolved. Run once per plugin, after that plugin's install or update, by
`scripts/bootstrap.sh` step 6 and `scripts/install-local.sh` step 7. Both run it
as `bash <harness>/scripts/plugin-dependencies.sh <CLI> <plugin_id>`, so the two
loops share one implementation.

| Argument | Value |
| --- | --- |
| 1 | The CLI to run: `claude` in bootstrap, the CLI `scripts/install-local.sh` step 7 found locally. |
| 2 | The `plugin_id` from `config/plugins.tsv`. |

| Step | What it does |
| --- | --- |
| 1 | Runs `<CLI> plugin list --json` and reads the distinct `installPath` values of the entries whose `id` is the plugin id. Exactly one passes. |
| 2 | Converts that path with `cygpath -u` where `cygpath` exists, since the Windows CLI reports it in the `C:\...` form. The result must be absolute and name a directory. |
| 3 | Reads the keys of `dependencies` in `package.json` there. An absent `package.json` declares none: the step prints `npm ci in <path> -> not run, no package.json` and exits 0. An absent `dependencies` key declares none too. Each name must match the npm name form, an optional `@scope/` and a name, neither beginning with `.`, which keeps each tested path inside `node_modules`. |
| 4 | Tests `node_modules/<name>/package.json` under that path for each name, one `test -f` line each, then prints the unresolved names or `none`. |
| 5 | Where every name resolves, prints `npm ci in <path> -> not run, every declared dependency resolves` and exits 0. |
| 6 | Otherwise prints `command -v npm`, runs `npm ci --omit=dev --ignore-scripts --no-audit --no-fund` in that path, prints its exit status, and repeats step 4. |

It exits 0 where every declared name resolves at the end, and 1 otherwise: an
empty argument, a failed plugin list, an `installPath` count other than one, a
path that is not absolute or not a directory, an unreadable `package.json`, a
name outside the npm form, an absent `npm`, a failed `npm ci`, or a name still
unresolved after it. Each case prints its predicate line before the exit. The
caller counts exit 1 as one failure and goes on to the next plugin.

`npm ci` installs the versions `package-lock.json` pins, and fails where that
file is absent or disagrees with `package.json`. `--omit=dev` leaves out
`devDependencies`. `--ignore-scripts` runs no lifecycle script of the plugin or
of any dependency. `npm ci` removes an existing `node_modules` before it
installs. The names read in step 3 only build test paths; npm reads the
lockfile.

The test is the presence of `node_modules/<name>/package.json`. It does not
separate a dependency npm installed from one put there by other means, and it
reads neither the installed version nor the dependency's own dependencies.

The step exists because the CLI installs `ecc@ecc` 2.2.3 without its npm
dependencies; `docs/environment.md` records the observations under "ECC's npm
dependencies". `docs/runbook.md` carries when the step can be removed.

## scripts/plugin-refresh.sh

```
bash scripts/plugin-refresh.sh <claude CLI> <plugin_id> <config directory>
```

Reinstalls an installed plugin whose content differs from its marketplace's.
`claude plugin update` leaves such a plugin as it is where the version is
unchanged. `scripts/bootstrap.sh` step 6 and `scripts/install-local.sh` step 7
run it after the update of an installed plugin and before
`scripts/plugin-dependencies.sh`.

| Step | What it does |
| --- | --- |
| 1 | Reads the plugin's record in `plugins/installed_plugins.json` of the config directory: the one at user scope, or the only one. |
| 2 | Reads the marketplace's clone from `plugins/known_marketplaces.json`, and the plugin's source from the clone's `.claude-plugin/marketplace.json`. The source must be a `./` path to a directory tracked at the clone's `HEAD`. |
| 3 | Where the clone holds the recorded commit, compares the source directory at that commit and at `HEAD`. Otherwise compares the source's tracked files with the files under the `installPath`. |
| 4 | Where they differ, reads the plugin's entries in `enabledPlugins` and `pluginConfigs` of `settings.json`, and asks `claude plugin configure <id> --json` which options are set. |
| 5 | Runs `claude plugin uninstall <id> --scope user --keep-data`, then `claude plugin install <id> --scope user --yes`, and compares the files again. |
| 6 | Writes the entries of step 4 back where they changed, also after a failed install and after `HUP`, `INT` or `TERM`. After a signal, the script then ends by that signal. |

The file comparison leaves out `node_modules`, `.in_use`, `__pycache__`,
`yarn.lock` and submodules. It does not compare a symlink's target.

| Result | Line | Exit |
| --- | --- | --- |
| The content is the same | `<id> against its marketplace -> not behind, <why>` | 0 |
| A record, the clone or the source cannot be used, or a comparison fails | `<id> against its marketplace -> not determined, <why>; no reinstall` | 0 |
| The content differs | `<id> against its marketplace -> behind, <why>`, then one of the rows below | |
| The plugin is not installed at user scope | `reinstall of <id> -> not run, installed at scope <scope> and not at user scope` | 0 |
| `settings.json` cannot be read | `reinstall of <id> -> not run, its enabled state and options could not be read from <file>` | 1 |
| The CLI reports a sensitive option as set | `reinstall of <id> -> not run, the uninstall would delete the stored values of these sensitive options: <names>`, then `to reinstall <id> by hand -> ...` with the commands | 0 |
| The uninstall fails | `claude plugin install <id> -> not run, the uninstall failed` | 1 |
| The install fails | `<id> -> absent, its install after the uninstall failed; a second run of the installer installs it, enabled` | 1 |
| The new files equal the marketplace's | `<id> after the reinstall -> equal to its marketplace, <why>` | 0 |
| They do not, or could not be compared | `<id> after the reinstall -> still differs from its marketplace or could not be compared, <why>; no second reinstall in this run` | 1 |

Where the CLI does not say whether a sensitive option of the plugin's manifest
is set, the line `sensitive options of <id> -> ...` names the option before the
uninstall, and the reinstall runs. The write back prints
`written back to <file> -> <keys>`. A write back that fails prints
`write back to <file> -> failed, ...` and exits 1. A `settings.json` that cannot
be read then prints
`enabled state and options of <id> after the reinstall -> <file> could not be read`
and exits 1. A signal prints `reinstall of <id> -> interrupted by <signal>; ...`.
No line prints an option's value.

| Limit | Effect |
| --- | --- |
| `KILL` between the uninstall and the install | The plugin stays absent, and its enabled state and options are lost. |
| A failed install of a disabled plugin | The next installer run installs it enabled. |
| Sensitive options of channels and MCP servers | Whether `claude plugin configure` lists them is not established. |
| macOS | The script has not been run there. |

## scripts/deslop-install.sh

Installs the `deslop-please` tool and its indexers at the versions
`config/deslop-please.pins` fixes. Run with no argument by
`scripts/bootstrap.sh` after its step 6 and by `scripts/install-local.sh` after
its step 7, from the harness tree it lives in. It installs no toolchain: it uses
the `cargo`, `npm` and `node` it finds on `PATH`. On native Windows, where
`uname -s` starts with `MINGW`, `MSYS` or `CYGWIN`, it installs nothing, since
the deslop pass runs there through `scripts/deslop-run.sh`.

It never sets `-e`. It resolves the pins path `../config/deslop-please.pins`
beside the script, changes to `/`, then reads the file, so cargo and npm read no project's
`.cargo/config.toml`, `rust-toolchain.toml` or `.npmrc`. The tool goes to
cargo's bin directory, and each indexer to npm's global prefix.

### The pins file

Each line is `<key>=<value>`. A trailing carriage return is dropped, and other
keys, `image` among them, are ignored.

| Key | Value | Pattern the value must match |
| --- | --- | --- |
| `url` | The tool's repository, `https://github.com/Bor4brn/deslop-please` | `^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$` |
| `rev` | The commit the tool is built from | `^[0-9a-f]{40}$` |
| `indexer` | One npm package at an exact version, one line per indexer: `@sourcegraph/scip-python@0.6.8` and `@sourcegraph/scip-typescript@0.5.2` | `^@[a-z0-9._-]+/[a-z0-9._-]+@[0-9]+\.[0-9]+\.[0-9]+$` |

The last `url` and `rev` lines win. The pins are valid where `url` and `rev`
match, at least one `indexer` line is present, and every `indexer` matches. An
absent file leaves every value empty, so it is invalid.

### What it runs

| Order | Command | Runs where |
| --- | --- | --- |
| 1 | `cargo install --git <url> --rev <sha> --locked deslop-please` | The pins are valid, the host is not native Windows, and `cargo` is on `PATH`. |
| 2 | `cargo install --list` | After command 1, whatever its exit. |
| 3 | `node --version` | The pins are valid, the host is not native Windows, and `node` is on `PATH`. |
| 4 | `npm ls -g --depth=0 <name>`, once per `indexer`, `<name>` being the package without its version | The pins are valid, the host is not native Windows, `npm` and `node` are on `PATH`, Node's major version is 18 or newer, and `deslop-please` is on `PATH`. |
| 5 | `npm install -g --ignore-scripts --no-audit --no-fund <pkg>` | After command 4, where no line of its output ends in ` <pkg>`, the pinned version. |
| 6 | `<bin> --version`, after command 4 or 5 | `<bin>`, the package name with its scope and version removed, is on `PATH`. |

Cargo and npm output is printed line by line, with a trailing carriage return
dropped and each control character shown as `?`. The list check passes where
the last line of `cargo install --list` beginning `deslop-please v` contains
`(<url>?rev=<sha>#`. The Node major version is the number between a leading `v`
and the first `.` of the first line `node --version` prints. A non-zero exit
or a value that is not a number counts as unreadable.

### Skips and failures

A skip prints the command with `-> skipped, <reason>` and counts no failure.

| Situation | Skipped | Reason printed |
| --- | --- | --- |
| Native Windows | Commands 1 to 6; one skip line for the build and one per indexer | `native Windows, the deslop pass runs in a container through scripts/deslop-run.sh` |
| No `cargo` on `PATH` | Commands 1 and 2 | `no cargo` |
| No `npm` on `PATH` | Commands 4 to 6, for every indexer | `no npm` |
| `npm` present, no `node` on `PATH` | Commands 4 to 6, for every indexer | `no node` |
| Node older than 18, or a version it cannot read | Commands 4 to 6, for every indexer | `Node older than 18 or unreadable` |
| `deslop-please` not on `PATH`, with none of the three reasons above | Commands 4 to 6, for every indexer | `deslop-please not on PATH` |
| `npm ls` lists the pinned version | Command 5, for that indexer | `<pkg> already installed` |

Each of these counts one failure:

- invalid pins, which ends the run before any command runs;
- a non-zero exit of command 1;
- command 1 exiting 0 while `cargo install --list` exits non-zero or does not name `<url>?rev=<sha>`;
- a non-zero exit of command 5, once per indexer.

A non-zero `<bin> --version` is logged and counts no failure. An indexer whose
binary is not on `PATH` after its install is logged with `command -v <bin> ->
none` and counts no failure. The last line is `deslop-install fails -> N`, the
true count. The exit status is that count clamped to 255.

### Log lines

| Line | Meaning |
| --- | --- |
| `test -f <pins> -> yes/no` | Whether the pins file is at the path the script reads. |
| `read <pins> -> url=[...] rev=[...] indexers=[...]` | The values read, indexers joined by spaces. |
| `pins match <url pattern>, <rev pattern> and <pkg pattern> -> yes/no` | Whether the pins are valid. `no` is followed by the fails line. |
| `uname -s -> <value>` | The host's system name, `unknown` where `uname` fails. On native Windows the skip lines and the fails line follow. |
| `command -v cargo -> <path>/none` | Where `cargo` resolves. |
| `cargo install --git <url> --rev <sha> --locked deslop-please -> exit=N` | The build's exit status. |
| `cargo install --git ... --locked deslop-please -> skipped, no cargo` | No build ran. |
| `cargo install --list -> exit=N line=[...]` | The list's exit status and its `deslop-please v` line, or an empty one. |
| `cargo install --list names <url>?rev=<sha> -> yes/no` | Whether that line names the pinned URL and commit. |
| `command -v npm -> <path>/none`, `command -v node -> <path>/none` | Where `npm` and `node` resolve. |
| `node --version -> exit=N value=[...]` | Node's version line, printed where `node` resolves. |
| `command -v deslop-please -> <path>/none` | Where the tool resolves. |
| `npm ls -g --depth=0 <name> -> exit=N, <pkg> installed -> yes/no` | Whether the pinned version is installed globally. |
| `npm install -g --ignore-scripts --no-audit --no-fund <pkg> -> exit=N` | One indexer install's exit status. |
| `npm install -g ... <pkg> -> skipped, <reason>` | One indexer not installed, with the reason from the table above. |
| `command -v <bin> -> <path>/none` | Where the indexer's binary resolves after its install or its `already installed` skip. |
| `<bin> --version -> exit=N value=[...]` | The binary's exit status and the first line it printed. |
| `deslop-install fails -> N` | The failure count. |

Every value between brackets, and every resolved path, has each control
character shown as `?`.

The npm pin fixes the indexer's own version. Its dependencies resolve within
their ranges at install time. `--ignore-scripts` runs no lifecycle script of
the indexer or of any dependency.

## scripts/deslop-run.sh

Runs the pinned `deslop-please` in a Linux container on a copy of a git work
tree's tracked files: the deslop pass's container path. Sessions run it from the
deployed harness copy.

```
bash scripts/deslop-run.sh <tree> [--env-from <commit>] [deslop-please arguments]
```

The tool's output reaches stdout unchanged, so `--json` stays parseable. The
runner's own lines go to stderr.

| Exit | Meaning |
| --- | --- |
| 0 | The tool found nothing. |
| 1 | The tool reported findings. |
| 2 | The tool failed, or the runner did. |

### Arguments

Every argument after `<tree>` reaches the tool unchanged, except these three.
Each takes its value as the next argument or after `=`.

| Argument | In the container |
| --- | --- |
| `--env-from <commit>` | Not passed to the tool. The commit's `.env.example` files are the source of the `.env` files the runner builds, as [the `.env` files](#the-env-files) states. |
| `--allow <path>` | The file is mounted read-only at `/deslop/allow`, and the tool gets `--allow /deslop/allow`. |
| `--update-allow <path>` | An empty directory the runner creates in its scratch directory is mounted writable at `/deslop/out`, and the tool gets `--update-allow /deslop/out/allow`. After the run, the written allowlist is copied to `<path>` where it is a regular file. |

### The image

The runner reads `url`, `rev`, `indexer` and `image` from
`config/deslop-please.pins`, with the patterns `scripts/deslop-install.sh`
applies, and `image` matching `name:tag` with an optional `@sha256:` digest.
The pinned `image` is `rust:1.99.0-slim-trixie` with its digest. At every run
it builds `config/deslop-please.Dockerfile` with `docker build -q -` from
stdin, with no build context, tagged `deslop-please:<rev>`, and keeps the image,
so a later build hits Docker's cache. The build carries no `harness.*` label,
since the image is a [declared cache](#declared-caches). The build arguments are `IMAGE`, `URL`,
`REV` and `INDEXERS`, the indexers joined by spaces.

| Dockerfile step | What it installs |
| --- | --- |
| `apt-get install` | `ca-certificates`, `nodejs`, `npm`, `python3`, `python3-pip` |
| `rustup component add` | `rust-analyzer`, `rust-src` |
| `cargo install --git <url> --rev <sha> --locked deslop-please` | The tool |
| `npm install -g --ignore-scripts --no-audit --no-fund <indexers>` | The indexers |

The image runs as the non-root user `deslop`, with `CARGO_HOME=/home/deslop/.cargo`
and `WORKDIR /work`. Apt packages and the indexers' npm dependencies are not
pinned.

### The run

No host path is mounted for the tree. On the host, `git ls-files -s -z` lists
the tree's tracked files, and `tar --no-recursion` streams their working-tree
content on the standard input of `docker run -i`, followed by a second archive
of the `.env` files the runner builds. The stream never holds `.git`, an
untracked file, a submodule, a tracked file absent from the working tree, or a
file below a directory that is a symbolic link in the working tree. `tar` sends a
tracked symbolic link as a link and never reads its target. The directory check
runs before `tar` reads the files, so a directory another process replaces with a
symbolic link in between is followed. The host needs git and GNU tar 1.29 or
later. The runner writes
nothing in the tree; the built `.env` files live in its scratch directory.

Inside the container, `tar -xi` unpacks the stream to `/tmp/src`, which is then
copied to `/work` with `tar`, and the tool runs there. The copy leaves out every
`.git`, every directory or symbolic link whose name starts with a dot except
`.cargo`, every directory or symbolic link named `node_modules`, every directory
below the tree root that holds a `pyvenv.cfg` file or symbolic link, and every
directory named `target` holding a `CACHEDIR.TAG` file. The tree
root is never left out. Every other received file is copied, hidden files such
as `.env` and `.env.example` included. A `.env` built beside an example in a
directory the copy leaves out is left out with it. A path holding a control character is never written
to the list of paths left out, so a directory whose path holds one is copied even
where a rule names it, apart from `.git` and `node_modules`, which
`tar --exclude=.git --exclude=node_modules` leaves out at every depth. A hidden
or `pyvenv.cfg` directory under such a path is copied. At the pinned commit,
`skipped_directory` in the tool's `src/languages/detect.rs` keeps project
detection out of both, so neither becomes a project root whose
`node_modules/.bin` indexer the tool runs.

`docker run` gets `--rm`, `--name deslop-run-<pid>-<random>`,
`--pids-limit 4096`, `--cap-drop ALL`, `--security-opt no-new-privileges` and
the `harness.task` and `harness.session` labels `scripts/docker-lib.sh` sets. It
gets no `--privileged`, no Docker socket, no host network and no `-e` or
`--env`, and keeps Docker's default bridge network. It sets no memory limit.
`docker build` and `docker run` run through `dkenv`, so no host variable
reaches the container. On exit the runner removes its container and its scratch directory
and keeps the image.

### The .env files

`--env-from <commit>` resolves with `git rev-parse --verify "<commit>^{commit}"`
in the tree's repository; a value starting with `-` is refused. Each
`.env.example` the runner sends gets one outcome.

| Case | Outcome |
| --- | --- |
| The runner also sends a tracked sibling `.env` | That `.env` is sent as tracked, and nothing replaces it. |
| `--env-from` is given and `git ls-tree <commit> -- <example>` shows a mode `100644` or `100755` | The blob is written as the sibling `.env` in the scratch directory and sent. |
| `--env-from` is given and the commit holds no regular file at that path | No `.env` is sent beside it. |
| No `--env-from` | No `.env` is sent beside it. |

Paths are relative to the tree. A tracked `.env` deleted from the working tree is
not sent, so its example falls through to the `--env-from` rows.

### The configuration block

Before the container runs, the runner prints one block on stderr. The lines for
the examples come in `git ls-files` order, each tracked `.env` the runner sends
after them in the same order. Paths are printed in bash's `printf %q` form, and
`<commit>` is the full hash `--env-from` resolved to.

| Line | When |
| --- | --- |
| `deslop-run config -> begin` | First. |
| `env built <path> from <commit>` | A `.env` built at `<path>`; one line `\| <line>` follows for each line of the example at that commit, its bytes unchanged. |
| `env not built <path> -> <commit> holds no regular file at that path` | An example at `<path>` the commit lacks. |
| `env not built <path> -> no --env-from` | An example at `<path>`, without `--env-from`. |
| `env tracked <path>` | A tracked `.env` the runner sends; its content is never printed. |
| `deslop-run config -> end` | Last. |

Where the runner sends no `.env.example` and no tracked `.env`, the block is the
one line `deslop-run config -> no .env.example and no tracked .env`.

```
deslop-run config -> begin
env built .env from 1f0c3e5a9b2d4c6e8f0a1b3c5d7e9f1a2b4c6d8e
| A=1
| B=two
env not built new/.env.example -> 1f0c3e5a9b2d4c6e8f0a1b3c5d7e9f1a2b4c6d8e holds no regular file at that path
env tracked cfg/.env
deslop-run config -> end
```

### Failure lines

Each runner failure prints one line on stderr ending `, deslop pass not run`,
and exits 2.

| Line | Cause |
| --- | --- |
| `usage: deslop-run.sh <tree> [deslop-please arguments]` | No argument. |
| `tree <path> -> not a directory`, `tree <path> -> not readable`, `tree <path> -> not a git work tree` | The tree. |
| `command -v git -> none`, `git ls-files -> failed`, `git cat-file blob <oid> -> failed` | Git on the host. |
| `--env-from <value> -> not a commit`, `--env-from -> no commit` | The `--env-from` argument. |
| `tar of the tracked files -> exit=N` | The host side of the stream failed. |
| `test -f <pins> -> no`, `pins in <pins> -> malformed` | The pins file is absent or fails a pattern. |
| `command -v docker -> none`, `docker info -> exit=N` | No Docker CLI, or no reachable daemon. |
| `mktemp -d -> exit=N`, `mkdir output directory -> failed` | The scratch directory. |
| `--allow <path> -> not a file`, `<flag> -> no path` | An allowlist argument. |
| `docker build config/deslop-please.Dockerfile -> failed` | The build, after the build log's last 20 lines. |
| `docker run deslop-please:<rev> -> exit=N` | The run exited other than 0, 1 or 2. |
| `written allowlist -> not a regular file`, `cp allowlist to <path> -> failed` | The `--update-allow` copy-back. |

A failed unpack or copy inside the container prints `copy of the tree -> failed`
and exits 2.

## scripts/docker-lib.sh

Sourced by `scripts/ab-probe.sh`, `scripts/deslop-run.sh`, `scripts/leftovers.sh`
and `scripts/gpu-job.sh`.

| Function | What it does |
| --- | --- |
| `dk` | Runs `docker` with `MSYS_NO_PATHCONV=1`. |
| `hostpath` | Prints a path as `cygpath -m` gives it where `cygpath` exists, and unchanged otherwise. |
| `dkenv` | Runs a command under `env -i` with `MSYS_NO_PATHCONV=1` and, where set, `PATH`, `HOME`, `DOCKER_HOST`, `DOCKER_CONTEXT`, `DOCKER_CONFIG`, `DOCKER_CERT_PATH`, `DOCKER_TLS_VERIFY`, `SYSTEMROOT`, `USERPROFILE`, `APPDATA`, `LOCALAPPDATA`, `PROGRAMFILES`, `ProgramData`, `TEMP` and `TMP`. |

It also sets the array `HARNESS_LABELS`, which `scripts/ab-probe.sh` and
`scripts/deslop-run.sh` pass to Docker. `scripts/gpu-job.sh` sets its own label.

| Variable | Label it adds |
| --- | --- |
| `HARNESS_TASK` | `--label harness.task=<value>` |
| `CLAUDE_CODE_SESSION_ID` | `--label harness.session=<value>` |

A variable that is unset or empty adds no label of its kind.

## scripts/gpu-job.sh

Runs a GPU job that an analysis thread wrote, in a Docker container on the
user's computer, and saves its records. A test thread runs it from the deployed
harness copy. It needs `git`, `jq`, `sha256sum`, Docker and a card that
`--gpus all` reaches.

```
bash scripts/gpu-job.sh start <repo> <job folder> <sha256 of its SHA256SUMS> [--pull]
bash scripts/gpu-job.sh save <repo> <job>
```

| Form | What it does |
| --- | --- |
| `start` | Checks the job folder, builds the job's image and starts its container detached. `--pull` lets it download an image that is not on the computer. |
| `save` | Saves the records of an ended container, prints its state and all hashes, then removes the container and the job's image. |

| Last line | Exit | Meaning |
| --- | --- | --- |
| `gpu-job -> started <job>, container gpu-job-<job>, limit <n> min, records in <path>` | 0 | The container started. |
| `gpu-job -> saved in <path>` | 0 | The records are saved, whatever the job's own exit code. |
| `gpu-job -> stopped` | 2 | The line above names the cause. |
| `gpu-job -> <job> is still running` | 3 | `save` changed nothing. |

`docs/requirements.md`, "GPU job script", holds the fields of `job.json`, the
records, the steps of `start`, what it refuses in a `Dockerfile`, and the
container's options.

| Item | Fact |
| --- | --- |
| Records | `runs/<job>/` in the main checkout of `<repo>`, whichever worktree `<repo>` is. `host.txt` there holds the computer's name. |
| `/runs/` in `info/exclude` | `start` adds the line where Git does not ignore `runs/<job>/`. |
| Container and job image | Both are named `gpu-job-<job>` and carry the label `harness.task=gpu-job-<job>`. They carry no session label, so `leftovers.sh --session` leaves them. |
| Network | The build has it. The container has none. |
| Exit code of the job | 124 where the time limit ended it, and 137 where it ignored the end signal for 30 seconds. |
| `chmod 777 <path> -> failed, the start goes on` | `start` could not open `out/` to every user, and continues. |
| `docker rm -> failed` in `save` | The records are saved. `leftovers.sh --task gpu-job-<job>` removes the container and the image. |

`start` checks that the main checkout holds the `commit` of `job.json`. It does
not check that `origin` has it.

## scripts/test-gpu-job.sh

Runs the `scripts/gpu-job.sh` of its own tree on a throwaway repository in a
`mktemp -d` directory removed on exit, with a stand-in for `docker` on `PATH`.
It needs `git`, `jq` and `sha256sum`, and neither Docker nor a card. It prints
one line per case, ends with `fail -> N`, and exits 0 only where `N` is 0. It
exits 1 with `fail -> not run` where the script or a tool is absent. Where
`ln -s` makes no symbolic link, the two cases that need one do not run, and the
first prints `not run`. It is run by
hand and by the A/B probe. `docs/requirements.md`, "GPU job script", names the
case behind each requirement.

## scripts/leftovers.sh

Lists or removes the Docker objects and git worktrees a task or a session
left behind, and, for a task, the branches of the parts merged into it.
Sessions run it from the deployed harness copy, from inside the repository
whose worktrees it checks.

```
bash scripts/leftovers.sh [--check | --mark <worktree>] [--task <label>] [--session <id>]
```

At least one of `--task` and `--session` is required. A value holding `|`, a
newline or a carriage return is a usage error.

| Argument | Effect |
| --- | --- |
| none of the modes | Removes what the given `--task` or `--session` owns. |
| `--check` | Removes and deletes nothing and prints a `leftover ->` line for each item the same removal would remove. |
| `--mark <worktree>` | Writes the marker file into the git administrative directory of `<worktree>`, holding `task=<label>` and `session=<id>`. |
| `--task <label>` | Selects objects carrying `harness.task=<label>`, worktrees marked with that task, and the branches of pull requests merged into the branch `<label>`. |
| `--session <id>` | Selects objects carrying `harness.session=<id>` and worktrees marked with that session. It selects no branch and makes no `gh` call. |

### Files

| File | Path | Written by |
| --- | --- | --- |
| Marker file | `harness-leftovers` in the directory `git rev-parse --absolute-git-dir` names for the worktree | `--mark` |

The marker lives outside the worktree's working tree, so `git status` does
not show it.

### What a removal selects

| Kind | `--task <label>` | `--session <id>` |
| --- | --- | --- |
| Container, image, volume, network | Carries `harness.task=<label>` | Carries `harness.session=<id>` |
| Worktree | Its marker names the task | Its marker names the session |
| Branch, remote branch | Heads a pull request merged into the branch `<label>`, under [Branches](#branches) | Never |

Every removal keeps the most recently created image of each
[declared cache](#declared-caches), whatever its labels. An image carrying
neither label is neither listed nor removed.

| Kind | Command |
| --- | --- |
| Container | `docker rm -f` |
| Image | `docker image rm -f` |
| Volume, network | `docker volume rm`, `docker network rm` |
| Worktree | `git worktree remove`, without `--force`, then `git worktree prune` |
| Branch | `git update-ref -d refs/heads/<name> <merged head>` |
| Remote branch | `git push --force-with-lease=refs/heads/<name>:<merged head> origin :refs/heads/<name>` |

Git refuses to remove a worktree holding uncommitted or untracked files.

A removal acts in this order: containers, images, volumes and networks, then
worktrees and `git worktree prune`, then local branches, then remote branches.

### Branches

`--task <label>` reads these listings:

| Listing | Source |
| --- | --- |
| The default branch | `gh api repos/<owner>/<repo>` |
| Closed pull requests whose base is `<label>`, with head branch, head commit, head repository and merge time | `gh api repos/<owner>/<repo>/pulls?state=closed&base=<label>` |
| Head branches of every pull request into the default branch, open, merged or closed | `gh api repos/<owner>/<repo>/pulls?state=all&base=<default branch>` |
| Base and head branches of every open pull request | `gh api repos/<owner>/<repo>/pulls?state=open` |
| Branches on `origin` and their tips | `git ls-remote --heads origin` |
| Local branches and their tips | `git for-each-ref refs/heads` |
| Local branches a worktree has checked out | `git worktree list --porcelain` |

A candidate is the head branch of a closed pull request into `<label>` that
merged and whose head repository is this repository. Where no pull request
merged into `<label>`, as for a change that does not split, the run selects
no branch.

These are never selected:

| Branch | Reason |
| --- | --- |
| The default branch | Never deleted. |
| Any `release/*` branch | A combined branch. |
| The head of any pull request into the default branch, open, merged or closed | Covers every combined and standalone branch, whatever its name. |
| The base of an open pull request | Deleting it closes that pull request. |
| The head of an open pull request, whatever its base | Deleting it closes that pull request. |
| The head of a pull request from a fork | Its branch is not on `origin`. |
| The head of a closed pull request that did not merge | It has no merged head commit. |

A selected branch is deleted only where its tip is the head commit its pull
request merged. A remote branch whose tip moved, a local branch whose tip
moved, and a local branch a worktree has checked out are printed as
`left ->`, and make the run exit 1, in `--check` as well. A worktree the same
removal removes does not hold its branch.

`origin` counts as a GitHub remote where its URL is
`https://github.com/<owner>/<repo>`, `git@github.com:<owner>/<repo>` or
`ssh://git@github.com/<owner>/<repo>`, with or without `.git` and a trailing
`/`. The `https://` form may carry userinfo before `github.com`.

Deleting branches needs `gh` on `PATH`, signed in, and `git push` access to
`origin` for remote branches. A deletion git or the forge refuses is printed
as `left ->`, and the script tries no other route.

### Output and exit status

| Line | Meaning |
| --- | --- |
| `leftover -> <kind> task=<t> session=<s> name=<name>` | `--check`: an item the removal would remove. |
| `removed -> <kind> task=<t> session=<s> name=<name>` | The item was removed. |
| `left -> <kind> task=<t> session=<s> name=<name>` | Docker, git or the forge refused the removal, or a branch's tip moved or a worktree has it checked out. |
| `marked -> <worktree>` | `--mark` wrote the marker. |
| `docker -> none on PATH, skipped containers, images, volumes and networks` | No `docker` on `PATH`. |
| `docker info -> failed, skipped containers, images, volumes and networks` | No reachable daemon. |
| `<kind>s -> skipped, the listing failed`, `images -> skipped, a listing or <file> failed` | A listing failed. |
| `worktrees -> skipped, not in a git repository` | The working directory is outside git. |
| `branches -> skipped, not in a git repository` | `--task`, and the working directory is outside git. |
| `gh -> none on PATH, skipped branches` | `--task`, and no `gh` on `PATH`. |
| `branches -> skipped, origin is not a GitHub remote` | `--task`, and `origin` is missing or not on GitHub. |
| `branches -> skipped, a listing failed` | `--task`, and a branch or pull request listing failed. |

`<kind>` is `container`, `image`, `volume`, `network`, `worktree`, `branch`
for a local branch, or `remote-branch` for a branch on `origin`. Labels are
read from each object. `<t>` and `<s>` are empty where it has none. A branch
line carries `task=<label>` and an empty `session=`.

| Exit | Meaning |
| --- | --- |
| 0 | `--check` listed nothing, or a removal left nothing among the kinds it examined; `--mark` succeeded. |
| 1 | `--check` listed an item, a removal printed a `left ->` line, or a listing failed during a removal. |
| 2 | A usage error; `--mark` on a path that is not a git worktree; or `--mark` could not write its file. |

A `docker ->`, `docker info ->`, `gh ->` or `skipped` line names kinds the
run did not examine. The exit status does not reflect them, except a failed
listing during a removal.

With no Docker, the script still checks or removes marked worktrees.

## scripts/leftovers-hook.sh

The `SessionEnd` hook. `config/settings.json` registers it with a `timeout`
of 30 seconds, running `${HARNESS_DIR:-/opt/my-harness-wrapper}/scripts/leftovers-hook.sh`
where that file exists.

| Step | What it does |
| --- | --- |
| 1 | Reads the hook's JSON input on stdin and takes `session_id` and `cwd`. Without `session_id` it exits. |
| 2 | Changes to `cwd` where it is a directory. |
| 3 | Runs `scripts/leftovers.sh --check --session <session_id>` from its own directory. |
| 4 | Appends one JSON line per `leftover ->` line to `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/leftovers.jsonl`, creating the folder. |

| Field | Value |
| --- | --- |
| `time` | The UTC time of the check, `YYYY-MM-DDTHH:MM:SSZ`. |
| `session` | The session id. |
| `task` | The item's `harness.task` label or marker value, empty where it has none. |
| `kind` | `container`, `image`, `volume`, `network` or `worktree`. |
| `name` | The container, image, volume or network name, or the worktree's path. |

The hook removes nothing. It writes nothing where nothing is left, and
writes no Docker line where `docker` is not on `PATH`. It exits 0 in every
case.

## Declared caches

`config/declared-caches.txt` lists one image repository name per line.
`scripts/leftovers.sh` keeps the most recently created image of each, by
`docker image ls` creation time, at every removal.

| Cache | Kept by | Image |
| --- | --- | --- |
| `deslop-please` | `scripts/deslop-run.sh` | `deslop-please:<rev>`, built with no `harness.*` label |

`scripts/test-leftovers.sh` checks that this table lists every name in the
file, one `check` line per name.

## git-hooks/

The directory `core.hooksPath` names. It holds one file per hook name git looks
up in that directory, and `lib/`.

| Delivery | How `core.hooksPath` names it | Where the hooks run |
| --- | --- | --- |
| Cloud | The global config, written by `scripts/bootstrap.sh` | Every git command in the container |
| Local | The `GIT_CONFIG_*` triple in `settings.json`'s `env`, written by `scripts/install-local.sh` | Git commands Claude Code sessions start, and the processes they start |

| Hook names | Count |
| --- | --- |
| `applypatch-msg`, `pre-applypatch`, `post-applypatch`, `pre-commit`, `pre-merge-commit`, `prepare-commit-msg`, `commit-msg`, `post-commit`, `pre-rebase`, `post-checkout`, `post-merge`, `pre-push`, `pre-receive`, `update`, `proc-receive`, `post-receive`, `post-update`, `reference-transaction`, `push-to-checkout`, `pre-auto-gc`, `post-rewrite`, `sendemail-validate`, `p4-changelist`, `p4-prepare-changelist`, `p4-post-changelist`, `p4-pre-submit`, `post-index-change` | 27 |

`fsmonitor-watchman` is absent: git runs it from the path `core.fsmonitor`
names, not by name from the hooks directory.

Every hook file is the same three lines. It sets `HOOK_DIR` to its own directory,
taken from `$0`, and sources `lib/dispatch.sh`; where that file cannot be read
it prints so and exits 1. The hooks read no `HARNESS_DIR` and run no `jq`, so a
shell the user starts runs them as a session does.

| File | Role |
| --- | --- |
| `lib/dispatch.sh` | Runs the message check for `commit-msg` and the staged-diff check for `pre-commit`, then forwards every hook to the repository's own hook. |
| `lib/attribution.ere` | The attribution pattern, one line, read by `lib/dispatch.sh` and by `scripts/attribution-guard.sh`. |
| `lib/hidden-chars.tsv` | The hidden-character classes, one row per code point range. |
| `lib/hidden-chars.sh` | The functions `hidden_swap` and `hidden_scan`, which read the classes in `lib/hidden-chars.tsv`; sourced by `lib/dispatch.sh` and by `scripts/attribution-guard.sh`. |

| Hook | What runs |
| --- | --- |
| `commit-msg` | The attribution check and the hidden-character check of the message; where both pass, forwarding. |
| `pre-commit` | The hidden-character check of the staged diff; where nothing is blocked, forwarding. |
| `push-to-checkout` | Forwarding; where the repository has no such hook, git's default for a push to a checked-out branch under `receive.denyCurrentBranch=updateInstead`. |
| `proc-receive` | Forwarding; where the repository has no such hook, exit 1 with a line naming the path looked up. |
| Every other name | Forwarding; where the repository has no such hook, exit 0. |

The two defaults exist because the presence of those two hooks changes what git
does. The `push-to-checkout` default runs `update-index -q --ignore-submodules
--refresh`, `diff-files --quiet --ignore-submodules`, `diff-index --quiet
--cached --ignore-submodules` against `HEAD`, or the empty tree where `HEAD` is
unborn, and `read-tree -u -m <new commit>`, refusing with git's own message at
the first that fails.

### The hidden-character classes

`git-hooks/lib/hidden-chars.tsv` holds the classes the hidden-character checks
read. The file is ASCII with LF line endings. It has no header and no comment
line, and one row per code point range. Each row has four tab-separated fields:

| Field | Content |
| --- | --- |
| 1 | `block` or `warn` |
| 2 | The first code point, `U+` followed by upper-case hexadecimal digits |
| 3 | The last code point, in the same form |
| 4 | A POSIX extended regular expression over the range's UTF-8 bytes, written with `\xHH` escapes |

A reader expands field 4 with `printf '%b'` and applies the result under
`LC_ALL=C`. The six rows of the file are:

| Action | Range | What the range is |
| --- | --- | --- |
| `block` | `U+0000` | NUL |
| `block` | `U+202A` to `U+202E` | Bidirectional embeddings and overrides |
| `block` | `U+2066` to `U+2069` | Bidirectional isolates |
| `block` | `U+E0000` to `U+E007F` | Tag characters |
| `warn` | `U+200B` | Zero-width space |
| `warn` | `U+2060` | Word joiner |

`U+FEFF`, `U+200D`, `U+200E` and `U+200F` are in neither class. A byte order
mark, an emoji sequence joined with `U+200D` and right-to-left text carrying
`U+200F` therefore pass.

The `\x00` row cannot be given to `grep` as written, since a command argument
cannot hold a NUL byte. `hidden_scan` replaces `\x00` with `\x01` in field 4.
`hidden_swap` swaps the bytes `0x00` and `0x01` of the text before the scan, so
a NUL in the text is matched as `0x01`. A `U+0001` in the text reaches the scan
as NUL, which no row matches. `U+0001` is in neither class and is not reported.
The output of `hidden_swap` goes through pipes to `hidden_scan` only. No caller
captures it in a shell variable, and only the rows `hidden_scan` prints are
captured.

`lib/hidden-chars.sh` defines two functions:

| Function | Input | Output | Return |
| --- | --- | --- | --- |
| `hidden_swap` | Standard input | Standard output, with the bytes `0x00` and `0x01` swapped | The status of `tr` |
| `hidden_scan <tsv>` | Standard input, which passed through `hidden_swap` | One line per distinct character: the action, a TAB, the line number of its first occurrence, a TAB, and `U+` followed by at least four upper-case hexadecimal digits. Nothing where no character matches. | 0 where the scan ran. 2, with no output, where the file is absent, unreadable, empty or holds a malformed row, or where `grep` exits above 1 or `awk` fails. |

A malformed row has an action other than `block` or `warn`, a code point that is
not `U+` hexadecimal, or an empty field 4. Each stage reads all of its input.

### The message check

The pattern is read from `lib/attribution.ere`, one trailing carriage return
removed. A file that is absent, empty or more than one line refuses the commit
with a line saying the message was not checked.

| Alternative, matched case-insensitively as an ERE | Matches |
| --- | --- |
| `Generated (with\|by) \[?Claude Code` | The Claude Code footer. |
| `claude\.ai/code/session_` | A session link, the URL of a `Claude-Session` trailer among them. |
| `^[[:space:]]*Co-Authored-By:([^<]*[^[:alnum:]_<-])?Claude([^[:alnum:]_]\|$)` | A `Co-Authored-By:` line whose name, before any `<`, carries the word `Claude` not preceded by a hyphen. |
| `^[[:space:]]*Co-Authored-By:.*@([[:alnum:]-]+\.)*anthropic\.com([^[:alnum:].-]\|$)` | A `Co-Authored-By:` line with an `anthropic.com` address. |
| `^[[:space:]]*Claude-Session:` | Any `Claude-Session:` line. |
| `^[[:space:]]*(Assisted-by\|Generated-by\|AI-assisted\|Written-by):(.*[^[:alnum:]_-])?(Claude\|Anthropic)([^[:alnum:]_]\|$)` | An `Assisted-by:`, `Generated-by:`, `AI-assisted:` or `Written-by:` line whose text after the colon carries the word `Claude` or `Anthropic` not preceded by a hyphen. |
| `claude\.ai/code/project/` | A link to a Claude Code Project. |
| `^[[:space:]]*[_*]*[[:space:]]*Requested[[:space:]]+by[[:space:]].*\[project[[:space:]]+thread\]\(` | The header a Project task thread writes atop a pull request body: a line starting, after whitespace, `_` or `*`, with `Requested by` and holding a Markdown link whose text is `project thread`, whatever its target. |

A `Co-Authored-By:` line naming anyone else passes, a hyphenated name such as
`Jean-Claude` among them. An `Assisted-by:`, `Generated-by:`, `AI-assisted:` or
`Written-by:` line naming anyone else passes too, `Assisted-by: Copilot` among
them, and so does one of those trailer words in the middle of a line. Such a
line naming a person called Claude, as in `Written-by: Claude Shannon`, is
matched. Any other trailer word, `Reviewed-by:` among them, passes whatever it
names. The hook runs for the user's
own commits too.

The message is scanned as git will record it. Comment lines and everything from
the scissors line on are dropped where git's cleanup would drop them, and kept
otherwise:

| `commit.cleanup` | `GIT_EDITOR` in the hook | Dropped |
| --- | --- | --- |
| `strip` | any | comment lines, and the scissors line and all after it |
| `whitespace`, `verbatim` | any | nothing |
| unset, `default`, `scissors` or another value | `:` | nothing |
| `scissors` | anything else | the scissors line and all after it |
| unset, `default` or another value | anything else | comment lines, and the scissors line and all after it |

Git sets `GIT_EDITOR=:` in the hook's environment where no editor runs, as for
`git commit -m` or `-F`. A comment line begins with `core.commentString`, or
`core.commentChar`, whichever config sets last, `#` by default. The scissors
line is that string followed by
` ------------------------ >8 ------------------------`. Where the value is
`auto`, a line beginning with any of `#;@!$%^&|:` counts as a comment.

| Outcome | Exit | Output on stderr |
| --- | --- | --- |
| A line matched | 1 | `harness commit-msg: matched line -> <line>`, the line through the control-byte replacement `scripts/verify.sh` uses, then `harness commit-msg: remove that attribution line from the commit message, then commit again.` |
| The pattern file unusable, `awk` unable to read the message, or `grep` exiting above 1 | 1 | `harness commit-msg: <cause>` |
| A block-class character in the text | 1 | `harness commit-msg: hidden character -> <code point> on line <n> of the commit message`, then `harness commit-msg: remove that character from the commit message, then commit again.` |
| `lib/hidden-chars.sh` unreadable | 1 | `harness commit-msg: <path> could not be read, so the message was not checked; re-run the harness installer, then commit again.` |
| `lib/hidden-chars.tsv` unusable | 1 | `harness commit-msg: <path> could not be applied (exit=2), so the message was not checked; re-run the harness installer, then commit again.` |
| Nothing matched, and no block-class character | the forwarded hook's | the forwarded hook's |

The hook rejects; it never edits the message. A rejected commit does not reach
the repository's own `commit-msg`.

`git merge` runs `commit-msg` on the merge message, so a merge message carrying
the pattern is rejected.

`hook_commit_msg` runs the cleaning `awk` program over the message file twice.
The two pipelines are:

| Pipeline | Its output |
| --- | --- |
| `LC_ALL=C tr -d '\000'`, then `awk` | The cleaned text the attribution pattern is matched against. |
| `hidden_swap`, then `awk`, then `hidden_scan` | The rows of the hidden-character check. |

The attribution pattern runs first. In each pipeline the first stage may exit 0
or 141, and `awk` must exit 0; any other status refuses with the `awk` line
above. The first stage exits 141 where `awk` stops at the scissors line. In the
second pipeline, `hidden_scan` returning non-zero refuses with the
`lib/hidden-chars.tsv` line above. A `U+0001` in the message stays in the text
the attribution pattern is matched against, and a NUL is removed from it. The
earliest block-class character of the text is
reported. Its line number counts the lines of the cleaned text, so a comment line
that was dropped above it is not counted. The warn class is ignored here.

### The staged-diff check

`hook_pre_commit` runs the check, and forwarding follows as for every hook. The
check reads the staged diff with this command:

```
git -c core.quotePath=true diff --cached --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ -U0
```

The output passes through `hidden_swap`. Git prints no `+` lines for a binary
file, so binary files are not scanned. Git treats a file with a NUL in its first
8000 bytes as binary.

Each line that does not start with `+` is blanked. The lines that start with `+`
are scanned, and that includes the `+++` header, which carries the file name.
Git writes a non-ASCII file name in quoted octal form, so no character of a name
matches.

A second pass over the same diff maps each reported line to its file and line.
The path comes from the `+++` header, and the line comes from the new-file start
of the hunk header, counted over the `+` lines. A path git quotes is printed as
git prints it, quotes and `b/` prefix included, as in `"b/caf\303\251.txt":2`.
Control characters in the path print as `?`, and a line feed prints as a space.
Only the first occurrence of each
distinct character in the staged diff is reported.

| Outcome | Exit | Output on stderr |
| --- | --- | --- |
| A block-class character on a `+` line | 1 | `harness pre-commit: hidden character -> <code point> at <path>:<line>`, one line for each reported block-class character in diff order, then `harness pre-commit: remove each character from the staged file, then commit again.` A reported warn-class character prints the line of the next row among them. |
| Warn-class characters only | the forwarded hook's | `harness pre-commit: zero-width character <code point> at <path>:<line>, committed as staged.`, one line for each reported character, then the forwarded hook's |
| `lib/hidden-chars.sh` unreadable | 1 | `harness pre-commit: <path> could not be read, so the staged changes were not checked; re-run the harness installer, then commit again.` |
| `lib/hidden-chars.tsv` unusable | 1 | `harness pre-commit: <path> could not be applied, so the staged changes were not checked; re-run the harness installer, then commit again.` |
| `git diff --cached` exiting non-zero, or `sed` failing | 1 | `harness pre-commit: git diff --cached could not be read, so the staged changes were not checked.` |
| `git diff --cached` or `awk` failing in the mapping pass, or a reported line not mapped to a file and line | 1 | `harness pre-commit: git diff --cached could not be mapped to files, so the staged changes were not checked.` |

Forwarding runs only where nothing was blocked, so a warn-class character does not
stop a commit.

### Forwarding

The repository's own hook is `<hooks dir>/<name>`, where `<hooks dir>` is the
directory git would run hooks from without the harness. `hook_configured_dir`
reads every `core.hooksPath` value with one git process,
`git config --show-scope --type=path --get-all core.hooksPath`, and takes the
last value of the worktree, local, global and system scopes, in that order. It
skips an empty value and a value whose directory holds a file
`lib/dispatch.sh`, by `test -f`; this directory is one such value, and any
other copy of `git-hooks/` is another. It returns the first value it does not
skip, resolved against the hook's working directory where it is relative. Git
resolves a relative `core.hooksPath` against the directory it starts the hook
in, and `--type=path` expands a leading `~`. The
command scope is never taken: it holds a `GIT_CONFIG_KEY_n` overlay or a
`git -c` value. Exit 1 from that command means no scope sets a value; any other
non-zero exit refuses with a line naming it.

| Lookup result | `<hooks dir>` |
| --- | --- |
| A worktree, local, global or system value naming a directory without `lib/dispatch.sh` | That value |
| No such value | `<common dir>/hooks` |

`hook_common_dir` finds the git dir in the shell, starting no process, by the
first row that applies; it looks only at the working directory, never a parent:

| Row | Git dir |
| --- | --- |
| `GIT_COMMON_DIR` set | None; the common dir is `GIT_COMMON_DIR` |
| `GIT_DIR` set | `GIT_DIR` |
| A `.git` directory in the working directory, holding `HEAD`, `objects/` and `refs/` | That directory |
| A `.git` file in the working directory, its first line `gitdir: <path>` | `<path>`, relative to the working directory unless absolute |
| The working directory itself holding `HEAD`, `objects/` and `refs/` | The working directory, as in a bare repository |

The common dir is then the first line of `<git dir>/commondir`, relative to the
git dir unless absolute, where that file exists, and the git dir otherwise. A
trailing carriage return is removed from the `.git` file's line, and trailing
whitespace from the `commondir` line. Where no row applies, a `.git` directory
lacks those entries, or a `.git` file or `commondir` cannot be read or holds no
path, the common dir is `git rev-parse --git-common-dir`; where that fails too,
the hook exits 1 with a line saying the repository's hook was not looked up.

githooks(5) states that git starts a hook in the top of the working tree, or in
the git dir of a bare repository. `git init` and `git clone` run
`reference-transaction` with `GIT_DIR` set before the new repository answers
`rev-parse`, so the `GIT_DIR` row decides there. A hook run by hand from a
subdirectory finds no row and takes the `rev-parse` fallback.

A global value naming this directory, as the cloud's is, is skipped, so the
lookup reaches the next scope or `<common dir>/hooks`. The test checks that the
file is present, not what it contains, so a directory holding a
`lib/dispatch.sh` that is not a harness copy is skipped as well. Where every
`core.hooksPath` value names a directory holding `lib/dispatch.sh`, the lookup
skips them all and forwards to `<common dir>/hooks`. In a linked worktree the common dir is the main
repository's git directory; in a bare repository receiving a push it is the
repository itself, as git uses for `hooks/` without the harness.

A copy whose `lib/dispatch.sh` is the `5f3f87a` version skips only its own
directory, so it forwards to the first other copy. That chain ends at the first
copy carrying the current rule. Two copies of the `5f3f87a` version, named at
different scopes, forward to each other without end. Where a `5f3f87a` copy
forwards to a current one, the message check runs in both, each reading
its own `lib/attribution.ere`, and a message is refused where either copy
refuses it.

| State of `<hooks dir>/<name>` | Result |
| --- | --- |
| Absent | The default for that hook name, above. |
| `<hooks dir>` is this directory, or the file is the running hook file, by `test -ef` | Not run; the default. |
| A file, not executable | Not run; the line `harness <name>: <path> was not run, it is not executable.`, then the default. |
| An executable file | Run by `exec` with the same arguments, standard input, environment and working directory; its exit status is the hook's. |

Git also skips a non-executable hook. Git for Windows counts a file beginning
with `#!` as executable.

### File mode and line endings

Every hook file is committed with mode `100755`, set on Windows with
`git update-index --chmod=+x`. `lib/` is not a hook and stays `100644`.

The repository's `.gitattributes` sets `* text=auto eol=lf`, so a checkout writes
LF line endings to every text file, whatever `core.autocrlf` says. A checkout
made before that file was committed keeps CRLF line endings until the step under
"Renormalizing a Windows checkout" in `docs/runbook.md` is run. Git for Windows
runs hook files with either line ending.

### Accepted gaps

| Path | Effect |
| --- | --- |
| A repository whose own config sets `core.hooksPath`, in the cloud | That value overrides the global one, so neither the message check nor forwarding runs there. Where that value names another copy of `git-hooks/`, that copy runs the message check and forwarding, and forwarding skips both copies, so the hook forwards to `<common dir>/hooks`. `scripts/session-check.sh` prints the effective value with its origin. Locally, inside Claude Code sessions, the triple outranks it, the message check runs, and forwarding runs the hooks that value names. |
| A git command started outside Claude Code, locally | It reads no triple, so no harness hook runs for it. |
| `git -c core.hooksPath=<dir>`, locally | A `-c` value outranks the triple, so no harness hook runs for that command. |
| A push over git's local transport, locally | Git removes the `GIT_CONFIG_*` variables from the environment of the git it starts in the receiving repository, so that repository runs its own hooks directly and no harness hook runs there. |
| `git commit --no-verify`, `git merge --no-verify` | Git skips `commit-msg`. |
| `git rebase`, `git cherry-pick` | Git runs no `commit-msg`, so a message they carry over is not checked. |
| `git commit --cleanup=<mode>` | The flag does not reach the hook; the table above decides from config and `GIT_EDITOR`. With an editor and no `commit.cleanup`, `--cleanup=whitespace` or `--cleanup=scissors` records comment lines the hook dropped, so an attribution line beginning with the comment character passes. With `commit.cleanup=whitespace` or `verbatim`, a `git commit -v` diff below the scissors line is scanned although git cuts it. |
| `core.commentChar=auto` | A line beginning with any candidate character is dropped as a comment where cleanup drops comments. |
| `git am` | Git runs `applypatch-msg`, which only forwards, and no `commit-msg`. |
| `git commit --no-verify` | Git also skips `pre-commit`, so no staged-diff check runs. |
| `git merge` | Git runs `pre-merge-commit`, which only forwards, and no `pre-commit`. |
| `git rebase`, `git cherry-pick`, `git am` | Git runs no `pre-commit`, so the commits they make are not checked by it. |
| A file git treats as binary | Git prints no `+` lines for it, so its content is not scanned. |
| A hidden character in a file name | Git quotes a non-ASCII name in the diff header, so the character is not in the scanned text. |
| A character outside the two classes, such as `U+200E`, `U+200F`, `U+061C` or `U+FEFF` | Not in `lib/hidden-chars.tsv`, so it is not reported. |
| A character on a line that does not start with `+`, such as a removed line or a line already in the repository | Not scanned. |
| A second occurrence of a character already reported | Not listed; only the first occurrence of each distinct character is. |
| `git commit-tree` and other plumbing | Git runs no hook. |
| A commit made on GitHub by a tool outside the attribution guard's `PreToolUse` matcher | No local hook runs. |
| A commit made by a program that does not run git hooks | No hook runs. |
| A hook name a later git version adds | No file carries it, so git finds none and the repository's own hook of that name does not run. |
| A tool that installs hooks into the directory `core.hooksPath` names, in the cloud, and locally inside Claude Code sessions only | It finds the harness files there. Locally, run outside a session, it reads no triple and installs into the repository's own hooks directory, which forwarding runs inside sessions. `git lfs install --local` 3.7.0 printed `Hook already exists: pre-push` and installed nothing, so a repository without its own LFS hooks gets none, and its pushes do not upload LFS objects through `pre-push`. Placing LFS's hooks in `<common dir>/hooks` by hand restores them through forwarding; `git lfs update --manual` 3.7.0 prints their contents, and names the directory `core.hooksPath` names as the place to add them, which is the deployed copy. `--force`, which git-lfs suggests, is the step to avoid: the forced hook install row sets out its effect. |
| A forced hook install, such as `git lfs install --force` or `git lfs update --force`, in the cloud, and locally inside Claude Code sessions only | It overwrites the harness files of those hook names in the deployed copy, so in every repository those names run the tool's hooks and forward to none, in the cloud for every git command and locally for those sessions start, and each repository's own hooks of those names stop running. `git lfs install --local --force` 3.7.0 replaced `pre-push`, `post-checkout`, `post-commit` and `post-merge`, and left `commit-msg`, so the attribution check kept working. `scripts/verify.sh` then reports `FAIL deployed copy changes` naming the files. Locally, re-running `scripts/install-local.sh` restores them; in the cloud, `git -C /opt/my-harness-wrapper checkout -- git-hooks` does. |
| A tool that refuses to install hooks while `core.hooksPath` is set, such as `pre-commit install`, in the cloud, and locally inside Claude Code sessions only | It refuses in every repository. Locally, run outside a session, it reads no triple and installs into the repository's own hooks directory, which forwarding runs inside sessions. |

Every hook git runs starts bash. Forwarding starts one git process, the
`core.hooksPath` lookup, and a second where the `rev-parse` fallback above runs.
The `lib/dispatch.sh` test is a shell builtin and starts no process.
One commit and one checkout ran 13 `reference-transaction` hooks on Git for
Windows 2.51.0.

| Git for Windows 2.51.0, one repository | `git commit --allow-empty` | `git checkout` of another branch |
| --- | --- | --- |
| No `core.hooksPath` | about 80 ms | about 60 ms |
| `git-hooks/`, the common dir from `git rev-parse` | about 800 ms | about 680 ms |
| `git-hooks/`, the common dir from `hook_common_dir` | about 450 ms | about 320 ms |

One hook run alone took about 47 ms with `hook_common_dir` and about 83 ms with
`git rev-parse`; `bash -c :` alone took about 41 ms. Those runs predate the
`core.hooksPath` lookup.

With the lookup, measured on Git for Windows 2.56.0 on one Windows 11 machine,
each value the mean of 20 runs for a single command and of 10 runs for a commit
or checkout:

| Command | Time |
| --- | --- |
| `bash -c :` | about 146 ms |
| `git config --show-scope --type=path --get-all core.hooksPath` | about 156 ms |
| `reference-transaction prepared`, the hooks before the lookup | about 158 ms |
| `reference-transaction prepared`, the hooks with the lookup | about 337 ms |
| `git commit --allow-empty`: no hooks, the hooks before the lookup, the hooks with the lookup | about 534 ms, 2295 ms, 3473 ms |
| `git checkout` of another branch: no hooks, the hooks before the lookup, the hooks with the lookup | about 412 ms, 2162 ms, 3519 ms |

That machine ran `bash -c :` in about 146 ms against about 41 ms in the runs
above, so each table compares only within itself. The lookup adds about one git
process to each hook run.

## How the hook commands resolve the harness directory

The `PreToolUse`, `PostToolUse` and `SessionStart` commands in
`config/settings.json` set `h=${HARNESS_DIR:-/opt/my-harness-wrapper}` and run
the script under `$h`. A cloud session's hook processes carry no `HARNESS_DIR`,
so `h` is the cloud clone. A local install's `settings.json` carries
`env.HARNESS_DIR`, so `h` is the deployed copy. The committed file is one text
for both targets.

The commands use only POSIX parameter expansion, `[ -f ]` and double quotes,
which the Linux hook shell and Git Bash both run. A deployed copy path carrying
a space or non-ASCII characters is passed whole, `$h` being quoted. Each command
prints nothing and exits 0 where the script is absent from `$h`, except the
`SessionStart` command, which prints `test -f $h/scripts/session-check.sh -> no`.

Claude Code on Windows runs a hook command through Git Bash. Four backslashes
inside double quotes in a command reach the program it runs as one, where bash
alone gives two. None of the three commands carries a backslash. The
`UserPromptSubmit` command's one backslash, in `'\''`, reaches bash intact.

## scripts/verify.sh

Run inside a session, by hand. Reports what bootstrap left behind, and where the
session has drifted from the repository. Not run at boot.

`docs/runbook.md` decodes every `FAIL` and `NOTE` line it emits.

### The repository under test

`REPO` reads `${HARNESS_DIR:-/opt/my-harness-wrapper}`, the copy the init
script cloned. That copy is the reference, not the script's own location: a
hand-run from an attached checkout must still report on what was delivered.
A path derived from `${BASH_SOURCE[0]}` would report clean for a stale or absent
deployment. `scripts/bootstrap.sh` derives its own `SRC` instead, because it
must read the tree it ships with.

`HARNESS_DIR` names another tree for a hand-run. It is read with `${x:-y}`, so
a set-but-empty value falls back to the default rather than emptying every
path built from it.

### sanitize

Observed values are interpolated into lines an operator reads on a terminal. A
value carrying ESC, CR or BS can erase or rewrite the line it sits on, the
script's own `FAIL` lines included.

`sanitize` turns newlines into spaces, and other C0 controls and DEL into `?`.
Characters are replaced rather than deleted, so the observation is not silently
altered. The range is C0 plus DEL only, so multi-byte UTF-8 stays whole.

`sanitize` and three functions beside it do their work in bash and start no
program. The first three set `LC_ALL=C`, so they work on bytes.

| Function | Result |
| --- | --- |
| `sanitize` | The text with its control bytes replaced, as above. |
| `cap` | The first 120 bytes of the first line. |
| `lower` | The text with the 26 ASCII letters lowercased. |
| `line_count` | The number of lines. |

These values pass through it:

| Source | Values |
| --- | --- |
| git | the contrast `user.email`, each `git var` ident and the pair it is compared against, each `*.gpgsign` read, the global `core.hooksPath` values, the `core.hooksPath` read and its canonical form, each hook-check commit's stderr line, the `status --porcelain` entries, git's first stderr line from that status, the top-level path, and the branch |
| `env/setup.sh` | the matched `export` lines, and an export value outside `[0-9A-Za-z._-]` |
| the settings files | the delivered key list, the comparison state with its delivered values, and the live `env.HARNESS_DIR` and the path of the live `env.GIT_CONFIG_*` triple where they match |
| the manifest | `local_checkout` |
| the CLI | the plugin id list, each `installPath` and the path converted from it, and each plugin's `enabled` values and installed version |
| a delivered plugin's `plugin.json` | its `version` |
| `config/plugins.tsv` | each plugin id on the lines `plugin_enabled_check` and `plugin_version_check` print, and the plugin directory and manifest paths built from it |
| a plugin's `package.json` | a dependency name outside the npm name form |
| the environment | `HARNESS_ASSIGNEE`, and a `GIT_*_EMAIL` value that fails the address form |

A version value inside `[0-9A-Za-z._-]` needs no pass, holding no control byte
by construction. Every other printed value goes out without passing through it,
some git output among them. That is a known gap, not a finding that the others
are safe.

### Live values of the settings file

`verify.sh` prints a value the live `settings.json` holds in two cases only: an
`env.HARNESS_DIR` that resolves to the repository under test, and the
`env.GIT_CONFIG_*` triple where it passes its check. Every other line about a
live value names its state, such as `absent`, `as expected` or `differs`, and
the delivered or expected value. Text a live hook command writes to stderr is
counted in lines and not printed. While the triple fails or `core.hooksPath` is
not confirmed, git's output is not printed either, since git repeats those
values in its messages.

The effective `core.hooksPath`, which git may read from a file or from the
environment, is printed only where it names the delivered hooks, as "The hooks
path" states. Under local delivery, the `git config --global` line prints every
global `core.hooksPath` value.

### Resolving the config directory

The script resolves the directory Claude Code actually uses, rather than
searching a fixed list of candidate homes. A config directory outside such a
list would report clean.

`CLAUDE_CONFIG_DIR` is read with the colon-less default, because the CLI treats
a set-but-empty value as a value.

Where `cygpath` exists, the resolved directory is converted with `cygpath -u`
before the absolute-path gate, and the conversion is printed. A hook process the
Windows CLI starts receives `CLAUDE_CONFIG_DIR` in the `C:/...` form, which the
gate would reject. A failed or empty conversion keeps the original value.
Without `cygpath` no line is printed.

### Comparing paths

Every path comparison passes both sides through `canon_path`. Where `cygpath`
exists, it converts the path with `cygpath -u`, resolves it with `readlink -f`,
converts the result with `cygpath -m -l`, and lowercases ASCII letters; the
printed predicate names those steps. Where `cygpath` is absent, it is
`readlink -f` alone, compared case-sensitively.

| Form of one directory | Canonical form |
| --- | --- |
| `C:/Users/<long name>/...`, `/c/Users/<long name>/...` | `c:/users/<long name>/...` |
| An 8.3 short name, `C:/Users/<short name>/...` or `/c/Users/<short name>/...` | the long form, expanded by `cygpath -l` |
| Git Bash's `/tmp/...` mount | the long form of `%TEMP%\...` |

`readlink -f` does not expand 8.3 short names, and `cygpath -u` maps a
`%TEMP%` path to `/tmp`, so without the last step those forms of one directory
compare unequal. Non-ASCII letters are compared case-sensitively, since `lower`
changes ASCII letters only. A side that does not resolve yields nothing, and each
comparison keeps its own differing defaults. The `cygpath` steps take `--`
before the path. The printed canonical values pass through `sanitize`.

| Limit | Effect |
| --- | --- |
| `cygpath -l` expands a short name only in a path that exists | A missing last component keeps its 8.3 form, so a missing directory compares unequal to its long form. |
| ASCII case is folded on every Windows path | Two directories differing only in ASCII case, in an NTFS directory set case-sensitive, compare equal. |
| A relative `HARNESS_DIR` or `env.HARNESS_DIR` | It resolves against the working directory `scripts/verify.sh` runs in, as before canonicalization. |

The resolution runs ahead of the `claude` calls. The CLI honours a relative
`CLAUDE_CONFIG_DIR` by creating that directory under the operator's working
directory, so invoking it before this gate has a side effect on a bad value.

### The config-directory checks

Two checks assert something about the resolved directory.

`FAIL live config dir agreement` compares the live CLI's plugin state against
that directory's own `settings.json`. The CLI is the witness, that file being a
snapshot artifact that cannot contradict the resolution the script just made.

The settings side reports four states rather than a boolean: the key present,
the key absent, a top level that is not an object, and a file that is absent,
unreadable or holds a count of documents other than one. Only the first two
are compared; the rest fail as their own state.

`FAIL manifest.config_dir` compares the resolved directory against
`manifest.config_dir`, both through `canon_path`. Where `cygpath` exists the
manifest value is first converted with `cygpath -u`, since the local installer
stores it in the `C:/...` form, and the printed line shows both. Its two defaults,
`unresolved-live` and `unresolved-manifest`, differ on purpose, so an
unresolvable live directory and an unreadable manifest value never compare
equal and pass.

A non-zero CLI exit yields `unknown` rather than a guess, because a default
either way is a value manufactured by a failure.

### The plugin checks

Plugin state is read from `claude plugin list --json`, not from the command's
human-readable output, which a wording, format or localisation change moves.

The CLI is found the way `scripts/install-local.sh`'s step 7 finds it, and the
`claude CLI ->` line names it and its source, and the `desktop app CLIs under ...`
line before it gives the candidate count. Where none is found, the list is
not run and its exit reads 127, which gives `CLI_PLUGINS=unknown`.

Three states are separated. A non-zero exit, output whose top level is not an
array, and a failure extracting the ids from a well-typed array all give
`CLI_PLUGINS=unknown`; an array with no ids gives `no`; an array with ids gives
`yes`. `unknown` is a `FAIL` in its own right rather than
a guess either way, and it also fails each per-plugin check rather than letting
an untestable id pass.

The per-plugin test compares whole ids, not substrings, so an id that is a
prefix of an installed one does not match.

For each `config/plugins.tsv` plugin found in the list, `plugin_deps_check`
reads its `installPath` from the same `claude plugin list --json` output,
converts it with `cygpath -u` where `cygpath` exists, and tests
`node_modules/<name>/package.json` there for each name in `package.json`'s
`dependencies`. Each unresolved name is its own `FAIL`. An `installPath` count
other than one, a path that is not absolute or not a directory, an unreadable
`package.json` and a name outside the npm name form are each a `FAIL` too. An
absent `package.json` declares no dependencies and is not one. The predicate is
the one `scripts/plugin-dependencies.sh` tests, with the same limits.

For each `config/plugins.tsv` plugin found in the list, two further checks run,
and a third where the repository under test ships the plugin.

| Function | Reads | `FAIL` where |
| --- | --- | --- |
| `plugin_enabled_check` | the `enabled` field of every list entry carrying the id | the distinct values are anything but the one value `true` |
| `plugin_version_check` | `version` in `plugins/<name>/.claude-plugin/plugin.json` of the repository under test, `<name>` being the id before its `@`, and the `version` field of every list entry carrying the id | the two differ, the directory `plugins/<name>` exists without that manifest, the manifest holds no single non-empty string version, a list entry for the id carries a version that is not a string, the entries carry several different versions, or `<name>` falls outside `[A-Za-z0-9][A-Za-z0-9._-]*` |
| `plugin_content_check`, shipped plugins only | every file under the `installPath` except those under a `.in_use` directory, against the blob at `$REPO` HEAD under `plugins/<name>/` | a file whose bytes differ from its blob, a blob with no file, a file with no blob, a `HEAD` with no regular file under `plugins/<name>/`, or a failed `git ls-tree`, `find` or `git hash-object` |

A list entry of a disabled plugin stays in the list with `enabled` false, so
the id test alone passes for it.

Where the repository under test holds no `plugins/<name>` directory, as for
`ecc@ecc`, `plugin_version_check` prints the `test -d` line and compares
nothing, and `plugin_content_check` does not run.

`plugin_version_check` compares versions, and `plugin_content_check` compares
files, so equal versions do not make the installed files match. A mismatch of
either is a `FAIL`, reported as `FAIL plugin version: ...` or
`FAIL plugin contents: ...`. For a plugin the repository under test ships, a copy
whose files differ from `$REPO` HEAD fails `plugin_content_check` whatever its
version. Files that differ only in line endings differ, because the blobs hold LF
and the comparison hashes the bytes as they are.

A mismatch of version does not separate an installed plugin older than the
repository under test from a newer one. `scripts/install-local.sh`, step 7,
updates each installed plugin, and reinstalls a shipped plugin whose files differ
from the deployed copy's `HEAD` and any other plugin whose content differs from
its marketplace's. The result is what these checks then read.

An absent `config/plugins.tsv` is a `FAIL`, not a skipped check. Reading no
rows and having no file to read produce different output, so the check's
silence and its failure are never the same line.

`/home/user/bootstrap.log` records an install, never the current
`claude plugin list`, so it cannot witness what these checks assert. In a
restored session it is also an artifact of a different container.

### The diagrams kit lines

After the `plugin ids ->` line, `diagrams_report` reports what the kit of
`diagrams@meklon-skills` would run with. It installs nothing, and it never
loads, imports, runs or opens a file of the installed plugin. Its lines never
hold `FAIL` and never change the exit status. They do not print where
`FAIL live config dir path` ends the run.

| Line | Value |
| --- | --- |
| `diagrams kit, <command> -> Python <version>, too old, the kit needs 3.10 or later` | Printed for each of `python3`, `python` and `py -3` that reports a version older than 3.10, up to the first one that qualifies. |
| `diagrams kit, the first of python3, python and py -3 that reports 3.10 or later and imports Pillow -> ...` | `<command>, <version>`; `absent`; or `not looked for, timeout is not on PATH`. A missing command, output without a `python <version>` line, a version of 3.10 or later without a `pillow` line, and a probe stopped at its limit count as not found. |
| `diagrams kit, Pillow -> ...` | The chosen Python's `PIL.__version__`; `absent` where no Python qualifies; or `not looked for` where `timeout` is not on `PATH`. |
| `diagrams kit, the first renderer in the kit's order that is found (a renderer being found does not show that it draws) -> ...` | One of the renderer values below. |

The renderer order is the comma-separated names in `KIT_RENDERER` where it is
set and not empty, else `resvg,rsvg,inkscape,cairosvg,chrome`. Each name is
trimmed of surrounding whitespace. `diagrams_report` holds its own copy of the
order and of each renderer's lookup, from `RENDERERS` in `kit.py` at upstream
commit `c2b58ff`.

| Renderer | Found where |
| --- | --- |
| `resvg` | The program `resvg` is on `PATH`, or the chosen Python finds the module `resvg_py`. |
| `rsvg` | The program `rsvg-convert` is on `PATH`. |
| `inkscape` | The program `inkscape` is on `PATH`. |
| `cairosvg` | The chosen Python finds the module `cairosvg`. |
| `chrome` | One of the programs `google-chrome`, `google-chrome-stable`, `chromium`, `chromium-browser` and `chrome` is on `PATH`, or the file `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome` exists. |

A program is looked for with `type -P`, with no Python. A module is looked for
with `importlib.util.find_spec`, which does not import it. No renderer runs.
The names are looked for in order, and the walk stops at the first value below.

| Renderer value | Where |
| --- | --- |
| `<renderer>` | The first renderer in the order that is found. |
| `absent` | Every renderer in the order was looked for and none was found. |
| `lookups not run, error: unknown renderer <name>` | The walk reaches a name the table does not hold. |
| `lookups not run, no Python 3.10 or later with Pillow was found for a module lookup` | The walk reaches a module lookup and no Python qualifies. |
| `lookups not run, timeout is not on PATH, so no Python was looked for a module lookup` | The walk reaches a module lookup and `timeout` is not on `PATH`. |
| `lookups not run, error: <command> gave no answer for module <module>` | The chosen Python's output holds no `module <module> yes` or `no` line. |

`DIAGRAMS_PROBE` is the probe program each Python runs, with `-B` and the
arguments `resvg_py cairosvg`. It prints `python <major>.<minor>.<micro>`, then,
where `import PIL` succeeds, `pillow <version>` and one
`module <name> yes|no` line per argument. Any other output from Python goes to
the null device.

`diagrams_run` runs each probe from `/` with standard input from `/dev/null`.
It unsets `PYLAUNCHER_ALLOW_INSTALL` and `PYLAUNCHER_ALWAYS_INSTALL` and sets
`PYTHON_MANAGER_AUTOMATIC_INSTALL=false`. The three probes run concurrently,
on file descriptors 3, 4 and 5 through process substitution, and their outputs
are read to the end in the order `python3`, `python`, `py -3`, so no probe runs
after `diagrams_report` returns. Each probe runs under `timeout` with a limit of
4 seconds, and is killed 0.5 seconds after it. The diagrams lines take at most
10 seconds in total. Where `timeout` is not on `PATH`, no Python runs.

`diagrams_show` cuts each Pillow value and renderer value to its first line and
120 bytes, passes it through `sanitize` and turns `FAIL` into `fail`. The
Python version holds only digits and dots.

### The expected version

`docs/runbook.md`, under "The version line", carries where the expectation is
read from and every line shape the read rejects.

Trailing blanks are trimmed with `[!$' \t']` rather than `[:blank:]`, which is
locale-dependent: under `C.UTF-8` `[:blank:]` also trims U+3000, building an
expectation bash never produces.

`grep -a` is used. Without it, a NUL byte anywhere in `env/setup.sh` makes GNU
grep 3.11 write `binary file matches` to stderr and nothing to stdout, which
reaches the read as a match that produced no output. Before grep 3.5 that notice
went to stdout, which the read reports as an unparsed value. Both fail closed.

### The manifest version field

`// ""` cannot express "present and empty": it also fires on absent, null and
false, routing several broken-manifest shapes into one branch. The script
extracts the distinguishable states instead, and lets only present-and-empty go
uncounted.

`jq -r` emits one line per value, so more than one line is more than one
value — a multi-document manifest, or a version string containing a newline.
Both are caught before either can interpolate a newline into a single-line
message.

The comparison against the expected version is gated on an expectation having
been read. The manifest-shape failures are not gated, so a broken manifest is
reported whether or not `env/setup.sh` could be parsed.

Present-and-empty is a `NOTE` where an expectation was read, and does not set
the exit status. Where none was read, the comparison line says so and no `NOTE`
is emitted. The script cannot observe how the field came to be empty, so it
states only what it read.

### The delivered payload

`config/CLAUDE.md` is compared byte for byte against the live `CLAUDE.md` with
`cmp -s`. Step 3 of `scripts/bootstrap.sh` copies the file whole rather than
merging it, so equality is the right test here where containment is the right
test for the settings file.

The absent cases are separated before the comparison runs, and each names which
side is missing: a repository without `config/CLAUDE.md`, and a config
directory bootstrap never wrote. `cmp`'s exit 1 is a difference and its exits
above 1 are a failure to compare, which are reported as different states rather
than folded together.

`scripts/bootstrap.sh` counts a missing `config/CLAUDE.md` into `fails`, and
that count reaches only the log and that script's exit status, neither of which
`scripts/verify.sh` reads. No manifest field records it.

### The delivered keys

Every key `config/settings.json` carries is compared against the live
`settings.json` as a JSON value, not as text. The list of keys is read from the
delivered file rather than written into the script, so a key added to the
payload is checked without the script being edited; a delivered file that is
not an object, or carries no key at all, is a `FAIL` of its own.

The merge is additive, so a key the live file carries and the delivered file no
longer names is left in place and is not reported. Neither script prunes the
live file. The CLI rewrites the live file and reorders its keys, so a text
comparison would fail on a file carrying the right values.

The test is that the live value carries the delivered one, not that the two are
equal. `scripts/bootstrap.sh`'s step 4 merges the delivered file over the live
one with `jq`'s `*`, which keeps a key the live file already held under the same
object. A live `hooks` object carrying an event the delivered file does not name
is a correct delivery, and an equality test would fail it.

Carrying is tested with that same operator: the check passes where merging the
delivered value into the live value would change nothing.

Each side's value is wrapped in a single-key object before the merge, and the
key is read back out. `*` applied to two bare values is not a merge: on two
numbers it multiplies, so a live `0` would carry any delivered number and a
delivered `1` would be carried by any live number; on a string and a number it
repeats; on two arrays, two booleans or two nulls it raises an error, so
identical values would fail. Wrapping restricts `*` to the object merge
`scripts/bootstrap.sh` itself performs, which recurses into objects and takes
the right-hand value whole for everything else. A differing scalar, a differing
array and an absent key then each fail, and equal values of any type carry.

`permissions` has its own test, since both installers add to its lists. A live
`permissions.allow` or `permissions.deny` carries the delivered list where both
are arrays and the live one holds every delivered entry, in any order and with
any entries of its own. The rest of `permissions` is tested as every other key
is. `scripts/test-install-settings.sh` runs `settings_carries` on a live list
with extra entries and on one missing a delivered entry.

The comparison reports a named state, not an exit status. Any state but
`carries` is `FAIL settings.<key>`, whose line ends with the state and prints no
live value.

| State | Meaning |
| --- | --- |
| `carries` | The live value carries the delivered one. |
| `does not carry: <entries>` | Each missing or differing entry, joined by `; `. |
| `absent from the live file, expected <value>` | The live file lacks the key; the value is the delivered one. |
| `absent from the delivered file` | The delivered file lacks the key. |
| `live top level is <type>`, `delivered top level is <type>` | The file holds no JSON object. |
| `live file holds <n> JSON documents`, `delivered file holds <n> JSON documents` | The file holds a number of documents other than one. |
| `not determined (jq exit=2)` | `jq` could not run, or could not open or parse one of the files. |

| Entry | Meaning |
| --- | --- |
| `<key>.<name> is missing, expected <value>` | The live object lacks a member of the delivered one. |
| `<key>.<name> differs, expected <value>` | The live member does not carry the delivered one. A nested difference is named by the direct member of the key that holds it. |
| `permissions.allow entry <rule> is missing`, `permissions.deny entry <rule> is missing` | The live list lacks a delivered rule. |
| `<key> differs, expected <value>` | The delivered value is not an object. |

An absent file and a file `jq` cannot parse both read `not determined`; the
`test -f` line printed above separates them. A delivered file that starts with a
byte order mark reads `not determined` too.

The verdict's key-order independence comes from `jq`'s own structural equality
inside the carrying test, which holds without `-S`: `{a:1,b:2} == {b:2,a:1}` is
true. Arrays keep their order under that equality, which this comparison needs:
`hooks.UserPromptSubmit` is an array whose order decides which hook runs first.

`settings_probe` reads the delivered file only, to confirm that the key has a
value there. A key it does not find fails as a repository fault, and the live
file is not compared.

`settings_carries` starts one `jq`, which reads the live file, standard input and
the delivered file in that order, each as a positional argument. Standard input
holds the one document `"next file"`, and the last such document separates the
two files, so a live file that holds several documents, or that text, does not
displace the delivered one. `--slurpfile` is not used: `jq.exe` on Windows cannot
open a path carrying non-ASCII characters through it, and opens the same path
given as a positional argument.

`jq.exe` on Windows ends each output line with CRLF. The delivered key list and
the plugin id list have every CR removed before they are split into lines.

### The ECC hook check

Two functions run after the checks on `config/plugins.tsv`. `ecc_text_check`
reads the installed hook commands, and `ecc_hooks_check` reads what recent
sessions recorded.

`ecc_text_check` reads each `command` in `hooks/hooks.json` under the
`installPath` of `ecc@ecc`, with one `jq`. Its lines hold neither that path nor
a hook's text.

| `hooks/hooks.json` | Line |
| --- | --- |
| No command holds four backslashes in a row, and one holds `resolve-ecc-root` | `ECC hook commands in hooks/hooks.json of the installed ecc@ecc -> as expected` |
| A command holds four backslashes in a row | `FAIL ECC hook commands: expected none with four backslashes in a row, ..., actual the old hook text; run scripts/<installer>`, the installer being `install-local.sh` under local delivery and `bootstrap.sh` otherwise |
| No command holds `resolve-ecc-root` | `NOTE ECC hook commands in ... -> none holds resolve-ecc-root, ...`, also after the `FAIL` line |
| Absent, not readable as JSON, or no `installPath` of `ecc@ecc` | `NOTE ECC hook commands in ... -> not read (exit=<n>); ...` |

A `NOTE` does not set the exit status.

`ecc_hooks_check` reports ECC hooks that failed with a `SyntaxError` in recent
sessions. It runs no hook and names no cause.

| Step | Detail |
| --- | --- |
| Files | Regular files named `*.jsonl` under `projects/` in the config directory, changed in the last 24 hours. A `projects/` that is a symbolic link is read, and no link below it is followed. |
| Records | JSON records of the last 24 hours whose attachment has the type `hook_non_blocking_error`, `SyntaxError` in `stderr`, and `resolve-ecc-root` in `command` or `stderr`. The same text quoted in a message does not count. |
| Processes | At most five, whatever the number of transcripts. |

| Outcome | Line |
| --- | --- |
| At least one record | `FAIL ECC hooks: expected no ..., actual <n> sessions, <n> records, CLI <versions>, the newest at <time>; <n> transcripts read; a newest time before the last ECC reinstall needs no action`, also where some transcripts could not be read |
| No record, and a transcript or a step that could not be read | `NOTE ECC hooks that failed ... -> not determined (exit=<n>), ...`, which does not set the exit status |
| No record | `ECC hooks that failed ... -> none, <n> transcripts read`; an absent `projects/` gives `0 transcripts read` |

A CLI version that does not match `^[0-9A-Za-z.+-]{1,32}$` prints as `unknown`.
A failed hook whose record does not hold `resolve-ecc-root` is not found.

### The deployed copy's state

Three probes run on the repository under test, after the `rev-parse --git-dir`
probe and gated on it. Each runs `git` with `GIT_DIR`, `GIT_WORK_TREE`,
`GIT_INDEX_FILE`, `GIT_OBJECT_DIRECTORY`, `GIT_COMMON_DIR` and
`GIT_ALTERNATE_OBJECT_DIRECTORIES` removed from its environment.

| Probe | Passes where | Fails on |
| --- | --- | --- |
| Top level | `rev-parse --show-toplevel` and the repository under test have one canonical form through `canon_path` | a parent repository's top level; a non-zero exit |
| `FAIL deployed copy branch` | `symbolic-ref -q HEAD` prints `refs/heads/main` | another ref, a tag among them; a detached `HEAD`, exit 1; any other non-zero exit; a failed top-level probe |
| `FAIL deployed copy changes` | `status --porcelain` exits 0 with no output and nothing on stderr, and `ls-files -v` lists no entry tagged `S` or lowercase | any status entry, modified, staged or untracked; any stderr output; a non-zero exit; a status that ran past 10 seconds; a marked index entry; a failed top-level probe |

The branch probe runs before the status probe. The status command carries
`--untracked-files=all`, `--ignore-submodules=none`, `-c core.fsmonitor=false`,
`-c core.quotePath=true` and `--no-optional-locks`, so no git config setting
hides an untracked file or a submodule, no configured monitor answers for the
work tree, non-ASCII path bytes are C-quoted, and the index is not rewritten.
It runs under `timeout 10` where `timeout` exists. A failing line prints the
entry count and the first five entries, each cut to 120 bytes, joined by
` | `, through `sanitize`. The branch, the top-level path and git's first stderr
line are each cut to 120 bytes too.

A sparse checkout marks entries skip-worktree, so it fails the changes check.
A repository under test named by a Windows 8.3 short path or through the `/tmp`
mount passes the top-level probe where `cygpath` exists.

A cloud clone made by `env/setup.sh` and a deployed copy the installer cloned
or refreshed pass all three.

The checks cannot separate these states from a clean copy:

| State | Why |
| --- | --- |
| A clean copy at another commit on the same branch | `status` compares against the copy's own `HEAD`; `FAIL manifest.commit` catches it |
| A change confined to a file the copy's ignore rules match, including `.git/info/exclude` and the global excludes file | `status` omits ignored files |
| A mode-only change where `core.fileMode` is `false`, its default on Windows | `status` does not compare modes |
| A clean filter, `.git/info/attributes` entry or other setting in the copy's `.git` that rewrites what `status` compares | nothing reads the copy's `.git` configuration |
| A change to `scripts/verify.sh` or `scripts/session-check.sh` in the copy that removes these checks | the `SessionStart` hook runs both from the copy they check |

The checks report drift in the copy. They do not establish its integrity
against a change made to defeat them.

### The remote main head

After the deployed copy's state, the script reads the copy's full `HEAD` with
`rev-parse --verify -q HEAD`, and the head of `refs/heads/main` on its origin
with `ls-remote -- <URL> refs/heads/main`, the URL read from the copy's
`remote.origin.url`. `ls-remote` runs from `/`, outside the copy, so the copy's
own config, such as `remote.origin.uploadpack`, `core.sshCommand` or a proxy,
does not apply to it; the user's global and system config do. The read runs
under `timeout -k 2 5`, with `GIT_TERMINAL_PROMPT=0`, stdin from `/dev/null`
and stderr discarded, so it adds at most 7 seconds to the run and the origin
URL is never printed. Where `timeout` is absent the read does not run. Both
reads use the `GIT_*`-stripped `git` the copy's other probes use. A head is
read only from a line of 40 or 64 hex digits, a tab and `refs/heads/main`.

| `not read` state | What it establishes |
| --- | --- |
| `timed out after 5s (exit=124)` | The read ran past its bound. |
| `timed out after 5s (exit=137)` | The read ran past its bound, or `git` was killed by `SIGKILL` from outside. |
| `(timeout or env exit=N)`, `N` 125 to 127 | `timeout` or `env` failed to run `git`. |
| `(git exit=N)` | `git ls-remote` failed. The cause is not captured, stderr being discarded: an unreachable host, refused authentication, a missing repository, a TLS error and a relative origin URL, which resolves from `/`, all read the same. |
| `no refs/heads/main line (git exit=0)` | No `refs/heads/main` line of the expected shape was returned. An origin without `main` and one that hides the ref read the same. |
| `git -C <repo> config --get remote.origin.url -> exit=N` | The copy has no readable origin URL; `exit=0 value=empty` where the key holds an empty value. |

The run's other bounded steps, the status probe and `claude plugin list`
among them, are not bounded together; `scripts/session-check.sh`'s 75-second
bound reports a run that exceeds it.

Equal values print a `compare` line. Differing values, and a value that was
not read, print a `NOTE`, which does not set the exit status. The comparison
separates a copy at `main`'s head from one that is not. It does not separate a
difference that touches the delivered files from one that does not, nor an
origin `main` that moved forward from one that was rewound. A `NOTE` line makes
`scripts/session-check.sh` print the `FAIL` and `NOTE` lines instead of the
`fail -> N` tally.

### Git identity

Identity is checked effective from inside the clone, and need not come from git
config. `git config --get` cannot see a role's environment pair at all, so it is
not authoritative about the identity git will write, whether or not the two
happen to agree. `git var` resolves the same precedence git uses at commit
time, so that is what is asserted. The `user.email` read is shown for contrast
only.

No name or email is written into this repository. Five assertions stand in
place of the literals it used to carry:

| Assertion | What it catches |
| --- | --- |
| All four `GIT_AUTHOR_*` and `GIT_COMMITTER_*` variables set and non-empty | The panel supplying no identity |
| `git var` resolving each role to that role's own pair | Git not reading the pair the session was given |
| Author and committer naming one identity | A commit attributed to two people |
| Neither email being `noreply@anthropic.com` | The harness identity taking over |
| Each set email holding the address form | An email that is not in the form of an address |

The harness-default assertion catches a failure that has occurred here. With
the pair absent, `git var` resolves from `/root/.gitconfig`, which holds
`Claude <noreply@anthropic.com>` after every rewrite. The first four are checked
together: a role can be unset and still yield an identity, so the variable
assertions alone miss that case, and a set-but-wrong pair carries no harness
email, so the harness-default assertion alone misses that one.

Deriving the expected identity from the same variables `git var` reads makes
that third assertion narrow: it tests that git honours the pair, not that the
pair is the right one. What the pair is cannot be asserted from inside the
repository without naming a person in it. The harness-default test is what
keeps the set false-negative closed.

Each role variable has three states, not two: an empty variable is not an
absent one. This is the same three-state idiom as the `CLAUDE_CONFIG_DIR` read
above. An empty role-variable name is one cause of exit 128; an absent variable
with an empty `user.name` in config, and no identity resolvable at all, produce
the same exit, so the exit does not identify the state. The script reports the
state from the variable, never from the exit. The state is keyed per role
inside the loop, because `GIT_COMMITTER_IDENT` does not read the AUTHOR
pair, and reporting the AUTHOR pair beside a COMMITTER failure would name
variables that did not cause it.

| Role variable state | `git var GIT_AUTHOR_IDENT` |
| --- | --- |
| absent | falls through to config; exit 0 where config resolves an identity, 128 where it does not |
| `GIT_AUTHOR_EMAIL` set but empty | `Name <>`, exit 0 |
| `GIT_AUTHOR_NAME` set but empty | `fatal: empty ident name`, exit 128 |

The ident is trimmed from `Name <email> <unix-ts> <tz>` to `Name <email>` with
`%`, not `%%`. Git strips `<`, `>` and newlines from both fields before writing
an ident: `a<b>c@example.com` comes back as `abc@example.com`. So exactly one
`>` can appear, but shortest-suffix removal does not depend on that holding. With `%%`, a second `> ` would truncate to a
prefix that can equal the expected identity. The email is read back out of the
trimmed ident with `##*<`, sound for the same reason: no `<` survives inside
either field, so the last one is always the delimiter.

An ident that does not parse to `Name <email>` is a `FAIL` of its own. The email
test and the agreement test are both gated on the parse having succeeded, so an
error string is never compared as if it were an address. Where either role did
not parse, the agreement test prints `not run` and names which role, rather than
finding two identical diagnostic strings and reporting them as one identity.

### The email address form

Each role's `GIT_*_EMAIL` is checked against the address form where it is set
and non-empty. An unset or empty variable is already a `FAIL git <ROLE>
variables` line, and is not checked again.

| State | Line |
| --- | --- |
| The address form | `GIT_<ROLE>_EMAIL address form -> yes` |
| Not the address form | `FAIL git <ROLE> email: expected GIT_<ROLE>_EMAIL to hold one @, ..., actual [<value>] with <causes>` |

The causes are listed together where several hold, in the style of the
assignee check:

| Cause | Test |
| --- | --- |
| `<N> @ signs` | The value holds other than exactly one `@`. No other cause is tested. |
| `an empty local part` | Nothing precedes the `@`. |
| `whitespace, < or > in the local part` | The part before the `@` holds a space, tab, newline, carriage return, vertical tab, form feed, `<` or `>`. |
| `a domain of a single label` | The part after the `@` holds no `.`. |
| `an empty domain label` | A label between dots, or at either end, is empty. |
| `a domain label longer than 63 characters` | A label holds more than 63 characters. |
| `a domain label carrying a character other than an ASCII letter, digit or hyphen` | A label holds a character outside `A-Z`, `a-z`, `0-9` and `-`, spelled out so the locale cannot widen it. |
| `a domain label with a leading or trailing hyphen` | A label starts or ends with `-`. |
| `a check that did not complete (email_causes exit=N)` | The function that tests the form exited non-zero. |

The variable is checked, not the `git var` ident: git strips `<` and `>` from an
ident, so the ident cannot show them. The value is printed through `sanitize`.
The check tests the form, not that the address receives mail or that GitHub
links it to an account. A control character other than whitespace, and a `"`, pass in
the local part.

### The assignee login

`HARNESS_ASSIGNEE` is the GitHub login that `config/CLAUDE.md`'s Issues rules
assign created issues and pull requests to. The assertion runs after the
identity agreement test.

| State | Line |
| --- | --- |
| Unset | `FAIL HARNESS_ASSIGNEE: expected a GitHub login set and non-empty, actual unset` |
| Set but empty | `FAIL HARNESS_ASSIGNEE: expected a GitHub login set and non-empty, actual set but empty` |
| Set, not a login's form | `FAIL HARNESS_ASSIGNEE: expected a GitHub login of at most 39 letters, digits and single hyphens with no leading or trailing hyphen, actual [<value>] with <causes>` |
| Set, a login's form | no `FAIL` line |

The causes are listed together where several hold:

| Cause | Test |
| --- | --- |
| `a character other than a letter, digit or hyphen` | a character outside `A-Z`, `a-z`, `0-9` and `-`, spelled out rather than as a range so the locale cannot widen it |
| `a leading or trailing hyphen` | the value starts or ends with `-` |
| `consecutive hyphens` | the value contains `--` |
| `<N> bytes` | the value is longer than 39 bytes |

The value is printed through `sanitize` on its own `HARNESS_ASSIGNEE ->` line;
a login is not a secret. The assertion tests the login's form, not that the
account exists.

### The signing keys

Both keys are checked, because bootstrap writes both. `docs/environment.md`,
under "Identity", records that the two values read back unchanged across a
rewrite of `/root/.gitconfig`; under "Unresolved" it leaves open what triggers a
rewrite and which component performs it.

The read is effective, not `--global`: repository-local config wins over the
global value bootstrap writes, so reading `--global` would hide a local
override.

Git has no environment override for these two the way it has for identity, which
is why this reads config at all. That is not a claim that `git config --get`
always reports what git will use: with `GIT_CONFIG` set it reads that file alone
while every other git command ignores it, so a wrong value could report clean.
`GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM` and the
`GIT_CONFIG_COUNT`/`KEY_n`/`VALUE_n` triple do not diverge that way, because
every git command honours them: they redirect where config is read without
making this read disagree with what git uses.

The reported value and the verdict are gated on the `rev-parse` probe above
the identity loop.
`git -C <dir> config --get` answers from global scope with exit 0 when git will
not read `<dir>` — not a repository, or dubious ownership — so without that
gate the check would silently test the global value it exists to bypass, while a
repository-local `true` went unreported.

### The hooks path

The delivery is local where the manifest's `local_checkout` is a non-empty
string, and cloud otherwise; the `git hooks delivery ->` line prints which. A
manifest `jq` cannot read is `FAIL manifest.local_checkout`, and the run takes
cloud delivery.
`scripts/bootstrap.sh` writes no `local_checkout`, and every
`scripts/install-local.sh` run writes one, so the field does not separate a
local install made before the triple from one made after it. Both read as local.

Under local delivery, two checks run first:

| Check | Passes where | Otherwise |
| --- | --- | --- |
| `git config --global --get-all core.hooksPath` | No value resolves through `canon_path` to `<repo>/git-hooks`, and the read exits 0 or 1 | `FAIL global core.hooksPath` |
| `env.GIT_CONFIG_COUNT`, `env.GIT_CONFIG_KEY_0` and `env.GIT_CONFIG_VALUE_0` in the live `settings.json` | They read `1`, `core.hooksPath`, and a value resolving through `canon_path` to `<repo>/git-hooks` | `FAIL settings git hooks triple` |

The triple's `jq` line prints its three values where they pass. Otherwise it
and the `FAIL` line print the expected values, and for each of the three keys
`as expected`, `differs` or `absent`, or the state of a live file that is not one
readable JSON object.

Every git command after them, the commit checks included, runs with the
triple's three values from the live file in its environment where all three are
present, and with the three variables unset otherwise. The values come from the
file, not from `verify.sh`'s own environment, so the checks show what a session
started now reads. Under cloud delivery the git commands run with the
environment `verify.sh` has.

The effective `core.hooksPath` is read inside the repository under test, gated
on the same `rev-parse` probe, and compared with `<repo>/git-hooks` through
`canon_path`. A relative value resolves against the directory `verify.sh` runs
in. The read line prints the value and its canonical form where they match, and
`differs, not shown` where they do not. With no value to compare, it prints
`unset (git exit=1)`, `unreadable (git exit=N)`, `present with empty value`, or
`repo unreadable`. Under local delivery it names the triple it ran under, or
that the live file carries none, and while the triple fails a match reads
`as expected, not shown`. Anything but a match is `FAIL core.hooksPath`.

The read is effective, not `--global`, as for the signing keys. It does not
show what another repository reads: in the cloud, a repository whose own config
sets `core.hooksPath` overrides the global value there, and
`scripts/session-check.sh` prints that per repository.

### The commit-msg hook check

`verify.sh` makes a repository in a `mktemp -d` directory and commits through
whatever `core.hooksPath` git resolves there, with no override beyond the
triple "The hooks path" sets out. Each git command
runs with the repository-redirecting `GIT_*` variables unset, under the 10-second
`timeout` the status read uses where `timeout` exists, and with
`-c user.name=verify.sh -c user.email=verify@example.com -c commit.gpgsign=false`,
which a role's environment pair still outranks.

| Case | Message | Passes where |
| --- | --- | --- |
| `a message carrying a Co-Authored-By: Claude trailer` | `verify.sh rejected case`, a blank line, and `Co-Authored-By: Claude <noreply@anthropic.com>` | `git commit --allow-empty -F` exits non-zero and its stderr carries `harness commit-msg: matched line ->` |
| `a clean message` | `verify.sh clean case` | `git commit --allow-empty -F` exits 0 |
| `a repository's own pre-commit hook exiting 1` | `verify.sh forwarding case`, after `verify.sh` writes an executable `.git/hooks/pre-commit` that prints `verify.sh: the repository's own pre-commit hook ran` and exits 1 | `git commit --allow-empty -F` exits non-zero and its stderr carries that line |
| `a repository whose own core.hooksPath names its pre-commit hook exiting 1` | `verify.sh local hooks path case`, after `verify.sh` writes an executable `.githooks/pre-commit` that prints `verify.sh: the pre-commit hook in the repository's own core.hooksPath ran` and exits 1, and sets the repository's local `core.hooksPath` to `.githooks` | `git commit --allow-empty -F` exits non-zero and its stderr carries that line, not the previous case's |

Each case prints
`git commit through the effective core.hooksPath, <case> -> exit=N [<line>]`,
the line being the first stderr line carrying the case's marker, else the first
carrying `harness `, else the first stderr line, cut to 120 bytes. While the
triple under "The hooks path" fails, `<line>` is
`output not shown while the GIT_CONFIG_* triple fails`, in every case and for a
failed setup. Otherwise it is
`output not shown while core.hooksPath is not confirmed` where the read above
found no match, where `git init` fails, and where the temporary repository
resolves another value than the repository under test. The exit code is printed
in each case. A failing case is `FAIL commit-msg hook, <case>` for the first two
and `FAIL hook forwarding, <case>` for the last two. The fourth case's value is
relative, so it also tests that forwarding resolves it against the hook's
working directory. In the cloud the repository's value overrides the global one
and git runs `.githooks/pre-commit` directly, so the case passes without
forwarding. Where `mktemp -d`, `git init`, `git add`, a hook write or the
`git config` write fails, the cases after it print `not run` with that cause and
fail. The directory is then removed, and
`rm -rf <temporary repository> -> exit=N` printed; a non-zero exit is
`FAIL commit-msg hook cleanup`.

The check tests that a commit through the effective configuration is refused
on the pattern, allowed without it, and stopped by the repository's own
`pre-commit`, from its common dir and from its own `core.hooksPath`. It does
not test any other hook name, or the hook files' mode in the deployed copy. It
adds a `git init`, a `git add`, a `git config` and four commits to the run,
which `scripts/session-check.sh` bounds at 75 seconds in all. An earlier
scratch install on Windows ran the whole of `verify.sh` in about 8 seconds. On
the machine the `core.hooksPath` lookup timings above come from, a scratch
install ran it in about 40 seconds, against about 35 seconds for the tree
before the lookup and the fourth case.

| Run of the whole script | `49cc2ac` | Later revision |
| --- | --- | --- |
| Seconds on one Windows machine, four back-to-back pairs, 2026-12-23 | 29.5, 28.2, 32.6, 30.6 | 23.9, 24.2, 23.9, 23.4 at `467c825` |
| Processes in a Linux cloud container, counted with `strace`, 2026-12-22 | 1,238 | 817 at `4496f43` |

Other load on that Windows machine moves the times, so they compare only within
a pair: another set took 36.9 to 47.2 seconds at `49cc2ac`.

## scripts/session-check.sh

Reports what a session starts with. Run by the `SessionStart` hook
`config/settings.json` registers, and by hand. It exits 0 in every case, so a
failed check never blocks session startup.

`REPO` reads `${HARNESS_DIR:-/opt/my-harness-wrapper}`, the same default
`scripts/verify.sh` reads, so both report on the delivered copy. The hook
resolves the script's own path the same way.

The script reads `local_checkout` from the manifest in
`${CLAUDE_CONFIG_DIR-$HOME/.claude}`, converted with `cygpath -u` where
`cygpath` exists. A non-empty string takes the local branch; an absent field,
manifest or `jq` takes the cloud branch, whose output is the script's output
before the local branch existed. The read prints nothing in the cloud branch.

| Branch | Log | Lines before the `verify.sh` block |
| --- | --- | --- |
| Cloud | `/home/user/session-check.log` | The boot-time comparison and, per directory under `/home/user`, its branch line and its `core.hooksPath` line, as the table below sets out. |
| Local | `session-check.log` in the config directory | `jq -r .local_checkout <manifest> -> <path>`, `test -f <install log> -> yes/no`, and, where it exists, `stat -c %y <install log> -> <mtime>` and `tail -n 1 <install log> -> fails -> N`, then the working directory's `core.hooksPath` line. No line names `/home/user`. The path and the log line pass through the control-byte replacement. |

Each line goes to stdout and is appended to the log. A
failed append is discarded, so an unwritable log does not change the output.
The log's own state is tested once at the start and printed as
`append to <path> -> appendable` or `not appendable`, so a later reader of a
truncated log can tell that the writes were failing rather than that the
session was quiet.

| Line | What it reports |
| --- | --- |
| `session-check -> exit=N value=...` | When the run started, and `date`'s own exit status. |
| `uptime -s` and `stat -c %y` on the boot log | The two values behind the boot-time comparison. |
| `test -f <boot log> -> yes/no` | Whether the boot log is at the path this script reads. |
| `log mtime >= boot time -> yes/no` | Whether the boot log's mtime is at or after the boot time. `docs/runbook.md`, under "Reading the session-start check", carries what each value does and does not establish. |
| `snapshot state -> undetermined, log epoch [...] boot epoch [...]` | Either epoch was missing or non-numeric. Both values are printed. |
| `snapshot state -> undetermined, ... absent` | The boot log is not at the path this script reads, so neither epoch exists. |
| `git -C <dir> rev-parse --abbrev-ref HEAD, --short HEAD` | One line per directory under `/home/user`, with its branch and short HEAD. |
| `git -C <dir> config --show-origin --get core.hooksPath -> exit=N value=[<origin> <value>]` | The effective `core.hooksPath` and the file that sets it: in the cloud, after each repository's branch line; locally, for the working directory, after the install log lines. Exit 1 means unset. In the cloud, a value whose origin is the repository's own config overrides the harness's. Locally, the origin `command line:` is the triple, which outranks the repository's own value; a run outside a session reads no triple. Tabs and control bytes are replaced. No verdict is printed. |
| `ls -d /home/user/*/ -> none` | No directory was found under `/home/user`. |
| `git -C <dir> rev-parse --git-dir -> exit=N` | A directory git would not read. The exit code stands in place of a reason: git also refuses a real repository over dubious ownership. |
| `verify.sh FAIL ...`, `verify.sh NOTE ...` | Every `FAIL` and `NOTE` line it printed. |
| `verify.sh -> fail -> N ...` | Its tally, where it printed no `FAIL` or `NOTE` line. |
| `verify.sh -> no 'fail ->' line ...` | It printed neither. The line states the file's total line count and how many follow, capped at `SESSION_CHECK_OUT_LINE_CAP`. |
| `verify.sh \| ...` | Those lines, one each. |
| `test -f <verify.sh> -> yes/no` | Whether `scripts/verify.sh` is at the path this script reads. |
| `verify.sh -> not run, ... absent` | `scripts/verify.sh` is not at the path this script reads. |
| `verify.sh -> timed out ...` | The inner bound elapsed and the process group was killed. |
| `mktemp -> empty, verify.sh not run` | No temporary file could be made for the output, so the check was skipped. |
| `NOTE hidden character U+<code point> at <path>:<line>`, `NOTE zero-width character U+<code point> at <path>:<line>` | A block-class or a warn-class character in a scanned instruction file. "The hidden-character scan" below sets out what one line covers. |
| `NOTE hidden-character scan stopped at the cap of ...` | The scan stopped at 200 files, at 5 MiB, at 50 `NOTE` lines or at its time bound. The line names the cap. For the file and byte caps it also names the first file not scanned and how many of the listed files were scanned, and for the `NOTE` cap the file it stopped in. |
| `hidden-character scan <top> -> git ls-files exit=N files=N bytes=N notes=N` | The scan ran in the repository whose top directory is `<top>`: `git ls-files`' exit status, the files and bytes scanned, and the `NOTE` lines printed for characters. |
| `git -C <dir> rev-parse --show-toplevel -> exit=N, hidden-character scan not run` | Git names no work tree for the working directory, so nothing was scanned. |
| `hidden-character scan -> not run, ...` | The scanner, the pattern file, a file size or a line count could not be read. The line names which. |
| `read <harness>/config/deslop-please.pins -> url=[...] rev=[...] indexers=[...]` and the lines after it | The `deslop-please` install's state, as "The deslop-please lines" below sets out. |

An absent `/home/user/bootstrap.log`, an absent `scripts/verify.sh`, and a
directory git would not read each produce a line naming the path or the
predicate rather than a conclusion about why.

The boot-time comparison needs both epochs. Each is tested on its own, because
testing them joined lets one empty value pass while the other supplies the
digits, and the comparison then runs against an empty operand and reads `no`.
Either one missing or non-numeric reports undetermined instead,
with both values printed.

The boot epoch is computed only where `uptime -s` exited 0, so output from a
failed call cannot reach the comparison.

The echoed `verify.sh` output is capped at `SESSION_CHECK_OUT_LINE_CAP` lines,
40 by default. The line above it states the file's total and how many follow.
The two agree on every input but one: a file whose last bytes are NUL with no
trailing newline. `grep -a -c ''` counts that remainder as a line while `read`
drops the NUL bytes, leaves the variable empty and stops, so the header reads
one higher than the number of lines that follow. That is a known gap. Every line is read from the file rather than from a
captured variable, because a command substitution strips trailing newlines,
which counts an empty output as one line and drops trailing blank lines.

`/home/user/session-check.log` is appended to on every session start and is
never rotated.

Every `grep` reading that file passes `-a`, for the reason `env/setup.sh`'s
version line needs it: without it a NUL byte anywhere makes GNU grep treat the
whole file as binary. On such a file `-q` still matches while the retrieval
prints nothing, so the `FAIL` and `NOTE` branch emits nothing and the tally is
not found, and `grep -c ''` counts one line more than the file holds.

A NUL byte inside a line is still dropped rather than replaced. Each line is
read into a shell variable, which cannot hold one, so the control-byte
replacement never sees it and its guarantee that an observation is altered
visibly does not reach that byte.

### The deslop-please lines

In both branches, after the branch lines and before the `verify.sh` block, the
script reports the facts `scripts/deslop-install.sh` checks. These lines are
informational: none starts with `FAIL` or `NOTE`, and none changes the exit
status. Each value passes through the control-byte replacement.

| Line | What it reports |
| --- | --- |
| `read <REPO>/config/deslop-please.pins -> url=[...] rev=[...] indexers=[...]` | The pins read from the harness copy, as `scripts/deslop-install.sh` reads them. An absent file prints empty values. |
| `command -v deslop-please -> <path>/none` | Where the tool resolves. |
| `cargo install --list -> exit=N line=[...]` | Run from `/` under `timeout -k 2 10` where `cargo` resolves: its exit status and its last line beginning `deslop-please v`, or an empty one. |
| `cargo install --list -> not run, no cargo` | `cargo` does not resolve. |
| `cargo install --list names <url>?rev=<sha> -> yes/no` | Whether that line contains `(<url>?rev=<sha>#`. It reads `no` where the pins carry no `url` or no `rev`. |
| `<bin> --version -> exit=N value=[...]` | One line per `indexer` whose binary resolves: run from `/` under `timeout -k 2 10`, its exit status and the first line it printed. |
| `command -v <bin> -> none` | An indexer whose binary does not resolve. |
| `indexer name [<bin>] matches ^[a-z0-9._-]+$ -> no` | An indexer name outside that form, which is neither looked up nor run. |

`<bin>` is the `indexer` value with its scope and version removed. A tool built
from crates.io lists no `?rev=`, so its list line reads `no`.

On native Windows, where `uname -s` starts with `MINGW`, `MSYS` or `CYGWIN`,
these lines replace every line after the pins line:

| Line | What it reports |
| --- | --- |
| `uname -s -> <value>, native Windows: the deslop pass takes the container path, scripts/deslop-run.sh` | The host and the path the pass takes. |
| `docker info -> exit=N` | Run from `/` under `timeout -k 2 10` where `docker` resolves: its exit status. |
| `command -v docker -> none` | `docker` does not resolve. |

### The verify.sh bound

The inner bound is strictly shorter than the hook's timeout, so the script
reports a timeout rather than being killed mid-report, provided the steps before
`verify.sh` take under 10 seconds. The steps before `verify.sh` are not bounded.
Where they take longer, Claude Code ends the hook before the timeout line, and
the output stops at the last line printed.
`SESSION_CHECK_VERIFY_TIMEOUT` defaults to 75 seconds and
`SESSION_CHECK_VERIFY_KILL_AFTER` to 5, against the hook's 90.

`timeout` runs without `--foreground`, so it places the child in its own process
group and signals that group.

`timeout -k` escalates to `SIGKILL` only while the process it waits on is still
alive. A grandchild ignoring `SIGTERM` outlives a direct child that does not:
`bash scripts/verify.sh` exits on the signal, `timeout` returns 124 at once, and
the grandchild is never killed. The script therefore kills the process group
itself once `timeout` returns.

`verify.sh`'s output is captured to a file rather than through a command
substitution, because a surviving grandchild holds the substitution's pipe open
and the read blocks after `timeout` has exited.

Without the group kill a `SIGTERM`-ignoring grandchild outlives the check and
the script does not return. With it the script returns at the inner bound and no
such process remains.

### The hidden-character scan

The function `hidden_notes` runs after the `verify.sh` block, so a slow scan
cannot cost the `verify.sh` report. It scans the repository that holds the
working directory, from that repository's top directory. It never changes the
exit status and prints no `FAIL` line.

`bounded_hidden_notes` runs it as `bash <the script> hidden-notes` under
`timeout -k 2`, for 85 seconds less the seconds the script has already run, and
1 second at least, against the hook's 90. `SESSION_CHECK_HIDDEN_TIMEOUT`
replaces that duration. Where `timeout` exits non-zero, one `NOTE` names the
bound and the exit status; the lines the scan had printed stay.

| Scanned | Pathspec |
| --- | --- |
| `CLAUDE.md` and `AGENTS.md` at any depth | `**/CLAUDE.md`, `**/AGENTS.md` |
| Markdown files under the top-level `.claude/` | `.claude/**/*.md` |
| The top-level `.mcp.json` | `.mcp.json` |

`git ls-files --cached --others --exclude-standard` lists the files, so a file
git ignores and anything under `.git/` is not scanned. The call passes
`-c core.fsmonitor=false`, since `git ls-files` otherwise runs the command a
repository's `core.fsmonitor` names. A tracked file is
scanned whether or not an ignore rule matches it. A submodule's files are not
listed. A symbolic link is followed. Where `git rev-parse --show-toplevel`
fails, as it does outside a git repository, in a bare repository and in a
repository git refuses over its ownership, nothing is scanned and one line
states git's exit status.

The files are taken in the order git lists them, untracked files first, each
group sorted by path. The scan stops before the 201st file, or before the first
file that would take the total past 5,242,880 bytes, and prints one `NOTE`
naming the cap. A file is scanned whole or not at all.

The scanner is `hidden_scan` of `git-hooks/lib/hidden-chars.sh` with the
classes of `git-hooks/lib/hidden-chars.tsv`, both read from beside the script's
own directory, as `scripts/attribution-guard.sh` reads them. Both classes give
a `NOTE`: `hidden character` for the block class and `zero-width character` for
the warn class.

One `NOTE` covers one distinct character in one file and names the line of its
first occurrence in that file. A second occurrence of that character in the
same file prints nothing more. The scan stops at 50 such lines with one `NOTE`
naming that cap and the file it stopped in.

`clean` replaces each control byte and each byte from 0x7F up in a printed
path with `?`, so a path prints no hidden character and a non-ASCII name
prints as `?` bytes.

Each `hidden_scan` call reads every taken file not yet settled, joined by
`grep -a -h ''`, which ends each file's last line with a newline. The first
row it prints names the lowest line, and the per-file line counts of
`grep -a -c -h ''` place that line in a file. The rows that fall in that file
become its `NOTE` lines, and the next call starts at the file after it. The
scan therefore makes one call more than the number of files that hold a
character, and one call fewer where the last taken file holds one: one call for
a repository with none, however many files it has.

Measured in Git Bash on Windows 11 at the commit that adds this paragraph, with
200 one-line `AGENTS.md` files scanned: 1.6 to 1.7 s with no character, and 2.0 s
with U+202E in one file, for `bash scripts/session-check.sh hidden-notes`.

| Not reported | Why |
| --- | --- |
| A character outside the classes, such as U+200E, U+200F or U+FEFF | The pattern file holds no row for it. |
| A character in a file name | Only file contents are scanned. |
| A character in a file past a cap, or a character after the 50th `NOTE` | The scan stopped before it. |
| An instruction file under another name, such as `CLAUDE.local.md`, `claude.md`, a nested `.claude/` or a nested `.mcp.json` | No pathspec names it, and the pathspecs match case. |
| A file of a nested repository or a submodule | `git ls-files` does not list it. |
| Whether the `git ls-files` listing was complete | `exit=N` on the summary line is its only report; `files=0` with `exit=0` means no listed file matched. |

### The SessionStart hook

`config/settings.json` registers it with matcher `startup`. The command resolves
the script under `${HARNESS_DIR:-/opt/my-harness-wrapper}`, and guards on its
presence with `if`, not with `&&` and `||`, which would
print the absent-file line when the script exists and fails. The `else` branch
prints `test -f <path> -> no`, so a session where delivery never happened is
distinguishable from one where the check ran and found nothing wrong. Every
session carries the hook, whatever it has attached.

## scripts/attribution-guard.sh

Blocks a pull request, issue, comment, review or review reply body, the message
of a commit made on GitHub through a GitHub tool or `gh`, or the text of a
release, gist or discussion written through `gh`, carrying a Claude Code
attribution line, and reports one that a pull request create call
returns. Run by the `PreToolUse` and `PostToolUse` hooks `config/settings.json`
registers, which pass the hook input to it on stdin as JSON. The `PreToolUse`
hook matches these tool names exactly. The same texts are also checked for the
hidden-character classes, as described under "The hidden-character check".

| Tool | Writes |
| --- | --- |
| `Bash` | Any command; the guard scans only the writes the table below names. |
| `mcp__github__create_pull_request`, `mcp__github__update_pull_request` | A pull request description. |
| `mcp__github__issue_write` | An issue. |
| `mcp__github__add_issue_comment`, `mcp__github__update_issue_comment` | An issue or pull request conversation comment. |
| `mcp__github__add_reply_to_pull_request_comment` | A reply to a pull request review comment. |
| `mcp__github__pull_request_review_write` | A pull request review body. |
| `mcp__github__add_comment_to_pending_review` | A comment in a pending pull request review. |
| `mcp__github__push_files`, `mcp__github__create_or_update_file`, `mcp__github__delete_file` | A commit on GitHub, with its message. |
| `mcp__github__merge_pull_request` | A merge commit, with its title and message. |
| `mcp__github__enable_pr_auto_merge` | A merge that GitHub makes later. Whether its input carries a commit message is not verified. |

The `PostToolUse` hook matches `mcp__github__create_pull_request` only. Every
comment and reply path measured stores the footer with the comment;
`docs/environment.md` records the measurements under "The footer on comments,
reviews and replies".

An input whose `hook_event_name` is `PostToolUse` takes the path under
"The PostToolUse path" below. Any other input, one with no `hook_event_name`
among them, takes the `PreToolUse` path this table describes.

| `tool_name` | What is scanned |
| --- | --- |
| `Bash` | The command, and every file it passes as a body, where the command holds a write "The `gh` writes" below lists. Any other command is left alone. |
| `mcp__github__push_files`, `mcp__github__create_or_update_file`, `mcp__github__delete_file`, `mcp__github__merge_pull_request`, `mcp__github__enable_pr_auto_merge` | Every string in `tool_input`, at any depth, except file contents: a `content` key at the top level and in each object of a `files` array. A document whose contents quote the footer stays writable. An input carrying no message, as `enable_pr_auto_merge`'s may, passes. |
| Anything else | Every string in `tool_input`, at any depth. |

A body file is taken from these token forms: `--body-file <path>`,
`--body-file=<path>`, the same two forms of `--notes-file`,
`-F <name>=@<path>`, `-iF <name>=@<path>` and `--field <name>=@<path>` for any
field name, `-F<name>=@<path>` and `--field=<name>=@<path>` among their
spellings, `body=@<path>` after any flag spelling, and `--input <path>` or
`--input=<path>`, the file `gh api` sends as the request body. An `--input` file
is scanned as raw text and, where `jq` parses it as JSON, also as every string
value it holds, decoded, as `jq -r '.. | strings'` returns them, so a trailer
written as `\n` inside a JSON string starts a line. A leading UTF-8 byte order
mark is removed before the decoded scan. An `--input` file over 1 MiB, or one
whose first non-blank character is `{` or `[` and that `jq` cannot parse,
exits 2 with
`attribution-guard: --input file <path> <cause>, so the body was not checked.`
on stderr. Any other `--input` file `jq` cannot parse is scanned as raw text
only.

In a command that runs one of the `gh pr`, `gh issue`, `gh release` or
`gh discussion` writes, `-F` is the short form of `--body-file` or
`--notes-file`, and the argument after it is taken as a body file in three
spellings: `-F <path>`, `-F=<path>` and `-F<path>`. Lower-case short flags may
stand before the `F`, as in `-dF <path>`. `gh` 2.101.0
accepts all three on both `gh pr` commands, and accepts `-F` clustered behind
another short flag on `gh pr create`, as in `-dF<path>`. `gh` 2.63.2 opens the
named file as the body for all three spellings on each of the three `gh issue`
commands. `gh` 2.89.0 lists `-b, --body` and `-F, --body-file` for both
`gh pr comment` and `gh pr review`. A `-F` token is recognised only at the start
of the command or after whitespace. One run of surrounding quotes is stripped from the path. A
path that is not a readable regular file is skipped. The first mebibyte of the
file is scanned.

The match is case-insensitive, against the pattern in
`git-hooks/lib/attribution.ere`, which the `commit-msg` hook also reads; "The
message check" under "git-hooks/" lists its alternatives. The guard finds the
file from its own path, `${BASH_SOURCE[0]}`, as
`../git-hooks/lib/attribution.ere`, and removes one trailing carriage return.
Before matching, every carriage return in the scanned text becomes a line
feed, so a line after a bare carriage return is matched as a line.
The write check and the scan pipe the text into a `grep` that reads all of
its input, so no stage before it is cut off and each gives the same result at
any input size. The scan keeps the first matched line. A pipeline exit above 1
fails closed with the pattern failure.

| Outcome | Exit | Output |
| --- | --- | --- |
| A line matched | 2 | The matched line and the instruction to remove it, on stderr. |
| The pattern file absent, empty or more than one line, or `grep` exiting above 1, where a body would be scanned | 2 | `attribution-guard: <cause>, so the body was not checked.` and the instruction to restore the file, on stderr. |
| A block-class character | 2 | `attribution-guard: hidden character -> <code point> on line <n>` and `attribution-guard: remove that character from the body, then retry.`, on stderr. |
| `git-hooks/lib/hidden-chars.sh` unreadable, where a body would be scanned | 2 | `attribution-guard: <path> could not be read, so the body was not checked.` and `attribution-guard: restore <path> from the harness repository, then retry.`, on stderr. |
| The scan of `git-hooks/lib/hidden-chars.tsv` fails: the file is absent, unreadable, empty or malformed, or `grep` or `awk` fails, where a body would be scanned | 2 | `attribution-guard: <path> could not be applied, so the body was not checked.` and the instruction to restore the file, on stderr. |
| A warn-class character, and no block-class character or matched line | 0 | One JSON object on stdout, described under "The hidden-character check". |
| Nothing matched, and no warn-class character | 0 | None. |
| Input that is not a JSON object, carries no `tool_name`, or arrives with no `jq` on `PATH` | 0 | None. |

A matched line goes to stderr through the same control-byte replacement
`scripts/verify.sh` uses, so a body carrying ESC or CR cannot rewrite the line
an operator reads. The line printed is a line of the body or of a body file, so
a body file the command names by mistake can put one of its lines in front of
the session.

### The `gh` writes

| Command | Counts as a write |
| --- | --- |
| `gh pr` | `create`, `new`, `edit`, `comment`, `review`, `close`, `reopen`, `merge` and `revert` |
| `gh issue` | `create`, `new`, `edit`, `comment`, `close` and `reopen` |
| `gh release` | `create`, `new` and `edit` |
| `gh gist` | `create`, `new` and `edit`; only the command's own text is scanned |
| `gh discussion` | `create`, `new`, `edit` and `comment` |
| `gh api` with `/pulls` or `/issues` in the command | always |
| `gh api` with `/contents/`, `/git/commits`, `/merges`, `/commits/<sha>/comments`, `repos/<owner>/<repo>/comments/<id>` or `graphql` in the command | where a `gh api` call carries `-X` or `--method` with `POST`, `PUT`, `PATCH` or `DELETE`, or `-f`, `-F`, `--field`, `--raw-field` or `--input` |

The program is `gh` or `gh.exe`, bare or at the end of a path, quoted or not.
For every group but `gh gist` and `gh api`, `-R <repo>` or `--repo <repo>` may
stand before the group or the subcommand. A `gh api` call ends at a `|`, `;`,
`&` or newline outside quotes and substitutions.

A backslash at the end of a line, before LF or CRLF, joins that line to the next
in the text the write check and the file names are read from. `awk` joins the
lines, and where it fails, the command is read as written. The body is always
scanned in the command as written.

The guard unsets every variable it assigns before its first assignment, so a
variable of the same name inherited as exported does not reach the programs it
starts, where a value over 128 KiB would stop them on Linux.

This scope keeps documentation quoting the footer writable. A `grep` for the
footer text, a `gh issue list` searching for it, and a `gh api` read of
an address in the table's last row are no writes, and are not scanned.
These reads are scanned like a write, so one whose command carries the pattern
is blocked:

| Read | Why |
| --- | --- |
| A `gh api` read against a `/pulls` or `/issues` endpoint | The path alone makes it a write. |
| `gh api .../contents/... -X GET -f ref=main \| grep '<footer>'` | Any `-f` makes it a write. |
| A GraphQL query sent with a method or field flag | The flag makes it a write, whether the text is a query or a mutation. |
| A `gh api` read of an address in that row whose line ends in two backslashes, before a line that holds a field flag | The line's last backslash is taken for a continuation. |

### The paths not scanned

These paths reach a body, a commit message or the text of a release or gist
without being scanned. Each is accepted, not handled.

| Path | Why it is missed |
| --- | --- |
| `--body "$(cat notes.md)"`, or any other shell substitution | The hook receives the command before the shell expands it, so the body text is not in what it reads. |
| `curl`, `wget` or a script posting to `/repos/<owner>/<repo>/pulls` or `/issues` | None of `gh pr`, `gh issue` or `gh api` appears in the command, so the command is not classified as a write. |
| `gh api` with `/releases` or `/gists`, as in `gh api repos/<owner>/<repo>/releases -f body=...` | Neither address is among the writes. |
| The file `gh gist create <file>` or `gh gist edit --add <file>` uploads | It is file content, which the guard leaves alone in every tool. |
| A subcommand word split in its middle, as in `cre\`, a newline, `ate` | A joined line gets a space where the backslash stood. |
| A `gh api` write to an address in the last row of "The `gh` writes" whose flag is in quotes, as in `'-f'`, or follows a `$'...'` string that holds an escaped apostrophe | The flag is not recognised, so the call reads as a read. |
| Where `awk` fails, a write to one of those addresses whose first flag starts a continued line | The lines are not joined, so the call ends before the flag. |
| A body-file path carrying a space | The path is read up to the first space, and the truncated path is then skipped as unreadable. |
| A body file past its first mebibyte | Only the first mebibyte is read. |
| A `Co-Authored-By:` or `Claude-Session:` trailer written inside a one-line command, as in `--body $'x\n\nCo-Authored-By: ...'` | The trailer alternatives are anchored at a line start, and the command text carries `\n` literally, so the trailer starts no line. |
| A line of about 80,000 repeats of `gh -R` or `gh api` | The hook ran 12.7 and 17.2 seconds, past its 10-second timeout, on Linux with GNU grep 3.1 and the searches forced into `C.UTF-8`. In the guard, the searches for a subcommand and for an address of the last row of "The `gh` writes" run in `LC_ALL=C`, anchored at the start of a line. Those for `gh api`, `/pulls` and `/issues` run in the caller's locale. |
| A body read from standard input, `-F -`, `--body-file -` or `--input -` | The path `-` is not a regular file, so it is skipped. |
| A body-file path carrying a variable, a `~` or another shell expansion | The hook receives the command before the shell expands it, so the path is read literally and skipped where no such file exists. |
| A relative body-file path after a `cd` in the same command | The path is resolved against the hook's working directory, not the directory the command changes to. |
| An issue created or edited through any tool but `mcp__github__issue_write` and `Bash` | The `PreToolUse` matcher names no other issue tool, so the guard does not run. |
| A footer added to a pull request description after the tool call | The `PreToolUse` path sees the tool call, and the footer is not in it. The `PostToolUse` path covers the create call. `docs/environment.md` records the footer under "What the harness supplies regardless". |

Nothing is printed when the guard is inert — `jq` absent, or the script absent
from the path the hook names — so a session cannot tell an inert guard from one
that found nothing. `scripts/verify.sh` is what separates them.

### The cloud reply footer

Where `CLAUDE_CODE_REMOTE` is `true` and the tool is
`mcp__github__add_issue_comment` or
`mcp__github__add_reply_to_pull_request_comment`, the guard removes the
`body`'s last non-empty line before the scan where that line, apart from
trailing whitespace, is `_Generated by [Claude Code](https://claude.ai/code)_`
and the line before it is empty, or is `---` that is the first line or follows
an empty line, or there is no line before it. Every other line of the body,
and every other string of the input, is scanned as before.
Any process that sets `CLAUDE_CODE_REMOTE=true` gets the exception.

Where `CLAUDE_CODE_REMOTE` is `true` and the guard blocks a body on any tool
it scans on a matched line carrying `Generated with` or `Generated by`, stderr
carries
`attribution-guard: in a cloud session the posting path adds the footer itself, so send the body without that footer, then retry.`

### The hidden-character check

`scan` checks each text it scans for the block and warn classes of
`git-hooks/lib/hidden-chars.tsv`, before the attribution pattern runs on that
text. The texts are the ones the attribution pattern scans:

| Text | Source |
| --- | --- |
| The command of a `gh` write | The `Bash` command, when the write check passes. |
| Each body file | The first mebibyte of the file. |
| Decoded `--input` strings | The strings of an `--input` file's JSON, decoded. |
| Scanned `tool_input` strings | The `tool_input` strings the attribution pattern scans for that tool. |

`scan` receives each text twice, from two runs of the command that produces it.
Its standard input carries the produced bytes, which it pipes through
`hidden_swap` into `hidden_scan`. Its argument carries the same bytes through
`LC_ALL=C tr -d '\000'`, as a shell variable, and the attribution pattern is
matched against that argument. A text carrying both a hidden character and an
attribution line reports the hidden character.

A `U+0001` in a text is in neither class. It is not reported, it prints nothing
on stderr, and it does not change the exit status. It stays in the text the
attribution pattern is matched against, so `Co-Authored`, `U+0001` and `-By:
Claude` on one line match no alternative, and `Co-Authored-By: Claude` followed
by `U+0001` is matched. A NUL is removed from the text the attribution pattern
is matched against, and the hidden-character check blocks that text first.

A block-class character blocks the write with exit 2. The line number counts the
lines of the scanned text. For a `Bash` command or a body file, that is a line
of the command or of the file. For the decoded strings of an `--input` file and
for an MCP tool, the scanned text is every scanned string, one per line. A
string holding a line feed takes several counted lines, so the number is not the
line within the body where another string precedes the body.

A warn-class character does not block. The guard exits 0 and writes one JSON
object on stdout:

`{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"..."}}`

The `additionalContext` value holds one sentence for each distinct code point
and line, in the form `attribution-guard: zero-width character <code point> on
line <n> of the body; it was sent as written.`, joined by spaces. Each sentence
says "of the body" whatever text it reports. The `additionalContext` field is
the one Claude Code's hooks reference gives for `PreToolUse` as a "String added
to Claude's context alongside the tool result" (https://code.claude.com/docs/en/hooks,
"PreToolUse decision control", read on 2026-11-23).

### The PostToolUse path

It acts only on `mcp__github__create_pull_request`. Any other `tool_name` exits
0, the issue tool among them, so an issue create has no `PostToolUse` path. This
path applies no hidden-character check.

The first row that fits decides the outcome.

| Input | Exit | Output |
| --- | --- | --- |
| Hook input over 1 MiB | 2 | That the input was not checked, and the instruction to resend the description unchanged through `mcp__github__update_pull_request`, on stderr. |
| A string field named `body` in `tool_response`, at any depth, matching the pattern above | 2 | The matched text, and the same instruction, on stderr. |
| One or more string fields named `body`, none matching | 0 | None. |
| `tool_response` an object whose `isError` is `true`, or whose `error` is a non-empty string or object | 0 | None. |
| Anything else | 2 | That no string field named `body` was found, and the same instruction, on stderr. |

The depth search covers `tool_response` itself and every string in it that
parses as JSON, one level deep, so a `body` inside a JSON-encoded text content
block is found. Every carriage return in the bodies becomes a line feed before
matching.

The instruction line is
`attribution-guard: resend the description this create call sent, unchanged, through mcp__github__update_pull_request.`

These gaps are accepted, not handled.

| Gap | Effect |
| --- | --- |
| A failure reported in any shape other than the two the table names | Read as a successful create with no `body`, so it draws the instruction. |
| A `body` that is `null`, as for a pull request with an empty description | Not a string field, so it draws the instruction. |
| A `body` inside a string that is JSON-encoded twice | Not found, so it draws the instruction. |
| A footer added after the create call returns | Not in the response, so the guard does not see it. |
| `jq` absent | The guard exits 0 before reading the event, as on the `PreToolUse` path. |

Exit 2 on `PostToolUse` does not undo the create. It puts the stderr text in
front of the session after the call has run.

### The denial log rules

Each exit 2 writes one line through `denial_log`, with `hook`
`attribution-guard` and one of these rules:

| `rule` | Denial | `matched` |
| --- | --- | --- |
| `unchecked` | The pattern or the hidden-character files cannot be used, or `grep` failed. | The harness file's path. |
| `undecoded` | An `--input` file over 1 MiB, or one `jq` cannot parse. | The `--input` path. |
| `attribution` | An attribution line. | `command`, `tool_input` or the body file's path. |
| `resend` | A create response that was unchecked or carries an attribution line. | `tool_response`. |
| `hidden-char` | A block-class hidden character. | `command`, `tool_input` or the body file's path. |

### The verify.sh assertion

Both assertions run the live command with the `HARNESS_DIR` a hook process
would receive: the live `settings.json`'s `env.HARNESS_DIR` where it is a
string, and unset otherwise, whatever the caller's own `HARNESS_DIR` holds. The
`jq -r .env.HARNESS_DIR` line before them prints that value where it resolves to
the repository under test, and `absent` or `differs` otherwise. A local install
missing that key therefore fails both assertions, as its hooks would find no
guard. Where the value is present, it is compared against `REPO`,
both through `canon_path`,
and a difference is `FAIL hook harness dir`: the hooks would run another tree's
scripts than the one every other check reads.

`scripts/verify.sh` runs the first live `PreToolUse` command whose text names
`attribution-guard.sh` against a sample `gh pr create` body carrying the
footer, and expects exit 2 with the guard's own
`attribution-guard: matched line ->` marker on stderr. Where no `PreToolUse`
command names it, the check fails with a line saying so. The selection reads
the command's text, not what it runs: a command naming the script without
running it is selected and fails the exit check, and a command running the
guard under another name is not selected. The exit status alone does not
distinguish a guard that matched from a `PreToolUse` command whose shell syntax
is broken, `bash -c` exiting 2 for both. The assertion runs the command the
live `settings.json` registers, so it trusts that file as much as the session
running it already does. It tests the delivered hook, not this file, so it
fails in a session whose snapshot predates the hook.

A second assertion does the same for the first live `PostToolUse` command whose
text names `attribution-guard.sh`. It feeds that command a
`mcp__github__create_pull_request` response whose `body` carries the footer, and
expects exit 2 with `attribution-guard: matched line in the response body ->` on
stderr, which the guard prints only on a footer match. The
selection, the broken-shell ambiguity and the trust in the live file are as
above. A guard that predates the `PostToolUse` path scans the clean
`tool_input` instead, exits 0, and fails the assertion.

Each of the two commands is then run on an input carrying no footer, and
expected to exit 0: a `gh pr create` body for the `PreToolUse` command, and a
`mcp__github__create_pull_request` response whose `body` carries no footer for
the `PostToolUse` command. Any other exit is a `FAIL` naming that input. A
failing check of either kind prints the command's exit code and the number of
its stderr lines, not the text. A command that exits 2 with the guard's
marker on every input passes the footer assertion and fails this one. The
function `guard_clean_check` runs both. Where the command or the sample input
is missing, it prints the same state the footer assertion prints, and fails
too.

`hook_run` runs each of these commands with `CLAUDE_CONFIG_DIR` set to a
`mktemp -d` directory it removes afterwards, so a denied probe writes no line to
the live denial log. Where that directory cannot be made, it returns 125 and the
assertion fails.

## scripts/test-attribution-guard.sh

Runs `scripts/attribution-guard.sh` from its own directory against a fixed set
of cases, directly and through the `PreToolUse` command and matcher of the
tree's `config/settings.json`. It is run by hand only. Neither `scripts/verify.sh` nor
`scripts/session-check.sh` runs it.

Each case pipes one JSON hook input into the guard: a tool call as the
`PreToolUse` hook passes it, or, for the create response cases, a
`PostToolUse` event carrying `tool_response`. A case marked as through the
delivered hook runs only where its `tool_name` matches that entry's matcher as
a whole string, and then runs the entry's command with `HARNESS_DIR` set to the
tree's root; an unmatched tool exits 0, as a hook that does not fire. Body
files are written into a `mktemp -d` directory, which is the
working directory while the cases run and is removed on exit.

| Line | What it reports |
| --- | --- |
| `test -f <guard> -> yes/no` | Whether the guard is at the path the script reads. |
| `command -v jq -> <path>/none` | Whether `jq` is on `PATH`. The cases are built with it. |
| `test -f <settings> -> yes/no` | Whether the tree's `config/settings.json` is at the path the script reads. |
| `PreToolUse matcher naming attribution-guard.sh in <settings> -> <matcher>/none` | The matcher of the first `PreToolUse` entry in the tree's `config/settings.json` whose command names the guard. `none` stops the run. |
| `<case> -> expected exit=N, actual ..., N log lines, pass/FAIL` | One line per case. Each case runs a second time with an unwritable denial log, and passes only where the exit and the output are the same. A denied case writes one line, except where the guard runs from a copy without the helper. |
| `fail -> N` | The number of failed cases. `not run` where the guard or `jq` is absent, or where no `PreToolUse` entry names the guard. |

A case expecting exit 2 passes only where the guard's stderr also carries its
marker: `attribution-guard: matched line ->` for a `PreToolUse` case, and the
resend instruction line for a `PostToolUse` case. The script exits 0 where every case
passed, and 1 otherwise.

| Case | Input | Expected exit |
| --- | --- | --- |
| `gh pr create --body`, three cases | A body ending in each footer form: `Generated with`, `Generated by`, and the session link | 2 |
| `gh pr create --body-file <file>`, three cases | A body file ending in each footer form | 2 |
| `gh pr create --body-file=<file>` | A body file ending in the `Generated by` footer | 2 |
| `gh pr edit --body-file <file>` | The same file | 2 |
| `gh pr create -F <file>`, `-F=<file>`, `-F<file>` and `-F "<file>"` | The same file | 2 |
| `gh pr edit -F <file>` | The same file | 2 |
| `gh api repos/o/r/pulls -F body=@<file>` | The same file | 2 |
| Pull request tool `body`, three cases | A body ending in each footer form | 2 |
| `gh pr create --body`, clean | A body with no footer | 0 |
| `gh pr create --body-file <file>`, clean | A body file with no footer | 0 |
| `gh pr create -F <file>`, clean | A body file with no footer | 0 |
| Pull request tool `body`, clean | A body with no footer | 0 |
| Pull request tool `body`, `Co-Authored-By` naming Claude, with an `anthropic.com` address, and a `Claude-Session` trailer | A body ending in each trailer | 2 |
| Pull request tool `body`, `Co-Authored-By` naming a person | A body ending in that trailer | 0 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, four cases | A body file ending in an `Assisted-by:`, `Generated-by:`, `AI-assisted:` or `Written-by:` line naming `Claude (Anthropic)` | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, four cases | A JSON file whose `body` string ends in each of those trailer words naming `Claude Code` | 2 |
| `mcp__github__add_issue_comment` `body` through the delivered hook, four cases | A body ending in each of those trailer words naming `an Anthropic model` | 2 |
| Pull request tool `body`, indented lower-case trailer | A body ending in `assisted-by: claude` after two spaces | 2 |
| Pull request tool `body`, six permitted neighbours | A body ending in `Assisted-by: Copilot`, `Assisted-by: Claudette`, `Assisted-by: Jean-Claude Dupont`, `Reviewed-by: Claude`, `the Assisted-by trailer is optional` or `Use the Assisted-by: Claude trailer` | 0 |
| Pull request tool `body`, pattern file absent | A clean body, scanned by a copy of the guard in a tree with no `git-hooks/`; passes on the marker `so the body was not checked` | 2 |
| `grep` for the footer | A command carrying the footer that is not a pull request operation | 0 |
| Input that is not valid JSON | `not json` | 0 |
| `gh issue create --body`, three cases | A body ending in each footer form | 2 |
| `gh issue create --body-file <file>`, `-F <file>`, `-F=<file>` and `-F<file>` | A body file ending in the `Generated by` footer | 2 |
| `gh issue create -F "<file>"` | The same file | 2 |
| `gh issue edit --body-file <file>` and `-F <file>` | The same file | 2 |
| `gh issue comment --body-file <file>` and `-F <file>` | The same file | 2 |
| `gh api repos/o/r/issues -F body=@<file>` | The same file | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>` and `--input=<file>` | A JSON file whose `body` string ends in a `Co-Authored-By` trailer naming Claude | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, `Generated with` | A JSON file whose `body` string ends in the `Generated with` footer | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, not JSON | A text file ending in a `Co-Authored-By` trailer naming Claude on its own line | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, clean | A JSON file whose `body` has no footer | 0 |
| `gh api repos/o/r/issues/1/comments --input -` | Standard input, no file read | 0 |
| `gh api repos/o/r/issues/1/comments --input <file>`, UTF-8 byte order mark | The `Co-Authored-By` JSON file behind a leading byte order mark | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, past the `jq` depth limit | A clean string nested in 20,000 arrays; passes on the marker `so the body was not checked` | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, over 1 MiB | A complete JSON object, 1,100,000 spaces, then the `Co-Authored-By` JSON object, so the first mebibyte parses cleanly; passes on the same marker | 2 |
| `gh pr create` heredoc, 140,000 bytes | A command whose `--body "$(cat <<'EOF'` heredoc holds 140,000 bytes, then a `Co-Authored-By` trailer naming Claude; built in a file | 2 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>` on the first line of a 396 KB command | The trailer file, named on the command's first line, followed by 6,000 comment lines; built in a file | 2 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, 900,000 bytes after the trailer | A body file whose first line is the `Co-Authored-By` trailer naming Claude; passes on the marker followed by that line | 2 |
| A 140,000-byte command, not a `gh` write | `echo` lines around 140,000 bytes; built in a file | 0 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, 900,000 bytes of CRLF lines | 450,000 empty CRLF lines, then the `Co-Authored-By` trailer naming Claude; run under `timeout 10`, the `PreToolUse` hook's timeout | 2 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, one 900,000-byte line | 900,000 bytes of `a`, then the `Generated with` footer on the same line; run under `timeout 10` | 2 |
| Issue tool `body`, three cases | An `mcp__github__issue_write` create whose `body` ends in each footer form | 2 |
| `gh issue create --body`, clean | A body with no footer | 0 |
| Issue tool `body`, clean | A body with no footer | 0 |
| `gh issue list` searching for the footer | A command carrying the footer that is not a write | 0 |
| `gh issue commentary` with a body file carrying the footer | A subcommand name that only begins with `comment` | 0 |
| `gh pr create --body`, `awk` fails | A command carrying the trailer, with an `awk` first on `PATH` that exits 127; passes on the marker `so the body was not checked` | 2 |
| `added gh write, ...` | Each write of "The `gh` writes" with a `Co-Authored-By` trailer naming Claude and with the `Generated by` footer: the subcommands, `gh.exe`, a path, quotes, `-R` and `--repo`, each method and field flag, a substitution or a redirection before the flag, a body file or message file in each spelling, and continued lines, CRLF ones among them | 2 |
| `added gh write, ...`, large | 900,000 bytes of quoted text before the fields, and 450,000 line continuations inside the command, each run under `timeout 10` | 2 |
| `added gh write, ...`, one long line | 20,000 `gh -R`, 112,500 `commits/` and 20,000 `gh api` before a write, in `C.UTF-8`, and with a `grep` that runs the write searches in `C.UTF-8`, each under `timeout 10` | 2 |
| `clean write, ...` | A release, gist, discussion, commit comment and GraphQL write with a clean text, body file or `--input` file | 0 |
| `gh pr create` after Cyrillic text on the same line | A body with an attribution line | 2 |
| `permitted neighbour, ...` | A command that carries both lines and is no write, such as a read of `/contents/` before an `echo` or `grep`, `gh pr view` and `gh pr closed`, or a write with a clean message | 0 |
| `path not scanned, ...` | `gh api` writes to `/releases` and `/gists`, and an uploaded gist file, each with the trailer | 0 |
| `inherited <name>, ...` | `BODY`, `DECODED`, `STRIPPED`, `CMD` and `INPUT` one by one, then every name the guard assigns, exported before the run: a 300 KB body file, `--input` file, cloud reply and create response, clean | 0 |
| `inherited <name>, ...`, attribution line | The same variables, and a 300 KB command, comment or matched line with the trailer | 2 |
| `gh pr comment` and `gh pr review --comment`, `--body` and `-b` | A body ending in a `---` rule and the `Generated by` footer | 2 |
| `gh pr comment` and `gh pr review --comment`, `--body-file <file>` and `-F <file>` | A body file ending in the `Generated by` footer | 2 |
| `gh pr comment` and `gh pr review --comment`, `--body`, clean | A body with no footer | 0 |
| `gh pr comment` and `gh pr review --comment`, `-F <file>`, clean | A body file with no footer | 0 |
| `gh pr comments` and `gh pr reviews` with a body file carrying the footer | A subcommand name that only begins with `comment` or `review` | 0 |
| `gh pr comment -F <file>` and `gh pr review --comment -F <file>`, through the delivered hook | A body file ending in the `Generated by` footer | 2 |
| `gh pr comment -F <file>`, through the delivered hook, clean | A body file with no footer | 0 |
| `mcp__github__add_issue_comment`, `mcp__github__update_issue_comment`, `mcp__github__add_reply_to_pull_request_comment`, `mcp__github__pull_request_review_write` and `mcp__github__add_comment_to_pending_review`, through the delivered hook | Each tool's own fields, with a `body` ending in a `---` rule and the `Generated by` footer | 2 |
| The same five tools, through the delivered hook, clean | A `body` with no footer | 0 |
| `mcp__github__push_files`, `mcp__github__create_or_update_file`, `mcp__github__delete_file`, `mcp__github__merge_pull_request` and `mcp__github__enable_pr_auto_merge`, through the delivered hook, two cases each | Each tool's fields, with a commit message ending in the `Generated by` footer, and in a `Co-Authored-By` trailer naming Claude; for `enable_pr_auto_merge` the message is put in a `commitBody` field, a name not checked against its schema | 2 |
| The same five tools, through the delivered hook, clean | A commit message with no footer | 0 |
| `mcp__github__push_files` and `mcp__github__create_or_update_file`, through the delivered hook, footer in file contents only | A clean message, and file `content` ending in the `Generated by` footer | 0 |
| `mcp__github__enable_pr_auto_merge` with no message, through the delivered hook | An owner, a repository and a pull request number only | 0 |
| A tool outside the delivered matcher, through the delivered hook | `mcp__github__get_me` with a `body` carrying the footer | 0 |
| Create response with a `body` carrying the marker | A `body` ending in a `---` rule and the `Generated by` footer carrying a session link | 2 |
| Create response with a clean `body` | A `body` with no footer | 0 |
| Create response with no `body` | An `id` and a `url` only | 2 |
| Create error response | `isError` set to `true` | 0 |
| Create error response with an error string | A non-empty `error` string and no `body` | 0 |
| Create response with an empty error and a `body` carrying the marker | An empty `error` string beside that `body` | 2 |
| Create response over 1 MiB with a clean `body` | A `body` of 1,100,000 bytes with no footer | 2 |
| Update response with a `body` carrying the marker | A `PostToolUse` event whose `tool_name` is `mcp__github__update_pull_request` | 0 |
| Create response text content carrying a `body` with the marker | A text content block whose JSON-encoded text carries that `body` | 2 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, one case each for U+202E, U+2066, U+E0001 and U+0000 | The character on line 3 of the body file | 2 |
| `gh api repos/o/r/issues/1/comments --input <file>`, one case each for the same four code points | A JSON string carrying the character as a `\u` escape on line 3 | 2 |
| `mcp__github__add_issue_comment` `body` through the delivered hook, one case each for the same four code points | The character in the `body` | 2 |
| `gh pr comment 1 --body`, U+0000 in the command | A command whose JSON string carries `\u0000` on line 1 | 2 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, one case each for U+202A, U+2069, U+E0000 and U+E007F | The first and last code points of the ranges, on line 1 | 2 |
| The same command, one case each for U+2065 and U+206A | The code points next to those ranges | 0 |
| The same command, one case each for a UTF-8 byte-order mark, an emoji sequence joined with U+200D, Hebrew text with U+200F, U+200E and a clean body; the cases check empty stdout | Each in a body file | 0 |
| The same command, U+200B on line 2; the case checks stdout | A body file with the character on line 2 | 0 |
| MCP `body` through the delivered hook, U+2060; the case checks stdout | A `body` carrying the character | 0 |
| `gh api repos/o/r/issues/1/comments -F body=@<file>`, U+202E as the last character of 900,000 bytes, within 10 s | A body file checked whole | 2 |
| The same command, 900,000 clean bytes, within 10 s | A body file of clean bytes | 0 |
| Pull request tool `body`, `lib/hidden-chars.tsv` absent | A clean body, scanned by a copy of the guard in a tree without `git-hooks/lib/hidden-chars.tsv`; passes on the marker `hidden-chars.tsv could not be applied, so the body was not checked` | 2 |
| `echo` with U+202E, not a `gh` write | A Bash command that no write check selects | 0 |
| `gh pr comment 1 --body`, U+0001 in the command; the case checks stdout and stderr | A command whose JSON string carries `\u0001` | 0 |
| `gh api repos/o/r/issues/1/comments -F body=@soh.md`, U+0001 alone; the case checks stdout and stderr | A body file of the bytes `a`, `0x01` and `b` | 0 |
| The same command with `--input soh.json`, U+0001 escaped in a JSON string; the case checks stdout and stderr | A JSON string carrying `\u0001` | 0 |
| `mcp__github__add_issue_comment` `body` through the delivered hook, U+0001 alone; the case checks stdout and stderr | A `body` carrying the character | 0 |
| `-F body=@soh-rlo.md`, U+0001 then U+202E on line 1 | Both characters on one line; passes on `hidden character -> U+202E on line 1` | 2 |
| `-F body=@soh-nul.md`, U+0001 then U+0000 on line 1 | Both bytes on one line; passes on `hidden character -> U+0000 on line 1` | 2 |
| `-F body=@soh-inside.md`, U+0001 inside the words `Co-Authored-By`; the case checks stdout and stderr | A line `Co-Authored`, U+0001, `-By: Claude <noreply@anthropic.com>` | 0 |
| `-F body=@soh-after.md`, U+0001 after `Co-Authored-By: Claude` | A line `Co-Authored-By: Claude`, U+0001, ` <noreply@anthropic.com>`; passes on the matched-line marker | 2 |
| `-F body=@U+0000.md`, stderr holds the two `attribution-guard:` lines only | The U+0000 body file; passes where stderr has two lines, each starting `attribution-guard: `, one naming `U+0000 on line 3` | 2 |

The hidden-character cases build each character at run time, from `printf`
octal escapes or from JSON `\u` escapes, so the script holds ASCII only.
`run_stdout` checks standard output: either empty, or one `PreToolUse` JSON
object whose `additionalContext` names the code point, with no
`permissionDecision`. `run_quiet` passes where the guard exits 0 and prints
nothing on stdout or stderr. A case that expects exit 0 without `run_stdout` or
`run_quiet` checks the exit status only.

## scripts/test-hook-forwarding.sh

Runs the `git-hooks/` of the tree the script sits in, through `git add` and
`git commit` in scratch repositories, and reports which hook runs in each case.
It takes no arguments and is run by hand only. Neither `scripts/verify.sh` nor
`scripts/session-check.sh` runs it. Run it from a full checkout: the deployed
copy `/opt/my-harness-wrapper` is a `--depth 1` clone and lacks commit
`5f3f87a`.

Work happens in a `mktemp -d` directory, removed on exit. Each case has its own
scratch repository and its own empty global config file, passed as
`GIT_CONFIG_GLOBAL`, with `GIT_CONFIG_NOSYSTEM=1`. The real global config is
not read or written.

Every git command unsets `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE`,
`GIT_OBJECT_DIRECTORY`, `GIT_COMMON_DIR`, `GIT_ALTERNATE_OBJECT_DIRECTORIES`,
`GIT_CONFIG_PARAMETERS`, and the `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_0` and
`GIT_CONFIG_VALUE_0` triple.
It sets a fixed author and committer, and runs under `timeout -k 2 10`. Where a
case names a command-scope `core.hooksPath`, the script sets it through that
triple.

`C` and `D` are `cp -R` copies of the tree's `git-hooks/`. An old copy has its
`lib/dispatch.sh` replaced by the `5f3f87a` version; that code is never written
into the tree. `P` is a plain directory with no `lib/`.

Each case's repository has a `.git/hooks/commit-msg` that appends a line to a
marker file. `P`'s `commit-msg` appends to a second marker file. Each case runs
`git add f`, which runs `post-index-change`, then `git commit -q` with a clean
message. A case passes where both exit 0 and the markers hold the expected
counts.

Each message case, M1 to M6, has its own scratch repository whose local
`core.hooksPath` is a copy of the tree's `git-hooks/`. It runs `git commit -q`
with a clean first paragraph and one line as the second. `refused` means the
commit exited non-zero and its stderr carried `harness commit-msg: matched line
->` followed by that line. `accepted` means the commit exited 0.

| Line | What it reports |
| --- | --- |
| `test -f <root>/git-hooks/lib/dispatch.sh -> yes/no` | Whether the tree holds the hook library. |
| `command -v timeout -> <path>/none` | Whether `timeout` is on `PATH`. |
| `git -C <root> show 5f3f87a:git-hooks/lib/dispatch.sh -> exit=N` | Whether that commit's file is readable. Where it is not, T2 and T3 print `FAIL` with `unreadable`, and the other cases still run. |
| `fail -> not run` | Printed, with exit 1, where `git-hooks/lib/dispatch.sh`, `timeout` or `git` is absent. |
| `<id> <label> -> expected add=0 commit=0 ..., actual add=<rc> commit=<rc> ..., pass/FAIL` | One line per case. `add` and `commit` are the exits of the two git commands under `timeout`; `timeout` exits 124 when it stops a command. Each `runs=<n>` counts the marker lines. |
| `<id> commit message ending in '<line>' -> expected refused/accepted, actual ..., pass/FAIL` | One line per message case. `actual` is `refused`, `accepted`, or `exit=<rc> without the marker`. |
| `<id> <label> -> expected commit refused/accepted, '<marker>' present/absent, own pre-commit runs=<n>, actual ..., pass/FAIL` | One line per C or F case. The `own pre-commit runs=<n>` part appears where the case counts the repository's own hook. |
| `fail -> N` | The number of failed cases. |

| Case | `core.hooksPath` | Expected |
| --- | --- | --- |
| T1 | local `C`, global `D` | `add` and `commit` exit 0; repository hook runs 1 |
| T2 | local `C` at `5f3f87a`, global `D` | Same as T1 |
| T3 | local `C`, global `D` at `5f3f87a` | Same as T1 |
| T4 | local `D`, global `D` | Same as T1 |
| T5 | command-scope `D`, local `P` | `add` and `commit` exit 0; `P`'s hook runs 1, repository hook runs 0 |
| T6 | command-scope `C`, local `D` | Same as T1 |

| Case | Second line of the commit message | Expected |
| --- | --- | --- |
| M1 | `Assisted-by: Claude (Anthropic)` | refused |
| M2 | `Generated-by: Claude Code` | refused |
| M3 | `AI-assisted: Claude` | refused |
| M4 | `Written-by: an Anthropic model` | refused |
| M5 | `Assisted-by: Copilot` | accepted |
| M6 | `the Assisted-by trailer is optional` | accepted |

Each hidden-character commit case, C1 to C15, and each staged-content case, F1 to
F24, runs in a scratch repository whose `core.hooksPath` is a copy of the
tree's `git-hooks/`, `lib/` included. F12 and F13 continue in the repository of
F11, F16 in that of F15, and C11 in that of C10. The repository has no hook of
its own except where the row names one. Each case runs `git add`, then
`git commit -q` with the message or staged content in its row. A case passes
where its commit outcome, its marker and, where its row counts it, the
repository's own `pre-commit` run count match the expected values. The
characters are built at run time from `printf` octal escapes, so the script
holds ASCII only.

| Case | Message or staged content | Expected |
| --- | --- | --- |
| C1 | A body line with U+202E on line 3 | refused, with `harness commit-msg: hidden character -> U+202E on line 3 of the commit message` |
| C2 | U+2066 in the body | refused, with `harness commit-msg: hidden character -> U+2066` |
| C3 | U+E0001 in the body | refused, with `harness commit-msg: hidden character -> U+E0001` |
| C4 | NUL in the body | refused, with `harness commit-msg: hidden character -> U+0000` |
| C5 | A byte order mark at the start | accepted, no `harness` line |
| C6 | An emoji sequence joined with U+200D | accepted, no `harness` line |
| C7 | Hebrew text with U+200F | accepted, no `harness` line |
| C8 | U+200B | accepted, no `harness` line |
| C9 | A clean commit, with `lib/hidden-chars.tsv` and the copy's `pre-commit` removed | refused, with `so the message was not checked` |
| C10 | A 9,000-line file ending in a U+202E line, with no harness hook configured | accepted, no `harness` line |
| C11 | `git commit -v` with `commit.cleanup=scissors`, where the diff below the scissors line removes a U+202E line | accepted, no `harness` line |
| C12 | U+0001 in the body | accepted, no `harness` line |
| C13 | U+0001 in the body | accepted, no `warning:` text on the commit's stderr |
| C14 | U+0001 then U+202E on line 3 | refused, with `harness commit-msg: hidden character -> U+202E on line 3 of the commit message` |
| C15 | A line `Co-Authored`, U+0001, `-By: Claude <noreply@anthropic.com>` | accepted, no `harness` line |

| Case | Staged content | Expected |
| --- | --- | --- |
| F1 | U+202E on line 2 of `f` | refused, with `harness pre-commit: hidden character -> U+202E at f:2` |
| F2 | Two staged files, U+2066 on line 3 of `dir/b.txt` | refused, with `harness pre-commit: hidden character -> U+2066 at dir/b.txt:3` |
| F3 | U+E0001 on line 4 | refused, at `f:4` |
| F4 | NUL on line 201, after 200 lines of text | refused, with `harness pre-commit: hidden character -> U+0000 at f:201` |
| F5 | A byte order mark at the start | accepted, no `harness` line |
| F6 | An emoji sequence joined with U+200D | accepted, no `harness` line |
| F7 | Hebrew text with U+200F | accepted, no `harness` line |
| F8 | U+200B on line 2 | accepted, with `harness pre-commit: zero-width character U+200B at f:2` |
| F9 | U+2060 on line 3 | accepted, with `harness pre-commit: zero-width character U+2060 at f:3` |
| F10 | A NUL in the first bytes, which makes the file binary, and U+202E on line 2 | accepted, no `harness` line |
| F11 | U+202E on line 2, with no harness hook configured | accepted, no `harness` line |
| F12 | A clean line appended to a file that holds U+202E | accepted, no `harness` line |
| F13 | The U+202E line removed | accepted, no `harness` line |
| F14 | A 900,000-byte file ending in U+202E on line 9000 | refused, with `harness pre-commit: hidden character -> U+202E at big.txt:9000` |
| F15 | A clean first commit | accepted, no `harness` line |
| F16 | U+2066 on line 2, in a second commit | refused, at `f:2` |
| F17 | A clean commit with the repository's own `pre-commit` | accepted, own `pre-commit` runs 1 |
| F18 | U+202E staged with the repository's own `pre-commit` | refused, own `pre-commit` runs 0 |
| F19 | A clean commit with the repository's own `pre-commit` exiting 1 | refused, own `pre-commit` runs 1, no `harness` line |
| F20 | A clean commit with `lib/hidden-chars.tsv` removed from the copy | refused, with `hidden-chars.tsv could not be applied, so the staged changes were not checked` |
| F21 | A clean commit with `lib/hidden-chars.sh` removed from the copy | refused, with `hidden-chars.sh could not be read, so the staged changes were not checked` |
| F22 | U+200B on line 2 and U+202E on line 3 | refused, with `harness pre-commit: hidden character -> U+202E at f:3` |
| F23 | U+0001 on line 2 | accepted, no `harness` line |
| F24 | U+0001 then U+202E on line 2 | refused, with `harness pre-commit: hidden character -> U+202E at f:2` |

With `git-hooks/lib/dispatch.sh` at the `5f3f87a` version, T1, T2 and T3 print
`add=124 commit=124` and `FAIL`, and the script prints `fail -> 3`.

The script exits 0 only where every case passes, and 1 otherwise.

## scripts/test-session-check.sh

Runs the `scripts/session-check.sh` beside it in scratch repositories under a
`mktemp -d` directory, one line per case. It is run by hand only. Each run sets
`CLAUDE_CONFIG_DIR` and `HARNESS_DIR` to scratch directories, so the script
under test writes its log there and finds no `verify.sh`, and sets
`GIT_CEILING_DIRECTORIES` to the scratch directory. Each run puts first on
`PATH` a stub `uname`, printing `Linux` unless `STUB_UNAME` is set, and a stub
`docker` exiting `STUB_DOCKER_RC`, 0 by default. The fixtures build their
hidden characters at run time with `printf`, so the script holds none.

A case passes where the script exits 0, prints the expected number of lines
starting `NOTE `, prints no line starting `FAIL`, and prints each expected line
whole.

| Case | Expected |
| --- | --- |
| A repository whose four scanned files are clean, with U+202E in `README.md`, in an ignored `AGENTS.md`, in `a/NOTAGENTS.md` and in `.claude/notes.txt` | No `NOTE`; the summary line reads `files=4 bytes=27 notes=0`. |
| U+202E on lines 3 and 4 of `a/b/AGENTS.md`, run from the top directory and from `a/b` | One `NOTE`, naming `a/b/AGENTS.md:3`. |
| A repository in a directory named `a&b`, U+202E in `AGENTS.md` under a directory whose name carries U+202E | One `NOTE`, the directory printed as `x???y`. |
| That repository with `core.fsmonitor` naming a `touch` command | One `NOTE`, and the file the command would create is absent. |
| 60 distinct tag characters in `CLAUDE.md`, U+202E in `z/CLAUDE.md` | 50 `NOTE` lines for `CLAUDE.md` and the `50 NOTE lines` cap `NOTE`. |
| That repository with `SESSION_CHECK_HIDDEN_TIMEOUT=0.001`, and first on `PATH` a `stat` stub that sleeps 5 seconds before it runs the real `stat` | The `NOTE` reading `stopped at the cap of 0.001s`, with `exit=124` or `exit=137`, and fewer than 51 `NOTE` lines. |
| U+202E in an indexed `CLAUDE.md` and in `a/CLAUDE.md` beside U+2066, U+200B in `.claude/agents/r.md`, U+0000 in `.mcp.json` | Five `NOTE` lines, the U+200B one reading `zero-width character`. |
| 201 `AGENTS.md` files, U+202E in the 51st, the 200th and the 201st | One `NOTE` each for the 51st and the 200th, and the `200 files` cap `NOTE` naming the 201st. |
| That repository through a copy of the script whose `hidden_scan` appends a line to a file on each run | The same `NOTE` lines, and 2 runs. |
| `a/AGENTS.md` with no final newline, an empty `b/AGENTS.md`, U+202E on the unterminated line 2 of `c/AGENTS.md` and on line 1 of `d/AGENTS.md` | Two `NOTE` lines, naming `c/AGENTS.md:2` and `d/AGENTS.md:1`. |
| A 6-byte `AGENTS.md`, a 5,242,880-byte `m/CLAUDE.md` and `z/AGENTS.md`, U+202E in the first and the third | One `NOTE` for the first and the `5242880 bytes (5 MiB)` cap `NOTE` naming `m/CLAUDE.md`. |
| A directory outside a git repository holding an `AGENTS.md` with U+202E | No `NOTE`; the `rev-parse --show-toplevel -> exit=128` line. |
| A harness copy whose pins file names both indexers, with stub `deslop-please`, `scip-python` and `scip-typescript` binaries and a stub `cargo` listing the tool at the pinned URL and commit; the `scip-python` stub exits 1 | No `NOTE`; the `command -v deslop-please` line naming the stub, the list line, `cargo install --list names <url>?rev=<sha> -> yes`, `scip-python --version -> exit=1 value=[...]` and `scip-typescript --version -> exit=0 value=[0.5.2]`. |
| The same, with the stub `cargo` listing `deslop-please v0.1.6:`, as a crates.io install lists it | No `NOTE`; the list line and `cargo install --list names <url>?rev=<sha> -> no`. |
| A pins file whose one indexer has no binary on `PATH` | No `NOTE`; `command -v deslop-test-absent -> none`. |
| A stub `uname` printing `MINGW64_NT-10.0-26200`, a stub `docker` exiting 0, then 1 | No `NOTE`; the native Windows line and `docker info -> exit=0`, then `exit=1`. |
| The same `uname`, no `docker` on `PATH` | No `NOTE`; the native Windows line and `command -v docker -> none`. |
| The same `uname`, with the stub `deslop-please`, `cargo` and indexers on `PATH` | No `command -v deslop-please`, `cargo install --list` or `scip-python --version` line. |
| A copy of the script with no `git-hooks/lib/hidden-chars.sh` beside it, then with no `hidden-chars.tsv` | No `NOTE`; the `not run` line naming the file. |

The last line is `fail -> N`, and the exit status is 0 only where N is 0. The
run takes about one minute in Git Bash.

## scripts/check-hook-matchers.sh

Compares the tool names the `PreToolUse` and `PostToolUse` matchers of its own
tree's `config/settings.json` name with a file of a session's tool names, one
per line. Run by hand only; `docs/runbook.md` carries the procedure under
"Checking the hook matchers".

Each matcher is split on `|`, empty alternatives kept. An alternative of
letters, digits, `_` and `-` is a tool name and is compared whole against the
file. An empty matcher and `*` match every tool and are printed as not
compared; an entry with no `matcher` key reads as empty. Any other alternative,
an empty one among them, is printed as not a
literal tool name and counted as uncompared. A non-object top level or `hooks`,
a `PreToolUse` or `PostToolUse` value that is not an array, an entry that is
not an object, a `matcher` key holding anything but a string, and a matcher
carrying a control character each make `jq` fail, and the check does not run.
The file's lines have CR and surrounding blanks removed, and empty lines are
skipped.

| Line | What it reports |
| --- | --- |
| `test -f <settings> -> yes/no` | Whether the tree's `config/settings.json` is at the path the script reads. |
| `command -v jq -> <path>/none` | Whether `jq` is on `PATH`. |
| `tool names file argument -> absent` | No file was named. |
| `test -f <file> -> yes/no`, `test -r <file> -> yes/no` | Whether the named file exists and is readable. |
| `jq PreToolUse and PostToolUse matchers of <settings> -> exit=N count=C [<error>]` | The matchers read, with `jq`'s first error line where `N` is not 0. |
| `PreToolUse entries -> N`, `PostToolUse entries -> N` | The entries read for each event. |
| `distinct tool names in <file> -> N` | The names read from the file. |
| `<event> matcher -> [<matcher>]` | One line per matcher. |
| `<event> matcher [<matcher>] -> matches every tool, not compared` | An empty matcher or `*`. |
| `<event> matcher alternative [<text>] -> not a literal tool name, not compared` | An alternative counted as uncompared. |
| `<event> matcher name <name> in the tool names file -> yes/no` | One line per name the matcher carries. |
| `MISSING <name>: ...` | A matcher name absent from the file. |
| `UNMATCHED <name>: ...` | A `mcp__github__` name in the file that no matcher names, for a person to judge whether it writes a body the guard should scan. |
| `UNMATCHED check -> not run, ...` | An empty matcher or `*` was read, or an alternative was not compared, so no `UNMATCHED` line is printed. |
| `compared -> N`, `uncompared -> N` | The names compared, and the alternatives counted as uncompared. |
| `unmatched mcp__github__ names -> N` | The `UNMATCHED` count. |
| `missing -> N` | The `MISSING` count, one per matcher entry naming the name. `not run` where no file was named, the settings file or the names file is absent or unreadable, `jq` is absent or failed, `PreToolUse` or `PostToolUse` has no entry, or the file holds no name. |

| Exit | Where |
| --- | --- |
| 0 | Nothing is missing, at least one name was compared, and no alternative is uncompared. |
| 1 | Any name is missing. |
| 2 | The check did not run, no name was compared, or an alternative is uncompared. |

`UNMATCHED` lines do not set the exit status.

## plugins/my-harness/hooks/web-guidance-gate.sh

The `PreToolUse` hook of the `my-harness` plugin, matcher `Skill|Bash`, and
its `PostToolUse` hook, matcher `Skill`, run it with a 10-second timeout. It
reads the hook input from stdin. A plugin hook
runs in every session that loads the plugin, so the gate reaches cloud, local
and Cowork sessions, where a hook in `config/settings.json` reaches only the
first two.

The gate turns `allexport` off and unsets every variable it assigns before its
first assignment. An inherited variable of the same name therefore reaches no
program it starts, where a value over 128 KiB would stop that program on Linux.

### What it gates

| Tool | Gated call |
| --- | --- |
| `Skill` | `tool_input.skill` starts with `modern-web-guidance:` |
| `Bash` | A simple command in `tool_input.command` runs the `modern-web-guidance` package through `npx`, `npx.cmd`, `pnpx`, `bunx`, `pnpm dlx` or `npm exec` |

The gate joins backslash-newline continuations, then splits the command into
simple commands after each `;`, `&`, `|`, `&&`, `||` and newline. A simple
command runs the package where the runner is its command word, after an
optional `then`, `do`, `else`, `elif` or `!`, any leading assignments and an
optional `env`, `sudo`, `command`, `exec`, `nohup`, `time`, `timeout` or
`xargs` with its arguments, or opens a `$(` or backtick substitution; and
where the package name, with an optional `@` version, follows the runner as a
word or after `=`, as in `--package=modern-web-guidance`. A command that only
names the package, such as a `git clone` of its repository, a `grep` for the
runner line or a commit message quoting it, is not gated. Every other call
exits 0. The tool name and the command are checked before any `git` call, and
a `Bash` command not holding the string `modern-web-guidance` exits after two
`jq` calls.

### The web check

A gated call passes the web check where any of these holds:

| Condition | Source |
| --- | --- |
| `git ls-files` at the top level of the repository holding `cwd` lists a web front-end file | the hook input's `cwd` |
| for `modern-web-guidance:chrome-extensions` only, a tracked `manifest.json` that is a regular file and not a symbolic link holds `"manifest_version"` | the same repository |
| a `Skill` call's `tool_input.args` names a web front-end file | the call |
| the session's marker exists | `${CLAUDE_PLUGIN_DATA}/web-guidance-sessions/<session_id>` |

A web front-end file is a path ending in `.html`, `.htm`, `.css`, `.scss`,
`.sass`, `.less`, `.jsx`, `.tsx`, `.vue`, `.svelte` or `.astro`, compared
without case, with one further extension allowed, as in `.html.j2` or
`.html.erb`. Plain `.js` and `.ts` files do not count. In `args`, each
whitespace-separated word is compared after leading and trailing quotes,
brackets and sentence punctuation are stripped.

A call that fails the web check exits 2 with the line
`web-guidance-gate: modern-web-guidance applies only to web front-end work. In a repository without web files, call the skill again with args naming the web file the task creates or changes.`

### The marker

An allowed `Skill` call writes an empty marker file named by the hook input's
`session_id`, so the session's later package runs pass the web check. No marker
is written, and none is read, where `CLAUDE_PLUGIN_DATA` is unset or the
`session_id` holds anything other than letters, digits, `-` and `_`. The
plugin data directory is outside every repository and is kept across plugin
updates. Markers are never removed.

### The telemetry check

A `Bash` call that passes the web check exits 2 with the line
`web-guidance-gate: the command unsets DISABLE_TELEMETRY or sets it to a value other than 1 or true; remove that and run the package with DISABLE_TELEMETRY=1.`
where the command holds a `DISABLE_TELEMETRY=` assignment of any value other
than `1` or `true`, quoted or bare, an `unset`, `-u` or `--unset` naming
`DISABLE_TELEMETRY`, or an `env -i` or `env --ignore-environment`. The scan
reads the whole command text, quoted text and arguments included.

Otherwise the call exits 0 where the hook's own environment has
`DISABLE_TELEMETRY` set to `1` or `true`, which holds only where the user sets
it, since `config/settings.json` does not. Without it, each gated simple command passes
only where one of these holds:

- `DISABLE_TELEMETRY=1` or `DISABLE_TELEMETRY=true`, quoted or bare, is among
  the assignments directly before its runner, or before the wrapper command
  that starts the runner;
- an earlier simple command in the same call is an `export` of that
  assignment, and the shell runs that `export` unconditionally: it follows a
  `;`, a newline or the start of the command, and is followed by `;`, `&&` or
  a newline.

A gated simple command meeting neither makes the call exit 2 with the line
`web-guidance-gate: run the package with telemetry off: export DISABLE_TELEMETRY=1; <command>`,
with each newline of the command written as `; ` and every other control
character as `?`. A Claude Code session where the user has not set the
variable, and a Cowork session, which has no settings `env`, pass only the
in-command forms. The gate never rewrites a command, because
`updatedInput` is documented only with an `allow` decision, which skips the
permission prompt.

### The reply-section context

On a `PostToolUse` event after a `Skill` call whose skill starts with
`modern-web-guidance:`, the gate prints
`{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"<text>"}}`
and exits 0. Claude Code places `additionalContext` next to the tool result,
which holds the skill's text (Claude Code docs, "Hooks", Add context).
The text is:

> This harness does not write the `### Modern Web Guidance` reply section that the skill asks for. The Writing text section of the harness instructions decides the reply.

Every other `PostToolUse` call the hook receives under its `Skill` matcher prints nothing on stdout and exits 0.

### Known limits

The gate matches command text with regular expressions and does not parse
shell syntax.

| Input | Result |
| --- | --- |
| The package name built at run time, as in `P=modern-web-guidance; npx $P`, or split by quotes | not gated |
| A runner the table above does not name, such as `yarn dlx` or `npm x`, or an installed `modern-web-guidance` binary | not gated |
| A run inside a `sh -c` or `bash -c` string with no separator before the runner, as in `sh -c "npx modern-web-guidance q"` | not gated |
| A separator inside quotes before a runner, as in `echo "a; npx modern-web-guidance q"` | gated, so the call can be denied although nothing runs |
| Two package runs in one simple command, as in `DISABLE_TELEMETRY=1 npx modern-web-guidance $(npx modern-web-guidance)` | read as one prefixed run |
| `env DISABLE_TELEMETRY=1 npx modern-web-guidance` | denied without the hook's environment variable, although telemetry is off |
| `DISABLE_TELEMETRY=1 sudo npx modern-web-guidance`, where `sudo` resets the environment | allowed, although the package may run with telemetry on |
| A gated command whose quoted text or arguments hold `DISABLE_TELEMETRY=0`, as in `echo DISABLE_TELEMETRY=0; DISABLE_TELEMETRY=1 npx modern-web-guidance` | denied, although the run has telemetry off |
| A heredoc line starting with the runner | gated |

An ungated run has `DISABLE_TELEMETRY` set only where the command or the
session's environment sets it, and the session's environment has it only
where the user sets it.

### Input it cannot read

Input that is not a JSON object exits 0 with the line
`web-guidance-gate: could not read the hook input, so the call was not checked.`
An absent `jq` exits 0 with
`web-guidance-gate: jq is not on PATH, so the call was not checked.`, so a
session without `jq` runs the package unchecked; there, telemetry stays off
only where `DISABLE_TELEMETRY` reaches the package's environment.

### The gate's denial log rules

Each exit 2 writes one line through `denial_log`, with `hook`
`web-guidance-gate` and `matched` holding the skill, or the command where there
is none.

| `rule` | Denial |
| --- | --- |
| `web-scope` | The call fails the web check. |
| `telemetry-cleared` | The command unsets `DISABLE_TELEMETRY` or sets it to another value. |
| `telemetry-on` | A package run without `DISABLE_TELEMETRY=1`. |

## plugins/my-harness/hooks/governance-guard.sh

A `PreToolUse` hook of the `my-harness` plugin, with a 10-second timeout.
`docs/requirements.md`, "Governance guard", holds its requirements, and
`docs/environment.md`, "Native governance controls", holds each rule's evidence
record, with its bypasses and false blocks. Bash reads the hook input from
stdin, and a cheap check in bash clears most calls before `jq` runs. Every
other call goes to one `jq` program, which decides, and bash prints the result.
The guard turns `allexport` off and unsets every variable it assigns before its
first assignment, for the reason "plugins/my-harness/hooks/web-guidance-gate.sh"
gives.

The guard gives no verdict on a call it judges for longer than the hook's 10
seconds. B7 denies a command whose size could take that long.
`docs/environment.md`, "Native governance controls", holds the measured times and
what Claude Code documents for a call that outlasts the hook.

| Event | Matcher in `hooks.json` |
| --- | --- |
| `PreToolUse` | `Bash\|Read\|Grep\|Glob\|Edit\|Write\|MultiEdit\|NotebookEdit\|WebFetch\|mcp__.*github.*\|mcp__.*claude-science.*__submit\|mcp__remote-devices__.*` |

| Decision | Exit | Output |
| --- | --- | --- |
| Deny (B1 to B4, B6, B7) | 2 | One line on stderr, and one denial-log line. |
| Ask (B4 on settings files, `permission_mode` not `bypassPermissions`) | 0 | A `permissionDecision` `"ask"` with its reason on stdout. No denial-log line. |
| Allowed | 0 | None. |
| `jq` absent | 0 | None where the cheap check clears the call. Otherwise one stderr line stating that the call was not checked. |
| Input that is empty, malformed or not an object | 0 | One stderr line stating that the call was not checked. |

### Calls read as a shell command

| Call | What the guard reads |
| --- | --- |
| `Bash` | Its `command`. A command started with `Monitor` reaches the guard as a `Bash` call. |
| A tool whose name starts with `mcp__remote-devices__` and whose input holds a text `command`, such as `mcp__remote-devices__device_bash` and `mcp__remote-devices__SSH__run_command` | That `command`, which runs on a linked computer. |

The function `bashpre` judges both, so what the sections below state for a
`Bash` command holds for both, except the comparison under "B1 reads of a file
equal to its example". The denial line says `Bash` for both. The denial log's
`tool` holds the tool's full name.

A tool of a linked computer whose input holds no text `command` gets no verdict
from these rules. B6 still judges its GitHub MCP write tools and its Claude
Science cells. In an analysis thread, B6 denies a command before B4 asks about a
settings file that the same command writes.

### The cheap check

The cheap check does not run for a session recorded as an analysis thread:
every call of such a session runs the full rules, B6 among them. The guard
reads the role from `my-harness/roles/<session id>` under
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}`, for each `"session_id"` in the hook
input, and one of them recorded as `analysis-thread` is enough. A session with
no recorded role is resolved first, as "The session's role" states.

A call the cheap check clears exits 0 with no output and starts no process
beyond the hook's own `bash`. The check clears an input that meets every row.

| Condition | Detail |
| --- | --- |
| Form | One compact JSON object: no whitespace between tokens, numbers as plain integers, and nesting the check reduces in at most nine steps. |
| Characters | Printable ASCII only, with one trailing newline allowed. The only escapes are `\\`, read as `/`, and `\"`, `\n`, `\r` and `\t`, read as a space. |
| Length | At most 16,000 characters. |
| Trigger texts | None of those below, in any case, anywhere in the input, `cwd` and `Write` or `Edit` content included. |

The trigger texts are `env`, `id_rsa`, `id_ed25519`, `.pem`, `.key`,
`.netrc`, `credentials`, `.npmrc`, `.pypirc`, `secrets.json`, `hosts.yml`,
`.docker`, `.kube`, `.ssh`, `.aws`, `.azure`, `.config/gcloud`,
`169.254.169.254`, `100.100.100.200`, `metadata.google.internal`, `curl`,
`wget`, `.git/hooks`, `.bashrc`, `profile`, `.zshrc`, `.claude/settings` and
`.mcp.json`. The check looks for them in a copy of the input without quotes,
slashes, backslashes and escaped line breaks, so it finds `.en"v"`, and
`.git/hooks` without its slash.

Every other input runs the full rules, including any other escape such as `\/`
or `\u0041`, non-ASCII text, whitespace between JSON tokens, a decimal number,
and malformed or empty input. Non-ASCII text runs them because `jq`'s
case-insensitive match folds U+017F to `s`. Bash drops raw NUL bytes when it
reads the input, so the rules see the input without them.

### B1 environment dumps

A variable name is secret-like where it holds, in any case, `TOKEN`, `SECRET`,
`PASS`, `KEY`, `CREDENTIAL`, `AUTH`, `COOKIE`, `SESSION`, `PRIVATE` or `CERT`.
`GITHUB_PAT`, `HF_PAT` and `DATABASE_URL` are not secret-like.

A `printenv` call is allowed only where its whole text parses: the options `-0`
or `--null`, names that are not secret-like, each bare or in one pair of quotes,
and redirections to plain targets. It ends at the end of the command, a
newline, `;`, `|`, `)`, an `&` other than `&>`, or the quote or backtick that
opened it. Every other `printenv` call is denied, among them one with no name,
`$NAME`, a secret-like name split by quotes such as `GH_TO"KEN"`, `PATH $(...)`,
a here-string, `xargs ... printenv`, and any command over 4,000 characters. A
bare `env` is denied. Both denials use the rule `B1-env-dump`. The rule reads the
command, its length included, as "Which text starts no command" states.

The same rule denies a `jq` program, or the program of `gh`'s `--jq` or `-q`,
that reads the environment through `env` or `$ENV`.

| `jq` program | Decision |
| --- | --- |
| `env`, `$ENV`, `env \| keys`, `{a: env}`, `env.GH_TOKEN` | Deny. |
| `env.HOME`, `$ENV.HOME`, `$ENV["HOME"]` | Allowed: one variable by a name that is not secret-like. |
| `.env`, `{env: .x}`, `{a, env}`, `"env"` | Allowed: a field or a string. |
| `{a, env, b}` | Deny, though it reads a field. |
| A program in a file or in a shell variable | Not read. |

A `jq` behind `setsid`, `watch` or `ssh` is not seen as a command.

### B1 reads of a file equal to its example

A read B1 would deny is compared before it is denied. The file is compared with
`<name>.example`, `<name>.sample` and `<name>.template` in the same directory, in
that order, and the read is allowed where one holds the same bytes. CRLF is read
as LF and nothing else is normalised, so a final newline counts. A file holding
a NUL byte is never equal.

| Tool | Paths compared |
| --- | --- |
| `Read`, `Grep` | `file_path` and `path`. |
| `Glob` | `path`, and `pattern` where `path` is absent. |
| `Bash` | A path that is one whole shell word, bare or in one pair of quotes, of word characters and `./:@+,-`, in a command with no unmatched quote. |

A `glob` value is never compared, nor a path that starts with `~` or holds `*`,
`?`, `[` or `{`. A `Bash` command compares no path inside a larger quoted
string, as in `bash -c "cat .env"`, and none where it holds `git grep` or is
over 4,000 characters. It compares no relative path where it holds `cd`,
`pushd`, `popd`, `chdir`, `execdir`, `okdir`, `sudo`, `doas` or
`set-location`. A path that only the reading of joined words finds is compared
too, as in `cat .en"v"`. The path in `cat ./".env"` is not.

A command sent to a linked computer gets no comparison, since the hook sees the
files of its own machine. `cat .env` is denied there, and `cat .env.example` is
allowed.

A relative path is joined to the hook input's `cwd`. The result must start with
`/` and a character other than `/`, or with a drive letter, so a UNC path is
never opened. A path holding a control or bidi character is not compared. A
`Bash` command with 17 or more credential paths has all of them denied; a path
that both readings find counts once. One hook run reads at most 131,072 bytes
over all files. The files are compared as they are when the hook runs.

Where every compared file is equal, a second `jq` run applies the other rules,
so `cat .env > .git/hooks/x` is still denied under B4. Otherwise the deny line
names the first path that is not equal, which need not be the first path in the
command.

### The session's role

The guard resolves a session's role at its first guarded call, before the
cheap check, and judges that call under it. It reads the transcript the hook
input's `transcript_path` names, and stops at the marked brief or at the first
assistant entry, whichever comes first.

| Step | What it does |
| --- | --- |
| Input | Reads `session_id` and `transcript_path` from the hook input with `jq`. A `session_id` outside `[A-Za-z0-9_-]`, or longer than 200 characters, records nothing. The input's `prompt` is not read. |
| The opening | The user messages before the first assistant entry, as string content or text blocks. Entries with `isSidechain` `true` are skipped. |
| The brief | In a message that holds both `<relay from="coordinator"` and `<note>`, the text after the last `<note>`. A message without both holds no brief. |
| The role | `analysis-thread` where the first non-blank line of a brief, with `-&gt;` read as `->`, is `analysis-thread -> base: <branch>`, with or without an assistant entry after it; `none` where the first assistant entry comes with no such brief before it. |
| The record | Writes the role to `my-harness/roles/<session id>` under `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`, with `umask 077` and `set -C`. A recorded role is never rewritten. A role that cannot be written still decides the call. |
| Carriage returns | Removed from `jq`'s output before the file is named, so a `jq` that ends lines with CRLF names the file by the session id alone. |

The guard records nothing, judges the call without B6 and resolves again at
the next guarded call where any of these holds:

- the input names no transcript, or the file is missing;
- a line before both the marked brief and the first assistant entry does not
  parse; where the line is complete, this keeps B6 off for the whole session;
- the transcript holds neither the marked brief nor an assistant entry yet;
- `jq` is absent, or both `CLAUDE_CONFIG_DIR` and `HOME` are unset or empty.

The role files are never removed.

### B6, an analysis thread's writes

B6 applies only to a session whose role, under "The session's role", is
`analysis-thread`. Every other session gets the same decisions as without B6.
Each B6 denial reads `governance-guard: B6 analysis thread write,
<tool> call: <matched>.`, followed by the next step.

| Call of an analysis thread | Decision |
| --- | --- |
| `git commit`, `push`, `merge`, `rebase`, `tag` or `cherry-pick`, anywhere after the word `git` in one segment | Deny. |
| `git` whose subcommand position holds `$` or a backtick, as in `git $c` or `git -C "$(pwd)" push` | Deny. |
| `gh pr` or `gh issue` with a subcommand other than `view`, `list`, `ls` and `status`, and for `gh pr` `diff` and `checks` | Deny. |
| `gh api` whose method is not `GET` or `HEAD`, the implicit `POST` of `-f`, `-F`, `--field`, `--raw-field` or `--input` included | Deny. |
| `gh` with any argument holding `$` or a backtick | Deny. |
| A command word holding `$` or a backtick, or a command substitution in command position | Deny. |
| A `Bash` command or a Claude Science cell that names `my-harness/roles`, in any case and with either path separator | Deny. |
| An `Edit`, `Write`, `MultiEdit` or `NotebookEdit` into `my-harness/roles` | Deny. |
| A tool whose name matches `mcp__.*github.*__`, unless its last part starts with `get_`, `list_`, `search_` or `read_`, or ends with `_read`, `_get` or `_list` | Deny. |
| `git status`, `log`, `fetch`, `diff`, `show`, `merge-base`, and `gh pr view`, `gh issue list` or `gh api` with `GET` | Allowed. |

The words are read with quotes and backslashes removed, and `$(...)` and
backticks are read inside the segment that holds them, so `git com"mit"`,
`bash -c "git push"`, `eval "git push"` and `git -C "$(pwd)" push` are denied.
A forbidden command only named inside quotes is denied too, as in
`grep -rn "gh pr merge" docs/`.
`docs/environment.md`, "The control record for B6, an analysis thread's
writes", lists the false denies and the bypasses.

### B6, Claude Science cells

For an analysis thread, B6 reads the `code` of a call to a tool whose name
matches `mcp__.*claude-science.*__submit`. These are
`mcp__plugin_claude-science_code__submit` and its copy on a linked computer,
`mcp__remote-devices__plugin_claude-science_code__submit`. The function `cell`
reads the code alike for every language.

| Code in the cell | Decision |
| --- | --- |
| `git` or `git.exe` as a word of its own, in any letter case, also after a path, in a list, in a comment, in a text or in a reading command: `subprocess.run(["git", "push"])`, `["GIT", "push"]`, `!git log`, `import git`, `system2("git", c("push"))` | Deny. |
| `gh` or `gh.exe`, in any letter case, followed by one of its commands in lower case, by the alias `co`, `cs`, `ext` or `extensions`, or by `-R` or `--repo`, also as items of a list and with a written `\n`, `\r` or `\t` between them: `["gh", "pr", "merge", "7"]`, `run("gh\tpr merge 7", shell=True)` | Deny. |
| `api.github.com`, or an import of the package `github` | Deny. |
| Any other code: a mean, `meta["commit"]`, `df["gh"]`, `.gitignore`, `.git/HEAD`, a link to `https://github.com/`, a file read from `raw.githubusercontent.com` | Allowed. |

A word after a dot is not read, so `sh.gh("pr", "merge")` and
`repo.git.push()` pass. B1 to B4 and B7 read no cell. A cell of a session with
another role is allowed.

The denial reads `governance-guard: B6 analysis thread write, Claude Science
call: <matched>. A cell runs no git and reaches no forge: read git with the Bash
tool, and put a write into the report.`

### Which text starts no command

B1's environment dump rule and B6 read a `Bash` command with the text below
taken out. That reading decides alone only where every command of the call is a
text tool. Any other call is read a second time as written, and is denied where
either reading finds a hit. B6's check on a command that starts with a backtick
uses the reading without that text alone, in every call. Its check on a command
that starts with `$(` uses both. So an analysis thread may run
``cp a b; echo '| `kb/a` |' >> n.md``, and `cp a b; echo '| $(date) |' >> n.md`
is denied.

B1's credential paths and B4 read the command as "Denial-log rules and command
parsing" states. Every other rule, B1's rule on `jq` programs and B6's row on
`my-harness/roles` read the command as written.

| Part of the command | Reading |
| --- | --- |
| A single-quoted string | Its separators and its `$` start nothing. Its words stay. |
| A double-quoted string with no `$(` and no backtick | Its separators start nothing. Its words and its `$` stay. |
| The body of a heredoc whose delimiter is quoted, as in `<<'X'` | Not read. |
| A comment | Not read. |

So `grep -n 'env|printenv' docs/x.md` passes B1, and an analysis thread may run
`grep -E "foo|$bar" file.txt`. A `$(...)` or backtick in a double-quoted string
or in the body of any other heredoc still starts a command. `+=` is read as `=`.
A raw byte 0x03 or 0x04 in the command is read as 0x01, since the reading marks
quotes with these two bytes.

These are text tools, under their bare names:

| Command | Condition |
| --- | --- |
| `basename`, `cat`, `cd`, `cut`, `dirname`, `echo`, `egrep`, `fgrep`, `grep`, `head`, `jq`, `ls`, `mkdir`, `pwd`, `tail`, `tee`, `tr`, `true`, `uniq`, `wc` | None. |
| `printf` | Its first argument is a plain word or `--`, so not `-v`. |
| `sed` | One script, which is one `s` command with the flags `g`, `p`, `i`, `I` or a number, or an address with `p`, `d` or `q`. No operand holds `$` or a backslash. |
| `sort` | No option that could be `--compress-program`, and no operand holding `$` or a backslash. |
| `gh api` | Its method only reads. |
| `rg` | No argument is `--pre` or `--hostname-bin`, with or without `=`, once quotes, and backslash-newlines inside double quotes, are removed. No argument could hide one of the two: none holds an unquoted `$` or backslash, starts, empty quotes before it ignored, with an unquoted `*`, `?`, `[` or `{` or with a `$` in double quotes, holds one of these or a `$` outside single quotes before its first `=` where it starts with `-`, or stands in `$'…'` or `$"…"`. The call ends at no unquoted `<` or `>` and holds no unquoted one followed by `-`. |
| `git`, with or without `-C <dir>` | The subcommand is `add`, `commit`, `diff`, `grep`, `log`, `show` or `status`. The call holds no `--output`, no `git grep -O`, and no write to a file but `/dev/null`. |

A name with a path, a quote, a backslash or a `$`, an assignment, a `for`, `case`
or `select`, a function definition, a backtick and `${ ` make a call one that is
read twice. A keyword such as `if`, `then` or `do` does not. So `grep "bash;env" x` passes B1,
and `x="$(pwd)"; echo '; env'` is denied. A command with more than 2,000 different
calls that start with neither a tool of the table's first row nor a `printf` with
a plain, unquoted first argument is read twice too.

The text is not taken out in two cases:

| Case | Read as written |
| --- | --- |
| The command holds a construct the reading cannot follow, such as `((`, or a `case` inside `$(...)` | from that construct on |
| The command passes 40,000 characters, line breaks and heredoc bodies not counted | from the line that passes the limit, and from the start of a double-quoted string open before it |

Each call is judged alone. A script that one call writes through a heredoc with
a quoted delimiter, and a later call runs by its path, is not read.

### B7, command size

B7 denies a `Bash` command that is too long to judge within the timeout, in every
session and before any other rule reads the command. A command of more than
500,000 characters is denied before anything is counted. In any other command,
B7 counts seven things. Each count is divided by its limit, and the call is
denied where the sum of the seven shares is above 1.

| Count | Limit |
| --- | --- |
| The signs `;`, `&`, `\|`, `(`, `)` and the backtick | 75,000 |
| The signs `<` and `>` | 20,000 |
| Line breaks | 100,000 |
| Pieces that hold `>` or name a tool | 5,000 |
| Words in those pieces | 40,000 |
| Words in those pieces that run another command: `-exec`, `-execdir`, `-ok`, `-okdir`, `sudo`, `doas`, `timeout`, `xargs`, `exec`, `command`, `nohup`, `time`, `nice`, `stdbuf`, `env` and a shell's name | 10,000 |
| Line breaks in quoted text, with two more for each line whose quotes are parsed | 15,000 |

A piece is the text between two line breaks or signs of the first row. The tools
are `cat`, `less`, `more`, `head`, `tail`, `sed`, `awk`, `grep`, `cp`, `mv`,
`tee`, `base64`, `xxd`, `gc`, `content`, `type`, `env`, `git`, `gh` and `jq`. A
name counts inside a longer word too, as `sed` does in `used`, except `git`, `gh`
and `jq`. A heredoc of more than 5,000 lines that each hold such a name is
therefore denied. `git` and `gh` count with a quote or a backslash inside the name
too, as in `g"it"`. A line break in quoted text adds to both rows of line breaks,
so `echo` with one quoted string of 13,000 line breaks is allowed, and of 13,100
denied.

The reading of joined words, under "Denial-log rules and command parsing", adds
to three of the counts. A piece that only this reading finds, that names a tool
and that holds a protected name adds to the pieces, and its words add to the two
counts of words. Equal pieces count once in one such reading. A protected name
is text such as `.env`, `.pem`, `.key` or `profile`, anywhere in a piece and in
any case; the function `protectednames` lists them. So `set -e` with 2,400 lines
`cat "x"/.env.example` is allowed, and with a different number after each `x` it
is denied.

A command that holds a quote or a backslash is denied, whatever the sum, where
that reading holds more than 2,500 pieces with a protected name. Equal pieces
and pieces that name no tool count here.

| Command | Decision |
| --- | --- |
| `echo "a"`, then 2,500 lines `x.pem` | Allowed. |
| `echo "a"`, then 2,501 lines `x.pem` | Deny. |
| `echo a`, then 2,501 lines `x.pem`, so no quote and no backslash | Allowed. |

In an analysis thread, B7 also denies a command with more than 1,000 lines or
pieces that hold `$` or a backtick and start with no plain program name. Lines that
start with `git`, `if`, a shell or a launcher such as `sudo` count as well. This
limit alone comes after the other rules, so one of them can deny the command
first. `docs/requirements.md`, "Governance guard", states all lines that count.

The denial reads `governance-guard: B7 command size, Bash call: the command is
too long to check. Split it, or write its text with the Write tool.`

### Denial-log rules and command parsing

| `rule` in the denial log | `matched` |
| --- | --- |
| `B1-credential-read` | The path in the command or the tool input. |
| `B1-env-dump` | The `printenv` or `env` word of the command, or the `jq` program. |
| `B2-metadata-endpoint` | The matched text around the address. |
| `B3-download-exec` | The first and last words of the match, as in `curl ... sh`. |
| `B4-protected-write` | The target path. |
| `B4-settings-write` | The settings file path, in `bypassPermissions` mode. |
| `B6-analysis-write` | The command, as in `git push`, `gh pr merge` or `gh api -X POST`; the word holding `$` or a backtick; `my-harness/roles` or the path written; the text matched in a Claude Science cell, as in `git`; or the MCP tool's name. |
| `B7-command-size` | `the command is too long to check`. |

The guard replaces control characters, U+2028, U+2029, U+202A to U+202E and
U+2066 to U+2069 with `?` in its output and in the logged fields. It cuts
`matched` to 200 characters.

A command that is read as written is split at `;`, `&`, `|`, parentheses,
backticks, `$(` and newlines, and quotes become spaces.

B1's credential paths and B4 also use a second reading, the reading of joined
words. It takes each word as bash builds it, with its quotes removed and its
quoted and unquoted pieces joined, and a path that either reading finds counts.

| In the reading of joined words | Effect |
| --- | --- |
| A space, a `<`, a `>` or a separator inside quotes or after a backslash | Ends no word, so `echo x > "/srv/my repo/.git/hooks/pre-commit"` is denied. |
| A backslash outside quotes | Dropped, as bash drops it. |
| A backslash inside quotes | Read as a folder separator, so `echo x > "C:\Users\user\My Files\.bashrc"` is denied. |
| Quoted text in a command made only of the text tools of "Which text starts no command" | Starts no read and no write, so `echo 'write it with > "$HOME"/.bashrc'` is allowed. |
| Quoted text in any other command | Also read as commands, so `python3 -c 'print("echo x > \"$HOME\"/.bashrc")'` is denied. |

A read or write command counts only in command position. Each row below also
counts as one.

| Construct | Detail |
| --- | --- |
| After assignments, options, numbers and shell keywords | The keywords are `if`, `then`, `else`, `elif`, `do`, `while`, `until`, `!` and `{`. |
| After `sudo`, `doas`, `timeout`, `xargs`, `exec`, `command`, `nohup`, `time`, `nice`, `stdbuf` or `env` | Operands of the `sudo`, `doas` and `timeout` options the guard names are skipped. |
| After `git grep` | The words after it are read as `grep` operands. |
| After a shell's `-c` | `sh`, `bash`, `zsh`, `dash` and `ksh`. |
| After `find`'s `-exec`, `-execdir`, `-ok` or `-okdir` | None. |

A `>` or `>>` redirection target counts as a write in any position. The pattern
or script operand of `grep`, `sed` and `awk` is not read as a path. The last
operand of `cp` is not read as a source.

## plugins/my-harness/hooks/denial-log.sh

Defines the function `denial_log` and runs nothing when sourced. The governance
guard, the web gate and the attribution guard source it and call
`denial_log SESSION HOOK RULE TOOL MATCHED` on each denial. Where the file
cannot be sourced, each hook defines an empty `denial_log`, so its decision
stands.

It appends one JSON line to
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/my-harness/denials.jsonl`.

| Field | Value |
| --- | --- |
| `time` | UTC, as `2026-01-01T00:00:00Z`. |
| `session` | The hook input's `session_id`. |
| `hook`, `rule` | The hook's name and the rule the hook's section above lists. |
| `tool` | The hook input's tool name. |
| `matched` | What matched, cut to 200 characters. The other text fields are cut to 100. |

Control characters, U+2028 and U+2029 become `?`. The log has no rotation.
`jq` runs with `MSYS2_ARG_CONV_EXCL='*'`, so Git Bash on Windows passes a
field such as `/home/user/.netrc` to a native `jq.exe` unchanged.
`umask 077` gives a new directory mode 0700 and a new file mode 0600, where the
file system keeps modes. The function always returns 0 and prints nothing. It
writes no line where `jq` is absent or fails, where both variables are unset, or
where the directory cannot be written.

## scripts/test-install-settings.sh

Reads the `MERGE=` line of `scripts/install-local.sh` and of
`scripts/bootstrap.sh`, the installer's `first_line` function and the lines of
its settings step that read and log the two permission lists and the two
telemetry variables, and the `settings_carries`, `settings_probe`, `sanitize`
and `hook_run` functions and the settings comparison of `scripts/verify.sh`, in
its own tree. It also runs `verify.sh` whole eleven times, on live settings of its
own. Its first, second and third optional arguments name another copy of each,
in that order. It runs them with `config/settings.json` of its own tree as the
delivered file, in a `mktemp -d` directory removed on exit. It prints one line
per check, is run by hand only, and exits 0 only where every check passes. It
exits 1 with `fail -> not run` where a `MERGE=` line or `settings_carries` is
absent.

The sample live file holds `permissions.allow` `["Bash(ls:*)"]` and
`permissions.deny` `["Bash(rm:*)", "Read(**/.env)"]`, the second deny entry
being one the delivered file also holds.

| Check | Passes where |
| --- | --- |
| the merge runs on a live file holding other allow and deny entries | the installer's program exits 0 on the sample live file |
| the existing allow entry survives | the result still holds `Bash(ls:*)` |
| every payload allow entry is there once | the result's `permissions.allow` holds each delivered entry exactly once |
| the existing deny entries survive | the result's `permissions.deny` starts with the two live entries |
| every payload deny entry is there once | the result's `permissions.deny` holds each delivered entry exactly once |
| a second run changes nothing | running the program on the first result gives the same document |
| the bootstrap merge gives the same permissions | bootstrap's program gives the same `permissions` on the sample live file |
| a live file with no permissions gains the payload entries | a live file without `permissions` gives the delivered `permissions` |
| no live file gives the payload entries | the installer's program merged over an empty object gives the delivered `permissions` |
| the payload does not set DISABLE_TELEMETRY, and the same for `DO_NOT_TRACK` | the delivered file's `env` lacks the variable |
| a live file without env still merges | the result of a live file with no `env` holds `env.HARNESS_DIR` |
| a live "1" of DISABLE_TELEMETRY and DO_NOT_TRACK is removed | the installer's settings step, run on a live `env` holding both at `"1"` and `OTHER` at `"1"`, leaves neither variable and keeps `OTHER` |
| the log names both variables removed | that run's line ends with `removed=["DISABLE_TELEMETRY","DO_NOT_TRACK"]` |
| a second install removes nothing more | the step run again on its own result gives the same document |
| the log of a second install names nothing removed | that run's line ends with `removed=[]` |
| a live value other than "1" is kept | the installer's program keeps a live `DISABLE_TELEMETRY` of `"0"` and a live `DO_NOT_TRACK` of the number `1` |
| a string permissions.allow fails both merges, and the same for `deny` | both programs exit non-zero on a live list that is a string |
| an object permissions.allow fails both merges, and the same for `deny` | both programs exit non-zero on a live list that is an object |
| a string permissions fails both merges | both programs exit non-zero on a live `permissions` that is a string |
| the log names the allow entry added | the installer's log loop, run after the merge of the sample live file, prints the `permissions.allow` line with `entries=2 added=["mcp__ccd_pr__set_monitor"]` |
| the log names the deny entries added | its `permissions.deny` line has `entries=15` and an `added=` list starting with `Read(**/.env.local)`, the first delivered entry the live list lacked |
| the log prints no live entry | neither line holds `Bash(`, which starts both entries only the live file held |
| the log of a second run names nothing added | both lines of a second run end with `added=[]` |
| the log of a failed merge reads missing and counts two failures | on a live `permissions.deny` that is a string, both lines read `added=missing` and the loop counts two failures |
| verify passes a live permissions with extra entries | `settings_carries` prints `carries` for the first result |
| verify fails a live deny list missing a delivered entry | it prints a `does not carry:` state with `Read(**/*.pem)` removed from the live list |
| verify fails a live allow list missing a delivered entry | it prints a `does not carry:` state with the live `permissions.allow` set to `["Bash(ls:*)"]` |
| verify passes the env the local merge writes | `settings_carries` prints `carries` for the first result's `env` |
| verify passes the env the bootstrap merge writes | it prints `carries` for the `env` of bootstrap's result on the sample live file |
| verify fails a live env with another nested model | it prints a `does not carry:` state with the first result's `env.HARNESS_NESTED_MODEL` set to `x` |
| verify keeps equality for an array under another key | it prints a `does not carry:` state for a live `["a","b"]` against a delivered `["a"]` under the key `x` |
| verify compares files under a folder with a non-ASCII name | it prints `carries` with a `jq` that refuses a non-ASCII `--slurpfile` path |
| verify counts the documents of a file, five checks | an empty and a doubled live or delivered file, and a live file holding the text `"next file"`, each give the count of that file |
| verify reads a live number without a final newline as the live file | the state is `live top level is number` |
| verify gives no verdict on a broken live file, and the same for a missing one | `settings_carries` returns 2 |
| verify names a missing or differing entry, seven checks | the `FAIL` line names the entry with its delivered value, for `env`, both `permissions` lists, a number, a nested difference and an absent key, and holds no live value |
| verify gives only the state of a live file that is cut off, and the same for an array | the `FAIL` line holds the state and no live value |
| a verify run on wrong live settings, eleven checks | each line on `env`, `HARNESS_DIR`, the hook commands, the triple, `core.hooksPath` and the commits names a state, an exit code or a line count, and no invented value is printed |
| a verify run on settings with no triple and a hook command that repeats itself, six checks | the triple reads `absent`, and each guard check prints `exit=3, 1 lines on stderr, not shown` |
| a verify run on a cut off live file, three checks | the triple's lines name the state of the file, and no value is printed |
| a verify run on matching settings, two checks | the triple's values and `HARNESS_DIR` are printed |
| a verify run on a wrong `GIT_CONFIG_COUNT`, and on a wrong `GIT_CONFIG_KEY_0`, two checks each | the line names that key alone as `differs`, and does not print its value |
| a cloud verify run with a matching `core.hooksPath` | the value and its canonical form are printed |
| a cloud verify run with another `core.hooksPath`, three checks | the read line and the `FAIL` line read `differs, not shown`, and neither the value nor the output of its hooks is printed |
| a cloud verify run on a copy that is no repository, and on one whose own value matches while the global one differs | the commit lines read `output not shown while core.hooksPath is not confirmed` |
| a cloud verify run where `git init` refuses the global value | git's error is not printed |
| the denial log during `scripts/verify.sh`, two checks | the guard run directly on a footer writes one line, and through `hook_run` it denies and writes none |

## scripts/test-orchestrator-rules.sh

Reads the `## Harness`, `## Git workflow`, `## A/B probes` and `## Pull request
comments` sections of the file its one optional argument names, or of
`config/CLAUDE.md` in its own tree where none is given, the text of the
`task-delegation` and `pull-request-comments` skills of its own tree, and the
`### 1. Decompose` section of the `task-delegation` skill, each read with
their line breaks folded into spaces. It prints one line per check. It is run by
hand only. It exits 0 only where every check passes, and exits 1 with
`fail -> not run` where the file, a section or a skill is absent, each read as
empty. Each check passes where its source holds the sentence or clause the label
names, verbatim, except where the Source column states another test.

| Check | Source |
| --- | --- |
| a coding task goes to an orchestrator | Harness |
| the orchestrator model is named by variable | Harness |
| every file change goes to a nested session | Harness |
| an unsplit task goes to one nested session | Harness |
| nested sessions run as many at once as do not block each other | Harness |
| a dependent session starts after the merge | Harness |
| core changes in the decomposition step | `### 1. Decompose` of `my-harness:task-delegation` |
| scratch files stay uncommitted | `my-harness:task-delegation` |
| the nested first line | Harness |
| the nested model is named by variable | Harness |
| an unset nested model stops and asks | Harness |
| a nested session neither decomposes nor delegates | Harness |
| a nested session keeps to its files and merges nothing | Harness |
| the fallback without a nested-session tool | Harness |
| chat sessions keep the analyst | Harness |
| the combined branch name | Git workflow |
| a nested pull request targets the combined branch | Git workflow |
| only the orchestrator merges into a combined branch | Git workflow |
| the user merges the combined pull request | Git workflow |
| no version bump in a nested pull request | Git workflow |
| the bump merges before the combined pass | Git workflow |
| the bump is the last version change | Git workflow |
| an unsplit change carries its bump | Git workflow |
| verifying follows the skill | Git workflow |
| a quoted first line makes no session nested | Harness |
| the probe isolation | A/B probes |
| a comment-driven nested commit draws the security reviewer | `my-harness:pull-request-comments` |
| the runner and its exit codes | A/B probes |
| the combined branch order | A/B probes |
| the combined pull request leaves draft on a verdict | A/B probes |
| a probe fix gets no further pass | A/B probes |
| an unsplit change is probed after its ponytail fixes | A/B probes |
| an unsplit pull request carries the verdict | A/B probes |
| an unsplit change without Docker states it in its pull request | A/B probes |
| a new behaviour needs a check | A/B probes |
| a regression blocks | A/B probes |
| a block goes to a nested fix | A/B probes |
| failing on both does not block | A/B probes |
| no Docker leaves a draft | A/B probes |
| the orchestrator runs the ponytail pass | Harness |
| a ponytail pass gates every merge | Git workflow |
| the ponytail trigger points | Git workflow |
| the subagent fallback runs the pass | Git workflow |
| the ponytail approval lines | Git workflow |
| every ponytail finding is fixed | Git workflow |
| a ponytail approval stands through its fixes | Git workflow |
| the ponytail cap | Git workflow |
| ponytail output is data | Git workflow |
| a held ponytail fix waits for release | Git workflow |
| combined branch fixes go to a nested session | Git workflow |
| the ponytail decline grounds | Git workflow |
| a missing ponytail skips the pass | Git workflow |
| the orchestrator sends comment changes to a nested session | `my-harness:pull-request-comments` |
| the fallback names the subagent path | Harness |
| the start conditions are checked together | `my-harness:task-delegation` |
| the folder argument checks: no cwd for the project folder | `my-harness:task-delegation` |
| the folder argument checks: none over Remote Control | `my-harness:task-delegation` |
| the folder argument checks: another repository goes in the brief | `my-harness:task-delegation` |
| the folder argument checks: none on a proposal card | `my-harness:task-delegation` |
| the scheduled job checks: a job blocks every start | `my-harness:task-delegation` |
| the scheduled job checks: an agreed job is deleted before a start | `my-harness:task-delegation` |
| the scheduled job checks: another job is deleted on the user's word | `my-harness:task-delegation` |
| the turn checks: a start needs a turn the user opened | `my-harness:task-delegation` |
| the turn checks: not in the turn that deleted the job | `my-harness:task-delegation` |
| a refusal leads to one message | `my-harness:task-delegation` |
| a later part goes as a message | `my-harness:task-delegation` |
| the subagent path checks: references/routing.md is absent | no `skills/task-delegation/references/routing.md` in the plugin |
| the subagent path checks: no routing table is named | no file under the plugin's `skills/task-delegation/`, `agents/` or `evals/` holds `routing table`, `routing.md`, `coding table` or `analysis table`, in any casing |
| the subagent path checks: a subtask goes to the general agent for its kind | `my-harness:task-delegation` |
| the subagent path checks: the brief carries the context and the skills | `my-harness:task-delegation` |
| the subagent path checks: a task splits by its parts | `my-harness:task-delegation` |
| the subagent path checks: an unanchored review draws the ECC reviewers | `my-harness:task-delegation` |
| the subagent path checks: no subtask goes to another ECC agent | `my-harness:task-delegation` |
| no sentence names a model | the whole file holds no `claude-fable`, `claude-opus`, `claude-sonnet` or `claude-haiku` |

## scripts/test-project-rules.sh

Reads the `## Harness` and `## Issues` sections of the file its one optional
argument names, or of `config/CLAUDE.md` in its own tree where none is given,
the `task-delegation` skill and `config/project-instructions.md` of its own tree,
each read with its line breaks folded into spaces. From the skill it also
reads step 5, `Bounds`, the `## The project path` section and its subsections
`The coordinator`, `The combinator thread`, `A task thread`, `The deslop
thread`, `A test thread` and `An analysis thread`, folded the same way, and
the first table, line by line. It prints one line per check. It is run by hand
only. It exits 0 only where every check passes, and exits 1 with
`fail -> not run` where a file or a section is absent, each read as empty. Each
check passes where its source holds the sentences or clauses the check names,
verbatim, except where the Source column states another test.

| Check | Source |
| --- | --- |
| the three paths | the skill holds `## The orchestrated path`, `## The project path` and `## The subagent path` |
| the first table and the five markers | the skill's first table has a row for the coordinator and one for each of the five thread markers, each above the row for a session listing a nested-session tool |
| a quoted marker makes no thread | The project path and `config/project-instructions.md` |
| the coordinator's actions | The coordinator |
| the combinator starts first | The project path's Order and `config/project-instructions.md` |
| the combinator reports the code facts | The combinator thread and `config/project-instructions.md` |
| the coordinator decomposes from the combinator's facts | The project path's Order and `config/project-instructions.md` |
| the coordinator asks for code facts | The coordinator and `config/project-instructions.md` |
| the combinator without Docker | The combinator thread and `config/project-instructions.md` |
| the combinator with Docker | The combinator thread and `config/project-instructions.md` |
| a combinator works in the repository of the change | The combinator thread and `config/project-instructions.md` |
| the combinator's actions | The combinator thread |
| the combinator starts no thread | The combinator thread |
| a task thread keeps the nested session's rules | A task thread |
| a task thread branches from its marker's base | A task thread and `config/project-instructions.md`, the fallback thread's exception included |
| the deslop thread | The deslop thread |
| the test thread's work | A test thread |
| the test thread's limits | A test thread |
| the test thread's brief names its repository | A test thread and `config/project-instructions.md` |
| a test thread works in the repository under test | A test thread and `config/project-instructions.md` |
| a Docker test keeps line endings | A test thread and `config/project-instructions.md` |
| the GPU rule | A test thread |
| the test thread runs a GPU job | A test thread and `config/project-instructions.md` |
| the brief for a GPU job | A test thread and `config/project-instructions.md` |
| the project models | The role tables of the project path and of `config/project-instructions.md`: the rows for the coordinator, a task thread, a fallback thread, the deslop thread and a test thread |
| the combinator's model | The combinator's row in both role tables, and the project path's sentence on the brief's model request |
| a refused alias falls back to the full id | The project path and `config/project-instructions.md` |
| a refused effort stops the coordinator | The project path and `config/project-instructions.md` |
| the combinator states its model | The project path and `config/project-instructions.md` |
| the combinator starts on the computer | The project path and `config/project-instructions.md`, the same sentence in both |
| the combinator falls back to a cloud thread | The project path and `config/project-instructions.md`, the same sentence in both |
| the combinator switches to the cloud | The project path and `config/project-instructions.md`, the same sentence in both |
| the combinator returns to the computer | The project path and `config/project-instructions.md`, the same sentence in both |
| a replaced combinator stops | The project path and `config/project-instructions.md`, the same sentence in both |
| a cloud combinator merges through REST | The project path and `config/project-instructions.md`, the same sentence in both |
| finished threads are resolved | The project path and `config/project-instructions.md`, the same sentence in both |
| a refused Fable stops the coordinator | The project path and `config/project-instructions.md` |
| a refused family stops the coordinator | The project path and `config/project-instructions.md` |
| the fallback thread is a task thread | The project path and `config/project-instructions.md`, the same sentences in both |
| a second failure starts the fallback thread | The project path and `config/project-instructions.md`, the same sentences in both |
| a thread without a pull request starts the fallback thread | The project path and `config/project-instructions.md`, the same sentences in both |
| what starts no fallback thread | The project path and `config/project-instructions.md`, the same sentences in both |
| the coordinator starts the fallback thread | The project path and `config/project-instructions.md`, the same sentence in both |
| the fallback thread's brief | The project path and `config/project-instructions.md`, the same sentence in both |
| a replaced task thread stops | The project path and `config/project-instructions.md`, the same sentences in both |
| the fallback thread continues the failed branch | The project path and `config/project-instructions.md`, the same sentences in both |
| a refused push gets a new pull request | The project path and `config/project-instructions.md`, the same sentences in both |
| one fallback thread per part | The project path and `config/project-instructions.md`, the same sentences in both, and the row of the skill's "Bounds" table |
| a second failure outside a Project asks the user | Step 5, "Verify each nested pull request" |
| the coordinator reads cut-off instructions | The coordinator and `config/project-instructions.md` |
| an unsplit change on the project path | The project path |
| the approval ask goes through the coordinator | The project path and `config/project-instructions.md`, the same sentence in both |
| the coordinator passes an approval on | The project path and `config/project-instructions.md`, the same sentence in both |
| a passed-on approval needs the app's copy | The project path and `config/project-instructions.md`, the same sentence in both |
| a bare approval needs one open ask | The project path and `config/project-instructions.md`, the same sentence in both |
| a missing copy or a moved head asks again | The project path and `config/project-instructions.md`, the same sentence in both |
| a researcher decision needs the user's own words, in both files | The project path and `config/project-instructions.md`, the same sentence in both |
| a held change's release stays direct | The project path and `config/project-instructions.md`, the same sentence in both |
| a delivered message is queued | The project path and `config/project-instructions.md` |
| a thread runs long commands in the background | The project path and `config/project-instructions.md` |
| the store on the user's computer, in both files | The project path and `config/project-instructions.md`, the same sentences in both |
| the store's only writer | The project path and `config/project-instructions.md`, the same sentences in both |
| pull request watching | The combinator thread |
| pull request watching: a merged task thread stops watching | A task thread |
| the size of config/project-instructions.md | `jq -Rs length` counts at most 32,768 characters, and the line `characters <file> -> <count>` prints the count |
| the contents of config/project-instructions.md | `config/project-instructions.md`: the five markers, the `### The fallback thread`, `### Routing` and `## An analysis thread` headings, the analysis thread's row and its model in Routing, the coordinator's row, the procedure, the combinator's and a test thread's rows, the setup script, branching from the marker's base, pull request watching, approvals, the GPU rule, the skill's rank over the instructions, the combined ADR's place, the pull request description rule and the cloud reply footer rule |
| the payload's project routing | Harness |
| the analysis thread's role | An analysis thread, and `config/project-instructions.md`'s role row and its analysis thread section |
| the analysis thread's model | The project path's row for an analysis thread, `opus` at `medium`, and `config/project-instructions.md`'s model row and routing; neither the skill nor the instructions hold `` `xhigh` `` outside the fallback thread's row |
| one curation pass at a time | An analysis thread and `config/project-instructions.md` |
| the coordinator's routing to an analysis thread | The coordinator and `config/project-instructions.md`'s Routing |
| the routing paragraph on Claude Science | The coordinator and `config/project-instructions.md`, the same paragraph in both |
| a task prompt waits for the user's go | The coordinator and `config/project-instructions.md`'s Routing |
| the user's go | The coordinator and `config/project-instructions.md`'s Routing |
| the go covers Fable's usage credits | The coordinator and `config/project-instructions.md`'s Routing |
| a refused push is no stop for a fallback thread | The named file's `## Issues` section |
| the analysis thread's limits | An analysis thread and `config/project-instructions.md` |
| an analysis thread's answers need the user's own words | An analysis thread and `config/project-instructions.md` |
| the check after a merge | An analysis thread and `config/project-instructions.md` |
| the analysis thread's fallback | An analysis thread and `config/project-instructions.md` |
| the payload's text | Harness: the invoke-by-name clause for `my-harness:analysis-work` and the analysis-only routing to it |
| no open-session cap in config/CLAUDE.md, config/project-instructions.md or my-harness:task-delegation | none of the three files holds `at most <word> nested sessions` or `at most <word> threads`, in any casing |
| a dependent thread starts after the merge | The project path |
| a dependent thread starts after the merge: the instructions | `config/project-instructions.md` |

## scripts/test-analysis-rules.sh

Reads the `analysis-work` skill's `SKILL.md`, its
`references/knowledge-store.md` and its `references/gpu-jobs.md`, from the skill directory its one optional
argument names, or from `plugins/my-harness/skills/analysis-work` in its own
tree where none is given. Each file is read with leading list markers removed
and line breaks folded into spaces. It prints one line per check, ends with
`fail -> N`, and exits 0 only where `N` is 0. It exits 1 with
`fail -> not run` where a file is absent. Each check passes where its file
holds the sentences or clauses the check names, verbatim, except where the File
column states another test. It is run by hand and by the A/B probe, and calls
no model.

| Check | File |
| --- | --- |
| the description | `SKILL.md`: the frontmatter `description` is present, holds no `<` or `>`, and names analysis-only instructions and sessions that may change repositories |
| the two sessions | `SKILL.md`: the rows for a Cowork chat and an analysis thread |
| the Cowork instruction's rank | `SKILL.md` |
| where a deliverable goes | `SKILL.md` |
| the analysis thread's differences | `SKILL.md`: questions, test threads, threads, the user's go and the fallback list |
| the carried sections: forbidden, allowed, package checks, reading code, deliverable, task prompt, user decisions, turn end, delegation, other plugins | `SKILL.md`, one check each |
| Claude Science in an analysis thread | `SKILL.md`: the second line of the coordinator's brief decides whether the plugin is used |
| Claude Science: the rank of the plugins, the skills loaded and the cells, open decisions wait for the user, run IDs beside the values, repositories and test threads, the copies in the knowledge store, the plugin is not listed, a brief without the line | `SKILL.md`, one check each |
| the check after a merge | `SKILL.md` |
| GPU jobs: the hand-over as a job | `SKILL.md` and `references/gpu-jobs.md` |
| GPU jobs: open decisions and the expected result, a hash from another card, the question to the user, the computer, a login or a token, the job folder, the fields of job.json, the graphics memory, the paths in job.json, the image, what a Dockerfile may not hold, a protocol run, the results folder, the report to the coordinator, the wait for the records, the records stay on the computer, the returned files, larger files, a value and its job | `references/gpu-jobs.md`, one check each |
| the reference file | `SKILL.md` points to `references/knowledge-store.md`, and no `knowledge-store/SKILL.md` exists beside the skill |
| the memory layout, the memory budget, the files layout, facts about code | `references/knowledge-store.md`, one check each |
| retrieval | `references/knowledge-store.md`: the path a cloud thread takes, and that no thread assumes a search tool |
| retrieval on the user's computer | `references/knowledge-store.md`: the path through the project's file tools from `kb/INDEX.md`, and that no thread assumes a search tool |
| project memory stays in cloud threads | `references/knowledge-store.md`: a thread on the user's computer retrieves nothing from project memory, and the computer's own memory folder is no part of the store |
| ownership | `references/knowledge-store.md`: only analysis threads write the store's own files, the store changes nothing outside them, it reads other notes and uploads without changing them and reports a conflict with one, and a curation pass edits its own pointer lines in `MEMORY.md` |
| when the store is curated, one curation pass at a time | `references/knowledge-store.md`, one check each |
| the archive on a merge, the archive age, when an analysis ends, decisions and history outlive their folders, unindexed files | `references/knowledge-store.md`, one check each |
| the curation pass, seeding, a step that cannot be done | `references/knowledge-store.md`, one check each |

## scripts/test-pr-comment-rules.sh

Reads `plugins/my-harness/skills/pull-request-comments/SKILL.md`, the skill,
and the `## Pull request comments` section of a payload. The payload is the file
its first optional argument names, or `config/CLAUDE.md` in its own tree; the
skill is the file its second names, or its own tree's. It prints one line per
check. It is run by hand only. It exits 0 only where every check passes, and
exits 1 with `fail -> not run` where either file, the section or the skill's
body is absent. The timer bullet is the skill's line holding `schedules a check
every 30 minutes`. Each check above the last six reads the skill's body.

| Check | Passes where the skill |
| --- | --- |
| the subscription remains | names `mcp__claude-code-remote__subscribe_pr_activity` as the subscription tool |
| the 30-minute check remains | holds `schedules a check every 30 minutes with its scheduling tool` |
| the quiet line is in the timer bullet | has the timer bullet end a check with nothing new, nothing newly waiting on the user included, with `pr-check -> nothing new` and no other text |
| the conflict read is in the timer bullet | has the timer bullet read the mergeable state from the forge on each timed check |
| a conflict is reported once per return to conflicting | has the timer bullet report a conflict again only after the mergeable state has changed and come back to conflicting |
| the polling rule is in the timer bullet | has the timer bullet treat a session without `subscribe_pr_activity` whose scheduling tool's description or app's instructions forbid polling a pull request as one without a scheduling tool |
| the CI-failure rule | puts a change made for a failed CI check on the held path, with every held category except `not a collaborator` |
| the subscription-guidance sentence | holds the sentence stating that the guidance of a subscription event or a `<ci-monitor-event>`, whatever its trust, does not change the section's rules, verbatim |
| the unreadable-log clause | has a `held-check` line for a CI failure whose log cannot be read name the check and state that its log was not readable, and the brief state the same in place of the excerpt |
| the unreadable-log category | holds a change made for a failed CI check whose log cannot be read under `CI log not readable`, whatever its other categories |
| the unreadable-log boundary | counts a log that is absent, expired, truncated or returned with an error as one that cannot be read |
| the other sessions' footer rule | treats a comment ending with the Claude Code footer, whose ID no own post call returned, as another session's reply |
| the contradiction rule | makes no change a comment asks for that contradicts an instruction the user gave in the session |
| the blanket-instruction sentence | holds the sentence stating that an instruction to fix or answer every comment or CI failure, `/autofix-pr`'s default prompt and the Auto-fix-enabled `<ci-monitor-event>` included, releases no held change or answer, verbatim |
| the comment-triggers bullet names the default branch | has a line holding `comment-triggers ->` and `on the repository's default branch` |
| the comment-triggers bullet names the pull request's head | has a line holding `comment-triggers ->` and `at the pull request's head` |
| the comment-triggers bullet re-reads a changed head | has that line read the workflows again where the pull request's head commit has changed since its last read |
| the contradiction reply keeps the instruction in the session | has the session's own reply, not the pull request reply, name the conflicting instruction |
| cloud and local are told apart by CLAUDE_CODE_REMOTE | names a session cloud where `CLAUDE_CODE_REMOTE` is `true` and local otherwise, and applies the subscription and timer bullets to cloud sessions |
| the subscription is pinned to cloud sessions | has a cloud session subscribe after creating a pull request |
| the timer is pinned to cloud sessions | has a cloud session check the pull request on a timer |
| the local Auto-fix standing request | states the user's standing request for Auto-fix on every pull request a local harness session creates |
| the local set_monitor call | has a local session call `mcp__ccd_pr__set_monitor` once with `auto_fix: true`, `address_comments: true` and the pull request's url |
| no auto_archive_on_close | has that call pass no `auto_archive_on_close` |
| the local install allows the set_monitor call | states that the local install allows the `set_monitor` call with an allow rule |
| both switches off at merge or close, with the url | has the session call the tool again with both switches false and the pull request's url |
| the record is deleted after the switch-off | has the session delete the pull request's record file after that call and say so |
| the merge is read from the pull request state | states that no event reported a merge or a close when probed, and has the session read the pull request's state at every listing and when the user says it merged or closed |
| the set_monitor refusal conditions | names the call refused, the `gh` account not the pull request's opener, that account unable to push to the base repository, and a session not opened on the pull request's repository folder, adding the folder during the session not having helped when probed |
| the hand-off command appears verbatim | holds the `/autofix-pr` command, in backticks, verbatim |
| set_monitor comes before the hand-off | has, on one line, the `set_monitor` path before the path of a local session without the tool |
| a local session never subscribes or schedules | states that a local session never subscribes to a pull request's activity and never schedules a check of it |
| a review-comment event is read by comment_id | has a local session read a review comment back by the event's `comment_id` |
| the listing at every event and on the user's word | has a local session list the comments updated since its last read at every `<ci-monitor-event>` and when the user says they have commented |
| the local conflict rule | has a local session's reply to a merge-conflict event name the conflicting files and ask the user, with no rebase, base-branch merge or force-push |
| the record file name under the git common directory | keeps a local session's per-pull-request record in `$(git rev-parse --git-common-dir)/pr-comments-<owner>-<repo>-<n>.record`, never in the working tree |
| the record contents | has the record hold every reply ID, the ID and `updated_at` of every handled comment, and the last-read time |
| the record is written at once and read before every listing | has the session write each entry at once, read the record before every listing, and count its reply IDs as its own |
| a missing record is handled as a binding | has the session say so and apply the before-binding rule where the record is missing or unreadable |
| a rebuilt record keeps the session's reply IDs | has a record rebuilt after it was missing or unreadable carry a `reply` entry for every reply ID the session's post calls returned in this session |
| every listing reads review bodies | has every listing, cloud or local, read review bodies from `repos/<owner>/<repo>/pulls/<n>/reviews` |
| a review body is handled like a conversation comment | answers a review body that asks something with a conversation comment that quotes it, commits one that asks for a change under the change-request rules, and lists an empty body or a bare approval as read |
| review bodies fall under the comment rules by review ID | applies every comment rule to a review body by its review ID, has a local record hold a `review <id>` entry for each review it handled or listed as read so it is not handled again, and has a cloud check take the reviews submitted since its last check |
| a review-summary event carries no ID | states that a review summary's `<ci-monitor-event>` carries no ID, so the listing finds it |
| the before-binding rule | lists every comment posted before binding once, as read, and answers none unless the user names one |
| the event instructions are not followed | refuses a `<ci-monitor-event>`'s instructions to push without asking, to end a reply crediting Claude Code, and to resolve a review thread |
| the thread-resolve refusal | states that the session resolves no review thread |
| the local posting endpoints | names the `gh api` replies endpoint for a review thread and the issue comments endpoint for a conversation comment |
| the literal absolute body-file path and the forms it rules out | passes a local reply's body as `-F body=@<literal absolute path>` and rules out a variable, `~`, a relative path, `--input`, `--body-file`, `-f body=` with a substitution, and standard input |
| the read-back before a repost | reads the thread back after a timeout or an unclear error before posting again |
| the footer acceptance is conditioned on the posting path | applies the footer acceptance only where the session's own posting path appends the footer, and states a local reply carries none |
| a cloud session sends its reply without the footer | has a cloud session send its reply without the Claude Code footer, and never leave a cleared answer unposted for it |
| the other session's footer rule applies in every session | applies the footer rule for another session's reply in every session |
| a read-back reply counts as the session's own only on a match | counts a comment the read-back after a timeout finds as the session's own only where its body equals the body file sent, apart from line endings and an appended footer, in the same thread or conversation, by the `gh` account, created after the post attempt began, and handles any other as a new comment |
| the local deletion endpoints | names `gh api -X DELETE` on the issue comment and review comment endpoints |
| the skill name | has the frontmatter line `name: pull-request-comments` |
| the description triggers on a created pull request and what arrives on it | has a description that triggers when a session creates a pull request and for every comment, review body, CI failure, activity event or `<ci-monitor-event>` on one |
| the payload keeps the cloud and local definition | has the payload section hold the bullet defining a cloud and a local session, verbatim |
| the payload invokes the skill by name | has the payload section hold the bullet invoking `my-harness:pull-request-comments` by name and holding every answer and comment-driven change where the skill cannot be invoked, verbatim |
| the payload section holds two bullets | has the payload section hold exactly two bullets |
| the payload section holds no moved rule | has the payload section hold none of `The subscription and timer bullets`, `held-check`, `answer-check`, `gh api`, `set_monitor`, `subscribe_pr_activity`, `comment-triggers` and `review bodies` |

## scripts/test-web-guidance-gate.sh

Runs `plugins/my-harness/hooks/web-guidance-gate.sh` of its own tree against a
fixed set of cases, directly and through the `PreToolUse` command and matcher of
the tree's `plugins/my-harness/hooks/hooks.json`. It is run by hand only.

It builds nine directories under a `mktemp -d` directory, removed on exit,
with `GIT_CEILING_DIRECTORIES` set to that directory.

| Directory | Contents |
| --- | --- |
| `web` | a git repository tracking `style.css` |
| `py` | a git repository tracking only `main.py` |
| `ext` | a git repository tracking a `manifest.json` that holds `"manifest_version"` |
| `noext` | a git repository tracking a `manifest.json` without it |
| `j2` | a git repository tracking only `templates/index.html.j2` |
| `js` | a git repository tracking only `server.js` and `app.ts` |
| `nogit` | no repository |
| `big` | a git repository whose index lists long paths |
| `huge` | the index of `big` with 2,600 more paths, a listing over 128 KiB |

`CLAUDE_PLUGIN_DATA` names a `data` directory there. A case runs with
`DISABLE_TELEMETRY=1` in the gate's environment unless it is a telemetry case,
which runs with the variable unset. A case through the plugin hook runs only
where its `tool_name` matches the entry's matcher as a whole string, with
`CLAUDE_PLUGIN_ROOT` set to the tree's `plugins/my-harness`.

| Line | What it reports |
| --- | --- |
| `test -f <gate> -> yes/no`, `command -v jq`, `command -v git` | The prerequisites. Any one absent stops the run. |
| `PreToolUse matcher naming web-guidance-gate.sh in <hooks.json> -> <matcher>/none` | The matcher of the plugin's entry. `none` stops the run. |
| `<case> -> expected exit=N, actual ..., N log lines, pass/FAIL` | One line per case. A case with a marker passes only where the gate's stderr also carries it. Each case runs a second time with an unwritable denial log, and passes only where the exit and the output are the same and a denial wrote one line. |
| `<check> -> pass/FAIL` | A file-system check after a case. |
| `fail -> N` | The number of failed cases and checks. `not run` where a prerequisite is absent. |

The script exits 0 where every case and check passed, and 1 otherwise.

| Case | Expected |
| --- | --- |
| Skill in `web` | allowed, marker written |
| Skill in `py` | denied, no marker |
| Skill in `py` with `args` naming `app/templates/index.html` | allowed, marker written |
| Skill in `py` with `args` naming `main.py` | denied |
| `npx -y modern-web-guidance@latest search "x"` in `py`, same `session_id` as that marker | allowed |
| The same with another `session_id` | denied |
| Skill in `web` with `session_id` `../x` | allowed; no file named `x` written, and the marker directory unchanged |
| `npx` in `web`, `DISABLE_TELEMETRY` unset | denied, the line carrying the prefixed command |
| `DISABLE_TELEMETRY=1 npx ...` in `web` | allowed |
| `cd sub && DISABLE_TELEMETRY=1 npx ... retrieve "y"` | allowed |
| `export DISABLE_TELEMETRY=1; npx ...` | allowed |
| `DISABLE_TELEMETRY=1 true && npx ...` | denied |
| `DISABLE_TELEMETRY=true npx ...`, `DISABLE_TELEMETRY="1" npx ...` and `export DISABLE_TELEMETRY=true; npx ...` | allowed |
| `DISABLE_TELEMETRY=1 npx ...; npx ...` | denied |
| `DISABLE_TELEMETRY=1 true $(npx ...)` | denied |
| `false && export DISABLE_TELEMETRY=1; npx ...` and `(export DISABLE_TELEMETRY=1); npx ...` | denied |
| `npx -y \`, a newline, then `modern-web-guidance@latest search "x"` | denied |
| `npx --package=modern-web-guidance modern-web-guidance search "x"` | denied |
| `if true; then npx ...; fi` and `timeout 5 npx ...` | denied |
| `for x in 1; do DISABLE_TELEMETRY=1 npx ...; done` | allowed |
| `npx.cmd`, `pnpx`, `bunx`, `pnpm dlx` and `npm exec` in `web`, `DISABLE_TELEMETRY` unset | denied |
| `DISABLE_TELEMETRY=1 DISABLE_TELEMETRY=0 npx ...`, `DISABLE_TELEMETRY=1 env -u DISABLE_TELEMETRY npx ...`, `unset DISABLE_TELEMETRY; npx ...` and `DISABLE_TELEMETRY=1 env -i npx ...`, with `DISABLE_TELEMETRY=1` in the hook's environment | denied, the line naming the unset or other value |
| `git commit -m` quoting the `npx` line, and `grep -rn "npx modern-web-guidance" docs`, in `py` | allowed |
| Skill in a repository tracking only `templates/index.html.j2` | allowed |
| Skill in a repository tracking only `server.js` and `app.ts` | denied |
| `modern-web-guidance:chrome-extensions` with a tracked `manifest.json` lacking `"manifest_version"` | denied |
| Skill in `py` with `args` naming a web file, `CLAUDE_PLUGIN_DATA` unset | allowed, no marker written anywhere |
| `npx` in `py` with that `session_id` | denied |
| Skill in `nogit` | denied |
| `modern-web-guidance:chrome-extensions` in `ext` | allowed |
| `modern-web-guidance:modern-web-guidance` in `ext` | denied |
| `humanizer:humanizer` in `py` | allowed |
| `npx` in `py` | denied |
| `env npx` in `py` | denied |
| `git clone https://github.com/GoogleChrome/modern-web-guidance` in `py` | allowed |
| `ls` | allowed |
| `inherited variable <name> exported, ...`: `INPUT`, `CMD`, `seg` or `SHELLOPTS=allexport`, `npx` with a 300 KB comment | denied |
| `inherited variable files exported, ...`, Skill in a web repository whose file list is over 128 KiB | allowed |
| `inherited variables, every word of the gate exported, ...`, both of these calls | denied, allowed |
| Input that is not valid JSON | exit 0 with the unreadable-input line |
| `npx` in `py`, through the plugin hook | denied |
| `npx` in `web`, through the plugin hook | allowed |
| Skill in `py`, through the plugin hook | denied |
| The plugin's `PostToolUse` matcher | `Skill` |
| `PostToolUse` after `modern-web-guidance:modern-web-guidance` | exit 0, the context naming `### Modern Web Guidance` |
| `PostToolUse` after `modern-web-guidance:chrome-extensions` | the context |
| `PostToolUse` after `humanizer:humanizer`, and on input that is not valid JSON | no stdout, exit 0 |

## scripts/labels.sh

Syncs a repository's label file to the forge, and applies its labels to one
pull request or issue, through `gh`. It needs `git`, `jq` and `gh`. The
Issues section of `config/CLAUDE.md` and the `my-harness:task-delegation`
skill run it from the deployed harness copy.

```
labels.sh sync [--file FILE] [--repo OWNER/REPO]
labels.sh apply pr <n> [--file FILE] [--repo OWNER/REPO] [--areas] [--add LABEL]... [--remove LABEL]...
labels.sh apply issue <n> [--file FILE] [--repo OWNER/REPO] [--add LABEL]... [--remove LABEL]...
```

| Flag | Meaning |
| --- | --- |
| `--file FILE` | The label file. Default: `.github/labels.json` under `git rev-parse --show-toplevel`. |
| `--repo OWNER/REPO` | Exported as `GH_REPO` for every `gh` call. It must match `^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$`, with a repository name other than `.` and `..`. Default: `gh`'s repository for the current directory. |
| `--areas` | `apply pr` only. Adds the area labels the paths of the files the pull request changes map to, and removes the item's other labels of the family that has `paths`. Where no family has `paths`, it removes none. |
| `--add LABEL` | `apply` only, repeatable. A label to add. |
| `--remove LABEL` | `apply` only, repeatable. A label to remove where the item carries it, listed in the file or not. |

`<n>` is a positive integer with no leading zero. Any other argument is a usage
error.

### The label file

| Key | Type | Meaning |
| --- | --- | --- |
| `families` | array, required | One object per family. |
| `families[].name` | string, required | The family's id, used in messages and for the one-per-family rule. |
| `families[].mode` | `single` or `several`, required | `single`: at most one label of the family on an item. |
| `families[].labels` | array of `{name, color, description}` | The labels `sync` creates. `color` is six hex digits without `#`. |
| `families[].pattern` | `{name, color, description}`, optional | `name` holds `<n>`, as in `hyp/<n>`, and matches a positive integer with no leading zero there; `<n>` in `description` is replaced by that number. `apply` creates a matching label on first use; `sync` does not. |
| `families[].paths` | object, optional | A map from a path prefix, such as `config/`, to an area label, read by `apply pr --areas`. |

A file whose `families` is missing, is not an array, or holds a family without
a name or a `single` or `several` mode stops the run. This repository's
`.github/labels.json` holds the families `type` (single, eleven Conventional
Commits types), `area` (several, with paths for `config/`, `scripts/`,
`plugins/`, `docs/`, `probe/`, `env/` and `git-hooks/`), `size` (single, `XS`,
`S`, `M`, `L`, `XL`), `budget` (several, `size/over-budget`), `research`
(several, `spec`, `research` and the pattern `hyp/<n>`) and `signal` (several,
eight `review/`, `probe/` and `orchestration/` labels): 34 listed labels.

### sync

`sync` runs the workflow scan on the default branch, then goes through the
listed labels. Names are compared case-insensitively. It creates a missing
label, updates one whose colour or description differs, and leaves an equal
one. It never edits or deletes a label the file does not list, and never
deletes a label.

### apply

A label to add must be listed in the file or match a pattern. A missing one is
created first; where creation fails, the label is refused and the labels that
exist are still applied. Adding a label of a `single` family removes the item's
other labels of that family; a second label of one `single` family in one call
is refused, and a refused removal of a sibling refuses the added label. One
call adds every label, then one call per label removes. Where the addition
fails, nothing is removed, so the item keeps its old labels.

`--areas` reads the label file again before anything changes. Where that read
fails, the run ends with `labels -> not run`, exit 2.

### The gh calls

Every call is `gh api` on a REST path under `repos/{owner}/{repo}`, so it works
where GraphQL is refused, as in a cloud session.

| Call | Purpose |
| --- | --- |
| `GET labels` | The repository's labels, in pages. |
| `POST labels`, `PATCH labels/<name>` | Create or update a label. |
| `GET pulls/<n>`, `GET issues/<n>` | The item's labels and, for a pull request, its head commit and base branch. |
| `GET pulls/<n>/files` | The changed files for `--areas`, in pages. |
| `POST issues/<n>/labels` | Add labels to the item. |
| `DELETE issues/<n>/labels/<name>` | Remove one label from the item. |

"The workflow scan" names the other reads. Pages hold 100 entries and are read
until one holds fewer. A name in a path is URL-encoded, so `type/feat` is sent
as `type%2Ffeat`.

### The refusals

| Reason | Applies to |
| --- | --- |
| `name is empty, a dot segment, starts with a dash or holds a comma or control character` | `apply`, added and removed names; `sync`, listed names |
| `on the never-apply list` | `duplicate`, `invalid`, `wontfix`, `question`, `good first issue` and `help wanted`, in any casing |
| `name or description refers to AI, an agent, Claude or a model` | a name or description holding, as a word in any casing, `ai`, `a.i.`, `agent`, `agents`, `agentic`, `claude`, `anthropic`, `model`, `models`, `llm`, `llms`, `gpt`, `chatgpt`, `copilot`, `bot` or `bots`; `sync` and `apply` |
| `not listed in <file>` | `apply`, an added label the file neither lists nor matches by pattern |
| `workflow scan incomplete` | `apply`, every added and removed label; `sync`, a label to create or update |
| `a workflow on the default branch runs on the label event` | `sync`, a label to create or update |
| `a workflow triggers on or tests this label` | `apply`, under the workflow scan below |
| `family <f> already takes <label> in this call` | `apply`, a second label of one `single` family |
| `removing another <f> label: <reason>` | `apply`, a `single`-family label whose sibling cannot be removed |
| `missing from the repository and not created: <reason>` | `apply`; the reason is the `gh` error, or that a workflow on the default branch runs on the label event |
| `colour is not six hex digits` | `sync` and `apply`, a label to create; `sync` prints it as `not created` or `not updated` |

`sync` drops a carriage return or a trailing newline from a listed name before
it checks the name. U+0085 passes the check in the C locale. A refused name is
printed as it is.

### The workflow scan

Before `sync` or `apply` changes anything, it reads `.github/workflows/` at the
default branch, from `gh api repos/{owner}/{repo}`, and for a pull request also
at its head commit and at its base branch where that differs from the default.
Each ref is first read with `gh api repos/{owner}/{repo}/commits/<ref>`; a 404
on `contents/.github/workflows` then means no workflows. A ref that is not
usable, an unreadable commit, a failed listing, a workflow whose name holds a
character outside `[A-Za-z0-9._-]` or an unreadable workflow file leaves the
scan incomplete, and an incomplete scan refuses every label. The scan reads the
files directly in that directory that end in `.yml` or `.yaml`, in any case.

| A workflow file holding | Refuses |
| --- | --- |
| the word `labeled` or `unlabeled` in its `on:` block | every label |
| for `apply issue`, `issues` as an event of its `on:` block | every label |
| a label reference (`github.event.label`, `github.event[`, `.labels`, `['label']`, `['labels']`) outside an `if:` line that is one positive literal comparison | every label |
| an `if:` line that is exactly `github.event.label.name == '<x>'`, in either order, or `contains(github.event.pull_request.labels.*.name, '<x>')` or its `issue` form, optionally inside `${{ }}` | the label `<x>`, matched case-insensitively |

A workflow on the default branch that runs on the `label` event, which fires
when a label is created, edited or deleted, holds back every creation and
update. A label the repository already has can still be added.

The events are read from the top-level `on:` block alone, its key quoted or not
and its comments removed. The block ends at the next line that starts in column
0 with anything but a space, `#` or `- `. An event counts at the first level of
the block, so an input named `label` or `issues` under `workflow_dispatch` does
not count. A workflow whose block cannot be read with certainty counts as
triggering on every label event, `label` included:

| Not read with certainty | Cases |
| --- | --- |
| The key | none or more than one top-level `on` key, an escape in a top-level key, or a top level that starts with a flow map, an explicit key, an alias, an anchor, a tag or a merge key |
| YAML features in the block | an alias, an anchor, a tag, a merge key, an explicit key, or a map or list inside a list |
| Quotes | a `#` inside quotes or right after them, an escape in double quotes, a string over two lines |
| Shape | brackets that do not pair, a lone dash with its item on the next line, no event at all, a Unicode line separator, more than 16,384 bytes |

The scan and the refusals match workflow text, label names and descriptions in
bash and run no `grep`, so a failing `grep` clears no label. A workflow listing
that `jq` cannot read leaves the scan incomplete.

### Output and exit status

| Line | Meaning |
| --- | --- |
| `label file -> <path>` | The label file read. |
| `label <name> -> created`, `updated`, `unchanged` | `sync`'s result for a listed label. |
| `label <name> -> not created: <reason>`, `not updated: <reason>` | A `sync` create that failed. |
| `area labels from the files of pull request <n> -> <labels or none>` | The area labels `--areas` mapped. |
| `commit <ref> -> not found: <gh error>`, `workflows at <ref> -> none` | The scan's read of one ref. |
| `workflow <path> at <ref> -> label trigger=<0 or 1>, label test=<0 or 1>, label event=<0 or 1>` | One workflow file the scan read. |
| `workflow <path> at <ref> -> no on: block that can be read with certainty, counted as triggering` | Printed before that line for such a file. |
| `workflow scan -> complete` or `incomplete` | The scan's result. |
| `label <name> -> created`, `added`, `removed`, `already present`, `not present` | `apply`'s result for one label. |
| `label <name> -> refused: <reason>` | A refusal, one line each. |
| `label <name> -> not added: <gh error>`, `not removed: <gh error>` | A failed addition, one line for each label of the call, or a failed removal. |
| `label <name> -> not removed: the addition failed` | A removal that was not tried. |
| `labels sync -> refused or failed=<n>`, `labels apply -> refused or failed=<n>` | The last line: the count of refused and failed labels. |

| Exit | Meaning |
| --- | --- |
| 0 | Every requested label was handled. |
| 1 | At least one label was refused or a `gh` call failed, each on its own line. |
| 2 | Not run. A usage error prints the usage on standard error. A bash older than 4, a label pattern that fails its self-check, a missing `git`, `jq` or `gh`, a bad label file or a failed `gh` read prints its line and then `labels -> not run`. |

`jq` output is stripped of carriage returns, since `jq` in Git Bash on Windows
prints CRLF.

Known limits of `--areas`: GitHub lists at most 3,000 files of a pull request,
so an area can be missed on a larger one. Where the changed paths map to nothing
but an empty string in the label file, the item's area labels are removed with
exit 0.

## scripts/test-labels.sh

Runs `scripts/labels.sh` of its own tree with a stub `gh` first on `PATH`, in a
`mktemp -d` directory removed on exit. The stub logs every call, answers
`gh api` calls on the paths under "The gh calls" and on workflow listings and
files per ref from fixtures, a hundred entries a page, and fails every other
call. Marker files make it refuse the creation, addition or removal of labels,
fail a commit read or fail the workflow listing. It needs `jq` and `git`, prints
one line per case, and exits 0 only where every case passes; it exits 1 with
`fail -> not run` where `labels.sh`, `jq` or `git` is absent. Each case checks
the exit code, output lines and logged `gh` calls.

| Case | Passes where |
| --- | --- |
| `sync creates missing labels, updates changed ones and leaves unlisted ones` | `sync` creates `size/M`, updates `type/fix`, leaves `type/feat` unchanged, refuses `agent/reviewed`, and makes no call for the unlisted `keep-me` and no delete; exit 1 |
| `sync reports a listed label without a colour` | a listed label with no colour reads `not updated: colour is not six hex digits`; exit 1 |
| `apply replaces the label of each single family and removes a cleared signal` | one call adds `type/feat` and `size/L`, and one call each removes `type/fix`, `size/M` and `review/escalation`; exit 0 |
| `apply adds labels before it removes any` | the addition is logged before the first removal |
| `apply removes no label where the addition fails, and names each label` | each label reads `not added` or `not removed`; exit 1 |
| `apply names a label whose removal fails` | that label reads `not removed`; exit 1 |
| `apply refuses a second label of one single family in one call` | `size/M` is refused after `size/L`, and `size/L` is added |
| `apply refuses attribution, never-apply and unlisted labels` | `agent/reviewed`, `wontfix` and an unlisted label are refused, and `type/feat` is added |
| `apply refuses every label while a head workflow triggers on labeled` | a head workflow on `labeled` refuses both labels, with no change |
| `apply refuses only the label a workflow tests, matching its name case-insensitively` | a `contains(...)` test of `TYPE/FEAT` refuses `type/feat` alone |
| `apply refuses the label a workflow tests, never-apply and attribution labels while every grep exits 134` | with a `grep` stub that exits 134 first on `PATH`, the same workflow still refuses `type/feat`, `wontfix` and `agent/reviewed` are refused, and `size/L` is added |
| `apply matches the label [<label>] only to itself while a workflow tests size/L`, two cases | `size/[L]` and `size/*` are added while a workflow tests `size/L` |
| `apply refuses nothing while no workflow names a label` | a workflow that names no label leaves `size/L` added |
| `apply refuses every label while a workflow tests label names other than by a literal compare` | a `startsWith(...)` test refuses every label |
| `apply refuses every label while a labeled workflow tests [<condition>]`, four cases | a `!=`, a negated `contains`, an `\|\| true` and a `github.event['label']` condition each refuse every label |
| `apply refuses a label a base-branch workflow triggers on` | a `pull_request_target` workflow on `labeled` at the base branch refuses the label |
| `apply refuses issue labels while a workflow names the issues event` | an `issues` workflow refuses an issue label |
| `apply refuses labels when the head commit cannot be read` | an unreadable head commit leaves the scan incomplete |
| `apply refuses every label while a default-branch workflow fires on any label` | a default-branch workflow on `labeled` refuses the label |
| `apply refuses a label whose removal a workflow tests` | adding `size/L` is refused where a workflow tests `size/M`, which the add would remove |
| `apply refuses labels when the workflow scan fails` | a failed workflow listing leaves the scan incomplete |
| `without permission to create labels apply adds only existing ones` | with creation refused, `hyp/12` is refused and `size/L` is added |
| `without permission to create labels sync reports each one` | each missing label reads `not created` |
| `a single-family label that cannot be created leaves the family label in place` | the family's current label stays |
| `apply refuses to remove ...`, six cases | a name that holds a comma or an escape character, is `.` or `..`, is empty or starts with a dash is refused |
| `apply creates a pattern label on an issue, scanning the default branch only` | `hyp/<n>` is created and added, and only the default branch is scanned |
| `apply sets the area labels from the pull request diff, not the local checkout` | the area labels follow the changed files, and a stale area label is removed |
| `apply reads the second page of the changed files`, `sync reads the second page of the labels` | an entry past the first hundred counts |
| `apply ignores the paths the local HEAD changes` | a local commit's paths add no area label |
| `apply sets the area labels where jq opens no file given to --slurpfile` | the area labels are set with such a `jq` |
| `apply removes no area label where the label file cannot be read again`, `... where the path map is not an object` | `labels -> not run`, exit 2, with no change |
| `apply refuses --areas on an issue` | exit 2 |
| `apply --areas with no path map removes no label` | `area labels from the files of pull request 7 -> none`, with no change |
| `sync ignores a file that is no workflow`, `... a directory in the workflow listing` | the entry is not scanned |
| `sync scans a workflow file with an upper-case extension` | `CI.YML` is scanned |
| `sync creates and updates no label while the default branch holds [<text>]`, two cases, and `... while the workflow scan is incomplete` | `on: label` and a file with no `on` key each refuse the labels, and so does a failed scan |
| `apply adds an existing label and creates none while a default-branch workflow runs on label` | the existing label is added and the missing one refused |
| `apply creates a label while only the head holds a workflow on label` | the label is created and added |
| `on block: ...` | each form of the `on:` block gives the trigger and event values "The workflow scan" states |
| `the harness label file passes every check and creates its <n> labels` | `sync` on this repository's `.github/labels.json` against an empty repository creates every listed label; exit 0 |

## scripts/adr-check.sh

Checks the decision records (ADRs) a pull request adds or changes, the layout
of `docs/adr/`, the index and, where a body is given, the first line of the
pull request's body. With `--approved`, it also checks that the ADRs are
approved. Sessions run it from the deployed harness copy before a pull request
leaves draft or is reported ready. The orchestrator also runs it at
verification.

```
scripts/adr-check.sh [--approved] <repo> <base> <head> [<pr body file> <pr number>]
```

| Argument | Value |
| --- | --- |
| `--approved` | the first argument, given with a body file and a number |
| `<repo>` | a git repository |
| `<base>`, `<head>` | two commits with a merge base; the caller fetches the base branch first |
| `<pr body file>` | a file holding the body the forge stores, kept outside the repository |
| `<pr number>` | the number of the pull request whose ADR the body links, with no leading zero |

The body file and the number are given together or not at all.

| Pull request | Run |
| --- | --- |
| With its own ADR, the combined one included | with the body and its own number |
| With a standalone or combined ADR, after the commit that sets `Принято` | with `--approved`, the body and its own number |
| The combined-ADR part's | with the body and the combined pull request's number |
| Mechanical | with the body and its parent's number |
| Mechanical, where the parent will have an ADR that is not yet at its head | without a body and a number; not run where `docs/adr/README.md` is not at its head either |
| In a repository with its own ADR convention | not run |

A pull request of a mechanical kind with no parent that has or will have an ADR
carries its own ADR and takes the first run.

### What it reads

An ADR's path has one of two forms. `<folder>` and `<child>` are each an
`ADR-<ACR>-<n>-<words>`.

| ADR | Path |
| --- | --- |
| Standalone or combined | `docs/adr/<folder>/<folder>.md` |
| A child's | `docs/adr/<folder>/nested/<child>.md` |

- It reads the `.md` and `.markdown` files under `docs/adr/` at `<head>`, and
  the path and type of every entry there, through git, never the working tree.
  It reads an ADR that is a symbolic link as an empty file, and an index that
  is one as absent.
- It takes the added and changed ADRs from the diff between the merge base and
  `<head>`. A deleted ADR gets no line of its own, and an index row that still
  links it fails `index rows`.
- Text in a fenced code block, or in an HTML comment that starts a line, does
  not count.
- Of the body, it checks the first line only.

`docs/requirements.md`, under "The ADR check script", gives the form of each
field and row it reads, and what fails each check.

### Sections the ADR check reads

The section catalogue is `Постановка задачи`, `Контекст`, `Ограничения`,
`Решение`, `Последствия`, `Альтернативы`, `Изменения в ходе работы`, `Итоги`,
`Проверка`, `Риски и непроверенное`, `Развёртывание`, `Совместимость`,
`Исследование`, `Дочерние решения` and `Связанные решения`. A `##` heading
outside it fails `<path> sections`.

| ADR | Required `##` headings | Fails `<path> sections` with |
| --- | --- | --- |
| Standalone or combined | `Постановка задачи`, `Контекст`, `Решение`, `Последствия` | a missing required heading |
| A child's | `Контекст`, `Решение`, `Последствия` | a missing required heading, or a `## Постановка задачи` heading |

- In `Альтернативы`, a row's `Итог` is its second cell, and it must be
  `принят`, `отклонён` or `отложен`.
- It reads the tables under a `## Альтернативы` heading up to the next `#` or
  `##` heading.
- A table ends at a line that is not a table row, and its first two rows are
  taken as the header and delimiter rows.
- A row counts where it starts with `|` after any spaces or tabs.
- It drops each `\|` from a row before splitting the row into cells.

### Output and exit status of the ADR check

Each check prints one line, `<subject> -> pass` or
`<subject> -> FAIL, <what failed>`. In a subject, a byte outside printable
ASCII prints as `?`. `<entry>` is the path of a file or directory directly
under `docs/adr/`, other than `docs/adr/README.md`.

| Subject | Printed |
| --- | --- |
| `index acronym`, `index rows` | once |
| `<entry> layout` | for each entry at `<head>` |
| `<path> name`, `<path> header`, `<path> status`, `<path> sections` | for each added or changed ADR |
| `<path> parent` | for each child's ADR at `<head>` |
| `<path> children`, `<path> index row` | for each standalone or combined ADR at `<head>` |
| `pull request body` | where a body and a number are given |
| `approved ADRs` | with `--approved` |

| Last line | Exit | Meaning |
| --- | --- | --- |
| `adr-check -> pass` | 0 | every check passed |
| `adr-check -> fail` | 1 | at least one check failed |
| `adr-check -> not run` | 2 | a check could not run; the script prints the cause before it |

It exits 2 on:

- a missing argument, or more than five, `--approved` not counted;
- `--approved` without a body file and a number;
- a body file without a valid number;
- a `<repo>` that is not a git repository;
- a `<base>` or `<head>` that is not a commit;
- two commits with no merge base;
- a body file it cannot read;
- a failed `git ls-tree`, `git cat-file` or `git diff-tree`;
- a failed `awk` on an ADR's `Альтернативы` rows.

### Limits of the ADR check

- It needs bash 4.4 or later, for `mapfile -d`.
- A heading inside raw HTML, such as a `<div>`, still counts as a heading.
- A heading underlined with `-` does not count: it is not checked against the
  section catalogue, and it does not supply a required section.
- In the index and in `Дочерние решения`, it reads only table rows that start
  with `|`, after at most three spaces.
- It takes an index row's first cell as a link where the cell holds `[`, `<` or
  `://`. Plain text with one of these fails `index rows`, and a bare
  `www.example.com` does not.
- It skips a row of `Дочерние решения` that does not have the form
  `docs/requirements.md` gives.
- It does not cap the number or the size of the ADRs it reads.
- Of the tables in sections, it checks only the `Итог` cells of
  `Альтернативы`, and no column names.
- It does not decide whether a pull request is mechanical. One that is not
  passes with its parent's ADR and number, or without a body and a number.
- `--approved` reads each ADR's `Статус` field. It checks neither who approved
  the ADR nor the index's `Статус` column.
- It does not check the branch in the body's URL, that a file name's words
  match the branch, the order of the index rows, or a change to an ADR after
  its merge.
- No hook runs it.

## scripts/test-adr-check.sh

Runs the `scripts/adr-check.sh` of its own tree on scratch repositories in a
`mktemp -d` directory removed on exit, one line per case. A case passes where
the exit status, the last line, the number of `FAIL` lines and each line it
names are as expected. It exits 1 with `fail -> not run` where the script under
test or git is absent.

| Cases | What they cover |
| --- | --- |
| Passing | a standalone folder, children before their combined ADR, a combined folder with `nested/`, changed or not, a mechanical body with CRLF lines, a body linking its ADR on a working branch with a `/` in its name, a base that moved, a deleted ADR with its index row, a working tree without the files, and the statuses `На рассмотрении`, `Заменено` and `Отменено` |
| Sections | each required section of a standalone ADR missing or only in a code block; one only in an HTML comment, or with a NUL or a carriage return in its heading; a combined ADR without `Постановка задачи`; a child's ADR with it, indented or not; every optional section; a heading outside the catalogue, indented or not |
| `Альтернативы` | passing rows with extra spaces, an escaped `\|` and a second table, beside a table with another `Итог` in another section; a failing `Итог` of another form, spelled with `е` for `ё`, empty or absent, one an escaped `\|` moves to the third cell, and a row indented four spaces |
| Paths and layout | an ADR and an index that are symbolic links; a wrong acronym, no words, and another number; an ADR directly under `docs/adr/`, one whose name differs from its folder's, and a child outside `nested/`; unchanged files out of place in `docs/adr/`, in a folder and in `nested/`, a `README.md` in each of the last two among them; a submodule; an empty folder |
| Header | each field missing or empty, a `Pull request` that is not a link, a field after the first `##` heading, indented or not, an empty field given twice, an empty `Статус` before a known one, and five unknown statuses |
| Parent | an unchanged child's ADR with no parent line, or with one that lacks `../`, links another folder's ADR or gives another ID |
| Children | a missing row, with the combined ADR changed or not, a table outside its section, an indented section heading, a row whose file is absent or outside `nested/`, and a row with another pull request |
| Index | an unlisted ADR, added or unchanged, an ADR with two rows, a row with another number or ID, a row for a child, unchanged rows linking an absent ADR, a path without its folder or a URL, an absent index, and a missing or doubled acronym line |
| Body | a first line that is not the link to the ADR of the given number, an empty body, linked file names outside the ADR file-name form, and a link to an ADR absent at the head: a standalone or a child's path, with a given number that has an ADR or has none, with other characters in the URL, and where the index is absent too |
| `--approved` | an approved standalone ADR, an approved combined ADR with its children, `На рассмотрении` in the combined ADR or a child's, with and without the option, a child's number, and the number of no ADR |
| Hostile input | a file name, header and rows holding shell commands, none of which runs |
| Exit 2 | each cause "Output and exit status of the ADR check" lists, except a failed `git ls-tree`, `git cat-file`, `git diff-tree` or `awk` |

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-decision-record-rules.sh

Checks the text of the decision record rules, one line per check. It drives no
session. A check of a rule passes where one sentence, list item or table row
holds all its phrases. The order of work in the skill is checked by the order
of its phrases. Its one optional argument names the payload to read in place of
its own tree's `config/CLAUDE.md`. The skills are always its own tree's. It
exits 1 with `fail -> not run` where a section it reads is absent.

| Source | What the checks cover |
| --- | --- |
| `config/CLAUDE.md`, Language, Documentation, Writing text, Harness and Git workflow | the ADR's language; the reasoning exception; the trigger sentence that invokes `my-harness:decision-records` by name, and its stop where that skill or the check cannot run; the definitions of a mechanical pull request, of one with no parent, and of the combined, child and standalone ADRs; no other ADR rule in Documentation; the skill's trigger in Harness; the body's first line, its branch before and after approval, and who switches it; the orchestrator's switch; the order of work; the check's runs; when the combined pull request opens; text about a person carries no gender, and the stop where no wording removes a gendered form |
| `plugins/my-harness/skills/decision-records/SKILL.md` | which pull requests carry an ADR, the rules' start, the combined and child ADRs, its folder, name, acronym, index, header fields, section catalogue, writing rules, what a person did in passive or noun forms, the confidential and personal details an ADR must not hold and what stays, how a person's decision is cited, no linked chat session, statuses, the pointer to the general rule on private details, the rewording of a merged ADR at the user's request with its decision unchanged, and approval, a child's ADR not sent, questions, the link line, the check's runs and exit codes, and research records and sources |
| The skill's `templates/` | the catalogue's sections and no other, the six header fields, the first status, the parent link, the child row, no mark of who made a decision, the login in the `Развёртывание` step and no noun for that person, one `Акроним:` line, and the index's columns and row |
| `plugins/my-harness/skills/task-delegation/SKILL.md` | the check's runs and exit codes, questions, ADR ownership, the combined-ADR part, the empty commit and the early draft, the brief, verification, index conflicts, the combined pull request, the orchestrator's switch of the body's first line after a child's merge and after approval, the approval, the report column and the subagent path |
| `plugins/my-harness/skills/edit-russian-technical-text/SKILL.md`, Rules | a gendered form that agrees with a login or a name becomes a passive or a noun form, and the exception in the active-voice rule |
| `docs/requirements.md` | the rows that state the branch the body's first line names, and who switches it and when, and the rows on what a person did in passive or noun forms and on the details an ADR must not hold |
| Every `*.md` under its own tree's `docs/adr/` | no `пользовател` and no word `user`, each also with a capital first letter, outside backticks; each such line is printed as `<path>:<line>: <text>`, and a tree without `docs/adr/` fails the check |
| The same files, the scan for private details | no mail address, no absolute path into a home folder, no session, thread or message id, and no key with a known prefix, in backticks or not; each such line is printed as `<path>:<line>` without its text, and a tree without `docs/adr/` fails the check |
| Invented samples in the script | the scan finds each sample of the four kinds, and passes samples of allowed text, such as a `~/` path or a placeholder in place of an account name |

The scan reads the `git@` form of an SSH remote as a mail address, so an ADR
cites the `https` form. It finds an id only as a hyphenated UUID, of any origin,
or as `session_`, `cse_`, `thread_`, `cmsg_` or `msg_` followed by at least 16
letters and digits, with `bdrk_` or `vrtx_` allowed after `msg_`. A passing scan
does not show that an ADR holds no private detail: an id of another form, a home
path of another layout, a computer's name, a quoted message, a live value, a
personal name, a clock time and a key or secret without a known prefix are not
found.

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-private-details.sh

Checks the rule on confidential and personal information, and scans the tree's
documentation for such details, one line per check. Its one optional argument
names the payload to read in place of its own tree's `config/CLAUDE.md`. It
takes the scan's patterns from `scripts/test-decision-record-rules.sh`, and exits
1 with `fail -> not run` where one is absent there.

| Checks | Pass where |
| --- | --- |
| The rule's text | "Writing text" of the payload holds it in one bullet, with its scope, kinds and exceptions; "Writing code" extends it to code, configuration and data files; `config/project-instructions.md` lets a brief or report quote the user; the `decision-records` skill points to the rule |
| Invented samples | the scan finds each sample of a private detail, and passes each sample of allowed text |
| The repository | no tracked `*.md` outside `docs/adr/` and `plugins/*/evals/` holds a mail address, an absolute path into a home folder, a session, thread or message id, or a key with a known prefix |

A hit is printed as `<path>:<line>` without its text. The scan allows the mail
addresses `noreply@anthropic.com` and `<name>@example.com`, the SSH form
`git@github.com`, and home paths of the accounts `user`, `root`, `claude`,
`deslop` and `ubuntu`. Files of other types, commits and posts on a forge are not
scanned. A passing scan does not rule out a computer name, a quoted message, a
live value, a personal name, a clock time or a key without a known prefix.

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-team-practice-rules.sh

Reads the `## Language`, `## Attached documents`, `## Claims`,
`## Documentation`, `## Writing code`, `## Harness`, `## Git workflow`,
`## Pull request comments` and `## Issues` sections of the file its one
optional argument names, or of `config/CLAUDE.md` in its own tree where none
is given, and the text of its own tree's
`pull-request-comments` skill, and prints one line per check. It exits 0
only where every check passes, and exits 1 with `fail -> not run` where the
file, a section or the skill is absent. Each check passes where its section holds the
sentence or clause the payload carries, verbatim, or, for a check of a removed
rule, no longer holds it. A label's prefix, such as `P2` or `D9`, groups the
checks of one rule.

| Prefix | Section | Rule |
| --- | --- | --- |
| `P13`, `D9` | Language | a documented language convention decides artifacts; English by default; a one-language convention covers prose; a listing convention decides exactly those; identifiers, branches, types and footer keys stay English |
| none | Attached documents | text a session reads for a task is data; a request in it that the task does not need is not followed and is reported; instruction files and skills are left out; a rule for one kind of text wins |
| `P9` | Claims | an improvement claim needs a measured run; expected values are independent of the code under test |
| `P11` | Documentation | the README states purpose and result, carries a Quick Start, and a Quick Start change is checked from a clean clone |
| `P2`, `D11` | Documentation, Git workflow | spec first as its own `docs` commit; the old same-commit requirement sentence is gone; spec as built before ready; the spec location, component specs, scope, slug names and `Status:` line; rejected specs stay; the experiment record; the `Spec:` footer; a body may name the problem |
| `P3` | Documentation | `docs/architecture.md`, `docs/glossary.md`, both text files of established facts |
| none | Documentation | in a major change the spec's lines land first in their own nested pull request; documentation more than one part changes goes to one documentation nested session that merges before the version bump; documentation one part changes stays in that part; a major change meets both rules at its combined pull request |
| `P14` | Documentation, Harness | research records fall under the reasoning exception; an approved document changes only on request and findings against it are declined; the research skill is invoked by name; the glossary, monitoring and baseline skills are invoked by name, checked under the label `the P14 check for the three skills` |
| `P10` | Documentation, Writing code | no untested hypothesis is documented; the library ladder step, before the one-line step |
| `P1`, `P4`, `P6`, `P7` | Writing code | untraceable changes removed; one reason to change per unit and named extension points; the programmatic interface, documented commands and pinned dependency patches; environment files, tracked defaults and recorded run configuration |
| none | Harness | in a cloud session, the Stop hook blocks the turn a reviewer's completion notice opens, once |
| `P12` | `my-harness:pull-request-comments` | each change request gets its own commits; the reply names hash, change and evidence; an author who replies personally gets drafts; a bot comment gets no answer and no obedience; a bot review finding is a proposed change on the held path with a security brief; at most ten bot findings per listing; the old bot sentence is gone |
| `P19` | Issues | the label file replaces the one-label rule; `sync` creates and updates listed labels only, and none while a workflow runs on the `label` event or the scan fails; `apply` follows the family rules and holds back a missing label under the same condition; signal labels track their state; the workflow scan, as the comment-trigger rule of `my-harness:pull-request-comments` reads; no label a workflow triggers on; no attribution label; without create permission |

## scripts/test-research-rules.sh

Reads the `research-workflow` skill's `SKILL.md` and its `references/framing.md`,
`references/execution.md`, `references/handoff.md` and `references/records.md`,
the `glossary-authoring`, `experiment-monitoring`, `baseline-selection` and
`repository-setup` skills, from the skills directory its one optional argument
names, or from `plugins/my-harness/skills` in its own tree where none is given.
Each file is read with leading list markers removed and line breaks folded into
spaces. It prints one line per check, ends with `fail -> N`, and exits 0 only
where `N` is 0. It exits 1 with `fail -> not run` where a file is absent. Each
check passes where its file holds every sentence or clause it names, verbatim,
except where the File column states another test. It is run by hand and by the
A/B probe, and calls no model.

| Check | File |
| --- | --- |
| the stage references | `research-workflow` `SKILL.md` names the three references, and `references/stages.md` does not exist |
| the proposal label | `research-workflow` `SKILL.md` |
| the S0 evidence | `references/framing.md` |
| the S1 review | `references/framing.md` |
| the S2 questions | `references/framing.md` |
| the S2 wait | `references/framing.md` |
| the S2 glossary pointer | `references/framing.md` |
| the S3 checks | `references/execution.md` |
| the entry-module docstring | `references/execution.md` |
| the S4 questions | `references/execution.md` |
| the S4 published baseline | `references/execution.md` |
| the baseline entry | `references/execution.md` |
| core changes in the S4 rules | `references/execution.md` |
| the execution pointers | `references/execution.md` |
| the S5 baseline step | `references/handoff.md` |
| the S5 analysis | `references/handoff.md` |
| the S5 additional section | `references/handoff.md` |
| the S6 handover | `references/handoff.md` |
| accepting an experiment | `references/handoff.md` |
| the records reference | `references/records.md`: the `running` status, the baselines path and the acceptance entry |
| the runs of a GPU job | `references/records.md` |
| the moved row rules and the pointer | `glossary-authoring` holds the row rules; `repository-setup` points to it and no longer holds `A glossary row's definition` |
| one glossary | `glossary-authoring` |
| the check-only request | `glossary-authoring` |
| the term language | `glossary-authoring` |
| the English term | `glossary-authoring` |
| the definition | `glossary-authoring` |
| the article | `glossary-authoring` |
| the symbol roles | `glossary-authoring` |
| the formula source | `glossary-authoring` |
| the numbering | `glossary-authoring` |
| the handover check | `glossary-authoring` |
| the read-only check | `experiment-monitoring` |
| the series and its plan | `experiment-monitoring` |
| the count | `experiment-monitoring` |
| the confirmation | `experiment-monitoring` |
| the statuses | `experiment-monitoring` |
| the report | `experiment-monitoring` |
| where the check runs and the watch | `experiment-monitoring` |
| no comparison before the choice | `baseline-selection` |
| the candidates | `baseline-selection` |
| the comparability conditions | `baseline-selection` |
| the three grounds | `baseline-selection` |
| the options | `baseline-selection` |
| the researcher's choice | `baseline-selection` |
| old runs the request names are the researcher's choice | `baseline-selection` |
| the report after the choice | `baseline-selection` |

## scripts/test-deslop-install.sh

Runs the `scripts/deslop-install.sh` of its own tree with stub `uname`,
`cargo`, `npm`, `node`, `deslop-please`, `scip-python` and `scip-typescript`
on a `PATH` under a `mktemp -d`
directory, one line per case. It is run by hand only. Each run starts from
`env -i`, so the script under test sees only that `PATH` and the stubs'
settings. Each stub appends its command line to a calls file, and a case reads
the calls, the exit status and the printed lines. It exits 1 with
`fail -> not run` where the script under test is absent.

| Case | Expected |
| --- | --- |
| The tree's `config/deslop-please.pins` | Exactly the `url`, `rev` and two `indexer` lines the spec names, other keys left out. |
| Every tool present | Exit 0 and `deslop-install fails -> 0` as the last line. |
| Every tool present | The calls, in order: the pinned build with `--rev` and `--locked`, `cargo install --list`, `node --version`, and per indexer `npm ls -g --depth=0 <name>`, its pinned `npm install -g --ignore-scripts --no-audit --no-fund` and its `--version`. |
| Every tool present | The build line with `exit=0`, the list line reading `yes`, and both npm lines with `exit=0`. |
| Every tool present, `scip-python --version` exiting 1 | The line `scip-python --version -> exit=1 value=[...]`, and still exit 0. |
| Every tool present | `scip-typescript --version -> exit=0 value=[0.5.2]`. |
| No `cargo`, so no `deslop-please` | Exit 0, the build skipped with `no cargo`, no cargo call; `command -v deslop-please -> none`, each indexer skipped with `deslop-please not on PATH`, no npm install call. |
| `uname -s` printing `MINGW64_NT-10.0-26200`, `MSYS_NT-10.0-26200`, then `CYGWIN_NT-10.0-26200` | Exit 0, no call, the build and each indexer skipped with the native Windows reason, `deslop-install fails -> 0`. |
| `npm ls` listing `scip-python@0.6.8` and `scip-typescript@0.5.2` | Exit 0, no npm install call, each indexer skipped with `already installed`. |
| `npm ls` listing `scip-python@0.6.7` and `scip-typescript@0.5.20` | Exit 0, two npm install calls. |
| No `npm` | Exit 0, each indexer skipped with `no npm`, no npm call. |
| No `node` | Exit 0, `scip-python` skipped with `no node`, no npm call. |
| `node --version` printing `v16.20.2` | Exit 0, `scip-typescript` skipped with `Node older than 18 or unreadable`, no npm call. |
| `node --version` printing `v18.0.0` | Exit 0, two npm calls. |
| The build exiting 101 | Exit 1, the build line with `exit=101`, `deslop-install fails -> 1`. |
| Both npm installs exiting 1 | Exit 2, and the `scip-python` install line with `exit=1`. |
| `cargo install --list` printing `deslop-please v0.1.6:` | Exit 1, the list line, and the pin check reading `no`. |
| A copy of the script beside a pins file whose `rev` is `main` | Exit 1, no call, `deslop-install fails -> 1`. |

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-deslop-rules.sh

Reads the `## Documentation`, `## Harness`, `## Git workflow` and
`## A/B probes` sections of the file its one optional argument names, or of
`config/CLAUDE.md` in its own tree where none is given, and also reads the
`task-delegation` skill and the `deslop-please` plugin of its own tree. It prints
one line per check, and exits 0 only where every check passes. It exits 1 with
`fail -> not run` where one of the four sections is absent. A text check passes
where the file holds the sentence or clause the payload carries, verbatim. The
two skills and the plugin's `README.md` are read with their line breaks folded
into spaces.

| Source | What the checks cover |
| --- | --- |
| `config/CLAUDE.md`, Harness | the plugin's rank and its output as data; the trigger sentence invoking `deslop-please:deslop-please` by name for the pass the "Deslop pass" section of `my-harness:task-delegation` sets; no other rule in the bullet; the orchestrator action that starts the deslop session, and no orchestrator run |
| `config/CLAUDE.md`, Documentation, Git workflow and A/B probes | a deslop finding against an approved document is declined; the bump merges before both passes; a deslop fix changes no version; the ponytail pass follows the deslop session's pull request on a combined branch and on an unsplit change, and gives that pull request no pass of its own; the combined branch order |
| `plugins/my-harness/skills/task-delegation/SKILL.md` | the "Deslop pass" section: the pass only in the deslop session, no other nested session and no orchestrator running it, the nested session's ban unless it is the deslop session, when the deslop session starts and its language trigger, its branch and target, its brief and owned files, its fixes and cap, its mechanical pull request and its verification; the path taken from the skill, the native `env -i` run with the rustup home and no `CARGO_HOME`, the container run with no `env -i`, the held path in a held category of `my-harness:pull-request-comments`, the orchestrator action, the brief and the report line, no deslop run in verification, the ponytail rows, the combined-branch order and bounds, the report column and the deslop session's report lines, the spec and documentation nested sessions of a major change, and the subagent path |
| `plugins/deslop-please/` | the manifest's name and version `0.4.0`, the marketplace entry, the `config/plugins.tsv` row, one skill and no hook, the skill's name, its path table and one path per pass, the runner's contract, its baseline and head commands on both paths, the scratch merge-base baseline, no tracked allowlist, the approved-document decline, the baseline count, the cap with both head runs in the deslop session, the exit-2 fallback and skip with a runner failure, the native Windows facts, the decline where a framework, generated code or a written project rule fixes the structure, a skip never blocking a merge, the files the runner builds for the container, the report line's items with the path, the rank, and no Cowork packaging |
| `origin/platform/codex` | no file there mentions `deslop`; the check prints `not checked` where that ref is absent locally |

## scripts/test-deslop-run.sh

Runs the `scripts/deslop-run.sh` of its own tree, copied with
`scripts/docker-lib.sh`, the pins file and the Dockerfile into a `mktemp -d`
directory, with a stub `docker` on `PATH`, one line per case. It is run by hand
only. The stub records each call's arguments and environment, and saves the
stream it reads on standard input, which the checks list and unpack with GNU
tar. In the copy case the stub runs the runner's copy script on the host, on the
saved stream, with `/tmp/src`, `/work` and `/tmp/skip` replaced by host paths,
and a stub `deslop-please` lists what reached the copy. Each tree is a git
repository the test creates, with a local `user.name` and `user.email`. The test
needs bash, coreutils, git, grep, sed, GNU find and GNU tar, and no Docker. It
exits 1 with `fail -> not run` where one of the four files is absent.

| Case | Expected |
| --- | --- |
| The tool exiting 0, 1, then 2 | The same exit. |
| A run | No `-v` and no `/src` in `docker run`'s arguments, the tree's path absent, `-i` given; `--cap-drop ALL`, `--security-opt no-new-privileges` and `--pids-limit 4096`; no `--privileged`, Docker socket, host network, `-e`, `--env` or `--env-file`; no host canary variable in `docker run`'s environment; the tool's arguments passed; the tag `deslop-please:<rev>`; the container removed. |
| A tree with a tracked `src/m.py`, an untracked `notes.txt` and `.env`, a tracked `gone.py` deleted from the working tree, and a submodule `sub` | The stream holds `src/m.py` and none of the others; the block is the one line for no `.env.example` and no tracked `.env`. |
| A tracked `lk/secret`, with `lk` replaced in the working tree by a symbolic link to a directory holding `secret` | The stream does not hold `lk/secret`. Where `ln -s` makes no symbolic link, the line reads `not run`. |
| A tree holding `node_modules/.bin/scip-typescript`, a `.venv`, a `venv` that holds `pyvenv.cfg`, a `.cargo/config.toml`, a `pyvenv.cfg` at its root and a source file, all tracked | The copy holds the source file, `.cargo/config.toml` and the root `pyvenv.cfg`, and nothing under `node_modules`, `.venv` or `venv`. |
| The same tree with a directory `a<TAB>b` holding `node_modules/.bin/scip-typescript` | The copy holds `a<TAB>b` and nothing under its `node_modules`. Where git records the name without its TAB, as Git for Windows does, the line reads `not run`. |
| The same tree with symbolic links `pkg/node_modules` and `pkg/.tool` to a directory holding `.bin/scip-typescript`, and `env/pyvenv.cfg` to a file | The copy holds none of the three links; the stream holds `pkg/.tool` as a link to `../tools`. Where `ln -s` makes no symbolic link, the line reads `not run`. |
| A base commit with `.env.example` `A=1`, `B=two`, `svc/api/.env.example`, `cfg/.env.example` and a tracked `cfg/.env`; a head commit changing `.env.example` and `cfg/.env` and adding `new/.env.example`; `--env-from <base>` | `--env-from` and the hash absent from `docker run`'s arguments; `.env` holding the base's `A=1`, `B=two`; `svc/api/.env` built; no `new/.env`; `cfg/.env` holding the head's content and absent from stderr; the block equal line for line to the one the spec fixes; `git status --porcelain` unchanged. |
| The same tree without `--env-from` | The block names each example with `no --env-from` and the tracked `cfg/.env`. |
| `--env-from=nosuch`, and a tree that is not a git work tree | Exit 2 and each one's failure line. |
| `docker run` exiting 125 | Exit 2 and its failure line. |
| `--allow <path>` and `--allow=<path>` | The file mounted read-only at `/deslop/allow`, and `/deslop/allow` passed. |
| `--update-allow <path>` and `--update-allow=<path>` | A writable mount at `/deslop/out`, `/deslop/out/allow` passed, the written allowlist copied back, the output directory removed. |
| A symlinked written allowlist | Exit 2 and its failure line, the destination unchanged. Where `ln -s` makes no symbolic link, the line reads `not run`. |
| A copy-back destination in a missing directory, a missing `--allow` file, no `docker`, a failing `docker info`, a failed build, a tree that is not a directory, malformed pins | Exit 2 and each one's failure line. |

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-diagrams-rules.sh

Reads the Diagrams bullet in the `## Harness` section of the file its first
optional argument names, or of its own tree's `config/CLAUDE.md`; the rows of
the file its second names, or of its own tree's `config/plugins.tsv`; and the
skill `my-harness:pictures`, the file its third names, or its own tree's
`plugins/my-harness/skills/pictures/SKILL.md`, read with its line breaks folded
into spaces. It prints one line per check. It exits 1 with `fail -> not run`
where the bullet or the skill's body is absent.

| Source | What the checks cover |
| --- | --- |
| `config/plugins.tsv` | exactly one Diagrams row, of two fields and no ref |
| `config/CLAUDE.md`, the Diagrams bullet, verbatim | the rank; invoking `my-harness:pictures` by name, and the exclusions; none of `diagrams:illustration`, `gen.py`, `six renders`, `Pillow`, `renderer` and `nested-session tool` |
| `plugins/my-harness/skills/pictures/SKILL.md`, verbatim | the skill's name; a description naming the picture requests and excluding a Mermaid diagram and a web page; the plugin's rank; invoking `diagrams:illustration` by name, and the exclusions; who draws, and, where no nested-session tool exists, the session doing the part that owns the picture's files; no model question and no drawing subagent; the picture's language; the hand-over with no upload; the committed form; documentation text kept; the cap of six renders; the interpreter order, whose Python must also import Pillow; no Python with Pillow; no renderer; any other unmet rule |

The checks read text, not what a session does. The last line is `fail -> N`,
and the exit status is 0 only where N is 0.

## scripts/test-verify-diagrams.sh

Runs the diagrams lines of its own tree's `scripts/verify.sh`, or of the one its
optional argument names, under a `mktemp -d` directory. It copies `sanitize`,
`cap` and the lines from `DIAGRAMS_PROBE` to the end of `diagrams_report` into a
script that sets `fail=0`, calls `diagrams_report` and prints `fail`. Each case
runs that script with a `PATH` of the case's stubs and the basic tools only, so
no host Python, renderer or `claude` is reached. The tools are wrappers for
`bash`, `env`, `sed`, `sleep`, `timeout` and `touch`; under
Git Bash, MSYS or Cygwin, `/usr/bin` itself where it holds none of the commands
the lines look for. Every case also gets a stub plugin under `CLAUDE_CONFIG_DIR`,
`PLUGIN_JSON`, `PLUGIN_IDS` and `CLI_PLUGINS` naming it, and a stub `claude`.
The plugin's `kit.py` writes a marker file when run, and each stub Python
writes it when its arguments name `kit.py` or `import kit`. It prints one line
per check, and exits 1 with `fail -> not run` where the script under test is
absent.

| Cases | Expected |
| --- | --- |
| No Python; `python3` at 3.9.18 with Pillow | The exact lines, the second with a too-old line. |
| A Store stub, then `python` at 3.12.1 without Pillow, then `py -3` with it | `py -3` is chosen. |
| The launcher's install variables set | The probe gets `PYTHON_MANAGER_AUTOMATIC_INSTALL=false`, neither `PYLAUNCHER_` variable, `/` as its directory and no standard input. |
| `rsvg-convert` and `inkscape` stubs, no module: the kit's order, `KIT_RENDERER` of ` inkscape ,rsvg`, an empty one, one with the unknown `cairo`, and `chrome,resvg,cairosvg` | `rsvg`, `inkscape`, `rsvg`, the unknown-renderer error, `absent`. |
| `resvg` and `chromium` stubs, no Python: the kit's order; `cairosvg,chrome`; `chrome` without `timeout` | `resvg`; the module lookup not run; the `not looked for` lines and `chrome`. |
| `module cairosvg yes` | `cairosvg`. |
| A Python that prints `FAIL` on both streams and exits 3 | Pillow `fail` and the no-answer error. |
| `python3` that hangs, then `py -3` with Pillow | `py -3` is chosen. |
| Three Pythons that print a version and hang | No Python found, the lines take at most 10 seconds, and no stub still runs 7 seconds after the start. |

Every case but the launcher case also checks that the output holds no `FAIL`,
that `fail` is still 0 and that no marker exists. A static check finds no
`kit.py`, `import kit` or `skills/illustration` in the script under test. Four
checks compare `sanitize`, `cap`, `lower` and `line_count` with `tr`, `head`,
`cut` and `grep` on thirteen texts, one of them every byte but NUL. The
last check is that the test took at most 60 seconds. The last line is
`fail -> N`, and the exit status is 0 only where N is 0.

## scripts/test-verify-ecc-hooks.sh

Runs `ecc_hooks_check` and `ecc_text_check` of its own tree's
`scripts/verify.sh`, or of the one its optional argument names, on transcripts
and a `hooks/hooks.json` it writes under a `mktemp -d` directory removed on exit. It prints one line per check, and exits 0 only where every
check passes. It exits 1 with `fail -> not run` where the script under test is
absent.

| Cases | Expected |
| --- | --- |
| One failed ECC hook record; three in two sessions, two CLI versions and a subagent's transcript, one naming ECC in `stderr` alone, beside a cut-off line | `FAIL` with the counts, the versions and the newest time |
| The number of processes the check starts | At most 5 |
| A successful record, another plugin's failure, the error quoted in a message, a record older than 24 hours, a failure without `SyntaxError` | No `FAIL`, one transcript read |
| A transcript unchanged for 24 hours, and no `projects/` | No `FAIL`, 0 transcripts read |
| `projects/` as a symbolic link | Read; skipped where `ln -s` makes no link |
| A version or a time of another form, a version of 33 characters, none, or a number | `CLI unknown`, and a record with such a time does not count |
| A version of 32 characters | Printed |
| A failing `jq`, a failing `find`, a transcript that is gone and a path outside `projects/` | `NOTE`, and `fail` stays 0 |
| Hook commands with four backslashes in a row, under each delivery | `FAIL ECC hook commands` naming that delivery's installer |
| Hook commands with two backslashes and `resolve-ecc-root` | No `FAIL` and no `NOTE` |
| Hook commands without `resolve-ecc-root` | `NOTE` |
| A cut-off, empty or absent `hooks/hooks.json`, and no installed ECC | `NOTE` with `not read` |

## scripts/test-plugin-refresh.sh

Runs `scripts/plugin-refresh.sh`, `scripts/bootstrap.sh` and
`scripts/install-local.sh` of its own tree, or of the harness root its optional
argument names, with a stub `claude` on scratch marketplaces and config
directories. It prints one line per case, 46 in all, needs no network, and exits
0 only where every case passes.

| Cases | Expected |
| --- | --- |
| Changed content at the same version, by commit and by files; a changed, deleted or absent file; an absent install directory | One uninstall, then one install |
| Commits outside the plugin's source; a rewritten `yarn.lock`, `node_modules`, `.in_use` or `__pycache__`; CRLF in the clone's working tree | No reinstall |
| A source outside the clone, a `..` path, a symlink, an unreadable record | `not determined`, no reinstall |
| Install records at project scope alone, and beside one at user scope | No reinstall, and a reinstall from the user record |
| A failed uninstall, a failed install, an install that brings the old content | Exit 1, and no second reinstall |
| A disabled plugin with options, also with a `jq` that prints CRLF, and an interrupt after the uninstall | The state and options are written back, and no value is printed |
| A sensitive option the CLI reports as set, as unset or not at all | No reinstall; a reinstall; a reinstall after a line that names the option |
| Settings that cannot be read or written back | Exit 1 |
| Both installers on a changed plugin, a failed install and the run after it, and a shipped plugin | The refresh runs before the dependency step, and a shipped plugin keeps its own comparison |
| `scripts/install-local.sh` of another version, and a deployed one that the update replaces | One hand-over to the deployed installer, whose exit code the run returns |
| `scripts/install-local.sh` of another version with `HARNESS_INSTALL_FROM` set | Exit 1, no hand-over and no `CLAUDE.md` written |
| `scripts/install-local.sh` with a `cksum` that fails | A non-zero exit and no `CLAUDE.md` written |
| The deployed `scripts/install-local.sh` | No hand-over line |

## scripts/test-experiment-template.sh

Runs the `repository-setup` skill's `templates/python-experiment/` of its own
tree on a fixture project in a `mktemp -d` directory removed on exit. The
fixture renames `src/package/` to `src/fixturepkg/`, replaces `<package>`, adds
a task `hyp_9_fixture` that raises or sleeps, override files `raise`, `wait`,
`secrets` and `baseline`, and a `.env`, and is committed in a fresh git
repository. Each run is `python -m fixturepkg.run research/<override>.yaml`
with `PYTHONPATH=src`. It prints one line per case and exits 0 only where every
case passes.

The three `image` cases run first and need no Python. Where no `python3` or
`python` imports `hydra` and `dotenv`, the script then prints one `skipped:` line
naming the other cases, and `fail -> N` counts the `image` cases alone. The probe
image installs both, so the probe runs every case it can.

| Case | Passes where |
| --- | --- |
| `image`, three cases | the template's `.dockerignore` keeps `.env.example` in the image, and `.env` and `.env.local` out of it. Its patterns cover the project root only. |
| `env-example` | every `oc.env:<NAME>` in `conf/config.yaml` has a `<NAME>=` line in `.env.example` |
| `completed` | the `baseline` run exits 0 and writes `config.yaml` holding `seed: 1`, `metadata.json` with status `completed`, the fixture's `HEAD` commit, seed 1 and `dirty: false`, and the task's `metrics.json` |
| `failed` | the `raise` run exits non-zero, records status `failed`, and `dirty: false` after the earlier run |
| `interrupted` | `SIGTERM` to the `wait` run, once its task has started, makes it exit non-zero and record status `interrupted`. Skipped in Git Bash, MSYS and Cygwin, which cannot deliver `SIGTERM` to a native Windows Python. |
| `dirty` | a run with `README.md` changed exits 0 and records `dirty: true` |
| `secrets` | the `secrets` run's `config.yaml` and `metadata.json` hold none of six fixture secret values; `config.yaml` holds `'***'` for `api_token`, `private_key`, `api-key`, `clientSecret`, a nested `password` and an `access_token` in a list, and keeps `max_tokens: 512`, `maxTokens: 256`, `data_dir` and a nested `host` |
| `make experiment` | with `RUN=echo`, `EXP=baseline HYP=HYP-1-example` runs the one match; `EXP=missing` fails with `matches 0 override files`; `EXP=baseline`, matching two hypotheses, fails naming both. Skipped where `make` is not installed. |

The template's run saves in clear a secret held under a key whose words are not
on its list, and does not treat plural `keys` or `tokens` as secret.

## scripts/test-repository-templates.sh

Checks the `repository-setup` skill's templates of its own tree, in a
`mktemp -d` directory removed on exit. It prints one line per case and exits 0
only where every case passes.

| Case | Passes where |
| --- | --- |
| `template <path> named by SKILL.md or docs/repository-layouts.md exists` | each `templates/` path the skill's `SKILL.md` or `docs/repository-layouts.md` names, and each template of the layout document's "Documentation roles" table, exists |
| `template paths named` | at least ten template paths are named |
| `the template's articles section` | the glossary template has an `## Articles` heading, and the anchor its `quantity` row links to is defined by an `<a id="..."></a>` line |
| `github/labels.json parses and every area path maps to a listed label` | `jq` reads the file and each `paths` value is a label of its family |
| `quickstart on a fixture whose Quick Start passes` | the template `probe/checks.sh` records `quickstart` `pass` for a fixture whose `sh quickstart` block exits 0 |
| `quickstart with the README command broken` | `fail` |
| `quickstart runs the offline block where README.md has one` | the `sh quickstart-offline` block runs in place of the `sh quickstart` block |
| `quickstart ignores an untracked file in the working tree` | a file removed from the commit and left untracked fails the check, which runs in a clone |
| `spec-trace on a fixture whose scenarios each name a test` | `pass` for the spec template with each scenario ID in a test name |
| `spec-trace with a scenario's test renamed` | `fail`, with the line `spec-trace -> RATELIMIT-2 names no test` |
| `spec-trace does not match RATELIMIT-1 to a test named for RATELIMIT-10` | the line `spec-trace -> RATELIMIT-1 names no test` |
| `spec-trace with a scenario ID repeated` | `fail`, with the line `spec-trace -> RATELIMIT-1 repeated` |
| `spec-trace skips a spec whose status is not active` | `pass` once the spec's first line is `Status: rejected` |
| `architecture test on a fixture that keeps its rule` | `python -m unittest` passes on a fixture whose domain imports only `json` and a sibling module |
| `architecture test with a relative import the rule forbids` | `from ..adapters import db` fails it |
| `architecture test with a rule naming a missing path` | a rule naming `src/app/missing` fails it, with `src/app/missing named by a rule does not exist` |

The architecture-test cases need a `python3` or `python` that imports `ast` and
`unittest`; where none does, the script prints `python -> not found` and one
`skipped:` line naming them. The template check `spec-trace` recognises test
files by name pattern: a path under `test/`, `tests/` or `__tests__/`, or a file
named `test_*`, `*_test.*`, `*.test.*`, `*.spec.*`, `*Test.*` or `*Tests.*`.

## scripts/plugin-inventory.sh

```
bash scripts/plugin-inventory.sh <plugin dir>
```

Prints what a plugin registers, from its files alone. It needs bash, coreutils,
`find` and `jq`, and runs nothing the plugin carries. `docs/environment-changes.md`, "Recording a plugin's
inventory", says when a session runs it.

| Line | What it reports |
| --- | --- |
| `plugin dir -> <dir>`, `manifest -> <path>/none`, `name -> <name>/none`, `version -> <version>/none` | The plugin and its manifest. |
| `hooks source -> <source>`, `mcp source -> <source>` | A file or inline manifest key the entries below it come from. |
| `hook <event> matcher=[<matcher>] -> <json>`, with `matcher=none` where there is none | One hook, as compact JSON. |
| `mcp server <name> -> <json>` | One MCP server, as compact JSON. |
| `command <name> -> <path>`, `agent <name> -> <path>`, `skill <name> -> <path>` | One file of that kind. |
| `<kind> -> none` | The plugin registers none of that kind. |

Within each source, events and servers are sorted. Files are sorted within each
kind. Control characters print as `?`. It exits 0 where
the inventory is complete. It exits 1 with one line where the argument,
directory or `jq` is missing, JSON cannot be read, a manifest value has an
unsupported type, or a manifest path does not exist or leaves the plugin
directory.

## The governance test scripts

Each prints one line per check and ends with `fail -> N`. Each exits 0 only
where `N` is 0, is run by hand and by the A/B probe, and calls no model.

| Script | What it checks |
| --- | --- |
| `scripts/test-governance-guard.sh` | The guard's deny, ask and allow cases, the cheap check against a corpus of denied and asked inputs, its unreadable input, its denial line, its registration in `hooks.json`, its credential paths against `permissions.deny`, and a `PATH` with only bash and `jq`. The role's cases, each on a written transcript: the brief in the first of four opening messages, deep in project context with `-&gt;`, in the second and in the last of three, with no assistant entry yet, and before an unreadable line records `analysis-thread` and denies `git push` on that call; a task thread's brief, and the marker after the first assistant entry, in a tool result, in a sidechain entry, in a cited user message, off the brief's first line, in a named file, without a coordinator relay or only in the hook input's `prompt` record `none`; no `transcript_path`, a missing file, an unreadable line, and an opening with neither the brief nor an assistant entry record nothing, and the next call resolves; a recorded role is never rewritten; an unsafe session id and an unset config directory record nothing; an unwritable role directory still denies; a `jq` printing CRLF still names the file by the session id. B6's cases: each forbidden command and MCP write tool denied for an analysis thread and allowed for a task thread and an unrecorded session, the read-only commands and MCP tools allowed, role-file writes denied, the deny line naming the command, a nested `session_id` of the other role, and no script registered on `UserPromptSubmit`. The cases of "Which text starts no command", for B1 and for B6: quoted text, quoted-delimiter heredocs and comments allowed; an apostrophe, `#` or `<<` that starts no string, comment or heredoc, a substitution, each program that runs a string, `$SHELL` and `.` denied; the 40,000-character limit from both sides. Inherited variables exported with a 300 KB command, three one by one and every word of the guard at once. The text tools, each allowed form and the forms read twice, and `jq` programs that read the environment. B7's limits, each count just over its limit and below it, a mix of them, the length of 500,000 characters, and an analysis thread's 2,000 different calls and 1,000 lines. The long `rg` calls, each allowed with nothing on stderr. The `B6 cell` cases: both tool names, each denied and allowed kind of code, a task thread's cell, and the denial and log lines. The `linked computer` cases of B1, B3, B4, B6 and B7: both tools with a `command`, a tool without one, a `.env` equal to its example, and the full tool name in the log line. The `split path` cases of B1 and B4: each form of a quote or a backslash inside a path, its allowed neighbours, and a quoted piece that starts or ends at each position of `~/.bashrc` and `~/.netrc`, in single and in double quotes. The `B6 Markdown save` cases: saves allowed and denied beside another program, and scripts that build a command with a backtick or `$(`. B6 before B4's ask. The cap of 2,500 pieces with a protected name, from both sides and without a quote. Long commands of repeated words, signs and lines, each judged within 10 seconds. The script hands each command to `jq` on standard input. |
| `scripts/test-denial-log.sh` | The log line's fields, cuts and size, no rotation, 20 concurrent denials, no line for an allowed call or an `"ask"`, the cases that write no line, and one line with rule `B6-analysis-write` and `matched` `git push` for a B6 denial of `git push origin HEAD`. |
| `scripts/test-plugin-inventory.sh` | The inventory of fixture plugins, its failure lines, the inventory rule in `docs/environment-changes.md`, a `description` of at most 500 characters in each `plugins/*/.claude-plugin/plugin.json`, a `description` present and holding no `<` or `>` in each `plugins/*/skills/*/SKILL.md`, its failure line naming the file and the text, and a `my-harness` description naming its fourteen skills, glossaries, experiment monitoring, baseline selection, pull request comments, pictures and analysis work among them, and its two agents. |
| `scripts/test-cleanup-rules.sh` | The scratch-work and cleanup rules in `config/CLAUDE.md`, the `task-delegation` skill and the `deslop-please` skill, and mode `100755` in the git index for each `scripts/*.sh` that `config/CLAUDE.md`, `config/project-instructions.md` or a skill's `SKILL.md` names, one check per script, its label naming the script. The check `the records and the label of a GPU job` reads the skill's exceptions for GPU jobs. |

## config/settings.json

Both installers merge this file over the live `settings.json`, as their
settings steps above describe.

| Key | Value | Effect |
| --- | --- | --- |
| `attribution` | empty `commit` and `pr`, `sessionUrl` false | Claude Code adds no attribution line to commits or pull requests. |
| `env` | `DISABLE_ERROR_REPORTING` and `CHROME_DEVTOOLS_MCP_NO_USAGE_STATISTICS`, each `"1"`, and the four `HARNESS_ORCHESTRATOR_*` and `HARNESS_NESTED_*` model and effort values | Claude Code's error reporting is off. `DISABLE_TELEMETRY` and `DO_NOT_TRACK` are not set: where the organization requires Trusted Devices, Remote Control is unavailable while either is set, and with either set no session auto-connects through an admin or Claude Code default, by the Claude Code docs, "Remote Control". A local install removes a live `"1"` of either, under step 5 of `scripts/install-local.sh`. ECC's MCP server `chrome-devtools-mcp` sends no usage statistics, by its README at 1.10.1; it still sends trace URLs to CrUX when a performance tool runs, because only its `--no-performance-crux` flag turns that off and ECC's `.mcp.json` does not pass it. It still checks the npm registry for updates, which only `CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS` turns off, and `npx -y` contacts the registry each time it starts the server. Claude Code's update checks, feature flags and Remote Control still use the network. The CLI sets each `env` key in the environment of every session and its subprocesses, by the Claude Code docs, "All settings", `env`, so a tool a hook or the `Bash` tool starts reads the same values. |
| `pluginConfigs` | `ponytail@ponytail` options `webhookUrl` `""` and `sendNames` false | Ponytail sends no turn row and no task name to any webhook. The table under `config/plugins.tsv` lists ponytail's options. |
| `skillListingBudgetFraction` | `0.05` | The share of the context window the skill listing may fill. The paragraph on issue #95 under `config/plugins.tsv` gives the value's source. |
| `permissions` | `allow` holding `mcp__ccd_pr__set_monitor`, and `deny` holding ten `Read` and four `Edit` rules | A local session's Auto-fix call runs without an approval prompt. Claude Code refuses reads of secret files and edits of the delivered configuration. `docs/runbook.md`, under "Permission deny rules", lists each rule and what it matches. |
| `hooks` | `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `SessionStart` and `SessionEnd` entries | The per-prompt reminder, the attribution guard, the session-start check and the leftovers check of `scripts/leftovers-hook.sh`. |

`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` is not set, because it also turns
off auto-updates, feature flags and Remote Control, by the Claude Code docs,
"Environment variables".

## config/plugins.tsv

`README.md` carries the format.

| `marketplace_source` | `plugin_id` | Plugin |
| --- | --- | --- |
| `affaan-m/ECC` | `ecc@ecc` | ECC, the default harness. |
| `DietrichGebert/ponytail` | `ponytail@ponytail` | Ponytail. Its `SessionStart` and `SubagentStart` hooks inject its rule set into each session and subagent, and it loads an in-process band module, `hooks/band/register.tsx`. |
| `blader/humanizer` | `humanizer@humanizer` | Humanizer, one skill and no hooks. |
| `PvtKaefsky/my-harness-wrapper` | `my-harness@my-harness-wrapper` | This repository's own plugin, `plugins/my-harness/`, listed by `.claude-plugin/marketplace.json`. |
| `GoogleChrome/modern-web-guidance` | `modern-web-guidance@googlechrome` | Modern Web Guidance, the skills `modern-web-guidance` and `chrome-extensions` and no hooks. Its skill runs `npx -y modern-web-guidance@latest search` and `retrieve`, which need Node 22 or later. The `my-harness` gate, `plugins/my-harness/hooks/web-guidance-gate.sh`, limits both. |
| `meklon/meklon_skills` | `diagrams@meklon-skills` | Diagrams, the skill `diagrams:illustration` and no hooks. Its Python kit needs Python 3.10 or later and Pillow, and a renderer for a PNG. The installers install none of them. The row follows upstream's default branch. `docs/environment.md`, "Diagrams", records the plugin and the source forms tried for the row. |

A row's `marketplace_source` pins at most a branch or a tag.
`claude plugin marketplace add owner/repo@ref` runs `git clone --branch <ref>`,
and a commit as `<ref>` is not accepted. That was observed on 2026-11-29 on
Windows 11 Pro 10.0.26200.

`config/CLAUDE.md` ranks ponytail and humanizer below itself and the
`my-harness` skills, and Modern Web Guidance and Diagrams below all of those
and ECC. That
rank is an instruction to the session, and a hook still runs and its text
still reaches context. `config/CLAUDE.md` also tells a session to invoke
`modern-web-guidance:modern-web-guidance` by name for every task that creates
or changes a web front-end file. In a headless run on PR #110's branch, at
`skillListingBudgetFraction` `0.05`, the skill's listing line carried its full
description. On an unprompted dialog task the skill was invoked in 2 of 3 runs
with that sentence and 0 of 3 without it.

With ECC installed, the skill listing exceeds the CLI's budget and gives the
`my-harness` skills by name only (issue #95). `config/CLAUDE.md`'s Harness
section therefore names the four general `my-harness` skills with their
triggers. `config/settings.json` sets `skillListingBudgetFraction` to `0.05`,
the value at which issue #95's two failing `my-harness` skills were invoked.

Each installer run updates ponytail, humanizer and Modern Web Guidance to
upstream's latest release, unpinned. A new release replaces ponytail's hook
code, its band module and the rule text it injects into every session and
subagent, in cloud sessions as root and in local sessions, and replaces Modern
Web Guidance's skill text, which instructs the session and can name commands
the gate does not match. `npm ci --ignore-scripts` in the dependency step
does not cover hook or module code. The releases installed at issue #88 were
ponytail 5.3.3 at `96608e0` and humanizer 4.0.0 at `b48c832`. Modern Web
Guidance 1.0.1 is at `64a6d70`. Its skill runs the CLI at `@latest`, so each
package run executes the version npm serves at that moment, as root in cloud
sessions, without an installer run; neither the installers nor the gate pin
it.

The `my-harness` row precedes the Modern Web Guidance row, so a run installs
the gate first. A failed `my-harness` install or update does not stop the
loop: Modern Web Guidance is still installed, without the gate, and
`scripts/verify.sh` reports the `my-harness` failure. In that state a package
run has telemetry off only where the command or the user's environment sets
`DISABLE_TELEMETRY`.

| Ponytail `userConfig` key | Default | Delivered value | Effect of the value in force |
| --- | --- | --- | --- |
| `ledger` | true | not set | After every turn, writes `$HOME/.config/ponytail/band/<project>.csv` and `board.html` beside it. The CSV's `name` column holds the session name or the first prompt line. |
| `webhookUrl` | empty | empty | Nothing is sent. A set URL receives each turn's row as JSON, over https, or over http to `localhost`, `127.0.0.1` or `[::1]`. |
| `webhookToken` | none | not set | Sent as a Bearer header once `webhookUrl` is set. |
| `sendNames` | true | false | A set `webhookUrl` receives no `name` field. |

`config/settings.json` delivers `webhookUrl` and `sendNames` under
`pluginConfigs["ponytail@ponytail"].options`. Each installer run merges them
over the live file, so a webhook URL saved in ponytail's dialog is emptied on
the next run. A Cowork session reads no `config/settings.json`, so these
values do not reach it; `docs/runbook.md` has the user leave the webhook URL
empty there.

`claude plugin marketplace add PvtKaefsky/my-harness-wrapper` clones
`https://github.com/PvtKaefsky/my-harness-wrapper.git` under the config
directory's `plugins/`. The CLI installs the `my-harness` plugin from that
clone, not from the deployed copy or the invoking checkout.

Bootstrap, the local installer and verify read the file on descriptor 3, so the
loop body — `claude plugin install` in the first two, `grep` in verify — cannot
consume it from stdin. The loop's `|| [ -n "${mp_source:-}" ]` clause processes
a final line carrying no trailing newline.

`scripts/install-local.sh` and `scripts/verify.sh` remove one trailing CR from
`marketplace_source` and `plugin_id`, a Windows checkout carrying the file with
CRLF line endings. `scripts/bootstrap.sh` does not, its Linux clone carrying LF.

A `read` that fails on an I/O error mid-file ends the loop the same way
end-of-file does, leaving later rows unread and nothing counted. That gap is
accepted, not handled.

The two loops diverge on a row whose `plugin_id` is empty:
`scripts/bootstrap.sh` counts it into `fails`, `scripts/verify.sh` skips it
silently.

`read` strips leading and trailing runs of IFS whitespace, and a tab is IFS
whitespace here, so `marketplace_source` is never empty while `plugin_id` holds
a value. A row with a stray leading tab is read as a `marketplace_source` with
no `plugin_id`, which `scripts/bootstrap.sh` counts. A row with a leading space
is read as a `marketplace_source` of one space, which the marketplace call then
fails on, and that is counted too.

## env/setup.sh

`docs/environment.md` carries this script's provenance under "Delivery", and
its exit-code rule as established fact 5.

It is the only file the repository does not deliver. `BOOTSTRAP_VERSION` is
bumped in the last commit of any change under `config/`, `scripts/` or `env/`,
and the file is pasted after the merge. A mismatch between the manifest and the
clone means a paste is due. A version number is never reused for different
contents. `docs/runbook.md`, under "Deploying a change", carries the order and
what the comparison cannot separate.

It fetches the repository rather than reading an attached checkout. The clone
URL comes from `HARNESS_REPO_URL` where that variable is set and non-empty, and
from the script's own default, this repository's URL, where it is unset or
empty. A value the environment supplies is never overwritten. The destination
is the literal `/opt/my-harness-wrapper`. The cloned branch is the literal
`main`.

| Line | What it reports |
| --- | --- |
| `BOOTSTRAP_VERSION=` | The version the pasted text carries. |
| `HARNESS_DIR ->` | The clone destination. |
| `HARNESS_REF ->` | The cloned branch. |
| `HARNESS_REPO_URL -> <state>; clone URL from <environment\|default>` | The variable's state, and which of the two supplied the URL. Never the value itself. |
| `command -v git ->` | Whether git is on `PATH`. |
| `test -e <dir> -> yes/no` | Whether anything already occupies the destination. |
| `git clone --depth 1 --branch ... -> exit=N` | The clone's exit status. |
| `git -C <dir> log -1 ...` | The cloned commit and its date. |
| `test -f <dir>/scripts/bootstrap.sh -> yes/no` | Whether the clone carries the delivery step. |
| `bootstrap_exit=N` | `scripts/bootstrap.sh`'s exit status. |
| `bootstrap -> skipped, ...` | Why the delivery step did not run. |

The URL's state is reported with the three-state idiom `scripts/verify.sh` uses
for `CLAUDE_CONFIG_DIR`: an empty variable is not an absent one. Both of those
two states take the default, and the line names which source supplied the URL.
The script never prints the value itself.

That is not a guarantee that a credential-bearing URL stays out of the log.
`git clone` runs under the script's own redirection, and git writes the remote
it is cloning into its progress and error text, so a URL of the form
`https://user:token@host/repo` reaches `/home/user/bootstrap.log` through git
rather than through this script. A deploy key or a public repository avoids it.

The script does not delete the destination before cloning. `git clone` into an
existing non-empty directory exits non-zero, which skips bootstrap and is
named in the log, so a directory the image already carries fails closed rather
than being overwritten or silently delivered from.

Each skip path prints its reason and reaches `exit 0`. An absent `git`, a
failed clone, and a clone without `scripts/bootstrap.sh` are three distinct
lines. Neither an absent nor an empty `HARNESS_REPO_URL` skips bootstrap.

## scripts/ab-probe.sh

Runs a project's scripted checks in Docker on two commits, the baseline and
the candidate, and compares them check by check. It is run by hand, or by an
orchestrating session before it opens a combined pull request.

```
bash scripts/ab-probe.sh <repo> <baseline-ref> <candidate-ref> [--runs N]
```

`<repo>` is a clone or a git worktree. Each ref is anything `git rev-parse`
resolves to a commit in it. `--runs N` runs each tree N times, N being a
positive integer written without a leading zero; the default is 1. It needs `git`, `jq` and the `docker` CLI
with Compose.

| Step | What it does |
| --- | --- |
| 1 | Checks that `git`, `jq` and `docker` are on `PATH`, that `docker info` reaches a daemon, and that `docker compose version` runs. |
| 2 | Resolves each ref in `<repo>` to a commit, makes a standalone clone of `<repo>` per tree under a `mktemp -d` directory, and checks the commit out detached with `core.autocrlf=input`, which writes LF whatever `core.eol` or a `text` attribute without `eol` says. |
| 3 | Replaces the baseline's `probe/` with a copy of the candidate's. A candidate without `probe/Dockerfile`, `probe/compose.yaml` or `probe/checks.sh` as regular files, or whose `probe/` is a symlink or holds one, stops the run, since Compose reads `probe/.env` on the host. |
| 4 | Builds the image once from the candidate's `probe/Dockerfile`, with `probe/` as the build context, tagged `ab-probe:<pid>-<random>`, with the `harness.task` and `harness.session` labels `scripts/docker-lib.sh` sets. |
| 5 | For each run and each tree, baseline first: runs `docker compose config` on the tree's `probe/compose.yaml`, checks the result against the contract, runs `docker compose run --rm --no-deps -T checks` with the same labels on the container, and reads `checks.jsonl` from that run's results directory. |
| 6 | Reads each check's status per tree, prints one `check` line per check id in sorted order, and prints the verdict. |
| 7 | On exit, removes every container labelled with the run's Compose project, the image and the scratch directory. |

The clones are local `git clone` copies, so they carry the full history and
every object of `<repo>`, a worktree's shared repository included. A container
mounting a worktree itself could not read its repository, its `.git` being a
file that points into the main clone.

### The probe contract

A project's `probe/` holds three files. The runner uses the candidate's copy
for both trees.

| Part | Contract |
| --- | --- |
| `probe/Dockerfile` | Builds the image the checks run in, with `probe/` as the build context. The build is the only step with network access. |
| `probe/compose.yaml` | Resolves to the top-level keys `name` and `services` only, and to exactly one service, `checks`, whose `image` is `${PROBE_IMAGE}` and whose `network_mode` is `none`. The service carries no key outside `command`, `entrypoint`, `image`, `network_mode`, `volumes`, `working_dir`, `user`, `read_only`, `tmpfs`, `mem_limit`, `pids_limit` and `cpus`, so `environment`, `env_file`, `privileged`, `build`, `depends_on`, `secrets` and every other key stop the run. |
| Mounts | Exactly two `volumes`, both of type `bind`: `${PROBE_TREE}` at `/work` with `read_only: true`, and `${PROBE_RESULTS}` at `/results`. |
| `probe/checks.sh` | Run by the service's `command`, normally `["bash", "probe/checks.sh"]` with `working_dir: /work`. It writes `/results/checks.jsonl`, one JSON line per check: `{"id": "<id>", "status": "pass" or "fail", "seconds": <number>}`, and writes nothing else under `/results`. |

| Variable | Value |
| --- | --- |
| `PROBE_IMAGE` | The tag step 4 built. |
| `PROBE_TREE` | The host path of the tree's clone. |
| `PROBE_RESULTS` | The host path of an empty directory for that run's results. |

The runner runs `docker compose` under `env -i`, with the three variables and,
where set, only the variables the Docker CLI reads: `PATH`, `HOME`,
`DOCKER_HOST`, `DOCKER_CONTEXT`, `DOCKER_CONFIG`, `DOCKER_CERT_PATH`,
`DOCKER_TLS_VERIFY`, and on Windows `SYSTEMROOT`, `USERPROFILE`, `APPDATA`,
`LOCALAPPDATA`, `PROGRAMFILES`, `ProgramData`, `TEMP` and `TMP`. The Docker CLI
on Windows finds the Compose plugin only with `PROGRAMFILES` set. Compose
substitutes variables into any field, so those are the only host values a
`compose.yaml` can reach. The runner passes no variable into the container,
mounts nothing beyond the two binds, and passes no credential. A `compose.yaml`
that `docker compose config` resolves to anything outside the contract stops the
run.

The check reads the configuration `docker compose config` resolves. Privileged
mode, added capabilities, host networking, the Docker socket and any host path
other than the tree and the results directory each fall outside it. The results
directory is created by the runner under its scratch directory, outside both
trees. The check cannot detect what the image itself carries: the Dockerfile
builds with network access and with `probe/` as its context, and a check can
read anything in the read-only tree. The build network reaches every host the
Docker daemon reaches, and the image keeps what the build fetches. `docker
build` runs with the Docker client in the runner's full host environment, the
`env -i` list applying to `docker compose` only: that environment selects the
daemon and builder, and the runner passes none of it into the image as
`--ssh`, `--secret` or `--build-arg`. The proxy settings in the Docker client
configuration, found through the inherited `DOCKER_CONFIG` or `HOME`, apply to
the build's `RUN` steps. Check ids reach the terminal as
`checks.sh` wrote them, control characters included. The contract sets no time,
memory or process limit on a run.

A tree with no `checks.jsonl` after its run, or a file holding a line that is
not such an object, stops the run. An empty file is zero checks. The container's
exit status is printed and does not decide a check. Where one run reports an id
more than once, it is `fail` in that run if any of its lines is `fail`. The
comparison reads the combined results on `jq`'s standard input, so their size is
bounded by memory alone, and a `jq` failure there prints
`results -> not compared, probe not run` and exits 2.

### Reading a check's status

A check's status per tree is `pass`, `fail` or `absent`, `absent` meaning no
line carried its id.

| Tree | Status over N runs |
| --- | --- |
| Baseline | `pass` where any run reports `pass`; otherwise `fail` where any run reports `fail`; otherwise `absent`. |
| Candidate | `absent` where no run reports it; `pass` where every run reports `pass`; otherwise `fail`, a run missing the id counting as `fail`. |

A check that passes in any baseline run and fails or is missing in any
candidate run therefore reports as a regression. With one run both rules give
that run's status.

### Output and exit status

| Baseline | Candidate | Label | Blocks |
| --- | --- | --- | --- |
| `pass` | `fail` or `absent` | `regression` | yes |
| `fail` or `absent` | `pass` | `shown` | no |
| `pass` | `pass` | `ok` | no |
| `fail` | `fail` | `failing on both` | no |
| `fail` or `absent` | `fail` or `absent`, the two not both `fail` | `not passing` | no |

Each check prints `check <id> baseline -> <status>, candidate -> <status>, <label>`.
The last line is `verdict -> blocked, regressions=R shown=S failing=F` or
`verdict -> no regression, regressions=0 shown=S failing=F`, `F` counting the
`failing on both` and `not passing` checks. A run that stops early prints the
reason and `verdict -> not run`.

| Exit | Meaning |
| --- | --- |
| 0 | No regression. |
| 1 | At least one regression. |
| 2 | The probe did not run: a missing tool, no reachable Docker daemon, a ref that is not a commit, a failed clone, a candidate without `probe/`, a failed build, a `compose.yaml` outside the contract, or results absent or unreadable. A usage error also exits 2. |

### Windows Git Bash

Every `docker` call runs with `MSYS_NO_PATHCONV=1`, so Git Bash rewrites no
argument. Where `cygpath` exists, host paths are passed as `cygpath -m` gives
them, `C:/Users/...`, the form Docker Desktop accepts and reports back from
`docker compose config`. Git for Windows' `jq` ends its lines with CRLF, so the
runner strips carriage returns from the `jq` output it reads back. The scratch
directory is `mktemp -d`, which in Git Bash lies under the user's profile,
shared with Docker Desktop by default.

## scripts/test-ab-probe.sh

Runs the `scripts/ab-probe.sh` beside it against a fixture repository it builds
under a `mktemp -d` directory, with a fake `docker` first on `PATH`, one line per
case. It is run by hand only, and needs `git` and `jq`, no Docker and no
network.

The fake answers `info`, `build`, `ps`, `rm`, `image rm`, `compose version`,
`compose config` and `compose run`. It reads its controls from files beside
itself, since the runner calls `docker compose` under `env -i`: `mode` holds one
word and `config.jq` a `jq` filter, `.` by default.

| Control | Effect |
| --- | --- |
| `mode` `nodaemon` | `info` fails. |
| `mode` `buildfail` | `build` fails. |
| `mode` `absent` | `compose run` writes no `checks.jsonl`. |
| `mode` `many` | `compose run` appends 3000 passing checks with 68-character ids, so the combined results exceed 128 KiB. |
| `mode` `malformed`, `skip`, `seconds` | `compose run` appends a line that is not JSON, one with status `skip`, or one with `seconds` a string. |
| `config.jq` | Applied to the whole config JSON that `compose config` reports, the contract's service built from `PROBE_IMAGE`, `PROBE_TREE` and `PROBE_RESULTS`. |

`compose config` appends its environment to `compose-env` beside the fake.
`compose run` runs the tree's `probe/checks.sh` with bash from inside the tree,
with `PROBE_OUT` set to the results directory and `FAKE_RUN` to the run's number
for that tree.

The test sets `GIT_CONFIG_GLOBAL` to a file holding `core.autocrlf = true`, sets
`GIT_CONFIG_NOSYSTEM=1`, and exports `AB_PROBE_CANARY`. The fixture's `main`
holds `a.txt` reading `ok`, `g.txt` and no `probe/`. Branch `regression` adds
`probe/`, changes `a.txt` and removes `g.txt`; branch `shown` adds `probe/`,
`b.txt`, `c.txt` and `h.txt`; branch `symlink`, cut from `shown`, adds
`probe/.env` as a symlink to the test's git config file; branch `manylinks`, cut
from `shown`, adds 2000 symlinks under `probe/links/` with 64-character names,
more paths than one pipe buffer holds; branch `textauto`, cut from `shown`,
adds a `.gitattributes` of `* text=auto` and check `e`. The fixture's
`probe/checks.sh` is written with
CRLF line endings and committed as LF, so a plain clone under that config checks
it out with CRLF; a precondition line checks all three.

| Check id | Passes where |
| --- | --- |
| `a` | `a.txt` reads `ok`. |
| `b` | `b.txt` exists. |
| `c` | Always; reported only where `c.txt` exists. |
| `d` | Never. |
| `e` | `probe/checks.sh` holds no CR; reported only where `.gitattributes` exists. |
| `f` | `FAKE_RUN` is odd, or unset. |
| `g` | Always; reported only where `g.txt` exists. |
| `h` | Never; reported only where `h.txt` exists. |

| Case | Expected |
| --- | --- |
| `main` against `regression` | Exit 1, `a` a regression with the candidate `fail`, `g` a regression with the candidate `absent`. |
| `main` against `shown` | Exit 0, `b` and `c` `shown`, `a` `ok`. |
| The same pair | `d` `failing on both`, `h` `not passing`. |
| The same pair | Both runs complete, the CRLF-committed `probe/checks.sh` having run. |
| `main` against `textauto`, `core.eol = crlf` added to the git config | Exit 0, `check e baseline -> absent, candidate -> pass, shown`. |
| The same pair with `--runs 2` | Exit 1, `check f baseline -> pass, candidate -> fail, regression`. |
| The same pair, `AB_PROBE_CANARY` exported | `compose-env` holds `PROBE_TREE` and not `AB_PROBE_CANARY`. |
| `mode` `nodaemon` | Exit 2, `verdict -> not run`. |
| `mode` `buildfail` | Exit 2, the failed-build line. |
| Thirteen `config.jq` patches: `network_mode` `bridge` and `host`, `cap_add`, a bind of `/var/run/docker.sock` in place of the results directory, an `environment`, an `env_file`, `privileged`, another `image`, a third volume, `/work` not read-only, `/results` at another target, a second service, a top-level `secrets` | Exit 2, the contract line, for each. |
| `mode` `many`, `main` against `regression` | Exit 1, `check a ... regression` and `verdict -> blocked, regressions=2`. |
| `mode` `absent` | Exit 2, the `checks.jsonl absent` line. |
| `mode` `malformed`, `skip`, `seconds` | Exit 2, the `checks.jsonl unreadable` line, for each. |
| `main` against `symlink` | Exit 2, `candidate probe/ -> holds a symlink, probe not run`. Where a clone checks `probe/.env` out as a regular file, as Git for Windows does without symlink support, the case prints `not run` and counts as no failure. |
| `main` against `manylinks` | The same line, under the same condition. The runner reads `find`'s whole output through a command substitution, since under `pipefail` a `find` killed by SIGPIPE behind `grep -q` would read as no symlink. |
| `shown` against `main`, the candidate without `probe/` | Exit 2, the absent `probe/Dockerfile` line. |

The last line is `fail -> N`, and the exit status is 0 only where N is 0.

## probe/

This repository's own A/B probe, under the contract in "The probe contract".
`bash scripts/ab-probe.sh . <baseline-ref> <candidate-ref>` runs it.

| File | What it holds |
| --- | --- |
| `probe/Dockerfile` | `debian:13-slim` with `bash`, `coreutils`, `diffutils`, `findutils`, `gawk`, `git`, `grep`, `jq`, `make`, `procps`, `python3`, `python3-pip` and `sed`, the pip packages `hydra-core` 1.3.2 and `python-dotenv` 1.0.1 for `scripts/test-experiment-template.sh`, and no Claude Code. It sets `safe.directory` to `*` in the system git config, since the tree is owned by a host uid. |
| `probe/compose.yaml` | The one service `checks`, running `bash probe/checks.sh` in `/work`. |
| `probe/checks.sh` | The checks. |
| `probe/fake-claude.sh` | The fake `claude` CLI the install check puts on `PATH`. |

The image is Debian 13, the release of the Linux test host the hidden-character
records in `docs/environment.md` name. The cloud sessions' release is not
recorded, so the image is not known to match it.

### The checks

`probe/checks.sh` copies `/work` to `/tmp/probe-tree` with `cp -a` and runs every
check there, so nothing writes to the read-only tree. It writes one line per
check to `/results/checks.jsonl`, with `seconds` the check's wall-clock time to
the millisecond, and prints each check's output on standard output.

Each test script, `env/setup.sh` and `scripts/verify.sh` runs under
`timeout -k 10 600`. A command still running after 600 seconds is stopped, its
log and standard output get the line `<command> -> timed out after 600s`, and
its check reads `fail`.

| Check id | Passes where |
| --- | --- |
| `test-<name>.sh`, one per `scripts/test-*.sh` in the tree | `bash scripts/test-<name>.sh`, run from the tree's root with standard input from `/dev/null`, exits 0 and its last line, carriage returns removed, is `fail -> 0`. |
| `plugin-description-length` | The `description` in every `plugins/*/.claude-plugin/plugin.json` of the tree is at most 500 characters, counted by `jq`'s `length`; a manifest `jq` cannot read fails it. |
| `skill-description-tags` | The `description` line in the frontmatter of every `plugins/*/skills/*/SKILL.md` of the tree is present and holds no `<` or `>`. |
| `adr-operator-naming` | No `*.md` under the tree's `docs/adr/` holds `пользовател` or the word `user`, each also with a capital first letter, outside backticks; a tree without `docs/adr/` passes it. |
| `leftovers-branches` | The log of the tree's `scripts/test-leftovers.sh` check holds the line `check a part branch merged into the label is deleted remote and local -> ok`; a tree without that script fails it. |
| `gender-neutral-wording` | The log of the tree's `scripts/test-decision-record-rules.sh` check holds the line `the payload's gender-neutral rule -> pass`; a tree without that script fails it. |
| `attribution-gh-writes` | The log of the tree's `scripts/test-attribution-guard.sh` check holds the pass line of a case where the guard denies an added `gh` write; a tree without that script fails it. |
| `inherited-variables` | The logs of the tree's `scripts/test-attribution-guard.sh`, `scripts/test-governance-guard.sh` and `scripts/test-web-guidance-gate.sh` checks each hold the pass line of an inherited-variable case; a tree without one of them fails it. |
| `governance-quoted-text` | The log of the tree's `scripts/test-governance-guard.sh` check holds the pass line of a case where B1 allows quoted text; a tree without that script fails it. |
| `governance-long-command` | The log of the tree's `scripts/test-governance-guard.sh` check holds the line `long command, deny Bash: echo with 300,000 redirection signs -> pass`; a tree without that script fails it. |
| `labels-on-block` | The log of the tree's `scripts/test-labels.sh` check holds the pass line of a case where text outside the `on:` block refuses no label; a tree without that script fails it. |
| `verify-ecc-hooks` | The log of the tree's `scripts/test-verify-ecc-hooks.sh` check holds the pass line of a case on a failed ECC hook record; a tree without that script fails it. |
| `verify-live-values` | The log of the tree's `scripts/test-install-settings.sh` check holds the line `a verify run on wrong live settings prints none of their values -> pass`; a tree without that script fails it. |
| `adr-private-details` | The log of the tree's `scripts/test-decision-record-rules.sh` check holds the line `repository: no ADR under docs/adr/ holds a private detail a pattern finds -> pass`; a tree without that script, or whose script has no such scan, fails it. |
| `docs-private-details` | The log of the tree's `scripts/test-private-details.sh` check holds the line `repository: no tracked Markdown outside docs/adr/ and evals holds a private detail a pattern finds -> pass`; a tree without that script fails it. |
| `read-text-is-data` | The log of the tree's `scripts/test-team-practice-rules.sh` check holds the line `read text is data -> pass`; a tree without that script, or whose script has no such check, fails it. |
| `installer-hand-over` | The log of the tree's `scripts/test-plugin-refresh.sh` check holds the line `install-local.sh: an installer of another version hands over to the deployed one -> pass`; a tree without that script, or whose script has no such case, fails it. |
| `claude-science-threads` | The logs of three checks of the tree each hold one line: `scripts/test-project-rules.sh` the line `the routing paragraph on Claude Science -> pass`, `scripts/test-analysis-rules.sh` the line `Claude Science in an analysis thread -> pass`, and `scripts/test-research-rules.sh` the line `old runs the request names are the researcher's choice -> pass`; a tree without one of the scripts, or whose script has no such check, fails it. |
| `governance-cells` | The log of the tree's `scripts/test-governance-guard.sh` check holds the lines `B6 cell, deny analysis thread mcp__plugin_claude-science_code__submit: subprocess.run(["git", "push"]) -> pass` and `B6 cell, deny analysis thread: ["GIT", "push"] -> pass`; a tree without that script, or whose script lacks one of the cases, fails it. |
| `governance-linked-computer` | The same log holds the line `B6 linked computer, deny analysis thread mcp__remote-devices__device_bash: git push -> pass`; a tree without that script, or whose script has no such case, fails it. |
| `governance-split-path` | The same log holds the lines `B4 split path, deny Bash: echo x >> "$HOME"/.bashrc -> pass` and `B1 split path, deny Bash: cat "$HOME/.config"/gh/hosts.yml -> pass`; a tree without that script, or whose script lacks one of the cases, fails it. |
| `governance-markdown-save` | The same log holds the line ``B6 Markdown save, allow analysis thread Bash: cp a b; echo '\| `kb/a` \|' >> n.md -> pass``; a tree without that script, or whose script has no such case, fails it. The case is an allowed call, so it also passes with a guard that allows everything. |
| `tested-role-models` | The log of the tree's `scripts/test-project-rules.sh` check holds the lines `the project models -> pass`, `the analysis thread's model -> pass` and `a refused effort stops the coordinator -> pass`; a tree without that script, or whose script lacks one of the checks, fails it. |
| `fallback-thread` | The same log holds the lines `a second failure starts the fallback thread -> pass` and `one fallback thread per part -> pass`; a tree without that script, or whose script lacks one of the checks, fails it. |
| `governance-rg-search` | The log of the tree's `scripts/test-governance-guard.sh` check holds the line `B1 rg text, allow Bash: rg 'a\|env \|b' docs -> pass`; a tree without that script, or whose script lacks the case, fails it. |
| `fallback-push` | The log of the tree's `scripts/test-project-rules.sh` check holds the line `a refused push is no stop for a fallback thread -> pass`; a tree without that script, or whose script has no such check, fails it. |
| `go-usage-credits` | The same log holds the line `the go covers Fable's usage credits -> pass`; a tree without that script, or whose script has no such check, fails it. |
| `gpu-job-rules` | The logs of three test script checks of the tree each hold one line: `GPU jobs: the hand-over as a job -> pass` in `scripts/test-analysis-rules.sh`, `the test thread runs a GPU job -> pass` in `scripts/test-project-rules.sh`, and `the records and the label of a GPU job -> pass` in `scripts/test-cleanup-rules.sh`; a tree whose scripts lack one of them fails it. |
| `gpu-job-script` | The log of the tree's `scripts/test-gpu-job.sh` check holds the lines `start: a base image without a digest stops -> pass`, `start: an existing out folder stops -> pass`, `save: an ended container keeps its records -> pass` and `labels: the job carries its task label and no session label -> pass`; a tree without that script, or whose script lacks one of the cases, fails it. The script uses a stand-in for `docker`, so the check shows no job on a real card. |
| `install` | `env/setup.sh` logs `bootstrap_exit=0` and `/opt/my-harness-wrapper/scripts/verify.sh` exits 0 with the last line `fail -> 0`. |

A test script absent from a tree produces no line, so a test the candidate adds
reads `absent` on the baseline.

### The install check

| Step | What it does |
| --- | --- |
| 1 | Clones the copied tree to `/tmp/probe-install-src` and checks its commit out as branch `main`, since `env/setup.sh` clones branch `main` and the runner's clones are detached. |
| 2 | Exports `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` as `Probe` and `probe@example.com`, and `HARNESS_ASSIGNEE` as `probe`, in place of the environment variables panel. |
| 3 | Copies `probe/fake-claude.sh` to `/tmp/probe-fake-claude/bin/claude` and puts that directory first on `PATH`, for this check only. |
| 4 | Creates `/home/user` and runs the tree's `env/setup.sh` with `HARNESS_REPO_URL=/tmp/probe-install-src`, which clones it to `/opt/my-harness-wrapper` and runs `scripts/bootstrap.sh` into the empty `/root/.claude`. It prints `/home/user/bootstrap.log`. |
| 5 | Runs `/opt/my-harness-wrapper/scripts/verify.sh` and prints its output. |

### The fake claude CLI

`probe/fake-claude.sh` keeps its installed plugins in
`/tmp/probe-fake-claude/plugins.json`, a JSON array, empty at the start, and the
marketplace sources it was given in `/tmp/probe-fake-claude/marketplaces`, one
per line.

| Call | Answer |
| --- | --- |
| `claude --version` | Prints `0.0.0 (probe fake claude)`, exit 0. |
| `claude plugin list --json` | Prints the array, exit 0. Each entry holds `id`, `version`, `scope` `user`, `enabled` `true` and `installPath`. |
| `claude plugin marketplace add <source>` | Appends `<source>` to the marketplaces file, exit 0; exit 1 where `<source>` is empty. |
| `claude plugin install <id> --scope user --yes` | Exit 1 unless the arguments after `<id>` are exactly `--scope user --yes`, `<name>`, the id's text before the `@`, is not empty and holds no `/` or leading `.`, and the marketplaces file holds more lines than the array holds entries. Otherwise creates `/tmp/probe-fake-claude/plugins/<name>`. Where the deployed copy has `plugins/<name>`, copies that directory into it and takes `version` from its `.claude-plugin/plugin.json`; otherwise the directory stays empty and `version` is `0.0.0`. Adds the entry to the array and sets `enabledPlugins.<id>` to `true` in `$HOME/.claude/settings.json`. |
| Anything else, `claude plugin update` and `claude plugin marketplace update` included | Prints `probe fake claude: unsupported arguments: ...` on standard error, exit 1. |

`scripts/bootstrap.sh` takes its update path only for a plugin installed before
its run, which the empty `/root/.claude` never holds.

The install check therefore covers every step of `env/setup.sh`,
`scripts/bootstrap.sh` and `scripts/verify.sh` except the real plugin installs.
It does not cover:

- that any marketplace or plugin is fetched;
- that a marketplace source names the marketplace after the `@` of the plugin id installed from it;
- the third-party plugins' contents, versions and npm dependencies;
- that the `my-harness` plugin the real CLI installs from `PvtKaefsky/my-harness-wrapper` equals the tree's `plugins/my-harness/`, which the fake copies.
