# Shell Configs

Unified shell banner for all machines. Displays system info, resources, and service status on every terminal login.

## Architecture

```
~/.bashrc or ~/.zshrc
  └─ source ~/configs/shell/skalerc        ← single entry point (OS-agnostic)
       ├─ source skale_mac.sh              ← macOS data collector
       ├─ source skale_linux.sh            ← Linux data collector
       └─ shared display                   ← banner, resources, services (JS/Python/Docker/Nginx)
```

## Files

| File | Purpose |
|------|---------|
| `skalerc` | Main entry point — colors, banner, shared service detection |
| `skale_mac.sh` | macOS data collector (vm_stat, sysctl, ipconfig) |
| `skale_linux.sh` | Linux data collector (free, lscpu, /etc/os-release) |

## Installation

Add to your shell config:

**bash** (`~/.bashrc`):
```bash
[[ -f ~/configs/shell/skalerc ]] && source ~/configs/shell/skalerc
```

**zsh** (`~/.zshrc`):
```bash
[[ -f ~/configs/shell/skalerc ]] && source ~/configs/shell/skalerc
```

## Environment Variables

| Variable | Effect |
|----------|--------|
| `SKIP_BANNER=1` | Suppress banner entirely |
| `FORCE_BANNER=1` | Force banner in non-interactive shells |

## Performance

~170–470ms depending on machine. Slow calls (npm/pnpm/bun versions) are background-cached to `~/.cache/skale_versions` (1hr TTL). External IP cached to `~/.cache/skale_external_ip` (5min TTL, async refresh).

## What It Shows

```
  User:        pi@pi5-16g
  Network:     192.168.0.144 (ext: 194.96.243.147)
  OS:          Debian GNU/Linux 13 (trixie)
  Kernel:      6.18.29+rpt-rpi-2712 (arm64)
  CPU:         4x Cortex-A76 @2.4GHz

                total     used     free  used%
  DISK           917G      70G     810G     8%
  RAM            15Gi    937Mi     13Gi     5%

  Services ──────────────────────────────────
  ● JS         node v24.15.0 · npm 11.12.1 (idle)
  ● Python     Python 3.13.5
  ○ Docker     v29.5.2 (0 containers)
  ● Nginx      v1.26.3 active (www-data, 2 sites)
```

## Adding a Service

Add detection logic in `skalerc` under the Services section. Follow the pattern:

```bash
if command -v mytool &>/dev/null; then
    _ver=$(mytool --version 2>/dev/null)
    printf "  %s %-10s %s\n" "$(_dot_ok)" "MyTool" "$_ver"
else
    printf "  %s %-10s %s\n" "$(_dot_no)" "MyTool" "${C_D}not installed${C_RS}"
fi
```
