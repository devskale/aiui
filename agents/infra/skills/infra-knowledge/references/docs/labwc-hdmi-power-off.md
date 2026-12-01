# Reliable HDMI Power-Off on Raspberry Pi OS (Bookworm/Trixie) with labwc

> ⚠️ **SUPERSEDED (2026-07-19) — historical v0.1 (DDC/CI).** The live mechanism is
> now `wlopm` signal-off + `hdmi_force_hotplug` + NOOP-prune + dpms-based wake.
> See `../machines/pi5/hdmi-signal-off-prd.md` (v0.3), `../machines/pi5/hdmi-wake/`,
> `../machines/pi5/CONTEXT.md`, `../machines/pi5/edges-and-hard-wins.md`. Kept for
> its trap catalog (the gotchas are still valuable).

> A field guide to actually turning your monitor off — and back on — on a
> Wayland Pi, with the traps that cost days documented up front.

**Audience:** Raspberry Pi 4/5 running Raspberry Pi OS Bookworm or Trixie with
the default labwc Wayland compositor, an external HDMI monitor, and an idle
monitor that never seems to power down.

**TL;DR:** `vcgencmd display_power` is dead on KMS. `wlr-randr --off` isn't real
DPMS and crashes on Pi 5. `wlopm --off` corrupts labwc after a few cycles. The
one path that works reliably is **DDC/CI** (`ddcutil setvcp D6 4`) — it talks
to the monitor over I²C and bypasses the compositor entirely. Pair it with
`swayidle` for the idle timeout and a small input-watcher daemon for wake.

---

## The problem

On Bookworm/Trixie with the KMS driver (`vc4-kms-v3d`, the default), the
classic `vcgencmd display_power 0` **no longer works**. KMS assumes full
control of the display peripherals, so the old closed-firmware path conflicts.
Raspberry Pi engineers have confirmed it's "not coming back."

Community threads often point at `wlr-randr` as the replacement. That's
overstated and, on Pi 5, actively dangerous. See the comparison below.

## The power-off landscape (what works and what doesn't)

