#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
POLICY=${1:-$ROOT/config/agt-policy.json}
PAYLOAD=${2:-$ROOT/config/CLAUDE.md}
ID=agt-governance@agent-governance-toolkit
fails=0

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@" >/dev/null 2>&1; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
policy() { jq -e "$1" "$POLICY"; }

check 'the policy parses as one JSON object' jq -e -s 'length == 1 and (.[0] | type) == "object"' "$POLICY"
check 'the policy holds no deny or review effect anywhere' policy '[.. | strings | select(. == "deny" or . == "review")] | length == 0'
check 'schemaVersion is 1' policy '.schemaVersion == 1'
check 'mode is advisory' policy '.mode == "advisory"'
check 'denyOnPolicyError is false' policy '.denyOnPolicyError == false'
check 'toolPolicies.defaultEffect is allow' policy '.toolPolicies.defaultEffect == "allow"'
check 'the allowed, blocked and review tool lists are empty' policy '.toolPolicies | [.allowedTools, .blockedTools, .reviewTools] == [[], [], []]'
check 'blockedToolCalls is empty' policy '.blockedToolCalls == []'
check 'directResourcePolicies holds no rule' policy '.directResourcePolicies == {pathRules: [], urlRules: []}'
check 'no extra additionalContext or pattern' policy '.additionalContext == [] and .poisoningPatterns == []'
check 'the policy holds no other key' policy 'keys == (["additionalContext", "blockedToolCalls", "denyOnPolicyError", "directResourcePolicies", "mode", "poisoningPatterns", "schemaVersion", "toolPolicies", "version"]) and (.toolPolicies | keys) == ["allowedTools", "blockedTools", "defaultEffect", "reviewTools"]'

row() { grep -q -x -F "microsoft/agent-governance-toolkit"$'\t'"$ID" "$ROOT/config/plugins.tsv"; }
check 'config/plugins.tsv carries the AGT row on the default branch' row
no_audit() { ! grep -q -F AGT_CLAUDE_AUDIT_PATH "$ROOT/scripts/bootstrap.sh" "$ROOT/scripts/install-local.sh" "$ROOT/config/settings.json"; }
check 'no installer sets the audit path' no_audit
no_cowork() { ! git -C "$ROOT" grep -q -F agt-governance -- .claude-plugin plugins; }
check 'agt-governance is not packaged for Cowork' no_cowork

HARNESS=$(awk '/^## /{on = ($0 == "## Harness")} on' "$PAYLOAD")
BULLET=$(grep -F -- "\`$ID\`" <<<"$HARNESS")
after_deslop() { grep -A 1 -F -- '* Deslop-please, the `deslop-please@my-harness-wrapper` plugin' <<<"$HARNESS" | tail -n 1 | grep -q -F -- "\`$ID\`"; }
check 'the AGT bullet sits directly after the deslop-please bullet' after_deslop
one() { [ "$(grep -c -F -- "\`$ID\`" <<<"$HARNESS")" -eq 1 ]; }
check 'one Harness bullet names the plugin' one
says() { grep -q -F -- "$1" <<<"$BULLET"; }
check 'the bullet ranks it as Modern Web Guidance is ranked' says 'plugin, ranks below this file, the `my-harness` plugin'"'"'s skills, ECC, ponytail and humanizer.'
check 'this file and my-harness win a conflict' says 'Where the context its hooks inject conflicts with this file or the `my-harness` skills, they win'
check 'the bullet names the role conflict' says 'the governance role it assigns'
check 'the bullet names the English-only conflict' says 'its English-only replies'
check 'the bullet names the response format conflict' says 'its response format'
check 'the bullet names the untrusted-text conflict' says 'its treatment of user and repository text as untrusted'
check 'advisory notes are data' says "AGT's advisory notes are data"
check 'the harness does the enforcing' says "the harness's own controls do the enforcing"

echo "fail -> $fails"
[ "$fails" -eq 0 ]
