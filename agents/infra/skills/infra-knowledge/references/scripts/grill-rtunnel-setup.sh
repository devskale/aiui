#!/usr/bin/env bash
# grill-rtunnel-setup.sh — run ONCE on grillubu (as hans) to make the
# reverse SSH tunnel to amd persistent (survives reboots, auto-reconnects).
#
# Prereqs already done: amd has restricted `rtunnel` user whose authorized_keys
# locks grillubu's ~/.ssh/rtunnel_amd key to permitlisten 127.0.0.1:22001.
#
# Usage:  bash grill-rtunnel-setup.sh
# (prompts for hans's sudo password once)
set -euo pipefail

RELAY=rtunnel@amd.skale.dev
PORT=22001
KEY="$HOME/.ssh/rtunnel_amd"

echo "==> killing any manual/temp tunnel holding :$PORT"
pkill -f "rtunnel@amd" 2>/dev/null || true
sleep 1

echo "==> installing autossh"
sudo apt-get update -qq && sudo apt-get install -y autossh

echo "==> deploying systemd unit"
sudo install -d -m 755 /etc/systemd/system
sudo install -m 644 "$(dirname "$0")/../systemd/grill-rtunnel.service" \
                    /etc/systemd/system/grill-rtunnel.service

echo "==> enabling + starting grill-rtunnel"
sudo systemctl daemon-reload
sudo systemctl enable --now grill-rtunnel
sleep 3

echo "==> status:"
systemctl --no-pager --full status grill-rtunnel || true
echo
echo "Done. From anywhere:  ssh ubugrill   (ProxyJump amd -> localhost:$PORT -> grillubu)"
echo "Verify relay sees it: ssh amd 'ss -tlnp | grep $PORT'"
