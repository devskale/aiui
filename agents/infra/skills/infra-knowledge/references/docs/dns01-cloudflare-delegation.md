# DNS-01 certs for `*.skale.dev` via Cloudflare delegation

**Problem:** `skale.dev` DNS lives at **all-inkl** (no KAS API on this tariff), and the home
network blocks inbound **80/443** — so neither HTTP-01 nor all-inkl DNS-01 works for certs on
`*.skale.dev`, especially home services on alt ports (`:8001/8002/8384`).

**Solution:** **Cloudflare DNS-01 delegation.** Delegate the ACME `_acme-challenge` to a
Cloudflare zone you control (the CF API has DNS-write), and issue with acme.sh `dns_cf` +
`--challenge-alias`. Fully automated, **no KAS API needed**.

## One-time setup
1. **Pick a Cloudflare zone** to host the delegation (we use `rokkasa.com`). Use a unique
   sub-prefix per skale.dev name (e.g. `_acme-challenge.lbu.rokkasa.com` for `lubu`).
2. **CF API token with `Zone:DNS:Edit`** on that zone. The `cfut_…` token in
   [`../.pi/mcp.json`](../.pi/mcp.json) has it (verified — can create/delete DNS records).
   acme.sh uses it as `CF_Token`.

## Per-name recipe (e.g. `lubu.skale.dev`)
1. **KAS → DNS Settings → `skale.dev`**: add a CNAME
   `_acme-challenge.lubu` → `_acme-challenge.lbu.rokkasa.com.`
2. **On the target box** (acme.sh installed):
   ```bash
   export CF_Token="cfut_…"   # DNS-write token from .pi/mcp.json
   acme.sh --issue -d lubu.skale.dev --dns dns_cf \
           --challenge-alias lbu.rokkasa.com --server letsencrypt
   # install (needs root for /etc/ssl):
   sudo acme.sh --home ~/.acme.sh --install-cert -d lubu.skale.dev --ecc \
     --key-file       /etc/ssl/private/lubu.skale.dev.key \
     --fullchain-file /etc/ssl/certs/lubu.skale.dev.crt \
     --reloadcmd      "systemctl reload nginx"
   ```
3. **nginx:** add a `server_name lubu.skale.dev` block with the new cert on the relevant port
   (one cert per SNI → a separate server block, not a SAN on the existing cert).

## Why it works
Let's Encrypt validates `_acme-challenge.lubu.skale.dev` → follows the **CNAME** →
`_acme-challenge.lbu.rokkasa.com` (on Cloudflare) → finds the TXT acme.sh set via the CF API →
issues a cert for **`lubu.skale.dev`**. acme.sh re-sets the TXT on each renewal via Cloudflare,
so it's set-and-forget (auto-renew via the `acme.sh --cron`).

## Gotchas
- **nginx `reload` briefly serves the old cert/config** during the graceful worker switch —
  use `systemctl restart nginx` for a clean validation probe.
- The `cfut_` token can read **and write** DNS on the CF zones; it lives in `.pi/mcp.json` —
  don't duplicate the value into committed docs.
- The `--challenge-alias` is the delegation host (`lbu.rokkasa.com`), not the cert domain.
- acme.sh install to `/etc/ssl/` is root-owned → run `--install-cert` with `sudo --home`.

## Issued via this method
| name | date | serves | notes |
|------|------|--------|-------|
| `lubu.skale.dev` | 2026-07-31 | SearX `:8002` | see [`machines/lubu.md`](../machines/lubu.md) |
