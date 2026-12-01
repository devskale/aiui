# PRD — HDMI Signal Off (Pi 5, geteilter Monitor)

**Status:** v0.3 (2026-07-19: zuverlässiges Wake-on-Input + Cooloff + Countdown-Format) · ✅ IMPLEMENTIERT — siehe OUTCOME unten · (v0.2 2026-07-09: Signal-aus statt Input-Switch; v0.1 DDC/CI)
**Bezieht sich auf:** `machines/pi5/hdmi-wake.md`, `docs/labwc-hdmi-power-off.md`, Repo `labwc-hdmi-power-off/`

---

> ## ✅ OUTCOME (2026-07-09) — IMPLEMENTIERT
> **Mechanism:** `wlopm --off HDMI-A-2` (Pi-Signal aus) via `hdmi-release`; wake
> via `hdmi-wake` (echte Tastatur/Maus) → `hdmi-reclaim` (`wlopm --on`).
> **Der wlopm-Blocker war wayvnc (rpi-connect):** eine *ungepatchte* wayvnc hält
> das `zwlr_output_power_manager_v1`-Lock exklusiv (wayvnc commit `380ea7bf`).
> **wayvnc ≥ 0.9.0** (hier installiert: 0.9.1) gibt es nur während des Capturens
> frei → wlopm funktioniert neben rpi-connect, sobald kein Viewer aktiv verbunden
> ist. Der Session-Crash (AOC HPD-wobble → labwc headless `NOOP-1`) wird durch
> `<core><autoEnableOutputs>no</autoEnableOutputs>` + kanshi verhindert.
> **DDC/ddcutil/sudo komplett entfernt.** Siehe `~/.local/bin/hdmi-*` und
> `machines/pi5/hdmi-wake/`. Kein Source-Build nötig — der Fix war schon in 0.9.1.
>
> **⚠️ Nachtrag 2026-07-18 — Reliability-Hardening:** die `NOOP-1`-Desync kann
> beim *Wake* dennoch auftreten (HPD-Wobble); `hdmi-reclaim` recovert jetzt
> selbst via `wlr-randr --on` und cleart das Released-Flag nur bei bestätigtem
> `dpms=On`. Siehe `edges-and-hard-wins.md` → **Win 7**.
>
> **⚠️ Nachtrag 2026-07-19 — Persistenz (prio2) & der echte Wake-Bug:**
> **Anforderung: Fenster bleiben.** Ein Release/Reclaim darf niemals die Session
> killen (foot / firefox / …). Der Persistenz-Mechanismus ist
> `hdmi_force_hotplug=1` (`/boot/firmware/config.txt`, siehe
> `hdmi-force-hotplug.md`): der Connector bleibt „connected“, KMS/labwc droppen
> HDMI-A-2 nie → **keine NOOP-Desync → 10/10 saubere wlopm-Zyklen**.
> Der `lightdm`-Restart (Reclaim-Notfall-Fallback) **killt alle Fenster** → jetzt
> **default OFF** (`HDMI_LIGHTDM_FALLBACK=0`); nur als Notfall opt-in.
> **Der echte „Wiggle weckt nicht"-Bug:** `hdmi-wake` nutzte `EVIOCGNAME=0x80004506`
> (size-Feld = 0) → `name_of()` lieferte für *jedes* Gerät `""` → Wake-on-Input
> hat **nie** gefeuert. Fix: `0x81004506` (`_IOR('E',0x06,256)`). Validiert: 10/10
> Zyklen + Wiggle (Maus & Tastatur via `inject_input.py`-uinput-Injektor) wecken
> zuverlässig, ohne `lightdm` → Fenster bleiben.
>
> **Weitere v0.3-Härtung:** (a) `hdmi-wake` weckt auf `dpms`-Wahrheit, nicht auf
> dem Flag — sonst clearthe reclaim das Flag bei einem *momentanen* dpms=On, die
> danach re-asserterte Desync ließ den Bildschirm stumm aus (kein Wiggle half).
> `reclaim` verifiziert dpms jetzt *stabil* (Re-Check nach 1 s) und retryt, bis es
> hält; `hdmi-wake` retryt den reclaim, bis dpms=On. (b) **Cooloff**
> (`HDMI_COOLOFF=2`): `release()` schreibt eine ~2 s Ignore-Phase
> (`/tmp/hdmi-cooloff`), damit die Handbewegung nach dem manuellen Aus-Schalten
> nicht sofort wieder aufweckt. (c) **Countdown-Format** (waybar,
> `hdmi-idle-status`): Minuten ohne Sekunden (`15m … 1m`), ab ≤30 s
> Sekunden-Countdown (`30s 29s … 0s`).
>
> **⚠️ Nachtrag 2026-07-19 — rpi-connect "virtual screen while off": VERSUCH &
> REVERT.** Es wurde versucht, Screen-Sharing bei ausgeschaltetem Monitor über
> das virtuelle `NOOP-1`-Output am Laufen zu halten (`enable_noop()` +
> `wayvnc_switch()` in `release()`/`reclaim()`, `LABWC_FALLBACK_OUTPUT=NOOP-1`).
> **Regression:** beim nächsten Idle-Release crashte das labwc
> ("Compositor has gone away" -> Login-Screen statt HDMI-off). Root cause:
> `wayvnc_switch("NOOP-1")` ließ wayvnc auf NOOP-1 gebunden; der nächste
> `release()`-Schritt `prune_noop()` riss genau dieses Output weg, das wayvnc
> gerade capturte -> Compositor-Crash (wayvnc#359-Klasse).
> `LABWC_FALLBACK_OUTPUT=NOOP-1` compounding es, indem es NOOP-1 bei JEDEM
> Session-Start erstellt+enabled und damit HDMI-A-2 in `wlopm` shadowed.
> **Fix = Revert** auf die bewährte wlopm-only release/reclaim; 5× Stress-Test
> bestätigt stabil. rpi-connect Screen-Sharing funktioniert NUR bei eingeschaltetem
> Monitor (wayvnc capturt HDMI-A-2); "virtual screen while off" ist zurückgestellt
> bis labwc robustes Output-Management hat. Siehe `edges-and-hard-wins.md` → **Win 8**.

## 1. TL;DR

Der Pi 5 hängt an einem **geteilten AOC-Monitor** (3440×1440, mehrere PCs). Wenn der
Pi leerläuft, soll **das HDMI-Signal des Pi abgeschaltet** werden. Der Monitor
erkennt „Pi-Eingang inaktiv" und wählt über **seine eigene Auto-Input-Auswahl** den
anderen, aktiven PC. Zurückholen nur bei **echter Maus/Tastatur**.

Heute macht das System das Gegenteil: es schaltet den **Monitor** per DDC/CI `D6`
stromlos (er wird dunkel) statt das **Signal** des Pi wegzunehmen. Außerdem weckt es
aus Rausch-Events (HDMI-Jack/CEC/Power) → nachts ~10 h an.

**Werkzeug für Signal-aus:** `wlopm --off HDMI-A-2` (DPMS-off am Connector). labwc
0.9.8 ist neu genug, dass die alten `wlopm`-Render-Bugs vermutlich behoben sind —
**wird im Spike (§6) verifiziert**. Wenn `wlopm` funktioniert, **fällt die komplette
DDC/`ddcutil`/`sudo`-Maschine weg**.

```mermaid
stateDiagram-v2
    [*] --> Aktiv
    Aktiv --> Idle: kein Input
    Idle --> Aktiv: Maus/Tastatur (Reset)
    Idle --> Freigegeben: 15 Min idle\nwlopm --off HDMI-A-2 (Pi-Signal AUS)
    Freigegeben --> Aktiv: Maus/Tastatur am Pi\nwlopm --on HDMI-A-2 (Signal AN)
    note right of Freigegeben
        Pi-Signal weg → Monitor
        wählt selbst den aktiven PC.
        Monitor läuft weiter.
    end note
```

---

## 2. Hintergrund & Problem

**Stack:** Pi 5 · Debian 13 (trixie) · KMS (`vc4-kms-v3d`) · labwc 0.9.8 (Wayland, tty7).
`vcgencmd display_power` / `tvservice` sind auf KMS tot.

**Heutiger Datenfluss (IST, soll ersetzt werden):**

```
swayidle (900s) ─touch─> /tmp/hdmi-dpms-off ─> hdmi-wake ─> ddcutil setvcp D6 04
                                                          (MONITOR stromlos → DUNKEL)
hdmi-wake ─> ≥3 Events/2s aus ALLEN /dev/input/event* ─> ddcutil setvcp D6 01 (AN)
```

**Input-Geräte** (`/proc/bus/input/devices`):
- Rauschen (für Wake **aussperren**): `vc4-hdmi-0/1` (CEC), `vc4-hdmi-0/1 HDMI Jack`
  (EV_SW-Phantom), `pwr_button`.
- Echt (für Wake **zulassen**): `YICHIP Wireless Device` (4–7), `keyd virtual keyboard/pointer` (9, 10).

### Probleme
1. **Falsche OFF-Aktion:** `D6=04` schaltet den **Monitor** stromlos → dunkel statt
   „Pi-Signal weg, Monitor wählt anderen PC".
2. **Wake ungefiltert** → Fehl-Aufwecker aus Phantom-Events → nachts dauerhaft an.
3. **Self-Heal** adoptiert externes `D6` → unerwünschtes Auto-AN.
4. **Doku veraltet** (`input-wake` vs. `hdmi-wake`/`hdmi-idle`, 10 vs. 15 Min, dangling `hdmi-idle.md`).

---

## 3. Ziele & Nicht-Ziele

**Ziele**
- „HDMI aus" = **Pi-Signal** weg (`wlopm --off`); Monitor bleibt laufen und wählt selbst den aktiven PC.
- „HDMI an" **nur** durch echte Maus/Tastatur am Pi.
- DDC/`ddcutil`/`sudo` **entfernen**, wenn `wlopm` zuverlässig arbeitet.

**Nicht-Ziele**
- Aktiv per `VCP 60` den Eingang vorgeben (verworfen — der Monitor wählt selbst).
- Den Monitor per `D6` stromlos schalten (nur optionaler manueller Notfall, F5).
- Andere Maschinen außer pi5.

---

## 4. Invarianten (hart)

> **I1** Im Idle-Pfad wird **nur das Pi-Signal** (Connector-DPMS via `wlopm`) geschaltet —
> niemals der Monitor per `D6` stromlos.
> **I2** „An" passiert **ausschließlich** durch echte Maus/Tastatur — nie durch
> Monitor-Einschalten, Hotplug, CEC oder Power-Taste.
> **I3** Connector `HDMI-A-2` bleibt adoptiert; `wlopm` schaltet nur DPMS, kein Output-Disable
> (vermeidet den headless NOOP-1-Fallback).

---

## 5. Funktionen (konkret)

### F1 — Release (Pi gibt Signal ab)
- **Trigger:** swayidle 15-Min-Idle → Request-Flag **oder** `hdmi off` / Web / Waybar.
- **Aktion:** `wlopm --off HDMI-A-2` (Connector → DPMS Off, Pi sendet kein aktives Signal).
- **Erwartung:** Monitor schaltet selbst auf den aktiven anderen PC; bleibt an.
- **State:** setze `released`-Flag.

### F2 — Reclaim (Pi holt Signal zurück)
- **Trigger:** **nur** echte Maus/Tastatur (≥ `HDMI_WAKE_THRESHOLD`) **oder** `hdmi on` / Web / Waybar.
- **Aktion:** `wlopm --on HDMI-A-2` (DPMS On → Pi-Signal wieder da → Monitor schaltet zurück).
- **State:** lösche `released`-Flag.

### F3 — Gefilterte Wake-Quelle
- `hdmi-wake` wertet nur HID-Geräte aus. **Denylist (Namens-Substring):**
  `vc4-hdmi-` · `HDMI Jack` · `pwr_button` · `gpio`. Erlaubt: `YICHIP …`, `keyd virtual …`.
- Weil Rauschen entfällt: **Wake-Schwelle = 1** (sofort). Konfigurierbar.

### F4 — Status & Konfiguration
- `hdmi status` liest `/sys/class/drm/card1-HDMI-A-2/dpms` (`On`/`Off`) statt `ddcutil`.
- **Config:** `~/.config/hdmi/hdmi.conf` (KEY=VALUE), via `EnvironmentFile=` in Services, `source` im CLI.

  | Key | Default | Bedeutung |
  |-----|---------|-----------|
  | `HDMI_OUTPUT` | `HDMI-A-2` | Connector-Name |
  | `HDMI_WAKE_DENY` | `vc4-hdmi-\|HDMI Jack\|pwr_button\|gpio` | Wake-Denylist |
  | `HDMI_WAKE_THRESHOLD` | `1` | Events zum Aufwecken |
  | `HDMI_WAKE_WINDOW` | `2` | Sekunden-Fenster |
  | `HDMI_IDLE_TIMEOUT` | `900` | swayidle-Timeout |

### F5 — (optional) Notfall-Tiefschlaf
- Nur falls `wlopm` den Monitor nicht zum Umschalten bringt **oder** für „alles aus":
  `hdmi sleep` → `ddcutil setvcp D6 05`; `hdmi wake` → `ddcutil setvcp D6 01`. Nur manuell.

---

## 6. ⚠️ Feasibility-Spike (gate vor Implementierung)

Signal-aus war genau der Pfad, den das heutige System **vermieden** hat. labwc 0.9.8
ist aber neu — wir müssen empirisch klären:

| # | Test | Frage | Messung |
|---|------|-------|---------|
| S1 | `wlopm --off HDMI-A-2` | Schaltet der AOC auf den anderen PC um **und bleibt an** (statt Standby/schwarz)? | Nutzer beobachtet; `cat .../dpms`=Off; labwc lebt |
| S2 | nach S1: `wlopm --on HDMI-A-2` | Kommt das Bild sauber zurück (keine Render-Korruption, kein NOOP-1)? | Nutzer beobachtet; `.../dpms`=On |
| S3 | 20× S1↔S2 zyklisch | labwc auch nach vielen Zyklen stabil? | visuell + `pgrep labwc` |

**Entscheidung nach Spike:**
- S1–S3 ✓ → `wlopm` ist der Mechanismus; DDC wird entfernt. → **Zielzustand**.
- S1 ✗ (Monitor geht schlafen statt umzuschalten) → Alternative prüfen: Output-Disable
  (kanshi `disable`-Profil / `wlr-randr --off`) gegen den headless-Trap; ggf. Fallback auf VCP-60-Input-Switch.

---

## 7. Zustandsdateien (Migration)

| neu | alt | von | an |
|-----|-----|-----|----|
| `/tmp/hdmi-release-request` | `/tmp/hdmi-dpms-off` | swayidle, CLI/Web | hdmi-wake |
| `/tmp/hdmi-released` | `/tmp/hdmi-monitor-off` | hdmi-wake | hdmi-wake, hdmi-idle, CLI/Web |

`hdmi-idle` spiegelt `released` ins Waybar-JSON (`/run/user/<uid>/hdmi-idle.json`).

---

## 8. Zustandsautomat (SOLL)

- **Aktiv** (`dpms=On`): Pi treibt HDMI, Monitor zeigt Pi.
- **Idle** (`dpms=On`, Countdown 0→15:00): nur Timer.
- **Freigegeben** (`dpms=Off`): Pi-Signal weg; Monitor läuft, zeigt anderen PC.

Übergänge siehe Mermaid (§1). **Verboten:** Freigegeben → Aktiv durch Hotplug/CEC/Power/Monitor-Einschalten.

---

## 9. Betroffene Komponenten / Dateien

**Code (`~/.local/bin` + `~/.config`):**
- `hdmi-wake`: `ddcutil D6` → `wlopm --off/--on`; Denylist; Schwelle=1; Self-Heal entfernen.
- `hdmi` (CLI): `status` via DRM-sysfs; `off`→`wlopm --off`; `on`→`wlopm --on`; optional `sleep`/`wake`.
- `hdmi-idle`: `off`→`released`.
- `hdmi-toggle`: unverändert (nutzt `hdmi`).
- `~/.config/swayidle/config`: Flag-Pfad → `/tmp/hdmi-release-request`.
- `~/.config/systemd/user/hdmi-wake.service` + `hdmi-idle.service`: Description korrigieren („keep display alive" ist falsch), `EnvironmentFile=`.
- Neu: `~/.config/hdmi/hdmi.conf`.
- `wlopm` läuft als User im labwc-Session-Service (braucht `WAYLAND_DISPLAY` — vorhanden).

**Doku (`/home/pi/configs`):**
- `machines/pi5/hdmi-wake.md` (kanonisch): DDC→wlopm; Denylist; Spike-Ergebnis.
- `docs/labwc-hdmi-power-off.md` + `labwc-hdmi-power-off/README.md`: Architektur auf Signal-aus.
- `machines/pi5.md`: HDMI-Absatz.
- Dangling `machines/pi5/hdmi-idle.md` anlegen/entfernen.
- `docs/hdmi-state-*.d2` rendern, sobald `d2` installiert.

---

## 10. Offene Entscheidungen (mit Empfehlung)

| # | Frage | Empfehlung |
|---|-------|-----------|
| D1 | Mechanismus Signal-aus: `wlopm` DPMS vs. Output-Disable? | `wlopm` — **sofern Spike S1–S3 ✓** |
| D2 | DDC/`ddcutil`/`sudo` komplett entfernen? | ja, wenn `wlopm` zuverlässig |
| D3 | Wake-Schwelle nach Filter? | `1` |
| D4 | Zustandsdateien umbenennen? | ja (§7) |
| D5 | Notfall `D6`-Tiefschlaf (F5) behalten? | ja, optional |
| D6 | Denylist vs. Allowlist? | Denylist |

---

## 11. Akzeptanzkriterien & Testplan

| AC | Prüfung | Messung |
|----|---------|---------|
| AC1 | 15 Min Idle → Pi-Signal aus, **Monitor schaltet auf anderen PC, bleibt an** | `.../dpms`=Off; Nutzer: anderer PC sichtbar |
| AC2 | Phantom weckt **nicht** | Input weg; Hotplug via `evtest` → `dpms` bleibt Off |
| AC3 | Maus/Tastatur → Signal an, Monitor zurück, < 2 s | `.../dpms`=On; Nutzer: Pi sichtbar |
| AC4 | labwc nach 20 Zyklen intakt | kein NOOP-1, keine Render-Korruption |
| AC5 | `hdmi status` korrekt | via DRM-sysfs dpms |
| AC6 | Waybar zeigt „freigegeben" | `hdmi-idle-status` |

**Rauchtest nach Implementierung:**
```bash
hdmi off && sleep 1 && cat /sys/class/drm/card1-HDMI-A-2/dpms   # → Off
hdmi on  && sleep 1 && cat /sys/class/drm/card1-HDMI-A-2/dpms   # → On
```

---

## 12. Migration / Rollout

1. **Spike (§6)** ausführen → Mechanismus finalisieren.
2. `~/.config/hdmi/hdmi.conf` anlegen.
3. `hdmi-wake`/`hdmi`/`hdmi-idle` + Services + swayidle-Config umstellen.
4. `systemctl --user daemon-reload && systemctl --user restart hdmi-wake hdmi-idle`; labwc neu starten (swayidle-cgroup).
5. Rauchtest (§11); 1 Nacht beobachten (AC1/AC2).
6. Doku (§9) aktualisieren; DDC-Reste entfernen.

---

## 13. Risiken
- **`wlopm` + labwc 0.9.8** könnte die alten Render-Bugs noch haben → Spike klärt.
- **Monitor-Verhalten bei DPMS-off** kann „Standby/schlafen" statt „Input wechseln" sein → dann Output-Disable oder VCP-60-Fallback.
- **Output-Disable** riskiert headless NOOP-1 / `wlr-randr`-Segfault → nur als Fallback.
