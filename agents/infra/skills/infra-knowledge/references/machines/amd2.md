# amd2

**Discovered:** 2026-03-05
**Updated:** 2026-10-02 (FLIP: firmenindex home/suche/firma → amp:3004; OCI-Ingress 8001+3004)

```
login: ssh amd2
ssh: amd2.skale.dev
hostname: amd-2
ext: amd2.mooo.com  (HTTPS services); amd2.skale.dev = SAN on amd2 cert (:443)
os: Ubuntu (Oracle Cloud)
cpu: AMD EPYC 7551 (2 vCPU)
ram: 955MB
disk: 51GB (16% used)
```

## Services

| service | port | desc |
|---------|------|------|
| nginx | 443/80 | reverse proxy, SSL (Let's Encrypt) |
| php8.4-fpm | unix socket | PHP FastCGI for WordPress |
| mariadb | 3306 | MySQL-compatible database (WordPress backend) |
| fail2ban | - | intrusion prevention |
| **syncthing** | 8384 | /syncthing/ | **Syncthing leaf node (v1.30.0) — skaleshare synced from amd1 hub** |
| ~~firmenindex-proxy~~ | ~~8099~~ | — | **TOT seit proxy-retirement 2026-09-30** (server.js liegt noch in /opt, kein systemd mehr); Nachfolger: public-gate IN der API auf amp:8001 |
| **health** | 443 | /health | Fleet health JSON (nginx serves `/var/lib/health/health.json`, refreshed by `health-gen.timer` every 60s) |
| **skale.dev/canvas/** | 443 | tldraw-Boards (statisch, SPA) | `location ^~ /canvas/` in sites-enabled/skale.dev (Include: `/etc/nginx/locations-canvas.conf`, Webroot `/var/www/canvas`). WS-Backend: `canvas.jwamind.workers.dev` (CF Worker + DO). Räume: `/canvas/<ns>/<room>` (ns = `clients/<name>.ns`, gitignored — Verlust orphaned Client-Räume!) · Onboarding: `new-client.sh <name>` · Deploy: `deploy-web.sh` · Plan: `~/code/canvas-sync/PLAN-canvas-skale-dev.md`. canvas.skale.dev → 301 auf /canvas. Alt-Subdomains (demo/baumdienst) 2026-11-04 entfernt. |

## skale.dev / Firmenindex (Produktion)

**skale.dev/firmenindex/ wird von amd2 nginx ausgeliefert** (NICHT Vercel — der
AGENTS.md-Eintrag im firmenbuch_AT-Repo ist veraltet).

- nginx `server_name skale.dev www.skale.dev` → root `/var/www/skale.dev`, index.html
- **FLIP 2026-10-02:** home/suche/firma-HTML → `amp.skale.dev:3004` (findex-prod-web Next;
  OCI-SL 3004 für amd2-egress offen, amp-iptables gespiegelt). `.md`/api/branchen/
  firmen/sitemaps → `amp.skale.dev:8001` (FastAPI). Alt-Doku-Seiten (agents.html,
  api-docs.html, info.html, oenace.html, stats.html, crawl-review.html) + ihre assets
  → webroot (exakte Locations/Asset-Regex VOR dem Next-Fallback).
- Rollback: `/var/backups/findex-flip-<datum>/nginx-skale.dev.conf.bak` (cp + nginx -t + reload)

Deploy/Details: siehe `docs/firmenindex-produktion-topologie.md` in diesem Repo.

**Backend-Umzug amd1 → amp (Stand 2026-09-29):** amd2 kann amp:8001 erreichen —
OCI-SL-Regel `firmenindex-api` (TCP/8001, src `158.180.42.218/32`) gesetzt,
Abnahme von amd2 (`http://130.61.144.66:8001/firmenbuch/status`) = **200**.
Proxy-Cutover (Ziel dann `amp.skale.dev:8001`) noch pending — danach Freeze →
Final-Sync → Cutover → E2E in einem Zug. Regel-Verwaltung:
`~/code/non-sense/coreservices/oci/oci-ingress8001.sh` (check|add|verify|rm).

## Websites

| domain | type | desc |
|--------|------|------|
| gwen.at | WordPress | blog/site |
| meet.gwen.at | redirect | → Google Meet |
| drive.gwen.at | redirect | → Google Drive |
| tommmi.com | static + proxy | static site + /photos → Immich (pind:2283) |
| llaurens.com | static | personal page |
| ukrainereconstructionbank.org | WordPress | org site |
| **skale.dev** | static + proxy | firmenindex (→ amd1 API via :8099 proxy), throway (→ pind:8001) |

## Code

```
/home/ubuntu/code/
├── web_sites/           # git-tracked, deployed to /var/www/
│   ├── gwen.at/
│   ├── tommmi.com/
│   ├── llaurens.com/
│   └── ukrainereconstructionbank.org/
├── skale-skills/
└── scripts/
```

## Throway front-door proxy (skale.dev/throway)

`skale.dev` is an **amd2** vhost that reverse-proxies `/throway/` to the home
box (lubu) at `https://pind.mooo.com:8001/throway/` (sends `Host: lubu.skale.dev`).

**Failure mode (recurring):** lubu's public IP is dynamic. When it changes,
`pind.mooo.com`'s A record updates (DDNS, TTL 60s), but if nginx's upstream
was a **static** `proxy_pass https://pind.mooo.com:8001/...`, nginx caches that
IP at startup and never re-resolves → every `/throway/` request 504s
("upstream timed out ... while connecting to upstream", old dead IP in the
error log).

**TWO fixes required — do NOT copy the old broken pattern:**

1. **Durable DNS (fixes 504s):** use a `resolver` + variable-based `proxy_pass`
   so DNS is re-resolved at request time.
2. **URI preservation (fixes "help page instead of file")**: the variable must
   hold the **host:port only, NO path**, and `proxy_pass` must have **no URI**
   (no trailing `/`). If the variable contains a path, nginx replaces the
   original request URI with it → `GET /throway/<id>` arrives upstream as
   `GET /throway/` and serves the help page instead of the file.

Correct form (amd2 + amd, verified 2026-09-05):

```nginx
location /throway/ {
    resolver 1.1.1.1 8.8.8.8 valid=300s ipv6=off;
    set $throway_upstream https://pind.mooo.com:8001;   # host:port only, NO /throway
    proxy_pass $throway_upstream;                        # no trailing slash/URI
    proxy_http_version 1.1;
    proxy_set_header Host lubu.skale.dev;
    ...
}
```

Same pattern used on **amd** (`/etc/nginx/sites-enabled/lubu.skale.dev`, which
serves `lubu.skale.dev` → same home box).

**If it recurs:** check amd2+amd error logs for an old `194.152.x.x:8001`
upstream IP, confirm the current home IP via `getent hosts pind.mooo.com`,
then `sudo systemctl reload nginx` on both amd2 and amd. If a deploy/agent
re-writes the nginx config from these docs, keep the variable to host:port only
(no path) or the URI-stripping bug returns.

## Configs

- nginx: `/etc/nginx/sites-enabled/{gwen.at,tommmi.com,llaurens.com,ukrainereconstructionbank.org,amd2.mooo.com}`
- SSL: Let's Encrypt per domain
- PHP: `/etc/php/8.4/fpm/`
- MariaDB: `/etc/mysql/`
- Syncthing: `~/.local/state/syncthing/config.xml` (web: https://amd2.mooo.com/syncthing/)


## /podcast/ — HN kompakt Daily (2026-11-30)

Statische Auslieferung des Podcast-Feeds: `https://skale.dev/podcast/`
- nginx-Location `/podcast/` → `/var/www/skale.dev/podcast/` (owner ubuntu)
- Inhalt: `podcast.xml`, `hn-kompakt-cover.png`, `episodes/*.mp3` (7-Tage-Rolling)
- **Master ist ubugrill** — `podcast_sync.sh` dort rsyncet nach jedem Daily-Lauf
  (systemd-timer `hn-daily.timer`, täglich 07:30); amd2 ist nur Auslieferung
- Config-Backup: vhost-Änderung in `/etc/nginx/sites-enabled/skale.dev`
  (Location vor `location /` eingefügt; Backup `/tmp/skale.dev.conf.bak-podcast`)
