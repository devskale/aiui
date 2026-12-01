# Ctrl+C / Ctrl+V policy on Windows — Windows Terminal / VS Code → herdr → pi

> Third doc in the series: `foot-herdr-pi-ctrl-c.md` (pi5 console) ·
> `ghostty-herdr-pi-ctrl-c.md` (ubugrill console) · **this** (Windows client).
> Same unified policy everywhere:

| key | with selection | without selection |
|-----|----------------|-------------------|
| `Ctrl+C` | **copy** to clipboard | byte `0x03` reaches the app → SIGINT (shell) / **clear editor** (pi) |
| `Ctrl+V` | **paste** text | **paste** text |

Plus (pi, all platforms): `Ctrl+C` twice < 0.5 s = **exit**. `Esc` = interrupt/abort.

## Why almost nothing needs configuring on Windows

**ghostty does not exist on Windows** (macOS/Linux only). The terminal layer is
**Windows Terminal (WT)** or the VS Code integrated terminal — and WT's `copy`
action is *performable by design* (official docs, quoted via
[microsoft/terminal#15349](https://github.com/microsoft/terminal/discussions/15349)):

> Copy: This copies the selected terminal content to your clipboard.
> **If no selection exists, the key chord is sent directly to the terminal.**

WT defaults: `Ctrl+C` = copy (performable, falls through as `0x03` when nothing is
selected), `Ctrl+V` = paste. That is byte-for-byte the unified policy — **leave
them at default; do not "harden" Ctrl+C into a copy-only binding.**

When you `ssh` from Windows into ubugrill/pi5, the terminal in the path is the
**local WT**, not the remote ghostty/foot — the remote terminal configs in the
sibling docs only apply when sitting at those consoles. Over SSH, WT's defaults
already do the right thing before the bytes ever leave the machine.

## pi running natively on Windows

From <https://pi.dev/docs/latest/windows>:

- pi **requires a bash shell**: custom `shellPath` in `~/.pi/agent/settings.json`
  → else Git Bash (`C:\Program Files\Git\bin\bash.exe`) → else `bash.exe` on PATH.
  Git for Windows is sufficient for most setups.

```json
{ "shellPath": "C:\\cygwin64\\bin\\bash.exe" }
```

Platform keybinding differences (pi keybindings docs):

| action | Linux/macOS | Windows |
|--------|-------------|---------|
| `app.clipboard.pasteImage` | `ctrl+v` | **`alt+v`** (ctrl+v stays free for WT paste) |
| `app.suspend` | `ctrl+z` | **none** |
| `app.clear` (clear editor, 2× = exit) | `ctrl+c` | `ctrl+c` — same |

> ⚠️ **Never add `ctrl+c` to `app.interrupt`.** pi routes `app.interrupt` *before*
> `app.clear`, so that override silently kills the double-Ctrl+C exit and turns it
> into pi's double-*escape* action (session tree picker). This exact regression
> happened on ubugrill 2026-08-19 — see the update section in
> `ghostty-herdr-pi-ctrl-c.md`. Interrupt stays on `Esc`.

## herdr on Windows

herdr supports Windows natively (GA per its CHANGELOG):

- Native Windows clients can attach to Linux/macOS servers: `herdr --remote <ssh-target>`.
- Windows recognizes `Ctrl+1`–`Ctrl+9` as keybindings, not control characters (#2910).
- Prefix is still `ctrl+b`; herdr forwards `0x03` and bracketed paste untouched
  (byte-level proof in `ghostty-herdr-pi-ctrl-c.md`).

## Enter-key remaps (WT + VS Code)

pi uses the Kitty keyboard protocol for real modifier-Enter events
(<https://pi.dev/docs/latest/terminal-setup>). WT needs explicit `sendInput`
actions so pi sees `Shift+Enter` (new line) and `Alt+Enter` (queue follow-up)
instead of WT eating them (WT binds `Alt+Enter` to fullscreen by default).

**Windows Terminal** — `settings.json` (Ctrl+Shift+, or Settings → Open JSON file):

```json
{
  "actions": [
    { "command": { "action": "sendInput", "input": "\u001b[13;2u" }, "keys": "shift+enter" },
    { "command": { "action": "sendInput", "input": "\u001b[13;3u" }, "keys": "alt+enter" }
  ]
}
```

If an `actions` array already exists, merge the objects in. Fully close/reopen
WT afterwards.

**VS Code** — ≥ 1.109.5 enables the Kitty protocol in the integrated terminal by
default (works out of the box). Older versions need, in `%APPDATA%\Code\User\keybindings.json`:

```json
{
  "key": "shift+enter",
  "command": "workbench.action.terminal.sendSequence",
  "args": { "text": "\u001b[13;2u" },
  "when": "terminalFocus"
}
```

## Summary matrix (all three stacks)

| stack | terminal layer | why Ctrl+C works | extra config |
|-------|----------------|------------------|--------------|
| pi5 console | foot | Ctrl+C deliberately unbound; `Ctrl+Shift+C` copies | `foot-herdr-pi-ctrl-c.md` |
| ubugrill console | ghostty 1.3.1 | `performable:ctrl+c=copy_to_clipboard:mixed` | `ghostty-herdr-pi-ctrl-c.md` |
| **Windows (WT/VS Code)** | Windows Terminal | **WT default** — `copy` action is inherently performable | Enter-key `sendInput` above |

## Sources

- https://pi.dev/docs/latest/windows — bash requirement, `shellPath`
- https://pi.dev/docs/latest/terminal-setup — WT/VS Code Enter remaps, Kitty protocol
- https://pi.dev/docs/latest/keybindings — Windows defaults (`alt+v`, no suspend)
- https://github.com/microsoft/terminal/discussions/15349 — WT copy action pass-through quote
- herdr CHANGELOG — Windows GA, `--remote` from Windows (#2329), Ctrl+1–9 (#2910)
