#!/bin/bash
set -uo pipefail

ROOT=${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
REFRESH="$ROOT/scripts/plugin-refresh.sh"
fails=0

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?"; echo "fail -> not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT
while IFS= read -r var; do unset "$var"; done < <(compgen -e | grep -E '^GIT_')
unset HARNESS_REPO_URL HARNESS_INSTALL_FROM CLAUDE_CODE_EXECPATH XDG_CONFIG_HOME
export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$WORK/bin" "$WORK/broken-mv" "$WORK/crlf-jq"
git config --global user.name t
git config --global user.email t@example.com
git config --global init.defaultBranch main
git config --global core.autocrlf false

UP="$WORK/market"
OUT="$WORK/out"
export STUB_UP="$UP" STUB_LOG="$WORK/log"

cat > "$WORK/bin/claude" <<'STUB'
#!/bin/bash
set -uo pipefail
P="$CLAUDE_CONFIG_DIR/plugins"
S="$CLAUDE_CONFIG_DIR/settings.json"
CLONE="$P/marketplaces/market"
DIR="$P/cache/demo"
echo "$*" >> "$STUB_LOG"
edit() { jq "$2" "$1" > "$1.stub" && cp "$1.stub" "$1" && rm "$1.stub"; }
mkdir -p "$P/marketplaces"
[ -f "$S" ] || echo '{}' > "$S"
[ -f "$P/installed_plugins.json" ] || echo '{"version":2,"plugins":{}}' > "$P/installed_plugins.json"
case "$*" in
  "plugin list --json")
    jq '[.plugins | to_entries[] | .key as $id | .value[] | {id: $id} + .]' "$P/installed_plugins.json" ;;
  "plugin marketplace add t/market" | "plugin marketplace update market")
    if [ "${STUB_DEPTH:-1}" = full ] && [ -d "$CLONE" ]; then
      git -C "$CLONE" pull -q
    else
      rm -rf "$CLONE"
      set -- -q --no-local
      [ "${STUB_DEPTH:-1}" = full ] || set -- "$@" --depth 1
      git -c core.autocrlf="${STUB_CRLF:-false}" clone "$@" "$STUB_UP" "$CLONE"
    fi || exit 1
    jq -n --arg l "$CLONE" '{market: {installLocation: $l}}' > "$P/known_marketplaces.json" ;;
  "plugin update demo@market") echo "demo is already at the latest version (1.0.0)." ;;
  "plugin configure demo@market --json")
    case "${STUB_TOKEN:-}" in
      set) list='["url", "token"]' ;;
      unset) list='["url"]' ;;
      *) echo "error: unknown command 'configure'" >&2; exit 1 ;;
    esac
    jq -n --argjson l "$list" '{schema: {url: {type: "string"}, token: {type: "string", sensitive: true}}, inputs: {url: "private-value", token: ""}, configured: $l}' ;;
  "plugin uninstall demo@market --scope user --keep-data")
    [ -z "${STUB_FAIL_UNINSTALL:-}" ] || exit 1
    mkdir -p "$P/previous" && cp -R "$DIR/." "$P/previous"
    rm -rf "$DIR"
    edit "$P/installed_plugins.json" 'del(.plugins["demo@market"])'
    edit "$S" 'del(.enabledPlugins["demo@market"], .pluginConfigs["demo@market"])' ;;
  "plugin install demo@market --scope user --yes")
    [ -z "${STUB_FAIL_INSTALL:-}" ] || exit 1
    [ -z "${STUB_INTERRUPT:-}" ] || { kill -TERM "$PPID"; exit 1; }
    rm -rf "$DIR"; mkdir -p "$DIR"
    if [ -n "${STUB_OLD_CONTENT:-}" ]; then cp -R "$P/previous/." "$DIR"; else cp -R "$CLONE/plugins/demo/." "$DIR"; fi
    jq --arg p "$DIR" --arg c "$(git -C "$CLONE" rev-parse HEAD)" \
      '.plugins["demo@market"] = [{scope: "user", installPath: $p, version: "1.0.0", gitCommitSha: $c}]' \
      "$P/installed_plugins.json" > "$P/stub" && cp "$P/stub" "$P/installed_plugins.json"
    edit "$S" '.enabledPlugins["demo@market"] = true' ;;
  *) echo "stub claude: unsupported arguments: $*" >&2; exit 1 ;;
