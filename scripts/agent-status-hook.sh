#!/bin/sh
# Writes the state of one Claude Code session to a small JSON file that agent-status.nvim
# watches. Claude Code runs it on its hook events with the event's JSON on stdin.
#
# Usage: agent-status-hook.sh <busy|waiting|done|end>
#
# It must stay cheap: it runs on every tool call. So it uses no jq, starts git nowhere, and
# walks the process tree only on the first event of a session.

state="$1"
dir="${AGENT_STATUS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-status}"

# Claude Code sends one line of JSON. Join lines anyway, so a pretty-printed payload works too.
input=$(tr -d '\n')

field() {
  printf '%s' "$input" | sed -nE "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"(([^\"\\\\]|\\\\.)*)\".*/\\1/p"
}

session=$(field session_id)
# The id names a file, so accept nothing but a plain id.
case "$session" in
'' | *[!A-Za-z0-9_-]*) exit 0 ;;
esac

file="$dir/$session.json"
if [ "$state" = "end" ]; then
  rm -f "$file" "$dir/$session.pids" "$dir/$session.topic"
  exit 0
fi

case "$state" in
busy | waiting | done) ;;
*) exit 0 ;;
esac

mkdir -p "$dir" || exit 0

# The process chain links the session to a Neovim terminal buffer (its job pid is one of
# them), and the first ancestor that is not a shell is Claude Code itself, which the plugin
# polls to drop sessions that died without a SessionEnd.
pids_file="$dir/$session.pids"
if [ -s "$pids_file" ]; then
  read -r pids agent <"$pids_file"
else
  pids=""
  agent=0
  pid=$PPID
  i=0
  while [ "$i" -lt 12 ] && [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
    pids="${pids:+$pids,}$pid"
    line=$(ps -o ppid=,comm= -p "$pid" 2>/dev/null) || break
    set -- $line
    parent=$1
    name=${2##*/}
    name=${name#-}
    if [ "$agent" -eq 0 ]; then
      case "$name" in
      sh | bash | zsh | dash | fish | env) ;;
      *) agent=$pid ;;
      esac
    fi
    pid=$parent
    i=$((i + 1))
  done
  printf '%s %s\n' "$pids" "$agent" >"$pids_file"
fi

cwd=$(field cwd)
tmp="$file.$$"
printf '{"session":"%s","state":"%s","time":%s,"cwd":"%s","pids":[%s],"agent":%s}\n' \
  "$session" "$state" "$(date +%s)" "$cwd" "$pids" "$agent" >"$tmp" && mv -f "$tmp" "$file"
exit 0
