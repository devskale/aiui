# skaleshare works-root: KEIN Autocommit (Nutzer-Entscheidung 2026-10-21)

**Status: verbindlich.** Keine Maschine betreibt einen Auto-Commit-Timer
(LaunchAgent / cron / systemd) auf `~/code/skaleshare/works`.

## Warum (Retro)

Der `issues`-Skill dokumentierte einst ein Recovery-Netz: stündlicher
`git add -A && git commit` im geteilten works-root, pro Maschine, als
Rettungsnetz für `issues purge`. In der Praxis korrupte das den Repo-Zweimal
(2026-10-20/21):

- **Ursache:** mehrere Maschinen committen in denselben über Syncthing
  gesyncten `.git`-Ordner. Git verträgt keine konkurrierenden Writer;
  Syncthing synct `.git`-Internals mitten in laufende Operationen →
  zerrissene Indexe/Objekte.
- **Entscheidung (User, 2026-10-21):** Autocommit entfernt, nicht gewollt.
  Belegt im works-root-Log: Commit `3242db1` *"autocommit-LaunchAgent
  entfernt (User: nicht gewollt; Ursache der Repo-Korruption, 2× …)"*.

## Konsequenzen

- `issues purge` ist **überall final** — kein Schnappschuss-Netz.
- Wiederherstellung nur durch manuelle Commits, die zufällig *vor* dem
  Fehler liefen (`git -C ~/code/skaleshare/works log`).
- Wer Echtzeit-History will: am jeweiligen Rechner ein *separates, nicht
  gesynctes* Backup (z.B. rsync-Snapshot nach `~/backups/works/`) — nie ein
  zweiter Git-Writer im gesyncten `.git`.

## Maschinen-Check (2026-10-23, mac via ssh)

| Maschine | works-root | .autocommit.sh | LaunchAgent/cron/systemd |
|---|---|---|---|
| mac | ✓ | ✗ | ✗ |
| pi5 | ✓ | ✗ | ✗ |
| lubu | ✓ | ✗ | ✗ |
| amd | ✓ | ✗ | nur models.json-Copy (harmlos) |
| amp / tu / ubugrill | ✗ kein root | — | — |
| amd1 | offline — bei Kontakt nachprüfen | ? | ? |

## Wiedereinführung?

Nur mit neuer Lösung für die Grundursache (z.B. Single-Writer: genau EINE
Maschine committet, alle anderen nur lesen — oder .git aus der Syncthing-
Synchronisation ausschließen und pro Maschine ein eigenes Snapshot-Repo
fahren). Bis dahin: Finger weg, der doctor des issues-Skills warnt aktiv
davor (seit 2026-10-23).
