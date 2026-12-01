# Raspi Web Dashboard — pi5

Live Pi stats + HDMI signal toggle at **https://rokkasa.com/raspi/**.

This documents the web/API layer. Monitor control is now wlopm-based
(`hdmi-release` / `hdmi-reclaim`); see [`hdmi-signal-off-prd.md`](hdmi-signal-off-prd.md)
(OUTCOME 2026-07-09). The old DDC [`hdmi-wake.md`](hdmi-wake.md) is superseded.

## Components

| component | path | what |
|---|---|---|
| page | `/var/www/html/raspi/index.html` | static HTML, calls the API below |
| API | `/home/pi/configs/scripts/raspi-status.py` | stdlib `http.server`, port 5556 |
| service | `/home/pi/configs/scripts/raspi-status.service` | systemd system unit (runs the API as user `pi`) |

### Tracked copies in this repo

| live path | repo snapshot |
|---|---|
| `/var/www/html/raspi/index.html` | [`raspi-web/index.html`](raspi-web/index.html) |
| `/home/pi/configs/scripts/raspi-status.py` | [`../../scripts/raspi-status.py`](../../scripts/raspi-status.py) |
| `/etc/systemd/system/raspi-status.service` | [`../../scripts/raspi-status.service`](../../scripts/raspi-status.service) |

Deploy after edits:

```bash
sudo cp configs/machines/pi5/raspi-web/index.html /var/www/html/raspi/index.html
sudo cp configs/scripts/raspi-status.service /etc/systemd/system/raspi-status.service
sudo systemctl daemon-reload && sudo systemctl restart raspi-status
```

## What it shows

hostname, uptime, load average, CPU temp, memory (used/total), disk
(used/total + %), and signal on/off status with **signalon/signaloff** buttons.
Auto-refreshes every 10s.

## API endpoints

| Endpoint | Method | Description |
|---|---|---|
| `/raspi/api/stats` | GET | JSON with all stats + monitor state |
| `/raspi/api/monitor/on` | POST | Signal on (DDC `D6=1`, clears daemon off-state) |
| `/raspi/api/monitor/off` | POST | Signal off (sets the daemon's off-flag; same as idle timeout) |

`monitor/off` writes `/tmp/hdmi-dpms-off` — the same flag `swayidle` writes on
idle timeout — so the `hdmi-wake` daemon powers the monitor down and arms
wake-on-input. `monitor/on` does the DDC/CI power-up directly and clears the
daemon's state. See [`hdmi-wake.md`](hdmi-wake.md) → Architecture.

## nginx

Proxied in both server blocks (port 80 and 2284):

```nginx
location /raspi/api/ {
    proxy_pass http://127.0.0.1:5556/api/;
}
```

`absolute_redirect off` is set on both server blocks to prevent directory
redirects from rewriting the host to the machine hostname.

## Adding a new button to the web page

The dashboard is a static HTML page that calls the tiny Python HTTP API.
Adding a button is two small edits — one backend, one frontend — then a
service restart.

### 1. Backend — add an API endpoint

In `/home/pi/configs/scripts/raspi-status.py`, add a branch to the `do_POST`
handler (and a helper function if the action is non-trivial). POST endpoints
are stateless and return `204 No Content`; the page polls `/api/stats` to
confirm the result.

```python
def do_POST(self):
    if self.path == '/api/monitor/on':
        monitor_set(True)
        self.send_response(204); self.end_headers()
    elif self.path == '/api/monitor/off':
        monitor_set(False)
        self.send_response(204); self.end_headers()
    elif self.path == '/api/reboot':                       # ← new
        subprocess.Popen(['sudo', 'systemctl', 'reboot'])
        self.send_response(204); self.end_headers()
    else:
        self.send_response(404); self.end_headers()
```

If the new endpoint needs to report state, add a field to the `stats()` dict
returned by `GET /api/stats` — the frontend already re-fetches it every 10s.

> The API runs as user `pi`. Anything needing root goes through `sudo` — add a
> passwordless sudoers line in `/etc/sudoers.d/` for the exact command (see how
> `ddcutil` is allow-listed in [`hdmi-wake.md`](hdmi-wake.md) → Dependencies).

### 2. Frontend — add the button

In `/var/www/html/raspi/index.html`, drop a `<button>` into the `.btn-group`
(or a new `.monitor-row`) and give it an `onclick`:

```html
<div class="btn-group">
  <button class="btn" id="btn-on"  onclick="setMonitor('on')">signalon</button>
  <button class="btn" id="btn-off" onclick="setMonitor('off')">signaloff</button>
  <button class="btn" id="btn-reboot" onclick="post('/reboot', this)">reboot</button>  <!-- ← new -->
</div>
```

Add a small JS helper alongside the existing `setMonitor()`:

```javascript
async function post(path, btn){
  btn.disabled = true;
  try { await fetch('/raspi/api'+path, {method:'POST'}); }
  catch(e){ document.getElementById('error').textContent='command failed'; }
  await new Promise(r=>setTimeout(r,2500));
  btn.disabled = false;
  refresh();   // re-poll stats
}
```

### 3. Reload

```bash
sudo systemctl restart raspi-status   # backend: pick up the new route
# frontend is static — just reload the browser (hard-refresh to bust cache)
```

### Test

```bash
curl -i -X POST https://rokkasa.com/raspi/api/<your-endpoint>
```

That's the whole loop: **route in `raspi-status.py`** → **button + `fetch()` in
`index.html`** → **restart `raspi-status`**.

## Troubleshooting

```bash
# Check the web API
curl https://rokkasa.com/raspi/api/stats | python3 -m json.tool

# API service logs
journalctl -u raspi-status -n 20

# Monitor power + wake daemon (see hdmi-wake.md for full troubleshooting)
sudo ddcutil getvcp D6 --display 1
systemctl --user status hdmi-wake
```
