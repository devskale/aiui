#!/usr/bin/env bash
# hdmi_edge_tests — edge-case stress tests for the wlopm HDMI stack.
# Each test is isolated, records state before/after, and never leaves the
# session wedged. Run from the pi5 labwc session (needs WAYLAND_DISPLAY).
set -u
export WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000
HDMI="$HOME/.local/bin/hdmi"
FAIL=0
RESULTS_DIR=/tmp/hdmi-edge-tests-$(date +%s)
mkdir -p "$RESULTS_DIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }
fail() { log "FAIL: $*"; FAIL=$((FAIL+1)); }
pass() { log "PASS: $*"; }

dpms() { cat /sys/class/drm/card1-HDMI-A-2/dpms 2>/dev/null || echo unknown; }
enabled() { cat /sys/class/drm/card1-HDMI-A-2/enabled 2>/dev/null || echo unknown; }
noop_count() { wlr-randr 2>/dev/null | grep -c "^NOOP-" || echo 0; }
labwc_alive() { pgrep -x labwc >/dev/null 2>&1 && echo yes || echo no; }

# baseline: 3 distinctive windows + PIDs
launch_windows() {
  foot --title=EDGE_FOOT >/dev/null 2>&1 & PID_FOOT=$!
  xeyes >/dev/null 2>&1 & PID_EYES=$!
  xclock >/dev/null 2>&1 & PID_CLOCK=$!
  sleep 2.5
  LABWC_BASE=$(pgrep -x labwc)
  log "baseline labwc=$LABWC_BASE foot=$PID_FOOT eyes=$PID_EYES clock=$PID_CLOCK"
}
kill_windows() {
  for p in $PID_FOOT $PID_EYES $PID_CLOCK; do
    [ -n "$p" ] && kill "$p" 2>/dev/null
  done
}
windows_alive() {
  local crit=0
  for n in FOOT EYES CLOCK; do
    pidvar=PID_$n; pid=${!pidvar:-}
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      log "  process alive $n pid=$pid"
    else
      log "  PROCESS DEAD $n pid=${pid:-?}"
      crit=1
    fi
  done
  [ "$crit" -eq 0 ]
}

windows_visible() {
  # Verify windows are actually mapped/visible, not just processes alive.
  # X11 apps (xeyes, xclock) show up in xwininfo; foot is Wayland-native.
  local missing=0
  # Check X11 windows
  if ! xwininfo -root -tree 2>/dev/null | grep -q "xeyes"; then
    log "  MISSING: xeyes not in xwininfo (not mapped)"
    missing=1
  fi
  if ! xwininfo -root -tree 2>/dev/null | grep -q "xclock"; then
    log "  MISSING: xclock not in xwininfo (not mapped)"
    missing=1
  fi
  # For foot (Wayland), we can't easily check via xwininfo; rely on process +
  # screenshot analysis. If process is alive but screen is blank/dark where foot
  # should be, that's a failure.
  [ "$missing" -eq 0 ]
}

check_preserve() {
  local label="$1" expect_labwc="${2:-$LABWC_BASE}"
  local labwc_now; labwc_now=$(pgrep -x labwc)
  log "check [$label] labwc=$labwc_now dpms=$(dpms) enabled=$(enabled) noop=$(noop_count)"
  if [ "$labwc_now" != "$expect_labwc" ]; then
    fail "$label: labwc PID changed ($expect_labwc -> ${labwc_now:-NONE})"
    return 1
  fi
  if ! windows_alive; then
    fail "$label: windows died"
    return 1
  fi
  pass "$label: windows + labwc preserved"
  return 0
}

check_after_cycle() {
  local label="$1"
  local labwc_now; labwc_now=$(pgrep -x labwc)
  log "  [$label] labwc=$labwc_now dpms=$(dpms) enabled=$(enabled) noop=$(noop_count)"
  if [ "$labwc_now" != "$LABWC_BASE" ]; then
    fail "$label: labwc PID changed ($LABWC_BASE -> ${labwc_now:-NONE}) — session restarted!"
    return 1
  fi
  if ! windows_alive; then
    fail "$label: windows died during cycle"
    return 1
  fi
  if ! windows_visible; then
    fail "$label: windows not visible (xeyes/xclock not mapped)"
    return 1
  fi
  pass "$label: windows still alive and visible"
  return 0
}

restore() {
  # always try to bring signal back and restart kanshi
  $HDMI on >/dev/null 2>&1 || true
  pkill -x kanshi 2>/dev/null || true
  sleep 0.5
  kanshi >/dev/null 2>&1 &
  sleep 0.5
}

trap 'restore; kill_windows; log "FAILURES=$FAIL RESULTS=$RESULTS_DIR"' EXIT

###############################################################################
# TEST 1 — rapid cycling (10x off/on, 1s pause each)
###############################################################################
log "=== TEST 1: rapid cycling (10x) ==="
launch_windows
for i in $(seq 1 10); do
  $HDMI off >/dev/null 2>&1 || { fail "T1 off cycle $i"; break; }
  sleep 1
  check_after_cycle "T1 after-off-$i" || break
  $HDMI on >/dev/null 2>&1 || { fail "T1 on cycle $i"; break; }
  sleep 1
  check_after_cycle "T1 after-on-$i" || break
