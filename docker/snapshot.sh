#!/bin/bash
# Persist RetroNAS config, installed packages, and service state across container recreation.

set -euo pipefail

RNDIR="${RETRONAS_ROOT:-/opt/retronas}"
STATE_DIR="${RETRONAS_STATE_DIR:-/var/lib/retronas-docker}"
ANCFG="${RNDIR}/ansible/retronas_vars.yml"

mkdir -p "${STATE_DIR}"

if [ -f "${ANCFG}" ]; then
  cp "${ANCFG}" "${STATE_DIR}/retronas_vars.yml"
fi

if command -v dpkg >/dev/null 2>&1; then
  dpkg --get-selections > "${STATE_DIR}/dpkg-selections"
fi

# Manually installed packages are what restore.sh reinstalls (apt resolves the dependencies).
if command -v apt-mark >/dev/null 2>&1; then
  apt-mark showmanual > "${STATE_DIR}/apt-manual" || true
fi

if command -v systemctl >/dev/null 2>&1; then
  systemctl list-unit-files --state=enabled --no-legend --no-pager \
    | awk '{ print $1 }' > "${STATE_DIR}/enabled-units" || true
fi

# /etc holds service config. /media and /usr/local hold symlinks and helpers some installers create.
TAR_PATHS=(etc)
[ -d /media ] && TAR_PATHS+=(media)
[ -d /usr/local ] && TAR_PATHS+=(usr/local)

tar -C / -czf "${STATE_DIR}/etc-overlay.tgz" \
  --exclude='etc/hostname' \
  --exclude='etc/hosts' \
  --exclude='etc/resolv.conf' \
  --exclude='etc/machine-id' \
  --exclude='etc/systemd/system/retronas-docker-restore.service' \
  --exclude='etc/systemd/system/retronas-docker-snapshot.service' \
  --exclude='usr/local/bin/retronas' \
  "${TAR_PATHS[@]}"

# Documentation from the Install Documentation menu lives in /opt/retronas/doc (git clone of the
# RetroNAS wiki). It is not in the image, so keep whatever the user installed.
DOC_TGZ="${STATE_DIR}/retronas-doc.tgz"
if [ -d "${RNDIR}/doc" ]; then
  if tar -C "${RNDIR}" -czf "${DOC_TGZ}.tmp" doc; then
    mv -f "${DOC_TGZ}.tmp" "${DOC_TGZ}"
  else
    rm -f "${DOC_TGZ}.tmp"
    echo "[retronas-docker] warning: could not snapshot ${RNDIR}/doc, keeping the previous copy" >&2
  fi
else
  # documentation was never installed or was removed, do not bring back an old copy
  rm -f "${DOC_TGZ}"
fi

if [ -d /var/lib/samba ]; then
  tar -C / -czf "${STATE_DIR}/var-lib-samba.tgz" --warning=no-file-ignored var/lib/samba || true
fi

date -u +'%Y-%m-%dT%H:%M:%SZ' > "${STATE_DIR}/last-snapshot"
echo "[retronas-docker] snapshot saved to ${STATE_DIR}"
