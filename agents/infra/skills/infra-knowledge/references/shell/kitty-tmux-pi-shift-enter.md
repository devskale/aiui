# Fix Shift+Enter in Kitty + tmux + PI

## Problem
Shift+Enter works in plain kitty, but not when running inside tmux, which breaks PI's keyboard shortcuts.

## Root Cause
1. Kitty doesn't send distinct escape sequences for modified Enter by default
2. tmux needs to be configured to use the kitty terminal type and forward extended keys
3. PI's TUI supports Kitty protocol but needs the terminal to send the correct sequences

## Solution

### 1. Configure Kitty (~/.config/kitty/kitty.conf)
Add a mapping for Shift+Enter to send the Kitty CSI-u escape sequence:

```conf
map shift+enter send_text all \x1b[13;2u
```

### 2. Configure tmux (~/.tmux.conf)
Set the default terminal to `xterm-kitty` and enable extended keys:

```conf
# Use kitty terminal type
set -g default-terminal "xterm-kitty"

# Enable extended keys for modifier support
set -g extended-keys always
set -s extended-keys-format csi-u
set -as terminal-features 'xterm*:extkeys'
set-option -ga terminal-overrides ",xterm-kitty:extkeys"
```

### 3. Restart Everything
1. **Quit kitty completely**: `Cmd+Q`
2. **Reopen kitty**
3. **Restart tmux**: `tmux kill-server` then `tmux`

### 4. Verify
Inside tmux, run:
```bash
echo $TERM          # Should show: xterm-kitty
cat -v               # Press Shift+Enter, should show: ^[[13;2u
```

## Files Modified
- `~/.config/kitty/kitty.conf` - Added Shift+Enter key mapping
- `~/.tmux.conf` - Set default-terminal and extended-keys options

## Reference
- Kitty keyboard protocol: https://sw.kovidgoyal.net/kitty/keyboard-protocol/
- PI TUI keys.ts: ~/code/agentic/pi-mono/packages/tui/src/keys.ts
- Sibling issue — image rendering over SSH (Ghostty→SSH→herdr→pi): [`herdrpi/imagesoverssh.md`](../herdrpi/imagesoverssh.md)
