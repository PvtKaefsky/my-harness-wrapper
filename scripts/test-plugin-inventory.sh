#!/bin/bash
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$DIR/plugin-inventory.sh"
DOC="$DIR/../docs/environment-changes.md"
fails=0

echo "test -f $SCRIPT -> $([ -f "$SCRIPT" ] && echo yes || echo no)"
echo "command -v jq -> $(command -v jq || echo none)"
if [ ! -f "$SCRIPT" ] || ! command -v jq >/dev/null 2>&1; then
  echo "fail -> not run"
  exit 1
fi

WORK=$(mktemp -d) || { echo "mktemp -d -> exit=$?, not run"; exit 1; }
trap 'rm -rf -- "$WORK"' EXIT

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
run() { OUT=$(bash "$SCRIPT" "$@" 2>&1 | tr -d '\r'); RC=${PIPESTATUS[0]}; }
has() { grep -q -x -F -- "$1" <<< "$OUT"; }
count() { grep -c -F -- "$1" <<< "$OUT"; }

F="$WORK/fixture"
mkdir -p "$F/.claude-plugin" "$F/hooks" "$F/commands/ns" "$F/agents" "$F/skills/demo" "$F/skills/zeta" "$F/extra"
cat > "$F/.claude-plugin/plugin.json" <<'JSON'
{"name": "fixture", "version": "1.2.3", "hooks": "./hooks/hooks.json", "agents": "./extra/second.md",
 "mcpServers": {"inline-srv": {"command": "srv"}}}
JSON
cat > "$F/hooks/hooks.json" <<'JSON'
{"hooks": {
  "SessionStart": [{"hooks": [{"type": "command", "command": "node", "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/start.mjs"], "cwd": "${CLAUDE_PLUGIN_ROOT}"}]}],
  "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash x.sh", "timeout": 5}]}],
  "Odd\u001bEvent": [{"matcher": "a\u0007b", "hooks": [{"type": "command", "command": "true"}]}]
}}
JSON
cat > "$F/.mcp.json" <<'JSON'
{"mcpServers": {"zeta": {"command": "z"}, "alpha": {"command": "npx", "args": ["srv"]}}}
JSON
: > "$F/commands/build.md"; : > "$F/commands/ns/deploy.md"; : > "$F/agents/helper.md"; : > "$F/extra/second.md"
: > "$F/skills/zeta/SKILL.md"; : > "$F/skills/demo/SKILL.md"

run "$F"
check "inventory exits 0 on the fixture" [ "$RC" -eq 0 ]
check "inventory lists the manifest name and version" eval 'has "name -> fixture" && has "version -> 1.2.3"'
check "inventory lists its hook with its matcher and command" \
  has 'hook PreToolUse matcher=[Bash] -> {"type":"command","command":"bash x.sh","timeout":5}'
check "inventory lists a hook with args and cwd and no matcher" \
  has 'hook SessionStart matcher=none -> {"type":"command","command":"node","args":["${CLAUDE_PLUGIN_ROOT}/hooks/start.mjs"],"cwd":"${CLAUDE_PLUGIN_ROOT}"}'
check "inventory replaces control characters in event names and matchers" \
  has 'hook Odd?Event matcher=[a?b] -> {"type":"command","command":"true"}'
check "inventory reads hooks/hooks.json once when the manifest also names it" [ "$(count 'hook PreToolUse')" -eq 1 ]
check "inventory sorts hook events" eval '[ "$(grep "^hook " <<< "$OUT" | cut -d" " -f2 | tr "\n" " ")" = "Odd?Event PreToolUse SessionStart " ]'
check "inventory lists its MCP servers sorted, from .mcp.json and the manifest" eval \
  '[ "$(grep "^mcp server " <<< "$OUT" | tr "\n" "|")" = "mcp server alpha -> {\"command\":\"npx\",\"args\":[\"srv\"]}|mcp server zeta -> {\"command\":\"z\"}|mcp server inline-srv -> {\"command\":\"srv\"}|" ]'
check "inventory lists commands, nested ones included" eval 'has "command build -> commands/build.md" && has "command deploy -> commands/ns/deploy.md"'
check "inventory lists agents from agents/ and the manifest" eval 'has "agent helper -> agents/helper.md" && has "agent second -> extra/second.md"'
check "inventory lists its skills sorted" eval \
  '[ "$(grep "^skill " <<< "$OUT" | tr "\n" "|")" = "skill demo -> skills/demo/SKILL.md|skill zeta -> skills/zeta/SKILL.md|" ]'
check "inventory prints no none line for a kind it found" [ "$(count ' -> none')" -eq 0 ]

E="$WORK/empty"
mkdir -p "$E"
run "$E"
check "inventory exits 0 on a plugin that registers nothing" [ "$RC" -eq 0 ]
check "inventory prints each kind as none" eval \
  'has "manifest -> none" && has "hooks -> none" && has "mcp -> none" && has "command -> none" && has "agent -> none" && has "skill -> none"'

