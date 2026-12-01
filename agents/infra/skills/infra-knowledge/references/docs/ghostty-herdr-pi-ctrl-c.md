# Ctrl+C (copy-or-SIGINT) + Ctrl+V (paste) — ghostty → herdr → pi (ubugrill)

> Stack on **ubugrill** (Ubuntu 24.04): **ghostty 1.3.1** (terminal) → **herdr**
> (agent multiplexer) → **pi** (coding agent). This is the ghostty analogue of
> `docs/foot-herdr-pi-ctrl-c.md` (the pi5 / foot stack).

## Desired behaviour (unified across all dimensions)

| key | with selection | without selection |
|-----|----------------|-------------------|
| `Ctrl+C` | **copy** to clipboard | **`0x03` reaches the app** → SIGINT (shell) / **clear editor** (pi; 2× < 0.5 s = **exit**) |
| `Ctrl+V` | **paste** text | **paste** text |

(pi interrupt/abort = `Esc`.)

Must hold in: ghostty alone · ghostty+herdr · ghostty+pi · ghostty+herdr+pi.

## Symptom (before fix)

`Ctrl+C` did nothing — no copy, no SIGINT, no abort. Root cause: `~/.config/ghostty/config`
had a **hard** binding:

```
keybind = ctrl+c=copy_to_clipboard        # ← no :performable flag
```

Without `:performable`, `copy_to_clipboard` **always consumes** the key — even when
there is nothing to copy — so the byte `0x03` is never written to the PTY. herdr,
the shell, and pi never receive SIGINT. (Same class of bug as the foot
`clipboard-copy=Control+c` line documented for pi5.)

## Fix

ghostty's `:performable` keybind flag (available since 1.1.0; see [ghostty keybind docs](https://ghostty.org/docs/config/keybind)) makes a clipboard
binding **only consume the input when the action can actually run**. From
`ghostty +show-config --default --docs`:

> `performable:` — Only consume the input if the action is able to be performed.
> For example, the `copy_to_clipboard` action will only consume the input if there
> is a selection to copy. If there is no selection, Ghostty behaves as if the
> keybind was not set.

That is exactly "copy-if-selected, else pass `0x03` through to the PTY".

### Layer-by-layer

