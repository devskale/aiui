#!/bin/bash
# ray-preflight.sh <tag> — Release-Assets prüfen, BEVOR irgendein Rayfish-Peer angefasst wird.
#
# Lehre 2026-10-05 (UPGRADE-PLAN-0.5.8.md §8): RAY_VERSION braucht den TAG MIT 'v'
# — '0.5.8' statt 'v0.5.8' baut eine GitHub-404-URL und der Rollout stirbt mitten am
# sudo-Prompt. Dieser Check kostet 3 HEAD-Requests und fängt das bei Sekunde 0.
#
# Usage:   ray-preflight.sh v0.5.8        (MIT v!)
# Exit:    0 = alle Cluster-Assets erreichbar · 1 = mind. eins fehlt · 2 = kein Tag
set -u
TAG="${1:-}"
if [ -z "$TAG" ]; then
    echo "usage: ray-preflight.sh <tag>    z.B. v0.5.8 — MIT v! (GitHub-Release-Tag)"
    exit 2
fi
BASE="https://github.com/rayfish/rayfish/releases/download/$TAG"

FAIL=0
for ASSET in ray-macos-aarch64 ray-linux-x86_64 ray-linux-aarch64; do
    CODE=$(curl -sIL -o /dev/null -w '%{http_code}' --max-time 20 "$BASE/$ASSET")
    if [ "$CODE" = "200" ]; then
        echo "✓ $ASSET  ($TAG)"
    else
        echo "✗ $ASSET  → HTTP $CODE  ($BASE/$ASSET)"
        FAIL=1
    fi
done

if [ "$FAIL" -eq 0 ]; then
    echo "– alle Cluster-Plattformen (mac/arm64, linux/amd64, linux/arm64) vorhanden."
    echo "– Install (pro Peer, gepinnt):  RAY_VERSION=$TAG curl -fsSL https://rayfish.xyz/install.sh | RAY_VERSION=$TAG sh -s --"
else
    echo "✗ Tag falsch (v vergessen?) oder Assets fehlen — NICHT upgraden."
fi
exit $FAIL
