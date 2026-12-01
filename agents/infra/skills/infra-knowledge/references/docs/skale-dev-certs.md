# TLS certs for `*.skale.dev`

All `*.skale.dev` names resolve via all-inkl (A-records / DDNS / CNAME). HTTPS cert status:

| name | method | CA | covers | where |
|------|--------|----|--------|-------|
| `amd.skale.dev`  | **SAN** on `amd1.mooo.com` (certbot)  | LE | `:443` website+APIs | [`machines/amd1.md`](../machines/amd1.md) |
| `amp.skale.dev`  | **SAN** on `amp1.mooo.com` (certbot)  | LE | `:443` | [`machines/amp.md`](../machines/amp.md) |
| `amd2.skale.dev` | **SAN** on `amd2.mooo.com` (certbot)  | LE | `:443` | [`machines/amd2.md`](../machines/amd2.md) |
| `lubu.skale.dev` | **A → amd (138.2.179.13)**; LE certbot on amd (**HTTP-01**) | LE | `:443` → proxy to lubu `:8001` | [`nginx/amd1/lubu.skale.dev`](../nginx/amd1/lubu.skale.dev), [`machines/lubu.md`](../machines/lubu.md) |
| `pi5.skale.dev`  | ⏳ **TODO** — Cloudflare DNS-01 delegation + add TLS to `:2284` | — | — | home; see below |

## Cloud boxes (amd / amp / amd2)
SAN the `*.skale.dev` name onto the box's existing `<box>.mooo.com` cert (one cert, both names),
HTTP-01 via port 80 (open on cloud). Auto-renews via certbot.

```bash
# 1. add the skale.dev name to the <box>.mooo.com :443 vhost server_name (first occurrence)
sudo sed -i '0,/server_name <box>\.mooo\.com;/{s/server_name <box>\.mooo\.com;/server_name <box>.mooo.com <box>.skale.dev;/}' \
  $(sudo grep -rl "server_name <box>.mooo.com" /etc/nginx/sites-enabled/ | head -1)
sudo nginx -t && sudo systemctl reload nginx
# 2. expand the cert
sudo certbot --nginx --cert-name <box>.mooo.com -d <box>.mooo.com -d <box>.skale.dev --non-interactive --agree-tos
```

## Home boxes (pi5 / lubu) — port 443 is NOT usable
Home port **443 is the ZyXEL (a1) router's admin UI** (publicly exposed — see `README.md`), so these
can't serve on bare 443. Certs are **DNS-01 via the Cloudflare delegation** (one CNAME +
`acme.sh --dns dns_cf --challenge-alias`), installed on the alt ports. Full recipe:
[`dns01-cloudflare-delegation.md`](dns01-cloudflare-delegation.md).

- **lubu.skale.dev** ✅ — 2026-08-11: A record → **amd**, LE certbot (HTTP-01) on amd `:443`, reverse-proxies to lubu `:8001` (Arsenal/apps). Old Cloudflare DNS-01 cert on lubu `:8002` superseded.
- **pi5.skale.dev** ⏳ — pi5's web is `:2284`, currently **plain HTTP** (`server_name rokkasa.com`,
  no TLS). TODO: issue via CF delegation + add a `pi5.skale.dev` TLS vhost on `:2284`
  (mirrors the lubu recipe; install on pi5, renewal sync lubu→pi5 or acme.sh on pi5).
