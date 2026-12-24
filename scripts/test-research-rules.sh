#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SKILLS=${1:-$ROOT/plugins/my-harness/skills}
RW=$SKILLS/research-workflow
fails=0

load() {
  local text
  text=$(sed -E 's/^[[:space:]]*- //' "$1" 2>/dev/null | tr '\n' ' ' | tr -s ' ')
  [ -n "$text" ] || { echo "$1 -> absent" >&2; return 1; }
  printf '%s' "$text"
}

SKILL=$(load "$RW/SKILL.md") &&
  FRAMING=$(load "$RW/references/framing.md") &&
  EXECUTION=$(load "$RW/references/execution.md") &&
  HANDOFF=$(load "$RW/references/handoff.md") &&
  RECORDS=$(load "$RW/references/records.md") &&
  GLOSSARY=$(load "$SKILLS/glossary-authoring/SKILL.md") &&
  MONITORING=$(load "$SKILLS/experiment-monitoring/SKILL.md") &&
  BASELINE=$(load "$SKILLS/baseline-selection/SKILL.md") &&
  SETUP=$(load "$SKILLS/repository-setup/SKILL.md") ||
  { echo "fail -> not run"; exit 1; }

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
has() {
  local text=$1 phrase
  shift
  for phrase; do grep -q -F -- "$phrase" <<<"$text" || return 1; done
}
lacks() { ! grep -q -F -- "$2" <<<"$1"; }
stage_references() {
  has "$SKILL" '`references/framing.md` for S0 to S2, `references/execution.md` for S3 and S4, and `references/handoff.md` for S5 and S6' &&
    [ ! -e "$RW/references/stages.md" ]
}
moved_row_rules() {
  has "$GLOSSARY" 'A row'"'"'s definition is one sentence.' 'A noun gets one row per state with its own meaning, and one row per context where it means something else.' '`Code name` is the identifier, table or module carrying the term. `Avoid` lists rejected synonyms.' 'A research glossary has no rows for classes or helpers.' &&
    has "$SETUP" 'The rules for the glossary'"'"'s rows, terms and formula articles are in the `my-harness:glossary-authoring` skill' &&
    lacks "$SETUP" 'A glossary row'"'"'s definition'
}

