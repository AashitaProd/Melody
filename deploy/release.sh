#!/usr/bin/env bash
# Runs on the server as root (deploy/deploy.sh sends it). Builds the release that deploy.sh
# unpacked, switches to it, and goes back to the previous release if the new one isn't healthy.
set -euo pipefail

SHA=$1
BASE=/var/www/Projects/melody
REL=$BASE/releases/$SHA
ENV_FILE=/etc/sites/melody.env

cd "$REL"
echo "== npm ci"
npm ci --no-audit --no-fund --loglevel=error

echo "== build website"
# Only the public API address goes into the browser bundle, never the env file's secrets.
API_URL=$(grep -E '^NEXT_PUBLIC_API_URL=' "$ENV_FILE" | cut -d= -f2- || true)
NEXT_PUBLIC_API_URL="$API_URL" NEXT_TELEMETRY_DISABLED=1 npm run build -w web
chown -R s-melody:s-melody "$REL/apps/web/.next"

PREV=$(readlink "$BASE/current" 2>/dev/null || true)
switch_to() { ln -sfn "$1" "$BASE/current.new" && mv -T "$BASE/current.new" "$BASE/current"; systemctl restart melody-api melody-web; }

healthy() {
  for _ in $(seq 1 30); do
    if curl -fs -o /dev/null http://127.0.0.1:8040/health && curl -fs -o /dev/null http://127.0.0.1:3040/; then return 0; fi
    sleep 2
  done
  return 1
}

echo "== switch to $SHA"
switch_to "$REL"
if healthy; then
  echo "== live: $SHA"
  # keep the 3 newest releases
  ls -1dt "$BASE"/releases/*/ | tail -n +4 | xargs -r rm -rf --
else
  echo "!! $SHA is not healthy"
  journalctl -u melody-api -u melody-web -n 40 --no-pager || true
  if [ -n "$PREV" ] && [ "$PREV" != "$REL" ]; then
    echo "== back to $(basename "$PREV")"
    switch_to "$PREV"
  fi
  exit 1
fi
