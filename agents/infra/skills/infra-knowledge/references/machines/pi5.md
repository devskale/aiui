# pi5

**Discovered:** 2026-03-05

```
login: ssh pi5  (= pind.mooo.com:2226, User pi, Key pi5key)
hostname: pi5-16g
ext: pind.mooo.com:2226  (SSH) · rokkasa.com  (WEB via Cloudflare, NOT SSH)
os: Raspberry Pi OS (Debian)
cpu: Cortex-A76 (4 cores, aarch64)
ram: 16GB
disk: 917GB NVMe (5% used)
```

## Role

Home server. Public-facing via Cloudflare Worker (`rokkasa.com` → `pind.mooo.com:2284` → pi5). Runs Immich photo gallery, DUFS file server, and Docker workloads.

## Reaching pi5 (SSH vs WEB — don't confuse)

| purpose | how | works? |
|---------|-----|--------|
| **SSH login** | `ssh pi5` = `pind.mooo.com:2226` (User pi, Key pi5key) | ✅ |
| SSH via rokkasa | `ssh pi@rokkasa.com:2226` | ❌ rokkasa:2226 is closed (rokkasa is NOT an SSH host) |
| **WEB/HTTPS** | `https://rokkasa.com/…` → Cloudflare Worker → `pind.mooo.com:2284` → nginx | ✅ |

- `pind.mooo.com` = die Home-Public-IP (**dynamisch**, A1-Zwangstrennung) — used for **SSH (:2226)** and the **DB reverse tunnel (:2284)**. 2026-10-30: 194.96.243.91 (nur Beispiel — per `dig` aktuell prüfen).
- `rokkasa.com` = **Cloudflare** (2606:4700:…), edge-terminated → Worker → pi5. Web only, no SSH.
- ✅ **`pi5.skale.dev` ist wieder sicher** (Fix 2026-10-30): CNAME bei all-inkl zeigt jetzt
  direkt auf `pind.mooo.com.` und folgt damit dem DDNS. **Vorfall:** davor CNAME → `lubudyn.skale.dev`
  (DDNS seit 2026-10-13 tot) — nach der A1-Zwangstrennung 2026-10-30 zeigte der Name ~7 h auf die
  alte Home-IP, amps crawl-blob-shipper (`BLOB_ARCHIVE_DSN`) lief rot bis der DSN auf pind gestellt
  wurde. `lubudyn.skale.dev` bleibt STALE (alte IP) — **lubudyn nie direkt verwenden**. Hinweis:
  Caching-Resolver (Oracle VCN 169.254.169.254) servierten nach dem Umzug noch ~1 h die alte Kette —
  amps Shipper-DSN bleibt trotzdem auf `pind.mooo.com:9043` (direkt, ohne CNAME-Hop;
  Backup `/etc/firmenindex/env.bak-20261030-dns`).
- There is **no `pind`/`rokkasa` ssh alias** in `~/.ssh/config` — only `pi5` (→ pind.mooo.com:2226).

## Services

