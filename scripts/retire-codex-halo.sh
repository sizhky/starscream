#!/bin/sh
# Retires Codex Halo, the app that Starscream replaces.
#   retire-codex-halo.sh        lists what would change
#   retire-codex-halo.sh --go   changes it: each edited file gets a dated backup, and the app goes to the Trash
set -eu
app=${CODEX_HALO_APP:-"/Applications/Codex Halo.app"}
tmux=$HOME/.tmux.conf
codex=${CODEX_HOME:-$HOME/.codex}/config.toml
stamp=$(date +%Y%m%d-%H%M%S)
go=${1:-}

# The tmux hooks that dismiss a halo, and their comment. Every other line stays, also focus-events.
halo_tmux='set-hook .*CodexHaloTrigger|^# Codex Halo:'
# The halo's place in Codex's notify chain: the option and the line after it.
halo_codex='/^[[:space:]]*"--previous-notify",[[:space:]]*$/ { held = $0; next }
    held != "" { if ($0 !~ /CodexHaloTrigger/) { print held; print } held = ""; next }
    { print }'

if [ -f "$tmux" ] && grep -Eq "$halo_tmux" "$tmux"; then
    echo "$tmux loses these lines:"
    grep -En "$halo_tmux" "$tmux"
    if [ "$go" = --go ]; then
        cp -p "$tmux" "$tmux.before-halo-retired-$stamp"
        next=$(grep -Ev "$halo_tmux" "$tmux")
        printf '%s\n' "$next" > "$tmux"
    fi
fi
if [ -f "$codex" ] && grep -q CodexHaloTrigger "$codex"; then
    echo "$codex loses these lines:"
    awk "$halo_codex" "$codex" | diff "$codex" - | grep '^<' || echo "  none: the notify setting has another shape, so edit it by hand"
    if [ "$go" = --go ]; then
        cp -p "$codex" "$codex.before-halo-retired-$stamp"
        next=$(awk "$halo_codex" "$codex")
        printf '%s\n' "$next" > "$codex"
    fi
fi
if [ -d "$app" ]; then
    echo "$app goes to the Trash"
    [ "$go" = --go ] && mv "$app" "$HOME/.Trash/Codex Halo $stamp.app"
fi
[ "$go" = --go ] && echo "Done. A tmux server that already runs keeps its hooks until it restarts." || echo "Dry run. Add --go to change this."
