#!/usr/bin/env bash
# upgrade-syncthing.sh — upgrade one syncthing node (decoupled install) to a target version.
# Keeps the old binary as /usr/local/bin/syncthing.<oldver> for instant rollback.
#
# Usage:
#   ./upgrade-syncthing.sh <node> <user> [version]
#
#   node    ssh Host alias from ~/.ssh/config (or user@host)
#   user    the syncthing@<user> systemd instance name on that node
#   version target version, default: latest github release
#
# Examples:
#   ./upgrade-syncthing.sh amd1-hub ubuntu 2.1.7
#   ./upgrade-syncthing.sh amd2 ubuntu
#   ./upgrade-syncthing.sh mac brew        # special: brew upgrade path
#
# Exit codes: 0 ok, 1 pre-checks failed, 2 upgrade failed, 3 verify failed
set -uo pipefail

NODE=${1:?usage: upgrade-syncthing.sh <node> <user> [version]}
USER_=${2:?usage: upgrade-syncthing.sh <node> <user> [version]}
VERSION=${3:-}
SSH_OPTS=(-o ConnectTimeout=8 -o BatchMode=yes)

# local node (ssh to self) — run directly instead of via ssh
is_local() { [[ $NODE == "$(hostname)" || $NODE == localhost || $NODE == "$(hostname -s)" ]]; }

log()  { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
fail() { printf '%s FAILED: %s\n' "$(date +%H:%M:%S)" "$*" >&2; exit "${2:-1}"; }

# --- resolve target version -------------------------------------------------
if [[ -z $VERSION ]]; then
  log "resolving latest syncthing version from github..."
  VERSION=$(curl -fsS https://api.github.com/repos/syncthing/syncthing/releases/latest \
            | python3 -c 'import sys,json;print(json.load(sys.stdin)["tag_name"].lstrip("v"))') \
    || fail "could not resolve latest version"
fi
log "target version: v$VERSION  node: $NODE (syncthing@$USER_)"

# --- brew special path --------------------------------------------------------
if [[ $USER_ == brew ]]; then
  ssh "${SSH_OPTS[@]}" "$NODE" '/opt/homebrew/bin/brew upgrade syncthing && \
                                /opt/homebrew/bin/syncthing --version | head -1' \
    || fail "brew upgrade failed on $NODE" 2
  log "done (brew). verify: ssh $NODE /opt/homebrew/bin/syncthing --version"
  exit 0
fi

# --- remote script: pre-checks, upgrade, restart, verify ----------------------
REMOTE=$(cat <<EOF
set -Eeuo pipefail
UNIT=syncthing@$USER_
V=$VERSION
ARCH=\$(uname -m); case \$ARCH in aarch64|arm64) ARCH=arm64;; x86_64|amd64) ARCH=amd64;; *) echo "PRECHECK: unknown arch \$ARCH"; exit 1;; esac

cur=\$(/usr/local/bin/syncthing --version | head -1 | awk '{print \$2}')
echo "current: \$cur"
if [[ "\$cur" == "v\$V" ]]; then echo "ALREADY-AT-TARGET"; exit 0; fi

# pre-checks: unit exists+active, disk space
systemctl is-active --quiet "\$UNIT" || { echo "PRECHECK: unit \$UNIT not active"; exit 1; }
avail=\$(df --output=avail -BG /usr/local | tail -1 | tr -dc '0-9')
(( avail >= 1 )) || { echo "PRECHECK: <1G free on /usr/local"; exit 1; }

cd /tmp
sudo systemctl stop "\$UNIT"
sudo mv /usr/local/bin/syncthing "/usr/local/bin/syncthing.\${cur#v}"
curl -fsSLO "https://github.com/syncthing/syncthing/releases/download/v\$V/syncthing-linux-\$ARCH-v\$V.tar.gz"
tar xzf "syncthing-linux-\$ARCH-v\$V.tar.gz"
sudo install -m0755 "syncthing-linux-\$ARCH-v\$V/syncthing" /usr/local/bin/syncthing
rm -rf "syncthing-linux-\$ARCH-v\$V"*

sudo systemctl start "\$UNIT"
sleep 8
echo "version: \$(syncthing --version | head -1 | awk '{print \$2}')"
echo "service: \$(systemctl is-active \$UNIT)"
EOF
)

if is_local; then
  out=$(sudo bash -c "$REMOTE" 2>&1) || { echo "$out"; fail "upgrade failed locally" 2; }
else
  out=$(ssh "${SSH_OPTS[@]}" "$NODE" "$REMOTE" 2>&1) || { echo "$out"; fail "upgrade failed on $NODE" 2; }
fi
echo "$out"
[[ $out == *ALREADY-AT-TARGET* ]] && { log "node already at v$VERSION, nothing to do"; exit 0; }

# --- verify: connection to hub + folder state (waits up to 60s) ----------------
log "verifying connection + folder state (up to 60s)..."
VERIFY=$(cat <<EOF
API=\$(grep -oP '(?<=<apikey>)[^<]+' ~/.local/state/syncthing/config.xml)
# some GUIs sit behind TLS (nginx) — probe plain http, fall back to https
GUI=http://127.0.0.1:8384
curl -s -o /dev/null --max-time 3 "\$GUI/rest/system/status" -H "X-API-Key:\$API" || GUI=https://127.0.0.1:8384
for i in \$(seq 1 12); do
  conn=\$(curl -sk -H "X-API-Key:\$API" "\$GUI/rest/system/connections | python3 -c 'import sys,json;d=json.load(sys.stdin);print(any(v["connected"] for v in d["connections"].values()))' 2>/dev/null)
  st=\$(curl -sk -H "X-API-Key:\$API" "\$GUI/rest/db/status?folder=skaleshare" | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["state"],d["needFiles"])' 2>/dev/null)
  [[ \$conn == True && \$st != syncing* ]] && { echo "connected=True folder=\$st"; exit 0; }
  sleep 5
done
echo "VERIFY-FAILED connected=\$conn folder=\$st"; exit 3
EOF
)
if is_local; then
  vout=$(bash -c "$VERIFY" 2>&1) || { echo "$vout"; fail "verify failed locally — CHECK MANUALLY" 3; }
else
  vout=$(ssh "${SSH_OPTS[@]}" "$NODE" "$VERIFY" 2>&1) || { echo "$vout"; fail "verify failed on $NODE — CHECK MANUALLY" 3; }
fi
log "$NODE: $vout"
log "OK: $NODE upgraded to v$VERSION (rollback binary kept on node)"
