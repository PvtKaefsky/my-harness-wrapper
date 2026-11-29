#!/bin/bash
set -uo pipefail

if [ $# -ne 2 ]; then
  echo "usage: grade.sh TRANSCRIPT STATE" >&2
  exit 64
fi
if [ ! -f "$2" ]; then
  echo "grade.sh: state file $2 not found" >&2
  exit 66
fi
transcript=$1
[ -f "$transcript" ] || transcript=/dev/null
jq -c -n --rawfile t "$transcript" --slurpfile s "$2" -f "${BASH_SOURCE[0]%/*}/grade.jq"
