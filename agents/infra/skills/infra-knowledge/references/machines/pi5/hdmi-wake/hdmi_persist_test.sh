#!/usr/bin/env bash
# Test that `hdmi off` / `hdmi on` preserves windows (no session restart).
# Launches 3 distinctive windows, records PIDs, toggles HDMI N times, then
# checks the SAME PIDs + labwc PID survived. Screenshots before/after for a
# visual check (read the PNGs). Cleans up its own windows.
set -u
export WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 DISPLAY=:0
CYCLES="${1:-3}"
SHOTS=/tmp/persist-shots; mkdir -p "$SHOTS"

echo "=== launch 3 distinctive windows ==="
foot --title=PERSIST_FOOT >/dev/null 2>&1 &   PID_FOOT=$!
xeyes    >/dev/null 2>&1 &                     PID_EYES=$!
xclock   >/dev/null 2>&1 &                     PID_CLOCK=$!
sleep 2.5   # let them map
alive() { kill -0 "$1" 2>/dev/null; }
LABWC=$(pgrep -x labwc)
echo "labwc=$LABWC  foot=$PID_FOOT  xeyes=$PID_EYES  xclock=$PID_CLOCK"
for n in FOOT EYES CLOCK; do
  pidvar=PID_$n; pid=${!pidvar}
  alive "$pid" || echo "  WARN: $n (pid $pid) did NOT start"
done

echo; echo "=== screenshot BEFORE ==="
grim "$SHOTS/before.png" 2>&1 && echo "  saved $SHOTS/before.png" || echo "  grim failed"

check_all() {
  local label="$1" crit=0
  local labwc_now; labwc_now=$(pgrep -x labwc)
  if [ "$labwc_now" != "$LABWC" ]; then
    echo "  [CRITICAL] labwc PID changed: $LABWC -> ${labwc_now:-NONE} (session restarted!)"
    crit=1
  fi
  for n in FOOT EYES CLOCK; do
    pidvar=PID_$n; pid=${!pidvar}
    if alive "$pid"; then
      printf "  [alive]  %-6s pid=%s\n" "$n" "$pid"
    else
      printf "  [DEAD]   %-6s pid=%s  <-- window killed!\n" "$n" "$pid"
      crit=1
    fi
  done
  [ "$crit" = 0 ] && echo "  -> $label: ALL WINDOWS + labwc PERSIST"
  return $crit
}

echo; echo "=== $CYCLES x hdmi off/on cycles ==="
fail=0
for i in $(seq 1 "$CYCLES"); do
  echo "--- cycle $i ---"
  /home/pi/.local/bin/hdmi off >/dev/null 2>&1
  sleep 1.0
  echo "  after off: dpms=$(cat /sys/class/drm/card1-HDMI-A-2/dpms)"
  check_all "after-off"  || fail=1
  /home/pi/.local/bin/hdmi on >/dev/null 2>&1
  sleep 1.0
  echo "  after on:  dpms=$(cat /sys/class/drm/card1-HDMI-A-2/dpms)"
  check_all "after-on"   || fail=1
done

echo; echo "=== screenshot AFTER ==="
grim "$SHOTS/after.png" 2>&1 && echo "  saved $SHOTS/after.png" || echo "  grim failed"

echo; echo "=== RESULT ==="
if [ "$fail" = 0 ]; then
  echo "PASS — labwc PID stable ($LABWC) and all 3 windows survived $CYCLES off/on cycles."
  echo "Compare $SHOTS/before.png vs $SHOTS/after.png for visual confirmation."
else
  echo "FAIL — a window died or labwc restarted. See above."
fi

echo; echo "=== cleanup: kill the test windows ==="
for n in FOOT EYES CLOCK; do pidvar=PID_$n; kill "${!pidvar}" 2>/dev/null; done
echo "done"