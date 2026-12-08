#!/usr/bin/env bash
# The preview copy on the coding server: run by its dashboard agent (app pdf-splitter-preview)
# after it has checked out the pushed claude/* branch in this folder. Rebuilds and restarts the
# preview's own compose project (deploy/preview.compose.yml), so it never touches anything else,
# then checks it answers. Exits non-zero if the preview does not come up.
set -euo pipefail
cd "$(dirname "$0")/.."
compose() { docker compose -f docker-compose.yml -f deploy/preview.compose.yml "$@"; }

docker network inspect dino-app >/dev/null 2>&1 || docker network create dino-app >/dev/null
compose up -d --build --remove-orphans --wait --wait-timeout 120

# Smoke test from inside the container (the preview has no host port).
check() {
  if compose exec -T pdf-splitter python -c "import sys, urllib.request as u; sys.exit(0 if u.urlopen('http://127.0.0.1:8000$1').status == 200 else 1)"; then
    echo "OK  $1"
  else
    echo "FAILED  $1"; exit 1
  fi
}
check /
check /index.html
# Old preview images pile up with every push: drop the ones no container uses (never volumes).
docker image prune -f >/dev/null 2>&1 || true
echo "OK: preview is up at commit $(git rev-parse --short HEAD)"
