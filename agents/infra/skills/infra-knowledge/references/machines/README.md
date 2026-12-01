# Machines

## Network Map

```
                         ┌── amd1.mooo.com   (Oracle Cloud AMD)   — APIs, Robotni, DUFS
                         │
                         ├── amd2.mooo.com   (Oracle Cloud AMD)   — WordPress, static sites
                         │
Internet ───────────────┼── amp1.mooo.com   (Oracle Cloud ARM)   — PostgreSQL, Syncthing leaf (ampere-1)
                         │
                         ├── sera (VPS)                            — OpenClaw bridge
                         │
                         └── uart.mooo.com  (VPS)                  — unique-art-poc

                         ┌── pi5   (pind.mooo.com:2226/2284)  — Immich, DUFS, Docker
                         │    + klark.one → amd-Tunnel :23001 (klark0-tunnel.service,
                         │      autossh -R 127.0.0.1:23001→localhost:3001; seit 2026-10-16,
                         │      davor Transit über lubu:8001 — s. works/pis klark-one-direct-route-off-lubu)
                         │
Home (443=router admin) ──┤    rokkasa.com → Worker → pind.mooo.com:2284 → pi5
                         │
                         └── lubu  (pind.mooo.com:8001/8002)   — SearXNG, NAS, DDNS
                              neusiedl.duckdns.org
                              (klark.one-vhost auf lubu = toter Fallback, 2026-10-16)
```

## Machines

| name | login | ext | desc |
|------|-------|-----|------|
| [amd1](./amd1.md) | `ssh amd` → amd.skale.dev | amd1.mooo.com | Oracle Cloud x86 — uniinfer-LLM-Gateway (uniinfer.skale.dev), TLS-Edge für dev./grill.-Vhosts + Reverse-Tunnels zu Heimboxen, **Rayfish-Peer**, SSH-Jumper (Robotni/DUFS stillgelegt) |
| [amd2](./amd2.md) | `ssh amd2` → amd2.skale.dev | amd2.mooo.com | Oracle Cloud x86, WordPress hosting, static sites, Syncthing leaf |
| [amp](./amp.md) | `ssh amp` → 130.61.144.66 | — | Oracle Cloud ARM (ampere-1), 2 OCPU/12GB, PostgreSQL 16, **Syncthing leaf** (skaleshare, 2026-09-29) |
| [amp-old](./amp-old.md) | `ssh amp-old` → amp.skale.dev | amp1.mooo.com, kontext.one | Alte ARM-Instanz (Ollama/Next.js) — decommissioned 2026-08, nicht erreichbar |

