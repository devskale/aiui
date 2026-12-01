# uart-hans

**Discovered:** 2026-03-05

```
login: ssh uart-hans
hostname: UART
ext: uart.mooo.com, 91.99.105.236
os: Ubuntu Server
kernel: 6.8.0-100-generic (x86_64)
cpu: AMD EPYC-Genoa (8 cores)
ram: 16GB
disk: 300GB (/) + 98GB (/mnt/HC_Volume_104598129)
```

## Services

| service | port | url | desc |
|---------|------|-----|------|
| nginx | 80/443 | https://uart.mooo.com | reverse proxy, SSL (Let's Encrypt) |
| next.js | 3000 | localhost | unique-art-poc app (PM2, currently stopped) |

## Nginx Routes

| path | target | desc |
|------|--------|------|
| / | localhost:3000 | Next.js app |

## Code

```
/home/hans/code/
├── uart/         # Next.js app (unique-art-poc)
│   ├── app/      # Next.js app router
│   ├── components/
│   ├── lib/
│   └── public/
└── usart/        # (empty)
```

## App: unique-art-poc

- **Stack:** Next.js 16 + React 19 + TailwindCSS 4
- **PM2:** ecosystem.config.js configured
- **Status:** Currently not running
- **Features:** Google Generative AI, Pollinations

## Notes

- Minimal VPS setup
- QEMU VM (Hetzner or similar)
- No Docker, no Ollama
- App managed via PM2 but currently stopped