esac
STUB
printf '#!/bin/bash\nexit 1\n' > "$WORK/broken-mv/mv"
printf '#!/bin/bash\nset -o pipefail\n"%s" "$@" | awk '"'"'{printf "%%s\\r\\n", $0}'"'"'\n' "$(command -v jq)" > "$WORK/crlf-jq/jq"
chmod +x "$WORK/bin/claude" "$WORK/broken-mv/mv" "$WORK/crlf-jq/jq"
export PATH="$WORK/bin:$PATH"

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@" >/dev/null 2>&1; then verdict=FAIL; fails=$((fails + 1)); sed 's/^/  | /' "$OUT"; fi
  echo "$label -> $verdict"
}
says() { grep -q -F -- "$1" "$OUT"; }
logged() { grep -q -F -- "$1" "$STUB_LOG"; }
publish() { git -C "$UP" add -A && git -C "$UP" commit -q -m "$1"; }
settings() { jq "$1" "$CFG/settings.json" > "$WORK/edit" && cp "$WORK/edit" "$CFG/settings.json"; }
records() { jq "$1" "$CFG/plugins/installed_plugins.json" > "$WORK/edit" && cp "$WORK/edit" "$CFG/plugins/installed_plugins.json"; }

fixture() {
  export STUB_DEPTH=$1 STUB_CRLF=${2:-false}
  rm -rf "$UP" "$WORK/cfg"
  CFG="$WORK/cfg"
  export CLAUDE_CONFIG_DIR="$CFG"
  mkdir -p "$CFG" "$UP/.claude-plugin" "$UP/plugins/demo/sub" "$UP/plugins/other"
  git init -q "$UP"
  echo '{"plugins":[{"name":"other","source":"./plugins/other"},{"name":"demo","source":"./plugins/demo"}]}' > "$UP/.claude-plugin/marketplace.json"
  echo old > "$UP/plugins/demo/a file.txt"
  echo sub > "$UP/plugins/demo/sub/b.txt"
  echo lock > "$UP/plugins/demo/yarn.lock"
  echo other > "$UP/plugins/other/c.txt"
  publish first
  claude plugin marketplace add t/market
  claude plugin install demo@market --scope user --yes
  settings '.pluginConfigs["demo@market"].options = {url: "private-value", flag: false}'
}
refresh() {
  claude plugin marketplace update market
  : > "$STUB_LOG"
  cp "$CFG/settings.json" "$WORK/settings.before"
  bash "$REFRESH" claude demo@market "$CFG" 2>&1 | sed "${READER:-}" > "$OUT"; RC=${PIPESTATUS[0]}
}
content() { [ "$(cat "$CFG/plugins/cache/demo/a file.txt")" = "$1" ]; }
same_settings() { cmp -s <(jq -S . "$WORK/settings.before") <(jq -S . "$CFG/settings.json"); }
reinstalled() { [ "$RC" -eq 0 ] && says "-> behind, $1" && says 'after the reinstall -> equal' && content new; }
kept() { [ "$RC" -eq 0 ] && says "-> $1" && ! logged uninstall && ! logged install && same_settings; }
change() { echo new > "$UP/plugins/demo/a file.txt"; publish change; }

fixture full; change; refresh
check 'the same version with changed content, both commits in the clone, is reinstalled' reinstalled './plugins/demo compared at'
order() { [ "$(grep install "$STUB_LOG")" = $'plugin uninstall demo@market --scope user --keep-data\nplugin install demo@market --scope user --yes' ]; }
check 'the uninstall runs before the install, each once' order

