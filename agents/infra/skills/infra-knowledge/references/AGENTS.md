# AGENTS.md — canonical entry point for this repo

Configs for a multi-machine homelab (Oracle Cloud VPSes + a Raspberry Pi 5 home
server). **Start here.** If you can't find something, scan §1 (find-things) then
§2 (layout). Infrastructure context lives in §3 onward.

> Human overview: [`README.md`](./README.md). Per-host network map:
> [`machines/README.md`](./machines/README.md). This file is the authoritative
> agent reference — when it conflicts with elsewhere, this wins (and fix the
> other).

---

## 1. Find things fast

| You want to… | Go to |
|---|---|
| find any host's config / notes | `machines/<host>.md` (+ network map `machines/README.md`) |
| **pi5 HDMI signal on/off / wake system** | `machines/pi5/hdmi-wake/` (code) · `machines/pi5/CONTEXT.md` (domain) · `machines/pi5/edges-and-hard-wins.md` (hard-won gotchas) |
| pi5 web dashboard (rokkasa.com/raspi) | `machines/pi5/raspi-web/` · `machines/pi5/raspi-web.md` |
| pi5 desktop / labwc / waybar | `machines/pi5/desktop/` |
| nginx config for a host | `nginx/<host>/` |
| Syncthing topology & footguns | `docs/syncthings.md` |
| **Rayfish mesh VPN (ray)** — peers, Versionen, MTU-Falle | `docs/rayfish-mesh.md` + `ray.json` |
| rayfish incidents & diagnosis heuristics | `docs/rayfish-edges-and-hard-wins.md` |
| Postgres / access tunnels | `docs/postgres-access.md` |
| keyboard / keybind validation | `KB-TESTPLAN.md` · `kb-validate.sh` · `KEYBINDINGS-AUDIT.md` · `docs/foot-herdr-pi-ctrl-c.md` |
| **herdr/ghostty/pi keybind-Setup (Mac)** | `herdrpi/` — README (Layering + Chord-Debugging) · Gold-Kopien (`herdr-config.toml`, `ghostty-config`) + Drift-Check (`check.sh`) |
| herdr/ghostty/pi **Quellcode** (war sendet welcher Modifier, Default-Keybinds) | `~/code/clones/{herdr,ghostty,pi}` · `herdr.dev/llms.txt` · `pi.dev` |
| systemd units | `services/` (+ `services/README.md`) |
| cron jobs (DDNS, etc.) | `cron/` |
| shell rc files (bash/zsh/skale) | `shell/` |
| SSH config & keys | `ssh/` |
| deploy / DDNS / docker scripts | `scripts/` |
| Windows powershell helpers | `windows/*.ps1` |
| VSC / HPC / SLURM | `VSC/` |
| the *old* DDC HDMI solution | `labwc-hdmi-power-off/` — **ARCHIVED, superseded** by `machines/pi5/hdmi-wake/` |

> **Source vs deployed.** This repo is *source*. Deployed copies live per-host
> in `~/.local/bin`, `~/.config`, `/etc`, `~` — not in the repo. Changing a repo
> file does not deploy it; see each subsystem's notes for the deploy step.

---

## 2. Repo layout

```
configs/
├── AGENTS.md            # THIS FILE — start here
├── README.md            # human overview + pnpm gotcha
├── machines/            # per-host: <host>.md + machines/README.md (network map)
│   └── pi5/             #   pi5 deep dive: hdmi-wake/, raspi-web/, desktop/, CONTEXT.md, edges-*.md
├── nginx/               # nginx configs, one subdir per host (amd1, amd2, amp, lubuntu, tu)
├── services/            # systemd units (+ README): fleet/health-gen, rayfish (+mtu), tunnels
├── scripts/             # deploy, DDNS, docker, raspi-status, wifi-monitor, ray-preflight
├── cron/                # cron command snippets
├── shell/               # bashrc, zshrc, skalerc
├── ssh/                 # ssh config + keys
├── searxng/             # SearXNG config (lubu)
├── windows/             # Windows powershell helpers (check_port, mkshare, scan_router, …)
├── VSC/                 # VSC supercomputing / HPC / SLURM
├── docs/                # cross-cutting docs (syncthings, postgres-access, hdmi diagrams, foot/herdr/pi)
├── agents/              # agent configs (pi.md)
├── .githooks/           # versionierter pre-commit (shellcheck/JSON/plist-Lint) — wired via core.hooksPath
├── .pi/                 # pi-coding-agent project config (MCP servers)
├── labwc-hdmi-power-off/ # ⚠ ARCHIVED — old DDC HDMI solution; use machines/pi5/hdmi-wake/
└── (root)               # README.md, AGENTS.md, .gitignore (+ untracked keybindings files)
```

---

## 3. Network topology

```
                           ┌── amd1.mooo.com  (Oracle AMD)   — APIs, Syncthing hub, PG tunnel
                           │
Internet ──────────────────┼── amd2.mooo.com  (Oracle AMD)   — WordPress, static sites
                           │
                           ├── amp1.mooo.com  (Oracle ARM)   — Ollama LLM, kontext.one
                           │
                           ├── sera (VPS)                     — OpenClaw bridge, Tailscale
                           │
                           └── uart.mooo.com  (VPS)           — unique-art-poc

                           ┌── pi5    — Postgres+pgvector, Immich (Docker), DUFS
                           │           ext: pind.mooo.com:2226, rokkasa.com, amd1:15432 (tunnel)
Home network ──────────────┤           (Raspberry Pi 5, 16GB RAM, 1TB NVMe)
  (443 = router admin)      │
                           └── lubu   — SearXNG, NAS (SMB), DDNS hub
                                       ext: pind.mooo.com:8002, neusiedl.duckdns.org
```

