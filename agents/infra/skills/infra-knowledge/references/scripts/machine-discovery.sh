#!/bin/bash
# Machine Discovery Script
# Usage: ./machine-discovery.sh <hostname>
# Requires SSH access to the target machine

set -e

HOST="${1:?Usage: $0 <hostname>}"

echo "=== Machine Discovery: $HOST ==="
echo

# Basic info
echo "## System"
ssh "$HOST" 'hostname; uname -a' 2>/dev/null
echo

# Hardware
echo "## Hardware"
ssh "$HOST" 'lscpu | grep -E "(Model name|CPU\(s\)|Thread|Core|Socket|Architecture)"' 2>/dev/null
ssh "$HOST" 'free -h' 2>/dev/null
ssh "$HOST" 'df -h | grep -E "(Filesystem|/dev/)"' 2>/dev/null
echo

# Running services
echo "## Running Services"
ssh "$HOST" 'systemctl list-units --type=service --state=running --no-pager 2>/dev/null | grep -v "LOAD\|^$" | head -40' 2>/dev/null
echo

# Listening ports
echo "## Listening Ports"
ssh "$HOST" 'ss -tlnp 2>/dev/null | grep LISTEN' 2>/dev/null
echo

# Nginx sites
echo "## Nginx Sites"
ssh "$HOST" 'ls -la /etc/nginx/sites-enabled/ 2>/dev/null' 2>/dev/null
echo

# Docker containers (if any)
echo "## Docker Containers"
ssh "$HOST" 'docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Ports}}" 2>/dev/null || echo "Docker not found or not running"' 2>/dev/null
echo

# Ollama (if running)
echo "## Ollama"
ssh "$HOST" 'systemctl is-active ollama 2>/dev/null && ollama list 2>/dev/null | head -10 || echo "Ollama not running"' 2>/dev/null
echo

# Code directories
echo "## Code Directories"
ssh "$HOST" 'ls -la ~/code/ 2>/dev/null | head -30' 2>/dev/null
echo

# Web roots
echo "## Web Roots"
ssh "$HOST" 'ls -la /var/www/ 2>/dev/null' 2>/dev/null
echo

# User services
echo "## User Services"
ssh "$HOST" 'systemctl --user list-units --type=service --state=running 2>/dev/null || echo "No user services"' 2>/dev/null
echo

# External IPs/domains
echo "## External Access"
ssh "$HOST" 'hostname -I 2>/dev/null' 2>/dev/null
echo

echo "=== Discovery Complete ==="
