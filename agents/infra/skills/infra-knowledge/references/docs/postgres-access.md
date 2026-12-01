# Databases — Overview

Passwords live in `local/db-creds.env` (gitignored). **Note:** `local/db-creds.env`
does not currently exist on ubugrill — the file is referenced here as the canonical
place for DB passwords, but the actual passwords live in the apps' `.env` files
(see each section). If you create it, keep it gitignored.

---

## amp (ampere-1, 130.61.144.66) — the central prod DB box

> 🎯 **Ausführlicher Guide:** [`docs/dba-skale-dev.md`](./dba-skale-dev.md)

**Postgres 18 on port 5432** (listens `127.0.0.1:5432` only — never exposed directly).
This is the **new amp** (replaces the old Oracle amp). DBs: `kontext` (prod) + `kontext_dev` (dev).

**External access — `dba.skale.dev:443`** (SNI-Routing in nginx stream + TLS-Termination am nginx mit LE-Cert):

```bash
# dba.skale.dev:443 → nginx ssl_preread SNI → TLS-Termination (LE-Cert) → 127.0.0.1:5432 → PG
# ⚠️ libpq sendet nur mit sslnegotiation=direct SNI — sonst HTTP-H-Fehler (Routing greift nicht)
psql "host=dba.skale.dev port=443 dbname=kontext user=kontext sslmode=require sslnegotiation=direct"
psql "host=dba.skale.dev port=443 dbname=kontext_dev user=kontext_dev sslmode=require sslnegotiation=direct"
```

**How it works:** nginx stream block on 443 uses `ssl_preread` to route by SNI:
- `dba.skale.dev` → `127.0.0.1:5443` (TLS-terminating stream server, LE cert) → PG `127.0.0.1:5432`
- anything else → `127.0.0.1:8443` (web: amp.skale.dev → klark0 :3001)

Config: `nginx/amp/stream.d/dba.conf` (nginx.conf has `stream { include /etc/nginx/stream.d/*.conf; }`).
Requires `libnginx-mod-stream` (dynamic module).

**Local access:**
```bash
ssh amp
sudo -u postgres psql -d kontext      # prod
sudo -u postgres psql -d kontext_dev  # dev
```

---

## pi5 (pind.mooo.com:2226) — the vector/klark.one DB box

**Postgres 17 on port 9043** (listens `0.0.0.0:9043`). Databases on pi5:
`firmenbuch`, `klark0` (klark.one app), `kontext`, `rax`, `rekt`, `postgres`.

**pg_hba (external access rules, port 9043):**
| user | external allowed |
|------|------------------|
| `klark0` | ✅ from anywhere (0.0.0.0/0) |
| `rax` | ✅ from anywhere (0.0.0.0/0) |
| `firmenbuch` | ✅ only from amd1 IP (138.2.179.13/32) + LAN |
| `kontext` | ❌ local only (ssh pi5) |

### Local access (simplest)
```bash
ssh pi5                              # = pind.mooo.com:2226 (User pi, Key pi5key)
sudo -u postgres psql -d <db>      # db: klark0 | rax | firmenbuch | kontext | rekt
```
**Note:** pi5 is reached via **`pind.mooo.com:2226`** (SSH). `rokkasa.com` is the **WEB**
path (Cloudflare-Worker → pi5), NOT an SSH host — do not try `ssh rokkasa`.

### External access — Path 1: pind (direct, no tunnel)
```bash
# Straight to pi5's PG through the router port-forward. Port 9043 is open on the router.
PGPASSWORD=<see app .env> psql -h pind.mooo.com -p 9043 -U klark0 -d klark0
```

### External access — Path 2: amd1 tunnel (reverse SSH via amd1)
```bash
# pi5 runs autossh: reverse tunnel pi5:9043 → amd1:15432
#   autossh -R 0.0.0.0:15432:localhost:9043 ubuntu@amd1.mooo.com  (user: pi)
PGPASSWORD=<see app .env> psql -h amd1.mooo.com -p 15432 -U rax -d rax
```

