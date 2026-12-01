# Syncthing — Setup, Topology & Footguns

Last updated: 2026-10-30

> Hard-won reference from standing up `amd2` as a leaf against the `amd1` hub.
> The footguns section is the valuable part — most of these cost hours.

---

## All Syncthing URLs

### GUI access

| Node | URL | Auth |
|------|-----|------|
| amd1 | https://amd1.mooo.com/syncthing/ | user: `skale` (nginx reverse proxy) |
| amd2 | https://amd2.mooo.com/syncthing/ | user: `amd2` (nginx reverse proxy) |
| amp  | http://localhost:8384 via `ssh -L 8384:127.0.0.1:8384 amp` | loopback only, kein nginx (neu 2026-09-29) |
| lubu | https://neusiedl.duckdns.org:8384 | direct (no TLS) |
| jMacAir | http://localhost:8384 | direct (localhost only) |

### REST API

```bash
# amd1
API=$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
curl -s -H "X-API-Key: $API" http://127.0.0.1:8384/rest/system/status
# or via HTTPS (see local/syncthing-keys.sh for keys)
```

### Sync ports (must be open in VCN + host firewall)

| Port | Protocol | Purpose |
|------|----------|---------|
| 22000 | TCP+UDP | Sync protocol (QUIC preferred) |
| 21027 | UDP | Local discovery |
| 8384 | TCP | GUI/API (localhost only, behind nginx) |

---

## Topology: Hub & Spoke

```
                          ┌── amd1   (HUB, v2.1.7) ── skaleshare lives here
                          │     GUI: https://amd1.mooo.com/syncthing/
   all leaves attach      │
   ONLY to amd1 ──────────┼── amd2   (leaf, v2.1.7)  ← added 2026-06-13
   (no leaf↔leaf links)   │     GUI: https://amd2.mooo.com/syncthing/
                          │
                          ├── amp (ampere-1, leaf, ARM64, v2.1.7) ← re-added 2026-09-29
                          │    (neue Instanz, GUI loopback-only; alte amp `2XTXMAE` am 2026-09-29
                          │     aus Hub-Config entfernt — alte Instanz: machines/amp-old.md)
                          │
                          ├── lubu    (leaf)  GUI: https://neusiedl.duckdns.org:8384
                          │
                          ├── jMacAir (leaf, v2.1.7, macOS Homebrew)
                          │
                          ├── ubugrill (leaf, Linux, decoupled install) ← added ~2026-08;
                          │    GUI/API localhost:8384 via `ssh ubugrill` (CGNAT reverse tunnel)
                          │    (replaced windows-pc, which no longer exists)
                          └──
```

**Core rule:** `amd1` is the hub. Every leaf connects **only to amd1**.
To add a device: add it on the hub's side, then attach the leaf to the hub.
Never pair leaves directly.

Shared folder on every node: **`skaleshare`** (folder id `skaleshare`).

### Node reference

| node | role | local path | GUI |
|------|------|-----------|-----|
| amd1 | **hub** | `/home/ubuntu/code/shared/skaleshare` | https://amd1.mooo.com/syncthing/ |
| amd2 | leaf | `/home/ubuntu/code/skaleshare` | https://amd2.mooo.com/syncthing/ |
| amp (ampere-1) | leaf (ARM64) | `/home/ubuntu/code/skaleshare` | localhost:8384 via `ssh -L 8384:127.0.0.1:8384 amp` |
| lubu | leaf | `/srv/storage1/skaleshare` | https://neusiedl.duckdns.org:8384 |
| jMacAir | leaf | `~/code/skaleshare` (config: `~/Library/Application Support/Syncthing`) | localhost:8384 |
| ubugrill | leaf (Linux) | `/home/hans/code/skaleshare` | localhost:8384 via `ssh ubugrill` |

### Data flow: Syncthing → SMB → pi5

lubu is the bridge between Syncthing and the home network:

```
amd1 (Syncthing hub)          → lubu (Syncthing leaf)       → pi5 (CIFS/SMB)
~/code/shared/skaleshare      /srv/storage1/skaleshare      /home/pi/code/skaleshare
                             SMB share: //lubuntu.local/skaleshare
```

