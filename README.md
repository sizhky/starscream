# Codex Halo

Codex Halo puts a pulsing green glow around every connected Mac display when
Codex finishes a turn. The glow stays until you click or scroll inside Codex,
or type while Codex is frontmost. The overlay never takes mouse or keyboard
focus. If Codex is not running, the glow stops after seven seconds.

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
6. opens the app and registers it to start at login.

Restart Codex after the first install so it reloads the `notify` command.

## Use

Click the dotted-circle menu-bar icon to test the halo, disable it, change its
duration, change its login setting, or quit.

You can also trigger it directly:

```bash
curl -X POST http://127.0.0.1:19421/halo
open "codexhalo://show"
```

The HTTP server binds only to `127.0.0.1`, accepts only `POST /halo`, and does
not read or store Codex task text.

## Develop

```bash
make test
make package
```

The app uses Swift, AppKit, Core Animation, and macOS Service Management. It
needs macOS 13 or newer. Accessibility permission lets it detect keyboard
interaction; it does not need Screen Recording or Notification Center access.
