# HDMI Display Wake on Input — Pi 5

**Date:** 2026-05-31 (updated 2026-07-07)
**Status:** ⚠️ SUPERSEDED 2026-07-09 — ersetzt durch die wlopm Signal-aus-Lösung (siehe `hdmi-signal-off-prd.md` → OUTCOME). DDC/ddcutil/sudo entfernt. Dieses Dokument beschreibt den *alten* (DDC) Ansatz und ist historisch.
**Hardware:** Pi 5, AOC U34E2M (3440x1440) on HDMI-A-2, Logitech MX Keys S (BLE), YICHIP 2.4GHz USB dongle (mouse + keyboard)

> **Note on "HDMI output off" (wlopm):** investigated on branch
> `feature/hdmi-output-off` and proven **not viable** on this AOC monitor —
> `wlopm --off` is clean, but on wake the monitor's HPD wobble desyncs labwc
> to a headless `NOOP-1` that only a session restart recovers. DDC/CI (below)
> is the only reliable path. See `feature-hdmi-output-off.md` on that branch.

## Behavior (current)

For the web dashboard / API / how to add buttons, see [`raspi-web.md`](raspi-web.md).

| Trigger | Action |
|---|---|
| 15 min idle (`swayidle`) | signal **off** |
| web **signaloff** button (`rokkasa.com/raspi/`) | signal **off** |
| wiggle mouse / press keyboard | signal **on** (only if currently off) |
| web **signalon** button (`rokkasa.com/raspi/`) | signal **on** |
| monitor powered on / hotplug | **nothing** (DDC/CI is polled, never auto-fires) |

A **waybar countdown** (`custom/hdmi-idle`) shows time-until-off in the bar;
`hdmi-idle` is a pure input-idle tracker that publishes the countdown and
mirrors the DDC daemon's off-state (it does **not** control the display).
| web **signaloff** button (`rokkasa.com/raspi/`) | signal **off** |
| wiggle mouse / press keyboard | signal **on** (only if currently off) |
| web **signalon** button (`rokkasa.com/raspi/`) | signal **on** |
| monitor powered on / hotplug | **nothing** (DDC/CI is polled, never auto-fires) |

All on/off goes through **one** DDC/CI path and shares state via two files so the web buttons and the wake daemon never desync.

## After reboot — verify it came back clean

```bash
systemctl is-active raspi-status              # system web API (port 5556)
systemctl --user is-active hdmi-wake          # wake daemon (needs the labwc session up)
pgrep -x swayidle && echo 'swayidle ok'        # idle timeout (15 min)
pgrep -x kanshi   && echo 'kanshi ok'          # pins HDMI-A-2
# the key one — labwc must be driving the real output, not a headless NOOP-1:
XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 \
  wlr-randr | grep -A1 HDMI-A-2                # expect: Enabled: yes
```

Expected: all four services up, `HDMI-A-2` shows `Enabled: yes`, and there is
**no** `NOOP-1` line. The web check: **https://rokkasa.com/raspi/** loads and
shows the desktop (not black) — wiggle the mouse to confirm wake-on-input.

### If the screen is black after reboot

That means labwc fell back to a headless `NOOP-1` and kanshi hasn't re-asserted
`HDMI-A-2` yet (race: kanshi started before labwc finished initializing outputs).
Quick fix:

```bash
# re-run kanshi manually — it re-applies the profile immediately
pkill kanshi; kanshi >/dev/null 2>&1 &
# verify
XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 wlr-randr | grep -A1 HDMI-A-2
```

If that fixes it every boot, harden the autostart so kanshi waits for labwc.
Edit `~/.config/labwc/autostart` and change the kanshi line to:

```bash
# wait for the compositor to expose outputs, then pin HDMI-A-2
( while ! wlr-randr >/dev/null 2>&1; do sleep 0.5; done; sleep 1; kanshi >/dev/null 2>&1 ) &
```

(`wlr-randr` only succeeds once labwc's output-management protocol is live, so
this is a reliable readiness gate.)

## What Works

