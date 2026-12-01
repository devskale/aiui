# lubu

**Discovered:** 2026-03-05
**Updated:** 2026-08-16 (fleet /health)

```
login: ssh lubu (woodmastr@lubu.skale.dev:2225)
ssh: lubu.skale.dev
hostname: lubuntu
ip: 192.168.0.112
ext: neusiedl.duckdns.org, pind.mooo.com, lubu.skale.dev (A -> 138.2.179.13 = amd, since 2026-08-11)
os: Ubuntu 25.10 (Questing Quokka) — Lubuntu desktop
arch: x86_64
cpu: 4 cores
ram: 3.5GB
swap: 512MB (fully used)
disk: 219GB (/) — 17% used
```

## SSH to other machines

lubu can SSH into the public Oracle Cloud VPSes directly (key-based, no password).

| target | command on lubu | user@host | key |
|--------|-----------------|-----------|-----|
| amd | `ssh amd` | ubuntu@amd.skale.dev | `~/.ssh/amd` (ed25519) |
| amd2 | `ssh amd2` | ubuntu@amd2.skale.dev | `~/.ssh/amd2` (ed25519) |

**amd (2026-08-12):** dedicated key `~/.ssh/amd` generated on lubu; pubkey added to
`ubuntu@amd`'s `~/.ssh/authorized_keys`. Config entry in `~/.ssh/config`:

```
Host amd
    HostName amd.skale.dev
    User ubuntu
    IdentityFile ~/.ssh/amd
    IdentitiesOnly yes
```

**amd2 (2026-08-12):** dedicated key `~/.ssh/amd2` generated on lubu; pubkey added to
`ubuntu@amd2`'s `~/.ssh/authorized_keys`. Config entry in `~/.ssh/config`:

```
Host amd2
    HostName amd2.skale.dev
    User ubuntu
    IdentityFile ~/.ssh/amd2
    IdentitiesOnly yes
```

amd and amd2 are publicly reachable from home (`*.skale.dev:22` open), so no reverse tunnel needed.

### Inbound: ubugrill → lubu (2026-09-16)

ubugrill (grillgasse) SSHes into lubu **directly** — outbound through its 4G
CGNAT to `pind.mooo.com:2225` works, no tunnel involved.

- dedicated key on ubugrill: `~/.ssh/lubu` (ed25519, comment
  `hans@ubugrill->woodmastr@lubu`), pubkey appended to woodmastr's
  `~/.ssh/authorized_keys` here
- ubugrill side `~/.ssh/config`:

```
Host lubu
  HostName pind.mooo.com
  User woodmastr
  Port 2225
  IdentityFile ~/.ssh/lubu
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
```

Validated: `ssh ubugrill 'ssh lubu hostname'` → `lubuntu`.

## Role

Home desktop and **DDNS hub** for the home network: `pind.mooo.com` (FreeDNS),
`neusiedl.duckdns.org` + `booksi.duckdns.org` (DuckDNS, service names). Second home-IP
carrier `mc.tommmi.com` runs on pi5; `lubudyn.skale.dev` (all-inkl) deprecated 2026-10-13
(see DDNS table below). NAS for local network.

## Services

| service | status | port | url | desc |
|---------|--------|------|-----|------|
| nginx | active | 80, 8001, 8002 | https://pind.mooo.com:8002 | reverse proxy v1.28.0 |
| **health** | active | 8001 | /health | Fleet health JSON (`/var/lib/health/health.json`, `health-gen.timer` 60s); lubu.skale.dev/health tests the whole amd1→lubu chain |
| searxng | active | 8080 | https://pind.mooo.com:8002/ | metasearch (htpasswd) |
| syncthing | active | 8384 | https://neusiedl.duckdns.org:8384/ | file sync |
| samba | active | 139/445 | //lubuntu/storage{1,2} | SMB shares |
| docker | — | — | — | not installed |
| node | — | — | — | not installed |
| python3 | ✓ | — | — | Python 3.13.7 |

## Storage

| mount | size | used | purpose |
|-------|------|------|---------|
| / | 219GB | 35GB (17%) | system |
| /srv/storage1 | 458GB | 11GB (3%) | SMB share (woodmastr) |
| /srv/storage2 | 458GB | 19GB (5%) | SMB share (storageusers group) |

## DDNS (cron)

Home-IP carriers (consolidated 2026-10-13: `pind.mooo.com` on lubu + `mc.tommmi.com` on pi5 —
2 machines, 2 providers):

| domain | provider | interval | note |
|--------|----------|----------|------|
| pind.mooo.com | FreeDNS (afraid.org) | every 5 min | **backbone** (SSH `:2225`, Worker, amd-proxy) |
| neusiedl.duckdns.org | DuckDNS (`~/code/freedns/duckdns-update.sh`) | every 5 min | service hostname (app hub `:8001`, Syncthing `:8384`) + TLS |
| booksi.duckdns.org | DuckDNS (`~/code/fg/duckdns/duck.sh`) | every 5 min | booksi service |
| mc.tommmi.com | Cloudflare API | every 5 min | runs on **pi5** (`mc-ddns.timer`, `configs/scripts/mc-ddns.sh`) |
| ~~lubudyn.skale.dev~~ | all-inkl KAS (`~/code/freedns/allinkl-ddns.sh`, user `dyn001f578`) | **deprecated 2026-10-13** (cron commented out) | superseded since 2026-07-31; record goes stale |

## Cron Jobs

```
*/5 * * * *  duckdns-update.sh
*/5 * * * *  freedns afraid.org update
16 22 * * *  acme.sh --cron (SSL certs)
0 2 * * *    snapshot.sh check-schedule
```

