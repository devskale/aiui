# tu

**Discovered:** 2026-03-05

```
login: ssh tu (requires TU Wien VPN for port 22)
hostname: rag-eval2
ext: rageval.ds-ifs.tuwien.ac.at
os: Ubuntu Server
kernel: 6.8.0-101-generic (x86_64)
cpu: AMD EPYC 7542 (4 vCPU)
ram: 24GB
disk: 96GB (46% used)
```

## Services

| service | port | url | desc |
|---------|------|-----|------|
| nginx | 443 | https://rageval.ds-ifs.tuwien.ac.at | reverse proxy, SSL (Let's Encrypt) |
| robotni-arq | 5555 | /api/ | ARQ background job scheduler (internal) |
| dufs | 5001 | /disk/klark0/ | WebDAV file server |
| redis | 6379 | localhost | key-value store |

## Nginx Routes

| path | target | desc |
|------|--------|------|
| / | /var/www/html | static |
| /api/ | localhost:5555 | Robotni ARQ API |

## Code

```
/home/hwaldherr/code/
├── python-utils/     # robotni_arq package
├── dufs/             # WebDAV files (klark0)
├── klark0/           # synced files
└── python-openutils/
```

## Access

- **HTTPS:** https://rageval.ds-ifs.tuwien.ac.at (public)
- **WebDAV:** http://rageval.ds-ifs.tuwien.ac.at:5001/disk/klark0/ (public, no auth)
- **SSH:** Port 22 requires TU Wien VPN connection
- **Praktisch (Owner 2026-11-23): nur vom Mac aus erreichbar** — nur dort ist das TU-VPN
  konfiguriert; von ubugrill/amd/pi5/lubu gibt es keinen Weg zu tu. Messungen/Updates auf tu
  daher vom Mac aus starten (z. B. uv-Version/Lock-Revision, Issue uv-lock-revision-pingpong-uniinfer).

## Notes

- TU Wien VM (VMware)
- No Docker - services run directly
- dufs WebDAV has no auth configured (open access)
