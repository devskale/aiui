# Pi 5 — Edges, Gotchas & Hard-Won Wins

> **⚠️ UPDATE 2026-07-09 — der Schluss „DDC/CI ist der einzige zuverlässige Pfad“
> ist ÜBERHOLT.** Die wlopm-Signal-aus-Lösung funktioniert jetzt (siehe
> `hdmi-signal-off-prd.md` → OUTCOME): wayvnc ≥0.9.0 (rpi-connect) blockiert wlopm
> nicht mehr, und `<core><autoEnableOutputs>no</autoEnableOutputs>` verhindert
> den AOC-HPD/NOOP-1-Session-Crash. DDC/ddcutil/sudo wurden entfernt. Die
> DDC-spezifischen Abschnitte weiter unten sind historisch zu lesen.

## 2026-07-19 — Dual background painter (swaybg vs pcmanfm --desktop)

**Incident:** user changed the wallpaper via the RPi OS "Control Centre"
(right-click desktop → Desktop Preferences). The Control Centre window froze
and would not close; the wallpaper turned solid navy/blue and all desktop
icons vanished. `pcmanfm --reconfigure` (the window) was stuck.

**Root cause — two layer-shell surfaces fighting over the background:**

labwc runs **both** autostart files — the system one (`/etc/xdg/labwc/autostart`,
from `rpd-wayland-core`) *and* the user one (`~/.config/labwc/autostart`). The
system one starts `lwrespawn pcmanfm-pi` (= `pcmanfm --desktop`), which paints the
wallpaper **and** manages desktop icons via **gtk-layer-shell** (bottom layer).
The user one (this repo) started `swaybg -m fill -c 1e1e2e`, which *also* paints
the background via **wlr-layer-shell** (bottom layer). So two clients owned the
same bottom layer.

