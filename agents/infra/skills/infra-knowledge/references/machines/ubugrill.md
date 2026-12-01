# ubugrill (grillubu) — grillgasse

The grill-location Linux box. Reached **without Tailscale** via a reverse SSH
tunnel through **amd** (CGNAT makes direct inbound impossible).

| | |
|---|---|
| **location** | grillgasse (separate site, not home) |
| **uplink** | Drei (Hutchison 3) 4G — CGNAT; **neuer Router seit 2026-10-20** (grill-LAN jetzt `192.168.1.0/24`, GW `.1`; alter Tenda 4G06 a.D.) |
| **OS host** | `ubugrill`, user `hans`, grill-LAN IP `192.168.1.100` (war `192.168.0.165` bis Router-Wechsel 2026-10-20) |
| **primary access** | `ssh ubugrill` (reverse tunnel via amd) |
| **alt access** | `ssh -p 22001 amd.skale.dev` (public) · `ssh tail-ubugrill` (dormant Tailscale alias) |
| **tailscale** | **läuft wieder** — IP `100.126.6.68` (Watchdog-Approval-Hop vom Mac, mesh-unabhängig) |
| **ssh key** | `~/.ssh/ubugrill` (hans@ubugrill), key-only auth enforced |

---

## grill-LAN nach Router-Wechsel (2026-10-20)

Neuer Router → neues Subnetz `192.168.1.0/24` (vormals `192.168.0.0/24`):

| host | IP | Hinweis |
|---|---|---|
| ubugrill | `192.168.1.100` | DHCP | 
| jMacAir (Mac) | `192.168.1.102` | **DHCP-reserviert, stabil**; `ssh mac` (Mesh) / `ssh mac-lan` (Fallback) |
| Gateway/DNS | `192.168.1.1` | rayfish: `ray config set dns-upstreams 192.168.1.1,9.9.9.9` (persistiert Router-IP!) |

Mesh-Folgeschäden des Wechsels + Hardening: **Falle 4** in [`../docs/rayfish-mesh.md`](../docs/rayfish-mesh.md)
(Watchdogs prüfen jetzt alle Peers, ubugrill hat eigenen `ray-watchdog.timer`).

## Why not plain DDNS + port-forward? → CGNAT

The grill 4G connection is **carrier-grade NAT (CGNAT)** — confirmed at the
router level (not just whois):

- **Tenda WAN IP = `10.16.184.40`** (private) — the Tenda itself sits behind
  Drei's CGNAT. (`91.141.108.21` reported by `curl ip.me` is Drei's *shared*
  NAT-pool gateway, not grill's.)
- **No public IPv4** → inbound port-forwarding on the Tenda is useless (the
  internet can't route to grill's CGNAT address).
- **No public IPv6** either — Drei rolled out v6 (AS12635 is "IPv6-only"), but
  the Tenda 4G06 ships with IPv6 disabled; enabling it is a possible future
  path (would give a public v6 → AAAA DDNS), untested.

So DDNS-to-grill is impossible over IPv4. CGNAT only blocks **inbound**;
**outbound** works fine — which is exactly what the reverse tunnel exploits.

## Solution — reverse SSH tunnel via amd

```
grillubu (Drei 4G, CGNAT) ──ssh OUT──▶ amd (Oracle Cloud, public)
                                        holds reverse forward → 127.0.0.1:22001
                                                                     ▲
you (anywhere) ──ssh -J amd─────────────┘   (ProxyJump: amd → localhost:22001 → grillubu:22)
        └─ or directly: ssh -p 22001 amd.skale.dev  (public variant, :22001 open in OCI+ufw)
```

grillubu dials **out** to amd (CGNAT-permitted) and holds reverse SSH forwards
exposing grillubu services on amd's localhost:

| amd listen | → grillubu | purpose |
|---|---|---|
| `127.0.0.1:22001` | `:22` | SSH access (`ssh ubugrill`) |
| `127.0.0.1:22080` | `:80` | HTTP — **kontext.one** ingress (2026-08-19, amp decommissioned) |

