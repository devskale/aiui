# Chrome SIGSEGV beim Start — appmenu-gtk-module (ubugrill, 2026-09-15)

> Symptom: Google Chrome crasht beim GUI-Start sofort (SIGSEGV), egal welche Version.
> Root Cause: KDE schrieb `appmenu-gtk-module` in `~/.config/gtk-3.0/settings.ini`
> → Modul wird in jede GTK3-App injiziert → GMenu/GDBus-Hook crasht Chromes Mainloop.

## TL;DR

```bash
# Fix (sofort):
grep gtk-modules ~/.config/gtk-3.0/settings.ini
# Zeile enthält appmenu-gtk-module? → raus damit:
sed -i 's/^gtk-modules=.*/gtk-modules=colorreload-gtk-module:window-decorations-gtk-module/' ~/.config/gtk-3.0/settings.ini

# Dauerhaft (K.O. für globales Menü in GTK-Apps, wer's braucht):
sudo apt remove appmenu-gtk-module
```

## Symptome

- Chrome (Icon, Terminal, egal) startet, stirbt sofort. Journal/apport:
  `/var/crash/_opt_google_chrome_chrome.1000.crash`, `Signal 11 SIGSEGV`
- **Headless funktioniert** (`google-chrome --headless --dump-dom about:blank` → exit 0)
- **ZCode/Electron funktioniert** — nur Google Chrome stirbt
- Bleibt ggf. stale `SingletonLock` zurück (zeigt auf tote PID) → dann startet
  Chrome gar nicht mehr sichtbar; Lock vorher löschen:
  `rm -f ~/.config/google-chrome/Singleton*`

## Environment

- Ubuntu 24.04, KDE Plasma X11 (`DISPLAY=:0`), AMD RX 580
- google-chrome-stable 152 **und** 153 — beide crashten (Update war NICHT schuld!)
- herdr/pi-Umgebung (Debugging lief aus pi-Session via bash — DISPLAY=:0 mitgeben)

## Falsche Fährten (alle widerlegt)

| Verdacht | Test | Ergebnis |
|---|---|---|
| Chrome-153-Update (heute 09:58) | Downgrade auf 152 (deb in /var/cache/apt/archives) | ❌ crashte weiter |
| GPU / AMD-Treiber | `--disable-gpu` | ❌ |
| Profil korrupt | frisches `--user-data-dir=/tmp/x` | ❌ |
| IBus / IME | kein ibus-daemon; `XMODIFIERS=@im=none GTK_IM_MODULE=xim` | ❌ |
| xdg-desktop-portal | Service-Restart | ❌ |
| power-profiles-daemon (heute 09:58 geupdatet!) | `systemctl stop` + Test | ❌ |
| GIO-Module (dconf etc.) | `GIO_MODULE_DIR=` (leer) | ❌ |
| Qt5/KF5 in Chrome via `/opt/google/chrome/libqt5_shim.so` | Shim weg-renamen | ❌ (nur Passagier) |
| dconf user DB | `mv ~/.config/dconf` | ❌ |

## Beweisführung (reproduzierbar)

1. **gdb-Backtrace**: `gdb -batch -ex run -ex "bt 14" --args /opt/google/chrome/chrome --user-data-dir=/tmp/t --no-first-run --disable-gpu --disable-crashpad about:blank`
   (Achtung: `/usr/bin/google-chrome` ist Shell-Wrapper → echte Binary `/opt/google/chrome/chrome` nehmen!)
   → Crash in `g_main_context_iteration` → libgio-Callback-Kette → Sprung in
   Nicht-Code-Mapping. PC lag zufällig in `libmd4c.so`-Rodata (md4c = Qt5Gui-Dep — Täuschung).
2. **XDG-Bisektion** (der entscheidende Trick):
   ```bash
   mkdir -p /tmp/xdg-test/{data,config}
   timeout 10 env DISPLAY=:0 XDG_DATA_HOME=/tmp/xdg-test/data XDG_CONFIG_HOME=/tmp/xdg-test/config \
     google-chrome --user-data-dir=/tmp/x --no-first-run about:blank
   # exit 124 (=timeout = LEBT) → Schuld liegt in ~/.config oder ~/.local/share
   ```
   Dann nur XDG_CONFIG_HOME umleiten → lebt → Schuld in **~/.config**.
3. **Halbierungs-Bisektion** in Kopie: `cp -a ~/.config /tmp/cfg-test`, per Loop
   Hälften weg-moven + Testlauf (crash=139/lebt=124), 7 Runden → `gtk-3.0`.
4. **Modul-Einzeltest**: `gtk-modules=` in der Kopie je einzeln setzen →
   colorreload ✓, window-decorations ✓, **appmenu-gtk-module 💥**.

## Root Cause

`~/.config/gtk-3.0/settings.ini` (mtime = Zeitpunkt des KDE-Tweaks, hier 13:07):

```ini
gtk-modules=colorreload-gtk-module:window-decorations-gtk-module:appmenu-gtk-module
```

KDE (kde-gtk-config / Systemeinstellungen → Anwendungs-Stil → GNOME/GTK-Anwendungen)
schreibt die Zeile neu, sobald dort etwas geändert wird. Das `appmenu-gtk-module`
(Paket `appmenu-gtk-module`) injiziert sich in GTK3-Apps und crasht Chromes
libgio-Mainloop-Dispatch (GMenu/GDBus-Hook, Springen in ungültige Funktionszeiger).
Andere GTK3-Apps überleben meist — Chrome nicht.

## Fix & Aufräumen (damals durchgeführt)

1. `appmenu-gtk-module` aus gtk-modules-Zeile entfernt (andere beiden behalten)
2. Chrome-Shim zurück: `sudo mv /opt/google/chrome/libqt5_shim.so.DISABLED …so`
3. Chrome 153 aus apt-Cache reinstalliert, `apt-mark unhold` wieder entfernt
4. Verifikation: normaler Launch → PID stabil

## Falls es wieder kommt

- KDE GTK-Einstellungen speichern → Zeile kommt evtl. zurück → sed wiederholen
  oder `sudo apt remove appmenu-gtk-module`
- Erste Diagnose: `head -3 /var/crash/_opt_google_chrome_chrome.*.crash` (Signal?),
  `google-chrome --headless --dump-dom about:blank` (geht → GUI-Pfad → XDG-Bisektion)

## Transfer

Die XDG-Halbierungsmethode funktioniert für JEDE App, die nur mit sauberem HOME
läuft: `/tmp`-HOME bauen, kopieren, halbieren. 6–7 Testläufe à ~8 s isolieren
aus >40 Kandidaten eine einzige Datei.
