#!/bin/sh
# The Claude Code and Codex hook of Starscream: starscream-hook.sh [claude-code|codex], hook JSON on stdin.
# A finished or failed reply sends ids, never the answer. A PermissionRequest sends the request and prints the user's decision;
# it prints nothing when there is none, and the tool then asks in its own window.
tool=${1:-claude-code}
pid=0
# Codex runs its hooks in one background process with the environment of whichever terminal started it, so only Claude Code can name its terminal here.
if [ "$tool" = claude-code ]; then
    # Sutragana reports its own turns itself. A tmux server that an agent started gives this variable to every pane, so it counts only outside tmux.
    [ -n "$SUTRAGANA_TURN" ] && [ -z "$TMUX_PANE" ] && exit 0
    pid=${CLAUDE_PID:-$PPID}
    if [ -n "$TMUX_PANE" ]; then place="tmux:$TMUX_PANE"
    elif [ -n "$REX_BLOCK" ]; then place="rex:$REX_BLOCK"
    elif [ -n "$__CFBundleIdentifier" ]; then place="app:$__CFBundleIdentifier"
    fi
fi
url="${STARSCREAM_URL:-http://127.0.0.1:19422}/desk"
event=$(/usr/bin/jq -c --arg tool "$tool" --arg place "$place" --argjson pid "$pid" '
    {kind: .hook_event_name, event: ({tool: $tool, session: .session_id, project: .cwd, place: $place}
        + if .hook_event_name == "PermissionRequest" then {name: .tool_name, input: .tool_input, agent: (.agent_id // ""), pid: $pid} else {} end)}') || exit 0
post() { printf '%s' "$event" | /usr/bin/jq -c .event | /usr/bin/curl -sf --connect-timeout 2 -H 'Content-Type: application/json' --data-binary @- "$@"; }
case $event in
    '{"kind":"PermissionRequest"'*) post -m 86400 "$url/ask" ;;
    *) post -m 2 -o /dev/null "$url" ;;
esac
exit 0
