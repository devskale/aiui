# Domain Model — pi5

Ubiquitous language for the pi5 HDMI subsystem. Kept current as modules deepen
(per the `/improve-codebase-architecture` and `/codebase-design` skills).

## HDMI signal state

The on/off state of the Pi's **HDMI output signal** — the thing released on idle
(`wlopm --off`) and reclaimed on input. Owned by the `hdmi_state` module.

- **Truth** is `dpms` (On/Off) — compositor-independent. (Caveat: a healthy
  `wlopm --off` release *also* flips `enabled` to disabled on this monitor, so
  `enabled` can NOT distinguish a healthy release from a desync and is not used
  to classify.)
- **Intent** (`/tmp/hdmi-released`) records whether *we* deliberately released,
  distinct from truth. Truth + intent classify three states:

| state | meaning | action |
|---|---|---|
| `ON` | signal driving the monitor (`dpms=On`) | — |
| `RELEASED` | off + we released it (idle) | leave alone |
| `OFF` | off without us releasing (monitor cycle / desync) | `reclaim` recovers |

## Root cause: the stray headless output

labwc keeps a stray headless `NOOP-*` output alongside HDMI-A-2 (a startup
fallback that outlives HDMI-A-2 being adopted). It **shadows** HDMI-A-2 in the
`zwlr_output_power_manager_v1` protocol — so `wlopm` lists only `NOOP-*` and
`wlopm --off/--on HDMI-A-2` fails ("Output does not exist"). This is the
chronic desync: release/reclaim/wake all silently broke while the NOOP was
present. Verified: disabling the NOOP makes `wlopm` see HDMI-A-2 and off/on
work cleanly (5/5 cycles, 0 NOOP).

**Fix:** `release()`/`reclaim()` prune any `NOOP-*` output first (via
`wlr-randr`), so `wlopm` always addresses HDMI-A-2. `reclaim()` is layered for
the residual hard-desync case: `wlopm` → `wlr-randr --off/--on` →
`systemctl restart lightdm` (`HDMI_LIGHTDM_FALLBACK=1`). A bare `wlr-randr --on`
is NOT reliable recovery ("failed to apply configuration") — the prune is.

Upstream: labwc#3352 / #3455 — the wake-from-blank desync on rpi5.

## Terms avoided

- **"monitor power"** — we control the Pi's *signal*, not the panel. (The old
  DDC/CI approach powered the monitor itself; superseded by the wlopm signal-off
  design — see `hdmi-signal-off-prd.md`.)
- **"screen blank"** — ambiguous. We say **signal on / off**.