| tool | what it does | works on Pi 5 + labwc? |
|------|--------------|------------------------|
| `vcgencmd display_power 0` | cut HDMI signal via firmware | ❌ dead on KMS/Bookworm |
| `wlr-randr --output X --off` | disable output in compositor (drops mode, stops CRTC) | ⚠️ not real DPMS; segfaults on Pi 5 ([raspberrypi/linux#5984](https://github.com/raspberrypi/linux/issues/5984)); loses the mode on re-enable |
| `wlopm --off` | real DPMS via `wlr-output-power-management` | ❌ corrupts labwc rendering after a few cycles ([labwc#2279](https://github.com/labwc/labwc/issues/2279), [#3352](https://github.com/labwc/labwc/issues/3352)) |
| **`ddcutil setvcp D6 4`** | tell the **monitor itself** to standby over I²C | ✅ bypasses the compositor entirely |

**Why DDC/CI wins here:** it talks directly to the monitor's MCU over I²C.
The DRM output stays `enabled: enabled, dpms: On` the whole time, so labwc
never notices a state change and can't get corrupted. The panel actually
powers down (real standby, VCP D6=0x04) and re-enables cleanly (D6=0x01).

**Trade-offs:** DDC/CI is monitor-specific — it needs (a) a monitor that
speaks DDC/CI and (b) the right VCP code (D6 is the standard "display power"
code). Most external monitors support it; laptop panels and some cheap
monitors don't. Each command takes ~1s (I²C is slow). `wlopm` would be
universal *if labwc didn't break on it* — since it does, DDC/CI is the
correct choice on this stack today.

---

## Architecture

Three pieces, coordinated through two flag files so they never desync:

```
swayidle (idle detection, ext-idle-notify-v1)
  └── timeout N → set the "please turn off" flag

input-wake daemon (systemd --user service)
  ├── sees the "please turn off" flag → ddcutil setvcp D6 4 (monitor standby)
  └── detects keyboard/mouse input while off → ddcutil setvcp D6 1 (monitor on)

kanshi (from labwc autostart)
  └── pins the HDMI output enabled → labwc always drives it (re-applied on hotplug)
```

**State files (single source of truth):**

| file | meaning | written by | read by |
|---|---|---|---|
| `/tmp/hdmi-dpms-off` | "please turn the monitor off" | swayidle, CLI/web | input-wake daemon |
| `/tmp/hdmi-monitor-off` | "monitor is currently off" | input-wake daemon | input-wake daemon, CLI/web |

**Key insight:** OFF goes through the flag file, not direct DDC/CI. The daemon
performs the actual power-down, which means wake-on-input is armed afterwards —
a wiggle or keypress wakes the monitor back up. If you power down directly with
`ddcutil`, nothing is watching for input to wake it.

---

## Setup

### 1. Install dependencies

```bash
sudo apt install ddcutil kanshi swayidle
sudo modprobe i2c-dev
echo 'i2c-dev' | sudo tee -a /etc/modules
```

### 2. Verify your monitor speaks DDC/CI

```bash
sudo ddcutil detect --brief
sudo ddcutil getvcp D6 --display 1 --brief
# → "VCP D6 SNC x01"  (x01 = on; x02/x03/x04/x05 = off variants)
```

If `detect` lists your monitor and `getvcp D6` returns a value, you're good.
Note which `--display N` number yours is (use that in place of `1` below).

### 3. Passwordless sudo for ddcutil (so the daemon can run it non-interactively)

```bash
echo "$USER ALL=(root) NOPASSWD: /usr/bin/ddcutil" | sudo tee /etc/sudoers.d/ddcutil
sudo chmod 440 /etc/sudoers.d/ddcutil
```

(If you prefer to scope it tightly: `NOPASSWD: /usr/bin/ddcutil setvcp D6 *, /usr/bin/ddcutil getvcp D6 *`.)

### 4. The idle timeout (swayidle)

`~/.config/swayidle/config`:

```
# Power off the monitor after 10 min idle.
# The input-wake daemon watches /tmp/hdmi-dpms-off and does the DDC/CI
# power-off, then wakes the monitor on keyboard/mouse input.
timeout 600 'touch /tmp/hdmi-dpms-off'
```

### 5. Launch swayidle from labwc autostart — **with `WAYLAND_DISPLAY` set**

`~/.config/labwc/autostart` (append):

```bash
# Idle management. MUST set WAYLAND_DISPLAY explicitly, or swayidle silently
# falls back to logind idle hints on the wrong session and the timeout never
# fires. See "Gotchas" below.
WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/$(id -u) swayidle -w &

# Output management — keep the HDMI output enabled (re-asserted on hotplug)
kanshi >/dev/null 2>&1 &
```

### 6. The input-wake daemon

A small daemon that: (a) powers the monitor off when it sees the flag, and
(b) watches `/dev/input/event*` for keyboard/mouse activity to power it back
on. Requires 3+ input events within 2 seconds to wake (filters BLE/hotplug
noise). Below is a minimal Python implementation:

```python
#!/usr/bin/env python3
"""input-wake — powers the monitor off/on via DDC/CI (VCP D6).

Off is requested via a flag file (/tmp/hdmi-dpms-off), matching what swayidle
writes on idle. Wake needs 3+ input events within 2 s to filter noise.
"""
import os, select, subprocess, time, glob, logging

logging.basicConfig(level=logging.INFO, format='%(asctime)s input-wake: %(message)s')
log = logging.getLogger('input-wake')

FLAG = '/tmp/hdmi-dpms-off'        # "please turn off" (written by swayidle/CLI)
STATE = '/tmp/hdmi-monitor-off'    # "currently off" (written by us)
DISPLAY = '1'                       # ddcutil --display N; check `ddcutil detect`
MIN_EVENTS = 3
WINDOW_SEC = 2

def monitor_on():
    subprocess.run(['sudo', 'ddcutil', 'setvcp', 'D6', '1', '--display', DISPLAY],
                   capture_output=True, timeout=5)
    try: os.unlink(STATE)
    except FileNotFoundError: pass
    log.info('Monitor ON')

def monitor_off():
    subprocess.run(['sudo', 'ddcutil', 'setvcp', 'D6', '4', '--display', DISPLAY],
                   capture_output=True, timeout=5)
    open(STATE, 'w').close()
    log.info('Monitor OFF')

log.info('Starting (DDC/CI, debounce %d events/%ds)', MIN_EVENTS, WINDOW_SEC)
while True:
    # Power off if requested
    if os.path.exists(FLAG) and not os.path.exists(STATE):
        monitor_off()
        try: os.unlink(FLAG)
        except FileNotFoundError: pass

    if not os.path.exists(STATE):
        time.sleep(1); continue

    # Monitor is off — watch for input to wake
    fds = {}
    for dev in glob.glob('/dev/input/event[0-9]*'):
        try: fds[os.open(dev, os.O_RDONLY | os.O_NONBLOCK)] = dev
        except OSError: pass
    if not fds:
        time.sleep(2); continue
    for fd in fds:
        try: os.read(fd, 8192)
        except OSError: pass

    readable, _, _ = select.select(list(fds), [], [], 5)
    if not readable:
        for fd in fds: os.close(fd)
        continue

    count = 0
    deadline = time.monotonic() + WINDOW_SEC
    while time.monotonic() < deadline and count < MIN_EVENTS:
        r2, _, _ = select.select(list(fds), [], [], min(deadline - time.monotonic(), 0.3))
        for fd in r2:
            try:
                if os.read(fd, 4096): count += 1
            except OSError: pass
    for fd in fds: os.close(fd)

    if count >= MIN_EVENTS:
        monitor_on()
    # else: ignore noise
```

Install as a systemd **user** service so it runs inside the graphical session:

`~/.config/systemd/user/input-wake.service`:

```ini
[Unit]
Description=HDMI Wake (DDC/CI monitor power on input)
After=graphical-session.target

[Service]
Type=simple
ExecStart=%h/.local/bin/input-wake
Restart=on-failure

[Install]
WantedBy=graphical-session.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now input-wake.service
```

### 7. (Optional) A CLI

A small `hdmi` wrapper that stays in sync with the daemon via the same flag
files:

```bash
#!/usr/bin/env bash
# hdmi {on|off|status} — keeps state in sync with the input-wake daemon.
set -euo pipefail
FLAG='/tmp/hdmi-dpms-off'; STATE='/tmp/hdmi-monitor-off'
D=(sudo ddcutil --display 1)
case "${1:-status}" in
  status) [ -f "$STATE" ] && echo off || echo on ;;
  on)  "${D[@]}" setvcp D6 1 >/dev/null 2>&1; rm -f "$STATE" "$FLAG"; echo on ;;
  off) : > "$FLAG"
       for _ in {1..15}; do [ -f "$STATE" ] && break; sleep 0.2; done
       [ -f "$STATE" ] && echo off || { "${D[@]}" setvcp D6 4 >/dev/null 2>&1; : > "$STATE"; echo off; } ;;
  *) echo "usage: hdmi {on|off|status}" >&2; exit 1 ;;
esac
```

---

## Gotchas (debugging traps — read these first)

These are the non-obvious traps that cost days. Each looks like a plausible
explanation but is a dead end, or vice-versa.

### 1. swayidle fails **silently** when `WAYLAND_DISPLAY` is unset

**This is THE trap.** With no `WAYLAND_DISPLAY`, swayidle cannot reach the
compositor's `ext_idle_notifier_v1` and falls back to **logind idle hints**.
The process starts fine, registers the timeout (`Register with timeout: 600000`
in `-d` output), reports no error — and the timeout **never fires**, because
the login1 session it bound to is stale/dead and its `IdleHint` never advances.

The `-d` debug log looks **identical** whether swayidle is connected to Wayland
or stuck on login1. The only reliable signal is: the timeout doesn't fire. So:

> If `swayidle -d` shows `Register with timeout` but a test timeout never
> fires, the env is wrong (`WAYLAND_DISPLAY` unset) — regardless of how
> healthy the log looks.

**Always launch swayidle with `WAYLAND_DISPLAY=wayland-0` explicitly set.**
labwc does not export `WAYLAND_DISPLAY` to its own environment (it *creates*
the socket), so children launched by `~/.config/labwc/autostart` don't inherit
it either. Set it on the swayidle line.

### 2. Starting swayidle from SSH puts it in the wrong session

`nohup swayidle &` from an SSH shell lands swayidle in the SSH session's
cgroup, not labwc's. Combined with trap #1 (SSH shells don't have
`WAYLAND_DISPLAY`), this is the classic way to silently break idle. **Never
start swayidle from SSH without explicitly setting `WAYLAND_DISPLAY`.** Always
launch it from labwc's autostart, or use `systemd-run --user --scope env
WAYLAND_DISPLAY=wayland-0 ... swayidle`.

### 3. The login1 session path in swayidle's log doesn't match `loginctl list-sessions`

swayidle's `-d` log prints `Using session:
/org/freedesktop/login1/session/_NNNNN`. That number is login1's **internal
object-path counter**, not the `SESSION` column from `loginctl list-sessions`.
You cannot grep for it. Worse, swayidle can bind to a session that no longer
appears in `loginctl` at all (a stale/ghost session) — that's exactly the
failure mode. **Don't try to correlate the path number with `loginctl`; it's a
dead end.** The fix is to not rely on login1 at all (trap #1 — give swayidle
`WAYLAND_DISPLAY`).

### 4. `journalctl --user` may be empty — don't trust it for diagnosis

On many Pi OS installs, user journal storage isn't enabled, so
`journalctl --user -u input-wake` returns "No journal files were found." This
makes `journalctl --user ... | grep -c 'Monitor OFF'` return 0 — which looks
like the daemon never powered off, when really there's just no journal to grep.
**Check live state instead:**

```bash
sudo ddcutil getvcp D6 --display 1 --brief   # x01=on, x04=off
ls /tmp/hdmi-monitor-off                      # exists = currently off
```

### 5. labwc's idle-resume doesn't fire when outputs are DPMS-off

labwc's `ext_idle_notifier_v1` does not fire resume events when outputs are
DPMS-off. This means swayidle's `resume` handler never executes. The
input-wake daemon works around this by monitoring `/dev/input/` directly for
wake, instead of relying on swayidle's resume.

### 6. Black screen after reboot = labwc on a headless output

If the monitor isn't ready at session start, labwc falls back to a virtual
headless output (`NOOP-1`) and never adopts the real HDMI output. DDC-on then
lights the panel but no pixels reach it (black). **kanshi fixes this** by
re-asserting the output profile on every output change. If it still happens at
boot (kanshi racing labwc), gate kanshi on the compositor being ready:

```bash
# in ~/.config/labwc/autostart
( while ! wlr-randr >/dev/null 2>&1; do sleep 0.5; done; sleep 1; kanshi >/dev/null 2>&1 ) &
```

### 7. Phantom HDMI-hotplug events are a red herring

The `vc4-hdmi-N HDMI Jack` input device (`EV_SW`/`SW_LINEIN_INSERT`) emits
periodic hotplug pulses. They show up in input-wake logs as "noise" and look
like they could be resetting swayidle's idle timer. They are **not**: the HDMI
Jack switch is not attached to the seat as a keyboard/pointer, so the
compositor does not count it as seat activity and it does **not** reset
`ext_idle_notifier_v1`. Don't chase this — it's not why idle never fires.

### 8. `swayidle -w` is mandatory for visibility

Without `-w`, swayidle swallows command/connection errors. With it, failures
surface in the log. If you ever see no log output at all from swayidle, you
forgot `-w` or redirected nowhere.

---

## Diagnostic checklist (if the monitor never turns off)

```bash
# 1. Is swayidle in the compositor's session cgroup, not an SSH one?
cat /proc/$(pgrep -x swayidle)/cgroup
#    → want session-<graphical>.scope, NOT session-<ssh>.scope

# 2. Does it have WAYLAND_DISPLAY set?
cat /proc/$(pgrep -x swayidle)/environ | tr '\0' '\n' | grep WAYLAND_DISPLAY

# 3. Does the compositor advertise the idle protocol?
XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 wayland-info | grep idle
#    → should list ext_idle_notifier_v1

# 4. Quick test: does a 30s timeout fire?
pkill swayidle; rm -f /tmp/t
WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/$(id -u) \
  swayidle -w timeout 30 'touch /tmp/t' &
sleep 35; ls /tmp/t   # should exist

# 5. Is the input-wake daemon running and seeing the flag?
systemctl --user status input-wake
touch /tmp/hdmi-dpms-off   # should power off within ~1s
```

If `wayland-info` shows `ext_idle_notifier_v1` but swayidle still binds to
login1, the env is wrong or swayidle is in the wrong cgroup. Restart it from
labwc's autostart (log out/in), never from SSH.

---

## Manual control

```bash
# Turn the monitor off (via the daemon — arms wake-on-input)
touch /tmp/hdmi-dpms-off

# Turn the monitor on (direct DDC/CI + clear state)
sudo ddcutil setvcp D6 1 --display 1
rm -f /tmp/hdmi-monitor-off /tmp/hdmi-dpms-off

# Check state
sudo ddcutil getvcp D6 --display 1 --brief   # x01=on, x04=off
ls /tmp/hdmi-monitor-off                      # exists = off
```

---

## Alternatives considered

| tool | role | verdict |
|------|------|---------|
| `wlopm --off` | real DPMS via `wlr-output-power-management` | ❌ corrupts labwc rendering after a few cycles on Pi 5 |
| `wlr-randr --off` | disable output in compositor | ❌ not real DPMS; segfaults on Pi 5; loses mode on re-enable |
| `vc4.force_hotplug=3` kernel param | fix `wlopm` resume | ❌ breaks Logitech BLE keyboards (`hid-generic` rejects the descriptor) |
| `swaylock` | screen lock | ❌ dark color indistinguishable from "off" |
| **DDC/CI (`ddcutil setvcp D6`)** | tell the monitor to standby over I²C | ✅ **adopted** — bypasses the compositor entirely |
| **[hypridle](https://github.com/hyprwm/hypridle)** | idle daemon (replaces swayidle) | upgrade path — adds D-Bus inhibit (Firefox/Steam suppress idle during video) + working `on-resume`. Not in Debian repos; build from source. Same `WAYLAND_DISPLAY` env requirement. |
| **[ddcutil-service](https://github.com/digitaltrails/ddcutil-service)** | D-Bus wrapper for libddcutil | nice-to-have for latency (keeps libddcutil initialized; drops the ~1s/command startup). Not in Debian repos. |
| **[MMM-PresenceScreenControl](https://github.com/rkorell/MMM-PresenceScreenControl)** | MagicMirror² presence module | not applicable (MagicMirror only), but its `onCommand`/`offCommand` docs are an excellent reference for every platform's power-off method. |

---

## References

- [ddcutil documentation](https://www.ddcutil.com/)
- [VCP code D6 (display power) — ddcutil](https://www.ddcutil.com/vcpinfo_output_table/)
- [labwc issue #2279 — wlopm screen blanking](https://github.com/labwc/labwc/issues/2279)
- [labwc issue #3352 — screen never wakes after blank on rpi5](https://github.com/labwc/labwc/issues/3352)
- [raspberrypi/linux#5984 — wlr-randr segfault](https://github.com/raspberrypi/linux/issues/5984)
- [RPi forums — vcgencmd display_power support removed](https://forums.raspberrypi.com/viewtopic.php?t=342865)
- [ext-idle-notify-v1 protocol](https://wayland.app/protocols/ext-idle-notify-v1)
