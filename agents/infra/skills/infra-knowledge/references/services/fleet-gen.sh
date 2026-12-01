#!/bin/sh
# fleet-gen.sh v2.1 — Fleet-Health-Checker auf amp (ampere-1)
#
# Views: Maschinen (Metriken) + Topologie (Routen-Realität)
#   amp      lokal (/proc + systemctl)
#   amd1/amd2 https://…/health  (öffentlicher Pfad)
#   ubugrill ssh ubugrill (ProxyJump amd → Tunnel :22001) → Metriken
#   dgx      ssh ubugrill → ssh dgx (Rayfish-Mesh; KEX-Workaround in grills ssh-config)
#   Ray      ray status auf ubugrill (Peers dgxp/jmacair) — Achtung Falle 1
#           (docs/rayfish-mesh.md): ray status grün ≠ TCP geht → erreichbar
#           = dgx-SSH-Kette, nicht ray ping
#   pi5      ssh pi5 (FALLBACK: HTTP pind:2284 + rokkasa.com-Worker)
#   lubu     ssh lubu (FALLBACK: HTTP pind:8001 + Kette lubu.skale.dev/health)
#   Routen   Worker, Direct, SSH-Ports, Tunnel-Listener (auf amd via ss)
#
# Läuft als User ubuntu (braucht ~/.ssh/id_ed25519 für amd/grill).
# Pixel/Tailnet = statisch (von OCI nicht erreichbar) → nur im Dashboard.
#
# Schreibt /var/lib/fleet/fleet.json (nginx: amp.skale.dev/fleet.json)
# history.jsonl: 1 Zeile/Minute (Timer 60s), Rotation ~7 Tage (10080 Zeilen)
# state.txt: down-since-Tracking (überlebt Neustarts des Timers)
# Deploy: /usr/local/bin/fleet-gen.sh · Timer: fleet-gen.timer (60s)
set -u
OUT_DIR=/var/lib/fleet
mkdir -p "$OUT_DIR"
NOW=$(date -Iseconds)

SSHOPTS="-o BatchMode=yes -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new"

# ─── amp lokal (gleiche Logik wie health-gen.sh) ───
read -r load1 load5 _ < /proc/loadavg
uptime_s=$(cut -d. -f1 /proc/uptime)
up_days=$((uptime_s / 86400)); up_hrs=$(( (uptime_s % 86400) / 3600 ))
mem_total=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
mem_used_pct=$(( (mem_total - mem_avail) * 100 / mem_total ))
disk_used_pct=$(df -P / | awk 'NR==2{gsub("%",""); print $5}')

amp_overall="ok"; amp_svcs=""
for s in nginx.service ssh.service postgresql@18-main.service redis-server.service; do
  # || true fängt den Exit-Code (is-active: 3=inactive …) — set -e/ robust;
  # [ -n ]-Check statt echo-unknown (haengte "\nunknown" an → ungueltiges JSON)
  state=$(systemctl is-active "$s" 2>/dev/null || true); [ -n "$state" ] || state=unknown
  [ "$state" = "active" ] || amp_overall="degraded"
  amp_svcs="$amp_svcs\"$s\":\"$state\","
done
amp_svcs=${amp_svcs%,}

AMP_JSON=$(printf '"status":"%s","host":"amp","kernel":"%s","uptime_days":%s,"uptime_hours":%s,"load_1m":%s,"load_5m":%s,"mem_used_pct":%s,"mem_avail_mb":%s,"disk_used_pct":%s,"services":{%s}' \
  "$amp_overall" "$(uname -r)" "$up_days" "$up_hrs" "$load1" "$load5" \
  "$mem_used_pct" "$((mem_avail/1024))" "$disk_used_pct" "$amp_svcs")

