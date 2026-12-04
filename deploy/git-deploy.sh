#!/usr/bin/env bash
# Auto-deploy of melody.aashita.ai on a push to main. Runs ON aashita-general as root, started by the
# webhook agent (project "melody" -> /var/www/Projects/webhook-agent/remote/melody-deploy.sh -> this file, installed
# at /var/www/Projects/melody/git-deploy.sh by server-setup.sh).
#   bash /var/www/Projects/melody/git-deploy.sh           deploy origin/main unless it is already live
#   FORCE=1 bash /var/www/Projects/melody/git-deploy.sh   build and switch even if it is
# The repo is public, so it is fetched over HTTPS without a key. release.sh (from the commit being
# deployed) builds it and goes back to the previous release when the new one isn't healthy.
set -euo pipefail

BASE=/var/www/Projects/melody
REPO=$BASE/repo.git
URL=https://github.com/AashitaProd/Melody.git
export PATH=/usr/local/bin:/usr/bin:/bin

exec 9>/var/lock/melody-deploy.lock
flock -w 900 9 || { echo "another deploy is still running"; exit 3; }

[ -d "$REPO" ] || git clone -q --bare "$URL" "$REPO"
git -C "$REPO" fetch -q --prune "$URL" +refs/heads/main:refs/heads/main
SHA=$(git -C "$REPO" rev-parse --short=10 main)
LIVE=$(basename "$(readlink "$BASE/current" 2>/dev/null || echo none)")
if [ "$SHA" = "$LIVE" ] && [ -z "${FORCE:-}" ]; then echo "already live: $SHA"; exit 0; fi

echo "== $LIVE -> $SHA: $(git -C "$REPO" log -1 --format=%s main)"
REL=$BASE/releases/$SHA
mkdir -p "$REL"
git -C "$REPO" archive main | tar -x -C "$REL"
exec bash "$REL/deploy/release.sh" "$SHA"
