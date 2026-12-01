# Keyboard Test Plan — ghostty → herdr → pi (ubugrill)

Manual checklist for the **ubugrill** keyboard policy described in
[`ghostty-herdr-pi-ctrl-c.md`](./ghostty-herdr-pi-ctrl-c.md). The pi5/foot
equivalent (with keyd remap proofs) is [`../../KB-TESTPLAN.md`](../../KB-TESTPLAN.md).

Config under test (ubugrill, 2026-09-08):

| layer | version | config |
|-------|---------|--------|
| ghostty | 1.3.1 | `~/.config/ghostty/config` |
| herdr | 0.9.0 | `~/.config/herdr/config.toml` (standard `[keys]` set applied 2026-09-08) |
| pi | 0.85.1 | `~/.pi/agent/keybindings.json` (only `pasteImage → ctrl+alt+v`) |

## 0. Already verified automatically (no human needed)

- `ghostty +validate-config` → exit 0; bogus-prefix negative control → `InvalidFormat` ✓
- ghostty lines present: `performable:ctrl+c=copy_to_clipboard:mixed`, `ctrl+v=paste_from_clipboard`, `alt+backspace=text:\x1b\x7f` ✓
- pi `keybindings.json` valid JSON, only `app.clipboard.pasteImage: ctrl+alt+v` (2026-08-19 regression fix applied) ✓
- herdr binds neither `ctrl+c` nor `ctrl+v` ✓ (verified with no `[keys]` table;
  the standard set applied 2026-09-08 adds only `shift+alt+*` / `ctrl+alt+*`
  chords + `prefix+f` — still no `ctrl+c`/`ctrl+v`)
- ~~⚠️ byte-injection through herdr (`pane send-keys` → `0x03`) could not be run from the agent sandbox (no `HERDR_ENV`)~~ — **run 2026-09-08** once `HERDR_ENV=1` appeared: B1 PTY level ✓ and C2/C3/C4/C5/C6/C7/C8/C9 ✓ incl. shift+enter bytes, a real aborted turn, and a real image-paste (after `apt install xclip`; details in `.issues/kb-ghostty-stack-manual-test.md`). C1 (mouse selection) proved non-simulatable — injected SGR drags are runtime-gated. Human taps remain for ghostty-intercept / herdr-client / selection checks.

## 1. Human checklist — tick in the order given

### A. ghostty alone (plain shell tab)

| # | press | expect | ✓ |
|---|-------|--------|---|
| A1 | select text, `Ctrl+C` | copies to clipboard (`wl-paste` shows it) | ☐ |
| A2 | no selection, run `sleep 100`, `Ctrl+C` | **SIGINT** — sleep dies, new prompt | ☐ |
| A3 | `Ctrl+V` | pastes text (bracketed paste) | ☐ |
| A4 | `Ctrl+Shift+C` / `Ctrl+Shift+V` | explicit copy / paste fallback | ☐ |
| A5 | `Alt+Backspace` after a word | deletes word backward | ☐ |

### B. ghostty → herdr (pane running `sleep 100`)

| # | press | expect | ✓ |
|---|-------|--------|---|
| B1 | `Ctrl+C` | pane's process gets SIGINT (sleep dies) → **herdr forwards `0x03`** | ☐ |
| B2 | `Ctrl+V` | text pastes into pane | ☐ |
| B3 | `Ctrl+B` then `?` | herdr help/keymap opens (prefix alive) | ☐ |

### C. ghostty → herdr → pi (the regression checks)

| # | press | expect | ✓ |
|---|-------|--------|---|
| C1 | editor has text, select it, `Ctrl+C` | copies selection | ☐ |
| C2 | editor has text, **no selection**, `Ctrl+C` | **clears editor** (not abort) | ☐ |
| C3 | **two** `Ctrl+C` < 0.5 s apart | **pi exits** (the 2026-08-19 regression) | ☐ |
| C4 | `Esc` while agent runs | **interrupt/abort** | ☐ |
| C5 | `Ctrl+V` | pastes text into pi editor | ☐ |
| C6 | copy an image, `Ctrl+Alt+V` | image attaches (multimodal paste) | ☐ |
| C7 | `Alt+Backspace` | deletes word backward | ☐ |
| C8 | `Shift+Enter` or `Ctrl+J` | newline inside editor | ☐ |
| C9 | `Ctrl+D` on empty editor | exits pi | ☐ |
| C10 | `Ctrl+B` inside pi | herdr prefix fires (pi cursor-left shadowed — by design, use `←`) | ☐ |

## 2. Known deviations / open questions

1. ~~herdr `[keys]` table missing on ubugrill~~ **Resolved 2026-09-08:** standard
   set applied (`shift+alt+←/→` tabs, `shift+alt+↑/↓` pane cycling,
   `ctrl+alt+arrows` pane focus, `prefix+f` flist) after verifying the chords
   free at all three layers (KDE/KWin: no `ctrl+alt+arrows` shortcuts; ghostty:
   only `alt+backspace` + clipboard; herdr/pi: untouched). Reloaded via
   `herdr server reload-config`, no diagnostics. `prefix+p`/`prefix+n` tabs
   still work as defaults.
2. `Ctrl+V` shadows readline `quoted-insert` (`0x16`) in raw shells — accepted by design.
3. `Ctrl+Z` suspends pi (default `app.suspend`) — resume with `fg`.

## 3. Reload cheat sheet (if something fails)

| layer | how |
|-------|-----|
| ghostty | auto-reloads on save; force `Ctrl+Shift+,` |
| pi | `/reload` (or restart) |
| herdr | no config change → nothing to reload |

## 4. Pass criteria

- A1–A5, B1–B3, C1–C10 all tick; surprises only where marked "by design".
- C3 is the critical one: it proves `app.clear` (not `app.interrupt`) owns `Ctrl+C`.
