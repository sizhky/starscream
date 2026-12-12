#!/bin/bash
# Claude Code hook: sends a halo labelled with the tmux pane and directory.
# Usage: claude-halo-hook.sh stop|permission   (hook JSON on stdin is not read)
cat >/dev/null
trigger="$(cd "$(dirname "$0")/../MacOS" && pwd)/CodexHaloTrigger"
directory="${PWD/#$HOME/~}"
prefix=""
event=completed
[ "$1" = "permission" ] && prefix="Permission · " && event=input_needed

if [ -z "$TMUX_PANE" ]; then
    # Outside tmux the halo stands for the whole host application.
    app="${__CFBundleIdentifier:-com.anthropic.claudefordesktop}"
    exec "$trigger" --app "$app" --event "$event" --label "${prefix}${directory}"
fi

app="${CODEX_HALO_TMUX_APP:-com.googlecode.iterm2}"
read -r focused place < <(tmux display -p -t "$TMUX_PANE" \
    '#{&&:#{pane_active},#{&&:#{window_active},#{session_attached}}} #S:#I.#P #W')
front=$(lsappinfo info "$(lsappinfo front)" | sed -n 's/.*bundleID="\([^"]*\)".*/\1/p')
# The user already looks at this pane.
[ "$focused" = "1" ] && [ "$front" = "$app" ] && exit 0
exec "$trigger" --app "$app" --event "$event" --source "$TMUX_PANE" --label "${prefix}${place} · ${directory}"