**lubu** exposes `/srv/storage1/skaleshare` as an SMB share (`smb.conf`).
**pi5** mounts it via CIFS in `/etc/fstab` using credentials from `~/.smb/credentials`.

```bash
# pi5 fstab entries (survives reboot via _netdev)
//lubuntu.local/skaleshare          /home/pi/code/skaleshare  cifs  credentials=/home/pi/.smb/credentials,uid=pi,gid=pi,_netdev,vers=3.0  0  0
//lubuntu.local/skaleshare/handoffs /home/pi/code/handoffs    cifs  credentials=/home/pi/.smb/credentials,uid=pi,gid=pi,_netdev,vers=3.0  0  0
```

**Note:** pi5 does NOT run Syncthing. It gets skaleshare exclusively via SMB from lubu.
If lubu goes down, pi5 loses skaleshare (SMB mount stays stale until lubu returns).

### Device IDs

| node | device id prefix | full (first chunk) |
|------|------------------|--------------------|
| amd1 | `NC2XMOJ-…` (hub) | `NC2XMOJ-Q26IMB4-P2VFIL5-E45F3AH-OS2RH3S-UJSB6TY-ZCP6YNA-WMZKZQM` |
| amd2 | `KSZ4EGN-…` | `KSZ4EGN-W4NQXTN-CCMAH7R-OQOOXX3-IQK3CUF-XM2DZXJ-KLJE47K-OE5TQA3` |
| amp (ampere-1) | `3O7W26J-…` | `3O7W26J-7ZT6T27-66ZSLQ7-GLSQ2FW-CGQAHVX-FOV6F7P-Z5TDBGN-RDMZJQA` (re-added 2026-09-29; alte `2XTXMAE-…` 2026-09-29 vom Hub gelöscht) |

### Config locations

| node | config dir | systemd unit |
|------|-----------|--------------|
| amd1 | `~/.local/state/syncthing/` (user `ubuntu`) | `syncthing@ubuntu.service` |
| amd2 | `~/.local/state/syncthing/` (user `ubuntu`) | `syncthing@ubuntu.service` |
| amp | `~/.local/state/syncthing/` (user `ubuntu`) | `syncthing@ubuntu.service` |
| jMacAir | `~/Library/Application Support/Syncthing/` | `syncthing` (launchd/homebrew) |

### API keys (local scripting)

```bash
API=$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
curl -s -H "X-API-Key: $API" http://127.0.0.1:8384/rest/system/status
```

amd1/2 apikeys: see `local/syncthing-keys.sh` (gitignored)

---

## ⚠️ Footguns (read these before debugging)

These are ranked roughly by how much time they cost.

### 1. The self-device was PAUSED (silent killer, #1)

amd2's own device entry had `paused=true`. Symptom: GUI shows other devices
greyed out, connections time out, **no error anywhere obvious**. Syncthing
won't talk while its own device is paused.

**Fix (REST, v2.x):**
```bash
curl -X PATCH -H "X-API-Key: $API" -H "Content-Type: application/json" \
  -d '{"paused":false}' \
  http://127.0.0.1:8384/rest/config/devices/<OWN_DEVICE_ID>
```
Or in the GUI: click the device, untick "Paused". This is the first thing to
check when a node refuses to connect.

### 2. Reverse proxy needs THREE GUI settings in sync

Exposing the GUI at `https://<host>/syncthing/` behind nginx. Get any one wrong
and you get a `307` redirect to domain root, or a `404 /rest/events` storm from
the GUI JS.

**a) GUI must be plain HTTP** (`tls="false"`). nginx terminates TLS; syncthing
must not try to redirect HTTP→HTTPS itself:
```xml
<gui enabled="true" tls="false" ...>
  <address>0.0.0.0:8384</address>
```
> With `tls="true"`, syncthing emits `307 → https://<host>/` for every request,
> breaking the subpath so the GUI loads as a "Temporary Redirect" page.

**b) The 403 "Host check error" — pick ONE of two fixes.** Syncthing's
DNS-rebinding guard returns `403 Forbidden` when the `Host` header it receives
isn't a hostname it listens on. Two valid fixes:

- **amd1/amd2 way:** GUI `address="0.0.0.0:8384"` + nginx `proxy_set_header Host $host`.
  `0.0.0.0` makes the check permissive. **Requires** port 8384 to be
  firewall-blocked externally so only nginx (localhost) reaches it.
