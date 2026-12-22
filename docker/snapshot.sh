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

# --- installer-rendered files begin
# Module installers render scripts into /opt/retronas/scripts and put binaries and clones into
# /opt/retronas/bin (igir, Hardware-Target-Game-Database, ...). Together with config/installed.json they
# are git-ignored, so they are not in the image and would vanish on recreate. Keep only the files that
# are not tracked by the image's git repo: scripts/static, scripts/patch and friends stay image-owned.
RENDERED_TGZ="${STATE_DIR}/retronas-rendered.tgz"
RENDERED_LIST="$(mktemp)"
RENDERED_TRACKED="$(mktemp)"
(
  cd "${RNDIR}" 2>/dev/null || exit 0
  {
    find bin scripts \( -type f -o -type l \) \
      -not -path 'scripts/static/*' -not -path 'scripts/patch/*' -not -path 'scripts/maint/*' 2>/dev/null
    if [ -e config/installed.json ]; then echo config/installed.json; fi
  } | LC_ALL=C sort -u
) > "${RENDERED_LIST}" || true
git -C "${RNDIR}" -c core.quotepath=off ls-files -- bin scripts config/installed.json 2>/dev/null \
  | LC_ALL=C sort -u > "${RENDERED_TRACKED}" || true
LC_ALL=C comm -23 "${RENDERED_LIST}" "${RENDERED_TRACKED}" > "${RENDERED_LIST}.new"
if [ -s "${RENDERED_LIST}.new" ]; then
  if tar -C "${RNDIR}" -czf "${RENDERED_TGZ}.tmp" -T "${RENDERED_LIST}.new"; then
    mv -f "${RENDERED_TGZ}.tmp" "${RENDERED_TGZ}"
  else
    rm -f "${RENDERED_TGZ}.tmp"
    echo "[retronas-docker] warning: could not snapshot installer-rendered files, keeping the previous copy" >&2
  fi
else
  # nothing rendered (never installed, or everything uninstalled): do not bring back an old copy
  rm -f "${RENDERED_TGZ}"
fi
rm -f "${RENDERED_LIST}" "${RENDERED_LIST}.new" "${RENDERED_TRACKED}"
# --- installer-rendered files end

if [ -d /var/lib/samba ]; then
  tar -C / -czf "${STATE_DIR}/var-lib-samba.tgz" --warning=no-file-ignored var/lib/samba || true
fi

date -u +'%Y-%m-%dT%H:%M:%SZ' > "${STATE_DIR}/last-snapshot"
echo "[retronas-docker] snapshot saved to ${STATE_DIR}"