| layer | file | change |
|-------|------|--------|
| **ghostty** | `~/.config/ghostty/config` | `performable:ctrl+c=copy_to_clipboard:mixed` + `ctrl+v=paste_from_clipboard` |
| **herdr** | `~/.config/herdr/config.toml` | **none** — herdr binds neither `ctrl+c` nor `ctrl+v` (the only `ctrl+v` is `remote_image_paste`, active solely under `herdr --remote`). It forwards `0x03` and bracketed paste transparently. |
| **pi** | `~/.pi/agent/keybindings.json` | **defaults kept** ([pi keybindings docs](https://pi.dev/docs/latest/keybindings); `app.clear`=`ctrl+c`, `app.interrupt`=`escape`); only `app.clipboard.pasteImage` → `ctrl+alt+v` (ghostty owns `ctrl+v` for text paste). ⚠️ do **not** put `ctrl+c` on `app.interrupt` — see update below. |

### Per-dimension result

```
ghostty  ──(0x03 / bracketed paste)──►  shell:   SIGINT  / paste text
ghostty+herdr  ─────────────────────►  pane:    SIGINT  / paste text
ghostty+pi     ─────────────────────►  pi:      copy-or-clear · 2× = exit  / paste text
ghostty+herdr+pi  ──────────────────►  pi:      copy-or-clear · 2× = exit  / paste text
```

In pi, `Ctrl+C` = `tui.input.copy` (copies when the editor has a selection) and
`app.clear` (clear editor; two presses < 500 ms → `shutdown()`). Image paste is
preserved on `Ctrl+Alt+V` for multimodal models. Earlier revisions of this doc
bound `ctrl+c` to `app.interrupt` instead — that was a **regression**, see the
update section below.

## Trade-offs

- **Bash `quoted-insert` (lnext, `0x16`) is lost in raw shells.** A hard
  `ctrl+v=paste_from_clipboard` binding means Ghostty always owns Ctrl+V, so the
  `0x16` byte (readline's "insert the next char literally", e.g. `Ctrl+V Ctrl+M`
  to type a raw newline) no longer reaches the shell. Accepted by design — text
  paste is far more common. If ever needed, `Ctrl+Shift+6` / `Ctrl+^` still give a
  literal escape, or unbind `ctrl+v` here.
- **pi image-paste moved to `Ctrl+Alt+V`.** Because Ghostty now consumes Ctrl+V to
  paste text (bracketed paste), pi's default `app.clipboard.pasteImage` (which
  fires on the raw `0x16` byte) would be shadowed and dead. It is rebound to
  `Ctrl+Alt+V` (a chord Ghostty does not bind) so multimodal image input still
  works.
- **`Ctrl+Shift+C` / `Ctrl+Shift+V` still work** (ghostty defaults) as an
  explicit copy/paste that ignores selection state — handy as a fallback.

## Files changed (ubugrill)

`~/.config/ghostty/config` (full file):
```ini
# performable: only consume Ctrl+C when there IS a selection; else 0x03
# falls through to the PTY as SIGINT (shell/herdr) or reaches pi.
keybind = performable:ctrl+c=copy_to_clipboard:mixed
keybind = ctrl+v=paste_from_clipboard
# pi terminal-setup (https://pi.dev/docs/latest/terminal-setup): real "delete word backward" (ESC DEL) for pi
keybind = alt+backspace=text:\x1b\x7f
```

`~/.pi/agent/keybindings.json`:
```json
{
  "app.clipboard.pasteImage": "ctrl+alt+v"
}
```
(= pi defaults for everything else; only image paste is moved off ghostty's Ctrl+V.)

Backups: `config.bak.<ts>`, `keybindings.json.bak.<ts>` next to each file.

## Update 2026-08-19 — regression: double Ctrl+C no longer exited pi

**Symptom:** with this doc's original pi layer (`app.interrupt` including `ctrl+c`,
`app.clear`→`ctrl+q`), double Ctrl+C did **not** exit pi.

**Root cause** (verified in pi source, `custom-editor.ts` + `interactive-mode.ts`):

1. `custom-editor.handleInput()` matches **`app.interrupt` before** all other app
   actions and `return`s — so with `ctrl+c` on interrupt, `app.clear`/`handleCtrlC()`
   is unreachable via Ctrl+C (it sat exiled on `ctrl+q`).
2. While idle with an empty editor, the interrupt handler only arms pi's
   **double-escape** timer (`doubleEscapeAction` defaults to `"tree"`) — so double
   Ctrl+C actually opened the **session tree picker**.
3. pi's exit-on-double-press lives exclusively in `handleCtrlC()` behind
   `app.clear` (two hits < 500 ms → `shutdown()`).

**Fix:** `keybindings.json` → pi defaults (only `app.clipboard.pasteImage`:
`ctrl+alt+v` kept). Apply with `/reload`. Ghostty/herdr were exonerated: herdr
0.8.0 proven (via `herdr pane send-keys` into a raw byte echo) to forward `0x03`
untouched; ghostty's `performable:` verified in source (`Binding.zig`, `Surface.zig`)
— "if the action can't be performed the binding acts as if it doesn't exist".
Also added ghostty `alt+backspace=text:\x1b\x7f` per the [pi terminal-setup docs](https://pi.dev/docs/latest/terminal-setup).

**Rule:** Ctrl+C = copy-or-clear + double-press exit · Esc = interrupt. Cross-platform
notes: `windows-herdr-pi-ctrl-c.md`.

## Validation

```
ghostty +validate-config                                 # real config → exit 0
printf 'keybind = performable:ctrl+c=copy_to_clipboard:mixed\n' > /tmp/t.conf
ghostty --config-file=/tmp/t.conf +validate-config       # → exit 0 (valid prefix)
printf 'keybind = bogusprefix:ctrl+c=copy_to_clipboard\n' > /tmp/b.conf
ghostty --config-file=/tmp/b.conf +validate-config       # → "InvalidFormat" (prefix IS checked)
```

`+show-config` intentionally **strips** the `performable:` prefix in its normalized
output (it does the same for the built-in default), so absence there is not proof
either way — use `+validate-config` + the bogus-prefix negative control above.

Human checklist (the keys a script can't press): [`ghostty-herdr-pi-keyboard-testplan.md`](./ghostty-herdr-pi-keyboard-testplan.md).

## Reload

- **ghostty** auto-reloads its config via inotify on save; force with `Ctrl+Shift+,` (`reload_config`) if a window looks stale.
- **pi** — run `/reload` (or restart) after editing `keybindings.json`.
- **herdr** — no change, no reload.

## Rule of thumb (terminal clipboard keys)

Never bind a bare TTY control char as a *hard* (non-performable) clipboard action —
it swallows the byte before the PTY ever sees it: `Ctrl+C` (`intr`), `Ctrl+D`
(`eof`), `Ctrl+Z` (`susp`), `Ctrl+\` (`quit`). Either leave them unbound, or make
the binding `:performable` (ghostty) / `Control+Shift+…` (foot) so it falls through.
