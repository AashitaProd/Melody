#!/usr/bin/env bash
# Deploy the committed HEAD to melody.aashita.ai (aashita-general). Run from the repo root:
#   bash deploy/deploy.sh
# Uncommitted changes are not deployed. The old release stays live if the new one fails.
set -euo pipefail

HOST=${MELODY_HOST:-aashita-general-root}
SHA=$(git rev-parse --short=10 HEAD)
git diff --quiet HEAD -- || echo "note: uncommitted changes are not deployed"

echo "== upload $SHA to $HOST"
git archive --format=tar HEAD | ssh "$HOST" "mkdir -p /var/www/Projects/melody/releases/$SHA && tar -x -C /var/www/Projects/melody/releases/$SHA"
ssh "$HOST" "bash -s -- $SHA" < deploy/release.sh
echo "== check https://melody.aashita.ai"
curl -fsS -o /dev/null -w "website %{http_code}\n" https://melody.aashita.ai/ || true
