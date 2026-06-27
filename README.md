# claude-code-terminal-notify

Reliable macOS desktop notifications for [Claude Code](https://claude.com/claude-code)
running in **Apple Terminal** — that actually focus the right tab when you click them.

- 🔐 **Allow?** — when Claude needs permission, the banner shows the *specific* pending
  action (`Bash — run the tests`, `Write — config.swift`, a URL, a search query…).
- 💬 **Waiting for you** — when Claude has been idle waiting on your input.
- ✅ **Done** — when Claude finishes a turn, with the topic of what it did.
  Suppressed when you're already looking at that tab, so it's not per-turn spam.
- **Click any notification → it jumps to the exact Terminal tab** running that session.

## What it looks like

```
┌──────────────────────────────────┐   ┌──────────────────────────────────┐
│  Terminal                        │   │  Terminal                        │
│  🔐 Allow?                       │   │  ✅ Done                         │
│  StickySync                      │   │  StickySync                      │
│  Bash — run the test suite       │   │  Pushed the fix and tagged v0.7… │
└──────────────────────────────────┘   └──────────────────────────────────┘
        ↑ permission, with the                  ↑ finished — topic of what
          specific pending action                 it did (only when you're away)
```

> Replace this with a real screenshot/GIF — `Cmd-Shift-5` while a notification is on screen.

## Why not just use terminal-notifier?

`terminal-notifier` 2.0.0 posts a banner and then **exits immediately**. Its click
actions (`-execute` / `-activate`) are delivered to a delegate that only runs while the
process is alive — so on modern macOS (Sonoma / Sequoia) **clicking a terminal-notifier
notification does nothing**. Even system-level `-sender` app activation fails.

This uses [`alerter`](https://github.com/vjeantet/alerter) instead, which **stays alive
and blocks until you click**, then reports the activation. That's the piece that makes
click-to-focus work. On click, an AppleScript matches the Terminal tab by its `tty` and
raises the window — so you land on the *exact* session, not just "Terminal somewhere".

## Requirements

- macOS, **Apple Terminal** (`Terminal.app`)
- [`jq`](https://jqlang.github.io/jq/) (`brew install jq`)
- Xcode command line tools (for `codesign` verification)

## Install

```sh
git clone https://github.com/<you>/claude-code-terminal-notify.git
cd claude-code-terminal-notify
./install.sh
```

The installer downloads `alerter` from its GitHub release, **verifies its code-signing
Team ID** before trusting it, copies it and `notify.sh` into `~/.claude/hooks/`, and
merges the `Notification` + `Stop` hooks into `~/.claude/settings.json` (backed up first).

On the first notification you click, macOS will ask to **allow notifications** and to let
it **control Terminal** — approve both (one-time).

## How it works

`~/.claude/settings.json` runs `notify.sh` on two Claude Code hook events:

```json
{
  "hooks": {
    "Notification": [{ "matcher": "", "hooks": [{ "type": "command", "command": "/Users/you/.claude/hooks/notify.sh notify" }] }],
    "Stop":         [{ "matcher": "", "hooks": [{ "type": "command", "command": "/Users/you/.claude/hooks/notify.sh stop"   }] }]
  }
}
```

- The hook returns in a few ms; `alerter` runs **detached** and blocks in the background.
- Notifications are grouped per-tab (`--group claude-<tty>`) so a new one replaces the old
  (and the old `alerter` process exits — no pile-up). A 1h `--timeout` is an orphan backstop.
- Banner text is enriched from the session transcript (`transcript_path`): the pending
  tool's `description` / `file_path` / `url` / `query`, or the last assistant message topic.

## Customisation

- **Emojis / wording / sounds**: edit the `case "$mode"` block in `notify.sh`.
- **Don't want "Done" notifications**: remove the `Stop` hook from `settings.json`.
- **Always notify on Done (even when focused)**: delete the `is_focused` early-return in the
  `stop` branch.

## Other terminals (iTerm2, Ghostty, WezTerm…)

The tab-focus logic is **Apple-Terminal-specific** — it matches `Terminal.app` tabs by `tty`
via AppleScript. The notification + transcript enrichment work anywhere, but you'd need to
rewrite the `focus` branch (and `is_focused`) for your terminal's scripting model. PRs welcome.

## Uninstall

```sh
rm ~/.claude/hooks/notify.sh ~/.claude/hooks/alerter
# then remove the "Notification" and "Stop" entries from ~/.claude/settings.json
```

## Credits

Built on [alerter](https://github.com/vjeantet/alerter) by Valère Jeantet.
