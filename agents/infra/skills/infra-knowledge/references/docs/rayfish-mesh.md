# Rayfish (ray) — Mesh-VPN: Setup, Versionen, MTU-Falle

> P2P-Mesh-VPN powered by iroh. CLI: `ray` (`/usr/local/bin/ray`), Daemon:
> systemd `rayfish.service` (Linux) / LaunchDaemon (macOS). Prozedur für Join /
> Admin-Freigabe: [`ray-admin-request.md`](./ray-admin-request.md). Aktuelle
> Werte: [`ray.json`](../ray.json). Incident-Verlauf & Diagnose-Lehren:
> [`rayfish-edges-and-hard-wins.md`](./rayfish-edges-and-hard-wins.md).

## Netz `brave-bolt-seal` (Stand 2026-11-17)

| Host | Ray-Hostname | Mesh-IPv6 (rayfish0/utun) | Rolle | Ray-Version |
|---|---|---|---|---|
| jmacair (Mac) | `jmacair` | `2f7:f48f:2f04:48:1228:e53f:52c4:cf2c` | member | 0.5.16 (Stock) |
| dgx (zgx02-0c06) | `dgxp` | `232:bc06:dc5f:a6e5:235d:7c0d:7cf9:2e9b` | **coordinator** | 0.5.16 (Stock) |
| ubugrill | `ubugrill` | `2a2:ac40:509e:d464:e562:7251:9832:ac82` | member | 0.5.16 (Stock) |
| pi5 (Debian 13) | `pi5` | `2b3:6bee:fc25:d683:ae5:bcb7:4d0c:b7d7` | **entfernt 2026-11-12** (Operator: pi5 raus aus Mesh + Serving) | — |
| amd-1 (OCI) | `amd-1` | `2a1:c8d3:c8be:9080:e756:3613:7a1d:c710` | member seit 2026-10-19 — **Datenpfad GESTILLT 2026-11-12** (netwatch-Fix + FW-Freigaben, edges doc 2026-11-12; AMD läuft diag-Build `7abb2db` mit netwatch-Fork `devskale/net-tools@4eaa92a`) | **0.5.16+fix (7abb2db)** |

- **2026-11-12 (Abend): amd-Datenpfad gelöst** — Ursachenkette + Fix siehe
  `rayfish-edges-and-hard-wins.md` (netwatch-Rebind-Falle = relay-only-Downgrade,
   amd mesh-FW + ufw inbound, dgx Peer-FW). Abnahme: amd→dgx:3001 200×3 direct
  15 ms, restart-fest. Upstream-PR: n0-computer/net-tools#270.
- **2026-11-17: fleet-weit verifiziert** — `ray status` auf amd+dgx: 3/3 Members,
  alle Links **direct** (kein Relay-Transport mehr), amd↔dgx 14–15 ms; uniinfer
  dgx-serving (hab) produktionär über Mesh (pinned IPv6); amd→dgx:3000 (klark0) = 200.

- **2026-10-05: pi5 beigetreten** (Join via reusable heal-key, sofort admitted) **und
  gesamtes Cluster homogen auf 0.5.8 gehoben** (Rollout in 76 s: Rehearsal → pi5 → dgx
  mit Deadman; Details `~/code/ray/UPGRADE-PLAN-0.5.8.md` §8). Backups auf allen Peers:
  `ray.0.4.2.bak` + `ray.0.5.0.bak` (dgx zusätzlich `/etc/rayfish.0.5.0.bak`).
- **2026-11-12: pi5 wieder entfernt** (`sudo systemctl disable --now rayfish.service`,
  Interface weg) — Operator-Entscheidung: pi5 gehört weder in den Serving-Pfad noch in
  das Mesh. Der d3relay (pi5 als SSH-Relay amd:18020↔dgx:3001) wurde gleichzeitig
  stillgelegt; Nachfolge-Transport siehe `rayfish-edges-and-hard-wins.md` 2026-11-12.
