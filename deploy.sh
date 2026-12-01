#!/usr/bin/env bash
set -euo pipefail

# Optional local overrides (not checked in): DEPLOY_HOST / DEPLOY_DIR.
# Create .env.local with e.g.:
#   DEPLOY_HOST=my-server
#   DEPLOY_DIR=/home/user/code/webuis/aiui
if [ -f .env.local ]; then
  set -a; . ./.env.local; set +a
fi

HOST="${DEPLOY_HOST:-lubu}"
REMOTE_DIR="${DEPLOY_DIR:-/home/woodmastr/code/webuis/aiui}"

echo "🔨 Building..."
VITE_BASE=/aiui/ pnpm build
# Embed-Widget-Bundle explizit (liegt sonst nur zufällig in dist/, wenn lokal
# zuletzt gebaut wurde — der Deploy soll deterministisch sein).
pnpm build:embed

echo "📦 Syncing to $HOST:$REMOTE_DIR ..."
rsync -avz --delete \
  --exclude='node_modules/' \
  --exclude='session/' \
  --exclude='workspace/' \
  --exclude='uploads/' \
  --exclude='pi/' \
  --exclude='.pi/' \
  --exclude='.git/' \
  --exclude='test-results/' \
  --exclude='.venv/' \
  --exclude='__pycache__/' \
  ./ "$HOST:$REMOTE_DIR/"

echo "🔄 Installing deps + migrating to per-user agentDir + enabling baseline extensions + restarting service..."
ssh "$HOST" "export CI=true PATH=/home/woodmastr/.nvm/versions/node/v24.13.0/bin:/home/woodmastr/.local/share/pnpm/bin:\$PATH; cd $REMOTE_DIR && pnpm install --frozen-lockfile && node scripts/migrate-per-user-agentdir.js && node scripts/migrate-default-model.js && node scripts/enable-baseline-extensions.js && for d in agents/*/skills/*/; do if [ -f \$d/pyproject.toml ] && [ -d \$d/scripts ]; then (cd \$d && UV_NO_SYNC=0 ~/.local/bin/uv sync --quiet 2>&1 | tail -1); fi; done; systemctl --user restart aiui"

echo "✅ Deployed to $HOST (port 8082)"
