# Firmenindex / Firmenbuch — Produktions-Deploy-Topologie (VERIFIZIERT)

> **Stand: 2026-10-02 (FLIP-DAY)** — Kernseiten (home/suche/firma-HTML) kommen
> jetzt vom **Next.js-Remodel** auf amp:3004 (`findex-prod-web`, FINDEX_INDEX=1);
> API/.md/branchen/sitemaps bleiben FastAPI amp:8001; Alt-Dokumente (agents.html,
> api-docs.html …) im Webroot. Checkliste+Beweise: firmenbuch_AT `webapp/deploy/FLIP-skale.md`,
> live: https://skale.dev/throway/d/findex-flip/FLIP-skale.md
>
> Historie: 2026-08-13 Insolvenz-Integration (Vercel-Behauptung im AGENTS.md war
> schon da falsch) · 2026-09-29 Cutover amp (DB+API) · 2026-09-30 proxy-retirement
> (8099/amd1 tot, public-gate in der API) · 2026-10-02 flip auf Next-Remodel.
> Der alte Stand steht unten — NUR noch als Historie lesen.

## Produktion: skale.dev/firmenindex/ → amd2 (nginx + firmenindex-proxy)

```
Browser ── https://skale.dev/firmenindex/... ──► amd2 nginx (158.180.42.218)
        │
        ├─ = /firmenindex[/]  + /suche + /firma/<fn>/   ──► amp:3004  (findex-prod-web, Next 16, FINDEX_INDEX=1)
        ├─ ~* /firma/*.md                                   ──► amp:8001  (FastAPI /firmenbuch/page/ — agenten-stufe 6)
        ├─ = /firmenindex/api                               ──► amp:8001  (public-gate, /firmenbuch/api)
        ├─ ^~ /firmenindex/firmen/ | /branchen/ | /firma-sitemap* ──► amp:8001
        └─ agents*.html, api-docs.html, info/oenace/stats + *.css/js ──► webroot /var/www/firmenindex (bleibt liegen)

Staging:  https://kontext.one/firmenindex/ ──► amp nginx (:8443 SNI) ──► amp:3003 (findex-web, noindex ewig)
Rollback: amd2 /var/backups/findex-flip-<datum>/nginx-skale.dev.conf.bak → cp + nginx -t + reload (Sekunden)
```

### Die drei Ebenen

| Ebene | Wo | Was |
|-------|----|-----|
| **Frontend (statisch)** | `/var/www/skale.dev/firmenindex/` auf **amd2** | app.js, app.css, index.html, config.js, api.php, info.html … |
| **API-Proxy** | **amd2** systemd `firmenindex-proxy.service` (Node, 127.0.0.1:8099) | Whitelist in `server.js`; forwardet zu amd1 |
| **Backend-API** | **amd1** (`amd1.mooo.com/api/firmenbuch/`) | FastAPI `fastapi.service` |

### URL-Formatierung (Produktion)
- Frontend: `https://skale.dev/firmenindex/`
- API: `https://skale.dev/firmenindex/api?e=<endpoint>&<params>` (e = URL-encoded Endpoint, z.B. `insolvenz%2F415688g`)
- Kein `Authorization`-Header nötig (Proxy injiziert Token)

## Staging: neusiedl.duckdns.org:8001/firmenbuch/ → lubu

| Ebene | Wo | Was |
|-------|----|-----|
| Frontend | lubu `/var/www/firmenbuch/` | app.js, app.css, index.html … |
| API | lubu nginx `/firmenbuch/api/<endpoint>` → amd1 | nginx-Proxy, injiziert Bearer-Token |
| Backend | amd1 | FastAPI |

- Staging-API: `https://neusiedl.duckdns.org:8001/firmenbuch/api/insolvenz/415688g`
- `web/api.php` auf lubu ist die **PHP-Whitelist** (nur für direkte `api.php`-Aufrufe; der eigentliche Pfad ist `/firmenbuch/api/`)

## Deploy-Befehle (von mac)

### Backend → amd1
```bash
cd ~/code/apps/firmenbuch   # oder ~/code/www/firmenbuch_AT (Repo-Root)
git push origin master
scripts/deploy-amd.sh       # git pull auf amd1 + sudo systemctl restart fastapi.service
```

### Frontend + Proxy → amd2 (Produktion)
```bash
# 1. Frontend-Dateien nach amd2 kopieren
SRC=~/code/www/firmenbuch_AT/web
DST=/var/www/skale.dev/firmenindex
scp "$SRC"/{app.js,app.css,index.html,config.js,info.html,oenace.html,crawl-review.html} amd2:${DST}/

# 2. API-Proxy-Whitelist aktualisieren + restart (wenn server.js geändert)
scp ~/code/www/firmenbuch_AT/scripts/firmenindex-proxy/server.js amd2:/opt/firmenindex-proxy/server.js
ssh amd2 "sudo systemctl restart firmenindex-proxy"
```

