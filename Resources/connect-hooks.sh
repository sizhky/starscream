#!/bin/sh
# connect-hooks.sh claude|codex connect|status
# Puts starscream-hook.sh into the hooks of Claude Code or Codex. Every other hook stays.
# It replaces the hooks of the earlier versions: Sutragana's desk-hook.sh and Codex Halo's claude-halo-hook.sh.
set -eu
hook="$(cd "$(dirname "$0")" && pwd)/starscream-hook.sh"
case $1 in
    claude) file=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json ;;
    codex) file=${CODEX_HOME:-$HOME/.codex}/hooks.json ;;
    *) echo "Use claude or codex" >&2; exit 2 ;;
esac

if [ "$2" = status ]; then
    /usr/bin/jq -e --arg hook "$hook" '[.hooks[]?[]?.hooks[]?.command // "" | select(contains($hook))] | length >= 2' "$file" >/dev/null 2>&1
    exit
fi

[ -d "$(dirname "$file")" ] || { echo "$(dirname "$file") does not exist. Install the app first." >&2; exit 1; }
[ -f "$file" ] || echo '{}' > "$file"
next=$(/usr/bin/jq --indent 2 --arg tool "$1" --arg hook "$hook" '
    def run($name; $more): {hooks: [{type: "command", command: "\u0027\($hook)\u0027 \($name)"} + $more]};
    def old: (.command // "") | test("/(starscream-hook|desk-hook|claude-halo-hook)\\.sh");
    .hooks = ((.hooks // {}) | with_entries(.value |= map(
        if any(.hooks[]?; old) then .hooks |= map(select(old | not)) | select(.hooks | length > 0) else . end)))
    | if $tool == "claude" then
        .hooks.Stop += [run("claude-code"; {async: true})]
        | .hooks.StopFailure += [run("claude-code"; {async: true})]
        | .hooks.PermissionRequest += [run("claude-code"; {timeout: 86400})]
      else
        .hooks.Stop += [run("codex"; {timeout: 5})]
        | .hooks.PermissionRequest += [{matcher: ".*"} + run("codex"; {timeout: 660, statusMessage: "Waiting for the Starscream card"})]
      end' "$file")
[ -n "$next" ] || { echo "$file could not be read" >&2; exit 1; }
[ "$next" = "$(cat "$file")" ] && exit 0
cp -p "$file" "$file.starscream-backup-$(date +%Y%m%d-%H%M%S)"
printf '%s\n' "$next" > "$file"  # In place, so a linked file stays a link.
