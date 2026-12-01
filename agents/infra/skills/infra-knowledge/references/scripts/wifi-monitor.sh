#!/bin/bash
# WiFi/Internet health check with network-service restarts and reboot on repeated failures.
#
# Behavior:
# - Runs a lightweight HTTP check to detect Internet connectivity.
# - On success: resets consecutive-failure counter to 0.
# - On failure:
#   - 1st and 2nd consecutive failure: attempt to restart configured network services.
#   - 3rd consecutive failure (or >= MAX_FAIL): perform a clean reboot.
#
# This script is safe to run manually and when run by systemd. When run under systemd,
# consider adding `StateDirectory=wifi-monitor` to the service unit so systemd creates
# /var/lib/wifi-monitor automatically.
#
# Configuration: adjust CHECK_URL, TIMEOUT, MAX_FAIL, and SERVICES as needed.

set -euo pipefail

# Config
CHECK_URL="https://clients3.google.com/generate_204"   # lightweight endpoint that returns HTTP 204
TIMEOUT=10                                             # curl max time (seconds)
MAX_FAIL=3                                             # reboot after this many consecutive failures
STATE_DIR="/var/lib/wifi-monitor"                      # StateDirectory when run by systemd
COUNT_FILE="$STATE_DIR/fail_count"

# Services to attempt to restart on the 1st and 2nd failures (space-separated)
# Common services on Raspberry Pi OS: dhcpcd, wpa_supplicant. Add others if you use them.
SERVICES=("dhcpcd" "wpa_supplicant")

logger_tag="wifi-monitor"

# Helper: log to syslog and to stdout when interactive
log() {
  local level="$1"; shift
  local msg="$*"
  # map simple levels to syslog pri (user.*)
  case "$level" in
    crit|err|warning|info) ;;
    *) level="info" ;;
  esac
  logger -t "$logger_tag" -p "user.${level}" "$msg"
  if [ -t 1 ]; then
    printf '%s: %s\n' "$logger_tag" "$msg"
  fi
}

# Ensure required binary exists
if ! command -v curl >/dev/null 2>&1; then
  log err "curl is not installed. Aborting."
  exit 2
fi

# Ensure state directory exists so the script can be run manually outside systemd.
if [ ! -d "$STATE_DIR" ]; then
  if ! mkdir -p "$STATE_DIR"; then
    log err "cannot create state directory $STATE_DIR"
    exit 1
  fi
  chmod 0755 "$STATE_DIR" 2>/dev/null || true
  chown root:root "$STATE_DIR" 2>/dev/null || true
fi

# Read current counter safely
current=0
if [ -f "$COUNT_FILE" ]; then
  current=$(cat "$COUNT_FILE" 2>/dev/null || echo 0)
fi
# sanitize
if ! printf "%s" "$current" | grep -Eq '^[0-9]+$'; then
  current=0
fi

# Perform the connectivity check
if curl -sf --max-time "$TIMEOUT" "$CHECK_URL" > /dev/null 2>&1; then
  # success: reset count to 0 atomically
  if printf "%d\n" 0 > "$COUNT_FILE.tmp" && mv "$COUNT_FILE.tmp" "$COUNT_FILE"; then
    log info "internet check: OK — fail count reset"
  else
    log err "internet check: OK but failed to write $COUNT_FILE"
  fi
  exit 0
fi

# Failure path
next=$((current + 1))

# persist counter atomically
if printf "%d\n" "$next" > "$COUNT_FILE.tmp" && mv "$COUNT_FILE.tmp" "$COUNT_FILE"; then
  log warning "internet check: FAILED ($next/$MAX_FAIL)"
else
  log err "internet check: FAILED ($next/$MAX_FAIL) — but could not update $COUNT_FILE"
fi

# Action based on failure count
if [ "$next" -lt "$MAX_FAIL" ]; then
  # For first and second failure attempt to restart network services
  log info "Attempting to restart network services (attempt $next of $MAX_FAIL-1 before reboot)"
  if command -v systemctl >/dev/null 2>&1; then
    for svc in "${SERVICES[@]}"; do
      # Try to restart the unit; try-restart will only act if the unit is active.
      # Use restart so it's attempted even if not active.
      if systemctl restart "${svc}.service" >/dev/null 2>&1; then
        log info "Restarted service ${svc}.service"
      else
        # If the service unit doesn't exist or restart failed, log and continue
        log warning "Could not restart ${svc}.service (may not exist or failed)."
      fi
    done
  else
    # Fallback: try legacy service command if available
    if command -v service >/dev/null 2>&1; then
      for svc in "${SERVICES[@]}"; do
        if service "$svc" restart >/dev/null 2>&1; then
          log info "service $svc restart succeeded (legacy)"
        else
          log warning "service $svc restart failed (legacy)"
        fi
      done
    else
      log err "No systemctl or service command available to restart network services"
    fi
  fi

  # After attempting service restarts, exit with non-zero to signal failure
  exit 1
else
  # next >= MAX_FAIL: perform a clean reboot
  log crit "max failures reached ($next). Rebooting now."
  if command -v systemctl >/dev/null 2>&1; then
    systemctl reboot --no-wall
    # systemctl reboot should not return; if it does, exit non-zero
    exit 1
  else
    # Fallback to shutdown if available
    if command -v shutdown >/dev/null 2>&1; then
      shutdown -r now "Rebooting due to repeated network check failures"
      exit 1
    else
      log err "Cannot reboot: no systemctl or shutdown command available"
      exit 1
    fi
  fi
fi
