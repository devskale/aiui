# Rayfish Mesh — Edges, Gotchas & Hard-Won Wins

> Technische Details/Topologie: [`rayfish-mesh.md`](./rayfish-mesh.md). Diese
> Datei ist der Incident-Verlauf mit den **Diagnose-Lehren** (was uns getäuscht
> hat). Format analog `machines/pi5/edges-and-hard-wins.md`.

## 2026-11-12 (Abend) — amd-1-Datenpfad GELÖST: netwatch-Rebind-Falle + 3 Firewall-Schichten (4 übereinanderliegende Ursachen)

**Auflösung des 2026-10-19-Incidents** (Datenpfad seit 0.5.8 in beide Richtungen
tot, „reproduces on demand“, überlebte jede Version/MTU/Offload-Änderung).
Vollständige Beweiskette + Testprotokoll: `~/code/rays/PROTOKOLL-amd-dataplane-tests.md`.

**Die 4 Ursachen (jede allein hätte gereicht, zusammen unsichtbar):**

1. **U1 — netwatch-Rebind-Falle (der echte Bug, iroh-Ebene):** Ein Interface-Event
   triggert iroh's Rebind der Underlay-UDP-Sockets. Schlägt der Bind fehl
   (fork-Race: `Command::spawn` hält den duplizierten fd bis exec → `EADDRINUSE`,
   iroh#4656; oder Interface beim Daemon-Start noch nicht oben → `EADDRNOTAVVAL`,
   iroh#4289), bleibt der Socket **für immer Closed** — der Fehler setzt nie
   `is_broken`, und der Selbstheilungspfad `maybe_rebind()` ist darauf gegatet
   (net-tools#200). Folge: relay-only über TCP/TLS:443. **Auf der Relay-Strecke
   kommen QUIC-Datagram-Frames nicht an** — Winzlinge (Keepalives 25–35 B, Ping/
   Pong) schon. Auf amd: 1 Event 7 min nach Boot, dann 8.169× `socket closed`.
2. **U2b — mesh-Firewall amd:** `default in deny` (nur ICMP) → eingehende SYNs
   zählen als `drop[Firewall]`, `packets_rx: 0` — das Original-Symptom.
3. **U2 — ufw amd:** default deny incoming (nur 22/tcp) → zweite Inbound-Mauer.
4. **U3 — mesh-Firewall dgx:** tcp-Freigaben nur für jmacair/ubugrill, amd fehlte
   → amd's SYNs (die nach U1-Fix physisch ankamen) wurden auf der Gegenseite
   verworfen.

**Fix (produktiv seit 2026-11-12):**

- **U1:** `fix(netwatch): arm the rebind retry when a rebind fails` — `mark_broken()`
  im Fehlerzweig, Heilung beim nächsten send/recv. Fork `devskale/net-tools`
  (rev `4eaa92a`, illumos-0.19-Basis), **Upstream-PR n0-computer/net-tools#270**
  (refs #200/#201/#235). rayfish: `diag/amd-dataplane` @ `7abb2db` pinned den Fork.
- **U2b:** `ray firewall off` auf amd (Fleet-Konvention — Mac fährt auch off;
  Policy liegt auf Kernel/Gegenseite).
- **U2:** `ufw allow in on rayfish0` (nur das TUN-Interface, kein Port).
- **U3:** dgx `ray firewall add in allow -p tcp --peer amd-1`.
- Abnahme: amd→dgx:3001 **200×3, direct 15 ms**; nach Daemon-Restart auf beiden
  Enden erneut 200×3; `packets_rx: 24` (nach Wochen auf 0); Stresstest 45 erzwungene
  Netzwerk-Events + Spawn-Last → 0 Rebind-Verluste, UDP dauerhaft gebunden.

**Lehren (was uns wochenlang getäuscht hat):**

- **„Direct/Good“ + `ray ping` 0 % loss ≠ Datenpfad.** Der Pong ist ~10 B und passt
  durch die TCP-Relay-Strecke; Forwarder-Frames (~82 B+) nicht. Kleiner lebendiger
  Kanal neben tottem großem Kanal = Transport-Downgrade-Verdacht, nicht „Netz ok“.
- **noq-Zähler lügen unterhalb der API:** `send_many_datagrams(drop=true)` liefert
  IMMER `Ok(len)` (auch für Frames, für die es ältere still evictet hat);
  `make_space_for`/`drop_oversized` loggen nur auf trace; `udp_tx` zählt beim
  Paket-Build, nicht beim Socket-Send. „Alle Drop-Reasons 0 + tx zählt“ heißt nur:
  der Verlust ist unterhalb der API. Rayfish-Seite behoben: Health-Dump pro Path
  (`dg_frames_tx/rx`, cwnd, black_holes, lost_plpmtud, MTU) alle 10 s im diag-Branch.
- **Erste Diagnose-Zeile bei „Mesh halbtot“:** `ss -ulnp | grep <rayfish-port>` +
  `grep -c 'socket closed' rayfish.log.<heute>`. Fehlt der UDP-Socket oder spamt
  das Log → U1-Klasse, Daemon-Restart heilt sofort (Beweis), Fix = PR #270.
- **tcpdump-Größenfilter sind Beweis-Killer:** `greater 110` blendet genau die
  ~105–125-B-QUIC-Pakete aus, nach denen man sucht. Ohne Größenfilter captures,
  sonst beweist man das Gegenteil des Faktischen.
- **Drei Firewall-Ebenen, ein Symptom:** mesh-FW (Daemon), ufw (Kernel), Peer-FW
  (Gegenseite). „Tot in beide Richtungen gegen jeden Peer“ kann an EINER davon
  liegen — je Richtung an einer anderen. Nacheinander ausschalten, je Richtung
  einzeln messen.
- **Peer-/IP-Zuordnung aus `~/configs/ray.json` verifizieren**, nicht aus
  verstümmeltem Status-Output — die falsche Zuordnung (dgx vs. Mac) hat uns eine
  Stunde „amd→mac tot“ diagnostiziert, wo der Test-Server nie das Ziel war.

## 2026-11-12 — pi5-Exit + d3relay-Stilllegung: der amd↔dgx-Transport neu bewertet

**Auslöser:** tu-Modelle im Wartungsmodus → pi5 models.yml auf `hab@qwen3.6-35b`
(DGX vLLM) umgestellt → uniinfer `ReadError` auf amd:18020. Ursache: DGX-Reset
**2026-11-09 12:26** riss den d3relay-leg1 (`d3relay-dgx`, pi5→dgx mesh-ssh) —
der autossh-Child starb mit, der Supervisor nicht → amd:18020 zeigte auf pi5:18021,
wo nichts mehr lauschte = instant RST. Operator-Entscheidung: **pi5 komplett raus** —
aus dem Serving-Pfad UND aus dem Mesh (rayfish.service disabled).

**Was dabei auffiel (Lehren):**
- **Halbtote rtunnel-Sessions auf amd:** stirbt der Tunnel-Client hart (Reboot ohne
  FIN), hält amd-sshd den Listener (z.B. 127.0.0.1:18020) unbegrenzt und resettet
  jede Verbindung sofort. Symptom = ReadError in 0,02 s. Heilung: Session per PID
  killen (`sudo lsof -iTCP:18020 -sTCP:LISTEN`). Prophylaxe: ServerAlive 30/3 auf
  dem Client (Standard bei unseren autossh-Units) reicht — Leiche stirbt nach ~90 s.
- **PerSourcePenalties täuschen Netz-Defekt vor:** OpenSSH ≥9.8 straft Quellen nach
  preauth-Crashes — `/dev/tcp`-Probes von der DGX erzeugten „banner invalid format"
  und danach wurde JEDE echte Verbindung nach accept gedroppt (sieht aus wie
  KEX-Hang/PMTU). Diagnose-Regel: erst `journalctl -u ssh` auf Penalty-Meldungen
  schauen, DANN Netz-Theorien. penalties verfallen nach ~10 min Idle.
- **Die Doku lag recht:** dgx→amd:22 stirbt am KEX — **ISP-DPI auf :22, seit
  2026-10-19 dokumentiert** (amd1.md). 2026-11-12 erneut bestätigt (auch dgx→amp:22
  hängt gleich). Ein heute von der DGX gebauter Direkttunnel (vllm-relay.service,
  ssh -R → amd:22) kann deshalb NICHT funktionieren — trotz MTU-Route 1300.
- amd-Mesh-Datenpfad weiterhin tot (2026-10-19-Eintrag): ray-Option für amd↔dgx
  bleibt ausgeschlossen; Mac↔dgx mesh ist dagegen gesund (HTTP 200, 30 ms).

**Transport-Nachfolge amd↔dgx (offen, 2026-11-12):** ~~Kandidaten sind (a) Relay auf
ubugrill … oder (b) dgx→amd auf einem zweiten sshd-Port~~ **GELÖST am selben Abend:
der Rayfish-Mesh IST der Transport** (siehe Eintrag oben): amd's uniinfer-Instanz
`hab` läuft auf `http://[232:bc06:dc5f:a6e5:235d:7c0d:7cf9:2e9b]:3001/v1` (dgx vLLM,
direkt übers Mesh, 15 ms). Kein SSH-Relay, kein d3relay-Nachbau. Backup der alten
Config auf amd: `provider_instances.json.bak-*`. Bis dahin ist
`hab@qwen3.6-35b` auf uniinfer ~~DOWN~~ **wieder UP** (Katalog + Chat verifiziert
2026-11-12). **Watchdog-Falle gleich mitgefangen:** der First-Token-Stall-Guard
(`UNIINFER_FIRST_TOKEN_STALL_S`, Default 30 s) killte grosse Agent-Kontexte
(51-min-Session + high: qwen3.6-35B-Prefill ~4k tok/s gemessen, ab ~120k Tokens
>30 s TTFT → 2×30 s = 60 s → 502 "Operation aborted"). Fix: Knob=120 in amd's
`.env` (Rollback = Zeile streichen). Merksatz: bei hab@ heißt "502 nach exakt
60 s" nicht "Netz kaputt", sondern "Watchdog vs. Prefill". DGX-Reste des Versuchs: `~/.config/systemd/user/vllm-relay.service`
(disabled lassen bis Port-Trick getestet), Host-Route 138.2.179.13 mtu 1300
(belastbar, kann bleiben).

## 2026-10-19 — amd-1 (OCI) beigetreten: Kontrollebene grün, Datenpfad in ALLE Richtungen tot — Rejoin half NICHT

**Incident:** amd-1 (OCI E2.1.Micro, ubuntu) via Installer (rayfish.xyz) + Join +
Coordinator-Accept aufgenommen. Ergebnis: `ray status` zeigt alle Peers **direct**
(13–115 ms, Traffic ↑↓ KiB), `ray ping` 0 % loss — aber **TUN-Datenpfad tot**:
TCP-Connect auf jede Mesh-IP timed out, Daemon-Stats `rx=0 tx=n drops=n`, und
`tcpdump -i rayfish0` auf der GEGENSEITE zeigt: die SYNs kommen **nie an** (amd's
Daemon forwardet TUN→iroh nicht). Beide Richtungen, alle Peers.

**Was NICHT half (alles durchprobiert):** Build-Hash-Vergleich (überall 0.5.8
`3e1d15de` — homogen ✓), MTU-1280-Drop-in (wie pi5), `v4-bridge off` (Installer-
Default war on; pi5: off), `firewall off`, Daemon-Restart, **leave + rejoin +
Coordinator-Accept** (das Rejoin-Rezept aus 2026-09-25!). Nach Rejoin peers nur
noch `relay`, TCP weiter tot.

**Workaround:** Kein Mesh für amd gebaut, sondern **pi5 als SSH-Relay** (beide
Beine proven): pi5 `d3relay-dgx` (ssh-mesh → dgx:3001) + `d3relay-amd`
(reverse → amd:18020). Damit läuft der uniinfer-Decision-Pfad
(`d3mini@vllm-sr/d3-mini`). Mesh-Mitgliedschaft von amd-1 **bleibt liegen**
(Kontrollebene funktioniert; Nutzung als Fallback, falls der Datenpfad sich
mit einem künftigen Release heilt — dann: MTU-Drop-in bleibt, `v4-bridge off`
bleibt, TCP-Test statt ray-ping als Beweis).

**Lehren:**
- Das 2026-09-25-Rejoin-Rezept ist **kein Universalheurmittel** — es heilt
  gewedgte Peer-Session nach Upgrades, nicht einen frisch gejointen Peer mit
  nie-funktionierendem Forwarder.
- Bei neuen Members zuerst die **Beweis-Führung** fahren (nc/TCP + tcpdump auf
  der Gegenseite), bevor man Config-Knöpfe dreht — hier war von Anfang an der
  Forwarder tot, keine der Config-Differenzen war ursächlich.
- Verdächtig (unbestätigt): der Daemon schreibt beim Start `mtu=1500` + GSO an
  und `queued suggested firewall rules … count=0` — möglicher Format-/Regel-
  Debuggung wert, falls das Auftaucht.

## 2026-09-25 — Upgrade 0.4.2 → 0.5.0 (alle 3 Peers) — Wedge trat noch einmal auf, Rejoin heilte

**Incident:** Geplantes Cluster-Upgrade auf v0.5.0 (Wedge-Fix für Issue #175 +
PTY-SSH-Fix #174/#176). Reihenfolge Mac → ubugrill → dgx (Coordinator zuletzt).

**Ablauf/Beobachtung:** Mac und ubugrill upgradeten sauber. Nach ubugrill-Upgrade
war der Datenpfad ubugrill→dgx **tot** (Status grün/direct, aber `nc` fail,
`ssh dgx` timeout) — exakt die Falle-3-Signatur, diesmal direkt nach dem Upgrade.
Fix: `ray leave` + `ray join` auf ubugrill, Accept auf dgx via Mac
(`ray requests brave-bolt-seal accept e6df0395c8`). Danach sofort grün. dgx
(Coordinator, zuletzt) upgrade ohne Wedge; alle 3 Peers danach homogen auf
`0.5.0 (93171c1e)`, Datenpfade in beide Richtungen verifiziert.

**Lehren:**

- **Reihenfolge Coordinator-zuletzt war richtig** — dgx nur übers Mesh erreichbar
  (Out-of-Band = Markus/Admin). Nicht-Coordinatoren zuerst + zwischen den Schritten
  Datenpfad verifizieren.
- **Der Wedge kann auch bei homogenen 0.5.0-Peers nach einem Upgrade auftreten**
  (ubugrill→dgx) — das Rejoin-Rezept bleibt das Mittel; die 0.5.0-Fixes verhindern
  den Recidiv ohne Upgrade, aber beim Live-Upgrade kann er noch einmal kommen.
  **Trigger-Klassen:** A) Upgrade-Race (#175) — in 0.5.0 behoben, taucht aber beim
  nächsten Versions-Upgrade evtl. wieder auf; B) Netzwerk-Transition (Recidiv vom
  09-23) — **nicht nachweislich in 0.5.0 behoben**, Watchdog deckt das dauerhaft ab.
- **Watchdog als Sicherheitsnetz:** heilt den Wedge automatisch; beim dgx-Schritt
  selbst nützt er aber nichts (dgx ist der Coordinator — Rejoin braucht einen
  externen Accept). Deshalb dgx nie zuerst/allein.
- Backups `/usr/local/bin/ray.0.4.2.bak` auf allen 3 Peers vor dem Upgrade.
- PTY-SSH-Fix (#174/#176, Commit `f5ebe98`) ist in 0.5.0 — `ssh dgx`-Sessions
  werden nicht mehr nach ~2 s gekillt.

## 2026-09-23 — „schon wieder ssh dgx tot“ — Falle 3 Recidiv + DNS-Rot-Hering

**Incident:** `ssh dgx` vom Mac wieder tot. `ray status` grün (dgxp direct 14 ms),
`ray ping dgxp` grün — aber ping6 auf die Mesh-IPv6: **100 % loss ab 500 B**,
`nc -z <mesh-ip> 22` fail, Daemon-Stats **`rx=0 tx=n drops=n`**. arp/ubugrill →
dgx lief weiter (ubugrill-Datenpfad ok). Recidiv der gewedgten Peer-Session
(Schicht 3 vom 09-22) — diesmal **ohne** voriges Upgrade. Fix identisch:
`ray leave` + `ray join` am Mac, Accept via `ssh ubugrill → ssh dgx →
ray requests brave-bolt-seal accept 5b914920bf`. Danach sofort alles grün.

**Lehren:**

- Wedged Session kommt **auch ohne Upgrade-Trigger** wieder → bei Symptombild
  (iroh grün + `rx=0` + ICMP tot) direkt das Rejoin-Rezept fahren, keine
  Restart-Schleife (hilft dokumentiert nicht).
- **macOS-DNS-Rot-Hering:** `ping dgxp.ray` → „cannot resolve“ — klingt nach
  DNS-Desaster, ist aber nur die halbe Wahrheit. Der Daemon registriert einen
  **Supplemental-Resolver** (`scutil --dns` → domain `ray`, nameserver `200::53`,
  if utun0). `dscacheutil`/ssh/getaddrinfo nutzen ihn, **legacy-`ping`/`bind()`
  ignorieren Supplemental-Resolvers** → „Unknown host“ trotz funktionierendem
  DNS. Richtiger DNS-Test am Mac: `dscacheutil -q host -a name dgxp.ray`,
  nicht `ping`/`nslookup`.
- `/etc/hosts` hat einen Alt-Eintrag `… dgxp` (ohne `.ray`) — überflüssig und
  irreführend bei der Diagnose; ssh-config nutzt `dgxp.ray`.

## 2026-09-22 — „ssh dgx tot, aber das Mesh sieht grün aus“

**Incident:** `ssh dgx` vom Mac → Timeout (Port 22). Wenig später auch
ubugrill → dgx kaputt. `ray status` + `ray ping` überall einwandfrei
(direct, 0 % loss).

**Root cause — drei Schichten, die sich überlagerten:**

1. **Mixed-Version-Cluster:** Mac + dgx liefen auf Dev-Build `0.4.1 (cf7e500e)`
   (Master-Commit-Build vom 18. Sep, **kein** GitHub-Release — vermutlich beim
   letzten DGX-Besuch installiert), ubugrill auf offiziellen Releases. Dev ↔
   Release: iroh-Kontrollebene OK, aber **TCP-Datenpfad tot**. Heute als
   upstream Issue #175 bestätigt („incompatible: false but pass no traffic",
   Forwarder `rx=0`).
2. **MTU-Blackhole:** Pakete **> ~1280 B** starben auch bei homogenen v0.4.2-Peers
   lautlos (QUIC-Datagram-Limit ~1220 B; TUN meldet trotzdem 1500). v0.4.2s
   Fragmentierung (PR #160) griff auf dieser Strecke nicht → TCP-Handshake klein
   ✓, SSH-KEX-Reply größer ✗ → ssh hing „zeitenlos".
3. **Gewedgte Peer-Session nach Upgrade:** Nach Mac-Upgrade auf v0.4.2 blieb
   Mac↔dgxp einseitig tot (Antworten gingen auf dgx raus, kamen am Mac nie an;
   Daemon-Stats `rx=0 tx=n drops=n`). **2× `sudo ray restart` UND `ray down`/`up`
   halfen nicht** — `ray down` reißt Peer-Verbindungen bewusst nicht ab. Fix:
   `ray leave brave-bolt-seal` + `ray join <key>` + Coordinator-Accept auf dgxp
   (Kette: `ssh ubugrill` → `ssh dgx` → `ray requests … accept 5b914920bf`).

**Warum die Diagnose so täuschte (die eigentlichen Lehren):**

- `ray ping` / `ray status` testen **nur die iroh-Verbindung, nie den
  TUN-Datenpfad**. „Mesh grün" ≠ „TCP geht". Immer zusätzlich `nc -z <mesh-ip> 22`
  und ein echtes `ssh` testen.
- `ray --version` zeigt `X.Y.Z (build-hash)` — **der Hash ist der entscheidende
  Teil**. Gleiche Versionsnummer ≠ gleicher Build (offizielles v0.4.1 =
  `8749dd18`, der Dev-Build nannte sich auch „0.4.1", aber `cf7e500e`).
  Cluster-Builds **immer** per Hash vergleichen.
- Installations- Quelle war `rayfish.xyz/install.sh` — das zieht Releases, aber
  wer von Hand/CI baut (cargo), bekommt Master-Commits ohne Markierung. Dev-Builds
  nie in produktive Meshes mischen.
- macOS `ping6 -W3` ist **kaputt** (druckt nur Usage, Exit ≠ 0 → False-Negative
  „LOST", obwohl nie gepingt wurde). macOS: `ping6 -c3 <ip>` **ohne `-W`**.
- Die ssh-Config auf ubugrill trägt noch einen älteren Workaround
  (`KexAlgorithms -mlkem768…`) gegen dieselbe MTU-Falle auf Protokollebene —
  der Ursache (Mesh-MTU) ist heute mit dem 1280-Drop-in abgeholfen; der KEX-Eintrag
  bleibt harmlos liegen.

**Beweis-Führung, die funktioniert hat (Reihenfolge):**

1. `nc -z`-Porttest am Mesh (22 tot, 53 i.O.) → Datenpfad- statt Auth-Problem.
2. `tcpdump -i rayfish0` auf **beiden** Enden gleichzeitig: SYN kommt an,
   SYN-ACK geht raus, kommt nie an → Rückrichtung tot → Firewall-Regeln waren
   NICHT schuld (die ersten Verdächtigen).
3. `ping6 -s`-Sweep (100/500/1000/1150/1250/1400) → Blackhole-Schwelle ~1280 B.
4. Daemon-Stats im Journal (`(30s) rx=0 tx=13 drops=21`) + `netstat -I <tun>`
   (Opkts steigen, rx bleibt 0) → Daemon liest TUN nicht → wedged Session.

**Fixes, die hängen blieben:**

- Alle Peers auf offiziellem **v0.4.2 (1f796af1)**, Upgrade nur per
  `RAY_VERSION=<tag> …install.sh` Pin.
- **TUN-MTU 1280** per systemd-Drop-in `/etc/systemd/system/rayfish.service.d/mtu.conf`
  auf ubugrill + dgx (Daemon setzt bei TUN-Erstellung sonst 1500; ray hat **keinen**
  `tun.mtu`-Config-Key).
- Mac-Rejoin-Rezept für gewedgte Sessions (oben, Schicht 3).
- Rollback-Sicherung auf dgx: `/usr/local/bin/ray.cf7e500e.bak` (Linux-aarch64 —
  **nicht** auf dem Mac verwendbar).
