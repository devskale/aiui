# amp

**Discovered:** 2026-09-20 (Neues OCI-Fleet-Mitglied)
**Updated:** 2026-09-20

> ⚠️ **Hinweis:** Der Alias `amp` zeigt seit 2026-09-20 auf die neue Instanz `ampere-1`
> (2 OCPU/12 GB, PostgreSQL). Die **alte** `amp`-Instanz (Ollama/kontext.one, 4 OCPU/24 GB,
> IP 130.61.130.149) ist 2026-09 nicht mehr erreichbar (Port 22 timeout) — Doku siehe
> [amp-old.md](amp-old.md), SSH-Alias `amp-old`.

```
login: ssh amp
ssh: 130.61.144.66 (public) / 10.0.0.198 (private)
hostname: ampere-1
os: Ubuntu 26.04.1 LTS (Oracle Cloud - Ampere ARM64)
kernel: 6.17.0-1020-oracle (aarch64)
cpu: 2x Neoverse-N1 (Ampere Altra, ARM64)
ram: 11 GiB (12 GB)
disk: / 45G (7% used) + /mnt/db 49G (1% used)
region: eu-frankfurt-1, AD-1
shape: VM.Standard.A1.Flex (2 OCPU/12 GB, Always Free)
```

## Services

| service | port | desc |
|---------|------|------|
| ssh | 22 | SSH (User ubuntu) |
| **http** | 80 | offen (von außen erreichbar) |
| **https** | 443/8443 | SNI-Router (443) → Web-Vhosts (8443); Details `stream.d/dba.conf` |
| **fleet-dashboard** | 443 | **https://amp.skale.dev/dashboard** — Fleet-Monitor amp/amd1/amd2, Checks 60 s (`fleet-gen.timer`), `/fleet.json` + `/dashboard/` in Site `amp.skale.dev`; Quelle: `~/configs/services/{fleet-gen.*,dashboard/}` (2026-09-29) |
| **postgresql** | 5432 (localhost) | PostgreSQL 18, Cluster `main` — DBs `kontext` (prod) + `kontext_dev` (dev) |
| **klark0** (Next.js) | 3001 | kontext.one App, pm2 `klark0`, build-from-code → https://amp.skale.dev |
| **findex-web** (Next.js, systemd --user) | 3003 | findex-STAGING (kontext.one/firmenindex, noindex) — deploy-vorfenster, FIRMENINDEX_API=skale.dev |
| **findex-prod-web** (Next.js, systemd --user) | 3004 | findex-PROD (skale.dev/firmenindex, FINDEX_INDEX=1 → index,follow) — flip 2026-10-02; OCI-SL 3004 für amd2 offen |
| **redis** | 6379 (localhost) | key-value store |
| **syncthing** | 8384 (localhost) | GUI via `ssh -L 8384:127.0.0.1:8384 amp`; Leaf — skaleshare vom amd1-Hub (2026-09-29) |

## Nginx Sites

| domain | port | target | desc |
|--------|------|--------|------|
| amp.skale.dev | 443 | localhost:3001 | klark0 App (live); + `/dashboard` Fleet-Monitor |

## Code

```
/home/ubuntu/code/
├── kontext.one/     # Metarepo (k.sh, scripts/klark0-live.sh, repos.yml, local/ gitignored)
├── klark0-main/     # klark0 (main) checkout, pm2 klark0 :3001
├── skaleshare/      # Syncthing leaf (skaleshare vom amd1-Hub)
└── configs/         # dieses Repo
```
| **syncthing** | 8384 (localhost) | GUI via `ssh -L 8384:127.0.0.1:8384 amp`; Leaf — skaleshare vom amd1-Hub (2026-09-29) |

## Firewall (iptables) — Stand 2026-09-21

Ports 80/443 sind von außen erreichbar (getestet: `nc` → succeeded).

**Root Cause (2026-09-21):** iptables-INPUT-Kette war **4-fach dupliziert** durch ein
fehlgeschlagenes Firewall-Setup. Die `ACCEPT dpt:80/443`-Regeln standen **hinter**
mehreren `REJECT all`-Regeln → toter Code, jede eingehende Verbindung wurde abgelehnt.

