#!/usr/bin/env bash
# skale_mac.sh — macOS data collector (sourced by skalerc)
# Sets: _me _host _myip _ipext _os _kernel _arch
#       cpu_count cpu_model cpu_ghz
#       DISK1-4 RAM1-3 RAM_PERCENT
#       _nginx_bin _nginx_conf _nginx_sites_dirs

# ── Basic info ──────────────────────────────────────────────────────────────
_me=$(whoami)
_host=$(hostname -s 2>/dev/null || hostname)

# ── Internal IP ─────────────────────────────────────────────────────────────
_myip=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo "N/A")

# ── External IP (cached, async refresh) ─────────────────────────────────────
_ipext_cache="$HOME/.cache/skale_external_ip"
if [[ -f "$_ipext_cache" ]]; then
    _ipext_age=$(( $(date +%s) - $(stat -f %m "$_ipext_cache" 2>/dev/null || echo 0) ))
    if [[ $_ipext_age -gt 300 ]]; then
        (mkdir -p "$(dirname "$_ipext_cache")" && curl -s --max-time 2 ifconfig.co > "$_ipext_cache" 2>/dev/null &)
    fi
    _ipext=$(tr -d '[:space:]' < "$_ipext_cache" 2>/dev/null)
else
    (mkdir -p "$(dirname "$_ipext_cache")" && curl -s --max-time 2 ifconfig.co > "$_ipext_cache" 2>/dev/null &)
    _ipext="fetching..."
fi
[[ -z "$_ipext" ]] && _ipext="N/A"

# ── System info ─────────────────────────────────────────────────────────────
_os="$(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null)"
_kernel=$(uname -r)
_arch=$(uname -m)

# ── CPU ─────────────────────────────────────────────────────────────────────
cpu_count=$(sysctl -n hw.ncpu 2>/dev/null || echo "?")
cpu_model=$(sysctl -n machdep.cpu.brand_string 2>/dev/null | sed 's/Processor//;s/  / /g' || echo "Unknown")
cpu_ghz=""

if [[ "$_arch" == "arm64" ]]; then
    # Apple Silicon — no frequency reported
    cpu_ghz=""
else
    _cpu_freq_hz=$(sysctl -n hw.cpufrequency 2>/dev/null || echo 0)
    if [[ $_cpu_freq_hz -gt 0 ]]; then
        cpu_ghz=$(echo "scale=1; $_cpu_freq_hz / 1000000000" | bc 2>/dev/null || echo "")
    fi
fi

# ── Disk ────────────────────────────────────────────────────────────────────
read -r DISK1 DISK2 DISK3 DISK4 <<< $(LC_ALL=C df -h / | awk 'NR==2 {print $2, $3, $4, $5}')

# ── RAM (vm_stat) ───────────────────────────────────────────────────────────
_mem_total_bytes=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
_mem_total_gb=$(echo "scale=0; $_mem_total_bytes / 1073741824" | bc 2>/dev/null || echo "?")

_page_size=$(sysctl -n hw.pagesize 2>/dev/null || echo 4096)

_vm_stat=$(vm_stat 2>/dev/null)
_pages_free=$(echo "$_vm_stat" | grep "Pages free" | awk '{print $3}' | tr -d '.')
_pages_active=$(echo "$_vm_stat" | grep "Pages active" | awk '{print $3}' | tr -d '.')
_pages_inactive=$(echo "$_vm_stat" | grep "Pages inactive" | awk '{print $3}' | tr -d '.')
_pages_speculative=$(echo "$_vm_stat" | grep "Pages speculative" | awk '{print $3}' | tr -d '.' 2>/dev/null || echo 0)
_pages_wired=$(echo "$_vm_stat" | grep "Pages wired down" | awk '{print $4}' | tr -d '.')

: "${_pages_free:=0}" "${_pages_active:=0}" "${_pages_inactive:=0}" "${_pages_speculative:=0}" "${_pages_wired:=0}"

_mem_used_bytes=$(( (_pages_active + _pages_wired) * _page_size ))
_mem_available_bytes=$(( (_pages_free + _pages_inactive + _pages_speculative) * _page_size ))

_fmt_bytes() {
    local b=$1
    if [[ $b -ge 1073741824 ]]; then echo "$(echo "scale=1; $b / 1073741824" | bc)G"
    elif [[ $b -ge 1048576 ]]; then echo "$(echo "scale=0; $b / 1048576" | bc)M"
    else echo "${b}B"; fi
}

RAM1="${_mem_total_gb}G"
RAM2=$(_fmt_bytes $_mem_used_bytes)
RAM3=$(_fmt_bytes $_mem_available_bytes)

if [[ $_mem_total_bytes -gt 0 ]]; then
    RAM_PERCENT=$((100 * _mem_used_bytes / _mem_total_bytes))
else
    RAM_PERCENT=0
fi

# ── Nginx paths (macOS) ────────────────────────────────────────────────────
_nginx_bin=$(command -v nginx 2>/dev/null || true)

_nginx_conf=""
for _nc in /opt/homebrew/etc/nginx/nginx.conf /usr/local/etc/nginx/nginx.conf /opt/local/etc/nginx/nginx.conf; do
    [[ -f "$_nc" ]] && { _nginx_conf="$_nc"; break; }
done

_nginx_sites_dirs=()
if [[ -n "$_nginx_conf" ]]; then
    _nd=$(dirname "$_nginx_conf")
    [[ -d "$_nd/sites-enabled" ]] && _nginx_sites_dirs+=("$_nd/sites-enabled")
fi