- **Out-of-Band-Zugang zu dgx = Markus (Admin)** — dgx bleibt nur übers Mesh erreichbar.
- **Monitoring:** Fleet-Dashboard (amp.skale.dev/dashboard, `fleet-gen.sh` v2.1)
  überwacht dgx via SSH-Kette `amp → ubugrill → ray-mesh → dgx` = TCP-Realität
  durch den TUN-Pfad (fängt Falle 1); zusätzlich `ray status` auf ubugrill
  (Peers dgxp/jmacair, members x/x).

- DNS: `<host>.ray` löst via ray-DNS (Port 53 im Mesh) zu Mesh-IPv6.
- SSH-Aliase: `ssh dgx` (Mac: user `habitroot`, key `~/.ssh/dgx`; ubugrill: gleiche
  Struktur in `~/.ssh/config` mit KEX-Workaround, s. u.).

## ⚠️ Falle 1: Mixed-Version-Cluster killt TCP (ICMP bleibt grün!)

**Symptom (2026-09-22):** Mac/DGX liefen auf Dev-Build `0.4.1 (cf7e500e)` (Master-Commit
vom 18. Sep, kein GitHub-Release!), ubugrill auf offiziellem Release. Ergebnis:
`ray ping` ✓ (0 % loss), `ray status` ✓ — aber **TCP zwischen den Peers timeouts**
(beide Richtungen), nur cf7e500e ↔ cf7e500e konnte TCP.

**Lehre:** `ray ping`/`ray status` testen die iroh-Verbindung, **nicht** den
TUN-Datenpfad. „Mesh ist grün“ heißt nicht „TCP geht“.

**Lehre 2:** Versionen im Cluster homogen halten. Install/Upgrade gepinnt:

```bash
RAY_VERSION=v0.5.0 curl -fsSL https://rayfish.xyz/install.sh | RAY_VERSION=v0.5.0 sh -s --
sudo systemctl restart rayfish   # bzw. sudo ray restart (Mac)
```

Releases: https://github.com/rayfish/rayfish/releases (`nightly`-Tag ist alt und
*nicht* das, was Dev-Builds von der Master-Spur sind). **Aktuell: v0.5.0 (93171c1e)**
auf allen Peers; Upgrade-Reihenfolge (Coordinator zuletzt) + Lockout-Vorsorge:
[`~/code/ray/CONVERSION-PLAN.md`](../../code/ray/CONVERSION-PLAN.md).

## ⚠️ Falle 2: MTU-Blackhole > ~1280 B (QUIC-Datagram-Limit)

Auch mit homogenen v0.4.2-Peers: Pakete **> ~1280 B sterben still** im Mesh,
obwohl `ip link` TUN-MTU **1500** anzeigt. v0.4.2-Feature „fragment oversized
packets“ (PR #160) griff auf dieser Strecke nicht. Klassiker: SSH-Handshake
(SYN/KEXINIT klein ✓) hängt dann bei `expecting SSH2_MSG_KEX_ECDH_REPLY` ✗ —
und PQ-KEX (mlkem768/sntrup, ~1250 B+) stirbt komplett.

**Fix (2026-09-22 auf ubugrill + dgx):** TUN-MTU dauerhaft auf 1280 via
systemd-Drop-in `/etc/systemd/system/rayfish.service.d/mtu.conf`:

```ini
[Service]
ExecStartPost=/bin/sh -c 'for i in $(seq 1 30); do ip link set rayfish0 mtu 1280 2>/dev/null && exit 0; sleep 1; done; exit 0'
```

(`/systemctl daemon-reload` nicht vergessen.) Der Daemon setzt die MTU nur bei
TUN-Erstellung; manuell gesetzte 1280 bleiben sonst stabil, würden aber einen
Restart nicht überleben — daher der Drop-in. **Artefakte (versioniert, für neue
Linux-Peers): [`services/rayfish.service`](../services/rayfish.service) +
[`services/rayfish-mtu.conf`](../services/rayfish-mtu.conf).**

## ⚠️ Falle 3: Gewedgte Peer-Session (nur Rejoin hilft — kommt auch OHNE Upgrade wieder)

> **Zwei verschiedene Trigger-Klassen — nur eine ist in v0.5.0 behoben:**
>
> **A) Verbindungs-Ersetzung / Upgrade-Race (Issue #175, Commit a24381b/8f3b4db/280a647/af4a75a/a52a0f6) — in 0.5.0 BEHOBEN.**
> Trigger: Peer-Verbindung wird ersetzt (z. B. Daemon-Restart nach Upgrade).
> Seit dem 0.5.0-Upgrade (2026-09-25) trat er bei ubugrill→dgx nach dem Upgrade
> noch einmal auf und wurde per Rejoin geheilt; mit allen Peers homogen auf 0.5.0
> ist dieser **Trigger weg**. Aber: Beim *nächsten* Upgrade (0.5.x → 0.6.x) kann er
> beim Live-Wechsel **wieder** auftreten — die Verbindung wird ja dabei ersetzt.
>
> **B) Netzwerk-Transition (Relay-Timeout, TU-VPN-DNS tot) — NICHT zwingend in 0.5.0 behoben.**
> Der Recidiv vom 2026-09-23 kam **ohne** Upgrade (Netzwerk-Transition um 12:14,
> beide Peers `lost: Transient`). Das ist eine andere Trigger-Klasse, die der
> 0.5.0-Fix nicht zwingend komplett wegwischt. **Restrisiko bleibt** — daher:
>
> **Fazit:** Der Race ist kein Dauerproblem mehr, aber auch nicht „nie wieder".
> **Watchdog (`ray-watchdog.sh`, alle 5 min) bleibt deshalb dauerhaft aktiv** als
> Sicherheitsnetz für Trigger-Klasse B. Rejoin-Rezept unten bleibt das Mittel.