> Cloud SSH now resolves via `*.skale.dev` (A-records at all-inkl, since 2026-07-31). The `*.mooo.com` names remain the **HTTPS service layer** (nginx + Let's Encrypt certs + syncthing GUI) — unchanged.
| pi5 | `ssh pi5` | pind.mooo.com:2226, rokkasa.com | Pi 5 16GB, Immich, DUFS, Docker |
| lubu | `ssh lubu` (via pind.mooo.com:2225) | lubu.skale.dev→amd (web), neusiedl.duckdns.org, pind.mooo.com | Lubuntu, NAS, SearXNG, DDNS hub |
| [sera](./sera.md) | `ssh sera` | 46.225.224.213 | VPS, OpenClaw bridge, Tailscale |
| [uart-hans](./uart-hans.md) | `ssh uart-hans` | uart.mooo.com | VPS, unique-art-poc |
| [tu](./tu.md) | `ssh tu` | rageval.ds-ifs.tuwien.ac.at | TU Wien VM (VPN required) |
| [ubugrill](./ubugrill.md) | `ssh ubugrill` (via amd) / `ssh -p 22001 amd.skale.dev` | amd→localhost:22001 | **grillgasse** — Drei 4G **CGNAT**; **reverse tunnel via amd** = sole path (`ssh ubugrill`, persistent, CGNAT-safe); Tailscale läuft **wieder** (IP `100.126.6.68`, Watchdog-Hop); grill-LAN `192.168.1.100` (**Router-Wechsel 2026-10-20**, Subnetz `.1.0/24`); **+ Rayfish member `arc`** |
| dgx | `ssh dgx` | dgxp.ray | NVIDIA DGX Spark (`zgx02-0c06`, aarch64); via **Rayfish mesh** (`brave-bolt-seal`, = **coordinator**), user `habitroot`; **MTU 1280 Drop-in Pflicht** — Details: [`docs/rayfish-mesh.md`](../docs/rayfish-mesh.md) + [`ray.json`](../ray.json) |
| pixel (pixel3) | `ssh pixel` | pixel3.tailc6da3b.ts.net | Android phone (Termux `:8022`); Tailscale or LAN `192.168.0.116` |
| zte | `ssh zte` | `192.168.0.182:8022` | ZTE-A2021E Android (Termux `:8022`); **LAN-only** (no Tailscale on device); sshd **runit-supervised** (`termux-services`, `SVDIR=$PREFIX/var/service`), WakeLock + Boot-Script `~/.termux/boot/start.sh`; phantom-proc-killer off (`settings_enable_monitor_phantom_procs=false`, re-apply nach OTA); ADB `:5555` nach Reboot einmalig `adb tcpip 5555` (kein Root für persist); Ghostty hat Local-Network-Freigabe |

## Home Network

Home IP is **dynamic** (A1/Esterhazy). Port **443 is the ZyXEL (a1) router admin UI** (publicly
exposed; security risk) — home web uses alt ports (`:8001/8002/8384`).

### Topology (double NAT, verified 2026-10-13)

```
Internet → a1 router (ZyXEL — public IP dynamic, :443 = its admin UI, same UI as LAN)
        │   LAN IP 10.0.0.100 — UI http://10.0.0.100/login ("Web-Based Configurator")
        → 10.0.0.0/24 (a1-LAN)
        → home-router/"switch" (WAN 10.0.0.99 ↔ LAN 192.168.0.1, NAT router) — UI http://192.168.0.1/
        → 192.168.0.0/24 homelan: pi5 192.168.0.144, lubu 192.168.0.112
```

**⚠️ Subnet-overlap trap:** `10.0.0.0/24` exists BOTH as a1-LAN at home AND as the Oracle
VCN (amd `.225`/`.226`, amp `.198`, VCN gateway `10.0.0.1`). From amd, `10.0.0.100` is
Oracle address space, **not** the home router — never address home-10.x from the cloud.

### Router admin UIs — reachability (verified 2026-10-13)

| vantage | a1 (`10.0.0.100`) | home-router (`192.168.0.1`) |
|---|---|---|
| homelan `192.168.0.x` (pi5, lubu) | ✅ HTTP 200 — routed via `192.168.0.1` into its WAN segment | ✅ |
| amd (Oracle) | ❌ VCN overlap | ❌ |
| internet | ✅ `https://<home-ip>/` (:443 public — security risk) | ❌ |

> **amd does no L3 routing to home.** The "amd routes somehow" feeling is application-level
> only: nginx `:443` proxies (`lubu.skale.dev` → `pind.mooo.com:8001`), autossh tunnels
> (pi5→amd1:15432 Postgres, ubugrill→amd1:22001). Remote router access: SOCKS via `ssh -D 1080 pi5`.

Only **pi5** and **lubu** are exposed externally (other LAN machines have no port-forwards).
Port-forwarding is **two layers**: a1 forwards selected ports to the home-router (`10.0.0.99`),
which forwards `IP:port → machine:port`. So reaching pi5/lubu from outside needs a forward on
**both** routers. (Also why bare `:443` can't serve a home box — a1 owns it.)

### Fleet Health Endpoints (2026-08-16)

Every public host serves a zero-dependency JSON health snapshot at `/health`
(nginx serves a file refreshed every 60s by `health-gen.timer` → `/var/lib/health/health.json`):

| endpoint | via | proves |
|----------|-----|--------|
| https://amd.skale.dev/health | amd1 | kernel + networkd + TLS + nginx + service states |
| https://amd2.skale.dev/health | amd2 | same for amd2 |
| https://amp.skale.dev/health | amp | same for amp (through SNI stream-proxy) |
| https://lubu.skale.dev/health | amd1→lubu | **whole chain**: amd1 TLS + proxy + lubu nginx |

Outage triage: `lubu/health` dead + direct lubu (`--connect-to lubu.skale.dev:8001:pind.mooo.com:8001`) alive → amd1 is the fault. Repo artifacts: `services/health-gen.sh`, `systemd/health-gen.{service,timer}`, `nginx/*/health.conf`.

### External Access

| from | to | port | machine | service |
|------|----|------|---------|---------|
| rokkasa.com | Cloudflare Worker → pind.mooo.com | 2284 | pi5 | nginx (Immich, DUFS, static) |
| pind.mooo.com | direct | 2226 | pi5 | SSH |
| lubu.skale.dev | amd `:443` → proxy → pind.mooo.com:8001 | lubu | Arsenal/apps (no-port web) |
| pind.mooo.com | direct | 8002 | lubu | SearXNG |
| neusiedl.duckdns.org | direct | 8001 | lubu | static site |
| amd2.mooo.com | direct | 443 | amd2 | Syncthing UI (`/syncthing/`) |
| neusiedl.duckdns.org | direct | 8384 | lubu | Syncthing UI |
| amd1.mooo.com | direct | 15432 | pi5 (via tunnel) | Postgres + pgvector |

### Syncthing (hub & spoke)

`amd1` is the hub; all leaves (lubu, jMacAir, amd2) attach **only to amd1**. See [`../docs/syncthings.md`](../docs/syncthings.md) for the reverse-proxy recipe and known gaps.

### DDNS (home IP is dynamic — consolidated 2026-10-13)

Two home-IP carriers, deliberately on **two machines** (lubu + pi5) with two providers:

| domain | provider | updater | machine |
|--------|----------|---------|---------|
| pind.mooo.com | FreeDNS (afraid.org) | cron wget | lubu |
| mc.tommmi.com | Cloudflare API | `mc-ddns.timer` → [`scripts/mc-ddns.sh`](../scripts/mc-ddns.sh) (token in `.pi/mcp.json`) | pi5 |

Service-bearing names with their own updaters (not redundant, keep):

| domain | provider | updater | machine | serves |
|--------|----------|---------|---------|--------|
| neusiedl.duckdns.org | DuckDNS | `~/code/freedns/duckdns-update.sh` | lubu | app hub `:8001`, Syncthing UI `:8384` (+ TLS via acme.sh) |
| booksi.duckdns.org | DuckDNS | `~/code/fg/duckdns/duck.sh` | lubu | booksi service |

**Deprecated 2026-10-13:** `lubudyn.skale.dev` (all-inkl KAS DynDNS) — cron commented out on
lubu (was superseded 2026-07-31 anyway); record goes stale on next IP change, delete at
all-inkl when convenient. Historic second FreeDNS updater `zerow2` is offline (dead) —
pind.mooo.com is maintained by lubu alone.

### Cloudflare Worker: rokkasa2pind (ACTIVE — rokkasa.com → pi5)

`rokkasa.com` is the Cloudflare-fronted public face of **pi5** (a site hosted on pi5 — **not**
amp). A Cloudflare Worker intercepts all `rokkasa.com/*` and proxies to pi5 on the ISP-allowed
alt port, bypassing the home router's occupied `:443` + the double-NAT:

```
Browser → Cloudflare (rokkasa.com, TLS terminated at the edge)
       → Worker "rokkasa2pind"
       → http://pind.mooo.com:2284   (FreeDNS → home public IP, plain HTTP)
       → pi5 nginx (:2284, server_name rokkasa.com)
       → Immich / DUFS / static
```

Worker code:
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

- **`rokkasa.com/`** → pi5 landing page (HTTP 200).
- **`rokkasa.com/photos`** → Immich (`pi5:2283`) — currently **502** because the Immich
  upstream is down (restart Immich to fix), **not** a routing issue.
- The Cloudflare origin A-record (`→ amp`) and the `rokkasa.com` vhost on amp (`→ :8000`)
  exist but are **not the active path** — the Worker intercepts before origin reaches amp.
  (Earlier misread this as "retired → amp"; corrected 2026-08-01.)

> ⚠️ **Do not put TLS on pi5 `:2284`** — the Worker fetches it over plain HTTP. Making `:2284`
> TLS breaks `rokkasa.com` (done temporarily, reverted 2026-08-01). pi5's public web stays
> via the Worker (plain HTTP on the home alt-port); `pi5.skale.dev` is SSH-only.

## Cloudflare Domains

5 zones on Free plan (verified 2026-07-31 via the MCP). Managed via MCP (`../.pi/mcp.json`) — see the agentic-access guide [`docs/cloudflare-mcp.md`](../docs/cloudflare-mcp.md).

| domain | hosted on | purpose |
|--------|-----------|---------|
| rokkasa.com | Cloudflare Worker → pi5 | home services (Immich, DUFS) |
| skale.io | Vercel (76.76.21.21) | personal, cv, plansky subdomains |
| tommmi.com | amd2 (158.180.42.218) | static + /photos → Immich proxy |
| llaurens.com | amd2 (158.180.42.218) | static, ForwardEmail |
| ukrainereconstructionbank.org | amd2 (158.180.42.218) | WordPress, Gandi mail |

> `dok.so` is **not** a Cloudflare zone — its NS is `ns1/ns2.lander.d.parity.domains` (a lander, apex `72.251.7.22/23`). The old "6 zones / dok.so on CF" note was stale.

### Workers

| worker | route | purpose |
|--------|-------|---------|
| rokkasa2pind | rokkasa.com/* | reverse proxy to pi5 |
| remote-mcp-server-authless | jwamind.workers.dev | demo calculator MCP server |

## Ideas

### Replace Worker + FreeDNS with Cloudflare Tunnel

`cloudflared` on pi5 makes an outbound connection to Cloudflare. Benefits:
- No DDNS refresh needed (no lubu dependency)
- No inbound ports open on router
- Any port/service works
- Could close `2284` on router
- Could also proxy Postgres directly (no amd1 tunnel needed)

### Route lubu through rokkasa.com Worker

Currently lubu services are exposed on alt ports (`:8001`, `:8002`, `:8003`). Could consolidate through the existing Cloudflare Worker:

- Add DNS: `lbu.rokkasa.com` → Worker → `pind.mooo.com:8001` (lbu)
- Or path-based: `rokkasa.com/lbu/` → lubu
- Would allow closing those ports on the router
- Worker checks `url.hostname` to route to pi5 (`:2284`) or lubu (`:8001`)

## Discovery

```bash
./machine-discovery.sh <hostname>
```
