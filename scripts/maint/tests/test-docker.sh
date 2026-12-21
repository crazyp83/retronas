#!/bin/bash
# Validate RetroNAS Docker packaging files. Does not require a running daemon
# unless DOCKER_BUILD=1 is set.

set -u

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
FAIL=0

fail() {
  echo "FAIL: $*"
  FAIL=1
}

pass() {
  echo "PASS: $*"
}

need_file() {
  if [ -f "${ROOT}/$1" ]; then
    pass "found $1"
  else
    fail "missing $1"
  fi
}

need_file Dockerfile
need_file docker-compose.yml
need_file docker-compose.host.yml
need_file .dockerignore
need_file DOCKER.md
need_file docker/entrypoint.sh
need_file docker/bootstrap.sh
need_file docker/restore.sh
need_file docker/snapshot.sh
need_file docker/healthcheck.sh
need_file docker/retronas-docker-restore.service
need_file docker/retronas-docker-snapshot.service

for script in docker/entrypoint.sh docker/bootstrap.sh docker/restore.sh docker/snapshot.sh docker/healthcheck.sh
do
  if [ -x "${ROOT}/${script}" ] || [ -f "${ROOT}/${script}" ]; then
    if bash -n "${ROOT}/${script}"; then
      pass "syntax ${script}"
    else
      fail "syntax ${script}"
    fi
  fi
done

if grep -q 'FROM debian:trixie' "${ROOT}/Dockerfile"; then
  pass "Dockerfile uses Debian 13 (trixie)"
else
  fail "Dockerfile should use debian:trixie"
fi

if grep -q '/lib/systemd/systemd' "${ROOT}/Dockerfile"; then
  pass "Dockerfile starts systemd"
else
  fail "Dockerfile should start systemd"
fi

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  if docker compose -f "${ROOT}/docker-compose.yml" config >/dev/null; then
    pass "docker compose config"
  else
    fail "docker compose config"
  fi
  if docker compose -f "${ROOT}/docker-compose.yml" -f "${ROOT}/docker-compose.host.yml" config >/dev/null; then
    pass "docker compose host overlay config"
  else
    fail "docker compose host overlay config"
  fi
else
  echo "SKIP: docker compose not available"
fi

if [ "${DOCKER_BUILD:-0}" = "1" ]; then
  if docker build -t retronas:test "${ROOT}"; then
    pass "docker build"
  else
    fail "docker build"
  fi
fi

if [ "${FAIL}" -ne 0 ]; then
  echo "DOCKER TEST RESULT: FAIL"
  exit 1
fi

echo "DOCKER TEST RESULT: PASS"
exit 0
