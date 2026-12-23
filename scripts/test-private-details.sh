#!/bin/bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/config/CLAUDE.md}
WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT
fails=0

. <(sed -nE '/^(EDGE|MAIL|SEGMENT|DRIVE|HOME_PATH|CHAT_ID|KEY)=/p' "$ROOT/scripts/test-decision-record-rules.sh")
for name in MAIL HOME_PATH CHAT_ID KEY; do
  [ -n "${!name-}" ] || { echo "pattern $name -> absent"; echo "fail -> not run"; exit 1; }
done
REST='[^][:space:][%<>*${}|"`,;:=!?()/\'"']*"
NO_PERSON='[/\]+((home|users)[/\]+(user|root|claude|deslop|ubuntu)\.?|root[/\]+[^/\]*)$'
PUBLIC_MAIL=':(noreply@anthropic\.com|git@github\.com|[^:@]+@example\.com)$'

section() { awk -v h="$2" '/^## /{on = ($0 == h)} on' "$1"; }
RULE=$(section "$PAYLOAD" '## Writing text' | grep -F 'no confidential or personal information')
CODE=$(section "$PAYLOAD" '## Writing code' | grep -F 'Secrets and environment-dependent values')
QUOTE=$(grep -F 'may quote the user' "$ROOT/config/project-instructions.md")
RECORDS=$(<"$ROOT/plugins/my-harness/skills/decision-records/SKILL.md")

check() {
  local label=$1 verdict=pass
  shift
  if ! "$@"; then verdict=FAIL; fails=$((fails + 1)); fi
  echo "$label -> $verdict"
}
states() {
  local text=${!1} phrase
  shift
  for phrase; do [[ $text == *"$phrase"* ]] || { echo "  lacks: $phrase"; return 1; }; done
}
one_bullet() { [ "$(grep -c '^\* ' <<<"$RULE")" = 1 ] && states RULE "$@"; }
hits() {
  {
    grep -naE -e "$CHAT_ID" -e "$KEY" -- /dev/null "$@"
    grep -naoE -e "$MAIL" -- /dev/null "$@" | grep -viaE -e "$PUBLIC_MAIL"
    grep -naoE -e "$HOME_PATH$REST" -- /dev/null "$@" | grep -viaE -e "$NO_PERSON"
  } 2>&1 | cut -d: -f1,2 | sort -u
}
finds() { printf '%s\n' "$1" > "$WORK/sample.md" && [ "$(hits "$WORK/sample.md")" = "$WORK/sample.md:1" ]; }
passes() { printf '%s\n' "$1" > "$WORK/sample.md" && [ -z "$(hits "$WORK/sample.md")" ]; }
clean() {
  local files found
  mapfile -d '' files < <(cd "$ROOT" && git ls-files -z -- '*.md' ':!docs/adr/' ':(glob,exclude)plugins/*/evals/**')
  echo "  git ls-files -> ${#files[@]} Markdown files"
  [ "${#files[@]}" -gt 0 ] || return 1
  found=$(cd "$ROOT" && hits "${files[@]}")
  [ -z "$found" ] || { echo "$found"; return 1; }
}

check "the payload's scope" one_bullet 'What a session writes into a repository or posts on a forge holds no confidential or personal information from the environment or from a chat session.' 'files of every kind, commit messages, pull requests, issues and comments' "a session's replies in chat are not covered. This bullet wins over this section's rule that verbatim text and quotations stay."
check "the payload's kinds" one_bullet "a computer's name, a chat message quoted word for word, an exact live value from an environment variable or a settings file, a key or secret, an absolute path into a person's home folder, a mail address, a personal name, a session, thread or message id, and the clock time of a chat message or a session"
check "the payload's exceptions" one_bullet 'measurements, test counts and version numbers; a public GitHub login; an invented example; a `~/` path; an account name that names no person, such as `user` or `root`; the author fields git sets; text the user gives to be written there; ' "and a value a file needs to work: in a private repository any, such as a deployment host, and in a public one only a value public by nature, such as a package registry, a cloud's generic paths or a service's no-reply address, any other coming from an untracked file or standing as a placeholder."
check "the payload's secrets" one_bullet 'No exception covers a key or secret.'
check 'the scan reports a file it cannot read' [ "$(hits "$WORK/absent.md")" = "grep: $WORK/absent.md" ]
check "the payload's rule for files that are no prose" states CODE "Writing text's bullet on confidential and personal information covers code, configuration and data files too, its exceptions included."
check 'the project instructions' states QUOTE 'A brief or a report may quote the user, and such a quote goes into no repository and no post on a forge.'
check "the skill's pointer" states RECORDS 'The general rule on private details is in "Writing text" of the session'"'"'s instructions, `config/CLAUDE.md` in the harness repository, and the stricter list above wins for ADRs.' '- An ADR holds no confidential or personal information'

x16=xxxxxxxxxxxxxxxx
uuid=00000000-0000-0000-0000-000000000000
for text in 'name@example.org' '`name@example.com.org`' 'x-noreply@anthropic.com' 'noreply@anthropic.com.org' 'git@github.com.org' 'a@example.com, name@example.org' '`/home/name/x`' '/home/user.name/x' '/home/username' '/home/user/x and /home/name' 'PATH=/home/user:/home/name' '`C:\Users\name`' '/c/Users/name' '/root/x=/home/name' '/home/имя/x' "\`$uuid\`" "/root/$uuid" "/home/user/$uuid" "session_$x16" "?thread=cmsg_$x16" "\`msg_$x16\`" "/root/cmsg_$x16" "\`sk-$x16$x16\`" "ghp_$x16$x16" "AKIA${x16^^}" "-----BEGIN PRIVATE"' KEY-----'; do
  check "the scan finds: $text" finds "$text"
done
for text in 'Claude <noreply@anthropic.com>' 'name@example.com.' 'a@example.com b@example.com' 'git@github.com:<owner>/<repo>.git' '`ssh://git@github.com/<owner>/<repo>`' '`git@github.com`' '`/home/user/x`' '/home/user.' '/home/user?' '/home/user:/home/claude' '`/root/.claude/settings.json`' 'CARGO_HOME=/home/deslop/.cargo' '`C:\Users\user\x`' '/home/<name>/x' '`~/.claude`' 'session <id>' 'tool@0.6.8' 49cc2ac; do
  check "the scan passes: $text" passes "$text"
done
check 'repository: no tracked Markdown outside docs/adr/ and evals holds a private detail a pattern finds' clean

echo "fail -> $fails"
[ "$fails" -eq 0 ]
