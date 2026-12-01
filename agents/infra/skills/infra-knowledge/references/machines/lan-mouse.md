# Lan Mouse: Linux (ubugrill) ↔ Mac (jMacAir)

Status: **läuft** ✅ — Linux steuert den Mac (Mac links positioniert, Maus über linken Bildschirmrand).

## Installation

### Linux (ubugrill)
- Source: `~/code/lanmouses/.links/lan-mouse/` (v0.11.0)
- Build: `cargo build --release` (GTK4 + libadwaita dev-Pakete nötig)
- Binary: `~/.local/bin/lan-mouse`
- Desktop Entry: `~/.local/share/applications/de.feschber.LanMouse.desktop` + Icon in `~/.local/share/icons/hicolor/scalable/apps/`
- Config: `~/.config/lan-mouse/config.toml`, Cert: `~/.config/lan-mouse/lan-mouse.pem`

### Mac (jMacAir, macOS 27.0)
- Source: `~/code/clones/lan-mouse` (GitHub clone)
- Build: `cargo build --release` — **non-interactive SSH kennt `/opt/homebrew/bin` nicht** → immer `export PATH=/opt/homebrew/bin:$PATH` voranstellen
- Binary: `~/.local/bin/lan-mouse`
- Config: `~/.config/lan-mouse/config.toml`

## Betrieb

### Linux: systemd-Service (empfohlen, wie in der offiziellen README)
`~/.config/systemd/user/lan-mouse.service` (ExecStart auf `~/.local/bin/lan-mouse daemon`):
```
systemctl --user daemon-reload
systemctl --user enable --now lan-mouse.service
```
Startet automatisch mit der grafischen Session.

### Linux manuell starten/stoppen
```
nohup ~/.local/bin/lan-mouse > ~/.cache/lan-mouse.log 2>&1 &
pkill -f lan-mouse
```

### Mac: LaunchAgent (empfohlen!)
`~/Library/LaunchAgents/de.feschber.LanMouse.plist` mit RunAtLoad + KeepAlive:
```
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/de.feschber.LanMouse.plist   # start
launchctl bootout gui/$(id -u)/de.feschber.LanMouse                                  # stop
```
Läuft direkt unter launchd (Parent PID 1), startet beim Login, kein Terminal nötig.

### CLI (gegen laufenden Daemon)
```
lan-mouse cli list|activate|deactivate|set-host|set-ips|set-position|authorize-key|save-config
```

## Pairing (DTLS-Fingerprints)
Fingerprint des eigenen Certs:
```
openssl x509 -in ~/.config/lan-mouse/lan-mouse.pem -noout -fingerprint -sha256 | sed 's/.*=//;s/://g' | tr 'A-F' 'a-f' | sed 's/../&:/g;s/:$//'
```
Gegenseitig autorisieren: `lan-mouse cli authorize-key <fingerprint> <name>` + `save-config`
- Linux (ubugrill): `97:9d:6d:...:91:96`
- Mac (jmacair): `be:81:d6:f5:...:52:0a`

## Aktuelle Konfiguration
- Linux: Client 0 = `jmacair.ray` / `192.168.1.102`, Position **left**, aktiv
- Mac: Client 0 = `ubugrill` / `192.168.1.100`, Position left
- Port UDP 4242, beide im LAN 192.168.1.x

## Learnings / Gotchas

1. **macOS Accessibility-Permission zwingend nötig** für Input-Emulation. Ohne: Daemon fällt auf `dummy` Backend zurück. Symptom: Events kommen an (Log zeigt motion-Events), aber Maus bewegt sich nicht.
2. **Permission nur am Mac selbst erteilen** (System Settings → Privacy & Security → Accessibility → lan-mouse per ⌘⇧G `~/.local/bin` hinzufügen). Geht NICHT per SSH (TCC/SIP).
3. **Mac-Daemon per LaunchAgent starten, nie per SSH-nohup**: per SSH gestartet greifen TCC-Berechtigungen nicht. Und: per `open` gestartet hängt der Prozess an einem Terminal-Fenster → Terminal-Beenden killt lan-mouse. LaunchAgent ist die saubere Lösung.
3b. **Linux analog: systemd-user-Service** (offiziell empfohlen, `service/lan-mouse.service` als Vorlage) statt nohup.
4. **Nach Permission-Erteilung Daemon neu starten** — Backend wird nur beim Start gewählt.
5. **Release-Bind** (wenn man auf Linux "gefangen" ist): `A+S+D+F` gleichzeitig. Oder remote: `lan-mouse cli deactivate 0`.
6. GUI-Prozess per `open` schreibt kein Logfile; macOS unified log zeigt lan-mouse nicht.
7. **macOS kann nur empfangen** (emulation), nicht senden (capture) — Capture-Fehler auf dem Mac ist normal.
8. mDNS-Hostnames auf dem Mac unzuverlässig (`could not resolve ubugrill`) → **immer IPs mit angeben**.
