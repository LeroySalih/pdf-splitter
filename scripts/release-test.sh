#!/usr/bin/env bash
# The tests a change must pass before it goes live (the "Tests" check, .github/workflows/tests.yml,
# runs it on every pull request and on main; run it yourself before saying something is ready). In order:
#   1. the unit tests (pytest) and the compose file check
#   2. builds the Docker image and starts it beside anything else (own project, name, tag and
#      port: scripts/release-test/compose.yml)
#   3. smoke test with curl: the page, a wrong pin refused, an unknown job not found
#   4. tears the stack down (also on failure)
# Exits non-zero on any failure. Needs Python 3.11+ and Docker with Compose 2.24+.
#
#   RELEASE_TEST_PORT   host port (default 18087, on 127.0.0.1 only)
#   KEEP_STACK=1        leave the stack running at the end, to look at a failure
set -euo pipefail
cd "$(dirname "$0")/.."

PORT="${RELEASE_TEST_PORT:-18087}"
export RELEASE_TEST_PORT="$PORT"
BASE="http://127.0.0.1:$PORT"
# The base compose file needs a pin set; the release test uses its own throwaway one.
export PDF_SPLITTER_PIN=release-test
compose() { docker compose -f docker-compose.yml -f scripts/release-test/compose.yml "$@"; }
step() { printf '\n== %s\n' "$*"; }
fail() { echo "::error::release-test: $*" >&2; exit 1; }

TMP="$(mktemp -d)"
STACK=0
teardown() {
  local code=$?
  rm -rf "$TMP"
  if [ "$STACK" = 1 ]; then
    if [ "$code" -ne 0 ]; then
      echo "--- container logs (last 60 lines)"
      compose logs --no-color --tail 60 2>/dev/null || true
    fi
    if [ "${KEEP_STACK:-}" = "1" ]; then
      echo "KEEP_STACK=1: the stack is still up at $BASE (stop it: docker compose -p pdf-splitter-release-test down)"
    else
      compose down --remove-orphans >/dev/null 2>&1 || true
    fi
  fi
  if [ "$code" -eq 0 ]; then echo "release-test: PASSED"; else echo "release-test: FAILED (exit $code)" >&2; fi
}
trap teardown EXIT

step "Unit tests (pytest)"
if [ ! -x .venv/bin/python ]; then python3 -m venv .venv; fi
.venv/bin/pip install -q -r requirements.txt pytest httpx
.venv/bin/python -m pytest -q

step "Compose file check"
PDF_SPLITTER_PIN=x docker compose config -q

step "Build the Docker image"
docker network inspect dino-app >/dev/null 2>&1 || docker network create dino-app >/dev/null
STACK=1
compose down --remove-orphans >/dev/null 2>&1 || true   # a stack left over from an earlier run
compose build

step "Start the stack"
compose up -d --wait --wait-timeout 120

step "Smoke test on $BASE"
code() { curl -sS -o "$TMP/body" -w '%{http_code}' --max-time 10 "$@" || echo "no-answer"; }
got=$(code "$BASE/"); [ "$got" = 200 ] || fail "/: HTTP $got, wanted 200"
grep -qi "<html" "$TMP/body" || fail "/: not the app's page"
echo "OK  / (200)"
printf '%%PDF-1.4\n' > "$TMP/x.pdf"
got=$(code -F username=t -F pin=wrong -F "file=@$TMP/x.pdf;type=application/pdf" "$BASE/api/upload")
[ "$got" = 403 ] || fail "upload with a wrong pin: HTTP $got, wanted 403"
echo "OK  wrong pin refused (403)"
got=$(code "$BASE/api/jobs/not-a-job")
[ "$got" = 404 ] || fail "unknown job: HTTP $got, wanted 404"
echo "OK  unknown job (404)"