On labwc 0.9.8 (the version with the known layer-shell bugs documented above
and in labwc#1527), when `pcmanfm --reconfigure` tears down + recreates its
layer surface to apply a new wallpaper, the compositor desyncs: pcmanfm's
surface stops painting, swaybg's navy (`#1e1e2e`) shows through (the "blue"),
icons vanish, and `pcmanfm --reconfigure` blocks forever on the stuck desktop
instance — which is exactly the window that won't close.

**Why pcmanfm must win:** the RPi OS wallpaper picker (`rpcc desktop` →
`pcmanfm --reconfigure` / `pcmanfm -w`) talks to the running `pcmanfm --desktop`,
not to swaybg. swaybg is a static painter with no IPC. So pcmanfm is the one
that has to own the background; swaybg is pure redundancy here.

**Fix:** removed `swaybg` from `machines/pi5/desktop/labwc/autostart`. pcmanfm
`--desktop` (from the system autostart) is now the sole background painter.

**Proof:** after the fix, `pcmanfm --reconfigure` (the exact command that hung)
returns in <1s with exit 0 and leaves no stuck process; `pcmanfm -w <file>`
applies a wallpaper cleanly. Before the fix it hung indefinitely.

**Lesson (reinforces the labwc#1527 family):** on labwc 0.9.8, never run two
layer-shell background painters. The system `rpd-labwc` session already starts
one (`pcmanfm --desktop`); a user `swaybg` is not additive, it's a conflict.
Generalised: when a system-level autostart already provides a layer-shell
surface (background, panel), check it before adding your own — labwc merges
autostarts, it doesn't override.

---

**Date:** 2026-07-07
**Validated:** 2026-07-07 — full end-to-end (off cycle + both reconcile directions)
**Scope:** Pi 5 (pi5-16g) + AOC U34E2M (HDMI-A-2) + Argon ONE V3 case, Debian 13 (trixie), labwc 0.9.8.
**Purpose:** Every non-obvious trap, dead end, and working result from a long
debugging session — so nobody (including future-you) has to relearn it. Skim the
tables; drill into a section when you hit that area.

---

## 2026-07-09 — The wlopm breakthrough (supersedes the DDC era below)

The headline conclusion below — *"DDC/CI is the only reliable HDMI-off path"* —
is now **wrong**. Signal-off via `wlopm` works, and DDC/ddcutil/sudo have been
removed. This section is the canonical record of how we got there and the traps
that remain. (Implementation: `~/.local/bin/hdmi-*`, `~/.config/{swayidle/config,
labwc/{rc.xml,autostart}}`; spec: `hdmi-signal-off-prd.md` → OUTCOME.)

### Win 1 — `wlopm` was blocked by `wayvnc` (rpi-connect), not by labwc

Symptom: `wlopm --off HDMI-A-2` → `ERROR: Setting power mode for output
'HDMI-A-2' failed.` Looks like a labwc bug. It is not.

Root cause (labwc#2279 / #1869; fixed by wayvnc commit `380ea7bf` "Manage power
only during capturing"): the `zwlr_output_power_manager_v1` protocol grants
**exclusive** access to whichever client holds an output-power object. An
*unpatched* wayvnc holds that lock for its whole lifetime, so no other client
(wlopm, swayidle) can manage power while wayvnc runs. rpi-connect runs wayvnc.

Fix: wayvnc ≥ 0.9.0 releases the lock except while a viewer is actively
capturing. **Already installed** here as `wayvnc 0.9.1-1+rpt5` — no build needed.
So `wlopm` works alongside rpi-connect whenever **no viewer is connected**.

Proof: stop rpi-connect → `wlopm --off` succeeds (rc=0, dpms→Off); restart
rpi-connect with no viewer → still succeeds; connect a viewer → blocked again
(which is *correct* — you don't want the screen blanking while someone watches).

### Win 2 — `autoEnableOutputs=no` is what stops the session crash

Symptom: any HDMI state change (DDC or wlopm) killed all windows — labwc fell
back to a headless `NOOP-1` output and never recovered (the "killed again all
terminals" bug).

Root cause: the AOC U34E2M wobbles its HPD pin when the signal changes. With
`<core><autoEnableOutputs>` at its default `yes`, labwc auto-enables the
"reconnected" output and reconfigures → `NOOP-1` → session dies. This is
labwc-config(5)'s documented reason for the option existing at all.

Fix: `<core><autoEnableOutputs>no</autoEnableOutputs>` in `rc.xml` + run kanshi
(it becomes the sole output manager). Verified: both DDC and wlopm off/on now
leave labwc alive. **Keep this set.**

### Win 3 — `wlopm` exits 0 even when it fails: verify the real state

`wlopm --off` prints `ERROR: Setting power mode … failed.` yet returns exit code
**0**. `set -e` won't catch it, so a naive `hdmi-release` will set its
"released" flag and the statusbar will lie "released" while the screen is still
on (e.g. when a viewer blocked it).

Fix: after `wlopm`, read `/sys/class/drm/card1-HDMI-A-2/dpms` and treat the
release as real only if it actually flipped to `Off`. Same for `--on`.

### Win 4 — waybar shows raw JSON unless `return-type: json`

Symptom: the HDMI module rendered the whole `{"text":…}` blob in the bar.

Root cause: waybar 0.12 treats a custom module's stdout as **plain text** by
default (no JSON auto-detection). The original author even left a comment
assuming plain-text treatment. Fix: add `"return-type": "json"` to the module.
Also emit ASCII-safe JSON (`\uf108`, not raw UTF-8 bytes).

### Win 5 — two idle clocks diverge during remote use

`swayidle` (Wayland-seat idle) and `hdmi-idle` (raw `/dev/input` poll) are two
separate clocks. Remote activity — the pi web agent, SSH, or a *watching*
rpi-connect viewer that isn't moving the mouse — resets **neither**. So:
- swayidle can fire its 900 s timeout while you're actively working remotely.
- That's fine: with a viewer connected, `wlopm --off` is blocked (Win 1) and
  `hdmi-release` refuses (Win 3), so the screen stays on and the bar honestly
  shows `idle — screen still on (release blocked while viewing)`.

### Win 6 (carryover) — labwc idle-resume doesn't fire while DPMS-off

labwc's `ext_idle_notifier_v1` does not emit resume when the output is
DPMS-off, so swayidle's `resume` action can't be trusted to wake the display.
That's why reclaim is done by a separate input watcher (`hdmi-wake`, real
kbd/mouse) and not by `swayidle … resume`.

### Architecture now

```
idle (swayidle 900s) ─► hdmi-release ─► wlopm --off HDMI-A-2   (Pi signal off →
                                                        shared monitor switches / sleeps)
real kbd/mouse ─► hdmi-wake ─► hdmi-reclaim ─► wlopm --on      (signal back)
                                          └► if still off: wlr-randr --on (NOOP-1 recovery)
rc.xml: <autoEnableOutputs>no</autoEnableOutputs>  +  kanshi (sole output manager)
```

### Win 7 (2026-07-18) — reclaim must self-recover the NOOP-1 desync, not wedge

**Incident:** after an idle release, the screen never came back on mouse/keyboard
wiggle. Live state: labwc on the headless `NOOP-1`, `HDMI-A-2 Enabled: no`,
`dpms=Off`, `kanshi` dead, `/tmp/hdmi-released` stuck since 3 days prior.

**Root cause — two defects in `hdmi-reclaim`, both pre-existing:**

1. **No recovery path.** Reclaim only ran `wlopm --on`. Once the AOC HPD wobble
   had desynced labwc to `NOOP-1`, `wlopm --on HDMI-A-2` was a silent no-op
   (wlopm only knows the outputs the compositor currently drives, and exits 0
   regardless). So *no* amount of wiggling could restore the signal.
2. **Silent wedge.** Reclaim did `rm -f "$RELEASED"` *before* checking dpms, so a
   single failed wake cleared the flag → `hdmi-wake` stopped retrying → the box
   sat "off with no flag" until a manual intervention.

**Fix (`machines/pi5/hdmi-wake/hdmi-reclaim`, +26/−5, one file):**

- After `wlopm --on`, read DRM `dpms` as ground truth; if still `Off`, force the
  output back on with `wlr-randr --output HDMI-A-2 --on --mode …`. This is the
  one command that unsticks the desync on this monitor (verified: labwc drops
  `NOOP-1` and re-adopts `HDMI-A-2`, `dpms` → `On`). Mode is overridable via
  `HDMI_MODE` (default `3440x1440@59.973`).
- Clear `/tmp/hdmi-released` **only** on confirmed `dpms=On`; on failure leave it
  so `hdmi-wake` retries on the next input event (no silent wedge).
- `kanshi` restart is retained as a final re-assertion.

**Why `wlr-randr --on` works now but the DDC-era note said it didn't:** that note
predates `<autoEnableOutputs>no</autoEnableOutputs>`. With it set, re-enabling
the output no longer crashes the session — `wlr-randr --on` cleanly recovers.

**Tested live 2026-07-18 (3 cycles, screen observed):**

| test | setup | result |
|---|---|---|
| happy path | real release → real reclaim | `On→Off→On`, flag set→cleared, rc 0 ✓ |
| recovery branch | `wlopm` shimmed to no-op | fell through to `wlr-randr --on`, restored, rc 0 ✓ |
| no-silent-wedge | all recovery shimmed to fail | rc 1, **flag preserved** ✓ |

**Lesson (reinforces Win 3 / the DDC-era flag-drift edge):** a state cached in a
flag file must (a) be validated against ground truth before trusted and (b) only
be *cleared* on confirmed success. And a wake path that depends on the
compositor being healthy needs an explicit recovery for the one failure mode
(`NOOP-1` desync) that takes the compositor out of the loop.

### Win 8 (2026-07-19) — rpi-connect "virtual screen while off" CRASHED labwc (REVERTED)

**Attempt:** let rpi-connect screen-sharing keep working while the monitor is
idle-released, by capturing the headless `NOOP-1` output. Added
`LABWC_FALLBACK_OUTPUT=NOOP-1` to `labwc/environment` + `enable_noop()` /
`wayvnc_switch()` to `hdmi_state.release()`/`reclaim()`. Tests passed (unit + a
fresh-session bisect, 6/6 survived). Screen sharing even worked live.

**Regression (the incident):** at the next 15-min idle timeout, `release()` ran
and **labwc died** — `rpi-connect-wayvnc: ERROR: Compositor has gone away` →
lightdm greeter (login screen) instead of HDMI-off. Re-login gave a black
screen. Same class as the chronic NOOP-1 desync.

**Root cause (forensics + simulated tests):** the steps are *individually* safe
on a fresh session, but the fix created a **poisoned state** that survives across
the idle cycle:

1. `wayvnc_switch("NOOP-1")` leaves wayvnc **bound to NOOP-1**.
2. The next `release()`'s first step, `prune_noop()`, runs
   `wlr-randr --output NOOP-1 --off` — **tearing down the very output wayvnc is
   capturing** → labwc crash (the wayvnc#359 crash class: capturing a headless
   output that gets removed).
3. `LABWC_FALLBACK_OUTPUT=NOOP-1` compounded it: it makes labwc create **and
   enable** a `NOOP-1` at *every* session start (even with HDMI-A-2 present),
   which shadows HDMI-A-2 in `wlopm` ("Output does not exist") — the exact
desync `prune_noop()` exists to clean up.

The crash was **context-dependent** (needed wayvnc left on NOOP-1), which is why
the fresh-session bisect (`labwc_release_bisect.py`) couldn't reproduce it; the
manual repro (`labwc_wayvnc_prune_repro.py`) confirmed the teardown-while-
capturing mechanism. labwc 0.9.8's output management is too fragile for the
NOOP-1 dance (add/enable/switch/teardown) around wayvnc.

**Fix = revert to the proven-safe wlopm-only release/reclaim:** removed
`enable_noop()`, `wayvnc_switch()`, and `LABWC_FALLBACK_OUTPUT=NOOP-1`.
Stress-tested 5× real `hdmi off`/`hdmi on` cycles on one session: labwc
survived, dpms toggled Off→On each time. The idle release once again cleanly
turns HDMI off **without crashing**.

**Consequence:** rpi-connect screen sharing works **only while the monitor is
ON** (wayvnc captures HDMI-A-2). When the monitor is idle-released (off),
screen sharing won't connect (same as before this attempt) — but **remote shell
always works**, and the user can wake the monitor (wiggle / `hdmi on`) then
screen-share. The "virtual screen while off" is **deferred** until a labwc with
robust output management (the labwc#3352/#3455 desync is the blocker). Do NOT
re-add the NOOP-1 manipulation without solving the teardown-while-capturing
crash.

The sections below this line are the **DDC-era** record (historical).

---

## TL;DR — the working setup (the hard wins)

| Subsystem | What works | How |
|---|---|---|
| **Argon fan** | Daemon controls fan by temp | `dtparam=i2c_arm=on`; removed `dtoverlay=fan`; curve `60→30 65→55 70→100` (`/etc/argononed.conf`) |
| **HDMI auto-off** | Monitor powers off at 15 min idle, wakes on input | DDC/CI (VCP D6) via `hdmi-wake.service`; `swayidle timeout 900` |
| **waybar countdown** | `🖥 mm:ss` to off, yellow <2 min, red OFF | `hdmi-idle` tracker + `hdmi-idle-status` module |
| **Self-healing state** | Daemon re-syncs off-flag to real DDC every 30 s | `check_real_monitor_state()` in the `hdmi-wake` loop |

**The single most important fact:** on this hardware, **DDC/CI is the only
reliable HDMI-off path.** Everything else (wlopm, vcgencmd) is broken — see below.

---

## Edge: `i2c_arm` must be ON (one flag, two subsystems)

`dtparam=i2c_arm=on` in `/boot/firmware/config.txt` is the master switch for
**both** the Argon fan **and** DDC/CI monitor control. Without it:

- The **Argon daemon** (`argononed → argonregister`) does `smbus.SMBus(1)` (fallback `0`).
  Pi 5 only exposes `/dev/i2c-1` when `i2c_arm=on`; without it the bus object is
  `None` and **every fan command silently no-ops** (there's an `if busobj is None: return`
  guard). The service runs for weeks "healthy" while the fan is never controlled.
  Symptom: `argonstatus.py` prints `Unable to detect i2c`.
- **`ddcutil`** can't reach the monitor either.

It was found disabled (`i2c_arm=off`) plus a leftover `dtoverlay=fan` (official
cooler driver — wrong for an Argon case). Fix: flip to `on`, remove the overlay,
reboot. One flag fixed cooling and HDMI at once. Backup: `config.txt.bak-YYYYMMDD`.

---

## Edge: `graphical-session.target` is never activated by labwc

`hdmi-wake.service` / `hdmi-idle.service` are `WantedBy=graphical-session.target`,
but **labwc does not activate that target**, so systemd never starts them after
login. They sit "enabled" but dead. This is the silent killer — everything looks
configured, nothing runs.

**Fix:** start them explicitly from `~/.config/labwc/autostart`:
```bash
systemctl --user start hdmi-wake.service 2>/dev/null &
systemctl --user start hdmi-idle.service 2>/dev/null &
```

---

## Edge: `swayidle` fails SILENTLY without `WAYLAND_DISPLAY`

Without `WAYLAND_DISPLAY`, swayidle can't reach labwc, falls back to `login1` idle
hints on the wrong (tty/ssh) session, registers the timeout with no error, and the
timeout **never fires**. The `-d` debug log looks identical connected or not.

**Fix:** always launch with `WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000`
explicitly set in the autostart line (don't rely on inheritance).

---

## The big dead end: `wlopm` ("HDMI output off") is NOT viable here

The user wanted to cut the **HDMI output signal** (not power the monitor). The
natural tool is `wlopm`. Investigated on branch `feature/hdmi-output-off` and
proven broken on this exact hardware. Full detail in `feature-hdmi-output-off.md`.

| Step | Result |
|---|---|
| `vcgencmd display_power 0` | ❌ **Dead on Pi 5 KMS** (only worked on the old FKMS firmware driver). Not an option. |
| `wlopm --off HDMI-A-2` (with labwc's `<autoEnableOutputs>no</autoEnableOutputs>` + kanshi fix) | ⚠️ **OFF is clean** (output stays `Enabled: yes`, just DPMS-off) |
| `wlopm --on` (wake) | ❌ **Desyncs unrecoverably** |

**Why it breaks:** the AOC U34E2M **wobbles its HPD pin when the signal returns**.
On wake, the monitor briefly looks like it disconnects/reconnects; labwc drops
HDMI-A-2 to a headless `NOOP-1` output. Once in that state, **neither kanshi nor
`wlr-randr --on` can recover it** — only `systemctl restart lightdm` (a full
session restart). The `autoEnableOutputs=no` fix covers the off transition but
not the on/wake transition for this monitor.

Matches upstream: labwc #2279, #2576, #3352 (still open on the latest RPI image,
Jan 2026). Conclusion: **DDC/CI is the only reliable path.**

---

## Edge: DDC/CI vs labwc — why DDC wins

DDC/CI (`ddcutil setvcp D6`) talks to the monitor over I²C and **completely
bypasses labwc/wlopm**. The DRM output (`card1-HDMI-A-2`) stays
`enabled: enabled, dpms: On` at all times — only the monitor's own panel powers
down. That's why it doesn't trigger the wlopm/wake desync. Trade-off: it's the
*monitor* powering down, not the Pi's output signal. Functionally identical from
the seat (screen dark, wakes on input).

Prereq: `dtparam=i2c_arm=on` + `i2c-dev` module + passwordless sudo for ddcutil
(`/etc/sudoers.d/ddcutil`: `<user> ALL=(root) NOPASSWD: /usr/bin/ddcutil`).
VCP D6 values: `x01` = on, `x02/x03/x04/x05` = off variants.

---

## Edge: flag-file state drifts (the silent `OFF` bug)

`hdmi-wake` shared off-state via `/tmp/hdmi-monitor-off`. If the monitor was
turned **on by anything other than the daemon's own wake path** (the monitor's
own wake-on-input, or a click that didn't meet the 3-events/2s debounce), the
flag stayed set → waybar showed `OFF` while the monitor was actually on.

**Fix:** self-healing — reconcile the flag with **real DDC state** (query VCP D6)
every 30 s via the existing `check_real_monitor_state()`. Generic lesson: **any
state cached in a flag file must be periodically validated against ground truth.**

---

## Edge: the agent's shell connects to a HEADLESS compositor, not labwc

This one wasted an hour. The pi-coding-agent TUI runs under a headless Wayland
compositor that also advertises `wayland-0`, exposing a `NOOP-1` output. So
`wlopm`/`wlr-randr` run from the agent shell talk to the **wrong compositor** and
report `NOOP-1`, not the real `HDMI-A-2`. (The real labwc also owns `wayland-0` —
the agent's connection lands on the headless instance.) Always confirm you're
talking to the compositor that actually owns `/dev/dri/card1` (DRM master).

**How to know what's real:**
```bash
# which compositor is DRM master (= drives the physical HDMI)?
for p in $(pgrep labwc); do sudo ls -l /proc/$p/fd | grep -q card1 && echo "labwc $p = DRM master"; done
# the kernel connector never lies:
cat /sys/class/drm/card1-HDMI-A-2/status   # connected
cat /sys/class/drm/card1-HDMI-A-2/enabled  # enabled/disabled
```

---

## Edge: waybar custom-module icons must be real UTF-8 bytes

Emitting `"\uf108"` from a Python status script produced the **literal text**
`\uf108` in the bar (waybar doesn't always JSON-parse custom-module output).

**Fix:** build the glyph with `chr(0xF108)` and dump with
`json.dumps(..., ensure_ascii=False)` so it's emitted as real UTF-8 bytes — same
way the other modules embed glyphs. Also: the installed icon font family is
**`FontAwesome`** (not "Font Awesome 6 Free"); the CSS `font-family` must list
the actual family name or icons render as tofu.

---

## Edge: experimenting on a display you can't see is dangerous

You can't see the result over SSH, and a bad display command can leave the screen
black with no in-session recovery. Two safety patterns that saved us:

1. **Auto-recovery watchdog** (`machines/pi5/hdmi-wake/wlopm-tests/hdmi-watchdog`
   on the feature branch): a loop that watches
   `/sys/class/drm/card1-HDMI-A-2/enabled`; if it stays `disabled` (the desync
   signature — note: a *healthy* DPMS-off keeps `enabled`) for 60 s, it soft-recovers
   (restart kanshi), then hard-recovers (`systemctl restart lightdm`). Run via
   `systemd-run --user --unit=hdmi-watchdog ...` before any risky test.
2. **Controlled cycle test** (`wlopm-tests/hdmi-wlopm-test2`): one off→on with a
   forced `--on` after 8 s and per-second state logging — never relies on
   wake-on-input, so it self-recovers even if wake is broken.

---

## Recovery cheat sheet (when the screen is black)

```bash
# soft: re-enable the output in labwc
wlr-randr --output HDMI-A-2 --on          # often fails once desynced
pkill kanshi; kanshi &                     # re-assert via output manager
# nuclear (always works): restart the whole session
sudo systemctl restart lightdm
```
If over SSH and unsure: `sudo systemctl restart lightdm` is the safe bet.

---

## Cooling fan curve (reference)

`/etc/argononed.conf`: `60=30  65=55  70=100` (°C → %). "Balanced" profile —
silent at idle (<60 °C), full at 70 °C (well below the 80 °C throttle). Daemon:
`argononed.service` (system). Change by editing the file; no restart needed (it
re-reads). Backup: `argononed.conf.bak-YYYYMMDD`.

---

## Lessons, generalised

1. **One flag can gate two subsystems** — `i2c_arm` controls both fan and DDC.
   When "nothing works," check the shared low-level switch first.
2. **"Enabled but dead" is the most common systemd-user failure** under labwc —
   `graphical-session.target` isn't activated, so `WantedBy` silently no-ops.
   Start user services explicitly from autostart.
3. **Cached state lies.** Reconcile flags/files against ground truth (DDC, DRM
   sysfs) on a timer. Drift is inevitable; self-healing is the cure.
4. **Don't trust the agent's Wayland.** Verify you're talking to the DRM master.
5. **The obvious solution was already documented as broken** — the old
   `hdmi-wake.md` warned `wlopm` corrupts labwc. Read the existing warnings before
   re-testing. (I didn't, and black-screened the user.)
6. **Display work needs a watchdog.** Never test a display-power command without
   an auto-recovery safety net armed.

---

## Validation (2026-07-07)

Thorough end-to-end run after all fixes landed:

| Test | Result |
|---|---|
| Static: swayidle=tracker=900s; no wlopm residue; i2c_arm=on; all 6 components up | ✅ |
| Repo checksums == deployed for every script/config | ✅ |
| OFF cycle (90s): countdown `1:28→0:00`, DDC `x01→x04` at timeout | ✅ |
| Reconcile → OFF (stale clear flag while off): re-read `x04`, restored flag in ≤35s | ✅ |
| Reconcile → ON (stale set flag while on): re-read `x01`, cleared flag in ≤35s | ✅ |
| Input-debounce wake (3 ev/2s): validated via real input earlier (D6 `x04→x01`) | ✅ |

Final commit on `main`: HDMI + fan setup stable; state bar always agrees with the
monitor thanks to the corrected 30s DDC reconcile in both directions.