## 4. Public routing

```
https://rokkasa.com → Cloudflare Worker (rokkasa2pind) → pind.mooo.com:2284 → pi5 nginx
```

| url | service |
|-----|---------|
| https://rokkasa.com/ | landing page |
| https://rokkasa.com/photos | Immich |
| https://rokkasa.com/dufs/ | DUFS (auth) |
| https://rokkasa.com/rob/dashboard/ | Robotni |
| https://rokkasa.com/scpari/ | SCPari demo |

| direct | service |
|--------|---------|
| pind.mooo.com:2226 | pi5 SSH |
| pind.mooo.com:2225 | lubu SSH |
| pind.mooo.com:2284 | pi5 nginx (Worker target) |
| pind.mooo.com:8002 | lubu SearXNG |
| neusiedl.duckdns.org:8384 | lubu Syncthing UI |
| amd1.mooo.com:15432 | pi5 Postgres (via tunnel) |
| amd2.mooo.com:443/syncthing | amd2 Syncthing UI |

**Syncthing chain:** `amd1` (hub) → `lubu` (leaf) → `pi5` (CIFS/SMB mount; pi5 does **not** run Syncthing). Full setup + footguns: [`docs/syncthings.md`](./docs/syncthings.md).

---

## 5. pi5 services (main home server)

| service | port | notes |
|---------|------|-------|
| nginx | 80, 2284 | reverse proxy (2284 = external via Worker) |
| **Postgres 17** | **9043** | **pgvector + pg_trgm — rax, klark0 DBs — external via amd1 tunnel** |
| immich | 2283 | Docker — currently down |
| dufs | 5001 | WebDAV file server |
| robotni-arq | 5555 | ARQ job scheduler (on amd1, disabled) |
| scpari | 3000 | Next.js demo (pm2) |
| redis | 6379 | key-value store |
| postgres-tunnel | systemd | autossh reverse tunnel → amd1:15432 |

## 6. SSH access

```bash
ssh pi5    # → pind.mooo.com:2226 (user: pi)
ssh lubu   # → pind.mooo.com:2225 (user: woodmastr)
ssh amd    # → amd1.mooo.com       (user: ubuntu)
ssh amd2   # → amd2.mooo.com       (user: ubuntu)
ssh amp    # → amp1.mooo.com       (user: ubuntu)
```

## 7. Cloudflare

6 domains on Free plan, managed via MCP (`./.pi/mcp.json`).

| domain | routes to |
|--------|-----------|
| rokkasa.com | Worker → pi5 |
| skale.io | Vercel (personal site) |
| dok.so | Vercel + ImprovMX email |
| tommmi.com | amd2 (+ /photos → Immich proxy) |
| llaurens.com | amd2 |
| ukrainereconstructionbank.org | amd2 (WordPress) |

---

## 8. Constraints & gotchas

- **Home port 443 is the ZyXEL (a1) router admin UI** (publicly exposed; security risk) — web uses alt ports or a Cloudflare Tunnel.
- **DDNS depends on lubu** — if lubu dies, `pind.mooo.com` goes stale within ~10 min.
- **pi5 Postgres external** via `amd1:15432` (autossh reverse tunnel, systemd).
- **No Cloudflare Tunnel yet** — Worker is the only Cloudflare→home path (HTTP only).
- **pnpm on Windows** — use corepack, never the standalone installer (self-corrupts). See [`README.md`](./README.md).
- **pi5 labwc HDMI** — chronic output-desync; the wake system prunes a stray headless output. See `machines/pi5/edges-and-hard-wins.md`.
- **Rayfish mesh** — `ray ping`/`status` green ≠ TCP works (iroh-level only); cluster must run **identical build hashes**; >~1280 B packets blackhole at the QUIC datagram limit (TUN says 1500) → MTU-1280 drop-in on linux peers; wedged peer session after upgrade needs `ray leave`+`join`+coordinator accept. See `docs/rayfish-edges-and-hard-wins.md` + `docs/rayfish-mesh.md`.

## 9. Common tasks

```bash
ssh pi5 "docker ps"                              # pi5 docker status
ssh -L 15432:localhost:9043 pi5                  # ad-hoc Postgres tunnel (or use amd1:15432)
psql -h amd1.mooo.com -p 15432 -U rax -d rax     # pi5 vector DB via amd1 tunnel
curl -s https://rokkasa.com/ | head -5           # verify Worker
dig +short pind.mooo.com                         # check DDNS
```

---

## 10. Domain & design docs

- **Domain language:** `machines/pi5/CONTEXT.md` (HDMI signal state vocabulary).
- **Hard-won knowledge:** `machines/pi5/edges-and-hard-wins.md` (every non-obvious trap).
- **ADRs:** none yet (record via the `/domain-modeling` skill when a decision is load-bearing).
- **Architecture reviews:** written to `$TMPDIR/architecture-review-*.html` (not committed).
