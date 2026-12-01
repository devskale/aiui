# amp-old (ehemals amp)

**Discovered:** 2026-03-05
**Updated:** 2026-08-16 (fleet /health)
**Status:** ⚠️ 2026-09-20 nicht mehr erreichbar (Port 22 timeout); Doku archiviert

> Der SSH-Alias `amp` zeigt seit 2026-09-20 auf die neue Instanz `ampere-1`.
> Diese alte Instanz ist per `amp-old` erreichbar (falls wieder online):
> `HostName amp.skale.dev` (130.61.130.149).

```
login: ssh amp-old
ssh: amp.skale.dev (130.61.130.149)
hostname: ampere
ext: amp1.mooo.com, kontext.one  (HTTPS services); amp.skale.dev = SAN on amp1 cert (:443)
os: Ubuntu (Oracle Cloud - Ampere ARM64)
cpu: Neoverse-N1 (4 cores, ARM64)
ram: 24GB
disk: 97GB (49% used)
```

## Services

| service | port | url | desc |
|---------|------|-----|------|
| nginx | 443/80 | https://amp1.mooo.com | reverse proxy, SSL |
| ollama | 11434 | https://amp1.mooo.com:11444/ | LLM inference (Bearer token auth) |
| next.js | 3001 | https://kontext.one | web app (inzwischen: kontext.one → ubugrill via amd-Tunnel, siehe ubugrill.md) |
| syncthing | 8384 | https://amp1.mooo.com/syncthing/ | Syncthing leaf (v2.1.1, ARM64) — skaleshare synced from amd1 hub (added 2026-07-09). Device `2XTXMAE` am **2026-09-29** aus der Hub-Config entfernt — Nachfolger: ampere-1 (`3O7W26J`), siehe [amp.md](./amp.md) |
| **health** | 443 | /health | Fleet health JSON (via SNI stream-proxy → 8443 vhost; `/var/lib/health/health.json`, `health-gen.timer` 60s) |

## Ollama Models

| model | size | type |
|-------|------|------|
| gemma3:1b | 815 MB | chat |
| qwen3.5:0.8b | 1.0 GB | chat |
| nomic-embed-text | 274 MB | embedding |
| embeddinggemma | 621 MB | embedding |
| Qwen3-Embedding-0.6B | 639 MB | embedding |
| jina-embeddings-v2-base-de | 322 MB | embedding |

## Nginx Sites

| domain | port | target | desc |
|--------|------|--------|------|
| amp1.mooo.com | 443 | static | default site |
| amp1.mooo.com | 3000 | localhost:3001 | Next.js app |
| amp1.mooo.com | 11444 | localhost:11434 | Ollama API (Bearer auth) |
| kontext.one | 443 | localhost:3001 | Next.js app |

## Code

```
/home/ubuntu/code/
├── ollama/           # Ollama source
├── llama.cpp/        # llama.cpp build
├── inference_hub/    # inference code
├── python-utils/     # shared packages
├── skale-skills/     # skills
├── klark0/           # synced files
├── ww_private/       # vergabepilot (Django)
└── docker/           # docker configs
```

## Notes

- Oracle Cloud Ampere (ARM64) — free tier
- Ollama runs natively (not Docker)
- Bearer token required for Ollama API: `Bearer test23@test34`
- Docker installed but no containers running
- Syncthing leaf node (v2.1.1); GUI at https://amp1.mooo.com/syncthing/ (user `skale`). Behind a two-tier nginx: 443 is an `ssl_preread` stream router → 8443 (TLS termination). See `~/configs/docs/syncthings.md`.
- `autoUpgradeIntervalH=0` (auto-upgrade disabled; tarball build + `ProtectSystem=full` make it fail anyway).