- ✅ Monitor powers OFF after 15 min idle (DDC/CI VCP D6 — bypasses labwc entirely)
- ✅ hdmi-wake daemon detects keyboard/mouse input while monitor is off
- ✅ Monitor powers ON via DDC/CI on input — **no labwc rendering bug**
- ✅ Web **signalon/signaloff** buttons use the same DDC/CI path (no `raspimon`/fb0 anymore)
- ✅ kanshi keeps labwc driving HDMI-A-2 (re-asserted on hotplug → no black screen)
- ✅ All services start on boot
- ✅ Logitech MX Keys S BLE keyboard + YICHIP 2.4GHz mouse both wake the display

## Architecture

```
swayidle (idle detection)
  └── timeout 900 → touch /tmp/hdmi-dpms-off (signal flag only)

raspi-status (web API, port 5556)
  ├── POST /api/monitor/off → touch /tmp/hdmi-dpms-off (same flag as idle)
  └── POST /api/monitor/on  → ddcutil setvcp D6 1 + clear /tmp/hdmi-monitor-off

hdmi-wake (systemd user service)
  ├── sees /tmp/hdmi-dpms-off → ddcutil setvcp D6 4 (monitor standby via DDC/CI)
  └── detects input on /dev/input/event* → ddcutil setvcp D6 1 (monitor on)

kanshi (from labwc autostart)
  └── pins HDMI-A-2 enable → labwc always drives the output (re-applied on hotplug)
```

**State files (single source of truth):**

| file | meaning | written by | read by |
|---|---|---|---|
| `/tmp/hdmi-dpms-off` | "please turn the monitor off" | swayidle, raspi-status | hdmi-wake |
| `/tmp/hdmi-monitor-off` | "monitor is currently off" | hdmi-wake | hdmi-wake, raspi-status |

**Key insight:** DDC/CI talks directly to the monitor over I²C, completely bypassing labwc/wlopm. This avoids the labwc rendering bug where `wlopm --off` corrupts the compositor state. The DRM output (`card1-HDMI-A-2`) stays `enabled: enabled, dpms: On` at all times — only the monitor's own panel powers down.

## Files

| file | purpose |
|------|---------|
| `/home/pi/.config/swayidle/config` | idle timeout: sets flag at 15min |
| `/home/pi/.config/labwc/autostart` | launches swayidle + kanshi; starts hdmi-wake + hdmi-idle services |
| `/home/pi/.config/kanshi/config` | pins HDMI-A-2 enable (hotplug-safe) |
| `/home/pi/.local/bin/hdmi-wake` | Python daemon — monitors input, controls monitor via DDC/CI |
| `/home/pi/.config/systemd/user/hdmi-wake.service` | systemd service for hdmi-wake (auto-restart) |
| `/home/pi/configs/scripts/raspi-status.py` | web API — stats + signalon/signaloff (DDC/CI, shares state) |
| `/home/pi/configs/scripts/raspi-status.service` | systemd system unit for the web API |
| `/etc/sudoers.d/ddcutil` | passwordless sudo for ddcutil |
| `/etc/modules` | includes `i2c-dev` for DDC/CI |

## Dependencies

```bash
sudo apt install ddcutil kanshi
sudo modprobe i2c-dev
echo 'i2c-dev' | sudo tee -a /etc/modules
echo 'pi ALL=(ALL) NOPASSWD: /usr/bin/ddcutil setvcp D6 *' | sudo tee /etc/sudoers.d/ddcutil
sudo chmod 440 /etc/sudoers.d/ddcutil
```

## Gotchas (debugging traps — read these first)

These are the non-obvious traps that cost hours. Each looks like a plausible
explanation but is a dead end, or vice-versa.

### 1. swayidle fails **silently** when `WAYLAND_DISPLAY` is unset

This is THE trap. With no `WAYLAND_DISPLAY`, swayidle cannot reach labwc's
`ext_idle_notifier_v1` and falls back to **logind idle hints**. The process
starts fine, registers the timeout (`Register with timeout: 3600000` in `-d`
output), reports no error — and the timeout **never fires**, because the
login1 session it bound to is stale/dead and its `IdleHint` never advances.

The `-d` debug log looks **identical** whether swayidle is connected to Wayland
or stuck on login1. The only reliable signal is: the timeout doesn't fire. So:

