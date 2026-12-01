# Fix Ctrl+C (SIGINT) in foot + herdr + pi

> Stack on `pi5` (Raspberry Pi 5): **foot** (terminal) → **herdr** (agent multiplexer) → **pi** (coding agent, v0.80.3). Ctrl+C was silently swallowed and never reached pi.

## Symptom
Pressing `Ctrl+C` did nothing inside pi and herdr panes. No abort, no interrupt, no SIGINT. Copy/paste seemed to "work" with plain `Ctrl+C` / `Ctrl+V`.

## Root cause
`~/.config/foot/foot.ini` bound the **terminal-level** clipboard actions to bare modifiers:

```ini
[key-bindings]
clipboard-paste=Control+v
clipboard-copy=Control+c      # ← the killer line
```

foot evaluates `[key-bindings]` **before** it sends bytes to the PTY. By assigning `Control+c` to `clipboard-copy`, foot consumed every Ctrl+C keystroke itself — the `\x03` byte was never written to the slave side of the PTY, so herdr, the shell, and pi never received SIGINT. Same trap for `Control+v` (intercepts paste before any TUI can see it).

Verification on the box:
- `stty -a` → `intr = ^C;`  (tty layer is fine — SIGINT is correctly mapped to `\x03`)
- `/usr/bin/foot` strings → only `clipboard-copy` exists, **no** `clipboard-copy-or-cancel` variant. foot issue [dnkl/foot#1333](https://codeberg.org/dnkl/foot/issues/1333) (2023) proposed a copy-or-interrupt action à la kitty's `copy_and_clear_or_interrupt`, but it was **never merged**. So there is no "copy if selection, else interrupt" option in foot — the key is either a clipboard binding *or* passes through.

## Fix
Revert to foot's safe defaults (`Control+Shift+c` / `Control+Shift+v`) so `Ctrl+C` falls through to the PTY as `\x03` → SIGINT.

`~/.config/foot/foot.ini`:
```ini
font=monospace:size=11

[key-bindings]
# Defaults: Control+Shift+c / Control+Shift+v for clipboard.
# Do NOT bind Control+c here — foot would swallow Ctrl+C (SIGINT)
# before it reaches herdr / pi / the shell, making abort/interrupt impossible.
clipboard-copy=Control+Shift+c
clipboard-paste=Control+Shift+v
```

foot watches `foot.ini` with inotify and live-reloads — no restart needed, the next keystroke already uses the new binding. (If something looks stuck: `pkill -HUP foot` or reopen the window.)

### Verify
1. In a foot window running pi: press `Ctrl+C` → pi aborts the current run.
2. `cat -v`, press `Ctrl+C` → prints `^C`.
3. Select text → `Ctrl+Shift+C` copies; `Ctrl+Shift+V` pastes.

## Why this stack is safe now
| Layer | Role | Ctrl+C behavior |
|-------|------|-----------------|
| **foot** 1.21 | Wayland terminal | Passes `\x03` through to PTY (no longer bound). Clipboard on `Ctrl+Shift+C`. |
| **herdr** | Agent multiplexer, prefix `ctrl+b`, mouse-first | Does **not** bind bare `Ctrl+C`. SIGINT is delivered to the focused pane's process group. |
| **pi** | Coding agent (TUI) | Reads `\x03` as interrupt/abort of the running task. |

herdr is explicitly designed so direct shortcuts don't steal input from shells, editors, tmux, or terminal apps (`https://herdr.dev/docs/configuration/`). Its only `ctrl+v` binding is `remote_image_paste`, active *only* under `herdr --remote`.

## Rule of thumb for foot keybindings
Never bind these bare keys in foot `[key-bindings]` — they are core TTY control characters:
- `Control+c` → `intr` (SIGINT)
- `Control+d` → `eof`
- `Control+z` → `susp` (SIGTSTP)
- `Control+\` → `quit` (SIGQUIT)
- `Control+s` / `Control+q` → `stop` / `start` (XON/XOFF)
- `Control+v` → used by many TUIs / literal-next (`lnext`)

Use `Control+Shift+<key>` (foot's default modifier for clipboard) or `Alt`/`Super` chords instead.

## Related
- `shell/kitty-tmux-pi-shift-enter.md` — the analogous "modified key not reaching pi" fix for the kitty + tmux stack (CSI-u / extended-keys).
- foot keyboard bindings: `man foot.ini` → `[key-bindings]`.
- herdr keyboard model: `https://herdr.dev/docs/keyboard/` and `https://herdr.dev/docs/configuration/`.

---

## Appendix — research notes (the "deep dive")

### pi5 (this machine)
- `/proc/device-tree/model`: **Raspberry Pi 5 Model B Rev 1.1**, 16 GiB RAM (`free -h` → 15Gi total).
- SoC: Broadcom **BCM2712**, quad-core Arm **Cortex-A76 @ 2.4 GHz**. The 16 GB variant ships on the newer **D0 stepping** of BCM2712 (hackster.io coverage, 2025).
- OS: Debian GNU/Linux 13 (trixie), kernel `6.18.29+rpt-rpi-2712`, arm64.
- Web URL: `rokkasa.com` (from `shell/skalerc` machine map → `pi5-16g`).
- This is the host box; foot + herdr + pi all run locally on it (Wayland).

### herdr — `https://herdr.dev`
- **herdr** (`ogulcancelik/herdr`, Rust) — "terminal workspace manager for AI coding agents", an agent multiplexer that lives inside your existing terminal (ghostty, alacritty, kitty, wezterm, foot, even inside tmux).
- tmux-style **prefix model**, default prefix `ctrl+b`; panes persist across detach/reattach; mouse-first (click panes, drag borders, right-click split/switch).
- Built around agents: runs multiple coding agents in tiled panes/workspaces, shows who's blocked/working/done, native agent resume + live handoff, session restore with pane-history replay.
- Programmatic control via **local socket API** and CLI (`herdr workspace ...`, `herdr pane ...`, `herdr tab ...`, `herdr agent ...`, `herdr wait ...`).
- Config: `~/.config/herdr/config.toml` (works with no file). `herdr --default-config` prints defaults. `[keys]` table; `herdr config reset-keys` restores built-in v2 defaults.
- Plugins (local executables with manifest actions + event hooks) and a plugin marketplace.
- Install via `herdr.dev/install`; update with `herdr update`; channels `stable` / `preview`.
- This box: binary at `/home/pi/.local/bin/herdr`, config `~/.config/herdr/config.toml` (`onboarding = false`), server socket `~/.config/herdr/herdr.sock`.

### pi — `https://pi.dev` (npm `@earendil-works/pi-coding-agent`)
- **pi** by **Earendil Works** — open-source, self-extensible interactive coding agent and agent-toolkit, runs in the terminal (CLI + TUI). Installed version on this box: **0.80.3** (`pi --version`).
- Monorepo packages: `@earendil-works/pi-coding-agent` (interactive CLI), `pi-agent-core` (runtime + tool-calling + state), `pi-ai` (unified multi-provider LLM API — OpenAI/Anthropic/Google, 15+ providers), `pi-tui` (terminal UI with differential rendering + synchronized output), `pi-web-ui`.
- **Skills** system (TypeScript) for extensibility; session branching; interactive + non-interactive modes.
- TUI supports the Kitty keyboard protocol — which is why terminal-side key handling matters (see the kitty+tmux Shift+Enter fix).
- Docs: `https://pi.dev/docs/latest/tui`; source `https://github.com/earendil-works/pi`.
```
