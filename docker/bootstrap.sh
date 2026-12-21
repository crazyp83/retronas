#!/bin/bash
# Prepare users, paths, and RetroNAS vars before systemd or retronas.sh starts.

set -euo pipefail

RNDIR="${RETRONAS_ROOT:-/opt/retronas}"
STATE_DIR="${RETRONAS_STATE_DIR:-/var/lib/retronas-docker}"
ANCFG="${RNDIR}/ansible/retronas_vars.yml"
ANDEFAULT="${RNDIR}/ansible/retronas_vars.yml.default"
MARKER="${STATE_DIR}/initialized"

log() {
  echo "[retronas-docker] $*"
}

valid_name() {
  [[ "${1}" =~ ^[a-z_][a-z0-9_-]*$ ]]
}

read_cfg_value() {
  local key="$1"
  local value=""
  if [ -f "${ANCFG}" ]; then
    value="$(awk -F': ' -v key="${key}" '$1 == key { gsub(/"/, "", $2); print $2; exit }' "${ANCFG}")"
  fi
  printf '%s' "${value}"
}

set_cfg_value() {
  local key="$1"
  local value="$2"
  if grep -q "^${key}:" "${ANCFG}"; then
    sed -i "s|^${key}:.*|${key}: \"${value}\"|" "${ANCFG}"
  else
    printf '%s: "%s"\n' "${key}" "${value}" >> "${ANCFG}"
  fi
}

ensure_group() {
  local group="$1"
  local gid="${2:-}"
  if getent group "${group}" >/dev/null 2>&1; then
    if [ -n "${gid}" ]; then
      groupmod -g "${gid}" "${group}" 2>/dev/null || true
    fi
    return
  fi
  if [ -n "${gid}" ]; then
    groupadd --gid "${gid}" "${group}"
  else
    groupadd "${group}"
  fi
}

ensure_user() {
  local user="$1"
  local group="$2"
  local uid="${3:-}"
  if id -u "${user}" >/dev/null 2>&1; then
    usermod -g "${group}" "${user}" >/dev/null 2>&1 || true
    if [ -n "${uid}" ]; then
      usermod -u "${uid}" "${user}" >/dev/null 2>&1 || true
    fi
    return
  fi
  if [ -n "${uid}" ]; then
    useradd --uid "${uid}" --gid "${group}" --create-home --shell /bin/bash "${user}"
  else
    useradd --gid "${group}" --create-home --shell /bin/bash "${user}"
  fi
}

mkdir -p "${STATE_DIR}" "${RNDIR}/etc" "${RNDIR}/log" "${RNDIR}/cache" "${RNDIR}/bin"

if [ -f "${STATE_DIR}/retronas_vars.yml" ] && [ ! -f "${ANCFG}" ]; then
  cp "${STATE_DIR}/retronas_vars.yml" "${ANCFG}"
fi

if [ ! -f "${ANCFG}" ]; then
  cp "${ANDEFAULT}" "${ANCFG}"
fi

sed -i 's/\r$//' "${ANCFG}"

FIRST_BOOT=0
[ -f "${MARKER}" ] || FIRST_BOOT=1

apply_env=0
if [ "${FIRST_BOOT}" -eq 1 ] || [ "${RETRONAS_FORCE_ENV:-0}" = "1" ]; then
  apply_env=1
fi

if [ "${apply_env}" -eq 1 ]; then
  [ -n "${RETRONAS_USER:-}" ] && valid_name "${RETRONAS_USER}" && set_cfg_value retronas_user "${RETRONAS_USER}"
  [ -n "${RETRONAS_GROUP:-}" ] && valid_name "${RETRONAS_GROUP}" && set_cfg_value retronas_group "${RETRONAS_GROUP}"
  [ -n "${RETRONAS_PATH:-}" ] && set_cfg_value retronas_path "${RETRONAS_PATH}"
fi

RNUSER="$(read_cfg_value retronas_user)"
RNGROUP="$(read_cfg_value retronas_group)"
RNPATH="$(read_cfg_value retronas_path)"

valid_name "${RNUSER}" || RNUSER="retronas"
valid_name "${RNGROUP}" || RNGROUP="retronas"
[ -n "${RNPATH}" ] || RNPATH="/data/retronas"

ensure_group "${RNGROUP}" "${RETRONAS_GID:-}"
ensure_user "${RNUSER}" "${RNGROUP}" "${RETRONAS_UID:-}"

mkdir -p "${RNPATH}" "${RNPATH}/roms" "${RNPATH}/bios" "${RNPATH}/saves" "${RNPATH}/savestates" "${RNPATH}/config"
chown "${RNUSER}:${RNGROUP}" "${RNPATH}" "${RNPATH}/roms" "${RNPATH}/bios" "${RNPATH}/saves" "${RNPATH}/savestates" "${RNPATH}/config" || true

# Keep the historical /mnt/retronas path available as a synonym.
if [ "${RNPATH}" != "/mnt/retronas" ]; then
  ln -sfn "${RNPATH}" /mnt/retronas
fi

if [ -n "${RETRONAS_PASSWORD:-}" ]; then
  echo "${RNUSER}:${RETRONAS_PASSWORD}" | chpasswd
fi

# Git operations inside the image are opt-in. Image rebuilds are the supported update path.
if [ "${RETRONAS_DOCKER_GITOPS:-0}" = "1" ]; then
  rm -f "${RNDIR}/etc/disable_gitops"
else
  touch "${RNDIR}/etc/disable_gitops"
fi

git config --global --add safe.directory '*' >/dev/null 2>&1 || true

if [ ! -d "${RNDIR}/.git" ]; then
  git -C "${RNDIR}" init -b docker >/dev/null
  git -C "${RNDIR}" config user.name "RetroNAS Docker"
  git -C "${RNDIR}" config user.email "retronas-docker@localhost"
  git -C "${RNDIR}" add -A >/dev/null
  git -C "${RNDIR}" commit -m "RetroNAS Docker runtime snapshot" >/dev/null || true
fi

cp "${ANCFG}" "${STATE_DIR}/retronas_vars.yml"
touch "${RNDIR}/etc/docker_runtime"
touch "${MARKER}"

log "user=${RNUSER} group=${RNGROUP} path=${RNPATH}"