| service | port | path | desc |
|---------|------|------|------|
| nginx | 80, 2284 | — | reverse proxy. ⚠️ external `:2284` actually lands on the **port-80** server block, not 2284 (see [`../nginx/rokkasa-unified.md`](../nginx/rokkasa-unified.md) footshoots) |
| **Postgres 17** | **9043** | — | **pgvector 0.8.0 + pg_trgm — rax (vector DB), klark0, `rekt` DBs** |
| immich | 2283 | /photos | photo/video manager (Docker) — currently down |
| dufs | 5001 | /dufs/ | WebDAV file server (auth required) |
| scpari | 3000 | /scpari/ | SCPari demo (Next.js, pm2) |
| **rekt-web** | **8080** | **/rekt/** | **Polymarket BTC data viewer (systemd)** |
| **rekt-receiver** | — | — | **captures odds+spot → Postgres `rekt` db (systemd, `Restart=always`)** |
| redis | 6379 | localhost | key-value store |
| postgres-tunnel | systemd | — | autossh reverse tunnel → amd1:15432 (survives reboots) |
| ~~d3relay-dgx~~ | systemd | — | **ENTFERNT 2026-11-12** (disable --now; Operator: pi5 raus aus dem Serving-Pfad). War: autossh `-L` :18021 → dgx:3001 (mesh-ssh) |
| ~~d3relay-amd~~ | systemd | — | **ENTFERNT 2026-11-12** (disable --now). War: autossh `-R` amd:18020 → lokal :18021. Nachfolge-Transport amd↔dgx: siehe `docs/rayfish-edges-and-hard-wins.md` 2026-11-12 |

## Docker Containers

| container | image | desc |
|-----------|-------|------|
| immich_server | immich-server:v2 | main app (currently down) |
| immich_machine_learning | immich-machine-learning:v2 | ML features (currently down) |
| immich_postgres | postgres:14-vectorchord0 | Immich DB (currently down, separate from native PG) |
| immich_redis | valkey:9 | cache (currently down) |

## Native Postgres (always on)

| db | user | desc |
|----|------|------|
| rax | rax | Vector DB (pgvector 0.8.0), 42 embeddings, external via amd1 tunnel |
| klark0 | klark0 | App data, external via amd1 tunnel |

Port 9043, config: `/etc/postgresql/17/main/postgresql.conf`

**External access — TWO paths (both verified 2026-09-21):**

| path | endpoint | route |
|------|----------|-------|
| **pind (direct)** | `pind.mooo.com:9043` | Home-NAT port-forward straight to pi5 PG (9043 open on router) |
| **skale.dev (tunnel)** | `amd.skale.dev:15432` / `db.kontext.one:15432` | amd ← reverse-SSH-tunnel ← pi5:9043 |

```bash
# Path 1 — direct via pind
psql -h pind.mooo.com -p 9043 -U klark0 -d klark0
# Path 2 — tunnel via amd (skale.dev / db.kontext.one)
psql -h amd.skale.dev -p 15432 -U klark0 -d klark0
```
See `../docs/postgres-access.md` for details.

## Nginx Routes

> ⚠️ Routes live in `/etc/nginx/sites-enabled/default` which has **two** server
> blocks (port 80 + port 2284). New public routes must be added to **both**, or
> they 404 externally. Full write-up + diagnosis technique:
> [`../nginx/rokkasa-unified.md`](../nginx/rokkasa-unified.md)

| path | target | desc |
|------|--------|------|
| / | /var/www/html | static landing |
| /photos, /api/ | localhost:2283 | Immich |
| /rob/dashboard/ | localhost:5555 | Robotni UI |
| /dufs/ | localhost:5001 | DUFS file server |
| /scpari | localhost:3000 | SCPari demo |
| /rekt/ | localhost:8080 | rekt BTC viewer (also a systemd service: rekt-web) |

## Public Access

```
rokkasa.com → Cloudflare Worker (rokkasa2pind) → pind.mooo.com:2284 → nginx
```

| url | service |
|-----|---------|
| https://rokkasa.com/ | landing page |
| https://rokkasa.com/photos | Immich |
| https://rokkasa.com/dufs/ | DUFS (auth) |

## SMB Mounts (from lubu)

pi5 does **not** run Syncthing. It gets `skaleshare` via CIFS/SMB from lubu.

| mount | source | local path |
|-------|--------|-----------|
| skaleshare | `//lubuntu.local/skaleshare` | `/home/pi/code/skaleshare` |
| handoffs | `//lubuntu.local/skaleshare/handoffs` | `/home/pi/code/handoffs` |

Configured in `/etc/fstab` (credentials in `~/.smb/credentials`, `_netdev` ensures reboots wait for network).

## Code

```
/home/pi/code/
├── immich-app/       # Immich config
├── skaleshare/       # ← SMB mount from lubu (Syncthing leaf)
├── handoffs/         # ← SMB mount from lubu
├── python-utils/     # robotni_arq
├── web_apis/         # API code
├── dufs/             # WebDAV files
├── klark0/           # synced files
├── skale-skills/     # skills
└── uart/             # UART projects

/home/pi/apps/
└── scpari/           # SCPari demo (Next.js, pm2)
```

## Hardware

- Raspberry Pi 5 (16GB RAM)
- 1TB NVMe SSD
- Argon ONE case (fan control)

## Notes

- Immich also proxied externally via amd2 (`tommmi.com/photos`)
- Bidirectional SSH with amd1 (keys exchanged)
- Postgres tunnel service: `/etc/systemd/system/postgres-tunnel.service`
- **skaleshare**: pi5 gets it via SMB from lubu (Syncthing leaf). See [`../docs/syncthings.md`](../docs/syncthings.md) for the full chain amd1 → lubu → pi5.

## Rayfish-Mesh (2026-10-05 → 2026-11-12 entfernt)

**pi5 ist seit 2026-11-12 NICHT mehr im Mesh** (Operator-Entscheidung: pi5 raus aus
Mesh + Serving; `sudo systemctl disable --now rayfish.service`, Interface weg):

- War: 4. Member im Netz `brave-bolt-seal`, Mesh-IPv6
  `2b3:6bee:fc25:d683:ae5:bcb7:4d0c:b7d7`, Ray-Hostname `pi5`
- Binary + Config bleiben installiert (`/usr/local/bin/ray`, MTU-Drop-in) —
  Rejoin via heal-key möglich: `ray join $(cat ~/.config/rayfish/heal-key.brave-bolt-seal)`
