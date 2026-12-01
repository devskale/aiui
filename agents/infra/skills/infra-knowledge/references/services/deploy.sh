#!/bin/sh
# deploy.sh — deployet den Fleet-Monitor auf amp (ampere-1)
# Quelle: ~/configs/services/{fleet-gen.sh,fleet-gen.service,fleet-gen.timer,dashboard/}
# Usage: ./deploy.sh [--dashboard-only]
set -eu
cd "$(dirname "$0")"

ONLY_DASH=0
[ "${1:-}" = "--dashboard-only" ] && ONLY_DASH=1

echo "→ Kopiere Dateien nach amp:/tmp/"
scp -q fleet-gen.sh fleet-gen.service fleet-gen.timer dashboard/index.html amp:/tmp/

echo "→ Installiere auf amp"
ssh amp "set -e
  sudo install -m 644 /tmp/index.html /var/www/dashboard/index.html
  echo '   ✓ dashboard/index.html → /var/www/dashboard/'"

if [ "$ONLY_DASH" -eq 0 ]; then
  ssh amp "set -e
    sudo install -m 755 /tmp/fleet-gen.sh /usr/local/bin/fleet-gen.sh
    sudo install -m 644 /tmp/fleet-gen.service /tmp/fleet-gen.timer /etc/systemd/system/
    sudo mkdir -p /var/lib/fleet
    sudo chown -R ubuntu:ubuntu /var/lib/fleet   # v2 läuft als ubuntu (SSH-Probes)
    sudo systemctl daemon-reload
    sudo systemctl restart fleet-gen.service
    sudo systemctl enable --now fleet-gen.timer >/dev/null
    echo '   ✓ fleet-gen.sh + units → installiert, Timer neu gestartet'
    echo '   ✓ erster Lauf:' \$(grep -o '"hosts_up":[0-9]*' /var/lib/fleet/fleet.json | cut -d: -f2) 'von' \$(grep -o '"hosts_total":[0-9]*' /var/lib/fleet/fleet.json | cut -d: -f2) 'UP'
    rm -f /tmp/fleet-gen.sh /tmp/fleet-gen.service /tmp/fleet-gen.timer /tmp/index.html"
else
  ssh amp 'rm -f /tmp/index.html'
  echo '   (nur Dashboard-HTML — fleet-gen unverändert)'
fi

echo "→ Live-Check: https://amp.skale.dev/dashboard"
curl -fsS --max-time 10 -o /dev/null https://amp.skale.dev/dashboard/ \
  && echo "✓ Dashboard erreichbar" \
  || echo "⚠ Dashboard NICHT erreichbar — prüfen!"
