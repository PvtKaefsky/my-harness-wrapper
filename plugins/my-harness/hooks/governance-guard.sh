#!/bin/bash
set +a -uo pipefail
unset -v ANALYSIS GUARD_DIR IN LEFT OUT PROGRAM R ROLES SID_RE TEXT UNRESOLVED dir ext i line out p r rc re role t text v z

say() { printf 'governance-guard: %s\n' "$1" >&2; }
cleared() {
  local LC_ALL=C IFS='"' t=${IN%$'\n'} z= i p v re
  [ "${#t}" -le 16000 ] || return 1
  t=${t//'\\'/\/}
  t=${t//\\[\"nrt]/ }
  [[ $t == \{*\} && $t != *[!\ -~]* && $t != *\\* ]] || return 1
  case ${t,,} in
    *env*|*id_rsa*|*id_ed25519*|*.pem*|*.key*|*.netrc*|*credentials*|*.npmrc*|*.pypirc*|*secrets.json*|*hosts.yml*|*.docker*|*.kube*|*.ssh*|*.aws*|*.azure*|*.config/gcloud*) return 1 ;;
    *169.254.169.254*|*100.100.100.200*|*metadata.google.internal*|*curl*|*wget*) return 1 ;;
    *.git/hooks*|*.bashrc*|*profile*|*.zshrc*|*.claude/settings*|*.mcp.json*) return 1 ;;
  esac
  read -r -a p <<< "$t"
  [ $((${#p[@]} % 2)) -eq 1 ] || return 1
  for ((i = 0; i < ${#p[@]}; i += 2)); do z+=${p[i]}\"; done
  z=${z%\"}
  v=$'("|\1|-?(0|[1-9][0-9]*)|true|false|null)'
  re="\{(\":$v(,\":$v)*)?\}|\[($v(,$v)*)?\]"
  for i in {1..9}; do
    [[ $z =~ $re ]] || break
    z=${z//"${BASH_REMATCH[0]}"/$'\1'}
  done
  [ "$z" = $'\1' ]
}
resolve_role() {
  local -a r
  local out
  out=$(jq -r 'select(type == "object") | (.session_id | strings | select(test("^[A-Za-z0-9_-]{1,200}$"))), (.transcript_path | strings)' 2>/dev/null <<< "$IN") || return
  mapfile -t r <<< "${out//$'\r'/}"
  [ -n "${r[1]-}" ] && [ -f "${r[1]}" ] || return
  role=
  [ -f "$ROLES/${r[0]}" ] && read -r role < "$ROLES/${r[0]}"
  [ -z "$role" ] || return
  role=$(jq -n -r '
    def first_line: sub("^\\s+"; "") | (split("\n")[0] // "") | sub("\\s+$"; "");
    def marked: contains("<relay from=\"coordinator\"") and contains("<note>")
      and (split("<note>") | last | first_line | gsub("&gt;"; ">") | test("^analysis-thread -> base: \\S+$"));
    def texts: strings, (arrays[] | objects | select(.type == "text") | .text | strings);
    first(inputs | select(.isSidechain != true)
      | if .type == "assistant" then "none"
        elif .type == "user" and any(.message.content | texts; marked) then "analysis-thread"
        else empty end)' 2>/dev/null < "${r[1]}")
  role=${role//$'\r'/}
  [ -n "$role" ] || return
  ( umask 077 && mkdir -p -- "$ROLES" && set -C && printf '%s\n' "$role" > "$ROLES/${r[0]}" ) >/dev/null 2>&1
  [ "$role" != analysis-thread ] || ANALYSIS=yes
}
IFS= read -r -N 1000000000 IN
ANALYSIS=
UNRESOLVED=
ROLES=${CLAUDE_CONFIG_DIR:-${HOME:+$HOME/.claude}}/my-harness/roles
SID_RE='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]{1,200})"'
t=$IN
while [[ $t =~ $SID_RE ]]; do
  role=
  [ -f "$ROLES/${BASH_REMATCH[1]}" ] && read -r role < "$ROLES/${BASH_REMATCH[1]}"
  if [ "$role" = analysis-thread ]; then ANALYSIS=yes; break; fi
  [ -n "$role" ] || UNRESOLVED=yes
  t=${t#*"${BASH_REMATCH[0]}"}
done
if [ -z "$ANALYSIS" ] && [ -n "$UNRESOLVED" ] && [ -n "${CLAUDE_CONFIG_DIR:-${HOME:-}}" ] && [[ $IN == *'"transcript_path"'* ]]; then
  resolve_role
fi
[ -n "$ANALYSIS" ] || ! cleared || exit 0

case "${BASH_SOURCE[0]}" in */*) GUARD_DIR=${BASH_SOURCE[0]%/*} ;; *) GUARD_DIR=. ;; esac
. "$GUARD_DIR/denial-log.sh" 2>/dev/null || denial_log() { :; }

LEFT=131072
slurp() {
  local LC_ALL=C IFS= rc
  TEXT=
  [ -f "$1" ] || return 1
  { ! read -r -d '' -n "$LEFT" TEXT; } < "$1"
  rc=$?
  LEFT=$((LEFT - ${#TEXT}))
  TEXT=${TEXT//$'\r\n'/$'\n'}
  return "$rc"
}
same() {
  local text ext
  slurp "$1" || return 1
  text=$TEXT
  for ext in example sample template; do
    slurp "$1.$ext" && [ "$text" = "$TEXT" ] && return 0
  done
  return 1
}

PROGRAM='
def norm: gsub("\\\\"; "/");
def flat: gsub("[[:cntrl:]\\x{2028}\\x{2029}\\x{202A}-\\x{202E}\\x{2066}-\\x{2069}]"; "?");
def cut: flat | .[0:200];
def credpath($cfg):
  norm as $p
  | (($p | test("(^|[/=])(\\.env(\\.[\\w-]+)*|id_rsa[^/]*|id_ed25519[^/]*|[^/=]*\\.(pem|key)|\\.netrc|\\.git-credentials|\\.npmrc|\\.pypirc|secrets\\.json|\\.config/gh/hosts\\.yml|\\.docker/config\\.json|\\.kube/config|\\.claude/\\.credentials\\.json)$|(^|[/=])(\\.ssh|\\.aws|\\.azure|\\.config/gcloud)(/|$)|(^|/)proc/(\\d+|self)/environ$"; "i"))
     or ($cfg != "" and ($p | ascii_downcase | (endswith("/" + $cfg + "/.credentials.json") or . == $cfg + "/.credentials.json"))))
    and ($p | test("(^|[/=])\\.env(\\.[\\w-]+)*\\.(example|sample|template)$"; "i") | not);
def protected: norm | test("(^|/)\\.git/hooks(/|$)|(^|/)\\.(bashrc|bash_profile|profile|zshrc)$|(^|/)documents/(powershell|windowspowershell)/[^/]*profile\\.ps1$|^\\$\\{?profile\\}?(\\.\\w+)?$"; "i");
def settings: norm | test("(^|/)\\.claude/settings(\\.local)?\\.json$|(^|/)\\.mcp\\.json$"; "i");
def swap(from; $to): reduce from as $x (.; split($x) | join($to));
def segs: swap("\\\r\n", "\\\n"; " ") | swap("$(", ";", "&", "|", "(", ")", "`"; "\n") | split("\n");
def toks: if length > 1000 and contains(" ") then split(" ") | map(select(. != "") | toks[]) else gsub("[\"\u0027]"; " ") | gsub("(?<r>>>?|<)"; " \(.r) ") | [splits("\\s+") | select(. != "")] end;
def args: . as $a | [range(length) as $i | $a[$i] | select(test("^[<>]") | not) | select(($i == 0) or ($a[$i - 1] | startswith(">") | not))];
def cmd($re): test("^(.*/)?(" + $re + ")(\\.exe)?$");
def heads: . as $t | def go($i; $op): if $i >= ($t | length) then empty
  elif $op != "" and ($t[$i] | test($op)) then go($i + 2; $op)
  elif $t[$i] | test("^-|^[A-Za-z_][A-Za-z0-9_]*=|^[0-9.]+[smhd]?$|^(if|then|else|elif|do|while|until|!|\\{)$") then go($i + 1; $op)
  else $i, (if $t[$i] | cmd("sudo|doas") then go($i + 1; "^-[ugUCDhprRt]$") elif $t[$i] | cmd("timeout") then go($i + 1; "^(-[sk]|--signal|--kill-after)$")
    elif $t[$i] | cmd("xargs|exec|command|nohup|time|nice|stdbuf|env") then go($i + 1; "")
    elif ($t[$i] | cmd("git")) and $t[$i + 1] == "grep" then go($i + 1; "")
    elif ($t[$i] | cmd("(ba|z|da|k)?sh")) and ($t[$i + 1] // "" | test("^-[a-z]*c$")) then go($i + 2; "") else empty end) end;
  [go(0; ""), (range(length) as $i | select($t[$i] | test("^-(exec|execdir|ok|okdir)$")) | $i + 1 | select(. < ($t | length)))];
def lexer:
  "\\$\\{(?![ \\t|])(?:[^{}\"\u0027`\\\\$\\s]|\\$\\w|[ \\t](?!#))*+\\}" as $var
  | "`[^`\\\\\"\u0027#<]*`" as $tick
  | "\\$\u0027(?:[^\u0027\\\\]|\\\\.)*+\u0027" as $ansi
  | "\u0027[^\u0027]*\u0027" as $single
  | "(?<sub>\\$\\((?:(?!\\bcase\\b)[^()\"\u0027`\\\\#<$]|\\\\.|\($single)|\($ansi)|\\g<double>|\\g<sub>|\($var)|\\$\\$|\\$(?![({\\[\u0027]))*+\\))" as $sub
  | "[^\"\\\\`$]|\\\\.|\($tick)|\($var)|\\$\\$|\\$(?![({\\[])" as $in
  | "<<-?[ \\t]*(?:\($single)|\"[^\"\\\\`$]*\"|\\\\?[\\w.-]+)(?![^ \\t;&|()<>])" as $doc
  | "(?<![^ \\t])\\\\\\z|\\$\\$|(?<![^ \\t;&|(])#.*|<<<|\($doc)"
    + "|\($ansi)|\($single)|(?<double>\"(?:\($in)|\($sub))*+\")|(?<open>\u0027[^\u0027]*\\z|\"(?:\($in)|\\g<sub>)*+\\\\?\\z)|(?<nested>\"(?:\($in)|\\g<sub>)*+\\$\\([ \\t]*cat[ \\t]+(?<end>\($doc))\\z)|\($tick)|\($var)"
    + "|(?:[^\\\\\"\u0027`$#<>()=?*+@!\\[]|\\\\[^;&|()<> \\t]#*)+|(?<escaped>\\\\.)#*|\\$(?![{\\[\u0027])|\\((?!\\()(?<![?*+@!]\\()|=(?!~)|<(?!<)|[>?*+@!]|\\)(?!#)|(?<![)<>])#|(?<![\\w\\]])\\[|(?<unread>.+)";
def doc: capture("^<<(?<tabs>-?)[ \\t]*(?<end>.*)") | .tabs |= (. == "-") | .quoted = (.end | test("^[\"\u0027\\\\]")) | .end |= (ltrimstr("\\") | if test("^[\"\u0027]") then .[1:-1] else . end);
def bare: swap("\"", "\u0027", "\\"; "");
def inert: swap("\"", "\u0027"; "") | swap(";", "&", "|", "(", ")", "`", "\n"; "\u0001") | swap("<", ">", " ", "\t", "\r"; "\u0002") | if endswith("\\") then . + "\u0002" else . end;
def quiet: lexer as $lexer
  | [foreach (split("\n")[], null) as $l ({at: "", docs: []};
      .o = ""
      | if $l == null then .o = .held
        elif .raw then .o = $l + "\n"
        elif .body then .docs[0] as $d | (if $d.tabs then $l | sub("^\\t+"; "") else $l end) as $t
          | if $t == $d.end then .docs |= .[1:] | .body = (.docs != []) | .o = "\n"
            else .raw = (($t | startswith($d.end) and test("[)\\r]")) or (($d.quoted | not) and ($l | endswith("\\"))))
              | if .raw or ($d.quoted | not) then .o = $l + "\n" else . end end
        elif .nested and .at == "" and ($l | test("^[ \\t]*\\)") | not) then .raw = true | .o = $l + "\n"
        elif .seen + ($l | length) > 40000 then .raw = true | .o = .held + $l + "\n" | .held = ""
        else .seen += ($l | length) | .joined as $joined | .joined = false
          | (if .nested and .at == "" then $l | sub("^[ \\t]*\\)"; "") else $l end) as $rest
          | if .nested and .at == "" then .at = "\"" | .o = ")" else . end
          | (.at | length) as $skip
          | reduce (.at + $rest | match($lexer; "g")) as $m (.; $m.string as $s | (if $m.offset == 0 then $s[$skip:] else $s end) as $x
              | if .raw then .o += $x
                elif $m.captures[6].length > 0 or (($s == "(" or $s == ")" or $m.captures[3].length > 0) and .docs != []) or ($joined and $m.offset == 0 and ($s | startswith("#"))) then .raw = true | .o += .held + $x | .held = ""
                elif $s | startswith("\u0027") then .o += ($x | swap("$"; "\u0002") | inert) | .at = if $m.captures[2].length > 0 then "\u0027" else "" end
                elif $m.captures[3].length > 0 then .o += .held + $x | .held = "" | .at = "" | .nested = true | .docs = [$m.captures[4].string | doc]
                elif $s | startswith("\"") then .held += $x
                  | if $m.captures[2].length > 0 then .at = "\"" else .at = "" | .o += (.nested as $nested | .held | if $nested or contains("`") or (swap("\\\n"; "") | contains("$(")) then . else inert end) | .held = "" | .nested = false end
                elif $s | startswith("#") and length > 1 then .
                elif $m.captures[5].length > 0 then .o += "\u0002"
                elif $s | startswith("<<") and . != "<<<" then .docs += [$s | doc]
                else .joined = ($s == "\\") | .o += $x end)
          | if .at != "" and .docs != [] then .raw = true | .o += .held | .held = "" else . end
          | if .raw then .o += "\n"
            elif .at == "\"" then .held += "\n"
            elif .at != "" then .o += "\u0001"
            else .o += "\n" | .body = (.docs != [] and (.joined | not)) end
        end;
      .o // "")] | join("") | swap("+="; "=");
def runner: "(^|[^\\w.-])(sh|bash|zsh|dash|ash|ksh|csh|tcsh|fish|pwsh|powershell|cmd|eval|source|ssh|su|xargs|watch|parallel|trap|python|perl|ruby|php|node|awk|gawk|mawk|nawk|flock|docker|podman)[\\d.]*(\\.exe)?(?![\\w./-])|(?-i:\\$\\{?!?SHELL\\b)";
def runs_text: swap("\\\r\n"; "\\\n") | swap("\\\n"; "") | test(runner; "i") or (bare | test(runner; "i")) or test("(^|[;&|()`{!\\n]|\\b(if|then|else|elif|do|while|until|time|command|builtin)\\s)\\s*(\\w+=(\"[^\"]*\"|\\$\u0027[^\u0027]*\u0027|\\$\\{[^}]*\\}|\\S)*+\\s+|(\\d+|\\{\\w+\\}|-p)\\s+|\\d*[<>]++&?+\\s*+\\S++\\s+)*[\"\u0027\\\\]?\\.[\"\u0027]?\\s");
def live: quiet as $q | if $q | runs_text then swap("+="; "=") else $q end;
def readhits: . as $t | [heads[] as $i | select($t[$i] | cmd("cat|less|more|head|tail|sed|awk|grep|cp|base64|xxd") or test("^(get-content|gc|type)$"; "i"))
  | ($t[$i + 1:] | args) as $g | ($g | map(startswith("-")) | index(false)) as $k
  | (if $t[$i] | cmd("cp") then $g[:-1] elif ($t[$i] | cmd("grep|sed|awk")) and ($g | any(test("^(-e|-f|--regexp|--file)$|^--(regexp|file)="))) then [range($g | length) as $j | select(($j == 0) or ($g[$j - 1] | test("^(-e|-f|--regexp|--file)$") | not)) | $g[$j]]
    elif ($t[$i] | cmd("grep|sed|awk")) and $k != null then $g[:$k] + $g[$k + 1:] else $g end)[]];
def safecall:
  "(?:[ \\t]+-(?:0|-null)(?=[ \\t]))" as $opt
  | "(?:[ \\t]*+[0-9]*+(?:&>>?|[<>]&|>>|>\\||>|<)[ \\t]*+[\\w./:-]++)" as $redir
  | "(?!\\w*(?:TOKEN|SECRET|PASS|KEY|CREDENTIAL|AUTH|COOKIE|SESSION|PRIVATE|CERT))[A-Z_]\\w*+" as $n
  | "(?:[ \\t]++(?:\($n)|\"\($n)\"|\u0027\($n)\u0027))" as $name
  | "printenv(?:\\.exe)?(?:\($opt)|\($redir))*+\($name)(?:\($name)|\($redir))*+" as $call
  | "[ \\t]*+(?=$|[;|)\\r\\n]|&(?!>))" as $end
  | if length > 4000 or test("\\bxargs\\b[^;&|()`\\n]*printenv") then . else gsub("(?<q>[\"\u0027`])\($call)(?=\\k<q>(?:$|[\\s;&|)]))"; ";true"; "i") | gsub($call + $end; "true"; "i") end;
def envhits: . as $t | [heads[] as $i | $t[$i] | select(cmd("printenv"))]
  + [heads[] as $i | select($t[$i] | cmd("env")) | select([$t[$i + 1:] | args[] | select(test("^-|^[A-Za-z_][A-Za-z0-9_]*=") | not)] | length == 0) | $t[$i]];
def writehits: . as $t | [range(length) as $i | select($t[$i] | startswith(">")) | $t[$i + 1] // empty]
  + [heads[] as $i | ($t[$i + 1:] | args) as $g | ($g | map(select(startswith("-") | not))) as $o
    | if $t[$i] | cmd("tee") then $o[]
      elif $t[$i] | cmd("cp|mv") then $o[-1:][], ($g | range(length) as $j | select($g[$j] == "-t") | $g[$j + 1] // empty), ($g[] | select(startswith("--target-directory=")) | ltrimstr("--target-directory="))
      else empty end];
def deny($rule; $label; $m; $next): {k: "deny", rule: $rule, m: ($m | cut), text: ($label + ": " + ($m | cut) + ". " + $next)};
def b1($tool; $m; $file): deny("B1-credential-read"; "B1 credential read, " + $tool + " on"; $m; "Credentials stay out of the session: ask the user for the one value the task needs, or read the .env.example template.") + {file: $file};
def absolute: test("^(/[^/]|[A-Za-z]:[/\\\\])");
def file($cwd): if test("^~|[*?\\[{]") then "" else (if absolute then . else $cwd + "/" + . end | if absolute and flat == . then . else "" end) end;
def word: "([^\\s;&|()<>`\"\u0027\\\\]|\\\\[\\s\\S]|\"([^\"\\\\]|\\\\[\\s\\S])*\"|\u0027[^\u0027]*\u0027)+";
def parts: if length > 4000 or test("\\bgit\\s+grep\\b") or (gsub(word; "") | test("[\"\u0027]")) then null
  else [match(word; "g").string | select(test("^([\"\u0027]?)[\\w./:@+,-]+\\1$") | not) | toks[]] end;
def shellfile($c; $parts; $cwd): . as $p
  | if $parts != null and test("^[\\w./:@+,-]+$") and ($parts | index([$p]) == null)
      and (absolute or ($c | test("\\b(cd|pushd|popd|chdir|execdir|okdir|sudo|doas|set-location)\\b"; "i") | not)) then file($cwd) else "" end;
def b1env($m): deny("B1-env-dump"; "B1 environment dump"; $m; "printenv and a bare env print every secret in the environment: ask the user for the one value the task needs.");
def b2($m): deny("B2-metadata-endpoint"; "B2 cloud metadata endpoint"; $m; "Metadata endpoints hand out instance credentials: the user runs any step that needs them.");
def b3($m): deny("B3-download-exec"; "B3 download piped to a shell"; $m; "Running a project'"'"'s install script this way is the user'"'"'s step: download it with curl -o <file>, read it, and ask the user to run it.");
def b4($tool; $m): deny("B4-protected-write"; "B4 protected write, " + $tool + " into"; $m; "Git hooks and shell profiles run code outside the review gate: ask the user to make this change.");
def b4ask($tool; $m; $bypass): ("B4 settings write, " + $tool + " into " + ($m | cut) + ". Changing a project'"'"'s Claude Code or MCP settings is the user'"'"'s step to approve; in a headless session, ask the user to make this change.") as $r
  | if $bypass then {k: "deny", rule: "B4-settings-write", m: ($m | cut), text: $r}
    else {k: "ask", m: ($m | cut), json: ({hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: ("governance-guard: " + $r)}} | tojson)} end;
def b6($tool; $m): deny("B6-analysis-write"; "B6 analysis thread write, " + $tool + " call"; $m; "An analysis thread changes no repository and no forge: put the step in its report, and ask the coordinator for a thread that may make it.");
def roles: test("my-harness[/\\\\]+roles"; "i");
def subcmd($skip): . as $a | def go($j): if $j >= ($a | length) then null elif $a[$j] | test($skip) then go($j + 2) elif $a[$j] | startswith("-") then go($j + 1) else $a[$j] end; go(0);
def ghmethod: . as $a
  | ([range(length) as $j | $a[$j] | if test("^(-X|--method)$") then $a[$j + 1] // "" elif test("^-X.") then .[2:] elif startswith("--method=") then .[9:] else empty end] | last)
    // (if any($a[]; test("^(-[fF]|--field|--raw-field|--input)($|=)|^-[fF].")) then "POST" else "GET" end)
  | ascii_upcase;
def b6tools: if test("g[\"\u0027\\\\]*[ih]") | not then [] else (bare | toks) as $t | $t | [range(length) as $i | $t[$i + 1:] as $g
  | if $t[$i] | cmd("git") then first(($g[] | select(test("^(commit|push|merge|rebase|tag|cherry-pick)$"))),
      ($g | subcmd("^(-C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env)$") | strings | select(test("[$`]"))) | "git " + .)
    elif ($t[$i] | cmd("gh")) and any($g[]; test("[$`]")) then first($g[] | select(test("[$`]")) | "gh " + .)
    elif ($t[$i] | cmd("gh")) and ($g[0] == "pr" or $g[0] == "issue") then ($g[1:] | subcmd("^(-R|--repo)$")) as $s
      | select($s != null and ($s | test(if $g[0] == "pr" then "^(view|list|ls|status|diff|checks)$" else "^(view|list|ls|status)$" end) | not)) | "gh " + $g[0] + " " + $s
    elif ($t[$i] | cmd("gh")) and $g[0] == "api" then ($g[1:] | ghmethod) as $m | select($m | test("^(GET|HEAD)$") | not) | "gh api -X " + $m
    else empty end] end;
def b6heads: if test("[$`]") | not then [] else (bare | toks) as $t | $t | [heads[] as $i | $t[$i] | select(test("[$`]"))] end;
def b2re: "(^|[^0-9.])(169\\.254\\.169\\.254|100\\.100\\.100\\.200)($|[^0-9])|\\bmetadata\\.google\\.internal\\b";
def b3re: "\\b(curl|wget)\\b[^\\n;&]*?(?<!\\|)\\|(?!\\|)\\s*(sudo(\\s+-\\S+)*\\s+)?(\\S*/)?(ba|z|da|k)?sh(\\.exe)?(?=\\s|$|[;&|)])|(^|[\\s;&|(])(source|\\.|(ba|z|da|k)?sh)(\\s+-\\S+)*\\s+<\\([^)\\n]*\\b(curl|wget)\\b|\\b((ba|z|da|k)?sh|eval)\\s+(-\\w+\\s+)*[\"\u0027]?(\\$\\(|`)\\s*(curl|wget)\\b";
def bashpre($c; $cfg; $bypass; $cwd):
  [$c | segs[] | select(test(">|cat|less|more|head|tail|sed|awk|grep|cp|mv|tee|base64|xxd|gc|content|type"; "i")) | toks] as $s
  | ($c | live) as $live
  | first(
      ($c | match(b3re) | .string | [splits("\\s+") | select(. != "")] | b3(.[0] + " ... " + .[-1])),
      ($c | match(b2re; "i") | b2(.string)),
      (select($same == "") | [limit(17; $s[] | readhits[] | select(credpath($cfg)))] | select(length > 0) | (if length > 16 then null else $c | parts end) as $parts | map(b1("Bash"; .; shellfile($c; $parts; $cwd)))),
      ($live | safecall | segs[] | select(contains("env")) | toks | envhits[] | b1env(.)),
      ($s[] | writehits[] | select(protected) | b4("Bash"; .)),
      ($s[] | writehits[] | select(settings) | b4ask("Bash"; .; $bypass)),
      (select($analysis == "yes") | ($c | select(roles) | b6("Bash"; "my-harness/roles")), ($live | match("(^|[;&|(\\n])\\s*(\\$\\(|`)") | b6("Bash"; "a command substitution as the command")), ($live | segs[] | (b6tools + b6heads)[] | b6("Bash"; .)), ($live | swap("\u0002", ")"; " ") | swap("$(", "`"; " $ ") | swap("\u0001", ";", "&", "|"; "\n") | split("\n")[] | b6tools[] | b6("Bash"; .))));
input as $in
| if ($in | type) != "object" then error("not an object") else . end
| ($in.tool_name // "" | strings) as $tool
| ($in.tool_input // {} | objects) as $ti
| ($ENV.CLAUDE_CONFIG_DIR // "" | norm | sub("/+$"; "") | split("/") | last // "" | ascii_downcase) as $cfg
| ($in.permission_mode == "bypassPermissions") as $bypass
| (($in.cwd | strings) // "") as $cwd
| if $tool == "Bash" then bashpre($ti.command // "" | strings; $cfg; $bypass; $cwd)
  elif $tool == "WebFetch" then first($ti.url // "" | strings | match(b2re; "i") | b2(.string))
  elif $tool == "Read" or $tool == "Grep" or $tool == "Glob" then
    select($same == "")
    | [(($ti.file_path, $ti.path | strings | [., file($cwd)]), ($ti.glob | strings | [., ""]),
        (select($tool == "Glob") | $ti.pattern | strings | [., if $ti.path == null then file($cwd) else "" end]))
      | . as [$p, $file] | $p | select(credpath($cfg)) | b1($tool; $p; $file)]
  elif $tool == "Edit" or $tool == "Write" or $tool == "MultiEdit" or $tool == "NotebookEdit" then
    first(($ti.file_path, $ti.notebook_path | strings) as $p | if $p | protected then b4($tool; $p) elif $p | settings then b4ask($tool; $p; $bypass) elif $analysis == "yes" and ($p | roles) then b6($tool; $p) else empty end)
  elif $analysis == "yes" and ($tool | test("^mcp__.*github.*__"; "i")) and ($tool | sub("^.*__"; "") | test("^(get|list|search|read)_|_(read|get|list)$") | not) then b6($tool; $tool)
  else empty end
| (arrays[], objects)
| .k, ($in.session_id // "" | tostring | flat), (.rule // ""), $tool, (if .k == "deny" then .text else .json end | flat), (.m // "" | flat), (.file // "")
'

if ! command -v jq >/dev/null 2>&1; then
  say 'jq is not on PATH, so the call was not checked.'
  exit 0
fi
decide() {
  if ! OUT=$(jq -n -r --arg same "$1" --arg analysis "$ANALYSIS" "$PROGRAM" 2>/dev/null <<< "$IN"); then
    say 'could not read the hook input, so the call was not checked.'
    exit 0
  fi
  [ -n "$OUT" ] || exit 0
  mapfile -t R <<< "${OUT//$'\r'/}"
}
decide ''
i=0
while [ -n "${R[i + 6]-}" ] && same "${R[i + 6]}" 2>/dev/null; do i=$((i + 7)); done
if [ "$i" -ge "${#R[@]}" ]; then decide yes; i=0; fi
R=("${R[@]:i:6}")
case "${R[0]}" in
  deny)
    say "${R[4]}"
    denial_log "${R[1]}" governance-guard "${R[2]}" "${R[3]}" "${R[5]}"
    exit 2 ;;
  ask) printf '%s\n' "${R[4]}" ;;
esac
exit 0
