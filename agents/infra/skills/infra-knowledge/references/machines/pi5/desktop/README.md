# Pi 5 Desktop (labwc + Wayland) Setup

**Date:** 2026-07-04
**Status:** 🟢 Working (Catppuccin Mocha, integer scale, themed)
**Hardware:** Pi 5, AOC U34E2M (3440×1440) on HDMI-A-2
**OS:** Debian 13 (trixie), labwc 0.9.8

## What's here

Version-controlled copies of the live configs in `~/.config/`:

| repo path | live path | purpose |
|---|---|---|
| `labwc/rc.xml` | `~/.config/labwc/rc.xml` | keybinds, theme, workspaces, mouse |
| `labwc/menu.xml` | `~/.config/labwc/menu.xml` | root-menu (Super+Space) — Terminal/Browser/Files/Zed/Lock/Reconfigure/Exit |
| `labwc/environment` | `~/.config/labwc/environment` | env vars (XKB, cursor, backends) |
| `labwc/autostart` | `~/.config/labwc/autostart` | waybar, kanshi, swayidle, hdmi-wake/idle (no swaybg — see below) |
| `waybar/config` | `~/.config/waybar/config` | bar modules + layout |
| `waybar/style.css` | `~/.config/waybar/style.css` | Catppuccin Mocha styling |
| `kanshi/config` | `~/.config/kanshi/config` | pins HDMI-A-2 (mode + scale) |
| `fuzzel/fuzzel.ini` | `~/.config/fuzzel/fuzzel.ini` | app launcher |
| `dunst/dunstrc` | `~/.config/dunst/dunstrc` | notifications |

## Theme