## Nginx Sites

| port | domain | target |
|------|--------|--------|
| 80 | pind.mooo.com | default (HTTP) |
| 8001 | neusiedl.duckdns.org | app hub: `/` static page + `/restaurants/`, `/mdsites/` (PocketBase :8090), `/api/` (:8100), `/firmenbuch/api/` (proxy -> amd1), `/pinet/` dashboard (:8081) + WS (:7654) |
| 8002 | pind.mooo.com | SearXNG |
| 8384 | neusiedl.duckdns.org | Syncthing UI |

## SSL / acme.sh

`neusiedl.duckdns.org` (and `booksi.duckdns.org`) TLS via **acme.sh** (`~/.acme.sh/`),
**DNS-01 through the DuckDNS API** (`--dns dns_duckdns`), CA **ZeroSSL** (ECC). neusiedl
installs to `/etc/ssl/certs/neusiedl.crt` + `/etc/ssl/private/neusiedl.key`, reloadcmd
`systemctl reload nginx`. Cron: `16 22 * * * acme.sh --cron`.

**Gotchas (found 2026-07-31, renewing neusiedl):**
- acme.sh did **not** save `DuckDNS_Token` → `--cron` returned `KO` on the
  `_acme-challenge` TXT, so the cert went overdue. The valid token is in
  `~/code/freedns/.env` (`DUCKDNS_TOKEN`); renew with it exported:
  `DuckDNS_Token=… acme.sh --renew -d neusiedl.duckdns.org --force`.
- `/etc/ssl/` is **root-owned** → `--install-cert` must run as root with
  `--home /home/woodmastr/.acme.sh` (else `Keine Berechtigung`). The woodmastr `--cron`
  can't install/reload on its own.
- **TODO (durability):** make `--cron` work end-to-end — persist the token
  (`SAVED_DuckDNS_Token` in the conf, or source `.env`) and run install/reload as root
  (sudo cron, or chown the cert files + sudoers NOPASSWD for `systemctl reload nginx`).
  Until then, **renew manually every ~80 days** as above.

**Cleanup (2026-07-31):** the `default` vhost was double-listening `:8001 ssl` with an
**expired** cert (`neusiedl.duckdns.org.crt`, notAfter May 8). Stripped `default` to
`:80`-only; `:8001 ssl` now lives solely on the `neusiedl` vhost (valid cert); deleted the
expired `neusiedl.duckdns.org.{crt,key}`. Backup: `/etc/nginx/default.bak-20260731`.

**lubu.skale.dev (2026-08-11):** now resolves to **amd (A 138.2.179.13)** — set at all-inkl KAS.
**amd** terminates TLS (`Let's Encrypt` certbot, HTTP-01, auto-renew) and reverse-proxies to
lubu's Arsenal/apps hub: `https://pind.mooo.com:8001`. So `https://lubu.skale.dev` (no port)
→ lubuntu website. Config: [`../nginx/amd1/lubu.skale.dev`](../nginx/amd1/lubu.skale.dev).

> **SSH note:** `lubu.skale.dev` no longer resolves to home — `ssh lubu` (port 2225) must now
> use `pind.mooo.com:2225` or `neusiedl.duckdns.org:2225` (both still resolve to home).

**Historical (2026-07-31, superseded):** lubu.skale.dev used to resolve to home via
`lubudyn.skale.dev` DDNS and carried its own LE cert via **Cloudflare DNS-01 delegation**
(CNAME `_acme-challenge.lubu.skale.dev` → `_acme-challenge.lbu.rokkasa.com`, `acme.sh --dns dns_cf`),
installed on lubu `/etc/ssl/certs/lubu.skale.dev.{crt,key}`, serving SearX on `:8002`.

## Code

```
/home/woodmastr/code/
├── searxng/    # SearXNG configs
├── syncthing/  # Syncthing configs
├── freedns/    # DDNS scripts
├── snapshots/  # backup snapshot scheduler
└── www/        # web files
```

## Warnings

- **Swap fully used** (512MB/512MB) — 3.5GB RAM is tight, no headroom
- **Single point of failure for DDNS** — if lubu goes down, both DDNS records go stale within ~10 min
- **No Docker/Node** — minimal tooling, desktop machine

## 2026-10-16 — Load-Cleanup (Session)

- **SearXNG**: 417→67-97MB — Rollkasten geleert: Update auf master (93 Commits),
  188 `disabled`→`inactive` Engines (laden nicht mehr), qwant als `disabled`
  belassen (network-alias für qwant news/images/videos), ahmia/torch/podcastindex
  inactive (tor fehlt / Modul weg), secret_key rotiert, `formats: [html, json]`
  aktiv (JSON-API für web-search-Skill + CORS-Endpoint). Backup:
  `settings.yml.bak-slim` neben der Live-Datei.
- **nginx Rate-Limits**: Zone `api_poll` (120 r/min, burst 60) auf
  `/api/` + `/throway/` (8001-vhost) gegen amd1-Polling-Flut; `set_real_ip_from`
  amd1/amd2/amp + XFF (amd = Reverse-Proxy für echte User!). Backups:
  `nginx.conf.bak-*`, `lubu.skale.dev.bak-ratelimit-*` auf der Box.
- **klark.one Transit weg** von lubu → amd-Reverse-Tunnel (s. machines/README).
- **rokkasa-editor.service** (user-unit) gestoppt+disabled (8083 frei).
- Paperclip-Reste entfernt (Homepage-Link, dangling skill-symlink, ~/.pi/paperclips).
- Journal auf 50M gedeckelt (SystemMaxUse, war 4G).
