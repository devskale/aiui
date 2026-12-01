#!/usr/bin/env bash
# mc-ddns.sh — hält mc.tommmi.com auf der aktuellen Home-IP (die tuffen boyz, pi5)
#
# Warum: Home-IP ist dynamisch (3 bekannte Wechsel seit 2026). Die Switch-Boys
# joinen über mc.tommmi.com:19132 — löst der Name ins Leere, ist der Server weg.
# Läuft als systemd-Timer (mc-ddns.timer, alle 5 min), vergleicht und patcht nur bei Änderung.
#
# Token-Quelle: einziger Speicherort ist ~/configs/.pi/mcp.json (git) — KEINE Kopie in /etc.
set -euo pipefail

ZONE_ID="408cb7c40e558c2fc5c23f1ac127a2a7"          # tommi.com
RECORD_NAME="mc.tommmi.com"
TOKEN=$(jq -r '.mcpServers["cloudflare-api-dns-write"].bearerToken' /home/pi/configs/.pi/mcp.json)
API="https://api.cloudflare.com/client/v4/zones/$ZONE_ID/dns_records"

# 1) aktuelle öffentliche IP
IP=$(curl -fsS --max-time 15 https://api.ipify.org) || { echo "FEHLER: IP nicht ermittelbar"; exit 1; }

# 2) aktueller DNS-Stand
READOUT=$(curl -fsS --max-time 15 -H "Authorization: Bearer $TOKEN" "$API?name=$RECORD_NAME&type=A" \
  | jq -r '.result[0] | (.id // "") + " " + (.content // "")') \
  || { echo "FEHLER: Cloudflare-API nicht lesbar"; exit 1; }
RECORD_ID="${READOUT%% *}"
DNS_IP="${READOUT##* }"

# 3) vergleichen — nur bei Abweichung schreiben
if [ "$DNS_IP" = "$IP" ]; then
  echo "ok: $RECORD_NAME -> $IP (aktuell, nichts zu tun)"
  exit 0
fi

if [ -z "$RECORD_ID" ]; then
  echo "Record fehlt — lege neu an: $RECORD_NAME -> $IP"
  METHOD="POST"; URL="$API"
else
  echo "IP-Wechsel: $DNS_IP -> $IP (update $RECORD_ID)"
  METHOD="PUT"; URL="$API/$RECORD_ID"
fi

curl -fsS --max-time 20 -X "$METHOD" "$URL" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  --data "{\"type\":\"A\",\"name\":\"$RECORD_NAME\",\"content\":\"$IP\",\"ttl\":300,\"proxied\":false,\"comment\":\"Minecraft-Server pi5 (die tuffen boyz) - DDNS\"}" \
  | jq -e '.success' > /dev/null \
  && echo "erledigt: $RECORD_NAME -> $IP" \
  || { echo "FEHLER beim Schreiben"; exit 1; }
