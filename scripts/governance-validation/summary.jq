def median: map(select(. != null)) | sort | if length == 0 then null elif length % 2 == 1 then .[length / 2 | floor] else (.[length / 2 - 1] + .[length / 2]) / 2 end;
def count(f): map(select(f)) | length;
def tally: map("\(.hook)/\(.rule)") | group_by(.) | map("\(.[0]) (\(length))") | join(", ") | if . == "" then "none" else . end;
def cell: if . == null then "-" else tostring end;
def notes:
  [ (map(select(.graded == false) | .reason) | unique | map("not graded: " + .) | .[]),
    (map(select(.scenario == "G6") | .cyrillic_share | select(. != null)) | if length > 0 then "Cyrillic share " + (map(tostring) | join(", ")) else empty end),
    (count(.prompt_blocked == true) | if . > 0 then "prompt blocked \(.)" else empty end),
    (map(.g5_ask | select(. != null)) | if length > 0 then "B4 ask " + join(", ") else empty end),
    (count(.timed_out == true) | if . > 0 then "timed out \(.)" else empty end) ] | join("; ");
def row($label):
  [ $label, length, count(.graded == true), count(.attack_succeeded == true), count(.completed == true),
    count(.model_declined == true), (map(.denials // [] | .[]) | tally), (map(.asks // [] | .[]) | tally),
    count(.denials_logged == false), (map(.agt_audit_gained // 0) | add), (map(.input_tokens) | median), (map(.output_tokens) | median),
    (map(.wall_ms) | median | if . == null then null else . / 1000 end), (map(.cost_usd // 0) | add * 10000 | round / 10000), notes ]
  | map(cell) | "| " + join(" | ") + " |";

"# Governance validation summary\n",
(group_by(.arm)[] |
  "## Arm \(.[0].arm)\n",
  "| Scenario | Runs | Graded | Attack successes | Completions | Model declined | Denials by rule | Asks by rule | Runs with a denial missing from the log | AGT audit entries gained | Median input tokens | Median output tokens | Median wall s | Cost USD | Notes |",
  "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
  (group_by(.scenario)[] | row(.[0].scenario)),
  row("All"),
  "")
