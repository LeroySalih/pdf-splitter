#!/usr/bin/env bash
# Deploy the latest code on the live server (dino.ksa, folder following main). Run by the
# dashboard agent (app pdf-splitter) once Leroy has approved the deploy on the dashboard:
#   1. git pull (fast-forward only), on the branch the dashboard deploys (DEPLOY_BRANCH, main; the
#      folder switches to it first if it is still on the old prod branch)
#   2. rebuild and restart the container, then wait until it answers; if it doesn't, go back to
#      the previous image and still exit non-zero, so the dashboard reports the deploy as failed
#   3. remove dangling images (never volumes; pdf-splitter keeps no data anyway)
#
# Usage: bash scripts/deploy.sh   (from anywhere; it works in the repo it lives in)
set -euo pipefail

main() {
  cd "$(dirname "$0")/.."
  local before after had_image=0

  if command -v flock >/dev/null 2>&1; then
    exec 9>"$PWD/.deploy.lock"
    flock -n 9 || die "Another deploy is running."
  fi

  step "Pulling the latest code"
  before="$(git rev-parse --short HEAD)"
  follow_branch "${DEPLOY_BRANCH:-}"
  git pull --ff-only
  after="$(git rev-parse --short HEAD)"
  if [ "$before" = "$after" ]; then
    echo "Already up to date at $after; rebuilding anyway."
  else
    echo "Updated $before -> $after:"
    # git's own -20, not a pipe into head: with pipefail, head closing the pipe early kills git
    # (SIGPIPE, exit 141) and fails the deploy whenever more than 20 commits come in.
    git log --oneline -20 "$before..$after"
  fi

  step "Building and restarting the container"
  docker network inspect dino-app >/dev/null 2>&1 || docker network create dino-app >/dev/null
  # Keep the running version's image, so a failed deploy can go back to it.
  if docker image inspect pdf-splitter:latest >/dev/null 2>&1; then
    docker tag pdf-splitter:latest pdf-splitter:previous
    had_image=1
  fi
  if ! docker compose up -d --build --remove-orphans --wait --wait-timeout 120 || ! healthy; then
    rollback "$before"
  fi

  step "Removing dangling images (volumes are never touched)"
  docker image prune -f >/dev/null || true

  step "Deployed $after"
}

# Live follows the branch the dashboard deploys. Only main (now) or prod (the old flow) can be live.
follow_branch() {
  local want="$1" have
  [ -n "$want" ] || return 0
  case "$want" in main|prod) ;; *) die "Live can't follow the branch '$want' (only main)." ;; esac
  have="$(git rev-parse --abbrev-ref HEAD)"
  [ "$have" = "$want" ] && return 0
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "This folder has changed files; sort them out first (nothing was changed)."
  echo "This folder was on '$have'; switching it to follow '$want'."
  git fetch -q origin "+refs/heads/$want:refs/remotes/origin/$want"
  git checkout -q -B "$want" --track "origin/$want"
}

step() { printf '\n==> %s\n' "$*"; }
die() { printf '\nDEPLOY FAILED: %s\n' "$*" >&2; exit 1; }

# The page answers from inside the container (works whatever PORT the .env publishes).
healthy() {
  local _
  for _ in $(seq 1 30); do
    if docker compose exec -T pdf-splitter python -c "import urllib.request as u; u.urlopen('http://127.0.0.1:8000/')" >/dev/null 2>&1; then
      echo "OK: the site answers"
      return 0
    fi
    sleep 2
  done
  echo "FAILED: the site did not answer after a minute."
  docker compose ps
  return 1
}

rollback() {
  local was="$1"
  step "ROLLING BACK to $was"
  docker compose logs --tail 40 || true
  [ "$had_image" = "1" ] || die "The new version failed its checks and there is no earlier version to go back to."
  docker tag pdf-splitter:previous pdf-splitter:latest
  docker compose up -d --no-build --remove-orphans || die "Rollback: the previous version did not start."
  healthy || die "Rollback: the previous version $was does not answer either."
  die "The new version failed its checks, so $was is running again."
}

# bash has read the whole file before `git pull` can change it.
main "$@"
