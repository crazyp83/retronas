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

# Set a top-level key in retronas_vars.yml. The value goes through the environment
# (not sed or awk -v) so characters like | & \ and / in paths cannot break the edit.
set_cfg_value() {
  local key="$1"
  local value="$2"
  local tmp
  # Escape for a double-quoted YAML scalar.
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  tmp="$(mktemp)"
  RN_KEY="${key}" RN_VALUE="${value}" awk '
    BEGIN { key = ENVIRON["RN_KEY"]; value = ENVIRON["RN_VALUE"]; found = 0 }
    index($0, key ":") == 1 { print key ": \"" value "\""; found = 1; next }
    { print }
    END { if (!found) print key ": \"" value "\"" }
  ' "${ANCFG}" > "${tmp}"
  cat "${tmp}" > "${ANCFG}"
  rm -f "${tmp}"
}

# First unused id (>= 60000) in the passwd or group database.
free_id() {
  local db="$1"
  local id=60000
  while getent "${db}" "${id}" >/dev/null 2>&1; do
    id=$((id + 1))
  done
  printf '%s' "${id}"
}

is_number() {
  [[ "${1}" =~ ^[0-9]+$ ]]
}

# Make sure group $1 exists with gid $2 (optional).
# If another group already owns that gid, the image default "retronas" group is renamed
# to the requested name when possible, otherwise the other group is moved to a free gid.
ensure_group() {
  local group="$1"
  local gid="${2:-}"
  local owner=""

  if [ -n "${gid}" ] && ! is_number "${gid}"; then
    log "ignoring non-numeric RETRONAS_GID=${gid}"
    gid=""
  fi

  if [ -n "${gid}" ]; then
    owner="$(getent group "${gid}" | cut -d: -f1 || true)"
  fi

  if [ -n "${owner}" ] && [ "${owner}" != "${group}" ]; then
    if [ "${owner}" = "retronas" ] && ! getent group "${group}" >/dev/null 2>&1; then
      log "renaming group ${owner} to ${group} (gid ${gid})"
      groupmod -n "${group}" "${owner}" || log "could not rename group ${owner}"
    else
      local newgid
      newgid="$(free_id group)"
      log "gid ${gid} is used by group ${owner}; moving ${owner} to gid ${newgid}"
      groupmod -g "${newgid}" "${owner}" || log "could not move group ${owner}"
    fi
  fi

  if getent group "${group}" >/dev/null 2>&1; then
    if [ -n "${gid}" ]; then
      groupmod -g "${gid}" "${group}" 2>/dev/null || log "could not set gid ${gid} on group ${group}"
    fi
    return 0
  fi
  if [ -n "${gid}" ] && groupadd --gid "${gid}" "${group}"; then
    return 0
  fi
  groupadd "${group}"
}

# Make sure user $1 exists with primary group $2 and uid $3 (optional).
# If another user already owns that uid, the image default "retronas" user is renamed to the
# requested name when possible, otherwise the other user is moved to a free uid.
ensure_user() {
  local user="$1"
  local group="$2"
  local uid="${3:-}"
  local owner=""

  if [ -n "${uid}" ] && ! is_number "${uid}"; then
    log "ignoring non-numeric RETRONAS_UID=${uid}"
    uid=""
  fi

  if [ -n "${uid}" ]; then
    owner="$(getent passwd "${uid}" | cut -d: -f1 || true)"
  fi

  if [ -n "${owner}" ] && [ "${owner}" != "${user}" ]; then
    if [ "${owner}" = "retronas" ] && ! id -u "${user}" >/dev/null 2>&1; then
      log "renaming user ${owner} to ${user} (uid ${uid})"
      usermod -l "${user}" -d "/home/${user}" -m "${owner}" || log "could not rename user ${owner}"
    else
      local newuid
      newuid="$(free_id passwd)"
      log "uid ${uid} is used by user ${owner}; moving ${owner} to uid ${newuid}"
      usermod -u "${newuid}" "${owner}" || log "could not move user ${owner}"
    fi
  fi

  if id -u "${user}" >/dev/null 2>&1; then
    usermod -g "${group}" "${user}" >/dev/null 2>&1 || log "could not set primary group ${group} on ${user}"
    if [ -n "${uid}" ] && [ "$(id -u "${user}")" != "${uid}" ]; then
      usermod -u "${uid}" "${user}" >/dev/null 2>&1 || log "could not set uid ${uid} on ${user}"
    fi
    return 0
  fi
  if [ -n "${uid}" ] && useradd --uid "${uid}" --gid "${group}" --create-home --shell /bin/bash "${user}"; then
    return 0
  fi
  useradd --gid "${group}" --create-home --shell /bin/bash "${user}"
}

mkdir -p "${STATE_DIR}" "${RNDIR}/etc" "${RNDIR}/log" "${RNDIR}/cache" "${RNDIR}/bin"

# A saved copy from a previous run always wins over the image default, so edits survive
# container recreation. The default only seeds a brand new install.
if [ -f "${STATE_DIR}/retronas_vars.yml" ]; then
  cp "${STATE_DIR}/retronas_vars.yml" "${ANCFG}"
elif [ ! -f "${ANCFG}" ]; then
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
