# Rokkasa.com → Home Network Routing

> Public domain on pi5. Served via Cloudflare Worker → home IP → nginx.

## Flow

```
Browser → Cloudflare (rokkasa.com, TLS)
        → Worker "rokkasa2pind"
        → pind.mooo.com:2284 (FreeDNS → home public IP)
        → home router port-forward
        → nginx on pi5
        → Immich / DUFS / rekt / static
```

## Layer 1: Cloudflare Worker (rokkasa2pind)

Intercepts all `rokkasa.com` requests and proxies to pi5 on an ISP-allowed port:

```javascript
export default {
  async fetch(request) {
    const url = new URL(request.url);
    url.protocol = "http";
    url.host = "pind.mooo.com";
    url.port = "2284";
    return fetch(url, request);
  }
}
```

## Layer 2: nginx on pi5

`/etc/nginx/sites-enabled/default` holds **two** `server { }` blocks:

| block | listen | server_name | role |
|-------|--------|-------------|------|
| #1 | `80 default_server` | _(none)_ | **serves external traffic in practice** |
| #2 | `2284` | `rokkasa.com` | the "documented" external entrypoint |

### ⚠️ FOOTSHOOT — external :2284 lands on pi5's port-80 block, not 2284

The router's port-forward maps external `:2284` → **pi5 port 80**, not pi5 port
2284. So the `server_name rokkasa.com` block (#2) is essentially never hit by
public traffic, despite this doc originally claiming "nginx on pi5 (port 2284)".

Symptom that exposed it: a new `location /rekt/` added only to block #2 returned
`200` via `localhost:2284` but `404` via `https://rokkasa.com/rekt/`.

**Rule: when adding a new public route, put the `location` in BOTH server blocks**
(or at minimum block #1, the port-80 one). A route only in block #2 is invisible
externally.

### Diagnosis technique (reusable)

When a route works locally but 404s publicly, find which block answers:

```nginx
# temporarily add to the catch-all `location /`:
add_header X-Marker hit always;
```

Then `curl -I https://rokkasa.com/<route>/`. If the 404 response carries
`X-Marker: hit`, the request is being served by `location /` in a block that
lacks your route → you're in the wrong server block. Remove the marker after.

### Other gotchas

- `sites-enabled/*` is glob-included by `nginx.conf` — **never leave `*.bak`
  files in `sites-enabled/`**, they get parsed too (duplicate `default_server`
  on :80 → `nginx -t` fails). Keep backups in `/root/` or `sites-available/`.
- `sites-enabled/default` is a **standalone file**, not a symlink to
  `sites-available/default`. Editing the latter does nothing. Confirm with
  `ls -la /etc/nginx/sites-enabled/default`.
- The actual running config is **not** in this repo (only templates like
  `default.conf`, `reverse-proxy.conf`). Knowledge lives in this doc.

## robots.txt (2026-10-28)

`/var/www/rokkasa-robots.txt` wird von nginx in **beiden** Server-Blöcken ausgeliefert:

```nginx
location = /robots.txt { alias /var/www/rokkasa-robots.txt; }
```

Inhalt: `Disallow: /timos/` (Kunden-Prototypen timo1/2/3 — nicht für Google).

**Cloudflare-Verhalten:** Solange der Origin `/robots.txt` mit 404 antwortete,
synthetisierte die Edge eine „Content Signals Policy"-Boilerplate als robots.txt.
Mit echter Origin-Datei reicht Cloudflare sie unverändert durch — kein
Dashboard-Eingriff nötig. (Diagnose: Origin 404 + Edge-Boilerplate = Edge-Synthese.)

## Layer 3: Services on pi5

| service | type | port | path | desc |
|---------|------|------|------|------|
| Immich | Docker | 2283 | /photos | photo/video gallery |
| DUFS | systemd | 5001 | /dufs/ | file server (auth, user `dufs`) |
| SCPari | pm2 | 3000 | /scpari/ | demo |
| Robotni ARQ | app | 5555 | /rob/dashboard/, /api/worker/ | UI + API |
| raspi-status | app | 5556 | /raspi/api/ | status API |
| **rekt-web** | systemd | **8080** | **/rekt/** | BTC data viewer (rektDBfiller) |
| **rekt-receiver** | systemd | — | — | captures Polymarket odds+spot → Postgres |

## Routes (location → target)

| url | backend | notes |
|-----|---------|-------|
| `https://rokkasa.com/` | `/var/www/html` | landing (link list) |
| `https://rokkasa.com/photos`, `/api/`, `/assets/` | localhost:2283 | Immich |
| `https://rokkasa.com/dufs/` | localhost:5001 | DUFS (auth) |
| `https://rokkasa.com/scpari/` | localhost:3000 | SCPari |
| `https://rokkasa.com/raspi/api/` | localhost:5556 | raspi status |
| `https://rokkasa.com/rob/dashboard/` | localhost:5555 | Robotni UI |
| `https://rokkasa.com/rekt/` | localhost:8080 | **rekt BTC viewer** (see below) |

### rekt reverse-proxy snippet (must be in BOTH server blocks)

```nginx
location = /rekt { return 301 /rekt/; }
location /rekt/ {
    proxy_pass http://127.0.0.1:8080/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
}
```

The viewer itself uses **relative** fetch URLs (`api/overview`, not
`/api/overview`) so it works behind the `/rekt/` prefix without clashing with
Immich's `/api/` route.

## Verification

```bash
# services up?
ssh pi5 'systemctl is-active rekt-receiver rekt-web'
# worker reachable + serving landing?
curl -s -o /dev/null -w "%{http_code}\n" https://rokkasa.com/         # 200
# a public route (rekt viewer → live DB)?
curl -s https://rokkasa.com/rekt/api/overview
```

## Postgres backing rekt

`rekt` db, `pi` role, peer auth over unix socket, port **9043** (native PG 17).
See `../docs/postgres-access.md` for the wider DB setup.