No public IP, no Tailscale, no new domain needed.

### amd side — restricted `rtunnel` user + open port

- User `rtunnel` (nologin shell, password locked). Its `authorized_keys` locks
  grillubu's dedicated `~/.ssh/rtunnel_amd` key to **only** the reverse listen:
  ```
  restrict,port-forwarding,permitlisten="127.0.0.1:22001",permitlisten="127.0.0.1:22080" ssh-ed25519 ... grillubu-rtunnel
  ```
  (no shell, no pty, no other forwards; 22080 added 2026-08-19 for kontext.one HTTP ingress)
- amd has `GatewayPorts yes`, so the bind lands on `0.0.0.0:22001` (public).
  It is **de-facto localhost-only** because both firewalls below block public
  `:22001` unless explicitly opened (see variant B).
- **OCI ingress** (console, Security List): `0.0.0.0/0 · TCP · 22001`.
- **Host firewall (ufw) on amd**: `sudo ufw allow 22001/tcp`.
- Both must be open for the **public** variant; the ProxyJump variant works even
  with `:22001` firewalled (it reaches localhost on amd).

### grillubu side — persistent systemd/autossh + key-only hardening

- Dedicated tunnel key: `~/.ssh/rtunnel_amd` (ed25519, no passphrase).
- systemd unit **`grill-rtunnel.service`** runs autossh, auto-reconnects on 4G
  drops, survives reboot (`Restart=always`, `ServerAliveInterval=30`).
- **Key-only auth** (now that `:22001` is public): `/etc/ssh/sshd_config.d/00-grill-hardening.conf`
  → `PasswordAuthentication no`. **Gotcha:** Ubuntu's `50-cloud-init.conf` sets
  `PasswordAuthentication yes`, and sshd is **first-wins** — so the override
  must live in a file sorting *before* `50-` (i.e. `00-`), and the cloud-init
  line must be neutralized, or it silently wins.

Artifact files (versioned in this repo):
- [`systemd/grill-rtunnel.service`](../systemd/grill-rtunnel.service)
- [`scripts/grill-rtunnel-setup.sh`](../scripts/grill-rtunnel-setup.sh) (one-shot installer)

## kontext.one ingress via amd (since 2026-08-19, replaces dead amp)

amp (Oracle ARM64, former kontext.one front) is decommissioned. amd took over
as public ingress:

```
browser → https://kontext.one → amd nginx :443 (certbot TLS)
         → proxy_pass 127.0.0.1:22080 → SSH tunnel → grillubu nginx :80
```

- amd vhost: `/etc/nginx/sites-available/kontext.one` (artifact:
  [`nginx/amd/kontext.one.conf`](../nginx/amd/kontext.one.conf))
- DNS: `kontext.one` A → `138.2.179.13` (amd) @ porkbun
- grillubu nginx serves the maintenance page on `:80`; later proxies the app.
- Port 22080 binds wildcard (GatewayPorts yes) but is blocked inbound by
  OCI ingress + ufw — de-facto localhost-only on amd, same pattern as 22001.

## How to reach