- **Palette:** Catppuccin Mocha (base `#1e1e2e`, surface `#313244`, accent blue `#89b4fa`)
- **GTK:** `catppuccin-mocha-blue-standard+default` (installed via the official `install.py` from [catppuccin/gtk](https://github.com/catppuccin/gtk))
- **Icons:** Papirus (`apt install papirus-icon-theme`)
- **Cursor:** Bibata Modern Classic, size 32 (`apt install bibata-cursor-theme`)
- **labwc window decorations:** built-in dark theme (no openbox-3 theme matches Catppuccin; the built-in dark blends fine)
- **Consistent across:** waybar, fuzzel, dunst, GTK apps, labwc decorations

Apply via gsettings:
```bash
gsettings set org.gnome.desktop.interface gtk-theme 'catppuccin-mocha-blue-standard+default'
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
gsettings set org.gnome.desktop.interface icon-theme 'Papirus'
gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic'
gsettings set org.gnome.desktop.interface cursor-size 32
```

## Scale — IMPORTANT: use integer (1.0), not fractional (1.25)

**Do not set a fractional scale (1.25, 1.5) on labwc 0.9.x.** It breaks layer-shell
surfaces (waybar, swaybg) — they reserve space but render nothing (black). This is
a confirmed labwc bug: [labwc#1527](https://github.com/labwc/labwc/issues/1527)
("labwc on fractional scales incorrectly renders view"). The maintainer's guidance:
use **integer scale (1 or 2) + DPI-aware apps** (bigger fonts/icons).

We compensate for staying at 1.0 by bumping font sizes:
- waybar: 16px (in `waybar/style.css`)
- fuzzel: 16 (`fuzzel.ini`)
- labwc window titles: 14 (`rc.xml` `<theme><font><size>`)
- dunst: 14 (`dunstrc`)
- cursor: 32 (`environment` `XCURSOR_SIZE=32`)

kanshi config sets `scale 1.0` explicitly (labwc's scale is "sticky" — if you set
1.25 once, removing it from the config doesn't revert it; you must set `scale 1.0`
explicitly to override).

### The real fix (not available on stock Debian trixie)

Raspberry Pi OS 2025-11-24 shipped an updated labwc with proper HiDPI/fractional-
scale support. On stock Debian trixie you're stuck at labwc 0.9.8. To get the fix:
either switch to Raspberry Pi OS, or wait for a newer labwc to land in Debian.

## waybar gotchas

### Do NOT start `swaybg` — it conflicts with `pcmanfm --desktop`

The system autostart (`/etc/xdg/labwc/autostart`, from `rpd-wayland-core`)
already runs `lwrespawn pcmanfm-pi` (= `pcmanfm --desktop`), which paints the
wallpaper **and** manages desktop icons via gtk-layer-shell (bottom layer).
labwc runs **both** the system and user autostart files (it merges, doesn't
override), so adding `swaybg` to the user autostart puts two layer-shell
surfaces on the bottom layer fighting over the background.

On labwc 0.9.8 this desyncs when pcmanfm reconfigures (e.g. changing the
wallpaper via the RPi OS "Control Centre" / `rpcc desktop`): pcmanfm's surface
stops painting (screen falls back to swaybg's navy), icons vanish, and
`pcmanfm --reconfigure` blocks forever — the "Control Centre" window that
won't close. pcmanfm is what the wallpaper picker talks to, so it must be the
sole background painter. **Don't add swaybg to the user autostart.**
Full story: `machines/pi5/edges-and-hard-wins.md` ("Dual background painter").

### `wlr/workspaces` module not compiled in

The Debian waybar build has `wlr/taskbar` but **not** `wlr/workspaces` (only
`hyprland/workspaces` and `sway/workspaces`). Using `wlr/workspaces` in the config
silently logs `Unknown module: wlr/workspaces` and the left side of the bar is empty.

**Fix:** use `wlr/taskbar` for window switching. Check available modules with:
```bash
strings $(which waybar) | grep -oE '(wlr|hyprland|sway)/[a-z]+' | sort -u
```

### `layer: bottom` hides the bar under swaybg

Both swaybg and waybar default to the bottom layer. swaybg (fullscreen) paints
over waybar, so the bar is invisible. **Fix:** set `"layer": "top"` in the waybar
config so it renders above the wallpaper.

## Live scale changes break rendering

Changing the output scale live (via kanshi reload) corrupts labwc's layer-shell
rendering — waybar/swaybg stop painting, and a `labwc --reconfigure` or kanshi
reload won't recover it. **A full `sudo systemctl restart lightdm` is required**
to get a clean compositor state after a scale change. SSH sessions survive this.

## rpi-connect screen sharing (wayvnc capture)

[rpi-connect](https://connect.raspberrypi.com/) provides remote shell + screen
sharing. **Remote shell always works.** Screen sharing uses **wayvnc**, which
captures a single wlroots output. On this setup it works **while the monitor is
ON** — wayvnc captures `HDMI-A-2` (the real output).

**When the monitor is idle-released (off):** screen sharing will NOT connect.
There is no live output for wayvnc to capture (`HDMI-A-2` is `Enabled: no`).
Capturing the headless `NOOP-1` output was attempted and **reverted** — it
crashes labwc 0.9.8 (wayvnc bound to `NOOP-1`, then `release()`'s `prune_noop()`
tears down the captured output → compositor dies → login screen). Full story:
`machines/pi5/edges-and-hard-wins.md` Win 8. **Workaround while off:** use remote
shell, or wake the monitor (`hdmi on` / wiggle) then screen-share.

```bash
rpi-connect status                       # signed in? sessions active?
rpi-connect doctor                        # full connectivity check
wayvncctl --socket=$XDG_RUNTIME_DIR/rpi-connect-wayvnc-ctl.sock output-list
                                          # which output is wayvnc capturing? (* = active)
systemctl --user restart rpi-connect-wayvnc.service   # emergency: re-select output
```

## After reboot — verify

```bash
# Bar rendering?
sudo -u pi XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 \
  grim /tmp/check.png && python3 -c "
from PIL import Image
img=Image.open('/tmp/check.png')
print('top bar:', [img.getpixel((x,5)) for x in (100,1000,2000)])
"  # expect non-black pixels

# Scale (should be 1.0)
sudo -u pi XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 wlr-randr | grep -i scale

# Theme
gsettings get org.gnome.desktop.interface gtk-theme   # catppuccin-mocha-blue-standard+default
gsettings get org.gnome.desktop.interface cursor-theme # Bibata-Modern-Classic
```

## Keybindings (from rc.xml)

| key | action |
|---|---|
| `Super_L` (Super alone) | fuzzel launcher |
| `Super+Space` | root menu (labwc menu.xml) |
| `Super+Return` | xfce4-terminal |
| `Super+E` | thunar |
| `Super+B` | chromium |
| `Super+X` | swaylock |
| `Super+Q` | close window |
| `Super+F` | toggle maximize |
| `Alt+Tab` / `Shift+Alt+Tab` | next/prev window |
| `Super+1..5` | go to workspace |
| `Super+Shift+1..5` | send to workspace |
| volume keys | wpctl volume/mute |
| `Print` / `Super+Print` / `Super+Shift+S` | screenshots (full/save/region) |
| `Super+Shift+V` | clipmenu (clipboard history) |

## References

- [labwc issue #1527 — fractional scale rendering](https://github.com/labwc/labwc/issues/1527)
- [Catppuccin GTK](https://github.com/catppuccin/gtk)
- [Catppuccin palette](https://catppuccin.com/palette/)
- [waybar wiki](https://github.com/Alexays/Waybar/wiki)
- [Raspberry Pi OS 2025-11-24 — HiDPI scaling](https://www.raspberrypi.com/news/a-new-release-of-raspberry-pi-os/)
