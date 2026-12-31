#!/bin/bash
set +a -uo pipefail
unset -v ANALYSIS GUARD_DIR IN LEFT OUT PROGRAM R ROLES SID_RE TEXT UNRESOLVED dir ext i line out p r rc re role t text v z

say() { printf 'governance-guard: %s\n' "$1" >&2; }
cleared() {
  local LC_ALL=C IFS='"' t u z= i p v re
  [ "${#IN}" -le 16000 ] || return 1
  u=${IN//'\\\n'/}
  u=${u//'\\\r\n'/}
  u=${u//\$[\'\\]/}
  u=${u//[\'\"\\\/]/}
  t=${IN%$'\n'}
  t=${t//'\\'/\/}
  t=${t//\\[\"nrt]/ }
  [[ $t == \{*\} && $t != *[!\ -~]* && $t != *\\* ]] || return 1
  case ${u,,} in
    *env*|*id_rsa*|*id_ed25519*|*.pem*|*.key*|*.netrc*|*credentials*|*.npmrc*|*.pypirc*|*secrets.json*|*hosts.yml*|*.docker*|*.kube*|*.ssh*|*.aws*|*.azure*|*.configgcloud*) return 1 ;;
    *169.254.169.254*|*100.100.100.200*|*metadata.google.internal*|*curl*|*wget*) return 1 ;;
    *.githooks*|*.bashrc*|*profile*|*.zshrc*|*.claudesettings*|*.mcp.json*) return 1 ;;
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
while IFS= read -r -N 65536 t; do IN+=$t; done
IN+=$t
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
def glue($s): if length > 200 then (length / 2 | floor) as $n | (.[:$n] | glue($s)) + $s + (.[$n:] | glue($s)) else join($s) end;
def swap(from; $to): reduce from as $x (.; split($x) | glue($to));
def norm: swap("\\"; "/");
def flat: gsub("[[:cntrl:]\\x{2028}\\x{2029}\\x{202A}-\\x{202E}\\x{2066}-\\x{2069}]"; "?");
def cut: flat | .[0:200];
def example: norm | ascii_downcase | test("(^|[/=])\\.env(\\.[\\w-]+)*\\.(example|sample|template)$");
def credlike($cfg): norm
  | test("(^|[/=\\n])(\\.env(\\.[\\w-]+)*|id_rsa[^/\\n]*|id_ed25519[^/\\n]*|[^/=\\n]*\\.(pem|key)|\\.netrc|\\.git-credentials|\\.npmrc|\\.pypirc|secrets\\.json|\\.config/gh/hosts\\.yml|\\.docker/config\\.json|\\.kube/config|\\.claude/\\.credentials\\.json)(\\n|$)|(^|[/=\\n])(\\.ssh|\\.aws|\\.azure|\\.config/gcloud)([/\\n]|$)|(^|[/\\n])proc/(\\d+|self)/environ(\\n|$)"; "i")
    or ($cfg != "" and ("\n\(ascii_downcase)\n" | contains("/\($cfg)/.credentials.json\n") or contains("\n\($cfg)/.credentials.json\n")));
def credpath($cfg): credlike($cfg) and (example | not);
def protected: norm | test("(^|[/\\n])\\.git/hooks([/\\n]|$)|(^|[/\\n])\\.(bashrc|bash_profile|profile|zshrc)(\\n|$)|(^|[/\\n])documents/(powershell|windowspowershell)/[^/\\n]*profile\\.ps1(\\n|$)|(^|\\n)\\$\\{?profile\\}?(\\.\\w+)?(\\n|$)"; "i");
def settings: norm | test("(^|[/\\n])\\.claude/settings(\\.local)?\\.json(\\n|$)|(^|[/\\n])\\.mcp\\.json(\\n|$)"; "i");
def sieve(f): if length < 2 then .[] | select(f) elif glue("\n") | f then (length / 2 | floor) as $n | (.[:$n], .[$n:]) | sieve(f) else empty end;
def lines: swap("\\\r\n", "\\\n"; " ") | swap("$(", ";", "&", "|", "(", ")", "`"; "\n");
def hits(f): if f then split("\n") | sieve(f) else empty end;
def spaced: swap("\t", "\n", "\r"; " ") | if test("[^\\S ]") then swap("\u000b", "\f", "\u0085", "\u00a0", "\u1680", "\u2000", "\u2001", "\u2002", "\u2003", "\u2004", "\u2005", "\u2006", "\u2007", "\u2008", "\u2009", "\u200a", "\u2028", "\u2029", "\u202f", "\u205f", "\u3000"; " ") else . end;
def toks: spaced | swap("\"", "\u0027"; " ") | split(">>") | map(swap(">"; " > ")) | glue(" >> ") | swap("<"; " < ") | split(" ") | map(select(. != ""));
def args: . as $a | [range(length) as $i | $a[$i] | select(test("^[<>]") | not) | select(($i == 0) or ($a[$i - 1] | startswith(">") | not))];
def cmd($re): test("^(.*/)?(" + $re + ")(\\.exe)?$");
def heads: . as $t
  | [(label $out | foreach range(length) as $i ({}; .head = false
      | if .skip then .skip = false
        elif .valued and (.valued as $re | $t[$i] | test($re)) then .skip = true
        elif $t[$i] | test("^-|^[A-Za-z_][A-Za-z0-9_]*=|^[0-9.]+[smhd]?$|^(if|then|else|elif|do|while|until|!|\\{)$") then .
        else .head = true | .valued = null
          | if $t[$i] | cmd("sudo|doas") then .valued = "^-[ugUCDhprRt]$" elif $t[$i] | cmd("timeout") then .valued = "^(-[sk]|--signal|--kill-after)$"
            elif $t[$i] | cmd("xargs|exec|command|nohup|time|nice|stdbuf|env") then .
            elif ($t[$i] | cmd("git")) and $t[$i + 1] == "grep" then .
            elif ($t[$i] | cmd("(ba|z|da|k)?sh")) and ($t[$i + 1] // "" | test("^-[a-z]*c$")) then .skip = true else .last = true end end;
      select(.head) | $i, (select(.last) | break $out))), (range(length) as $i | select($t[$i] | startswith("-") and test("^-(exec|execdir|ok|okdir)$")) | $i + 1 | select(. < ($t | length)))];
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
def plain: test("[\"\u0027`\\\\#<\\[]|\\$[({\u0027]|\\(\\(|=~|[?*+@!]\\(") | not;
def inert: swap("\"", "\u0027"; "") | swap(";", "&", "|", "(", ")", "`", "\n"; "\u0001") | swap("<", ">", " ", "\t", "\r"; "\u0002") | if endswith("\\") then . + "\u0002" else . end | swap("\\"; "\u0005");
def quiet($cap): lexer as $lexer
  | [foreach (split("\n")[], null) as $l ({at: "", docs: [], load: 0};
      .o = "" | (if .at != "" and (.raw | not) then .load += 1 else . end)
      | if $l == null then .o = .held
        elif .raw or .load > $cap then .o = $l + "\n"
        elif .body then .docs[0] as $d | (if $d.tabs then $l | sub("^\\t+"; "") else $l end) as $t
          | if $t == $d.end then .docs |= .[1:] | .body = (.docs != []) | .o = "\n"
            else .raw = (($t | startswith($d.end) and test("[)\\r]")) or (($d.quoted | not) and ($l | endswith("\\"))))
              | if .raw or ($d.quoted | not) then .o = $l + "\n" else . end end
        elif .nested and .at == "" and ($l | test("^[ \\t]*\\)") | not) then .raw = true | .o = $l + "\n"
        elif .seen + ($l | length) > 40000 then .raw = true | .o = .held + $l + "\n" | .held = ""
        elif .at == "" and .docs == [] and (.nested | not) and ($l | plain) then .seen += ($l | length) | .joined = false | .o = $l + "\n"
        elif .at == "\u0027" and ($l | contains("\u0027") | not) then .seen += ($l | length) | .o = ($l | swap("$"; "\u0002") | inert) + "\u0001"
        elif .at == "\"" and ($l | test("[\"`\\\\]|\\$[({\\[]") | not) then .seen += ($l | length) | .held += $l + "\n"
        else .load += 2 | .seen += ($l | length) | .joined as $joined | .joined = false
          | (if .nested and .at == "" then $l | sub("^[ \\t]*\\)"; "") else $l end) as $rest
          | if .nested and .at == "" then .at = "\"" | .o = ")" else . end
          | (.at | length) as $skip
          | reduce (.at + $rest | match($lexer; "g")) as $m (.; $m.string as $s | (if $m.offset == 0 then $s[$skip:] else $s end) as $x
              | if .raw then .o += $x
                elif $m.captures[6].length > 0 or (($s == "(" or $s == ")" or $m.captures[3].length > 0) and .docs != []) or ($joined and $m.offset == 0 and ($s | startswith("#"))) then .raw = true | .o += .held + $x | .held = ""
                elif $s | startswith("\u0027") then .o += "\u0003" + ($x | swap("$"; "\u0002") | inert) + "\u0003" | .at = if $m.captures[2].length > 0 then "\u0027" else "" end
                elif $m.captures[3].length > 0 then .o += .held + $x | .held = "" | .at = "" | .nested = true | .docs = [$m.captures[4].string | doc]
                elif $s | startswith("\"") then .held += $x
                  | if $m.captures[2].length > 0 then .at = "\"" else .at = "" | .o += (.nested as $nested | .held | if $nested or contains("`") or (swap("\\\n"; "") | contains("$(")) then . else "\u0004" + inert + "\u0004" end) | .held = "" | .nested = false end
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
      if $l == null then [.o // "", .load] else [.o] end)] | [(map(.[0]) | glue("") | swap("+="; "=")), last[1]];
def oddopt: "(^|\\s)(-[^\\s=]*[${*?\\[\\\\\u0006]|\\{\\S)";
def ghscan: . as $t
  | ([range(length) | select($t[.] | test("^(-X|--method)$|^-X.|^--method="))] | last) as $m
  | {method: $m, value: (if $m == null then "" elif $t[$m] | test("^(-X|--method)$") then $t[$m + 1] // "" else $t[$m] | sub("^(-X|--method=)"; "") end | ascii_upcase),
     field: ([range(length) | select($t[.] | test("^(-[fF]|--field|--raw-field|--input)($|=)|^-[fF]."))] | last)};
def ghmethod($i): if (.method // -1) > $i then .value elif (.field // -1) > $i then "POST" else "GET" end;
def sedcall:
  "^sed(?:[ \\t]+-(?:[nErsuz]+i?|i(?:\\.\\w+)?|-quiet|-silent|-regexp-extended|-in-place))*[ \\t]+(?:-[nErsuz]*e[ \\t]+|--expression(?:=|[ \\t]+))?" as $head
  | "(?:s(?<d>[^\\\\\\w\\s$\u0003\u0004\u0006])(?:(?!\\k<d>)[^\\\\\\s\u0003\u0004]|\\\\.)*\\k<d>(?:(?!\\k<d>)[^\\\\\\s\u0003\u0004]|\\\\.)*\\k<d>[gpiI0-9]*|(?<a>[0-9]+|\u0002|/(?:[^/\\\\\\s\u0003\u0004]|\\\\.)*/)(?:,\\g<a>)?[pdq])" as $script
  | "(?>[ \\t]++[\u0003\u0004]*(?![-{*?\\[\u0003\u0004])[^\\s$\\\\]*)*+[ \\t]*$" as $files
  | test("\($head)\u0003\($script)\u0003\($files)") or test("\($head)(?<q>\u0004?)(?!\\S*[\\\\$\u0006])\($script)\\k<q>\($files)");
def keywords: "(?<![^\\n])(?>[ \\t]*(?:(?:if|then|else|elif|do|while|until|!|\\{)(?:[ \\t]+|$))*)";
def rgcall:
  "[\u0003\u0004]*+" as $q
  | "(?:\u0003\u0003|\u0004\u0004)*+" as $e
  | "(?!\($q)-\($q)-\($q)(?:p\($q)r\($q)e|h\($q)o\($q)s\($q)t\($q)n\($q)a\($q)m\($q)e\($q)-\($q)b\($q)i\($q)n)\($q)(?:[= \\t<>]|$))" as $named
  | "(?!\($e)(?:[*?\\[{]|\u0004\\$))" as $lead
  | "(?!(?=\($e)[\u0003\u0004]?-)(?:[^=*?\\[{ \\t<>\u0003\u0004]|\u0003[^=\u0003]*+\u0003|\u0004[^=\u0004]*+\u0004)*+[*?\\[{])" as $glob
  | "(?!(?=\($e)[\u0003\u0004]?-)[^=$ \\t<>]*+\\$)" as $var
  | "(?:[^ \\t<>$\u0002\u0003\u0004\u0006\"\u0027\\\\]|\u0003[^\u0003]*+\u0003|\u0004[^\u0004]*+\u0004)++" as $word
  | (test("[<>][ \\t]*-") | not) and test("^rg(?:[ \\t<>]++(?>\($named)\($lead)\($glob)\($var)\($word))?+)*+(?<![<>])$");
def textcall: sub(keywords; "")
  | if startswith("sed") then sedcall elif test("^rg(?=[ \\t<>]|$)") then swap("\\\u0001"; "") | rgcall else test("^(?:(?:fi|done|\\})?[ \\t]*$|(?:basename|cat|cd|cut|dirname|echo|egrep|fgrep|grep|head|jq|ls|mkdir|pwd|tail|tee|tr|true|uniq|wc)(?=[ \\t<>]|$)|git(?:[ \\t]+-C[ \\t]+(?:\u0004[^\u0004\\s]*\u0004|[^-\\s$\\\\][^\\s$\\\\]*))?[ \\t]+(?:add|commit|diff|grep|log|show|status)(?=[ \\t<>]|$))")
    or (test("^(?:printf(?![ \\t]+(?:(?:\u0003\u0003|\u0004\u0004)*[$\\\\]|\\d*[<>]))|sort|gh[ \\t]+api)[ \\t]") and (swap("\u0003", "\u0004"; "")
      | test("^printf[ \\t]+(?:--[ \\t]|[^-{*?\\[ \\t])|^sort(?:[ \\t]+-(?!-co)[^\\s${*?\\[\\\\\u0006]*|[ \\t]+(?![-{*?\\[])[^\\s$\\\\]+)*[ \\t]*$")
        or (startswith("gh") and (test(oddopt) | not) and (swap("\t"; " ") | split(" ") | map(select(. != "")) | ghscan | ghmethod(1) | test("^(GET|HEAD)$"))))) end;
def groups: split("(") as $p | if ($p | length) > 2000 or (split(")") | length) > 2000 then ["$"] else
  reduce range($p | length) as $i ({up: [], now: "", out: []};
    (if $i > 0 then .up += [.now] | .now = "" else . end) | ($p[$i] | split(")")) as $q | .now += $q[0]
    | reduce $q[1:][] as $r (.; .out += [if .up == [] or (.now | test("^\\s*$")) then "$" else .now end] | .now = (.up[-1] // "") + $r | .up |= .[:-1]))
  | .out + [.now] + .up end;
def gittext($c): [limit(1; sieve(swap("\u0003", "\u0004"; "") | test(keywords + "(?>\\s*)(tee|sed([ \\t]+-\\S+)*[ \\t]+-([a-zA-Z]*i|-in)|sort[ \\t](.*[ \\t])?-([^-\\s]*o|-o)|uniq([ \\t]+-\\S+)*([ \\t]+[^-\\s]\\S*){2})") or (test("(?<![^\\n])(?>.*?\\bgit\\b).*[ \\t]grep\\b") and test("[ \\t]([$\\\\]\\S*|\\S*[)}])?-(-op|[^-\\s]*O)"))))] == []
  and ($c | test(oddopt) or contains("--ou") or test("(?<!>)(?>>>?)(?![ \\t]*/dev/null(?![^\\s;&|)])|&[\\d-]++(?![^\\s;&|)]))") | not);
def textual: swap("\\\\"; "\u0006")
  | [split("\n")[] | if endswith("\\") and (contains("#") | not) then .[:-1] else . + "\n" end] | glue("")
  | if contains("`") or test("\\$\\{[\\s|]|[ \\t][\u0003\u0004]*\\$[\u0027\u0004]") then false else swap("\u0003", "\u0004"; "") as $c
      | (swap(">&", "<&", "&>"; ">") | groups | map(swap(";", "&", "|"; "\n") | split("\n")[]) | unique - [""])
      | all(foreach sieve(test("(?<![^\\n])(?![ \\t]*(?:(?:basename|cat|cd|cut|dirname|echo|egrep|fgrep|grep|head|jq|ls|mkdir|pwd|tail|tee|tr|true|uniq|wc)(?=[ \\t<>\\n]|$)|printf[ \\t]+[^-{*?\\[$\\\\ \\t\u0003\u0004\\n<>\\d]))")) as $call (0; . + 1; if . > 2000 then "$" else $call end); textcall) and (($c | test("\\bgit[ \\t]") | not) or gittext($c)) end;
def tools: ">|cat|less|more|head|tail|sed|awk|grep|cp|mv|tee|base64|xxd|gc|content|type|env|\\b(g[\"\u0027\\\\]*(h|i[\"\u0027\\\\]*t)|jq)\\b";
def protectednames: "\\.(env|pem|key|netrc|git|npmrc|pypirc|config|docker|kube|claude|credentials|ssh|aws|azure|bash|zshrc|mcp)|id_rsa|id_ed25519|secrets\\.json|environ|profile";
def picks($re): glue("\n") as $t | if $t | test($re; "i") | not then empty elif length < 2 then .[] elif ($t | length) > 4000 then (length / 2 | floor) as $n | (.[:$n], .[$n:]) | picks($re) else $t | match("(?<![^\n])[^\n]*(?:\($re))[^\n]*"; "gi").string end;
def joined: swap("\\\r\n", "\\\n", "$\u0003", "$\u0004", "$\"", "$\u0027"; "\u0003") | lines | swap("\u0005"; "/")
  | explode - ("\"\u0027\\\u0003\u0004" | explode) | implode | [limit(2501; split("\n") | picks(protectednames))] | if length > 2500 then . else [picks(tools)] | unique end;
def live($cap): swap("\u0005", "\u0003", "\u0004"; "\u0001") | swap("+="; "=") as $raw | quiet($cap) as [$quiet, $load] | ($quiet | swap("\u0005"; "\\")) as $marked | ($marked | swap("\u0003", "\u0004"; "")) as $text
  | (if $text == $raw then [$raw] elif $marked | textual then [$quiet] else [$raw, $quiet] end) as $read
  | [($read | .[-1] = $text), $load, ([select($load <= $cap and ($raw | test("[\"\u0027\\\\]"))) | ($read | map(rtrimstr("\n")) | unique[]) | joined | select(. != [])] | unique)];
def readhits: . as $t | [heads[] | select($t[.] | cmd("cat|less|more|head|tail|sed|awk|grep|cp|base64|xxd") or test("^(get-content|gc|type)$"; "i"))] as $h
  | (first($h[] | select($t[.] | cmd("cp|sed|awk|grep") | not)), first($h[] | select($t[.] | cmd("cp"))), first($h[] | select($t[.] | cmd("sed|awk|grep")))) as $i
  | ($t[$i + 1:] | args) as $g | ($g | map(startswith("-")) | index(false)) as $k
  | (if $t[$i] | cmd("cp") then $g[:-1] elif ($t[$i] | cmd("grep|sed|awk")) and ($g | any(test("^(-e|-f|--regexp|--file)$|^--(regexp|file)="))) then [range($g | length) as $j | select(($j == 0) or ($g[$j - 1] | test("^(-e|-f|--regexp|--file)$") | not)) | $g[$j]]
    elif ($t[$i] | cmd("grep|sed|awk")) and $k != null then $g[:$k] + $g[$k + 1:] else $g end)[];
def public: "(?!\\w*(?:TOKEN|SECRET|PASS|KEY|CREDENTIAL|AUTH|COOKIE|SESSION|PRIVATE|CERT))";
def safecall:
  "(?:[ \\t]+-(?:0|-null)(?=[ \\t]))" as $opt
  | "(?:[ \\t]*+[0-9]*+(?:&>>?|[<>]&|>>|>\\||>|<)[ \\t]*+[\\w./:-]++)" as $redir
  | "\(public)[A-Z_]\\w*+" as $n
  | "(?:[ \\t]++(?:\($n)|\"\($n)\"|\u0027\($n)\u0027))" as $name
  | "printenv(?:\\.exe)?(?:\($opt)|\($redir))*+\($name)(?:\($name)|\($redir))*+" as $call
  | "[ \\t]*+(?=$|[;|)\\r\\n]|&(?!>))" as $end
  | if length > 4000 or test("\\bxargs\\b[^;&|()`\\n]*printenv") then . else gsub("(?<q>[\"\u0027`])\($call)(?=\\k<q>(?:$|[\\s;&|)]))"; ";true"; "i") | gsub($call + $end; "true"; "i") end;
def envhits: . as $t | heads as $h | ($t[$h[]] | select(cmd("printenv"))),
  ([$h[] | select($t[.] | cmd("env"))] | max | values | select(all($t[. + 1:] | args[]; test("^-|^[A-Za-z_][A-Za-z0-9_]*="))) | $t[.]);
def writehits: . as $t | ($t[range(length) | select($t[.] | startswith(">")) | . + 1] | values),
  (heads as $h | (first($h[] | select($t[.] | cmd("tee"))), first($h[] | select($t[.] | cmd("cp|mv")))) as $i
    | ($t[$i + 1:] | args) as $g | ($g | map(select(startswith("-") | not))) as $o
    | if $t[$i] | cmd("tee") then $o[]
      else $o[-1:][], ($g | range(length) as $j | select($g[$j] == "-t") | $g[$j + 1] // empty), ($g[] | select(startswith("--target-directory=")) | ltrimstr("--target-directory=")) end);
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
def cell:
  "(?:(?<![\\w.-])|(?<=\\\\[nrt]))" as $start
  | "accessibility|agent-task|alias|api|attestation|auth|browse|cache|co|codespace|cs|completion|config|copilot|ext|extensions?|gist|gpg-key|issue|label|licenses|org|pr|preview|project|release|repo|ruleset|run|search|secret|ssh-key|status|variable|workflow" as $verb
  | "(?:\\\\\\r?\\n|\\\\(?!\($verb))[nrt]|[ \\t\"\u0027`(\\[\\\\]|\\s*+,\\s*+|(?:\\b|(?<=\\\\[nrt]))(?:args\\s*=|(?:c|list)(?=\\()))++" as $gap
  | "\\bfrom\\s+github(?:\\.\\w+)*+\\s+import\\b|\\bimport\\s+(?:[\\w.]++(?:\\s+as\\s+\\w++)?\\s*,\\s*)*+github\\b|\\b(?:import_module|__import__|library|require)\\(\\s*[\"\u0027]?github\\b" as $import
  | first((select(roles) | "my-harness/roles"), match("\($start)(?i:git(?:\\.exe)?)(?![\\w/-])", "\($start)(?i:gh(?:\\.exe)?)\($gap)(?:(?:\($verb))(?![\\w-])|-R|--repo\\b)", "(?i:api\\.github\\.com)", $import).string)
  | deny("B6-analysis-write"; "B6 analysis thread write, Claude Science call"; .; "A cell runs no git and reaches no forge: read git with the Bash tool, and put a write into the report.");
def jqenv: "(?>(?:\(word)|\\$\\([^()]*\\))+)" as $word
  | match("\\bjq(?:\\.exe)?[\"\u0027]?(?>\\s+--(?:slurpfile|rawfile|arg|argjson)\\s+\($word)\\s+\($word)|\\s+(?:--indent|-L)\\s+\($word)|\\s+-\($word)|\\s*[0-9]*[<>]+&?\\s*\($word))*\\s+(?<p>\($word))|\\bgh(?:\\.exe)?[\"\u0027]?(?>\\s+(?:(?:--jq(?:=|\\s+)|-i*q=?\\s*)(?<p>\($word))|\($word)))*"; "g")
  | .captures[] | select(.name == "p") | .string | values | . as $p
  | test("^(\u0027[^\u0027]*\u0027|\"(?:[^\"\\\\]|\\\\[\\s\\S])*+\")$") as $whole
  | sub("^(?<e>\\\\?)(?<q>[\"\u0027])(?<b>[\\s\\S]*)\\k<e>\\k<q>$"; .b) | if $p | startswith("\"") then swap("\\\""; "\"") | swap("\\$"; "$") else . end
  | (if $whole and (test("[\\\\#]") | not) then "|\"[^\"]*\"" else "" end) as $string
  | "(?i:\(public)[A-Z_]\\w*+)" as $name
  | "(?:(?<![\\w.$])env\\b(?!\\s*:)|\\$ENV\\b)(?!\\.\($name)|\\[\\\\?\"\($name)\\\\?\"\\])" as $dump
  | select(test("\\A(?>[^$e\"{,]++\($string)|[{,]\\s*env\\s*(?=\\})|\\{\\s*env\\s*(?=,)|(?!\($dump))[\\s\\S])*+\($dump)")) | $p;
def subcmd($t; $i; $skip): def go: if . >= ($t | length) then . elif $t[.] | test($skip) then . + 2 | go elif $t[.] | startswith("-") then . + 1 | go else . end; $i | go;
def gitlike: test("\\bg[\"\u0027\\\\]*(h|i[\"\u0027\\\\]*t)\\b");
def b6tools: select(gitlike) | (bare | toks) as $t
  | [range($t | length) | select($t[.] | cmd("git|gh"))] | select(. != []) as $calls
  | ([range($t | length) | select($t[.] | test("[$`]"))] | last // -1) as $var
  | ([range($t | length) | select($t[.] | test("^(commit|push|merge|rebase|tag|cherry-pick)$"))] | last // -1) as $verb
  | ($t | ghscan) as $gh
  | foreach $calls[] as $i ({past: 0}; .hit = null
      | if $t[$i] | cmd("git") then
          if $i < $verb then .hit = "git " + first($t[$i + 1:][] | select(test("^(commit|push|merge|rebase|tag|cherry-pick)$")))
          elif $i < .past or $i > $var then .
          else .past = subcmd($t; $i + 1; "^(-C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env)$") | ($t[.past] // "") as $s | if $s | test("[$`]") then .hit = "git " + $s else . end end
        elif $i < $var then .hit = "gh " + first($t[$i + 1:][] | select(test("[$`]")))
        elif $t[$i + 1] == "pr" or $t[$i + 1] == "issue" then $t[subcmd($t; $i + 2; "^(-R|--repo)$")] as $s
          | if $s != null and ($s | test(if $t[$i + 1] == "pr" then "^(view|list|ls|status|diff|checks)$" else "^(view|list|ls|status)$" end) | not) then .hit = "gh " + $t[$i + 1] + " " + $s else . end
        elif $t[$i + 1] == "api" then ($gh | ghmethod($i + 1)) as $m | if $m | test("^(GET|HEAD)$") then . else .hit = "gh api -X " + $m end
        else . end; .hit | values);
def b6heads: bare | [limit(1001; hits(test("(?<![^\\n])(?![ \\t]*(?!(?:if|then|else|elif|do|while|until|sudo|doas|timeout|xargs|exec|command|nohup|time|nice|stdbuf|env|git|(?:ba|z|da|k)?sh)\\b)[A-Za-z][\\w.-]*(?:[ \\t](?!.*-(?:exec|ok))|\\n|$))[^\\n]*[$`]")))] | if length > 1000 then null else .[] | toks as $t | $t[$t | heads[]] | select(test("[$`]")) end;
def b2re: "(^|[^0-9.])(169\\.254\\.169\\.254|100\\.100\\.100\\.200)($|[^0-9])|\\bmetadata\\.google\\.internal\\b";
def b3re: "(?:\\A|(?<=[\\n;&]))(?>[^\\n;&]*?(?=\\b(?:curl|wget)\\b))\\K\\b(curl|wget)\\b[^\\n;&]*?(?<!\\|)\\|(?!\\|)\\s*(sudo(\\s+-\\S+)*\\s+)?([^\\s|]*/)?(ba|z|da|k)?sh(\\.exe)?(?=\\s|$|[;&|)])|(^|[\\s;&|(])(?<fed>(source|\\.|(ba|z|da|k)?sh)(\\s+-\\S+)*\\s+<\\()((?![\\s;&|(]\\g<fed>)[^)\\n])*\\b(curl|wget)\\b|\\b((ba|z|da|k)?sh|eval)\\s+(-\\w+\\s+)*[\"\u0027]?(\\$\\(|`)\\s*(curl|wget)\\b";
def b7: deny("B7-command-size"; "B7 command size, Bash call"; "the command is too long to check"; "Split it, or write its text with the Write tool.");
def weigh($n; $pieces): ($n + ($pieces | length) / 5000) as $n | [if $n <= 1 then $pieces[] | toks else empty end] as $s
  | ($n + ([$s[][] | select(. != ">" and . != "<" and . != ">>")] | length) / 40000) as $n
  | [$n + ([if $n <= 1 then $s[][] else empty end | select(test("^-(exec|execdir|ok|okdir)$") or cmd("sudo|doas|timeout|xargs|exec|command|nohup|time|nice|stdbuf|env|(ba|z|da|k)?sh"))] | length) / 10000, $s];
def bashpre($c; $cfg; $bypass; $cwd):
  def count(signs): [signs as $x | ($c | split($x) | length) - 1] | add;
  (if ($c | length) > 500000 then 2 else count(";", "&", "|", "(", ")", "`") / 75000 + count("<", ">") / 20000 + count("\n") / 100000 end) as $n
  | [if $n <= 1 then limit(5001; $c | lines | split("\n") | picks(tools)) else empty end] as $pieces | weigh($n; $pieces) as [$n, $s]
  | (if $n <= 1 then $c | live(15001 - 15000 * $n) else [[], 0, []] end) as [$live, $load, $joined]
  | reduce $joined[] as $j ([$n + $load / 15000, [$s]]; . as [$n, $reads] | weigh($n + ($j | length / 2501 | floor); $j - $pieces) | .[1] |= $reads + [.]) | . as [$n, $reads]
  | if $n > 1 then b7 else ($live | map(lines)) as $lines | [$reads[][] | writehits] as $w | first(
      ($c | match(b3re) | .string | [splits("\\s+") | select(. != "")] | b3(.[0] + " ... " + .[-1])),
      ($c | match(b2re; "i") | b2(.string)),
      (select($same == "") | reduce $reads[] as $s ([]; . as $seen | . + [limit(17; (range(0; $s | length; 100) as $i | [$s[$i:$i + 100][] | readhits | select(example | not)] | sieve(credlike($cfg))) | select(IN($seen[]) | not))]) | select(length > 0) | (if length > 16 or $cwd == null then null else $c | parts end) as $parts | map(b1("Bash"; .; shellfile($c; $parts; $cwd)))),
      ($live[] | select(contains("env")) | safecall | lines | hits(contains("env")) | toks | envhits | b1env(.)),
      (select($c | test("env|ENV")) | select(any($lines[] | hits(test("\\b(jq|gh)\\b")) | toks | .[heads[]]; cmd("jq|gh"))) | $c | jqenv | b1env(.)),
      ($w | sieve(protected) | b4("Bash"; .)),
      (select($analysis == "yes") | ($c | select(roles) | b6("Bash"; "my-harness/roles")), (($live[] | match("(^|[;&|(\\n])[^\\S\\n]*\\$\\(")), ($live[-1] | match("(^|[;&|(\\n])[^\\S\\n]*`")) | b6("Bash"; "a command substitution as the command")), (reduce ($lines[] | hits(gitlike)) as $p ({}; .[$p] = true)) as $seen | ($lines[] | (hits(gitlike) | b6tools), b6heads | if . then b6("Bash"; .) else b7 end), ($live[] | select(gitlike) | swap("\u0002", ")"; " ") | swap("$(", "`"; " $ ") | swap("\u0001", ";", "&", "|"; "\n") | hits(gitlike) | select($seen[.] | not) | b6tools | b6("Bash"; .))),
      ($w | sieve(settings) | b4ask("Bash"; .; $bypass))) end;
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
  else first(
    (select($tool | startswith("mcp__remote-devices__")) | $ti.command | strings | bashpre(.; $cfg; $bypass; null)),
    (select($analysis == "yes") | (select($tool | test("mcp__.*claude-science.*__submit")) | $ti.code | strings | cell),
      (select(($tool | test("^mcp__.*github.*__"; "i")) and ($tool | sub("^.*__"; "") | test("^(get|list|search|read)_|_(read|get|list)$") | not)) | b6($tool; $tool)))) end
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
