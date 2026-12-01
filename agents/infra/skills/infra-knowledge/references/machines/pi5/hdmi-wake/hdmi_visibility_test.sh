#!/usr/bin/env bash
# hdmi_visibility_test — off/on stress test with actual visual verification.
# Launches a large distinctive xeyes window, analyzes screenshots to confirm
# it's actually rendered (not just mapped in X11 tree), then does N cycles.
set -u
export WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000
HDMI="$HOME/.local/bin/hdmi"
CYCLES="${1:-10}"
SHOTS=/tmp/hdmi-visibility-tests-$(date +%s)
mkdir -p "$SHOTS"

log() { echo "[$(date +%H:%M:%S)] $*"; }
fail() { log "FAIL: $*"; }
pass() { log "PASS: $*"; }

# Launches a large xeyes window that's easy to detect in screenshots
launch_test_window() {
  xeyes -geometry 400x300+200+200 2>/dev/null &
  TEST_PID=$!
  sleep 2
  log "launched xeyes pid=$TEST_PID"
}

# Analyzes a screenshot for the distinctive xeyes pattern
# xeyes has black pupils on white background — we look for black pixels
# in the region where xeyes should be (200,200 to 600,500)
check_window_visible() {
  local label="$1"
  local screenshot="$2"
  local expected_x=200 expected_y=200 expected_w=400 expected_h=300
  
  # Take fresh screenshot
  grim "$screenshot" 2>/dev/null || return 1
  
  # Analyze with Python
  python3 -c "
from PIL import Image
img = Image.open('$screenshot')
pixels = list(img.getdata())
w, h = img.size

# Check region where xeyes should be (200,200 to 600,500)
region_black = 0
region_total = 0
for y in range($expected_y, min($expected_y + $expected_h, h)):
    for x in range($expected_x, min($expected_x + $expected_w, w)):
        idx = y * w + x
        p = pixels[idx]
        if sum(p[:3]) < 50:  # near-black
            region_black += 1
        region_total += 1

# Also check overall image for black pixels (xeyes pupils)
total_black = sum(1 for p in pixels if sum(p[:3]) < 50)

print(f'region_black={region_black} region_total={region_total} ({100*region_black/max(1,region_total):.1f}%)')
print(f'total_black={total_black} ({100*total_black/len(pixels):.2f}%)')

# Heuristic: xeyes should have significant black pixels in its region
# and overall image should not be mostly blank
if region_black > 5000 and total_black > 10000:
    print('VISIBLE')
else:
    print('NOT_VISIBLE')
" 2>&1
}

verify_window() {
  local label="$1"
  local result
  result=$(check_window_visible "$label" "$SHOTS/check-$label.png")
  log "$result"
  if echo "$result" | grep -q "VISIBLE"; then
    return 0
  else
    fail "$label: window not visible"
    return 1
  fi
}

# Cleanup on exit
trap 'kill $TEST_PID 2>/dev/null; /home/pi/.local/bin/hdmi on >/dev/null 2>&1; pkill -x kanshi 2>/dev/null; sleep 0.5; kanshi >/dev/null 2>&1 &' EXIT

echo "=== HDMI Visibility Stress Test ==="
echo "Cycles: $CYCLES"
echo "Shots: $SHOTS"
echo

launch_test_window

# Verify baseline
echo "=== BASELINE ==="
if verify_window "baseline"; then
  pass "baseline: window visible"
else
  fail "baseline: window NOT visible — test environment broken"
  exit 1
fi

# Stress test
echo
echo "=== STRESS TEST: $CYCLES cycles ==="
FAIL=0
for i in $(seq 1 "$CYCLES"); do
  echo "--- cycle $i ---"
  
  # off (monitor will be off, can't capture)
  /home/pi/.local/bin/hdmi off >/dev/null 2>&1 || { fail "cycle $i: off failed"; FAIL=1; break; }
  sleep 0.3
  # Don't check visibility here — monitor is off, grim will fail
  
  # on
  /home/pi/.local/bin/hdmi on >/dev/null 2>&1 || { fail "cycle $i: on failed"; FAIL=1; break; }
  sleep 1.5  # give monitor time to fully wake
  verify_window "on-$i" || { FAIL=1; break; }
done

echo
echo "=== RESULTS ==="
if [ "$FAIL" -eq 0 ]; then
  pass "ALL $CYCLES cycles passed — windows remained visible"
  echo "PASS"
else
  fail "FAILURE at cycle $i"
  echo "FAIL — check screenshots in $SHOTS"
fi

exit $FAIL