# ─── Remote-Hosts über öffentlichen Pfad ───
fetch() { curl -fsS --max-time 6 --retry 1 "$1" 2>/dev/null || true; }
code() { c=$(curl -sS --max-time 6 -o /dev/null -w "%{http_code}" "$@" 2>/dev/null || true); if [ -n "$c" ]; then printf '%s' "$c"; else printf 000; fi; }
AMD1=$(fetch https://amd.skale.dev/health)
AMD2=$(fetch https://amd2.skale.dev/health)

# ─── amd: Tunnel-Listener (grill :22001, pi5-postgres :15432) ───
AMD_SS=$(ssh $SSHOPTS amd 'ss -tln' 2>/dev/null || true)
grill_listen=$(printf '%s' "$AMD_SS" | grep -q ':22001' && echo 1 || echo 0)
pg_listen=$(printf '%s' "$AMD_SS" | grep -q ':15432' && echo 1 || echo 0)

# ─── Metriken via SSH (eine Zeile: load up_d up_h mem% disk%) ───
REMOTE_METRICS='read l1 _ < /proc/loadavg; up=$(cut -d. -f1 /proc/uptime); ud=$((up/86400)); uh=$(((up%86400)/3600)); mt=$(awk "/^MemTotal:/{print \$2}" /proc/meminfo); ma=$(awk "/^MemAvailable:/{print \$2}" /proc/meminfo); [ "$mt" -gt 0 ] && mu=$(((mt-ma)*100/mt)) || mu=0; d=$(df -P / | awk "NR==2{gsub(\"%\",\"\");print \$5}"); echo "$l1 $ud $uh $mu $d"'
GRILL=$(ssh $SSHOPTS ubugrill "$REMOTE_METRICS" 2>/dev/null || true)
PI5=$(ssh $SSHOPTS pi5 "$REMOTE_METRICS" 2>/dev/null || true)
LUBU=$(ssh $SSHOPTS lubu "$REMOTE_METRICS" 2>/dev/null || true)
# dgx: 2-Hop-Kette amp → ubugrill → ray-mesh → dgx (One-liner unverändert durchgereicht)
DGX=$(timeout 20 ssh $SSHOPTS ubugrill "ssh -o BatchMode=yes -o ConnectTimeout=8 dgx '$REMOTE_METRICS'" 2>/dev/null || true)

metrics_json() { # "load up_d up_h mem% disk%" → JSON oder null
  if [ -n "$1" ] && [ "$(printf '%s' "$1" | wc -w)" -eq 5 ]; then
    set -- $1
    printf '{"load_1m":%s,"uptime_days":%s,"uptime_hours":%s,"mem_used_pct":%s,"disk_used_pct":%s}' "$1" "$2" "$3" "$4" "$5"
  else
    printf 'null'
  fi
}
GRILL_JSON=$(metrics_json "$GRILL")
PI5_JSON=$(metrics_json "$PI5")
LUBU_JSON=$(metrics_json "$LUBU")
DGX_JSON=$(metrics_json "$DGX")

# ─── Rayfish-Mesh: ray status auf ubugrill ───
RAY=$(timeout 15 ssh $SSHOPTS ubugrill 'timeout 8 ray status 2>/dev/null' 2>/dev/null || true)
ray_up=$(printf '%s' "$RAY" | grep -m1 'rayfish' | grep -q 'up' && echo 1 || echo 0)   # 1. Zeile kann leer sein → auf rayfish-Zeile matchen
ray_members=$(printf '%s' "$RAY" | grep -o 'members [0-9]*/[0-9]*' | head -1 | cut -d' ' -f2)
ray_dgx_peer=$(printf '%s' "$RAY" | grep -q 'dgxp' && echo 1 || echo 0)
ray_dgx_ms=$(printf '%s' "$RAY" | grep 'dgxp' | grep -o '[0-9]*ms' | head -1)
ray_mac_ms=$(printf '%s' "$RAY" | grep 'jmacair' | grep -o '[0-9]*ms' | head -1)
RAY_CODE="$( [ "$ray_up" = 1 ] && printf up || printf down )${ray_members:+ $ray_members}"

# ─── Heal-Key-Restlaufzeit (Watchdog-Selbstheilung) — Ablauf darf nicht unbemerkt passieren ───
# Key bf028288 (reusable, ray.json auto_heal.heal_key): laeuft still aus → Watchdog faellt
# auf den fragilen Hop-Pfad zurueck. Check laeuft in der selben dgx-2-Hop-Kette wie die Metriken.
HEALKEY=$(timeout 20 ssh $SSHOPTS ubugrill "ssh -o BatchMode=yes -o ConnectTimeout=8 dgx 'ray invite brave-bolt-seal list --json'" 2>/dev/null || true)
hk_exp=$(printf '%s' "$HEALKEY" | sed 's/},{/}\n{/g' | grep '"id":"bf028288"' | grep -o '"expires":[0-9]*' | cut -d: -f2)
if [ -n "$hk_exp" ]; then
  hk_days=$(( (hk_exp - $(date +%s)) / 86400 ))
  if [ "$hk_days" -gt 30 ]; then hk_ok=true; hk_code="${hk_days}d"; else hk_ok=false; hk_code="NUR ${hk_days}d — neu minten!"; fi
else
  hk_ok=false; hk_code="unbekannt (Kette/Key pruefen)"
fi

# ─── Routen-Checks (Routen-Realität) ───
R_WORKER=$(code https://rokkasa.com/)                       # Cloudflare Worker → pi5
R_PI5DIR=$(code http://pind.mooo.com:2284/)                 # direkt :2284
R_PI5SSH=$(timeout 6 bash -c '</dev/tcp/pind.mooo.com/2226' 2>/dev/null && printf tcp || printf 000)
R_LUBUDIR=$(code -H "Host: lubu.skale.dev" http://pind.mooo.com:8001/health)
R_LUBUCHAIN=$(code --max-time 8 https://lubu.skale.dev/health)   # amd1 → lubu Kette
R_KONTEXT=$(code https://kontext.one/)                      # Porkbun → amp (klark0-App, dev/get)
R_KLARK=$(code https://klark.one/)                          # Porkbun → amd1 → lubu → pi5:3001
R_SKALE=$(code https://skale.dev/)                          # all-inkl apex → amd2
# grub_tunnel = Listener auf amd; ok aus grill_listen
# postgres_tunnel = Listener auf amd

http_ok() { [ "$1" -ge 200 ] 2>/dev/null && [ "$1" -lt 500 ]; }  # Antwort = Route lebt (auch 4xx)

# ─── down-since-Tracking (state.txt: "host epoch") ───
STATE="$OUT_DIR/state.txt"; touch "$STATE"
down_since() { # <host> <ok:0|1>
  h="$1"; ok="$2"
  entry=$(grep "^$h " "$STATE" 2>/dev/null | tail -1 || true)
  if [ "$ok" = "1" ]; then
    [ -n "$entry" ] && grep -v "^$h " "$STATE" > "$STATE.tmp" 2>/dev/null && mv "$STATE.tmp" "$STATE" || true
    printf 'null'
  elif [ -n "$entry" ]; then
    printf '"%s"' "$(date -Iseconds -d "@${entry#* }")"
  else
    echo "$h $(date +%s)" >> "$STATE"
    printf '"%s"' "$NOW"
  fi
}

# erreichbar = Metriken ODER (Route-Host: mind. eine Route antwortet)
AMD1_OK=1; AMD2_OK=1
[ -n "$AMD1" ] || AMD1_OK=0
[ -n "$AMD2" ] || AMD2_OK=0
GRILL_OK=$grill_listen
PI5_OK=0; http_ok "$R_PI5DIR" && PI5_OK=1
[ "$PI5_JSON" != "null" ] && PI5_OK=1
LUBU_OK=0; http_ok "$R_LUBUDIR" && LUBU_OK=1
[ "$LUBU_JSON" != "null" ] && LUBU_OK=1
DGX_OK=0; [ "$DGX_JSON" != "null" ] && DGX_OK=1   # TCP-Realität (SSH-Kette), NICHT ray peer

HOSTS_UP=$(( 1 + AMD1_OK + AMD2_OK + GRILL_OK + PI5_OK + LUBU_OK + DGX_OK ))  # amp = immer
HOSTS_TOTAL=7

if [ "$HOSTS_UP" -lt "$HOSTS_TOTAL" ] || [ "$amp_overall" != "ok" ]; then FLEET="degraded"; else FLEET="ok"; fi

DS_AMD1=$(down_since amd1 "$AMD1_OK")
DS_AMD2=$(down_since amd2 "$AMD2_OK")
DS_GRILL=$(down_since ubugrill "$GRILL_OK")
DS_PI5=$(down_since pi5 "$PI5_OK")
DS_LUBU=$(down_since lubu "$LUBU_OK")
DS_DGX=$(down_since dgx "$DGX_OK")

AMD1_OUT=null; [ -n "$AMD1" ] && AMD1_OUT="$AMD1"
AMD2_OUT=null; [ -n "$AMD2" ] && AMD2_OUT="$AMD2"

printf '{"fleet":{"status":"%s","hosts_up":%s,"hosts_total":%s,"generated_at":"%s"},' \
  "$FLEET" "$HOSTS_UP" "$HOSTS_TOTAL" "$NOW" > "$OUT_DIR/fleet.json.tmp"
printf '"hosts":{' >> "$OUT_DIR/fleet.json.tmp"
printf '"amp":{"reachable":true,"down_since":null,"data":{%s}},' "$AMP_JSON" >> "$OUT_DIR/fleet.json.tmp"
printf '"amd1":{"reachable":%s,"down_since":%s,"data":%s},' "$AMD1_OK" "$DS_AMD1" "$AMD1_OUT" >> "$OUT_DIR/fleet.json.tmp"
printf '"amd2":{"reachable":%s,"down_since":%s,"data":%s},' "$AMD2_OK" "$DS_AMD2" "$AMD2_OUT" >> "$OUT_DIR/fleet.json.tmp"
printf '"ubugrill":{"reachable":%s,"down_since":%s,"data":%s},' "$GRILL_OK" "$DS_GRILL" "$GRILL_JSON" >> "$OUT_DIR/fleet.json.tmp"
printf '"pi5":{"reachable":%s,"down_since":%s,"data":%s},' "$PI5_OK" "$DS_PI5" "$PI5_JSON" >> "$OUT_DIR/fleet.json.tmp"
printf '"lubu":{"reachable":%s,"down_since":%s,"data":%s},' "$LUBU_OK" "$DS_LUBU" "$LUBU_JSON" >> "$OUT_DIR/fleet.json.tmp"
printf '"dgx":{"reachable":%s,"down_since":%s,"data":%s}},' "$DGX_OK" "$DS_DGX" "$DGX_JSON" >> "$OUT_DIR/fleet.json.tmp"

printf '"routes":{' >> "$OUT_DIR/fleet.json.tmp"
printf '"worker_pi5":{"ok":%s,"code":"%s","label":"rokkasa.com → CF-Worker → pind:2284 → pi5"},' "$(http_ok "$R_WORKER" && echo true || echo false)" "$R_WORKER" >> "$OUT_DIR/fleet.json.tmp"
printf '"pi5_direct":{"ok":%s,"code":"%s","label":"pind.mooo.com:2284 → pi5 (direkt)"},' "$(http_ok "$R_PI5DIR" && echo true || echo false)" "$R_PI5DIR" >> "$OUT_DIR/fleet.json.tmp"
printf '"pi5_ssh":{"ok":%s,"code":"%s","label":"pind.mooo.com:2226 → pi5 ssh"},' "$([ "$R_PI5SSH" = tcp ] && echo true || echo false)" "$R_PI5SSH" >> "$OUT_DIR/fleet.json.tmp"
printf '"lubu_direct":{"ok":%s,"code":"%s","label":"pind.mooo.com:8001 → lubu (direkt)"},' "$(http_ok "$R_LUBUDIR" && echo true || echo false)" "$R_LUBUDIR" >> "$OUT_DIR/fleet.json.tmp"
printf '"lubu_chain":{"ok":%s,"code":"%s","label":"lubu.skale.dev:443 → amd1 → pind:8001 → lubu"},' "$(http_ok "$R_LUBUCHAIN" && echo true || echo false)" "$R_LUBUCHAIN" >> "$OUT_DIR/fleet.json.tmp"
printf '"kontext_one":{"ok":%s,"code":"%s","label":"kontext.one → amp (klark0 · +dev/get)"},' "$(http_ok "$R_KONTEXT" && echo true || echo false)" "$R_KONTEXT" >> "$OUT_DIR/fleet.json.tmp"
printf '"klark_one":{"ok":%s,"code":"%s","label":"klark.one → amd1 → lubu:8001 → pi5:3001"},' "$(http_ok "$R_KLARK" && echo true || echo false)" "$R_KLARK" >> "$OUT_DIR/fleet.json.tmp"
printf '"skale_dev":{"ok":%s,"code":"%s","label":"skale.dev → amd2 (apex)"},' "$(http_ok "$R_SKALE" && echo true || echo false)" "$R_SKALE" >> "$OUT_DIR/fleet.json.tmp"
printf '"grill_tunnel":{"ok":%s,"code":"%s","label":"ubugrill ← autossh ← amd:22001 (CGNAT)"},' "$([ "$grill_listen" = 1 ] && echo true || echo false)" "$([ "$grill_listen" = 1 ] && echo listen:22001 || echo no-listener)" >> "$OUT_DIR/fleet.json.tmp"
printf '"postgres_tunnel":{"ok":%s,"code":"%s","label":"pi5 → autossh → amd:15432 (Postgres)"},' "$([ "$pg_listen" = 1 ] && echo true || echo false)" "$([ "$pg_listen" = 1 ] && echo listen:15432 || echo no-listener)" >> "$OUT_DIR/fleet.json.tmp"
printf '"ray_mesh":{"ok":%s,"code":"%s","label":"ray mesh brave-bolt-seal (iroh): grill ↔ dgxp(coord) ↔ jmacair"},' "$([ "$ray_up" = 1 ] && [ "$ray_dgx_peer" = 1 ] && echo true || echo false)" "$RAY_CODE" >> "$OUT_DIR/fleet.json.tmp"
printf '"dgx_ssh":{"ok":%s,"code":"%s","label":"amp → ubugrill → ray-mesh → dgx (TCP-Realität, nicht ray ping!)"},' "$([ "$DGX_OK" = 1 ] && echo true || echo false)" "$([ "$DGX_OK" = 1 ] && echo "ssh-ok${ray_dgx_ms:+ $ray_dgx_ms}" || echo no-ssh)" >> "$OUT_DIR/fleet.json.tmp"
printf '"ray_mac":{"ok":%s,"code":"%s","label":"jmacair im Mesh (peer via ubugrill · Mac oft offline)"},' "$([ -n "$ray_mac_ms" ] && echo true || echo false)" "${ray_mac_ms:-offline}" >> "$OUT_DIR/fleet.json.tmp"
printf '"heal_key":{"ok":%s,"code":"%s","label":"reusable heal-key bf028288 (Watchdog-Selbstheilung, ray.json auto_heal) — Restlaufzeit; <30d = neu minten + auf Mac/ubugrill/pi5 verteilen"}\n' "$hk_ok" "$hk_code" >> "$OUT_DIR/fleet.json.tmp"
printf '}}\n' >> "$OUT_DIR/fleet.json.tmp"

mv "$OUT_DIR/fleet.json.tmp" "$OUT_DIR/fleet.json"

# ─── History (1 Zeile/min) + Rotation ───
printf '{"t":"%s","amp":1,"amd1":%s,"amd2":%s,"ubugrill":%s,"pi5":%s,"lubu":%s,"dgx":%s}\n' \
  "$NOW" "$AMD1_OK" "$AMD2_OK" "$GRILL_OK" "$PI5_OK" "$LUBU_OK" "$DGX_OK" >> "$OUT_DIR/history.jsonl"
tail -n 10080 "$OUT_DIR/history.jsonl" > "$OUT_DIR/history.jsonl.tmp" 2>/dev/null && mv "$OUT_DIR/history.jsonl.tmp" "$OUT_DIR/history.jsonl" || true
