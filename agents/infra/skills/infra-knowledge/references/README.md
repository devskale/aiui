# configs

Configuration and setup files for servers, services, and tools.

## ⚠️ Security Warning

Do not share these files publicly. They contain sensitive information.

## Infrastructure Overview

```
                         ┌── amd1  (Oracle Cloud)  — APIs, Robotni, DUFS, Syncthing
                         │
Internet ───────────────┼── amd2  (Oracle Cloud)  — WordPress hosting, static sites
                         │
                         └── amp   (Oracle Cloud ARM)  — PostgreSQL (ampere-1, 2 OCPU/12GB)

                         (alte amp-Ollama-Instanz decommissioned; kontext.one → ubugrill via
                          amd-Tunnel, klark.one → amd/home — siehe machines/ubugrill.md)

                         ┌── pi5   (Raspberry Pi 5) — Immich, DUFS, Robotni, Docker
                         │
Home (443=router admin) ──┼── lubu  (Lubuntu)        — SearXNG, Syncthing, NAS
  ← pind.mooo.com ──────┘
  ← neusiedl.duckdns.org

                         ┌── sera  (VPS) — Signal/Discord/Telegram bridge, Tailscale
Other ───────────────────┤
                         └── uart-hans (VPS) — unique-art-poc
```

### Home Network Routing

**Double NAT** at home: `Internet → router → 10.0.0.99 switch → 192.168.x.x machines` (port-forward is two layers: router→switch→machine; see `machines/README.md`). Port 443 is the **ZyXEL (a1) router admin UI** (publicly exposed; security risk); home web uses alt ports. External access via:

- **Cloudflare Worker** (`rokkasa2pind`): `rokkasa.com` → `pind.mooo.com:2284` → pi5 nginx
- **DDNS** (lubi cron): `pind.mooo.com` (FreeDNS) + `neusiedl.duckdns.org` (DuckDNS)
- **Alt ports**: `:8001` (lubi static), `:8002` (lubi SearXNG), `:2284` (pi5)

### Cloudflare

5 zones on Free plan (verified 2026-07-31), managed via MCP (`./.pi/mcp.json`). See [machines/README.md](machines/README.md) and the agentic-access guide [docs/cloudflare-mcp.md](docs/cloudflare-mcp.md).

## Directory Structure

> **Authoritative layout & find-things index:** [`AGENTS.md`](./AGENTS.md) (§1–2). The summary below may lag.

```
configs/
├── .pi/            # Pi agent project config (MCP servers)
├── agents/         # Agent configs
├── cron/           # cron commands (DDNS, etc.)
├── local/          # gitignored — secrets, creds, keys
├── machines/       # server inventory and network docs
├── nginx/          # Nginx configs (per-machine subdirs)
├── scripts/        # utility scripts (docker, DDNS, deploy)
├── searxng/        # SearXNG config
├── services/       # Systemd service files
├── shell/          # Shell configs (bashrc, zshrc, skalerc)
├── ssh/            # SSH configs and keys
└── VSC/            # VSC supercomputing/HPC (SLURM, notebooks)
```

## Gotchas

### pnpm

**Don't use the standalone pnpm installer on Windows** (`iwr ... | iex` from npmjs). It self-updates and orphans its own shims — the `.ps1`/`.cmd` shims in `AppData\Local\pnpm\bin` end up pointing at a `@pnpm\exe\pnpm.exe` that no longer exists, so `pnpm` resolves to a nonexistent path and everything breaks (`pnpm dev`, `pnpm install`, etc.).

**Use corepack instead** — it's bundled with Node, version-locked via the `packageManager` field in `package.json`, and never self-corrupts:

```powershell
corepack enable pnpm
corepack prepare pnpm@<version> --activate   # e.g. 11.1.2
pnpm --version                                  # verify
```

If the standalone install already broke things, clean it up:

1. Delete the whole `AppData\Local\pnpm` directory.
2. Remove the `PNPM_HOME` user env var.
3. Strip the two `AppData\Local\pnpm` entries from the **User** `PATH`.
4. `pnpm` now resolves to corepack's shim (e.g. `C:\nvm4w\nodejs\pnpm`).

pnpm will still recreate `AppData\Local\pnpm` as a **plain package store** (no shims, no installer) — that's expected and harmless. The binary comes from corepack (Node's install dir), not from that directory.

> Note: tools installed globally by the old standalone pnpm (`pi`, `gemini`, `qwen` at `AppData\Local\pnpm`) are removed in step 1. Reinstall what you need (`pnpm add -g <pkg>`). `pi` also lives under nvm (`C:\nvm4w\nodejs\pi`) and is unaffected.
