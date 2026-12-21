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

if [ -f "${STATE_DIR}/dpkg-selections" ]; then
  log "restoring previously installed packages"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  dpkg --set-selections < "${STATE_DIR}/dpkg-selections"
  apt-get -y dselect-upgrade || apt-get -y -f install || true
fi

if [ -f "${STATE_DIR}/etc-overlay.tgz" ]; then
  log "restoring /etc overlay"
  tar -C / -xzf "${STATE_DIR}/etc-overlay.tgz" \
    --exclude='etc/hostname' \
    --exclude='etc/hosts' \
    --exclude='etc/resolv.conf' \
    --exclude='etc/machine-id' \
    --exclude='etc/systemd/system/retronas-docker-restore.service' \
    --exclude='etc/systemd/system/retronas-docker-snapshot.service' || true
fi

# Keep image-provided Docker units even if an older overlay tried to replace them.
install -m 0644 /opt/retronas/docker/retronas-docker-restore.service /etc/systemd/system/retronas-docker-restore.service
install -m 0644 /opt/retronas/docker/retronas-docker-snapshot.service /etc/systemd/system/retronas-docker-snapshot.service

if [ -f "${STATE_DIR}/var-lib-samba.tgz" ]; then
  tar -C / -xzf "${STATE_DIR}/var-lib-samba.tgz" || true
fi

if command -v systemctl >/dev/null 2>&1; then
  systemctl daemon-reload || true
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
