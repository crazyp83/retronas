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

# Check the owner execute bit from the file mode. [ -x ] asks the kernel, which
# says no on a noexec mount (for example /tmp inside the Docker container) even
# when the file is mode 0755.
has_exec_bit() {
  if [ -L "$1" ] || [ ! -f "$1" ]; then
    return 1
  fi
  find "$1" -maxdepth 0 -perm -u+x 2>/dev/null | grep -q .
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

# /opt/retronas/doc (Install Documentation) must survive container recreate
if grep -q 'retronas-doc.tgz' "${ROOT}/docker/snapshot.sh" && grep -q 'retronas-doc.tgz' "${ROOT}/docker/restore.sh"; then
  pass "doc directory is snapshotted and restored"
else
  fail "snapshot.sh and restore.sh should persist /opt/retronas/doc (retronas-doc.tgz)"
fi

# functional round trip of the doc persistence snippets, no root or docker needed
DOC_TMP="$(mktemp -d)"
mkdir -p "${DOC_TMP}/rn/doc/sub" "${DOC_TMP}/state"
echo "hello" > "${DOC_TMP}/rn/doc/sub/page.md"
snap_doc="$(sed -n '/^DOC_TGZ=/,/^fi$/p' "${ROOT}/docker/snapshot.sh")"
rest_doc="$(sed -n '/^# Restore documentation/,/^fi$/p' "${ROOT}/docker/restore.sh")"
if [ -n "${snap_doc}" ] && [ -n "${rest_doc}" ]; then
  if ( RNDIR="${DOC_TMP}/rn"; STATE_DIR="${DOC_TMP}/state"; log() { :; }; eval "${snap_doc}" ) \
    && rm -rf "${DOC_TMP}/rn/doc" \
    && ( RNDIR="${DOC_TMP}/rn"; STATE_DIR="${DOC_TMP}/state"; log() { :; }; eval "${rest_doc}" ) \
    && [ "$(cat "${DOC_TMP}/rn/doc/sub/page.md" 2>/dev/null)" = "hello" ]; then
    pass "doc directory round trip (snapshot, recreate, restore)"
  else
    fail "doc directory round trip"
  fi
  # removing the docs must drop the stale snapshot
  rm -rf "${DOC_TMP}/rn/doc"
  ( RNDIR="${DOC_TMP}/rn"; STATE_DIR="${DOC_TMP}/state"; eval "${snap_doc}" )
  if [ ! -e "${DOC_TMP}/state/retronas-doc.tgz" ]; then
    pass "stale doc snapshot is removed"
  else
    fail "stale doc snapshot was kept"
  fi
else
  fail "could not extract doc persistence snippets"
fi
rm -rf "${DOC_TMP}"

# installer-rendered /opt/retronas/{scripts,bin,config/installed.json} must survive container recreate
if grep -q 'retronas-rendered.tgz' "${ROOT}/docker/snapshot.sh" && grep -q 'retronas-rendered.tgz' "${ROOT}/docker/restore.sh"; then
  pass "installer-rendered scripts, bin and installed.json are snapshotted and restored"
else
  fail "snapshot.sh and restore.sh should persist scripts, bin and config/installed.json (retronas-rendered.tgz)"
fi

# docker/restore.sh uses GNU tar --no-wildcards. It only ever runs inside the Debian
# container, but this test also runs on hosts such as macOS where tar is bsdtar and
# rejects that option. Use GNU tar when it is on PATH, otherwise gtar, otherwise skip
# the restore.sh round-trip checks.
GNU_TAR_OK=1
GNU_TAR_DIR=""
if tar --version 2>/dev/null | grep -q 'GNU tar'; then
  :
elif command -v gtar >/dev/null 2>&1 && gtar --version 2>/dev/null | grep -q 'GNU tar'; then
  GNU_TAR_DIR="$(mktemp -d)"
  ln -s "$(command -v gtar)" "${GNU_TAR_DIR}/tar"
  PATH="${GNU_TAR_DIR}:${PATH}"
  export PATH
  echo "INFO: using gtar for the restore.sh round-trip checks"
else
  GNU_TAR_OK=0
fi

# functional round trip with a throw-away git repo that plays the image, no root or docker needed
R_TMP="$(mktemp -d)"
RN="${R_TMP}/rn"
ST="${R_TMP}/state"
mkdir -p "${RN}/scripts/static" "${RN}/scripts/patch" "${RN}/bin" "${RN}/config" "${ST}"
echo "static v1" > "${RN}/scripts/static/check.sh"
echo "patch v1" > "${RN}/scripts/patch/fix.sh"
printf 'scripts/*.sh\n!scripts/static/*.sh\nbin\nconfig/installed.json\n' > "${RN}/.gitignore"
git -C "${RN}" init -q -b docker \
  && git -C "${RN}" add -A \
  && git -C "${RN}" -c user.name=t -c user.email=t@localhost commit -q -m image \
  || fail "could not create a throw-away git repo for the rendered files test"
snap_r="$(sed -n '/^# --- installer-rendered files begin/,/^# --- installer-rendered files end/p' "${ROOT}/docker/snapshot.sh")"
rest_r="$(sed -n '/^# --- installer-rendered files begin/,/^# --- installer-rendered files end/p' "${ROOT}/docker/restore.sh")"
if [ -n "${snap_r}" ] && [ -n "${rest_r}" ]; then
  mk_rendered() {
    echo "romimport v1" > "${RN}/scripts/romimport.sh"
    echo "dat v1" > "${RN}/scripts/romimport-dat.sh"
    ln -sfn romimport.sh "${RN}/scripts/romimport-link"
    mkdir -p "${RN}/bin/igir-release" "${RN}/bin/Hardware-Target-Game-Database/.git"
    echo "igir" > "${RN}/bin/igir-release/igir"
    chmod 0755 "${RN}/bin/igir-release/igir"
    ln -sfn igir-release/igir "${RN}/bin/igir"
    echo "smdb" > "${RN}/bin/Hardware-Target-Game-Database/db.txt"
    echo "[core]" > "${RN}/bin/Hardware-Target-Game-Database/.git/config"
    echo '{"installed":["romimport"]}' > "${RN}/config/installed.json"
  }
  run_snap() { ( set -euo pipefail; RNDIR="${RN}"; STATE_DIR="${ST}"; eval "${snap_r}" ); }
  run_rest() { ( set -euo pipefail; RNDIR="${RN}"; STATE_DIR="${ST}"; log() { :; }; eval "${rest_r}" ); }
  clear_rendered() {
    rm -rf "${RN}/bin" "${RN}/config/installed.json" "${RN}/scripts/romimport.sh" "${RN}/scripts/romimport-dat.sh" \
      "${RN}/scripts/romimport-link" "${RN}/scripts/newtool.sh"
    mkdir -p "${RN}/bin"
  }

  mk_rendered
  if run_snap && [ -f "${ST}/retronas-rendered.tgz" ]; then
    if tar -tzf "${ST}/retronas-rendered.tgz" | grep -q '^scripts/static\|^scripts/patch'; then
      fail "rendered snapshot must not contain git-tracked scripts"
    else
      pass "rendered snapshot skips git-tracked scripts"
    fi
  else
    fail "rendered snapshot was not written"
  fi

  if [ "${GNU_TAR_OK}" -eq 1 ]; then
    # recreate: new image has the tracked files (one upgraded), none of the rendered ones
    clear_rendered
    echo "static v2" > "${RN}/scripts/static/check.sh"
    git -C "${RN}" add -A && git -C "${RN}" -c user.name=t -c user.email=t@localhost commit -q -m upgrade
    if run_rest \
      && [ "$(cat "${RN}/scripts/romimport.sh" 2>/dev/null)" = "romimport v1" ] \
      && [ "$(cat "${RN}/scripts/romimport-dat.sh" 2>/dev/null)" = "dat v1" ] \
      && [ -L "${RN}/scripts/romimport-link" ] \
      && has_exec_bit "${RN}/bin/igir-release/igir" && [ -L "${RN}/bin/igir" ] \
      && [ "$(cat "${RN}/bin/Hardware-Target-Game-Database/db.txt" 2>/dev/null)" = "smdb" ] \
      && [ -f "${RN}/bin/Hardware-Target-Game-Database/.git/config" ] \
      && grep -q romimport "${RN}/config/installed.json"; then
      pass "rendered scripts, bin and installed.json round trip (snapshot, recreate, restore)"
    else
      fail "rendered scripts, bin and installed.json round trip"
    fi
    if [ "$(cat "${RN}/scripts/static/check.sh")" = "static v2" ]; then
      pass "restore keeps the upgraded image scripts/static"
    else
      fail "restore must not clobber git-tracked scripts"
    fi

    # a file that was rendered at snapshot time but is tracked by the newer image is not overwritten
    echo "installer copy" > "${RN}/scripts/newtool.sh"
    run_snap
    echo "image copy" > "${RN}/scripts/newtool.sh"
    git -C "${RN}" add -f scripts/newtool.sh && git -C "${RN}" -c user.name=t -c user.email=t@localhost commit -q -m newtool
    run_rest
    if [ "$(cat "${RN}/scripts/newtool.sh")" = "image copy" ]; then
      pass "restore never overwrites a file the image tracks in git"
    else
      fail "restore overwrote a git-tracked script"
    fi
    git -C "${RN}" rm -q -f scripts/newtool.sh

    # uninstalling everything must drop the stale snapshot
    clear_rendered
    run_snap
    if [ ! -e "${ST}/retronas-rendered.tgz" ]; then
      pass "stale rendered snapshot is removed"
    else
      fail "stale rendered snapshot was kept"
    fi
  else
    echo "[SKIP] restore.sh round-trip checks: restore.sh needs GNU tar (--no-wildcards), and neither GNU tar nor gtar was found"
  fi
else
  fail "could not extract rendered files persistence snippets"
fi
rm -rf "${R_TMP}"
[ -n "${GNU_TAR_DIR}" ] && rm -rf "${GNU_TAR_DIR}"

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
