#!/bin/bash
# Claude Code hook: sends a halo labelled with the terminal app, tmux pane and directory.
# Usage: claude-halo-hook.sh stop|permission   (hook JSON on stdin is not read)
cat >/dev/null
trigger="$(cd "$(dirname "$0")/../MacOS" && pwd)/CodexHaloTrigger"
directory="${PWD/#$HOME/~}"
prefix=""
event=completed
[ "$1" = "permission" ] && prefix="Permission · " && event=input_needed

# Prints the running application name for a bundle identifier.
app_name() {
    local name
    name=$(lsappinfo info -only name "$1" 2>/dev/null | sed -n '1s/^"\([^"]*\)".*/\1/p')
    echo "${name:-${1##*.}}"
}

if [ -z "$TMUX_PANE" ]; then
    # Outside tmux the halo stands for the whole host application.
    app="${__CFBundleIdentifier:-com.anthropic.claudefordesktop}"
    exec "$trigger" --app "$app" --event "$event" --label "${prefix}$(app_name "$app") · ${directory}"
fi

read -r focused session place < <(tmux display -p -t "$TMUX_PANE" \
    '#{&&:#{pane_active},#{&&:#{window_active},#{session_attached}}} #S #S:#I.#P #W')
# The tmux server environment belongs to the first terminal that started it.
# The terminal app comes from the most recently active client of this session.
client=$(tmux list-clients -t "$session" -F '#{client_activity} #{client_pid}' 2>/dev/null \
    | sort -n | tail -1 | cut -d' ' -f2)
[ -n "$client" ] && app=$(ps -wwE -o command= -p "$client" | tr ' ' '\n' \
    | sed -n 's/^__CFBundleIdentifier=//p' | head -1)
app="${app:-${CODEX_HALO_TMUX_APP:-com.googlecode.iterm2}}"
front=$(lsappinfo info "$(lsappinfo front)" | sed -n 's/.*bundleID="\([^"]*\)".*/\1/p')
# The user already looks at this pane.
[ "$focused" = "1" ] && [ "$front" = "$app" ] && exit 0
exec "$trigger" --app "$app" --event "$event" --source "$TMUX_PANE" --label "${prefix}$(app_name "$app") · ${place} · ${directory}"
