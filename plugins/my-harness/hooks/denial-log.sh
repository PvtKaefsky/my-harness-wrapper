#!/bin/bash

denial_log() {
  {
    local dir line
    dir=${CLAUDE_CONFIG_DIR:-${HOME:+$HOME/.claude}}
    [ -n "$dir" ] || return 0
    command -v jq || return 0
    dir="$dir/my-harness"
    set -- "${1-}" "${2-}" "${3-}" "${4-}" "${5-}"
    line=$(MSYS2_ARG_CONV_EXCL="*" jq -n -c --arg session "${1:0:400}" --arg hook "${2:0:400}" --arg rule "${3:0:400}" --arg tool "${4:0:400}" --arg matched "${5:0:800}" '
      def clean($n): explode | map(if . < 32 or (. >= 127 and . < 160) or . == 8232 or . == 8233 then 63 else . end) | implode | .[0:$n];
      {time: (now | strftime("%Y-%m-%dT%H:%M:%SZ")), session: ($session | clean(100)), hook: ($hook | clean(100)), rule: ($rule | clean(100)), tool: ($tool | clean(100)), matched: ($matched | clean(200))}') || return 0
    ( umask 077 && mkdir -p -- "$dir" && printf '%s\n' "$line" >> "$dir/denials.jsonl" )
  } >/dev/null 2>&1
  return 0
}
