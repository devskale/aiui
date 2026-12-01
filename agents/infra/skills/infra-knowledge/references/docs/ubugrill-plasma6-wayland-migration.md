# ubugrill — Plasma 6 / Wayland Migration (Plan)

Erstellt 2026-09-15 nach SOTA-Recherche (KDE-Blog, LinuxJunkies, Tuxedo).
**Nicht ausgeführt** — braucht ein Wartungsfenster (~½ Tag).

## Status quo

| | |
|---|---|
| OS / Desktop | Ubuntu 24.04.5 LTS, KDE Plasma 5.27.12, **X11** |
| GPU | AMD RX 580 (Ellesmere, amdgpu) — Wayland-Optimalfall, kein NVIDIA |
| Monitore | 2× 2560x1440 (HDMI-A-0 + DisplayPort-0), identische Skalierung |
| Rolle | Server (weeks-long uptime, Reverse-SSH via amd) + Desktop |

## Warum

- SOTA für Multi-Monitor ist Plasma 6 + Wayland: pro-Monitor Scaling **und**
  Refresh-Rate, sauberes Fractional Scaling (6.3+ Pixel-Grid), HDR/ICC,
  tear-free, stabiles Hotplug. KDE Bewertung 2025-06: X11 Multi-Display
  „painful" im Vergleich.
- KDE schaltet die Plasma-X11-Session langfristig ab → X11 ist eine Sackgasse.
- Langer Atem: 24.04 LTS ist bis 2029 supported — **kein Zeitdruck**.

## Empfohlener Pfad: Dist-Upgrade auf 26.04 LTS

Plasma 6 kommt per Dist-Upgrade auf die nächste LTS. **Nicht** Kubuntu-Backports-PPA
auf diesem Kasten (Third-Party-Risk auf einem Server, miese Repro-Reihenfolge bei
do-release-upgrade).

### Wartungsfenster-Checkliste

1. **Backup:** Root-Snapshot (Timeshift/Clonezilla/zfs-send — je nachdem was
   existiert; vor Termin festlegen!). `configs/` + `~/.pi/` sind eh in git.
2. **Configs exportieren** (sichern vor Upgrade):
   - `~/.config/powermanagementprofilesrc` (60-min-DPMS, kein Suspend)
   - `~/.config/plasma-org.kde.plasma.desktop-appletsrc` (Panels 3/30/55/59)
   - `/etc/systemd/journald.conf.d/90-maxuse.conf`, sleep-target-Masks
   - `grill-rtunnel.service`, `~/.pi/agent/APPEND_SYSTEM.md`
3. **Upgrade über SSH:** `ssh ubugrill` (Reverse-Tunnel überlebt, da
   unabhängig vom Desktop), in `tmux`. `sudo do-release-upgrade`.
   display-manager-Neustarts während des Upgrades egalen die GUI — SSH bleibt.
4. **Session:** SDDM → **Wayland (Plasma 6)** wählen; X11-Session bleibt als
   Fallback installiert (deprecated, aber da).
5. **Verify-Liste:**
   - [ ] Beide Monitore richtig (2× 1440p, Panel-Layout: oben Header + unten
         Taskleiste auf beiden — appletsrc wandert i. d. R. mit, Notfall: Export
         aus Schritt 2)
   - [ ] Power: Screens-off nach 60 min, `systemctl suspend` → Access denied,
         Masks noch da
   - [ ] journald-Cap aktiv, `grill-rtunnel` active
   - [ ] Apps: ghostty, herdr, Chrome, pi-Agenten
   - [ ] Wayland-spezifisch: Screen-Sharing (pipewire), Clipboard, ggf.
         Global-Menu-Widget erneut prüfen
6. **Rollback:** Snapshot zurückspielen — oder X11-Session in 26.04 nutzen,
   bis Restprobleme gefixt sind.

## Bekannte Wayland-Reibungspunkte (vom KDE-Blog, 2025-06)

- LibreOffice-UI zu groß bei mixed-DPI (trifft uns nicht: identische Monitore)
- VM-Clipboard, AutoKey/Text-Expander, KVM-Tools → Alternativen einplanen
- Kein `xset`/`xrandr` mehr fürs Session-Management (unsere DPMS-Tests laufen
  dann über powerdevil/KWin — APPEND_SYSTEM-Testregeln entsprechend anpassen)