run "$WORK/absent"
check "a missing directory exits non-zero with one line naming it" eval \
  '[ "$RC" -ne 0 ] && [ "$OUT" = "test -d $WORK/absent -> no" ]'
B="$WORK/bad"
mkdir -p "$B/hooks"
printf '{"hooks": ' > "$B/hooks/hooks.json"
run "$B"
check "unreadable JSON exits non-zero with only one line, naming the file" eval \
  '[ "$RC" -ne 0 ] && [ "$OUT" = "jq hooks/hooks.json -> unreadable JSON" ]'
O="$WORK/outside"
mkdir -p "$O/.claude-plugin"
echo '{"hooks": "../escape.json"}' > "$O/.claude-plugin/plugin.json"
run "$O"
check "a manifest path outside the plugin dir exits non-zero with only its line" eval \
  '[ "$RC" -ne 0 ] && [ "$OUT" = "path ../escape.json -> outside the plugin dir" ]'
echo '{"skills": "./missing"}' > "$O/.claude-plugin/plugin.json"
run "$O"
check "a manifest path that does not exist exits non-zero with only its line" eval \
  '[ "$RC" -ne 0 ] && [ "$OUT" = "test -e missing -> no" ]'
C="$WORK/crlf"
mkdir -p "$C"
printf '{"mcpServers": {"c\\u0001x": {"command": "y"}}}\r\n' > "$C/.mcp.json"
run "$C"
check "inventory reads CRLF JSON and replaces control characters in MCP server names" eval \
  '[ "$RC" -eq 0 ] && has "mcp server c?x -> {\"command\":\"y\"}"'
S="$WORK/symlink"
mkdir -p "$S/hooks"
echo '{"hooks": {}}' > "$WORK/secret.json"
ln -s "$WORK/secret.json" "$S/hooks/hooks.json" 2>/dev/null
if [ -L "$S/hooks/hooks.json" ]; then
  run "$S"
  check "a hooks file linked outside the plugin dir exits non-zero with only its line" eval \
    '[ "$RC" -ne 0 ] && [ "$OUT" = "path hooks/hooks.json -> outside the plugin dir" ]'
else
  echo "a hooks file linked outside the plugin dir -> not run, ln -s made no link"
fi

RULE=$(awk '/^## /{on = ($0 == "## Recording a plugin'"'"'s inventory")} on' "$DOC" 2>/dev/null | tr '\n' ' ' | tr -s ' ')
check "environment-changes.md has the inventory section" [ -n "$RULE" ]
check "the rule runs the script before a row is added to config/plugins.tsv" eval \
  'grep -q -F "Before a row is added to \`config/plugins.tsv\`, the session runs \`scripts/plugin-inventory.sh <plugin dir>\`" <<< "$RULE"'
check "the rule makes the output part of the row's record in docs/environment.md" eval \
  'grep -q -F "is part of the row'"'"'s record in \`docs/environment.md\`" <<< "$RULE"'
check "the rule records the SHA the files were read at" eval 'grep -q -F "names the SHA the files were read at" <<< "$RULE"'
check "the rule stops and asks where the script cannot read the plugin" eval \
  'grep -q -F "or the script exits non-zero, the session stops and asks before adding the row" <<< "$RULE"'

for manifest in "$DIR"/../plugins/*/.claude-plugin/plugin.json; do
  rel=${manifest#"$DIR/../"}
  len=$(jq -r '.description | length' "$manifest" 2>/dev/null | tr -d '\r')
  echo "jq .description length $rel -> ${len:-unreadable}"
  check "$rel description is at most 500 characters" eval '[[ "$len" =~ ^[0-9]+$ ]] && [ "$len" -le 500 ]'
done
for skill in "$DIR"/../plugins/*/skills/*/SKILL.md; do
  rel=${skill#"$DIR/../"}
  desc=$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } sub(/^description:[ ]*/, "")' "$skill" | tr -d '\r')
  tags=$(grep -o -E '<[^<>]*>|[<>]' <<< "$desc" | paste -sd' ' -)
  [ -n "$desc" ] || tags=absent
  echo "description $rel -> ${tags:-no < or >}"
  check "$rel description is present and holds no < or >" eval '[ -z "$tags" ]'
done
MH_DESCRIPTION=$(jq -r '.description' "$DIR/../plugins/my-harness/.claude-plugin/plugin.json" 2>/dev/null | tr -d '\r')
names_shipped() { local part; for part in 'Fourteen skills (' 'glossaries' 'experiment monitoring' 'baseline selection' 'pull request comments' 'pictures' 'analysis work' 'two agents for the subagent path'; do grep -q -F -- "$part" <<< "$MH_DESCRIPTION" || return 1; done; }
check "the my-harness description names its fourteen skills, glossaries, experiment monitoring, baseline selection, pull request comments, pictures and analysis work included" names_shipped

echo "fail -> $fails"
[ "$fails" -eq 0 ]