> If `swayidle -d` shows `Register with timeout` but a test timeout never
> fires, the env is wrong (`WAYLAND_DISPLAY` unset) — regardless of how
> healthy the log looks.

**Always launch swayidle with `WAYLAND_DISPLAY=wayland-0` explicitly set.**

### 2. `journalctl --user` is empty — don't trust it for diagnosis

User journal storage is not enabled on this box, so `journalctl --user -u
hdmi-wake` returns "No journal files were found." This makes `journalctl --user
... | grep -c 'Monitor OFF'` return 0 — which looks like the daemon never
powered off, when really there's just no journal to grep. **Check live state
instead:**

```bash
sudo ddcutil getvcp D6 --display 1 --brief   # x01=on, x04=off
ls /tmp/hdmi-monitor-off                      # exists = currently off
```

(To enable user journals later: edit `/etc/systemd/journald.conf` →
`Storage=persistent` and ensure `/var/log/journal/` is owned by `root:systemd-journal`.)

### 3. The login1 session path (`_36293`) does NOT match `loginctl list-sessions`

swayidle's `-d` log prints `Using session: /org/freedesktop/login1/session/_36293`.
That `_36293` is login1's **internal object-path counter**, not the `SESSION`
column from `loginctl list-sessions` (which shows `2`, `2127`, `3`, `6293`).
So you cannot grep for it in `loginctl`. Worse, swayidle can bind to a session
that no longer appears in `loginctl list-sessions` at all (a stale/ghost
session) — that's exactly what happened here. **Do not try to correlate the
path number with `loginctl`; it's a dead end.** The fix is to not rely on
login1 at all (see trap #1 — give swayidle `WAYLAND_DISPLAY`).

### 4. Starting swayidle from SSH puts it in the wrong session

`nohup swayidle &` from an SSH shell lands swayidle in the SSH session's cgroup
(`session-6293.scope`), not labwc's (`session-2127.scope`). Combined with trap
#1 (SSH shells don't have `WAYLAND_DISPLAY`), this is the classic way to
silently break idle. The old Manual Testing line `pkill swayidle; nohup swayidle
... &` **is itself the bug** — it has been corrected below. **Never start
swayidle from SSH without explicitly setting `WAYLAND_DISPLAY`.**

### 5. labwc has no `WAYLAND_DISPLAY` in its own environment

labwc *creates* the Wayland socket; it does not export `WAYLAND_DISPLAY` to
itself (confirmed: `cat /proc/$(pgrep -x labwc)/environ | grep WAYLAND` is
empty). So **every child launched by `~/.config/labwc/autostart` also lacks
`WAYLAND_DISPLAY`** unless the autostart line sets it. Any Wayland client in
autostart (swayidle, waybar's protocol clients, etc.) that needs the compositor
must set `WAYLAND_DISPLAY=wayland-0` explicitly. waybar happens to work because
it connects via the `wlroots` protocols that don't require the env in the same
way — don't assume what works for waybar works for swayidle.

### 6. Phantom HDMI-hotplug events on `event4` are a red herring

`/dev/input/event4` (`vc4-hdmi-1 HDMI Jack`, `EV_SW`/`SW_LINEIN_INSERT`)
emits periodic hotplug pulses. These show up in `hdmi-wake` logs as
`Ignoring noise: only N event(s) in 2s` and look like they could be resetting
swayidle's idle timer. They are **not**: the HDMI Jack switch is not attached to
the seat as a keyboard/pointer, so labwc does not count it as seat activity and
it does **not** reset `ext_idle_notifier_v1`. The `hdmi-wake` daemon already
filters them correctly. Don't chase this — it's not why idle never fires.

### 7. `swayidle -w` is mandatory for visibility

Without `-w`, swayidle swallows command/connection errors. With it, failures
surface in the log. The autostart line uses `-w` for this reason. If you ever
see no log output at all from swayidle, you forgot `-w` or redirected nowhere.

---

## Key Learnings

### Why DDC/CI and not `wlr-randr` / `wlopm` / `vcgencmd`? (the power-off landscape)

`vcgencmd display_power 0` is the classic Pi command — and it's **dead** on
Bookworm with the KMS driver (`vc4-kms-v3d`, which this box uses). KMS assumes
full control of the display peripherals, so the old closed-firmware path that
`vcgencmd` used conflicts and RPi engineers have confirmed it's "not coming
back."

Community posts often name **`wlr-randr`** as the replacement. That's
overstated and misleading:

| tool | what it does | works here? |
|------|--------------|-----------|
| `vcgencmd display_power 0` | cut HDMI signal via firmware | ❌ dead on KMS/Bookworm |
| `wlr-randr --output X --off` | disable output in compositor (drops mode, stops CRTC) | ⚠️ not real DPMS; segfaults on Pi 5 (`raspberrypi/linux#5984`); loses the mode on re-enable |
| `wlopm --off` | real DPMS via `wlr-output-power-management` | ❌ corrupts labwc rendering after a few cycles (see below) |
| **`ddcutil setvcp D6 4`** (ours) | tell the **monitor itself** to standby over I²C | ✅ bypasses the compositor entirely |

**Is our approach better? Yes, for this hardware.** DDC/CI talks directly to
the monitor's MCU over I²C — the DRM output stays `enabled: enabled, dpms: On`
the whole time, so labwc never notices a state change and can't get corrupted.
The panel actually powers down (real standby, D6=0x04), and re-enables cleanly
(D6=0x01). The cost is ~1s per command (I²C is slow) and a dependency on the
monitor understanding VCP D6 (the AOC U34E2M does).

The trade-off: DDC/CI is monitor-specific (needs DDC/CI support + the right
VCP code), whereas `wlopm` would be universal *if labwc didn't break on it*.
Since it does break here, DDC/CI is the correct choice. `wlr-randr` was never
the right tool — it's an output *layout* tool, not a power tool.

### `wlopm --off` corrupts labwc rendering ❌

Using `wlopm --off/on` on labwc 0.9.7 + Pi 5 causes the compositor to lose its rendering state after repeated DPMS cycles. Screen is "on" but shows black. Only `sudo systemctl restart lightdm` fixes it. **DDC/CI avoids this entirely.**

### `vc4.force_hotplug=3` breaks Logitech BLE ❌

Adding this to `/boot/firmware/cmdline.txt` fixes `wlopm` resume but breaks Logitech MX Keys S. `hid-generic` rejects it:
```
hid-generic 0005:046D:B378: unbalanced collection at end of report description
hid-generic 0005:046D:B378: probe with driver hid-generic failed with error -22
```
**Do not add this kernel parameter.**

### labwc idle-resume bug

labwc's `ext_idle_notifier_v1` does not fire resume events when outputs are DPMS-off. This means swayidle's `resume` handler never executes. hdmi-wake works around this by monitoring `/dev/input/` directly.

### Black screen = labwc on a headless output

If the monitor isn't ready at session start, labwc falls back to a virtual headless output (`NOOP-1`) and never adopts `HDMI-A-2`. DDC-on then lights the panel but no pixels reach it (black). **kanshi fixes this** by re-asserting the HDMI-A-2 profile on every output change. If it still happens at boot (kanshi racing labwc), see the fix in [After reboot → If the screen is black](#after-reboot--verify-it-came-back-clean).

### DDC/CI bus number can change

`ddcutil` addresses the monitor by i2c bus (here `i2c-14`). Unplugging/replugging the monitor or swapping HDMI ports can renumber the bus. The commands above use `--display 1` (resolved by `ddcutil detect`, robust to renumbering) rather than a hard-coded `--bus 14`. If `ddcutil` ever fails, re-detect: `sudo ddcutil detect --brief`.

### `ddcutil` takes ~1s per command

DDC/CI over i2c is slow — each `setvcp`/`getvcp` takes about a second. This is why the `hdmi-wake` daemon polls the off-flag every ~1s, and why the web UI waits 2.5s after a toggle before re-fetching `/api/stats`. Don't tighten these delays or you'll race the monitor.

### swayidle MUST run inside the labwc session with `WAYLAND_DISPLAY` set (root cause of "monitor never turns off")

**Symptom:** monitor stays on for days; `/tmp/hdmi-dpms-off` never appears; `journalctl --user` is empty.

**Root cause:** swayidle was started from an SSH session (`nohup swayidle &`), so it landed in the SSH session's cgroup (`session-6293.scope`) instead of labwc's (`session-2127.scope`). Without `WAYLAND_DISPLAY` in its environment, swayidle cannot connect to labwc's `ext_idle_notifier_v1` and falls back to **logind idle hints** — binding to a stale/wrong login1 session (`_36293`, a dead SSH session). logind's `IdleHint` for that session never advances, so the 60-min timeout never fires. labwc **does** advertise `ext_idle_notifier_v1` v2 (confirmed via `wayland-info`), but swayidle only uses it when it can reach the Wayland socket.

**Fix (2026-07-04):** the labwc autostart line now explicitly sets the env so swayidle connects to the Wayland idle protocol regardless of which session launches it:

```bash
WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 swayidle -w &
```

`-w` makes swayidle log errors instead of swallowing them (helps catch a silent failure to connect). Verified: a 30s test timeout fired correctly with this env.

**Diagnostic checklist (if it breaks again):**

```bash
# 1. Is swayidle in the labwc session's cgroup (session-2127.scope), not an SSH scope?
cat /proc/$(pgrep -x swayidle)/cgroup
# 2. Does it have WAYLAND_DISPLAY?
cat /proc/$(pgrep -x swayidle)/environ | tr '\0' '\n' | grep WAYLAND_DISPLAY
# 3. Does labwc advertise the idle protocol?
XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 wayland-info | grep idle
# 4. Quick test: does a 30s timeout fire?
pkill swayidle; rm -f /tmp/t; swayidle -w timeout 30 'touch /tmp/t' &
sleep 35; ls /tmp/t   # should exist
```

If `wayland-info` shows `ext_idle_notifier_v1` but swayidle still binds to login1, the env is wrong or swayidle is in the wrong cgroup. Restart it from labwc's autostart (log out/in or re-run the autostart line from a session-2127 shell), never from SSH.

### Phantom input from HDMI hotplug switch (event4)

`/dev/input/event4` is `vc4-hdmi-1 HDMI Jack` (EV_SW, SW_LINEIN_INSERT). It emits periodic hotplug pulses. The `hdmi-wake` daemon already filters these as "noise" (needs 3 events/2s from a real device to wake). But note: labwc's seat **does** treat these as activity, which resets the idle timer — except the idle protocol only counts *seat* activity, and the HDMI Jack switch is not attached to the seat as a keyboard/pointer, so it does NOT reset `ext_idle_notifier_v1`. This was a red herring; the real issue was swayidle's session/env (above).

## Manual Testing

```bash
# Turn off monitor (any of these — all share state)
touch /tmp/hdmi-dpms-off                     # same as idle timeout
curl -X POST localhost:5556/api/monitor/off  # web button path
sudo ddcutil setvcp D6 4 --display 1         # direct DDC/CI

# Turn on monitor
curl -X POST localhost:5556/api/monitor/on   # web button path
sudo ddcutil setvcp D6 1 --display 1         # direct DDC/CI

# Check monitor state
sudo ddcutil getvcp D6 --display 1
[ -f /tmp/hdmi-monitor-off ] && echo OFF || echo ON

# Check hdmi-wake
systemctl --user status hdmi-wake

# Restart hdmi-wake
systemctl --user restart hdmi-wake

# Restart swayidle (after config changes) — MUST set WAYLAND_DISPLAY or it
# silently falls back to login1 idle hints and never fires (see Gotchas #1, #4)
pkill swayidle
WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 swayidle -w \
  >/tmp/swayidle.log 2>&1 &

# Verify labwc is still driving HDMI-A-2 (should always be Enabled: yes)
XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 wlr-randr | grep -A1 HDMI-A-2
```

## Previous Approaches (abandoned)

| approach | why abandoned |
|----------|--------------|
| `wlopm --off/on` via swayidle resume | labwc never fires idle-resume when DPMS-off |
| `wlopm --off/on` + hdmi-wake daemon | corrupts labwc rendering after multiple cycles |
| `wlr-randr --off/on` | disables output, loses mode, not real DPMS |
| `vc4.force_hotplug=3` kernel param | breaks Logitech BLE keyboard |
| `swaylock` screen lock | dark color indistinguishable from "off" |
| `raspimon` + fb0 blanking (old web path) | fb0 is inert under Wayland; desynced state from hdmi-wake (web-off didn't arm wiggle-wake). Replaced by unified DDC/CI in raspi-status. **Removed** (along with `monitor`, `idlemon`, `monitor-idle-watchdog`) — DDC/CI commands in the Manual Testing section replace them. |

## Alternatives & Upgrade Paths (evaluated 2026-07-04)

Surveyed the GitHub landscape for tools that could replace parts of this
stack. Decision matrix below — **none are adopted today** (the current stack
works and is documented), but they're recorded as upgrade paths if a gap
becomes painful.

| tool | role | replaces | pros vs current | cons / catch | verdict |
|------|------|----------|-----------------|--------------|---------|
| **[hyprwm/hypridle](https://github.com/hyprwm/hypridle)** | idle daemon | swayidle | ① **D-Bus inhibit support** — Firefox/Steam can suppress idle during video (swayidle has none); ② `on-resume` actually fires (swayidle's is broken on labwc when DPMS-off, see "labwc idle-resume bug" above); ③ systemd-inhibit support | Not in Debian repos — build from source (cmake + sdbus-c++ + hyprlang). Same `WAYLAND_DISPLAY` env requirement as swayidle. | **Upgrade path if video playback ever keeps sleeping the monitor.** Not needed today (no long video playback on this box). |
| **[digitaltrails/ddcutil-service](https://github.com/digitaltrails/ddcutil-service)** | D-Bus wrapper for libddcutil | the `sudo ddcutil setvcp` subprocess calls in hdmi-wake + raspi-status | ① **Much faster** — keeps libddcutil initialized, no per-command ~1s startup; ② no sudo needed (service holds the privilege); ③ cleaner state polling | Not in Debian repos — build from source (C, glib, libddcutil). Current 1s latency isn't hurting (daemon polls every 1s anyway). | **Nice-to-have for latency, not worth a from-source build today.** |
| **[rockowitz/ddcutil](https://github.com/rockowitz/ddcutil)** | DDC/CI CLI | (already in use) | — | — | **Current.** v2.2.0, packaged. |
| **[rkorell/MMM-PresenceScreenControl](https://github.com/rkorell/MMM-PresenceScreenControl)** | presence-driven screen on/off | — | Curated catalog of onCommand/offCommand examples per platform; independently confirms DDC/CI for the "no-signal splash" case | MagicMirror² module — we don't run MagicMirror. Reference only. | **Not applicable** (no MagicMirror here). Docs are a useful reference. |
| **[max-baz/wluma](https://github.com/max-baz/wluma)** | auto brightness | — | — | Needs an ambient light sensor; we have a desktop monitor with fixed brightness. | **Not applicable.** |

### When to revisit

- **Switch to hypridle if:** you start watching long videos in Firefox on the Pi and the monitor sleeps mid-playback. hypridle's D-Bus inhibit (which Firefox emits) would suppress the timeout. Build cost: one-time cmake build + a few hyprlang deps.
- **Switch to ddcutil-service if:** the ~1s DDC/CI latency becomes user-visible (e.g. web button feels sluggish, or you add frequent state polling). Today the daemon polls every 1s so there's no win.
- **Don't switch the idle daemon lightly:** the root-cause bug fixed on 2026-07-04 (swayidle falling back to login1 without `WAYLAND_DISPLAY`) will apply equally to hypridle — any `ext-idle-notify-v1` client must be launched with `WAYLAND_DISPLAY=wayland-0` from labwc's autostart. See [Gotchas #1](#1-swayidle-fails-silently-when-wayland_display-is-unset).

## References

- [labwc issue #2279 — wlopm screen blanking](https://github.com/labwc/labwc/issues/2279)
- [labwc issue #2576 — wlopm --on fails after mode switch](https://github.com/labwc/labwc/issues/2576)
- [labwc issue #3352 — screen never wakes after blank on rpi5](https://github.com/labwc/labwc/issues/3352)
- [labwc discussion #3455 — monitor force on/off](https://github.com/labwc/labwc/discussions/3455)
- [RPi forums — LABWC wakeup from sleep](https://forums.raspberrypi.com/viewtopic.php?t=379243)
- [ddcutil documentation](https://www.ddcutil.com/)