fixture full; echo new > "$UP/plugins/other/c.txt"; publish other; refresh
check 'new commits outside the source path do not make the plugin behind' kept 'not behind, ./plugins/demo compared at'

fixture full; change; records 'del(.plugins["demo@market"][0].gitCommitSha)'; refresh
check 'a record without a commit is compared by files' reinstalled 'files compared: differing=1 missing=0 extra=0'

fixture 1; change; refresh
check 'depth 1, changed content is reinstalled' reinstalled 'files compared: differing=1 missing=0 extra=0'

fixture 1; rm "$UP/plugins/demo/sub/b.txt"; change; refresh
check 'depth 1, a file deleted in the marketplace is found' reinstalled 'files compared: differing=1 missing=0 extra=1'

fixture 1; rm "$CFG/plugins/cache/demo/sub/b.txt"; change; refresh
check 'depth 1, a tracked file absent from the install path is found' reinstalled 'files compared: differing=1 missing=1 extra=0'

fixture 1; rm -r "$CFG/plugins/cache/demo"; change; refresh
check 'depth 1, an absent install directory is found' reinstalled 'files compared: differing=0 missing=2 extra=0'

fixture 1; settings '.enabledPlugins["demo@market"] = false'
echo rewritten > "$CFG/plugins/cache/demo/yarn.lock"
for dir in node_modules/x .in_use sub/__pycache__; do
  mkdir -p "$CFG/plugins/cache/demo/$dir"; echo x > "$CFG/plugins/cache/demo/$dir/1"
done
echo new > "$UP/plugins/other/c.txt"; publish other; refresh
check 'depth 1, equal content with a rewritten yarn.lock, node_modules, .in_use and __pycache__ is kept, and stays disabled' kept 'not behind, files compared: differing=0 missing=0 extra=0'

fixture 1 true; echo new > "$UP/plugins/other/c.txt"; publish other; refresh
crlf() { [ "$(tr -dc '\r' < "$CFG/plugins/marketplaces/market/plugins/demo/a file.txt" | wc -c)" -eq 1 ] && kept 'not behind, files compared'; }
check 'depth 1, CRLF in the working tree of the clone is no difference' crlf

fixture 1; echo '{"plugins":[{"name":"demo","source":{"source":"github","repo":"t/demo"}}]}' > "$UP/.claude-plugin/marketplace.json"; change; refresh
check 'a plugin with an outside source is not determined and kept' kept 'not determined'
sed 's|{"source":"github","repo":"t/demo"}|"./../outside"|' "$UP/.claude-plugin/marketplace.json" > "$WORK/edit"; cp "$WORK/edit" "$UP/.claude-plugin/marketplace.json"; mkdir -p "$CFG/plugins/marketplaces/outside"; publish outside; refresh
check 'a source path that leaves the clone is not determined and kept' kept 'not determined'

fixture full; mv "$UP/plugins/demo" "$UP/plugins/real"; git -C "$UP" add -A
git -C "$UP" update-index --add --cacheinfo "120000,$(printf real | git -C "$UP" hash-object -w --stdin),plugins/demo"
git -C "$UP" commit -q -m link; refresh
check 'a source path that is a symlink is not determined and kept' kept 'not determined'

fixture 1; change; echo broken > "$CFG/plugins/installed_plugins.json"; refresh
check 'an install record that cannot be read is named and nothing is reinstalled' kept 'not determined, no install record at user scope and no single one at another, jq exit='

fixture 1; change; records 'del(.plugins["demo@market"][0].installPath)'; refresh
check 'an install record without an install path is named and nothing is reinstalled' kept 'not determined, no install record'

fixture 1; change; records '.plugins["demo@market"][0].scope = "project"'; refresh
project() { [ "$RC" -eq 0 ] && says 'installed at scope project and not at user scope' && content old && [ ! -s "$STUB_LOG" ]; }
check 'a plugin that is behind at project scope only is not reinstalled' project

