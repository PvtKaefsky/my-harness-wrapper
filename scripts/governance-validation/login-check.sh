#!/bin/bash
set -uo pipefail

if [ $# -ne 2 ] || ! [[ "$2" =~ ^[0-9]+$ ]]; then
  echo "usage: login-check.sh LOGIN_FILE MARGIN_SECONDS" >&2
  exit 64
fi
expires=$(jq -r '.claudeAiOauth.expiresAt | if type == "number" then floor else empty end' "$1" 2> /dev/null)
if [ -z "$expires" ]; then
  echo "login-check: $1 has no numeric .claudeAiOauth.expiresAt; sign in with the live CLI and rerun" >&2
  exit 1
fi
left=$(( expires / 1000 - $(date +%s) ))
if [ "$left" -lt "$2" ]; then
  echo "login-check: the login in $1 expires in ${left}s, under the ${2}s a run needs; let the live CLI refresh its login (run any claude command in a terminal) and rerun with the same --results file" >&2
  exit 1
fi
echo "login-check: the login expires in ${left}s"