**Fix:** INPUT-Kette bereinigt, sauber neu aufgebaut + persistiert via
`netfilter-persistent save` (`/etc/iptables/rules.v4` = 7 Regeln).

```
ACCEPT related,established
ACCEPT icmp
ACCEPT lo
ACCEPT tcp dpt:22
ACCEPT tcp dpt:80
ACCEPT tcp dpt:443
REJECT all (Fallback)
```

**Hinweise:**
- Kein UFW installiert (im Gegensatz zu amd) — nur rohe iptables
- Kein OCI-Security-List-Problem (die war schon offen); Problem war rein instanz-lokal
- `netfilter-persistent reload` dupliziert Regeln (lädt ohne Flush) → nicht manuell nutzen;
  echter Reboot lädt frische Kette sauber
- Details/Learnings: `~/code/non-sense/oci/NOTES.md`
- **DB extern:** `dba.skale.dev:443` (SNI-Routing, TLS-Termination am nginx) — live.
  - `psql "host=dba.skale.dev port=443 dbname=kontext user=kontext sslmode=require sslnegotiation=direct"`
  - **Wichtig:** `sslnegotiation=direct` nötig — libpq sendet sonst kein SNI (SNI-Routing würde fehlschlagen → HTTP-H-Fehler).
  - Config: `nginx/amp/stream.d/dba.conf`; PG bleibt auf `127.0.0.1:5432` (kein 0.0.0.0-Expose).
- DB-Creds + Secrets gitignored in `~/code/kontext.one/local/` (`db-creds.env`, `auth-secrets.env`).
- Tooling unter `~/.local/share/pi-node/node-v22.23.2-linux-arm64/bin` (node 22, pnpm 11, pm2 7).
- **Migration:** ubugrill prod `kontext` → amp `kontext` (1 User/Team) — offen.
- **Benennung (2026-09-29):** Diese Instanz heißt konsistent **amp** (alter Arbeitsname
  „amp-new“ verworfen); die alte Instanz ist **amp-old** (`machines/amp-old.md`,
  `nginx/amp-old/`). Hostname bleibt `ampere-1`.