```sshconfig
# ~/.ssh/config (also in configs/ssh/config)
Host ubugrill
  ProxyJump amd
  HostName localhost
  Port 22001
  User hans
  IdentityFile ~/.ssh/ubugrill
  ServerAliveInterval 30
```
- **`ssh ubugrill`** — variant A (ProxyJump via amd → localhost:22001 → grillubu). Most locked-down.
- **`ssh -p 22001 hans@amd.skale.dev`** — variant B (public `:22001`, any machine, no ProxyJump config).
- `ssh tail-ubugrill` — dormant Tailscale/LAN alias (Tailscale removed 2026-08; won't connect unless re-installed).

### Outbound: ubugrill → lubu (added 2026-09-16)

From grillubu, `ssh lubu` reaches the lubuntu box at Neusiedl **directly**
(outbound through CGNAT is fine; `pind.mooo.com:2225` is lubu's public
port-forward). Dedicated key `~/.ssh/lubu`, pubkey lives in woodmastr's
`authorized_keys` on lubu (see [`machines/lubu.md`](lubu.md)).

```
Host lubu
  HostName pind.mooo.com
  User woodmastr
  Port 2225
  IdentityFile ~/.ssh/lubu
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
```

## Proof — works with Tailscale REMOVED

Verified after Tailscale was purged from grillubu (tailnet = mac + pixel3):

| path | result |
|---|---|
| `ssh tail-ubugrill` (old Tailscale alias) | ❌ dead (`Could not resolve ubugrill.local`) |
| amd `:22001` listener | ✅ still up (the tunnel never used Tailscale) |
| `ssh ubugrill` (reverse tunnel) | ✅ `host=ubugrill user=hans`, `grill-rtunnel: active` |
| `ssh -p 22001 amd.skale.dev` (public) | ✅ `host=ubugrill` |

`grill-rtunnel` connects to `amd.skale.dev` over the public 4G link — fully
Tailscale-independent.

## Security

- `:22001` is public on amd (OCI + ufw) → exposes grillubu's sshd. Mitigated:
  grillubu is **key-only** (`PasswordAuthentication no`), amd's `rtunnel` user
  is shell-locked to the single forward, and the client always uses hans's key.
- amd's `fail2ban` (`f2b-sshd`) does **not** cover `:22001` by default — consider
  adding a jail if brute-force noise appears.
- The tunnel key (`rtunnel_amd`) is grillubu-only; hans's normal key
  (`~/.ssh/ubugrill`) is separate.

## Maintenance / troubleshooting

- **Service status:** `ssh ubugrill 'systemctl status grill-rtunnel'`
- **Re-check listener:** `ssh amd 'ss -tlnp | grep 22001'`
- **Reinstall the unit** (after grillubu reinstall): copy the unit + run
  `scripts/grill-rtunnel-setup.sh` (needs hans's sudo pw).
- **Tunnel dies / won't bind:** check `systemctl status grill-rtunnel` on
  grillubu; `ExitOnForwardFailure=yes` exits if the port can't bind (e.g. a
  stale tunnel) — systemd restarts it within 10 s.
- **amend `rtunnel` key on amd:** edit `/home/rtunnel/.ssh/authorized_keys`
  (keep the `restrict,port-forwarding,permitlisten="127.0.0.1:22001"` prefix).

## Desktop & power policy — "server mode" (2026-09-15)

grillubu doubles as a **desktop (KDE Plasma 5.27 on X11, dual 2560x1440)** and
a **long-running server**. Policy: the machine must **never sleep**, the
screens may turn off.

### Power: never suspend, screen off after 60 min

- **Suspend made impossible system-wide** (belt & suspenders, survives KDE
  config drift): `sudo systemctl mask sleep.target suspend.target
  hibernate.target hybrid-sleep.target`. Verified: `systemctl suspend` →
  `Access denied`; hibernate fails anyway (no EFI resume setup).
- **KDE powerdevil profile** `~/.config/powermanagementprofilesrc`:
  - `[AC][DPMSControl] idleTime=3600` (seconds) → **screens off after 60 min
    idle**, `lockBeforeTurnOff=0` (no lock on blank; same for Battery/
    LowBattery profiles, though the box has no battery).
  - Removed the `SuspendSession` (was: suspend after 15 min idle!) and
    `DimDisplay` actions from all profiles.
- logind untouched (defaults: `IdleAction=ignore`).
- **Live-validated 2026-09-15**: temporarily set `idleTime=15`, screens went
  `Off` at exactly t=15s while uptime stayed continuous; powerdevil accepts
  sub-minute values unclamped (handy for testing). Restored to 3600.
- **Journal cap** so weeks-long uptime doesn't bloat disk:
  `/etc/systemd/journald.conf.d/90-maxuse.conf` → `SystemMaxUse=2G`
  (was 4G and growing).

### KDE quirks on a weeks-long session

- **Black wallpaper after ~7 days uptime**: plasmashell's wallpaper renderer
  glitches; config + image file are fine. Fix (harmless, windows survive):
  `systemctl --user restart plasma-plasmashell.service`.
- **kwin compositor wedge after DPMS cycling** (seen 2026-09-15 after rapid
  force-off/on test on the RX 580): black desktop, hardware cursor still
  visible, system "slow" (software rendering) but CPU/mem normal, no kernel
  GPU errors. Fix: `DISPLAY=:0 setsid nohup kwin_x11 --replace &` — windows
  survive. When testing DPMS, avoid rapid off/on loops on this box.
- **Taskbar on both monitors**: original panel = containment `3`
  (lastScreen=0). Clone = containment `30` (lastScreen=1, same 8 widgets:
  kscreen, kickoff, pager, icontasks, marginsseparator, systemtray,
  digitalclock, minimizeall). Created via
  `qdbus org.kde.plasmashell /PlasmaShell evaluateScript`; gotcha:
  `Panel.screen` is **read-only** in 5.27 scripting — write
  `target.writeConfig("lastScreen", 1)` instead, then restart plasmashell.


### Clipboard im Wayland-Session (2026-10-21)

**Symptom:** pi (und jedes Wayland-Tool) meldet „Clipboard unavailable: install
wl-copy or check wayland access" — obwohl `wl-clipboard` installiert ist.

**Ursache 1 — wl-clipboard 2.2.1 (Ubuntu-Version) hängt unter Plasma Wayland.**
2.2.1 kann nur `wlr-data-control`; KWin bietet `ext-data-control-v1`. Ohne den
Daten-Control-Pfad legt `wl-copy` ein Dummy-Fenster an und **wartet auf
Tastatur-Fokus** — das setzt die Selection nie (KDE-Bug 509277 / 511840).
`wl-copy`/`wl-paste` blockieren endlos; pi killt sie nach 5 s und meldet
fälschlich „install wl-copy".

**Fix:** wl-clipboard **2.3.0** (22.03.2026) aus Source nach `/usr/local` —
enthält `ext-data-control-v1`-Support, braucht kein fokussiertes Fenster:

```bash
sudo apt-get install -y meson ninja-build wayland-protocols   # wayland-protocols >= 1.39
git clone --depth 1 --branch v2.3.0 https://github.com/bugaevc/wl-clipboard.git
cd wl-clipboard && meson setup build --prefix=/usr/local && ninja -C build
sudo ninja -C build install    # → /usr/local/bin (Vorrang vor /usr/bin)
```

`/usr/local/bin` liegt im PATH vor `/usr/bin` → neue Binaries gewinnen ohne
`hash -r`. Gegenprobe: `wayland-info | grep data_control` muss
`ext_data_control_manager_v1` zeigen (KWin: ja, `zwlr_data_control`: nein).
Damit funktionieren auch `wl-paste --watch` (cliphist) und `wl-paste --list-types`.

**Ursache 2 — falsches `XAUTHORITY` in der Shell.** `shell/skale_linux.sh`
hatte `export XAUTHORITY="$HOME/.Xauthority"` fest verdrahtet — die Datei
existiert unter Plasma **nie** (Wayland legt `/run/user/1000/xauth_<RAND>` an,
der Name wechselt pro Login). Folge: alle X11-Fallbacks (`xclip`, `xrandr`)
scheitern mit „Can't open display: :0" — pi fällt also auch nach dem
wl-copy-Fix nicht auf X11 zurück. Fix: nur setzen, wenn der Wert fehlt oder
auf eine nicht existierende Datei zeigt; vorhandene `/run/user/1000/xauth_*`
wird bevorzugt. Gleicher Fehler steckte in `services/x11vnc.service`
(feste `Environment=XAUTHORITY=…` → 317k-Restart-Loop, s. `services/README.md`).

**Merksatz:** unter Plasma Wayland ist „Datei da, aber Programm hängt" fast
immer das fehlende `ext-data-control-v1` — nicht ein fehlendes Paket.

**Ursache 3 — KWin spiegelt Wayland→X11 NICHT („says Copied! but did not copy").**
Nach Ursache 1+2 funktioniert `wl-copy` 2.3.0 (schreibt Wayland), aber **X11
bleibt leer**: `wl-copy → xclip` liefert „target STRING not available". KWin 6.6.6
brückt nur **X11→Wayland** (xclip→wl-paste ✔), nicht Wayland→X11. Genau das ist
der Grund, warum es „vorher ging und jetzt nicht mehr":

- **Vorher:** `wl-copy` 2.2.1 **hing** → pi Timeout → Fallback auf **xclip (X11)**
  → KWin brückte X11→Wayland → **beide** Clipboards bekamen den Wert → Paste
  funktionierte.
- **Jetzt:** `wl-copy` 2.3.0 kehrt sofort mit Exit 0 zurück (schreibt nur
  Wayland) → kein Fallback → X11-Seite (die herdr beim Paste liest) bleibt leer
  → „Copied!" aber nichts da.

**Fix — `wl-copy`-Wrapper, der auf BEIDE Clipboards spiegelt.** Der echte 2.3.0
lebt als `wl-copy.real`; `/usr/local/bin/wl-copy` ist ein Wrapper, der erst
`wl-copy.real` (Wayland) und dann `xclip -selection clipboard` (X11) füttert.
Beide Daemonisieren → Rückkehr sofort, Exit 0 = Erfolg bleibt erhalten. Der
Wrapper löst `XAUTHORITY` selbst (bevorzugt `/run/user/1000/xauth_*`, fällt auf
`$HOME/.Xauthority` zurück) und reicht `--type` an `wl-copy.real` durch (herdr
ruft `wl-copy --type text/plain;charset=utf-8`).

Der Wrapper liegt in `~/configs/scripts/wl-copy` (Source of Truth) und wird via
`sudo cp` nach `/usr/local/bin/wl-copy` installiert. Gegenprobe:
`echo -n X | wl-copy` → `wl-paste` **und** `xclip -o -t UTF8_STRING` zeigen beide X.

**Merksatz:** unter Plasma Wayland ist „Copied! aber nichts im Ziel" das
fehlende Wayland→X11-Bridging — nicht ein kaputtes `wl-copy`.


## klark0-dev — Entwicklermaschine (2026-10-07)

ubugrill ist die **Dev-Box für klark0** (Ad-hoc `pnpm dev`, amp-Muster: an wenn
gearbeitet wird, sonst 502).

| | |
|---|---|
| **Checkout** | `~/code/kontext.one/klark0` (Metarepo-Layout, Branch `dev`) |
| **Start/Stop** | `cd ~/code/kontext.one/klark0 && pnpm dev` (tmux) — Port 3000 |
| **URL** | **https://grill.skale.dev** (DNS → **amd**:443 LE-cert → Tunnel `:22080` → hiesiger nginx → `:3000`; dev aus = 502) |
| **DB** | `amp.skale.dev:15432/kontext_dev` (**auf amp**, leer frisch) |
| **Backend (Worker)** | pi5 via `https://rokkasa.com/rob/api` (Team-Setting in der App) |
| **Dateisystem** | `https://rokkasa.com/dufs` (Team-Setting in der App) |
| **Vhost** | `/etc/nginx/sites-enabled/ubugrill.skale.dev` (server_name ubugrill + grill.skale.dev) |
| **tempstation** | **https://grill.skale.dev/home/** — ESP32-C3-Die-Temp (Tasmota `.106`, `SetOption146`) ≈ Raumtemp via laufendem Offset-Sync gegen MTS200 `.105`; Dashboard (uPlot, zoom/pan), `/home/json`, `/home/history?days=N`; Service `tempstation.service` (5-min-Loop, median offset) -> `127.0.0.1:8090`, Log `~/code/embeddeds/log.csv` (~9 MB/Jahr), Code+Details `~/code/embeddeds/` (`PROJECT.md`) |
| **Statische Seite** | ehemalige grill.skale.dev-Startseite → `grill-static.skale.dev` |

- `.env.local` im Checkout (bak: `.env.local.bak`); AUTH_SECRET + DB-Creds
  stammen aus amps altem `~/code/klark0-dev/.env` (dev.kontext.one-Ära).
- Erst-Session (DB ist leer): User registrieren → Team-Settings Worker
  `https://rokkasa.com/rob/api` + Dateisystem `https://rokkasa.com/dufs`.
  *(2026-10-07 erledigt: Settings per STS geseedet, FS-Smoke auf /klark0 grün;
  Cross-Origin-403s+HMR-Block → `allowedDevOrigins: ["*.skale.dev"]` in
  next.config.ts — greift erst nach dev-Restart.)*
- Update-Rhythmus: `git pull && pnpm install`, dann dev neu starten.
- Bonus: ein Worker AUF ubugrill (E2E) erreicht die App direkt unter
  `http://localhost:3000` — kein Reverse-Tunnel nötig.
## HN kompakt — Daily-Podcast (2026-11-27)

Automatische Podcast-Pipeline (Brief → LLM-Skript → Phonon-TTS → MP3/RSS → Sync):

| Teil | Was |
|---|---|
| **Pipeline** | `~/code/audio/daily.sh` — systemd-timer `hn-daily.timer` täglich 07:30 (`Persistent=true`) |
| **Quellen** | HN (Algolia via `hn_digest.py`) + peep/X-Rolle (`peep`-CLI, Chrome-Cookies nativ, `peep_archive.py`) |
| **Writer** | `daily_write.py` — LLM-Streaming (uniinfer `tu@qwen-3.8-27b`, max_tokens 32000 — thinking model braucht Budget) |
| **Render** | `daily_render.py` — Phonon lokal (:8126), Teil 1 Anton / Teil 2 Annika, Zitat-Stimmen rotieren (Alba/Celia/Easton/Alicia), Snippet-Cache |
| **Publish** | `rss_publish.py` — MP3 + iTunes-RSS nach `/var/www/grill.skale.dev/podcast/` |
| **Sync** | `podcast_sync.sh` — rsync der letzten 7 Tage + Feed + Cover → **amd2** (`skale.dev/podcast/`) |
| **Feed** | `https://skale.dev/podcast/podcast.xml` (amd2, statisch; Master bleibt ubugrill) |
| **Episoden** | `~/code/audio/episodes/<YYYY-MM-DD>/` (brief.md, script.md, snippets/, episode.wav) |

Details: `~/code/audio/` (daily.json = Config). Spotify: Show per Claim anbinden
(8-stelligen Code an itunes:email im Feed) — **nicht** den 301-Redirect nehmen
(der ist fürs Verlassen von Spotify).

## Lan Mouse — Software-KVM mac ↔ ubugrill (2026-11-10)

**Edge-Switching:** Maus am **linken Rand von ubugrill** rausfahren → Cursor
auf dem **mac** (links); Tastatur folgt. Zurück: Maus an den rechten Rand des
mac oder Hotkey `Ctrl+Shift+Super+Alt`. Lan Mouse (feschber/lan-mouse, Rust,
DTLS) statt Synergy/Deskflow gewählt — Wayland-first, libei-Support, low latency.

| | |
|---|---|
| **mac** (Empfänger, links) | `/Applications/Lan Mouse.app` v0.11.0, Daemon lauscht UDP `:4242`, Menu-Bar-App (kein Dock-Icon) | 
| **ubugrill** (Sender, rechts) | `~/.local/bin/lan-mouse` v0.11.0 (Release-Binary), Daemon mit **libei** (Emulation) + **input-capture-portal** (Capture) — KDE Plasma 6.6.6 Wayland | 
| **mac-Config** | `~/.config/lan-mouse/config.toml` — Client `ubugrill` (192.168.1.100, Position right), ubugrill-Fingerprint autorisiert | 
| **ubugrill-Config** | `~/.config/lan-mouse/config.toml` — Client `mac` (192.168.1.102, Position **left**, `activate_on_startup = true`) | 
| **Daemon-Log ubugrill** | `/tmp/lan-mouse.log` | 

### Setup-Notizen

- **mac-Install**: Release-Zip `lan-mouse-macos-arm64.zip` → `/Applications/`,
  `xattr -rd com.apple.quarantine "Lan Mouse.app"`. Accessibility-Permission
  wird beim ersten Start angefragt (System Settings → Privacy → Accessibility).
- **ubugrill-Install**: Release-Binary `lan-mouse-linux-x86_64` → `~/.local/bin/lan-mouse`.
  Nicht in Ubuntu-Quellen (Deskflow wäre es, Lan Mouse nicht).
- **DTLS-Pairing**: gegenseitige Fingerprint-Autorisierung in den
  `[authorized_fingerprints]`-Sektionen der Configs (mac-Fingerprint `E9:35:B7:2F…`,
  ubugrill-Fingerprint `55:D6:75:35…`). Einmalig, danach steht die Verbindung.
- **KDE/libei**: Beim ersten Daemon-Start fragt KDE nach Input-Emulation-Freigabe
  (libei) — einmal erlauben. `wlr-virtual-pointer`-Warnung im Log ist normal
  (KDE nutzt libei statt wlroots).
- **Daemon-Start ubugrill — systemd-User-Service (2026-11-10)**:
  `~/.config/systemd/user/lan-mouse.service` (`ExecStart=%h/.local/bin/lan-mouse daemon`,
  `WAYLAND_DISPLAY=wayland-0`, `Restart=on-failure`, enabled). Start/Stop/Status:
  `systemctl --user {start,stop,status} lan-mouse`; Log: `journalctl --user -u lan-mouse`.
  Client 0 wird per `activate_on_startup = true` automatisch aktiviert.
  Läuft erst nach Login in die Plasma-Session (User-Service).
- **mac-Start / Einschaltknopf**: `lan-mouse-toggle` (Symlink `~/.local/bin/lan-mouse-toggle`
  → Source of Truth `~/configs/scripts/lan-mouse-toggle.sh`) — ohne Argument = toggle,
  sonst `on` / `off` / `status`. Alternativ wie gehabt `open "/Applications/Lan Mouse.app"`
  (Daemon + Menu-Bar-Icon).

### Live validiert (2026-11-10)

Edge-Switch ubugrill → mac funktioniert: Cursor wandert am linken Rand auf den
mac, Tastatur folgt, Rückweg per Hotkey. Beide Daemon-Backends grün:
`emulation backend: libei`, `capture backend: input-capture-portal`.
Off→On-Restart des mac-Daemons via `lan-mouse-toggle` geraucht — Daemon lauscht
wieder auf UDP :4242; ubugrill-Daemon verbindet beim nächsten Edge-Switch neu.

### TODO

- [ ] Autostart mac: „Open at Login" für Lan Mouse.app (System Settings →
  General → Login Items), falls Dauerbetrieb gewünscht — oder `lan-mouse-toggle on`
  manuell nach Login.

## Optional / TODO

- ~~`grill.skale.dev` CNAME → `amd.skale.dev`~~ — **verworfen 2026-10-07:**
      der Hostname ist jetzt die klark0-dev-App (Vhost → :3000). Tunnel-Variante B
      bleibt `ssh -p 22001 amd.skale.dev`.
- [ ] (done — see "Live-validated" above; re-test recipe: set `idleTime=15`,
      wait 20 s hands-off, `xset q | grep 'Monitor is'` → `Off`, restore 3600.)
- [ ] Test enabling IPv6 on the Tenda 4G06 → public v6 → AAAA DDNS as an
      alternative inbound path.
- [ ] Rotate hans's sudo/console password (weak; only guards sudo now that SSH
      is key-only).