**How it works:** systemd service `postgres-tunnel.service` on pi5 (user `pi`) runs
`autossh -R 0.0.0.0:15432:localhost:9043 ubuntu@amd1.mooo.com`. Survives reboots.

> **Both paths reach the SAME pi5 PG.** `pind.mooo.com:9043` = direct router forward;
> `amd1.mooo.com:15432` = reverse SSH tunnel via amd1.

### Databases on pi5

**klark0 — klark.one app DB**
- klark.one (2nd instance) runs **on pi5** (pm2 "klark0", port 3001, local).
- `POSTGRES_URL=postgresql://klark0:***@localhost:9043/klark0` (from pi5's `klark0-main/.env.local`).

**rax — Vector DB (pgvector)**
- Extensions: pgvector, pg_trgm. Used for embeddings.

**firmenbuch — Austrian accounting codes (ÖNACE)**
- Externally only from amd1 IP (138.2.179.13/32) per pg_hba.

**redis — arq job queue**
```bash
ssh pi5
redis-cli
```
Local only (6379). Used by the Robotni ARQ job scheduler.

---

## ubugrill — the klark0-dev box

**Postgres on port 5432.** ubugrill is the **dev machine for klark0** (ad-hoc `pnpm dev`,
amp-Muster: an wenn gearbeitet wird, sonst 502). See `machines/ubugrill.md` § klark0-dev.

| | |
|---|---|
| **Checkout** | `~/code/kontext.one/klark0` (Metarepo-Layout, Branch `dev`) |
| **URL** | **https://grill.skale.dev** (CF → nginx → `:3000`; dev aus = 502) |
| **DB** | `amp.skale.dev:15432/kontext_dev` (**auf amp**, leer frisch) |
| **Backend (Worker)** | pi5 via `https://rokkasa.com/rob/api` |
| **Dateisystem** | `https://rokkasa.com/dufs` |

- Local Postgres on 5432 (as needed for dev); the app's DB is on **amp** (`kontext_dev`).
- Access from the app: `POSTGRES_URL=postgresql://kontext_dev:***@127.0.0.1:5432/kontext_dev` (local) or via amp tunnel.

---

## Quick Reference (current)

| DB | Host | Port | External via | Connection string |
|----|------|------|-------------|-------------------|
| **kontext** (amp, prod) | dba.skale.dev | 443 | SNI + TLS (nginx) | `psql "host=dba.skale.dev port=443 dbname=kontext user=kontext sslmode=require sslnegotiation=direct"` |
| **kontext_dev** (amp, dev) | dba.skale.dev | 443 | SNI + TLS (nginx) | `psql "host=dba.skale.dev port=443 dbname=kontext_dev user=kontext_dev sslmode=require sslnegotiation=direct"` |
| **klark0** (pi5, klark.one) | pind.mooo.com | 9043 | **direct** router forward | `psql -h pind.mooo.com -p 9043 -U klark0 -d klark0` |
| **rax** (pi5) | amd1.mooo.com | 15432 | autossh tunnel pi5→amd1 | `psql -h amd1.mooo.com -p 15432 -U rax -d rax` |
| **firmenbuch** (pi5) | amd1.mooo.com | 15432 | autossh tunnel (amd1 IP only) | `psql -h amd1.mooo.com -p 15432 -U firmenbuch -d firmenbuch` |
| **klark0** (pi5) | pi5 | 9043 | local only (LAN) | `ssh pi5 && sudo -u postgres psql -d klark0` |
| **redis** (pi5) | pi5 | 6379 | local only | `ssh pi5 && redis-cli` |

---

## History (old amp — decommissioned 2026-08)

The old amp (`amp1.mooo.com`, 130.61.130.149) used to host the kontext.one app DB
with external access via **nginx SNI** on `db.kontext.one:443` → `localhost:15432` → PG.
That box is decommissioned; the new amp (ampere-1) has its own PG18 and the setup is
in progress. The `db.kontext.one:443`-as-DB path no longer applies — port 443 on amd
is nginx HTTP; the live DB access is **`dba.skale.dev:443`** (amp) + **port 15432** tunnel (pi5).