> **Hinweis:** `scripts/deploy-lubu.sh` deployed NUR nach lubu (Staging), NICHT nach
> amd2/skale.dev. Für die Produktion gibt es kein fertiges Skript — die scp-Befehle oben
> sind der manuelle Weg.

### Staging → lubu
```bash
cd ~/code/www/firmenbuch_AT
scripts/deploy-lubu.sh --push   # scp web/* + git pull auf lubu + sudo cp nach /var/www/firmenbuch/
```

## Cache-Busting
- `index.html` referenziert `app.js?v=X.Y.Z` und `app.css?v=X.Y.Z` — bei Frontend-Änderungen
  Version in `web/index.html` erhöhen (aktuell **v0.8.5** nach Insolvenz-Integration).

## Whitelist-Pflege
Neue API-Endpoints müssen an **drei** Stellen freigeschaltet werden:
1. `web/api.php` (lubu Staging-Whitelist, `$ALLOWED`-Array)
2. `scripts/firmenindex-proxy/server.js` (amd2 Produktions-Proxy, `ALLOWED`-Set) → danach scp auf amd2 + restart
3. (Backend akzeptiert den Endpoint automatisch via FastAPI-Router)

## Verifikation nach Deploy
```bash
# Backend (amd1) — direkt
curl -s -H "Authorization: Bearer test23" "https://amd1.mooo.com/api/firmenbuch/insolvenz/415688g"
# Produktion (amd2 Proxy)
curl -s "https://skale.dev/firmenindex/api?e=insolvenz%2F415688g"
# Staging (lubu)
curl -s "https://neusiedl.duckdns.org:8001/firmenbuch/api/insolvenz/415688g"
```

## Testfirmen (Insolvenz)
| FN | Firma | Insolvenz |
|----|-------|-----------|
| `475207i` | KONSTANT Arbeitsschutz GmbH | 0 Verfahren (keine) |
| `415688g` | Leiner & kika Möbelhandels GmbH | 2 Verfahren (Sanierungsverfahren) |

---

## Backend-Umzug amd1 → amp (in Arbeit — Stand 2026-09-29)

Das Firmenindex-Backend zieht von **amd1** auf **amp** (ampere-1, 130.61.144.66) um —
Plan: `moving.md` Phase 3.0a im Repo `firmenbuch_AT`.

**Erledigt (2026-09-29):**
- amp: FastAPI via gunicorn auf `0.0.0.0:8001` (token-auth + rate-limit), iptables
  gesetzt + persistiert (8001 für `158.180.42.218` UND `10.0.0.226`)
- DNS: `amp.skale.dev` → 130.61.144.66
- OCI-Ingress: Regel `firmenindex-api` (TCP/8001, src `158.180.42.218/32` = amd2
  public egress, stateful) in „Default Security List for vcn-skale" — beide
  Instanzen teilen sich Subnet 10.0.0.0/24, **kein NSG** an den VNICs
- Abnahme: amd2 → `http://130.61.144.66:8001/firmenbuch/status` = **200**

**Noch offen:** Freeze → Final-Sync → Proxy-Cutover (firmenindex-proxy auf amd2:
amd1 → amp) → E2E.

**Learnings (OCI):**
- `security-list update` ersetzt Ingress- UND Egress-Satz komplett → immer alle
  Regeln zurückschreiben; Muster mit Backup + Idempotenz:
  `oci-ingress8001.sh` (Repo `~/code/non-sense/coreservices/oci`)
- Der „Privatnetz-Timeout“ (amd2 → 10.0.0.198:8001) war KEIN Routing-Problem —
  beide hängen im selben Subnet; es fehlte schlicht dieselbe SL-Regel
- amd2 → amp über Public-IPs funktioniert auch im gleichen VCN (Hairpin über
  IGW, amp sieht Quelle 158.180.42.218) — die /32-Regel greift direkt

## Git-Repo der Produktions-Frontend-Dateien

Es gibt ein separates Repo `~/code/www/skalego` (remote `devskale/skalego`) mit
`public/firmenindex/`. **Es wird NICHT mehr aktiv für die Auslieferung genutzt** — die
Produktion kommt von amd2 `/var/www/skale.dev/firmenindex/`. Das skalego-Repo ist ein
veralteter Überrest der früheren Vercel-Deploy-Pipeline und kann ignoriert werden.
