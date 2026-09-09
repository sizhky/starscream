# Codex Halo

Codex Halo puts a colored glow around every connected Mac display when an
enabled app finishes work. The glow stays until you interact with that app.
When several apps finish, each app gets one full pulse before the next color.
The overlay never takes mouse or keyboard focus.

## Demo

https://github.com/user-attachments/assets/777e7616-ccc7-4786-acbd-c7185b47e520

## Install

```bash
make install
```

The install command:

1. runs the tests;
2. builds and signs `Codex Halo.app`;
3. installs it in `~/Applications`;
4. backs up `~/.codex/config.toml`;
5. chains the halo trigger before your current Codex notifier;
6. adds the Claude completion hook and backs up `~/.claude/settings.json`;
7. opens the app and registers it to start at login.

Restart Codex after the first install so it reloads the `notify` command.

## Use

Open **Settings > Applications** from the dotted-circle menu-bar icon to add
apps, test one app, choose its color, or disable it. **Cycle Duration** controls
the length of one full pulse before the next pending app appears.
**Dismiss Shortcut** picks the system-wide key that hides the color now on
screen; the next pending app takes over at once. It starts at ⌘Escape, and
**Off** removes it.

You can also trigger it directly:

```bash
curl -X POST "http://127.0.0.1:19421/halo?app=com.openai.codex"
open "codexhalo://show?app=com.anthropic.claudefordesktop"
```

The HTTP server binds only to `127.0.0.1`, accepts only `POST /halo`, and does
not read or store task text. macOS does not provide a public API for reading
other apps' Notification Center events, so each app needs a hook or command
that calls this local trigger.

## Develop

```bash
make test
make package
```

The app uses Swift, AppKit, Core Animation, and macOS Service Management. It
needs macOS 13 or newer. Accessibility permission lets it detect keyboard
interaction; it does not need Screen Recording or Notification Center access.
