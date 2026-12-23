# Starscream

Starscream shows a glowing card at the edge of your screen when an AI agent finishes, fails or needs you.
Point at a card to read the answer. Then reply, approve or jump to its window from there. Only the Open icon at the top jumps.
Click a todo box on a Sutragana card to tick it, or right-click it for its status menu. Sutragana saves the change.
Select text on a card to copy it. A rainbow along the edge of the selection shows that it was copied.

It works with Claude Code, Codex, Claude desktop, Codex desktop and Sutragana. No client needs another one to run.

## Install

```bash
make install
```

This builds `Starscream.app`, installs it in `/Applications`, connects the hooks of Claude Code and Codex, and opens it.
Each changed settings file gets a dated backup beside it. The hooks of the older Sutragana desk and Codex Halo are replaced.
`scripts/retire-codex-halo.sh` lists what is left of Codex Halo, and removes it with `--go`.

The build needs a [Sutragana](https://github.com/sizhky/sutragana) checkout, because the card draws answers with Sutragana's components.
Set `SUTRAGANA=<path>` if yours is not in `~/Code/Personal/sutragana`. The installed app does not need it.

## Settings

Open the star in the menu bar, then **Settings**: the look, the monitors, the clients and start at login.
A new look applies at once, and the newest card slides out for 4 seconds to show it.
The Glass look has a **Frost** slider, from clear to solid.
**Closed card height** sets how tall the closed cards are on every monitor. On a crowded edge they keep that height and overlap, and the lower end of each card, with its logo, stays in sight.
While the window is open, the screen edge also shows three test cards (`web/samples.ts`). When you clear one, the next of the seven kinds takes its place. Their buttons reach no app.

## What a card can do

| Session | Open | Reply | Approve or answer |
|---|---|---|---|
| Claude Code in tmux or Rex | yes | yes | yes |
| Claude Code in another terminal | app only | no | yes |
| Codex in tmux or Rex | yes | yes | yes, but its own questions have no hook |
| Claude desktop | yes | no | yes |
| Codex desktop | yes | as a draft | yes |
| Sutragana | yes | yes | yes |

## How it works

A client sends ids, never the answer. Starscream reads the answer from the client's own session file, or asks Sutragana for it.

- `StarscreamCore/Server.swift` listens on 127.0.0.1:19422 only.
- `Desk.swift` keeps the newest event of 20 sessions and holds the hook of a tool call that waits for you.
- `Sessions.swift` reads session files, `Terminals.swift` types replies, and `Sutragana.swift` talks to Sutragana.
- `Starscream/Panels.swift` shows the page in `web/` on each monitor.
- `Starscream/Glass.swift` draws the Glass look with macOS Liquid Glass, at the places that `web/glass.ts` reports.

**Safety.** Any program on this Mac can put a card on the desk. Only Starscream's own page can read cards, approve, type or open, because each start makes a new secret for it.
A reply is typed only when the same agent is in front and its prompt is empty. One decision answers one request, and a late click approves nothing.

**Limits.** Codex shows its own prompt only after the hook lets go, so that card waits 10 minutes. Claude Code shows its prompt at the same time.
The session file formats are internal to their tools, so an update of a tool can hide its cards.

## Another client

```bash
curl http://127.0.0.1:19422/health
```

`POST /desk` takes `{tool, session, project, place}`. A new tool also needs a reader in `Sessions.swift`.

## Development

`make test` runs the Swift and page tests. `Starscream --serve` runs the desk without panels.
`STARSCREAM_PORT`, `STARSCREAM_HOME` and `STARSCREAM_TOKEN` keep such a run apart from the installed app.
