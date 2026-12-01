service files for

- uniioai-proxy
- health-gen (per-host: edit the `__SERVICES__`/service list in health-gen.sh — amd/amd2/amp/lubu each watch their own services; deployed to `/usr/local/bin/health-gen.sh`)

## fleet-gen (2026-09-29) — Fleet-Monitor auf amp

- `fleet-gen.sh` → deployed `/usr/local/bin/fleet-gen.sh` auf **amp** (root via systemd)
- `fleet-gen.service` + `fleet-gen.timer` (60 s) → `/etc/systemd/system/` auf amp
- Prüft **amp lokal** (/proc) + **amd1/amd2 über den öffentlichen Pfad**
  (`https://amd.skale.dev/health`, `https://amd2.skale.dev/health`, curl 6 s)
- v2.1 (2026-09-29): + **ubugrill/pi5/lubu via SSH-Metriken**, + **dgx via 2-Hop-Kette**
  `amp → ubugrill → ray-mesh → dgx` (TCP-Realität — bewusst NICHT `ray ping`, s.
  `docs/rayfish-mesh.md` Falle 1), + `ray status` auf ubugrill (Peers dgxp/jmacair)
- Output: `/var/lib/fleet/fleet.json` (+ `history.jsonl` ~7 Tage, `state.txt` down-since)
- Serviert: **https://amp.skale.dev/dashboard** (nginx-Site `amp.skale.dev`: `/dashboard/`
  → `/var/www/dashboard/`, `/fleet.json` → `/var/lib/fleet/`; HTML-Quelle: `dashboard/`)
- Motivation: amd-1-Vorfall 2026-09-29 (Host-Netzwerk-Wedge, 15 h unbemerkt — siehe
  `machines/amd1.md`) → DOWN muss innerhalb Minuten sichtbar sein

## rayfish (2026-10-05) — Linux-Mesh-Peers (ubugrill, pi5, dgx)

- `rayfish.service` → `/etc/systemd/system/rayfish.service`
- `rayfish-mtu.conf` → `/etc/systemd/system/rayfish.service.d/mtu.conf` (MTU-Falle 2:
  Pakete >~1280 B blackholen — Doku `../docs/rayfish-mesh.md`)
- Setup-Reihenfolge (Beispiel pi5, 2026-10-05): ray-Binary via rayfish.xyz/install.sh
  (RAY_VERSION=v-Tag!) → Unit + Drop-in → daemon-reload → enable --now →
  `ray up` → `ray join <heal-key>` (approval-frei) → ssh-Alias `dgx` (dgxp.ray)
- Mac (jmacair) läuft stattdessen über LaunchDaemon `com.rayfish.vpn` (KeepAlive)
- Release-Check vor Upgrades: `../scripts/ray-preflight.sh <vTag>`

## krdp + x11vnc (2026-10-07) — ubugrill Remote-Desktop (Wayland)

- `krdp.service` → **User-Unit** `~/.config/systemd/user/krdp.service` (nicht /etc!)
  — `systemctl --user enable --now krdp.service`; gebunden an `graphical-session.target`
- Warum: Session ist Plasma **Wayland** — x11vnc kann Wayland-Desktops prinzipiell nicht
  spiegeln (nur XWayland-Fenster). KRDP (krdpserver --plasma) ist die KDE-Antwort dafür.
- Login: User `hans`, Passwort in `~/.config/krdp/env` (`KRDP_PASSWORD=…`, chmod 600)
  — **nicht im Repo** (gitignored als `services/krdp.env`)
- TLS: self-signed 10 Jahre, `~/.local/state/krdp/krdp.{crt,key}`:
  `openssl req -x509 -newkey rsa:2048 -keyout krdp.key -out krdp.crt -days 3650 -nodes -subj '/CN=ubugrill-tailscale'`
- Reach: RDP auf **Tailscale-IP :3389** (aktuell `100.126.6.68` — IP bei Re-Registrierung
  prüfen! Die alte Unit stand auf 100.85.245.10 und konnte nie binden)
- Client: Remmina / mstsc / macOS „Windows App“ → `<tailscale-ip>:3389`, Cert einmal akzeptieren
- `x11vnc.service` → **DEPRECATED**, deployed `/etc/systemd/system/`, **disabled**.
  Ursache des 317k-Restart-Loops (5s-Takt, alle 5s 4 Log-Zeilen): falsche XAUTHORITY
  (`/run/user/1000/.Xauthority` existiert nie — echte Datei heißt pro Login anders,
  z. B. `xauth_KHIjgt` → `-auth guess` wäre der Fix) + Wayland + alte Tailscale-IP.
  Korrigierte Fassung liegt hier für den Fall eines X11-Sessions-Fallbacks —
  die feste `Environment=XAUTHORITY=…`-Zeile ist entfernt (`-auth guess` findet
  die pro Login benannte Datei selbst).

- `./deploy.sh` — deployet alles (Script + Units + Dashboard-HTML) auf amp, startet Timer neu, Live-Check
- `./deploy.sh --dashboard-only` — nur das Dashboard-HTML
