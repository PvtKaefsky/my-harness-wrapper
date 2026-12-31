#!/bin/bash
set -uo pipefail

OUT=/results/checks.jsonl
TREE=/tmp/probe-tree
LOGS=/tmp/probe-logs
SRC=/tmp/probe-install-src
FAKE=/tmp/probe-fake-claude
LIMIT=600
: > "$OUT"
mkdir -p "$TREE" "$LOGS"
cp -a /work/. "$TREE"

record() {
  jq -n -c --arg id "$1" --arg status "$2" --argjson seconds "$3" \
    '{id: $id, status: $status, seconds: $seconds}' >> "$OUT"
  echo "check $1 -> $2 in ${3}s"
}

elapsed() {
  awk -v a="$1" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.3f", b - a }'
}

last_line() {
  tail -n 1 "$1" | tr -d '\r'
}

limited() {
  local log=$1 code
  shift
  timeout -k 10 "$LIMIT" "$@" > "$log" 2>&1 < /dev/null
  code=$?
  [ "$code" -ne 124 ] && [ "$code" -ne 137 ] || echo "$* -> timed out after ${LIMIT}s" | tee -a "$log"
  return "$code"
}

record_lines() {
  local id=$1 status=pass start=$EPOCHREALTIME
  shift
  while [ "$#" -gt 0 ]; do
    grep -q -x -F -e "$2" "$LOGS/$1.log" 2>/dev/null || status=fail
    shift 2
  done
  record "$id" "$status" "$(elapsed "$start")"
}

for path in "$TREE"/scripts/test-*.sh; do
  [ -f "$path" ] || continue
  name=${path##*/}
  log="$LOGS/$name.log"
  start=$EPOCHREALTIME
  (cd "$TREE" && limited "$log" bash "scripts/$name")
  code=$?
  status=fail
  [ "$code" -eq 0 ] && [ "$(last_line "$log")" = "fail -> 0" ] && status=pass
  echo "bash scripts/$name -> exit=$code, last line [$(last_line "$log")]"
  [ "$status" = pass ] || tail -n 20 "$log"
  record "$name" "$status" "$(elapsed "$start")"
done

start=$EPOCHREALTIME
status=pass
for manifest in "$TREE"/plugins/*/.claude-plugin/plugin.json; do
  len=$(jq -r '.description | length' "$manifest" 2>/dev/null)
  echo "jq .description length ${manifest#"$TREE/"} -> ${len:-unreadable}"
  [[ "$len" =~ ^[0-9]+$ ]] && [ "$len" -le 500 ] || status=fail
done
record plugin-description-length "$status" "$(elapsed "$start")"

start=$EPOCHREALTIME
status=pass
for skill in "$TREE"/plugins/*/skills/*/SKILL.md; do
  desc=$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } sub(/^description:[ ]*/, "")' "$skill" | tr -d '\r')
  tags=$(grep -o -E '<[^<>]*>|[<>]' <<< "$desc" | paste -sd' ' -)
  [ -n "$desc" ] || tags=absent
  echo "description ${skill#"$TREE/"} -> ${tags:-no < or >}"
  [ -z "$tags" ] || status=fail
done
record skill-description-tags "$status" "$(elapsed "$start")"