check 'the stage references' stage_references
check 'the proposal label' has "$SKILL" 'Each proposal starts with the label `Proposal:`, also where it is the recommended option of an escalation.' 'A recommendation that changes an approved hypothesis, design, protocol or algorithm is written as a line starting `Proposal:`.'
check 'the S0 evidence' has "$FRAMING" 'The evidence that the problem exists states who meets the problem, under which conditions, how its size is measured, and where a solution would show.' 'The evidence states its own limits.'
check 'the S1 review' has "$FRAMING" 'The review states the limits of the search it made.' 'The review lists fallback directions.' 'The review keeps a published result apart from the project'"'"'s intended contribution.'
check 'the S2 questions' has "$FRAMING" 'For a new or materially changed hypothesis, the agent asks the researcher for: the claim to test; its scope; the observation that would refute it.' 'Where the answers are already known, the agent proposes a short formulation for the researcher to confirm.'
check 'the S2 wait' has "$FRAMING" 'Until the researcher answers, the agent may read and offer options. It approves nothing and starts no design or implementation.' 'The agent does not ask again about a decision the researcher has approved and that has not changed.'
check 'the S2 glossary pointer' has "$FRAMING" 'New terms go through `my-harness:glossary-authoring`, and each names its code identifiers where they are known.'
check 'the S3 checks' has "$EXECUTION" 'Key computations are checked on small examples with expected values.' 'Code and tests carry the IDs of the hypothesis they serve.'
check 'the entry-module docstring' has "$EXECUTION" 'The module docstring of each experiment'"'"'s entry module states: what it computes and why; the data and conditions; what is compared; the metrics and the output files; how to run it; its `HYP-<n>`.' 'That docstring is updated whenever the module'"'"'s behaviour changes.'
check 'the S4 questions' has "$EXECUTION" 'For a new or materially changed protocol, the agent asks the researcher for: the factors varied and those held fixed; the control; the primary metric; the unit of observation; the repetition budget, at least three runs per configuration.' 'The agent neither implements nor runs that protocol until the researcher answers.'
check 'the S4 published baseline' has "$EXECUTION" 'A protocol that needs a published baseline records each difference from the publication, and keeps the data, the evaluation and the tuning budget comparable.' 'The resolved configuration of each run names the data version.' 'Runs can be found by their parameters.'
check 'the baseline entry' has "$EXECUTION" 'A baseline that is its own point of reference lives in `research/infrastructure/baselines/<name>/` with its own configuration.' 'The "Baselines" section of each `evaluation.md` that uses it links to it with a working relative link, and says what is taken for comparison.' 'No baseline entry is created for a computation that is not a baseline.'
check 'core changes in the S4 rules' has "$EXECUTION" 'In a research task'"'"'s decomposition, each experiment that needs a change to the project'"'"'s core, meaning an algorithm, a model, a public interface or a shared pipeline, is its own part with its own pull request.' 'A core change several experiments share is one part they depend on.' 'A change only to experiment configurations, records or documentation needs no part of its own under this rule.'
check 'the execution pointers' has "$EXECUTION" 'the choice of a control run for a report goes to `my-harness:baseline-selection`;' 'a question about the status of running or recently finished runs goes to `my-harness:experiment-monitoring`.'
check 'the S5 baseline step' has "$HANDOFF" '`my-harness:baseline-selection` runs before any comparative computation, table, figure or conclusion.'
check 'the S5 analysis' has "$HANDOFF" 'The analysis states: the unit of analysis; the dependence between observations; the effect size and its uncertainty.' 'A causal claim needs a design that supports it.' 'Each exploratory check names the question it tests and what would confirm it.'
check 'the S5 additional section' has "$HANDOFF" 'Additional analysis sits under a Markdown heading that starts with `Additional analysis`, and each item names the claim it tests and why it is proposed.' 'A reply that carries or summarises the draft repeats that heading and that statement.' 'Where the data show an association the design does not support as causal, the analysis states that the correlation does not establish causation.'
check 'the S6 handover' has "$HANDOFF" 'Evaluation and acceptance stay marked pending until the researcher has checked them.' 'A correction to a history file is a new dated entry that says what it corrects.' 'Every link in the handover resolves.' 'The configuration can be restored from the records the handover names.'
check 'accepting an experiment' has "$HANDOFF" 'The researcher accepts one experiment'"'"'s result in words that name it by its ID, by its pull request, or as a direct reply to its report.' 'the checks of the accepted behaviour move into the project'"'"'s regular test suite, without the full experiment, training, datasets or checkpoints;' 'a dated entry goes into the hypothesis'"'"'s `history.md` and into `research/history.md`, with the result, its key metric, the comparison'"'"'s conditions, the limits and the links, and the entry does not call the change merged.' 'Merging stays under `my-harness:task-delegation`.'
check 'the records reference' has "$RECORDS" '`running`, `completed`, `failed`, `interrupted`' '| `research/infrastructure/baselines/<name>/` |' '| The researcher accepts an experiment | A dated entry in the hypothesis'"'"'s `history.md` and in `research/history.md`'
check 'the runs of a GPU job' has "$RECORDS" 'The runs of a GPU job are in `runs/<job>/out/` of the main checkout.'
check 'the moved row rules and the pointer' moved_row_rules
check 'one glossary' has "$GLOSSARY" 'Before creating a glossary, the session looks for the existing `docs/glossary.md` and adds to it.' 'Rows and articles the request does not reach stay as they are, wording included.'
check 'the check-only request' has "$GLOSSARY" 'A request only to check the glossary changes nothing. Its report gives, for each finding, the row or article number, the rule it breaks and the fix proposed.'
check 'the term language' has "$GLOSSARY" 'In a repository whose documentation is in Russian, a row'"'"'s term is `Русский / English`. In any other repository it is the English term alone.'
check 'the English term' has "$GLOSSARY" 'The English term is checked against a relevant English source or the primary documentation of the field or tool. An accepted abbreviation and its spelling are kept.' 'A literal translation is never given as an established term.' 'Where the sources do not settle a term'"'"'s name or meaning, the session shows the options with their sources and asks the user one precise question.'
check 'the definition' has "$GLOSSARY" 'A definition states what the term means and when it applies.' 'It uses no quotation marks in place of meaning, no metaphor, no circular wording and no synonym the glossary does not define.'
check 'the article' has "$GLOSSARY" 'Each `quantity` or `hyperparameter` row that has a formula links from its definition to a numbered article. Articles sit below the table, in the same file, under the heading `Articles`.' 'the explicit formula, written piecewise or as an exact rule where one expression does not state it;' 'the domain, the units and the special cases, where the meaning depends on them.'
check 'the symbol roles' has "$GLOSSARY" 'each symbol'"'"'s role in that formula: the result, the arguments, the indices with their bounds, the sets, the parameters, the constants and the operators;' 'A link to another article may replace a repeated definition. It never replaces a symbol'"'"'s role in the current formula.'
check 'the formula source' has "$GLOSSARY" 'A formula is checked against its source, which the article names. Where the project'"'"'s form differs from the source'"'"'s, the article gives both, labelled `Project form` and `Source form`.'
check 'the numbering' has "$GLOSSARY" 'Article numbers such as `1`, `1.1` and `1.2` are visible in the headings and unique in the file.' 'which stays stable when the article'"'"'s number or heading changes.' 'A new article takes a number no article uses.' 'Articles are renumbered only where it cannot be avoided. A renumbering updates every link to the changed numbers and keeps each old anchor where it can.'
check 'the handover check' has "$GLOSSARY" 'Each changed row and article is checked against this skill'"'"'s rules.' 'Every anchor is unique, and every link into the file has a target.' 'The reply names what the sources left unresolved.'
check 'the read-only check' has "$MONITORING" 'A status check only reads. It starts, resumes and stops no run, and changes no configuration, run output or record.'
check 'the series and its plan' has "$MONITORING" 'The check first fixes which series it reports on and what one unit of progress is' '| 1 | The "Planned grid" of the hypothesis'"'"'s `evaluation.md` and its `experiments/<name>.yaml` |' '| 2 | The series'"'"' runs under `runs/`' '| 3 | A queue or a tracker that holds the series |' 'An archived run, a pilot, a cancelled run or a run under another protocol does not stand for the current series.'
check 'the count' has "$MONITORING" 'The check counts the unique units the plan sets against the units with a confirmed success. A retried unit counts once.' 'Stages with different denominators, such as tuning and the final evaluation, are counted apart, each with its own denominator.' 'A count whose denominator is unknown gets no percentage.' 'A last line that is still being written is read again later, before it counts.'
check 'the confirmation' has "$MONITORING" '| Active | the queue'"'"'s status for the series, a process matched to the series, or the series'"'"' own log changing | a busy GPU, or a file that exists |' '| Completed | the protocol'"'"'s signs together: the plan covered, a final status in `metadata.json`, the metrics and every required output | a `best` checkpoint, which can appear before the run ends |'
check 'the statuses' has "$MONITORING" '| queued |' '| running |' '| completed |' '| interrupted or failed | stopped before the plan was covered; the exact error is given where one is kept |' '| will not continue |' '| unconfirmed |' 'A machine that is offline, or a log that has gone quiet, proves no stop.' 'The report gives the time of the last confirmed check.' 'A lack of progress is judged against the interval at which the series usually writes'
check 'the report' has "$MONITORING" 'The report gives one line per series:' '<project> / <run or series>: <status>; <done>/<planned> <unit>; <what changed, or what blocks it>' 'The report gives no time estimate unless the series has a stable speed that is comparable across its units.' 'The report gives no raw logs' 'A one-off check reports even when nothing changed. Where no active run is confirmed, the report says so.'
check 'where the check runs and the watch' has "$MONITORING" 'A status check runs once, unless the user asks for a recurring watch.' 'A run on the user'"'"'s computer is checked by a test thread on that computer' 'A watch starts only when the user asks for one.' 'A watch is never a scheduled job or `/loop` in a session that starts nested sessions over Remote Control.' 'A watch reports only to the conversation.' 'A watch reports only material progress, completion, a confirmed failure or a new obstacle.' 'A watch ends when every watched run has a final status or the user cancels it.'
check 'no comparison before the choice' has "$BASELINE" 'Until the researcher chooses a control run, the agent may: read configurations and metrics; show single values of one run; gather material that does not depend on the choice. It makes no comparative computation, table, figure or conclusion.'
check 'the candidates' has "$BASELINE" '| The experiment'"'"'s records under `research/HYP-<n>-<slug>/` |' '| `runs/` |' '| `research/infrastructure/baselines/<name>/` |' 'The agent compares concrete runs, read from their configuration and metadata, never directory names alone.' 'A link in a hypothesis document is a hint, never the choice.'
check 'the comparability conditions' has "$BASELINE" 'A direct comparison needs the same: data and split; evaluation protocol; metric definition, direction and aggregation.' 'A resource measurement, such as time or memory, also needs the same hardware, load and conditions.' 'The agent lists each critical difference and each unknown. An unknown never counts as a match.' 'An unfinished or incomparable run appears only as a reference.'
check 'the three grounds' has "$BASELINE" 'The shortlist uses three independent grounds. A run that meets several appears once' 'Many matching minor settings never offset an incompatible split or protocol.' 'On a development or validation split, never on the test split the final claim rests on. A test-only result is a reference, and the agent states the risk of selecting after the fact.' 'A finished run whose `metadata.json` commit precedes the change.' 'the agent starts no run and switches no branch to find one.'
check 'the options' has "$BASELINE" '| ID | a short ID for this choice |' '| Path |' '| Difference or limit |' 'Below the options it gives a one-sentence recommendation and the question the comparison serves.' 'Where no valid control exists, it says what did not match, and offers two ways on: a report with no comparison, or getting the missing control first.'
check 'the researcher'"'"'s choice' has "$BASELINE" 'The agent asks the researcher to choose one or more IDs for each experiment, even when only one option is valid.' 'An explicit, unambiguous choice the researcher already made for this report counts.' 'These do not count: silence, the agent'"'"'s own recommendation, a link in the hypothesis document, or a choice made for an earlier report.' 'After a partial answer, only the confirmed comparisons go ahead.' 'A chosen run that does not allow a direct comparison gets a reference format the researcher agrees to, never a claim of an effect.'
check 'old runs the request names are the researcher'"'"'s choice' has "$BASELINE" 'Old runs the request names for the comparison are such a choice, and the agent compares with them without asking again. A named run that allows no direct comparison stays a reference, with no difference and no claim of an effect.'
check 'the report after the choice' has "$BASELINE" 'The report names, for each comparison: the chosen ID; its output path or revision; the metric; the limits of the comparison.' 'By default the agent edits no hypothesis document, run output or baseline entry.'

echo "fail -> $fails"
[ "$fails" -eq 0 ]
