#!/bin/sh
# health-gen.sh — writes /var/lib/health/health.json (served by nginx at /health)
# Refreshed by health-gen.timer every 60s. Pure /proc + systemctl, no deps.
set -eu
OUT_DIR=/var/lib/health
OUT="$OUT_DIR/health.json"
mkdir -p "$OUT_DIR"

host=$(hostname)
kern=$(uname -r)
ncpu=$(nproc)
read -r load1 load5 load15 _ < /proc/loadavg
uptime_s=$(cut -d. -f1 /proc/uptime)
up_days=$((uptime_s / 86400))
up_hrs=$(( (uptime_s % 86400) / 3600 ))
mem_total=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
swap_total=$(awk '/^SwapTotal:/{print $2}' /proc/meminfo)
swap_free=$(awk '/^SwapFree:/{print $2}' /proc/meminfo)
mem_used_pct=$(( (mem_total - mem_avail) * 100 / mem_total ))
if [ "$swap_total" -gt 0 ]; then
  swap_used_pct=$(( (swap_total - swap_free) * 100 / swap_total ))
else
  swap_used_pct=0
fi
disk_used_pct=$(df -P / | awk 'NR==2{gsub("%",""); print $5}')
disk_free=$(df -Ph / | awk 'NR==2{print $4}')

overall="ok"
svcs=""
for s in nginx.service ssh.service syncthing@ubuntu.service uniioai-proxy.service fastapi.service earlyoom.service fail2ban.service; do
  # || true fängt den Exit-Code (is-active: 0=active, 3=inactive/failed …) — sonst
  # killt set -e das Script und health.json veraltete STILL; [ -n ]-Check ersetzt echo-unknown
  # (das hing "\nunknown" an die Ausgabe → ungueltiges JSON, Live-Bug 2026-10-05)
  state=$(systemctl is-active "$s" 2>/dev/null || true); [ -n "$state" ] || state=unknown
  [ "$state" = "active" ] || overall="degraded"
  svcs="$svcs\"$s\":\"$state\","
done
svcs=${svcs%,}

printf '{"status":"%s","host":"%s","via":"amd1/nginx","kernel":"%s","cpus":%s,"uptime_days":%s,"uptime_hours":%s,"load_1m":%s,"load_5m":%s,"load_15m":%s,"mem_used_pct":%s,"mem_avail_mb":%s,"swap_used_pct":%s,"disk_used_pct":%s,"disk_free":"%s","services":{%s},"generated_at":"%s"}\n' \
  "$overall" "$host" "$kern" "$ncpu" "$up_days" "$up_hrs" \
  "$load1" "$load5" "$load15" \
  "$mem_used_pct" "$((mem_avail/1024))" "$swap_used_pct" \
  "$disk_used_pct" "$disk_free" "$svcs" "$(date -Iseconds)" > "$OUT.tmp"

mv "$OUT.tmp" "$OUT"
