# dba.skale.dev — externer Postgres-Zugang zur amp

> **Stand:** 2026-09-21 · **amp** = ampere-1 (130.61.144.66), neue amp (ersetzt `machines/amp.md`)
> Zweck: externer Zugang zur amp-Postgres (DBs `kontext` + `kontext_dev`) über **eine** URL/Port (443).

---

## Quick Reference

```bash
# prod
psql "host=dba.skale.dev port=443 dbname=kontext user=kontext sslmode=require sslnegotiation=direct"
# dev
psql "host=dba.skale.dev port=443 dbname=kontext_dev user=kontext_dev sslmode=require sslnegotiation=direct"
```

> ⚠️ **`sslnegotiation=direct` ist Pflicht** — siehe [Warum](#warum-sslnegotiationdirect-pflicht-ist).

---

## Topologie

```
Client ── psql (TLS, SNI=dba.skale.dev) ──► amp :443
                                              │  nginx stream (L4)
                                              │  ssl_preread liest SNI
                 ┌────────────────────────────┘
                 ▼
   dba.skale.dev ──► 127.0.0.1:5443  (stream server, TLS-Termination, LE-Cert)
                        │  plain PG-Protokoll
                        ▼
                    127.0.0.1:5432  (Postgres 18 — NUR localhost, kein 0.0.0.0-Expose)
                            
   (alles andere SNI) ──► 127.0.0.1:8443  (Web: amp.skale.dev → klark0 :3001)
```

**Eigenschaften:**
- **Ein Port (443)** für Web **und** DB.
- **PG bleibt auf `127.0.0.1:5432`** — nie direkt im Netz exponiert.
- **TLS-Termination am nginx** mit Let's-Encrypt-Cert für `dba.skale.dev`.
- Der Client verifiziert das **LE-Cert** (nicht das PG-snakeoil-Cert).

---

## Konfiguration

### nginx.conf — stream-Block (Top-Level)

```nginx
stream {
    include /etc/nginx/stream.d/*.conf;
}
```

> Benötigt das dynamische Modul **`libnginx-mod-stream`** (liefert `ngx_stream_module.so`,
> aktiviert via `modules-enabled/50-mod-stream.conf` → `load_module`).

### /etc/nginx/stream.d/dba.conf

```nginx
# dba.skale.dev → Postgres via TLS-Termination am nginx
# SNI-Router auf 443:
#   dba.skale.dev → 127.0.0.1:5443 (TLS-Termination → PG 5432)
#   alles andere  → 127.0.0.1:8443 (Web: amp.skale.dev → klark0)

map $ssl_preread_server_name $db_upstream {
    dba.skale.dev              127.0.0.1:5443;
    default                    127.0.0.1:8443;
}

server {
    listen 443;
    proxy_pass $db_upstream;
    ssl_preread on;
}

# TLS-Termination für dba.skale.dev → Postgres (plain auf 5432)
server {
    listen 127.0.0.1:5443;
    ssl_certificate     /etc/letsencrypt/live/dba.skale.dev/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/dba.skale.dev/privkey.pem;
    proxy_pass 127.0.0.1:5432;
}
```

### amp.skale.dev-Site

Der Web-443-Server wurde von `443` auf **`8443`** verschoben, damit der Stream-Router
Port 443 belegen kann:

```nginx
server {
    listen 8443 ssl;
    listen [::]:8443 ssl;
    http2 on;
    server_name amp.skale.dev;
    ...
}
```

### Cert

```bash
sudo certbot certonly --webroot -w /var/www/html -d dba.skale.dev
```

---

## Warum `sslnegotiation=direct` Pflicht ist

**Kurz:** libpq sendet SNI nur dann, wenn der TLS-Handshake **direkt** nach dem TCP-Connect
startet. Im Standard-Modus (`postgres`) schickt libpq zuerst ein **PG-Protokoll-SSLRequest**
(1 Byte `H`), und erst wenn der Server antwortet, startet der TLS-Handshake.

Unser nginx-stream-L4-Proxy ist **nicht** PG-Protokoll-bewusst: Er liest nur das TLS-SNI
(`ssl_preread`) und terminiert TLS. Bekommt er statt eines TLS-ClientHello das PG-SSLRequest
(`H`), leitet er es als "default"-SNI an den Web-Server (8443) → dieser antwortet mit
`HTTP/1.1 400` → psql meldet:

```
received invalid response to SSL negotiation: H
```

**Lösung:** `sslnegotiation=direct` → libpq startet den echten TLS-Handshake sofort,
sendet dabei SNI (`dba.skale.dev`) → nginx routet korrekt zu PG.

**Referenz (PostgreSQL-Doku, `libpq-connect.html`):**
> *"In direct mode, the client starts the standard SSL handshake directly after
> establishing the TCP/IP connection."*
> *"Server Name Indication can be used by SSL-aware proxies to route connections without
> having to decrypt the SSL stream. (Note that unless the proxy is aware of the PostgreSQL
> protocol handshake this would require setting `sslnegotiation` to `direct`.)"*

**Weitere Optionen:**
- `sslsni=1` (default) — libpq setzt SNI. Kann mit `sslsni=0` deaktiviert werden (dann
  funktioniert das SNI-Routing nicht mehr).
- `sslmode=require` reicht (kein Cert-Check). Für Cert-Verifikation: `sslmode=verify-full`
  + `sslrootcert=system` (LE-Root) — optional.

---

## Testen

```bash
# von überall:
PGPASSWORD=... psql "host=dba.skale.dev port=443 dbname=kontext user=kontext sslmode=require sslnegotiation=direct" -c "SELECT 1;"

# Web bleibt erreichbar:
curl -sI https://amp.skale.dev/ | head -1   # HTTP/2 200

# PG nur auf localhost:
sudo -u postgres psql -tAc "SHOW listen_addresses;"   # localhost
ss -tlnp | grep 5432                                   # 127.0.0.1:5432
```

---

## Troubleshooting

| Symptom | Ursache | Fix |
|---------|---------|-----|
| `invalid response to SSL negotiation: H` | libpq sendete kein SNI (Standard-`postgres`-Modus) | `sslnegotiation=direct` hinzufügen |
| `unknown directive "stream"` | stream-Modul nicht geladen | `apt install libnginx-mod-stream` |
| `dba.skale.dev` geht zu Web statt PG | SNI nicht erkannt / falsches Cert | `openssl s_client -servername dba.skale.dev` prüfen |
| Cert abgelaufen | — | `certbot renew` (Timer aktiv) |

---

## Verwandte Dateien

- `nginx/amp/stream.d/dba.conf` — stream-Konfig (versioniert)
- `nginx/amp/amp.skale.dev` — Web-vhost (8443)
- `machines/amp.md` — Maschinen-Doku
- `docs/postgres-access.md` — DB-Übersicht (alle Hosts)
