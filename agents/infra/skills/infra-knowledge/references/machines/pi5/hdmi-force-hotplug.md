# HDMI Force Hotplug — surviving physical monitor power/input switching (Pi 5)

**Date:** 2026-07-09
**Status:** 🟢 Working — `hdmi_force_hotplug=1` in `/boot/firmware/config.txt`
**Hardware:** Pi 5, AOC U34E2M (3440×1440) on HDMI-A-2, shared with a second PC
**Related:** [`hdmi-wake.md`](hdmi-wake.md) (DDC/CI idle power-off), [`hdmi-signal-off-prd.md`](hdmi-signal-off-prd.md) (signal-off direction)

## TL;DR

When the shared AOC monitor is **physically** switched off (or to the other PC's
input), every terminal on the pi5 desktop (foot, xfce4-terminal) **disappeared** —
but only on the physical display; processes started over SSH survived. Root cause:
KMS (`vc4-kms-v3d`) honors the monitor's HPD pin, so a physical power/input switch
read as "HDMI disconnected", which made labwc lose the output and tear down its
clients. Fix: force the connector to stay "connected" with the **firmware** option
`hdmi_force_hotplug=1`. After a reboot, physical monitor cycling produces **zero**
DRM hotplug events and the terminals survive.

## Symptom vs. the idle path (don't confuse them)

- **Idle power-off** ([`hdmi-wake.md`](hdmi-wake.md)) uses DDC/CI `D6` to standby
  the *monitor*. The HDMI **link stays up**, the DRM output never changes, and
  labwc is untouched. This path was already safe.
- **Physical power switch / input switch** drops the monitor's HPD. With no
  `hdmi_force_hotplug`, KMS disables HDMI-A-2 → labwc desyncs (the documented
  headless `NOOP-1` failure mode) → native Wayland clients (foot) die. SSH-started
  processes live in a separate session/cgroup and are unaffected — which is why
  `ssh pi5` kept working while the desktop terminals vanished.

## The fix

Added to `/boot/firmware/config.txt` under `[all]`:

```
hdmi_force_hotplug=1
```

(Backup: `config.txt.bak.20260709-133224`.) Requires a **reboot**. With this set,
the firmware always presents HDMI-A-2 as connected regardless of the monitor's real
power/input state, so KMS never disables it and labwc never sees an output change.

### ⚠️ Not the same as `vc4.force_hotplug=3`

[`hdmi-wake.md`](hdmi-wake.md) documents that the **kernel** parameter
`vc4.force_hotplug=3` (in `cmdline.txt`) **breaks the Logitech MX Keys S** (BLE)
and must not be used. `hdmi_force_hotplug=1` is a **firmware** option in
`config.txt` — a different mechanism that does **not** affect BLE. The MX Keys S
continues to work. Don't confuse the two.

## Verification

Instrumented the toggle (udev monitor + dmesg follow + 50 ms sysfs poller + a live
foot and xfce4-terminal to observe):

| wiggle | terminals survive? | DRM events |
|---|---|---|
| DDC/CI power off→on (`ddcutil setvcp D6 4`/`1`) | ✅ | none (link stays up) |
| synthetic DRM `change` uevent (`udevadm trigger`) | ✅ | 1 change, no state change |
| **physical monitor off→on** | ✅ | **zero** |

During and after physical toggles: `HDMI-A-2` `status=connected enabled=enabled`
throughout, `dmesg` shows no connect/disconnect, labwc PID unchanged. `force_hotplug`
suppresses the HPD bounce entirely.

Quick checks:

```bash
grep hdmi_force_hotplug /boot/firmware/config.txt     # hdmi_force_hotplug=1
cat /sys/class/drm/card1-HDMI-A-2/status               # connected (even with monitor off)
# then physically toggle the monitor — foot should stay open
```

## If it ever recurs

`hdmi_force_hotplug` keeps the connector "connected", but a powered-off monitor
still provides no live EDID; on some panels a re-read can force a modeset. If
terminals ever die again on a toggle, escalate to a **fixed EDID at the kernel
level** so a reconnect changes nothing:

```
# /boot/firmware/cmdline.txt
drm.edid_firmware=HDMI-A-2:edid/aoc-u34e2m.bin video=HDMI-A-2:3440x1440@60
```

with the captured EDID at `/lib/firmware/edid/aoc-u34e2m.bin`
(`cat /sys/class/drm/card1-HDMI-A-2/edid > ...`). Not needed today.
