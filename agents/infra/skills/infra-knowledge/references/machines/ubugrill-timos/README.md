# ubugrill: TIMOS-Dienste (Mirror)

Live-Stand von 2026-11-18. Die Originale:
- systemd (user): `~/.config/systemd/user/timos-*.service`
- nginx: `/etc/nginx/sites-available/grill-timos.conf` (→ sites-enabled)

Dienste: timos-caret-dev (Editor :4321) · timos-feedback (:4324) ·
timos-deploy (Stufe-2-Live-Schalten :4325).

Units brauchen PATH=%h/.local/bin + LC_ALL=C.UTF-8 (System-Node zu alt für
Astro 7.4; Locale-Fehler brechen perl -pi -e im deploy-hostinger.sh).
Nach Änderungen: hier spiegeln — diese Kopie ist Doku/Restore, nicht aktiv.