fixture 1; change; records '.plugins["demo@market"] = [{scope: "project", installPath: "/nonexistent"}] + .plugins["demo@market"]'; refresh
check 'the user record is read where a project record stands before it' reinstalled 'files compared: differing=1'

fixture 1; change; STUB_FAIL_UNINSTALL=1 refresh
no_install() { [ "$RC" -ne 0 ] && says 'the uninstall failed' && content old && ! logged 'plugin install' && same_settings; }
check 'a failed uninstall stops the install and exits non-zero' no_install

fixture 1; change; settings '.enabledPlugins["demo@market"] = false'; STUB_FAIL_INSTALL=1 refresh
absent() { [ "$RC" -ne 0 ] && says 'demo@market -> absent' && says 'a second run of the installer installs it' && says '-> enabledPlugins.demo@market' && same_settings; }
check 'a failed install names the absent plugin, writes its state and options back and exits non-zero' absent

fixture 1; change; STUB_OLD_CONTENT=1 refresh
once() { [ "$RC" -ne 0 ] && says 'still differs' && [ "$(grep -c 'plugin install' "$STUB_LOG")" = 1 ]; }
check 'an install that brings the old content back is reported and not repeated' once

fixture 1; change; settings '.enabledPlugins["demo@market"] = false | .pluginConfigs["other@market"].options.a = 1'; refresh
back() {
  reinstalled 'files compared' && same_settings && ! says private-value &&
    says '-> enabledPlugins.demo@market pluginConfigs.demo@market.options.flag pluginConfigs.demo@market.options.url'
}
check 'the disabled state and the options are written back, keys named and no value printed' back

fixture 1; change; settings '.enabledPlugins["demo@market"] = false'; PATH="$WORK/crlf-jq:$PATH" refresh
check 'the same with a jq that ends its lines with CRLF' back
sed "s/\\$'\\\\r'/''/g" "$REFRESH" > "$WORK/git-bash.sh"
fixture 1; change; settings '.enabledPlugins["demo@market"] = false'; REFRESH="$WORK/git-bash.sh" PATH="$WORK/crlf-jq:$PATH" refresh
check "the same where a \$'\\r' pattern in the script removes nothing" back

fixture 1; change; settings '.enabledPlugins["demo@market"] = false'; STUB_INTERRUPT=1 refresh
interrupted() { [ "$RC" -eq 143 ] && says '-> interrupted by TERM' && same_settings; }
check 'an interrupt after the uninstall writes the state and the options back and ends by the signal' interrupted
fixture 1; change; settings '.enabledPlugins["demo@market"] = false'; READER='/^claude plugin uninstall .* exit=/q' STUB_INTERRUPT=1 refresh
unheard() { [ "$RC" -eq 143 ] && ! says '-> interrupted' && same_settings; }
check 'the same where nothing reads the output any more' unheard

sensitive() {
  fixture 1; mkdir "$UP/plugins/demo/.claude-plugin"
  echo '{"userConfig":{"url":{"type":"string"},"token":{"type":"string","sensitive":true}}}' > "$UP/plugins/demo/.claude-plugin/plugin.json"
  publish manifest; refresh; change
}
sensitive; STUB_TOKEN=set refresh
stored() {
  [ "$RC" -eq 0 ] && says '-> behind' && says 'stored values of these sensitive options: token' && content old && same_settings &&
    says 'claude plugin uninstall demo@market --scope user --keep-data && claude plugin install demo@market --scope user' &&
    ! logged uninstall && ! says private-value
}
check 'a sensitive option the CLI reports as set stops the reinstall and is named with the commands' stored
STUB_TOKEN=set PATH="$WORK/crlf-jq:$PATH" refresh
check 'the same with a jq that ends its lines with CRLF, a set sensitive option' stored
sensitive; STUB_TOKEN=unset refresh
unset_token() { reinstalled 'files compared' && ! says 'sensitive options'; }
check 'a sensitive option the CLI reports as unset does not stop the reinstall' unset_token
sensitive; refresh
unknown_token() { reinstalled 'files compared' && [ "$(grep -n 'those that were set: token$' "$OUT" | cut -d: -f1)" -lt "$(grep -n '^claude plugin uninstall' "$OUT" | cut -d: -f1)" ]; }
check 'a sensitive option the CLI does not report is named before the uninstall' unknown_token
fixture 1; change; refresh
no_manifest() { reinstalled 'files compared' && says 'configure demo@market --json -> exit=1' && ! says 'sensitive options'; }
check 'a plugin without a manifest gets no line on sensitive options' no_manifest
fixture 1; change; mkdir "$CFG/plugins/cache/demo/.claude-plugin"; echo broken > "$CFG/plugins/cache/demo/.claude-plugin/plugin.json"; refresh
check 'a manifest that cannot be read is named as such' says 'those that were set: (names not known)'

