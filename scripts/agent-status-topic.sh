#!/bin/sh
# Optional: keeps a 2 to 3 word topic for a session, written next to its state file. It is
# off unless AGENT_STATUS_TOPICS=1, because it makes one Haiku call for each prompt. Needs jq.

[ "$AGENT_STATUS_TOPICS" = "1" ] || exit 0
[ -n "$AGENT_STATUS_IN_TOPIC" ] && exit 0 # the nested `claude -p` below
command -v jq >/dev/null 2>&1 || exit 0

dir="${AGENT_STATUS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-status}"
input=$(cat)
prompt=$(printf '%s' "$input" | jq -r '.prompt // ""' | head -c 600)
session=$(printf '%s' "$input" | jq -r '.session_id // ""')
case "$session" in
'' | *[!A-Za-z0-9_-]*) exit 0 ;;
esac
[ -z "$prompt" ] && exit 0

(
  export AGENT_STATUS_IN_TOPIC=1
  file="$dir/$session.topic"
  current=$(cat "$file" 2>/dev/null)
  reply=$(claude -p --model haiku "You keep a 2 to 3 word tag that names what a coding session is about.
Current tag: \"${current:-none}\"
Latest user message:
---
$prompt
---
If the current tag still fits, or the message is too vague to tell, reply with exactly KEEP.
Otherwise reply with a new tag of at most 3 short words, plain text, and nothing else." 2>/dev/null)
  tag=$(printf '%s' "$reply" | tr '\n' ' ' | sed 's/[^A-Za-z0-9 ._-]//g' |
    awk '{n=(NF<3?NF:3); for(i=1;i<=n;i++) printf "%s%s", $i, (i<n?" ":"")}')
  { [ -z "$tag" ] || [ "$tag" = "KEEP" ] || [ "$tag" = "$current" ]; } && exit 0
  mkdir -p "$dir" && printf '%s' "$tag" >"$file"
) </dev/null >/dev/null 2>&1 &
exit 0