- **amp way (preferred — loopback only):** GUI `address="127.0.0.1:8384"` + nginx
  `proxy_set_header Host localhost:8384;`. The GUI never listens on a public iface,
  and telling syncthing the Host is `localhost:8384` satisfies the guard. Safer — no
  reliance on the firewall hiding 8384. (Verified: `curl -H 'Host:amp1.mooo.com'
  http://127.0.0.1:8384/` → 403, but `Host:localhost:8384` → 200.)

Both beat the `<options><insecureSkipHostCheck>true</insecureSkipHostCheck>` sledgehammer.

**c) nginx strips the prefix with a trailing slash:**
```nginx
location /syncthing/ {
    proxy_set_header Host              $host;
    proxy_set_header X-Real-IP         $remote_addr;
    proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_pass         http://127.0.0.1:8384/;   # trailing slash = strip /syncthing/
    proxy_read_timeout 600s;
    proxy_send_timeout 600s;
}
```
When all three are right, syncthing auto-detects the subpath and the GUI JS
calls `/syncthing/rest/events` (not `/rest/events`). Verify:
```bash
curl -o /dev/null -w '%{http_code}\n' https://<host>/syncthing/                  # 200
curl -o /dev/null -w '%{http_code}\n' https://<host>/syncthing/rest/system/status # 200
```

### 3. systemd instance name = username, NOT a label

The Debian/Ubuntu `syncthing@.service` template instantiates per **user**:
```ini
[Service]
User=%i
ExecStart=/usr/bin/syncthing serve --no-browser --no-restart --logflags=0
```
The config + keys are owned by `ubuntu`, so the unit must be
**`syncthing@ubuntu.service`**. amd1 had `syncthing@skale.service` enabled,
which failed with `code=exited, status=217/USER` because the `skale` user does
not exist. **Footgun:** a label in the GUI user field ≠ a system user.

### 4. nohup vs systemd port conflict

A leftover `nohup syncthing serve` holds port 8384. The systemd unit then goes
`activating → failed` and hits `StartLimitBurst`. **Order matters:**
```bash
# 1. kill the manual proc(s) by PID (not pkill -f, which can kill your ssh)
kill <PID1> <PID2>
# 2. reset + start the unit
sudo systemctl reset-failed syncthing@ubuntu.service
sudo systemctl enable --now syncthing@ubuntu.service
```

### 5. Oracle Cloud has a TWO-LAYER firewall

| layer | where | ssh-configurable? |
|-------|-------|-------------------|
| host OS | `iptables` / `ufw` on the instance | ✅ yes |
| cloud | **VCN Security List** (Oracle console) | ❌ console/OCI-CLI only |

Opening 22000 in `ufw` is necessary but **not sufficient**. The VCN ingress
rule must also allow TCP+UDP 22000. Confirmed by: host firewalls open, yet
private-IP and public-IP TCP both timed out.

**This cannot be fixed from the CLI** unless `oci` is installed + configured.
It is NOT on either box. -> Oracle Cloud console:
*Networking → VCN → Subnet → Security Lists → Ingress → add TCP+UDP 22000.*

### 6. Two Oracle instances in the same VCN reach each other via PRIVATE IPs only

amd1 (`10.0.0.225`) and amd2 (`10.0.0.226`) share a VCN/subnet.
- Private-IP QUIC/UDP 22000 between them: **works** (this is how they actually sync).
- Public-IP between own instances: **blocked** (NAT hairpin not supported).
- `tcp://<other>.mooo.com:22000` as a static device address: **never connects**.

**Conclusion for device addresses:** use `dynamic`. Syncthing's global
discovery + local announce will find the private-IP path inside the VCN
automatically. Do **not** hardcode `tcp://amd2.mooo.com:22000` on the hub
(it looked reachable but never connected).

### 7. QUIC/UDP vs the TCP-only connectivity test

Syncthing prefers **QUIC (UDP 22000)**. The classic TCP smoke test:
```bash
timeout 4 bash -c '</dev/tcp/<host>/22000' && echo OK || echo FAIL
```
**only tests TCP.** It reported FAIL while QUIC was actually working fine.
This is a huge red-herring trap. To test UDP, the host firewall rule for
`22000/udp` must be in place and you should check the Syncthing REST API
connection status instead of bash `/dev/tcp`.