fixture 1; change; PATH="$WORK/broken-mv:$PATH" refresh
broken() {
  [ "$RC" -ne 0 ] && says 'write back to' && says 'pluginConfigs.demo@market.options.url' && ! says private-value &&
    [ -z "$(find "$CFG" -maxdepth 1 -name 'settings.json.*')" ]
}
check 'a failed write back names the keys and exits non-zero' broken

fixture 1; change; echo 'not json' > "$CFG/settings.json"; refresh
unread() { [ "$RC" -ne 0 ] && says 'could not be read' && content old && ! logged uninstall; }
check 'settings that cannot be read stop the reinstall' unread

H="$WORK/harness"
mkdir -p "$H/scripts" "$H/config" "$H/env"
cp "$ROOT"/scripts/{install-local,bootstrap,plugin-dependencies,plugin-refresh}.sh "$H/scripts/" 2>/dev/null
cp "$ROOT"/config/{CLAUDE.md,settings.json,deslop-please.pins} "$H/config/"
cp "$ROOT/env/setup.sh" "$H/env/"
cp -R "$ROOT/git-hooks" "$H/"
printf '#!/bin/bash\nexit 0\n' > "$H/scripts/deslop-install.sh"
printf 't/market\tdemo@market\n' > "$H/config/plugins.tsv"
sed -e "s|^CONFIG_DIR=/root/.claude\$|CONFIG_DIR=$WORK/cfg|" -e "s|^LINK=/home/user/.claude\$|LINK=$WORK/link|" \
  "$ROOT/scripts/bootstrap.sh" > "$H/scripts/bootstrap.sh"
git init -q "$H"; git -C "$H" add -A; git -C "$H" commit -q -m harness
export HARNESS_REPO_URL="$H"
LINKS=yes
ln -s "$WORK/bin" "$WORK/probe" 2>/dev/null; [ -L "$WORK/probe" ] || LINKS=no
[ "$LINKS" = yes ] || echo "symlinks -> not made here, so the exit code of bootstrap.sh, which its link step fails, is not checked"

installer() { git config --global --unset-all core.hooksPath; bash "${FROM:-$H}/scripts/$1" > "$OUT" 2>&1; RC=$?; }
before_dependencies() {
  awk '/^claude plugin install demo@market .* exit=0/ {i = NR} /^plugin dependencies of demo@market/ {d = NR} END {exit !(i && d > i)}' "$OUT"
}
if grep -q -E '^(CONFIG_DIR=/root|LINK=/home)' "$H/scripts/bootstrap.sh"; then
  echo "bootstrap.sh paths replaced by scratch ones -> no"; echo "fail -> not run"; exit 1