done
check_preserve "T1 rapid-10x" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 2 — cooloff: release then immediate wiggle should NOT re-wake
###############################################################################
log "=== TEST 2: cooloff blocks immediate re-wake ==="
launch_windows
$HDMI off >/dev/null 2>&1 || { fail "T2 initial off"; kill_windows; restore; exit 1; }
sleep 0.3
check_after_cycle "T2 after-off" || true
# simulate input event (inject_input.py writes a key event)
python3 "$HOME/.local/bin/inject_input.py" 2>/dev/null || \
python3 "/home/pi/configs/machines/pi5/hdmi-wake/inject_input.py" 2>/dev/null || true
sleep 3
if [ "$(dpms)" = "Off" ]; then
  pass "T2 cooloff: still off after simulated input (cooloff worked)"
else
  fail "T2 cooloff: dpms=On (woke too early)"
fi
$HDMI on >/dev/null 2>&1 || true
sleep 1
check_after_cycle "T2 after-on" || true
check_preserve "T2 after-reclaim" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 3 — reclaim with kanshi dead (simulate daemon crash)
###############################################################################
log "=== TEST 3: reclaim with kanshi dead ==="
launch_windows
$HDMI off >/dev/null 2>&1 || { fail "T3 off"; kill_windows; restore; exit 1; }
sleep 0.5
check_after_cycle "T3 after-off" || true
pkill -x kanshi 2>/dev/null || true
sleep 0.5
$HDMI on >/dev/null 2>&1 || { fail "T3 on (kanshi dead)"; kill_windows; restore; exit 1; }
sleep 1
check_after_cycle "T3 after-on" || true
check_preserve "T3 reclaim-no-kanshi" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 4 — reclaim after simulated hard desync (disable output manually)
###############################################################################
log "=== TEST 4: reclaim after manual output-disable (NOOP-1 desync sim) ==="
launch_windows
$HDMI off >/dev/null 2>&1 || { fail "T4 off"; kill_windows; restore; exit 1; }
# simulate the AOC HPD-wobble desync: disable HDMI-A-2 in labwc
wlr-randr --output HDMI-A-2 --off >/dev/null 2>&1 || true
sleep 1
log "  sim-desync: dpms=$(dpms) enabled=$(enabled) noop=$(noop_count)"
check_after_cycle "T4 after-off-desync" || true
$HDMI on >/dev/null 2>&1 || { fail "T4 on (after desync)"; kill_windows; restore; exit 1; }
sleep 2
check_after_cycle "T4 after-on-reclaim" || true
check_preserve "T4 post-desync-reclaim" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 5 — wayvnc lock: try release while wayvnc holds power (viewer connected)
###############################################################################
log "=== TEST 5: wlopm blocked by wayvnc (viewer holding power lock) ==="
launch_windows
# wayvnc already running; check if it's currently capturing
if wlopm --off HDMI-A-2 >/dev/null 2>&1; then
  log "  wayvnc NOT blocking wlopm right now (no viewer), test skipped"
else
  log "  wayvnc IS blocking wlopm — verifying release fails gracefully"
  if $HDMI off >/dev/null 2>&1; then
    fail "T5: off succeeded but wayvnc should have blocked it"
  else
    pass "T5: release correctly refused (wayvnc holds power lock)"
  fi
fi
check_preserve "T5 after blocked-attempt" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 6 — NOOP-1 stability: ensure prune_noop never crashes labwc
###############################################################################
log "=== TEST 6: NOOP-1 prune stability ==="
launch_windows
NOOPS_BEFORE=$(noop_count)
log "  NOOP count before: $NOOPS_BEFORE"
for i in $(seq 1 5); do
  $HDMI off >/dev/null 2>&1 || { fail "T6 off $i"; break; }
  sleep 0.5
  check_after_cycle "T6 after-off-$i" || break
  $HDMI on >/dev/null 2>&1 || { fail "T6 on $i"; break; }
  sleep 0.5
  check_after_cycle "T6 after-on-$i" || break
done
NOOPS_AFTER=$(noop_count)
log "  NOOP count after: $NOOPS_AFTER"
check_preserve "T6 noop-prune-5x" || true
kill_windows
restore
sleep 1

###############################################################################
# TEST 7 — 30x rapid cycling (long-run stress)
###############################################################################
log "=== TEST 7: 30x rapid cycling (stress) ==="
launch_windows
for i in $(seq 1 30); do
  $HDMI off >/dev/null 2>&1 || { fail "T7 off $i"; break; }
  sleep 0.3
  check_after_cycle "T7 after-off-$i" || break
  $HDMI on >/dev/null 2>&1 || { fail "T7 on $i"; break; }
  sleep 0.3
  check_after_cycle "T7 after-on-$i" || break
done
check_preserve "T7 stress-30x" || true
kill_windows
restore
sleep 1

###############################################################################
# SUMMARY
###############################################################################
log "=== RESULTS ==="
if [ "$FAIL" -eq 0 ]; then
  log "ALL EDGE TESTS PASSED"
else
  log "FAILURES: $FAIL  (details in $RESULTS_DIR)"
fi
exit $FAIL