### 8. fail2ban is NOT the syncthing blocker

Both boxes run `fail2ban`. **Red herring** — the jails only watch:
- amd1: `sshd` (port 22) + `api-auth`
- amd2: `sshd`

The `f2b-sshd` iptables chain matches **only** port 22. No rule touches 22000,
and none of our own IPs were ever banned. If sync is blocked, fail2ban is
almost certainly innocent — check the firewall + VCN first.

### 9. listenAddresses: `default` vs explicit

amd1 (works): `["tcp://0.0.0.0:22000", "quic://0.0.0.0:22000"]`
amd2 (broken initially): `["default"]`

They should behave the same, but for a leaf in a locked-down cloud env,
making them explicit (matching the hub) removed ambiguity. Align via:
```bash
curl -X PATCH -H "X-API-Key: $API" -H "Content-Type: application/json" \
  -d '{"listenAddresses":["tcp://0.0.0.0:22000","quic://0.0.0.0:22000"]}' \
  http://127.0.0.1:8384/rest/config/options
```

### 10. USB-attached SSDs flip ext4 to emergency_ro (2026-06-29 incident)

**Symptom:** syncthing reports `state=idle` with `errors=193`, every write/delete
fails with `read-only file system`, ~90 scans fail with `scan: lstat ... bad
message` (EBADMSG). The folder is "connected" to the hub but stuck.

**Root cause:** lubu's `skaleshare` lives on a **SanDisk Extreme 55AE USB-NVMe
SSD** (`/dev/sdb`), NOT a real HDD. ext4's metadata_csum detected corruption and
auto-remounted the FS read-only — visible as the **`emergency_ro`** flag appended
to the mount options:
```
/dev/sdb1 on /srv/storage1 type ext4 (rw,noatime,stripe=256,emergency_ro)
```
`mount` shows `rw` but writes fail. **Always grep for `emergency_ro` first**
when syncthing on lubu shows read-only errors — it is NOT a syncthing problem.

The corruption came from the USB layer, not the drive (SMART was clean: PASSED,
0% wear, 0 media errors). SMART revealed the real story:
```
Power Cycles:         2,274   ← ~88/hour!
Power On Hours:          26
Unsafe Shutdowns:       32   ← this is what corrupts ext4 metadata
```
USB autosuspend was enabled (`autosuspend_delay_ms=2000` on port `1-4`):
every 2s of idle the NVMe SSD suspended; resume glitches caused unsafe
shutdowns → ext4 metadata corruption.

**Detection commands:**
```bash
mount | grep emergency_ro              # the smoking gun
sudo dmesg -T | grep -i ext4           # ext4_dirblock_csum_verify warnings
sudo smartctl -a /dev/sdb | grep -iE "Unsafe|Power Cycl|Media.*Error"
```

**Fix applied (2026-06-29):**
1. Backup `/srv/storage1/skaleshare` → `/srv/storage2/skaleshare-backup-*`.
2. Stop syncthing + smbd/nmbd, `umount /srv/storage1` (must kill smbd first —
   pi5 holds it via CIFS).
3. `e2fsck -fy /dev/sdb1` (the scary dry-run with 224 "garbage inodes" was a
   false alarm — it skipped journal replay; after journal recovery only benign
   block/inode-count fixes remained; **no file data lost**).
4. Remount — `emergency_ro` gone, write test passed.

**Hardening (all persisted, survives reboot):**
- **udev rule** `/etc/udev/rules.d/90-sandisk-nosuspend.rules`: matches
  `idVendor=0781 idProduct=55ae`, sets `power/control=on` +
  `autosuspend_delay_ms=-1`. Kills the unsafe-shutdown root cause.
- **tune2fs** on both `sdb1`+`sdb2`: `-e remount-ro -c 30 -i 30d`
  (errors=remount-ro instead of the dangerous default `continue`; periodic
  fsck every 30 mounts / 30 days — was previously disabled).
- **fstab**: added `nofail,errors=remount-ro` (USB drive shouldn't block boot;
  explicit error mode).