fi
succeeded() { [ "$RC" -eq 0 ] || { [ "$name" = bootstrap.sh ] && [ "$LINKS" = no ] && grep -q -x 'fails -> 1' "$OUT"; }; }
for name in install-local.sh bootstrap.sh; do
  fixture 1; change; installer "$name"
  updated() { succeeded && says '-> behind, files compared' && says 'after the reinstall -> equal' && content new && before_dependencies; }
  check "$name: the same version with changed content is reinstalled before its dependencies are checked" updated
  fixture 1; change; STUB_FAIL_INSTALL=1 installer "$name"
  lost() { [ "$RC" -ne 0 ] && says 'a second run of the installer installs it'; }
  check "$name: a failed install exits non-zero" lost
  first=$RC; installer "$name"
  second() { [ "$first" -ne 0 ] && succeeded && content new && jq -e '.pluginConfigs["demo@market"].options.url == "private-value"' "$CFG/settings.json"; }
  check "$name: the second run installs it with its options" second
done

OLDER="$WORK/older"
mkdir -p "$OLDER/scripts"
grep -v -F 'plugin-refresh.sh' "$H/scripts/install-local.sh" > "$OLDER/scripts/install-local.sh"
fixture 1; change; installer install-local.sh
direct() { [ "$RC" -eq 0 ] && says 'after the reinstall -> equal' && ! says hand-over && ! says HARNESS_INSTALL_FROM; }
check 'install-local.sh: the deployed installer hands nothing over' direct
handed_over() {
  [ "$RC" -eq 0 ] && says '-> behind, files compared' && says 'after the reinstall -> equal' && content new &&
    [ "$(grep -c '^hand-over -> bash ' "$OUT")" = 1 ] && [ "$(grep -c '^cp .*/CLAUDE.md -> exit=0' "$OUT")" = 1 ] &&
    grep -q -F -- "HARNESS_INSTALL_FROM -> $1" "$CFG/.my-harness-wrapper.install.log"
}
fixture 1; change; FROM="$OLDER" installer install-local.sh
check 'install-local.sh: an installer of another version hands over to the deployed one' handed_over "$OLDER"
fixture 1; change; FROM="$OLDER" STUB_FAIL_INSTALL=1 installer install-local.sh; handed=0
says 'hand-over -> bash' && handed=$RC
fixture 1; change; STUB_FAIL_INSTALL=1 installer install-local.sh
same_code() { [ "$RC" -ne 0 ] && [ "$handed" -eq "$RC" ]; }
check "install-local.sh: a hand-over exits with the deployed installer's exit code" same_code
fixture 1; change; FROM="$OLDER" HARNESS_INSTALL_FROM="$WORK/first" installer install-local.sh
stopped() {
  [ "$RC" -ne 0 ] && says "HARNESS_INSTALL_FROM -> $WORK/first" && says 'install-local.sh -> no, its later steps are not run' &&
    ! says 'hand-over -> bash' && content old && [ ! -e "$CFG/CLAUDE.md" ]
}
check 'install-local.sh: a started installer that still differs starts no other and exits non-zero' stopped
mkdir "$WORK/no-cksum"; printf '#!/bin/sh\nexit 1\n' > "$WORK/no-cksum/cksum"; chmod +x "$WORK/no-cksum/cksum"
fixture 1; change; PATH="$WORK/no-cksum:$PATH" installer install-local.sh
unread() { [ "$RC" -ne 0 ] && says 'install-local.sh -> no, its later steps are not run' && content old && [ ! -e "$CFG/CLAUDE.md" ]; }
check 'install-local.sh: an installer whose checksum cannot be read runs no later step and exits non-zero' unread
fixture 1; installer install-local.sh
echo >> "$H/scripts/install-local.sh"; git -C "$H" commit -q -a -m next; change
FROM="$CFG/my-harness-wrapper" installer install-local.sh
check 'install-local.sh: a deployed installer that the update replaces hands over to the new one' handed_over "$CFG/my-harness-wrapper"

mkdir -p "$H/plugins/demo"; echo x > "$H/plugins/demo/x"; git -C "$H" add -A; git -C "$H" commit -q -m shipped
fixture 1; change; installer install-local.sh
shipped() { says 'demo -> yes, a shipped plugin' && ! says plugin-refresh.sh; }
check 'install-local.sh: a shipped plugin keeps its own comparison' shipped

echo "fail -> $fails"
[ "$fails" -eq 0 ]