- **Syncthing braucht hier KEINE 22000-INPUT-Regel:** INPUT policy ist ACCEPT;
  zum Hub läuft die Verbindung outbound-QUIC über die private VCN-IP
  (10.0.0.198 → 10.0.0.225). Der bash-`/dev/tcp`-Test gegen 22000 schlägt fehl
  (nur TCP, siehe docs/syncthings.md footgun #7) — Red Herring.

## Syncthing (2026-09-29)

Neu aufgesetzt nach `docs/syncthings.md` Setup-Playbook (decoupled, Rest-API-Pairing):

```
device-id: 3O7W26J-7ZT6T27-66ZSLQ7-GLSQ2FW-CGQAHVX-FOV6F7P-Z5TDBGN-RDMZJQA
binary:    /usr/local/bin/syncthing  (v2.1.2 tarball, apt-unkopiert)
unit:      /etc/systemd/system/syncthing@.service → systemctl enable --now syncthing@ubuntu
config:    ~/.local/state/syncthing/  (GUI 127.0.0.1:8384, tls=false, autoUpgradeIntervalH=0)
folder:    skaleshare → /home/ubuntu/code/skaleshare (sendreceive, Hub: amd1 NC2XMOJ)
GUI:       ssh -L 8384:127.0.0.1:8384 amp  → http://localhost:8384
```

- Initial sync: 7338 Dateien / 1,2 GB in ~3 min (QUIC, private IP, LAN-Prio)
- Kein nginx-/syncthing/ -Vhost — GUI ist absichtlich loopback-only
- Upgrade = tarball swap an `/usr/local/bin/syncthing` (footgun #13)

## PostgreSQL

- **Version:** 16.15 (Ubuntu 24.04, aarch64)
- **Cluster:** `main`, Port 5432, nur localhost
- **Datenverzeichnis:** `/mnt/db/pgdata/main` (auf separatem 50 GB Block-Volume)
- **Symlink:** `/var/lib/postgresql/16/main` → `/mnt/db/pgdata/main`
- **Zugriff:** `sudo -u postgres psql`
- **Log:** `/var/log/postgresql/postgresql-16-main.log`

## Storage

| Mount | Device | Size | Zweck |
|-------|--------|------|-------|
| `/` | /dev/sda1 (Boot) | 45 GB | System |
| `/mnt/db` | /dev/sdb1 (Block-Volume `ampere-db`) | 49 GB | PostgreSQL-Daten |

- Block-Volume `ampere-db`: 50 GB, AD-1, paravirtualized attached
- Mount per **UUID** in `/etc/fstab` (`c4e1d4d5-68ee-4770-a5ce-7c88a9a88e28`, `defaults,noatime`)

## Config / Tooling

- `~/configs` (git clone `devskale/configs`) — Shell-Banner (`skalerc`) aktiv in `.bashrc`
- GitHub-Deploy-Key `~/.ssh/id_ed25519` („ampere-1-github“) für `devskale/configs`
- `~/.pi/agent/` — pi-Agent-Config (models.json + auth.json bereitgelegt)

## Pi-Agent (pi) — Stand 2026-09-20

> ⚠️ **pi ist auf amp NICHT installiert** (`pi: command not found`).
> Die Config-Dateien liegen bereit, aber ohne pi-Binary + Modell-Store-Sync
> sind die Modelle noch nicht nutzbar.

| Datei | Status | Inhalt |
|---|---|---|
| `~/.pi/agent/models.json` | ✅ kopiert (vom Mac) | alle Provider: unii, zai, tu, dgxp, opencode, zen.fg (78 unii-Modelle) |
| `~/.pi/agent/auth.json` | ✅ tu+unii ergänzt | Provider: zai, **tu**, **unii** (api_key) |
| `~/.pi/agent/models-store.json` | ⚠️ nur zai | aktives Modell-Store — muss mit models.json synchronisiert werden |
| `~/.pi/agent/settings.json` | — | defaultProvider zai, defaultModel glm-5.3 |

**unii@tu-Modelle** (über unii-Provider, baseUrl `https://uniinfer.skale.dev/v1`):
- `tu@deepseek-v4-flash-284b`
- `tu@qwen-3.5-397b`
- `tu@qwen-3.6-35b`
- `tu@qwen-3.6-35b-vllm`

**tu-Provider:** baseUrl `https://aqueduct.ai.datalab.tuwien.ac.at/v1` (3 Modelle)

## SSH-Verbindungen (Stand 2026-09-20)

Gegenseitiger Login mit `ubugrill` eingerichtet (beide Richtungen getestet OK):

| Richtung | Befehl | Route | Auth |
|---|---|---|---|
| **ubugrill → amp** | `ssh amp` | direkt (130.61.144.66) | `ubugrill@devskale`-Key in `amp:authorized_keys` |
| **amp → ubugrill** | `ssh ubugrill` | `ProxyJump amd` → `localhost:22001` | `ampere-1-github`-Key in `amd` + `ubugrill:authorized_keys` |

Setup-Details:
- `ubugrill` SSH-config: `amp`-Eintrag IP korrigiert alt → neu (`130.61.130.149` → `130.61.144.66`), Backup `.bak`
- `amp` SSH-config: `ubugrill`-Eintrag via `ProxyJump ubuntu@amd.skale.dev`
- `amp`'s `id_ed25519` bei `amd` autorisiert (Tunnel-Route)
- Keys bleiben jeweils lokal (kein Privatkey-Kopieren)

## Notes

- Oracle Cloud Ampere A1 (ARM64) — Always Free (2 OCPU/12 GB)
- PostgreSQL läuft nativ (nicht Docker)
- Shell-Banner via `skalerc` → `skale_linux.sh` (Linux-Zweig)
- **sudoers-Fix (2026-09-20):** `*`-Wildcards in `/etc/sudoers.d/100-oracle-cloud-agent-users`
  (Oracle Cloud Agent) entfernt → `visudo -c` = parsed OK. Falls Agent-Update die
  Datei überschreibt, Fix erneut anwenden.
