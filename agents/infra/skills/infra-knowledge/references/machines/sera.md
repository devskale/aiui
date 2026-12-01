# sera

**Discovered:** 2026-03-05

```
login: ssh sera
hostname: sera
ext: 46.225.224.213
os: Ubuntu Server
kernel: 6.8.0-101-generic (x86_64)
cpu: AMD EPYC-Genoa (4 cores)
ram: 8GB
disk: 150GB (15% used)
```

## Services

| service | port | desc |
|---------|------|------|
| nginx | 80/443 | reverse proxy |
| openclaw-gateway | 18789 | multi-platform messaging bridge (Signal, Discord, Telegram, WhatsApp) |
| java (signal-cli) | 8080 | Signal messaging daemon (localhost) |
| tailscaled | - | Tailscale VPN |

## User Services

| service | desc |
|---------|------|
| openclaw-gateway | OpenClaw Gateway v2026.3.1 (messaging bridge) |

## OpenClaw Gateway

Multi-platform messaging bridge:
- **Signal:** +4369020047988
- **Discord:** bot @sera
- **Telegram:** @SeraMonoBot
- **WhatsApp:** connected

## Nginx Sites

| site | desc |
|------|------|
| openclaw-gateway | proxy to gateway on :18789 |

## Code

```
/home/sera/code/
├── openclaw/       # OpenClaw source
├── gogcli/         # Go/G CLI tools
├── pi-mono/        # project
└── skale-skills/   # skills
```

## Web Roots

```
/var/www/
├── html/
├── openclaw/
└── seraagent/
```

## Notes

- VPS/hosted server (external IP: 46.225.224.213)
- Uses Tailscale for VPN access
- No Docker running
- OpenClaw Gateway is a self-hosted messaging bridge
