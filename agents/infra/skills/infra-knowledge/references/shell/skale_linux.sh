#!/usr/bin/env bash
# skale_linux.sh — Linux data collector (sourced by skalerc)
# Sets: _me _host _myip _ipext _os _kernel _arch
#       cpu_count cpu_model cpu_ghz
#       DISK1-4 RAM1-3 RAM_PERCENT
#       _nginx_bin _nginx_conf _nginx_sites_dirs

# ── Basic info ──────────────────────────────────────────────────────────────
_me=$(whoami)
_host=$(hostname -s 2>/dev/null || hostname)

# ── Internal IP ─────────────────────────────────────────────────────────────
_myip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')
[[ -z "$_myip" ]] && _myip=$(hostname -I 2>/dev/null | awk '{print $1}')
[[ -z "$_myip" ]] && _myip="N/A"

# ── External IP (cached, async refresh) ─────────────────────────────────────
_ipext_cache="$HOME/.cache/skale_external_ip"
if [[ -f "$_ipext_cache" ]]; then
    _ipext_age=$(( $(date +%s) - $(stat -c %Y "$_ipext_cache" 2>/dev/null || echo 0) ))
    [[ $_ipext_age -gt 300 ]] && (mkdir -p "${_ipext_cache%/*}" && curl -s --max-time 2 ifconfig.co > "$_ipext_cache" 2>/dev/null &)
    _ipext=$(tr -d '[:space:]' < "$_ipext_cache" 2>/dev/null)
else
    (mkdir -p "${_ipext_cache%/*}" && curl -s --max-time 2 ifconfig.co > "$_ipext_cache" 2>/dev/null &)
    _ipext="fetching..."
fi
[[ -z "$_ipext" ]] && _ipext="N/A"

# ── System info (prefer fast /etc/os-release, fallback hostnamectl) ─────────
if [[ -f /etc/os-release ]]; then
    _os=$(grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2)
else
    _os=$(uname -s)
fi
_kernel=$(uname -r)
_arch=$(uname -m)

# ── CPU ─────────────────────────────────────────────────────────────────────
cpu_count=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo "?")
cpu_model=""  cpu_ghz=""

if command -v lscpu &>/dev/null; then
    _lscpu=$(LC_ALL=C lscpu 2>/dev/null)
    cpu_model=$(echo "$_lscpu" | awk -F: '/Model name/{gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}')
    cpu_freq_raw=$(echo "$_lscpu" | awk '/CPU max MHz/{print $4; exit}')
fi
[[ -z "$cpu_model" ]] && cpu_model=$(awk -F: '/model name/{gsub(/^[ \t]+/, "", $2); print $2; exit}' /proc/cpuinfo 2>/dev/null)
[[ -z "$cpu_model" ]] && cpu_model=$(awk -F: '/Model/{gsub(/^[ \t]+/, "", $2); print $2; exit}' /proc/cpuinfo 2>/dev/null)
# Strip trailing @freq if model name already includes it (e.g. Intel Celeron J1900)
cpu_model=$(echo "${cpu_model:-Unknown}" | sed 's/\s*@\s*[0-9.]*GHz$//')

[[ -z "${cpu_freq_raw:-}" ]] && cpu_freq_raw=$(awk '/cpu MHz/{print $4; exit}' /proc/cpuinfo 2>/dev/null)
[[ -n "$cpu_freq_raw" ]] && cpu_ghz=$(awk "BEGIN {printf \"%.1f\", $cpu_freq_raw/1000}")

# ── Disk ────────────────────────────────────────────────────────────────────
read -r DISK1 DISK2 DISK3 DISK4 <<< $(LC_ALL=C df -h / | awk 'NR==2 {print $2, $3, $4, $5}')

# ── RAM ─────────────────────────────────────────────────────────────────────
read -r RAM1 RAM2 RAM3 <<< $(LC_ALL=C free -h | awk '/Mem:/ {print $2, $3, $4}')
read -r _ram_total_kb _ram_used_kb <<< $(LC_ALL=C free | awk '/Mem:/ {print $2, $3}')
if [[ -n "$_ram_total_kb" && "$_ram_total_kb" -gt 0 ]] 2>/dev/null; then
    RAM_PERCENT=$((100 * _ram_used_kb / _ram_total_kb))
else
    RAM_PERCENT=0
fi

# ── Environment ─────────────────────────────────────────────────────────────
# XAUTHORITY ist PRO LOGIN benannt: Plasma-Wayland legt /run/user/1000/xauth_<RAND> an,
# X11-Sessions nutzen ~/.Xauthority. Ein hartes Überschreiben zerstörte den von
# systemd/ghostty gesetzten (gültigen) Wert → xclip/xrandr scheitern mit
# "Can't open display: :0" (2026-10-21). Also nur setzen, wenn keiner gesetzt ist
# oder der gesetzte nicht existiert.
if [[ -z "${XAUTHORITY:-}" || ! -f "${XAUTHORITY:-}" ]]; then
    _xauth_candidate=$(ls -t "/run/user/$(id -u)"/xauth_* 2>/dev/null | head -1)
    if [[ -n "$_xauth_candidate" && -f "$_xauth_candidate" ]]; then
        export XAUTHORITY="$_xauth_candidate"
    elif [[ -f "$HOME/.Xauthority" ]]; then
        export XAUTHORITY="$HOME/.Xauthority"
    fi
    unset _xauth_candidate
fi

# ── Nginx paths (Linux) ────────────────────────────────────────────────────
_nginx_bin=$(command -v nginx 2>/dev/null || true)
[[ -z "$_nginx_bin" && -x /usr/sbin/nginx ]] && _nginx_bin="/usr/sbin/nginx"

_nginx_conf=""
for _nc in /etc/nginx/nginx.conf /usr/local/etc/nginx/nginx.conf; do
    [[ -f "$_nc" ]] && { _nginx_conf="$_nc"; break; }
done

_nginx_sites_dirs=("/etc/nginx/sites-enabled" "/etc/nginx/conf.d")