> Recidiv 2026-09-23: gleiche Signatur (`rx=0`, ICMP tot, iroh grün) **ohne**
> voriges Upgrade (Trigger-Klasse B). Trigger: Netzwerk-Transition um 12:14
> (Relay-Timeouts, TU-VPN-DNS tot, beide Peers `lost: Transient`) — danach
> Kontrollebene wieder grün, TUN-Forwarder weg. **Bei dem Symptombild direkt
> Rejoin fahren.**
>
> **Auto-Heal seit 2026-09-23 aktiv, 2026-10-05 auf Key-Heal umgebaut:** `scripts/ray-watchdog.sh`
> (LaunchAgent `dev.skale.ray-watchdog`, alle 5 min) testet den echten Datenpfad
> (`nc -z <dgxp-mesh-ip> 22`) und healt dann **zweistufig**:
> 1. **Primär — reusable heal-key:** Join mit einem mehrfach nutzbaren Invite-Key
>    (`ray invite brave-bolt-seal create --reusable --expires 365d`, ID `bf028288`,
>    auf dgx gemintet 2026-10-05). Key-Join wird **ohne Live-Approval** admitted —
>    reine Kontrollebene, kein ubugrill-Hop mehr nötig (die „HEAL ABORT: Hop nicht
>    erreichbar"-Serien 28.–30.09. sind damit weg). Key liegt 0600 auf Mac **und**
>    ubugrill: `~/.config/rayfish/heal-key.brave-bolt-seal` (NICHT im Git-Repo).
>    **Erneuerung jährlich** (spätestens 2027-10): neuen Key auf dgx minten + auf
>    beide Peers kopieren; alter Key: `ray invite <netz> revoke <id>`.
> 2. **Fallback — room-id + Approval:** alter Pfad (lokaler Accept-Versuch, dann
>    ssh-hop ubugrill→dgx). Deckt abgelaufenen/revoked Key ab.
>
> Lerning 2026-10-05 (Web-Recherche + Live-Test): **Co-Coordinator-Ansatz für Self-Heal
> unbrauchbar** — der AdminGrant (`ray admin add`) lebt in der Netzwerk-Config des
> Empfängers und stirbt mit `ray leave`; `ray admin list` auf dem Geber ist nur eine
> lokale Spende-Notiz („not a verifiable roster"). Der Reusable-Key ersetzt den Ansatz.
> Live-Test: Heilung via Key in ~5–7 s (Warm) bzw. ~60 s (Kalt), siehe Watchdog-Log.

**Symptom (2026-09-22, Mac nach Upgrade cf7e500e → v0.4.2):** `ray status` zeigt Peers
direct, iroh-Ping OK — aber TUN-Datenpfad in eine/keine Richtung tot (Daemon-Stats
`rx=0 tx=n drops=n`; tcpdump auf der GEGENSEITE zeigt die eigenen Pakete kommen AN,
Antworten gehen raus, kommen aber nie zurück). `sudo ray restart` (2×) und
`ray down`/`up` helfen NICHT — `ray down` reißt Peer-Verbindungen bewusst nicht ab
("still connected to peers").

**Fix — Netz-Rejoin des betroffenen Peers:**

```bash
# auf dem betroffenen Peer (z. B. Mac):
ray leave brave-bolt-seal
ray join 4871b3de9270e5da018e3ca24ba8635052dfef2d8afa371cf5adb81e2f1bb151
# → "waiting for coordinator approval"; Daemon retryt alle ~30 s

# auf dgxp (Coordinator, notfalls via ubugrill→dgx):
ray requests brave-bolt-seal            # zeigt <endpoint-id> + host
ray requests brave-bolt-seal accept <endpoint-id>
```

Danach ~30 s warten (Join-Retry) und Status/ssh testen.

## ⚠️ Diagnose-Stolperstein: macOS `ping6 -W` ist kaputt

`ping6 -W3` druckt auf macOS nur die Usage und **liefert False-Negative „LOST"**
(Exit-Code ≠ 0), obwohl nie gepingt wurde! Auf Linux (ubugrill) ist `-W2` valide.
Regel: **macOS: `ping6 -c3 <ip>` ohne `-W`** — sonst sind „LOST"-Ergebnisse wertlos.

## Diagnose-Cookbook

```bash
ray status                      # peers online? direct?
ray ping <host>                 # iroh-Echo — NICHT der TUN-Datenpfad!
nc -z -w5 <mesh-ip> 22          # echter TCP-Test übers TUN
ping6 -s 1200 -c1 <mesh-ip>     # Größen-Sweep: 500/1000/1150/1250 … → Blackhole-Schwelle finden
sudo tcpdump -i rayfish0 -n host <peer-mesh-ip>   # kommen SYNs an? gehen SYN-ACKs raus?
sudo journalctl -u rayfish -f   # Daemon-Log (drops= im 30s-Stats-Zeile beachten)
```

TCP tot + ICMP grün + tcpdump zeigt SYN an, SYN-ACK raus, aber nie beim Peer an
→ Datenpfad-Thema (Version/MTU), nicht Firewall.

## Firewall (`ray firewall`)

Mesh-eigene, stateful Filter *zusätzlich* zum Host-Firewall. Koordinator--only:
`ray requests <netz>` / `ray accept` (auf dgxp!). Reihenfolge first-match,
`default in deny` ist aktiv auf dgx. Regeln auf dgx erlauben tcp 22/80/443/3000/3001
(80/443/3000/3001 nur vom Mac-Endpoint `5b914920bf`), icmp any.

## ⚠️ Falle 4: Router-Wechsel = Netzwerk-Transition — PAAR-Session wedgt, Watchdogs sahen nichts (2026-10-20)

**Trigger:** neuer Router grillgasse 2026-10-20 — grill-LAN wechselte
`192.168.0.0/24` → `192.168.1.0/24` (ubugrill `.100`, jMacAir `.102` DHCP-reserviert, GW `.1`).

**Symptom-Kette (Timeline aus ray-watchdog.log + Journal):**

- Mac-Wedges um 10:32 / 11:22 / 12:07 / 12:15 — jeder Router-Bounce wedgte die
  TUN-Sessions (Falle 3B), der Mac-Watchdog heilte jeweils in ~10 s via heal-key.
- 12:07–12:15 **HEAL-Blackout**: heal-key-Join scheiterte (`dns.iroh.link` Timeout —
  Netz down mitten im Umbau), Approval-Fallback scheiterte am **Chicken-and-Egg**:
  der Hop `ssh ubugrill` ritt selbst über das gerade tote Mesh (Mac hatte keinen
  mesh-unabhängigen ubugrill-Alias).
- **Nach Stabilisierung** (12:15, keine neuen Wedges mehr) blieb die
  **Paar-Session ubugrill↔jmacair tot** — über 1 h, bis manueller Fix. `ray status`
  zeigte beide „direct" — Kontrollebene lügt (bekannt).

**Warum kein Watchdog anschlug — drei Blind-Spots:**

1. Mac-Watchdog prüfte nur den **Koordinator** (dgxp):22 — Mac↔dgxp war grün,
   Mac↔ubugrill tot → kein Check deckte die tote Paar-Session ab.
2. **ubugrill hatte gar keinen Watchdog** (Script existierte, aber kein Timer).
3. `ray config dns-upstreams` **persistiert** die Router-IP — Daemon startete nach
   dem Wechsel weiterhin mit `192.168.0.1` (toter DNS) + 9.9.9.9-Fallback.
   → `ray config set dns-upstreams 192.168.1.1,9.9.9.9` + Daemon-Restart nötig.

**Fix (2026-10-20):** `sudo systemctl restart rayfish` auf ubugrill (frischt
Peer-Sessions UND DNS-Upstream); Mac-Heil-Zyklen liefen ohnehin via Watchdog.

**Hardening v3:**

- **Beide** Watchdogs prüfen **alle kritischen Peers** (`CHECK_IPS` = dgxp +
  jeweiliger Gegenpol), nicht nur den Koordinator.
- Mac `HOPS=(ubugrill-tail ubugrill-lan ubugrill)`: Approval-Hop zuerst via
  **Tailscale** (100.126.6.68, mesh-unabhängig), dann **LAN** (192.168.1.100),
  Legacy-Mesh-Alias zuletzt — kein Chicken-and-Egg mehr. Key `jMacAir->ubugrill`
  liegt in ubugrills authorized_keys.
- **ubugrill: systemd `ray-watchdog.timer`** (alle 5 min, System-Unit User=hans,
  Artifacts `systemd/ray-watchdog.{service,timer}` + `scripts/ray-watchdog-ubugrill.sh`).
  Approval-Fallback dort: direkt `ssh dgx` (Koordinator).
- SSH-Aliase: ubugrill `mac`/`mac-lan`, Mac `ubugrill(-tail|-lan)`.

**Router-Wechsel-Playbook (nächstes Mal):** beide ray-Daemons restarten
(`sudo systemctl restart rayfish` / `sudo launchctl kickstart -k system/com.rayfish.vpn`),
`ray config | grep dns-upstreams` prüfen, danach Watchdog-Logs beider Seiten lesen
(`~/.local/state/ray-watchdog*.log`).

## Offen

- [x] Mac auf offizielles Release v0.4.2 (1f796af1) gehoben — Rejoin war nötig (Falle 3).
- [x] **2026-09-25: gesamtes Cluster auf v0.5.0 (93171c1e) gehoben** (Mac → ubugrill → dgx zuletzt).
- [x] **2026-10-05: Cluster-Upgrade 0.5.0 → v0.5.8 ERFOLGREICH** (76 s für den
      finalen Lauf; Trigger-B-Fixes 0.5.1 „Retry when a replacement connection never
      arrives" + 0.5.5 „macos: Retry VPN after network returns" jetzt aktiv).
      Neue Lehren: (a) `RAY_VERSION` braucht den TAG mit `v` (`v0.5.8`, nicht `0.5.8`
      — sonst GitHub-404); (b) **ETXTBSY**: `cp` auf ein laufendes Binary scheitert
      mit „Text file busy" — Rettungssequenz ist IMMER stop → cp → start (gilt für
      jeden Deadman/Rollback!). Beides live gelernt, Dress-Rehearsal auf ubugrill hat
      (b) VOR dem dgx-Schritt aufgedeckt. Prozedur: `~/code/ray/UPGRADE-PLAN-0.5.8.md`.
- [x] `ray config` hat **keinen** MTU-Key (`tun.mtu` unknown) — Drop-in ist der Weg.
- [ ] **Falle-3-Trigger-Klasse B (Netzwerk-Transition) ist unter 0.5.0 NICHT nachweislich behoben** —
  Watchdog bleibt dauerhaft aktiv als Sicherheitsnetz. Trigger-Klasse A (Upgrade-Race) ist in 0.5.0
  behoben, kann aber beim nächsten Versions-Upgrade erneut auftreten.