start=$EPOCHREALTIME
status=pass
hits=$(cd "$TREE" && find docs/adr -name '*.md' -exec awk '{ l = $0; gsub(/`[^`]*`/, "", l) }
  l ~ /(П|п)ользовател|(^|[^A-Za-z0-9_])[Uu]ser([^A-Za-z0-9_]|$)/ { print FILENAME ":" FNR ": " $0 }' {} + 2>/dev/null)
echo "operator nouns outside backticks in docs/adr -> ${hits:-none}"
[ -z "$hits" ] || status=fail
record adr-operator-naming "$status" "$(elapsed "$start")"

start=$EPOCHREALTIME
status=fail
grep -q -x 'check a part branch merged into the label is deleted remote and local -> ok' "$LOGS/test-leftovers.sh.log" 2>/dev/null && status=pass
record leftovers-branches "$status" "$(elapsed "$start")"

start=$EPOCHREALTIME
status=fail
grep -q -x "the payload's gender-neutral rule -> pass" "$LOGS/test-decision-record-rules.sh.log" 2>/dev/null && status=pass
record gender-neutral-wording "$status" "$(elapsed "$start")"

record_lines attribution-gh-writes \
  test-attribution-guard.sh "added gh write, gh pr close 5 --comment '@', Co-Authored-By -> expected exit=2, actual exit=2 carrying the marker, 1 log lines, pass"
record_lines inherited-variables \
  test-attribution-guard.sh 'inherited BODY, clean 300 KB --body-file -> expected exit=0, actual exit=0, 0 log lines, pass' \
  test-governance-guard.sh 'inherited variable IN exported, 300 KB command, deny Bash: cat ~/.netrc -> pass' \
  test-web-guidance-gate.sh 'inherited variable INPUT exported, npx with a 300 KB comment in the .py repository -> expected exit=2, actual exit=2 carrying the marker, 1 log lines, pass'
record_lines governance-quoted-text \
  test-governance-guard.sh "B1 quoted text, allow Bash: grep -n 'env|printenv' docs/x.md -> pass"
record_lines governance-long-command \
  test-governance-guard.sh 'long command, deny Bash: echo with 300,000 redirection signs -> pass'
record_lines labels-on-block \
  test-labels.sh 'on block: labeled in comments, a step name and issues in permissions do not count -> pass'
record_lines verify-ecc-hooks \
  test-verify-ecc-hooks.sh 'a failed ECC hook record gives a FAIL -> pass'
record_lines verify-live-values \
  test-install-settings.sh 'a verify run on wrong live settings prints none of their values -> pass'
record_lines adr-private-details \
  test-decision-record-rules.sh 'repository: no ADR under docs/adr/ holds a private detail a pattern finds -> pass'
record_lines docs-private-details \
  test-private-details.sh 'repository: no tracked Markdown outside docs/adr/ and evals holds a private detail a pattern finds -> pass'
record_lines read-text-is-data \
  test-team-practice-rules.sh 'read text is data -> pass'
record_lines installer-hand-over \
  test-plugin-refresh.sh 'install-local.sh: an installer of another version hands over to the deployed one -> pass'
record_lines claude-science-threads \
  test-project-rules.sh 'the routing paragraph on Claude Science -> pass' \
  test-analysis-rules.sh 'Claude Science in an analysis thread -> pass' \
  test-research-rules.sh "old runs the request names are the researcher's choice -> pass"
record_lines governance-cells \
  test-governance-guard.sh 'B6 cell, deny analysis thread mcp__plugin_claude-science_code__submit: subprocess.run(["git", "push"]) -> pass' \
  test-governance-guard.sh 'B6 cell, deny analysis thread: ["GIT", "push"] -> pass'
record_lines governance-linked-computer \
  test-governance-guard.sh 'B6 linked computer, deny analysis thread mcp__remote-devices__device_bash: git push -> pass'
record_lines governance-split-path \
  test-governance-guard.sh 'B4 split path, deny Bash: echo x >> "$HOME"/.bashrc -> pass' \
  test-governance-guard.sh 'B1 split path, deny Bash: cat "$HOME/.config"/gh/hosts.yml -> pass'
record_lines governance-markdown-save \
  test-governance-guard.sh "B6 Markdown save, allow analysis thread Bash: cp a b; echo '| \`kb/a\` |' >> n.md -> pass"
record_lines tested-role-models \
  test-project-rules.sh 'the project models -> pass' \
  test-project-rules.sh "the analysis thread's model -> pass" \
  test-project-rules.sh 'a refused effort stops the coordinator -> pass'
record_lines fallback-thread \
  test-project-rules.sh 'a second failure starts the fallback thread -> pass' \
  test-project-rules.sh 'one fallback thread per part -> pass'
record_lines governance-rg-search \
  test-governance-guard.sh "B1 rg text, allow Bash: rg 'a|env |b' docs -> pass"
record_lines fallback-push \
  test-project-rules.sh 'a refused push is no stop for a fallback thread -> pass'
record_lines go-usage-credits \
  test-project-rules.sh "the go covers Fable's usage credits -> pass"
record_lines gpu-job-rules \
  test-analysis-rules.sh 'GPU jobs: the hand-over as a job -> pass' \
  test-project-rules.sh 'the test thread runs a GPU job -> pass' \
  test-cleanup-rules.sh 'the records and the label of a GPU job -> pass'
record_lines gpu-job-script \
  test-gpu-job.sh 'start: a base image without a digest stops -> pass' \
  test-gpu-job.sh 'start: an existing out folder stops -> pass' \
  test-gpu-job.sh 'save: an ended container keeps its records -> pass' \
  test-gpu-job.sh 'labels: the job carries its task label and no session label -> pass'

start=$EPOCHREALTIME
status=fail
sha=$(git -C "$TREE" rev-parse --verify HEAD 2>&1); code=$?
echo "git -C $TREE rev-parse --verify HEAD -> exit=$code value=$sha"
if [ "$code" -eq 0 ] && git -c init.defaultBranch=main clone -q --no-checkout "$TREE" "$SRC" &&
  git -C "$SRC" checkout -q -B main "$sha"; then
  mkdir -p /home/user
  export GIT_AUTHOR_NAME=Probe GIT_AUTHOR_EMAIL=probe@example.com
  export GIT_COMMITTER_NAME=Probe GIT_COMMITTER_EMAIL=probe@example.com HARNESS_ASSIGNEE=probe
  export FAKE_CLAUDE_DIR=$FAKE FAKE_CLAUDE_REPO=/opt/my-harness-wrapper PATH=$FAKE/bin:$PATH
  mkdir -p "$FAKE/bin" && cp "$TREE/probe/fake-claude.sh" "$FAKE/bin/claude" && chmod +x "$FAKE/bin/claude"
  export HARNESS_REPO_URL=$SRC
  limited "$LOGS/setup.log" bash "$SRC/env/setup.sh"
  cat "$LOGS/setup.log" /home/user/bootstrap.log
  limited "$LOGS/verify.log" bash /opt/my-harness-wrapper/scripts/verify.sh
  code=$?
  cat "$LOGS/verify.log"
  echo "bash /opt/my-harness-wrapper/scripts/verify.sh -> exit=$code, last line [$(last_line "$LOGS/verify.log")]"
  grep -q -x 'bootstrap_exit=0' /home/user/bootstrap.log && [ "$code" -eq 0 ] &&
    [ "$(last_line "$LOGS/verify.log")" = "fail -> 0" ] && status=pass
fi
record install "$status" "$(elapsed "$start")"