- **smartd** `/etc/smartd.conf`: monitors `/dev/sdb` (`-a -S on -W 0,70,80`).
  NOTE: the ASMedia USB-NVMe bridge does **not** pass through NVMe self-test
  (admin cmd 0x14) or offline-collection commands — so `-s`/`-o` directives are
  OMITTED (they just log errors). Passive attribute/temp/error monitoring is
  what works over this bridge. systemd `TimeoutStartSec=300` override added
  (USB-NVMe probe over USB 2.0 takes ~60s, blows the 90s default).

**Gotchas during hardening:**
- Debian's `smartd` reads **`/etc/smartd.conf`** (compiled-in path), NOT
  `/etc/smartmontools/smartd.conf`. Editing the wrong file does nothing.
- A plain `mount -o remount` does NOT change the runtime `errors=` flag —
  kernel docs: "mount options override the superblock"; you must pass
  `errors=remount-ro` explicitly: `mount -o remount,errors=remount-ro /srv/storage1`.
  `/proc/mounts` hides the option once it matches the superblock default.
- The drive runs at **USB 2.0 (480 Mbps)** — there's an empty USB 3.0 port.
  Moving it to USB 3 would ~50× the throughput AND reduce probe time.

### 11. `--home` vs `--config`/`--data`

Syncthing rejects `--config` alone: *"either both or none of --config and --data
must be given"*. For manual runs use `--home=<dir>` (= both). The systemd
template has no flags and relies on the per-user default (`$HOME/.local/state/
syncthing`), so it Just Works once the unit name matches the user.

---

### 12. Auto-upgrade fails on tarball builds — disable it

Syncthing logs `Automatic upgrade failed (open /usr/bin/syncthing…: read-only
file system)` every ~12 h. The GitHub **tarball** build (what every node runs
for v2.x) self-upgrades, but `syncthing@.service` hardens the FS with
`ProtectSystem=full` → `/usr` is read-only → the write fails. (The Debian apt
build is compiled `[noupgrade]` and never tries.) We pin versions manually
(tarball + `apt-mark hold`), so kill the loop:

```bash
API=$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
curl -s -H "X-API-Key:$API" localhost:8384/rest/config/options | \
  python3 -c 'import sys,json;d=json.load(sys.stdin);d["autoUpgradeIntervalH"]=0;print(json.dumps(d))' | \
  curl -s -o /dev/null -w '%{http_code}\n' -X PUT -H "X-API-Key:$API" \
  -H "Content-Type:application/json" localhost:8384/rest/config/options --data @-
```
> All three Oracle nodes set to `0` (2026-07-09). Harmless to leave (upgrade
> can't succeed anyway — `ProtectSystem=full`), but disabling stops the log spam.

### 13. apt `stable` tops out at v1.x — install DECOUPLED from apt

`apt.syncthing.net` ships v2.x only in the **candidate** channel; **stable** tops out at **v1.30.0** (verified 2026-07-09). `candidate` would give apt-managed v2, but then every `apt upgrade` bumps syncthing for you — we pin versions and decouple instead. If
you `apt install syncthing` you get v1.x; overwriting `/usr/bin/syncthing` with
the v2 tarball leaves dpkg claiming 1.x while the binary is 2.x — a later
`apt upgrade` then silently downgrades you. **Don't let apt manage it.**

Canonical (all three Oracle nodes, 2026-07-09): binary at `/usr/local/bin`,
standalone unit at `/etc/systemd/system/`, apt package **purged**.

```bash
V=2.1.2; ARCH=arm64          # amd64 on amd1/amd2
# 1. binary
curl -fsSLO https://github.com/syncthing/syncthing/releases/download/v$V/syncthing-linux-$ARCH-v$V.tar.gz
tar xzf syncthing-linux-$ARCH-v$V.tar.gz
sudo install -m0755 syncthing-linux-$ARCH-v$V/syncthing /usr/local/bin/syncthing
# 2. standalone unit (NOT package-managed -> survives any apt operation)
sudo tee /etc/systemd/system/syncthing@.service >/dev/null <<'UNIT'
[Unit]
Description=Syncthing - Open Source Continuous File Synchronization for %I
After=network.target
[Service]
User=%i
ExecStart=/usr/local/bin/syncthing serve --no-browser --no-restart --logflags=0
Restart=on-failure
SuccessExitStatus=3 4
ProtectSystem=full
PrivateTmp=true
NoNewPrivileges=true
[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --now syncthing@ubuntu
# 3. if an apt package snuck in, purge it (config in ~/.local/state/syncthing survives)
sudo apt-get purge -y syncthing 2>/dev/null; sudo rm -f /etc/apt/sources.list.d/syncthing.list
```

Config, device ID and folders live in `~/.local/state/syncthing/` — untouched by
the purge. **Upgrading later** = repeat step 1 only (stop, overwrite
`/usr/local/bin/syncthing`, start). No hold, no apt fight, no dpkg mismatch.

### 14. Pairing via REST API (v2.x gotchas)

Pair a leaf without the web UI:

```bash
API=$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
HUB=NC2XMOJ-Q26IMB4-P2VFIL5-E45F3AH-OS2RH3S-UJSB6TY-ZCP6YNA-WMZKZQM
SELF=$(syncthing --device-id --home=~/.local/state/syncthing)

# On the LEAF: add hub device, then create the folder (list self + hub)
curl -X PUT -H "X-API-Key:$API" -H "Content-Type:application/json" \
  localhost:8384/rest/config/devices/$HUB -d "{\"deviceID\":\"$HUB\",\"addresses\":[\"dynamic\"]}"
curl -X PUT -H "X-API-Key:$API" -H "Content-Type:application/json" \
  localhost:8384/rest/config/folders/skaleshare \
  -d "{\"id\":\"skaleshare\",\"label\":\"skaleshare\",\"path\":\"$HOME/code/skaleshare\",\"type\":\"sendreceive\",\"ignorePerms\":true,\"devices\":[{\"deviceID\":\"$SELF\"},{\"deviceID\":\"$HUB\"}]}"

# On the HUB: add the leaf device …
curl -X PUT -H "X-API-Key:$API" -H "Content-Type:application/json" \
  localhost:8384/rest/config/devices/$LEAF -d "{\"deviceID\":\"$LEAF\",\"addresses\":[\"dynamic\"]}"
# … then add the leaf to the folder. NOTE: /rest/config/folders/{id}/devices/{dev}
# returns 404 in v2.1.1 — PUT the WHOLE folder back with the leaf appended:
curl -s -H "X-API-Key:$API" localhost:8384/rest/config/folders/skaleshare | \
  python3 -c 'import sys,json;d=json.load(sys.stdin);d["devices"].append({"deviceID":"'$LEAF'"});print(json.dumps(d))' | \
  curl -s -o /dev/null -X PUT -H "X-API-Key:$API" -H "Content-Type:application/json" \
  localhost:8384/rest/config/folders/skaleshare --data @-
```

Also via API:
- **GUI password**: `PUT /rest/config/gui -d '{"user":"skale","password":"…"}'`
  → 200, bcrypt-hashed server-side.
- **db/status renamed in v2**: `localFiles` / `globalFiles` / `needFiles` (not `files`).

## The reverse-proxy recipe (quick copy)

For a leaf exposing the GUI at `https://<host>/syncthing/`:

```nginx
server {
    server_name <host>;
    ssl_certificate     /etc/letsencrypt/live/<host>/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/<host>/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    add_header X-Frame-Options "DENY" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;

    location / {
        root /var/www/html;
    }

    location /syncthing/ {
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_pass         http://127.0.0.1:8384/;
        proxy_read_timeout 600s;
        proxy_send_timeout 600s;
    }

    location /.well-known/acme-challenge/ {
        root /var/www/html;
        try_files $uri =404;
    }

    listen 443 ssl;
}
server {
    listen 80;
    server_name <host>;
    location /.well-known/acme-challenge/ { root /var/www/html; try_files $uri =404; }
    return 301 https://$host$request_uri;
}
```

Plus the GUI settings: `tls="false"`, `address="0.0.0.0:8384"`.

Cert: `sudo certbot --nginx -d <host> --non-interactive --agree-tos -m <email>`

---

## Setup playbook (add a new leaf)

1. **Install decoupled** (footgun #13): `/usr/local/bin` binary + `/etc/systemd/system/syncthing@.service` unit, then purge any apt package.
2. **Generate** config: `syncthing generate --home=~/.local/state/syncthing`,
   note the new device id.
3. **Edit GUI**: `tls="false"`, `address="0.0.0.0:8384"`, set a GUI user+password.
4. **Remove** the default `default` folder.
5. **Add hub as a device** (address `dynamic`).
6. **Add folder `skaleshare`** pointing at the local path, listing self + hub.
7. **Create the local dir** (`mkdir -p ~/code/skaleshare`).
8. **On amd1 (hub)**: add the leaf's device id (`dynamic`) AND add it to the
   `skaleshare` folder's device list.
9. **Firewall**: open TCP+UDP 22000 in BOTH host firewall AND Oracle VCN
   Security List (console). See footgun #5.
10. **nginx**: add `/syncthing/` location + Let's Encrypt cert (recipe above).
11. **systemd**: `sudo systemctl enable --now syncthing@<user>` (footgun #3, #4). **Disable auto-upgrade** (footgun #12).
12. **Verify** (see below).

## Verify a working setup

```bash
# GUI + API over HTTPS
curl -o /dev/null -w '%{http_code}\n' https://<host>/syncthing/                   # 200
curl -o /dev/null -w '%{http_code}\n' https://<host>/syncthing/rest/system/status # 200

# Connections (leaf should show hub connected=True)
API=$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
curl -s -H "X-API-Key: $API" http://127.0.0.1:8384/rest/system/connections | \
  python3 -c 'import sys,json;d=json.load(sys.stdin)
[print(k[:7],"connected=",v["connected"],"type=",v["type"]) for k,v in d["connections"].items()]'

# Folder sync state
curl -s -H "X-API-Key: $API" "http://127.0.0.1:8384/rest/db/status?folder=skaleshare" | \
  python3 -c 'import sys,json;d=json.load(sys.stdin)
print("state=",d["state"],"localFiles=",d["localFiles"],"globalFiles=",d["globalFiles"],"needFiles=",d["needFiles"])'

# Survives reboot?
sudo systemctl is-enabled syncthing@<user>   # enabled
```

---

## Current state (2026-09-29)

| | amd1 (hub) | amd2 (leaf) | amp / ampere-1 (leaf, ARM64) |
|---|---|---|---|
| version | v2.1.2 | v2.1.2 | v2.1.2 |
| install | **decoupled** — `/usr/local/bin` + `/etc/systemd/system/syncthing@.service`, apt purged | same | same |
| systemd | ✅ `syncthing@ubuntu` | ✅ `syncthing@ubuntu` | ✅ `syncthing@ubuntu` |
| GUI | https://amd1.mooo.com/syncthing/ (200) | https://amd2.mooo.com/syncthing/ (200) | loopback only — `ssh -L 8384:127.0.0.1:8384 amp` |
| GUI bind + Host hdr | `0.0.0.0` + `$host` | `0.0.0.0` + `$host` | `127.0.0.1:8384` (kein Reverse-Proxy) |
| host firewall 22000 | ✅ ufw | ✅ iptables | INPUT policy ACCEPT — keine explizite Regel nötig |
| connected to hub | — (is hub) | ✅ QUIC | ✅ QUIC via private IP `10.0.0.198` → `10.0.0.225` |
| skaleshare | source | ✅ synced (9819) | ✅ synced (7338) — initial sync 2026-09-29 in ~3 min |
| autoUpgradeIntervalH | ✅ 0 | ✅ 0 | ✅ 0 |

All three fully decoupled from apt on 2026-07-09: package purged, binary at
`/usr/local/bin/syncthing`, unit at `/etc/systemd/system/syncthing@.service`.
Upgrade = tarball swap at `/usr/local/bin` (footgun #13).

**amp re-added 2026-09-29 (neue Instanz ampere-1):** exakt nach Setup-Playbook —
decoupled tarball-Install, GUI `127.0.0.1:8384` (tls=false), Hub-Device `dynamic`,
Folder `skaleshare` → `/home/ubuntu/code/skaleshare`, Pairing komplett per REST
(footgun #14). VCN-intern: TCP-Test gegen 22000 schlägt fehl (footgun #7), aber
QUIC über die private IP verbindet sofort. Der alte amp-Device `2XTXMAE` wurde
am selben Tag vom Hub entfernt (Folder-Liste + Device).
