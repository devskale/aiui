# amd1

**Discovered:** 2026-03-05
**Updated:** 2026-11-17

```
login: ssh amd
ssh: amd.skale.dev
hostname: amd-1
ext: amd1.mooo.com  (HTTPS services — nginx/Let's Encrypt/syncthing GUI still bind this)
os: Ubuntu 25.10 (Oracle Cloud)
kernel: 7.0.0-1009-oracle (x86_64)  # activated by 2026-08-16 reboot (was 6.17.0-1006)
cpu: AMD EPYC 7551 (2 vCPU) @2.0GHz
ram: 951MB
swap: 2.5G total (2G /swapfile + 476M zram0)  # file upsized 1G→2G 2026-08-16
disk: 45GB (72% used)
nginx: v1.28.0
health: https://amd.skale.dev/health
```

## Services

| service | port | url | desc |
|---------|------|-----|------|
| nginx | 443/80 | https://amd1.mooo.com | reverse proxy, SSL (Let's Encrypt) |
| **uniinfer** | 8124 | https://uniinfer.skale.dev/v1 | **Unified LLM API — most valuable service; OOM-protected (-400), MemoryMax 350M** |
| **syncthing** | 8384 | /syncthing/ | **Syncthing hub — most valuable service; OOM-protected (-400), MemoryMax 450M** |
| fastapi | 8001 | /api/ | DDG search, URL fetch (w3m/lynx), PDF→MD, translate (sacrificial: OOM +300, MemoryMax 250M) |
| earlyoom | — | — | OOM guard: SIGTERM ≤20% mem & ≤15% swap, SIGKILL ≤10%; prefers gunicorn/node, avoids sshd/systemd/nginx/syncthing/uniioai |
| fail2ban | — | — | brute-force protection |
| health-gen | — | /health | systemd timer, regenerates `/var/lib/health/health.json` every 60s |
| ~~robotni-api~~ | 5555 | /rob/dashboard/ | ARQ background job scheduler — **disabled** |
| **PG tunnel** | 15432 | — | **pi5 Postgres reverse tunnel (autossh, from pi5)** |
| **dgx-serving** | — | mesh | **uniinfer dgx-Instance (hab, credgoo `dgxp`) fährt DIREKT übers Rayfish-Mesh** — `provider_instances.json` pinnt `http://[232:bc06:dc5f:a6e5:235d:7c0d:7cf9:2e9b]:3001/v1` (vLLM auf dgx). Der frühere hab-relay (:18020, pi5-d3relay) ist tot/obsolet. dgx→amd **öffentliches** :22 bleibt ISP-DPI-blockiert (2026-10-19/11-12/**11-17** bestätigt: TCP+Banner ok, Kex stirbt) — Mesh ist der kanonische Pfad, kein SSH von dgx nötig. Details: [`rayfish-mesh.md`](../docs/rayfish-mesh.md) |
| **rayfish** | — | mesh | Peer `amd-1` seit 2026-10-19 (`ray daemon`, rayfish0 + MTU-1280-Drop-in); Datenpfad seit 2026-11-12 stabil (netwatch-Fix, diag-Build `7abb2db`) |

## Removed (2026-08-16 slimming)

| service | fate |
|---------|------|
| dufs (WebDAV :5000→:5001) | **uninstalled** (binary + unit + nginx block); data kept at `/home/ubuntu/code/dufs/` |
| memcached | disabled + masked (was idle, 0 items) |
| postfix | inactive/disabled (was already off) |
| redis | never reinstalled (docs were stale) |
| brave/cups/gnome-42/gtk-common-themes snaps | removed |
| ModemManager, rpcbind, udisks2, iscsid | disabled + masked |

## Incident 2026-09-30: nginx dead — DNS-Blick beim Boot + legacy vhost (lubu.skale.dev dunkel)

**Symptom:** `https://lubu.skale.dev/*` (und alles andere hinter amd1-nginx:
amd.skale.dev/health, APIs, searxng-Pfad) tot — 443 Connection refused.
Das Memo zum aiui-Ausfall verdächtigte fälschlich einen stale DNS-Record
(„138.2.179.13 antwortet nichts, Relay weg") — die IP ist amd1 **selbst**,
der Record war korrekt.

**Root Cause (voll aufgeklärt):** unattended-upgrades installierte 04:32 das
openssl/libssl3t64-security-update → alle libssl-abhängigen dienste wurden im
selben atemzug neu gestartet: `systemd-resolved` (04:32:55) **und** nginx
(dpkg-restart, ebenfalls 04:32:55). nginx-ExecStartPre (`nginx -t`) musste
dabei `pind.mooo.com` auflösen — statischer upstream im legacy
`sites-enabled/skale.dev:6` (auf amd1 seit dem amd2-umzug unerreichbar,
skale.dev-DNS zeigt auf amd2) — resolved war aber genau da mid-restart →
`host not found in upstream` → start failed, systemd ohne retry → 3 h 24 min
dunkel. (Davor: certbot 04:02–04:03, deploy-hook `99-webinoly-deploy` =
`systemctl restart nginx` — 2 restarts, harmlos, DNS war noch da.)

**Fix (2026-09-30):**
1. legacy `sites-enabled/skale.dev` → `sites-available/skale.dev.disabled-legacy-20260930`
   (Kopie: `nginx/amd1/skale.dev.disabled-legacy-20260930`)
2. `nginx.service.d/restart.conf`: `Restart=on-failure` + `RestartSec=10s`
   (self-heal bei transienten Boot-Fehlern)
3. Der `lubu.skale.dev`-vhost war da schon DNS-resilient (resolver +
   `$upstream`-Variablen, 2026-09-30 auf der Box umgestellt; Mirror im Repo
   nachgezogen).

**Lesson:** keine statischen DDNS-hostnames in `proxy_pass` — immer
`resolver` + Variable (Merkregel: nginx löst statische Upstreams beim Start
auf, nicht bei Request). skale.dev/aiui lief derweil weiter (amd2,
unabhängiger Weg).

## Incident 2026-09-29: Host-Netzwerk-Wedge („No route to host" für eine Source-IP)

**Symptom:** amd-1 von zuhause (178.112.7.178) 15 h lang komplett unreachable (SSH + Syncthing:
0 Verbindungsversuche im Journal), während Bots/Scanner bis zum Reset problemlos ankamen und
gunicorn weiter Traffic servierte. **OS die ganze Zeit gesund** (kein OOM-Kill, Disk 42%,
kein Conntrack-Overflow, keine fail2ban-Bans, UFW offen).

**Beweis:** `sshd: Read error from remote host 178.112.7.178: No route to host` (Sep 28 17:00,
serverseitig, für eine etablierte Session) — danach 0 Pakete mehr von dieser IP.

**Fix:** `oci compute instance action --instance-id <ocid> --action RESET` (08:06) → 60 s
später wieder alles da. Ursache: OCI-Host-/VNIC-Netzwerk-Wedge, nicht OS-seitig.

**Einordnung:** Bekannte Problemklasse auf Free-Tier-Micros (E2.1.Micro): CPU-Steal auf
oversubscribed Hosts + Host-Netzwerk-Wedges (Quellen: roksblog.de Feb 2026, Oracle-Forum
2022, Oracle „Diagnostic Reboot"-Doku). Steal-Time aktuell 7.4% bei Idle.

**Reboot-Rezept (CLI, von jMacAir):**
```
source ~/code/non-sense/oci/oci-env.sh
oci compute instance action --instance-id ocid1.instance.oc1.eu-frankfurt-1.antheljt25qqvlicsk5rabi64zhter73btqiny2zz7u4phcjm6ff7ba3kuja --action RESET
```
**Monitoring:** seither via Fleet-Dashboard → https://amp.skale.dev/dashboard (Checks 60 s,
erkennt DOWN inkl. down-since).

## Incident 2026-08-16: OOM death spiral

unattended-upgrades (daily apt + kernel push) at 15:10 exhausted the 951MB RAM + 1.5G swap →
kernel OOM-killer cascade over 38 min killed syncthing (15:21), then nginx, sshd,
**systemd-networkd, systemd-resolved** (15:43–15:48) → box became unreachable-in-userspace
(TCP accepted by kernel, no banner/TLS answer) until console reboot 15:52.
Correlation: this is also what **flipped lubu.skale.dev dark** (amd1 terminates its TLS).

## Hardening (2026-08-16, post-incident)

- **OOM triage** via systemd drop-ins (`/etc/systemd/system/<svc>.service.d/oom.conf`):
  networkd/resolved/ssh `-900`, nginx `-500`, syncthing & uniioai `-400`, fastapi `+300`
- **MemoryMax caps**: syncthing 450M, uniioai 350M, fastapi 250M
- **earlyoom** tuned (`/etc/default/earlyoom`): kill thresholds 20/15%, prefer gunicorn/node
- **Swap** 1G → 2G file (+zram = 2.5G total)
- **Update windows moved to night**: apt-daily 04:00, apt-daily-upgrade 04:30
  (drop-ins in `/etc/systemd/system/apt-daily*.timer.d/schedule.conf`),
  snap refresh 04:30–05:30 (`snap set system refresh.timer`)

## Static Sites

| path | url |
|------|-----|
| /var/www/derchat | /derchat (htpasswd) |
| /var/www/wetter | /wetter |

## Code

```
/home/ubuntu/code/
├── web_apis/       # fastapi (8001)
├── python-utils/   # robotni_arq
├── dufs/           # REMOVED service — data archive only
├── llmapi/         # LLM API
└── inference_hub/  # inference
```

## Configs

- nginx: `/etc/nginx/sites-enabled/amd1.mooo.com` — `server_name amd1.mooo.com amd.skale.dev`; dufs `:5000` block removed 2026-08-16; `include snippets/health.conf` in the 443 block. Repo copy: [`../nginx/amd1/amd1.mooo.com`](../nginx/amd1/amd1.mooo.com)
- nginx snippet: `/etc/nginx/snippets/health.conf` → serves `/var/lib/health/health.json` at `/health` (repo: [`../nginx/amd1/health.conf`](../nginx/amd1/health.conf))
- health-gen: `/usr/local/bin/health-gen.sh` + `health-gen.{service,timer}` (repo: [`../services/health-gen.sh`](../services/health-gen.sh), [`../systemd/health-gen.units`](../systemd/health-gen.units))
- SSL: Let's Encrypt — `amd1.mooo.com` cert also covers `amd.skale.dev` (SAN, same vhost, since 2026-07-31); separate `uniinfer.skale.dev` cert
- SSH: `GatewayPorts yes` in `/etc/ssh/sshd_config` (for reverse tunnel)
- Syncthing: `~/.local/state/syncthing/config.xml` (user: ubuntu, web: https://amd1.mooo.com/syncthing/)
- Backups of old nginx configs: `/etc/nginx/backups/` (bak-dufs, bak-oauth etc. — NOT in sites-enabled)
