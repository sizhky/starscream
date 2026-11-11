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
3. installs it in `/Applications`, where the macOS 27 menu bar allow list applies;
4. backs up `~/.codex/config.toml`;
5. chains the halo trigger before your current Codex notifier;
6. adds the Claude `Stop` and permission hooks and backs up `~/.claude/settings.json`;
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

A halo can carry a `source` and a `label`. Halos with a source stay pending
until a dismiss call for that source; interaction with the app clears only
halos without a source.

```bash
curl -X POST "http://127.0.0.1:19421/halo?app=com.googlecode.iterm2&source=%2512&label=2%3A1.1%20api"
curl -X POST "http://127.0.0.1:19421/halo/dismiss?source=%2512"
```

The Claude hook labels each halo with the tmux pane (`session:window.pane
name`) and directory, and skips the halo when that pane is already in front.
Add **iTerm** in Settings > Applications so its halos show. To clear a pane's
halo when you focus that pane, add the `focus-events` and `--dismiss` hooks
from `~/.tmux.conf` (see the Codex Halo block there).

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
