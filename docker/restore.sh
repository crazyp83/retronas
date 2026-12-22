#!/bin/bash
# Restore packages and service configuration after a container recreate or image update.

set -euo pipefail

RNDIR="${RETRONAS_ROOT:-/opt/retronas}"
STATE_DIR="${RETRONAS_STATE_DIR:-/var/lib/retronas-docker}"
ANCFG="${RNDIR}/ansible/retronas_vars.yml"

log() {
  echo "[retronas-docker] $*"
}

mkdir -p "${STATE_DIR}"

if [ -f "${STATE_DIR}/retronas_vars.yml" ]; then
  cp "${STATE_DIR}/retronas_vars.yml" "${ANCFG}"
fi

# Re-apply bootstrap so env/user/path stay consistent after a vars restore.
/opt/retronas/docker/bootstrap.sh

restore_packages() {
  export DEBIAN_FRONTEND=noninteractive
  local list wanted installed missing pkg
  list="$(mktemp)"
  wanted="$(mktemp)"
  installed="$(mktemp)"
  missing="$(mktemp)"

  if [ -s "${STATE_DIR}/apt-manual" ]; then
    cp "${STATE_DIR}/apt-manual" "${list}"
  elif [ -f "${STATE_DIR}/dpkg-selections" ]; then
    # Older snapshots only have dpkg selections: use the "install" entries.
    awk '$2 == "install" { print $1 }' "${STATE_DIR}/dpkg-selections" > "${list}"
  fi

  sort -u "${list}" > "${wanted}"
  dpkg-query -W -f='${db:Status-Status} ${Package} ${Package}:${Architecture}\n' 2>/dev/null \
    | awk '$1 == "installed" { print $2; print $3 }' | sort -u > "${installed}" || true
  comm -23 "${wanted}" "${installed}" > "${missing}"

  if [ -s "${missing}" ]; then
    log "restoring previously installed packages ($(wc -l < "${missing}") missing)"
    # apt-get update needs the network. Do not abort the whole restore if it fails.
    apt-get update || log "apt-get update failed, trying cached package lists"
    # shellcheck disable=SC2046
    if ! apt-get -y install $(cat "${missing}"); then
      log "bulk install failed, retrying one package at a time"
      while read -r pkg; do
        [ -z "${pkg}" ] && continue
        apt-get -y install "${pkg}" || log "could not restore package ${pkg}"
      done < "${missing}"
    fi
  fi
  rm -f "${list}" "${wanted}" "${installed}" "${missing}"
}

restore_packages

if [ -f "${STATE_DIR}/etc-overlay.tgz" ]; then
  log "restoring /etc overlay"
  tar -C / -xzf "${STATE_DIR}/etc-overlay.tgz" \
    --exclude='etc/hostname' \
    --exclude='etc/hosts' \
    --exclude='etc/resolv.conf' \
    --exclude='etc/machine-id' \
    --exclude='usr/local/bin/retronas' \
    --exclude='etc/systemd/system/retronas-docker-restore.service' \
    --exclude='etc/systemd/system/retronas-docker-snapshot.service' || true
fi

# Keep image-provided Docker units even if an older overlay tried to replace them.
install -m 0644 /opt/retronas/docker/retronas-docker-restore.service /etc/systemd/system/retronas-docker-restore.service
install -m 0644 /opt/retronas/docker/retronas-docker-snapshot.service /etc/systemd/system/retronas-docker-snapshot.service

# Restore documentation installed with Install Documentation (never overwrite an existing doc dir)
if [ -f "${STATE_DIR}/retronas-doc.tgz" ] && [ ! -e "${RNDIR}/doc" ]; then
  log "restoring ${RNDIR}/doc"
  tar -C "${RNDIR}" -xzf "${STATE_DIR}/retronas-doc.tgz" || log "could not restore ${RNDIR}/doc"
fi

# --- installer-rendered files begin
# Put back scripts, binaries and config/installed.json that module installers rendered (see snapshot.sh).
# Files that the image tracks in git (scripts/static, scripts/patch, ...) are never overwritten, so an
# image upgrade keeps its own versions.
if [ -f "${STATE_DIR}/retronas-rendered.tgz" ]; then
  RENDERED_ALL="$(mktemp)"
  RENDERED_TRACKED="$(mktemp)"
  RENDERED_SKIP="$(mktemp)"
  tar -tzf "${STATE_DIR}/retronas-rendered.tgz" 2>/dev/null | LC_ALL=C sort -u > "${RENDERED_ALL}" || true
  git -C "${RNDIR}" -c core.quotepath=off ls-files -- bin scripts config/installed.json 2>/dev/null \
    | LC_ALL=C sort -u > "${RENDERED_TRACKED}" || true
  LC_ALL=C comm -12 "${RENDERED_ALL}" "${RENDERED_TRACKED}" > "${RENDERED_SKIP}"
  log "restoring installer-rendered scripts and binaries"
  tar -C "${RNDIR}" -xzf "${STATE_DIR}/retronas-rendered.tgz" --no-wildcards -X "${RENDERED_SKIP}" \
    || log "could not restore installer-rendered files"
  rm -f "${RENDERED_ALL}" "${RENDERED_TRACKED}" "${RENDERED_SKIP}"
fi
# --- installer-rendered files end

if [ -f "${STATE_DIR}/var-lib-samba.tgz" ]; then
  tar -C / -xzf "${STATE_DIR}/var-lib-samba.tgz" || true
fi

if command -v systemctl >/dev/null 2>&1; then
  systemctl daemon-reload || true
  # Reload dbus so policy files from packages restored above are loaded (avahi needs this).
  systemctl reload dbus >/dev/null 2>&1 || true
  if [ -f "${STATE_DIR}/enabled-units" ]; then
    while read -r unit; do
      [ -z "${unit}" ] && continue
      case "${unit}" in
        retronas-docker-*.service|systemd-*|getty*|apt-daily*)
          continue
          ;;
      esac
      systemctl enable --now "${unit}" >/dev/null 2>&1 || true
    done < "${STATE_DIR}/enabled-units"
  fi
fi

log "restore complete"
