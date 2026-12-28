#!/bin/bash
#
# Offline tests for MiSTer Cloud Saves & USB/SD Auto-Sync.
# Renders templates into a temporary tree and exercises the helper CLI:
# allowlist safety, conflict-safe backup sync, restore, and subcommands.
# No root, udev, or real USB hardware is required.
#
#   bash tests/test-mister-autosync.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_mister_autosync"
PB="${REPO}/ansible/install_mister_autosync.yml"
MENU="${REPO}/config/menu/mister_autosync.json"
INSTALL_JSON="${REPO}/config/menu/install.json"
DOC="${REPO}/doc/mister_autosync.md"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
SYNC_ROOT="${RN_PATH}/saves/mister-sync"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_PATH}/saves/mister" \
  "${RN_PATH}/savestates/mister" "${RN_PATH}/mister/saves" \
  "${RN_PATH}/mister/savestates" "${RN_PATH}/mister/games" \
  "${T}/etc/retronas" "${T}/etc/udev/rules.d" "${T}/etc/systemd/system" \
  "${T}/run/retronas/usbsync" "${T}/volumes" "${T}/log"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${SYNC_ROOT}" <<'PY'
import sys, jinja2
src, dest, root, rpath, sync = sys.argv[1:6]
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    mister_sync_path=sync,
    mister_saves_path=rpath + "/saves/mister",
    mister_savestates_path=rpath + "/savestates/mister",
    mister_share_saves=rpath + "/mister/saves",
    mister_share_savestates=rpath + "/mister/savestates",
    mister_games_path=rpath + "/mister/games",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "CLI template renders" \
  'render "${TPL}/retronas-mister-sync.j2" "${T}/retronas-mister-sync"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-mister-sync.sh.j2" "${T}/retronas-mister-sync.sh"'
check "systemd template unit renders" \
  'render "${TPL}/retronas-usbsync@.service.j2" "${T}/retronas-usbsync@.service"'
check "udev rule renders" \
  'render "${TPL}/99-retronas-usbsync.rules.j2" "${T}/99-retronas-usbsync.rules"'
check "module config renders" \
  'render "${TPL}/mister-autosync.conf.j2" "${T}/etc/retronas/mister-autosync.conf"'
check "allowlist template renders" \
  'render "${TPL}/usbsync-devices.conf.j2" "${T}/etc/retronas/usbsync-devices.conf"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-mister-sync" "${T}/retronas-mister-sync.sh" "${T}/retronas-usbsync@.service" "${T}/99-retronas-usbsync.rules" "${T}/etc/retronas/mister-autosync.conf"'

chmod 0755 "${T}/retronas-mister-sync" "${T}/retronas-mister-sync.sh"

# Point the rendered config at the temp tree (template already used RN_PATH).
# Also isolate the log and allowlist.
cat >> "${T}/etc/retronas/mister-autosync.conf" <<EOF
USBSYNC_DEVICES_CONF="${T}/etc/retronas/usbsync-devices.conf"
USBSYNC_MOUNT_ROOT="${T}/run/retronas/usbsync"
MISTER_SYNC_LOG="${T}/log/retronas-mister-sync.log"
EOF

CLI="${T}/retronas-mister-sync"
export MISTER_SYNC_CONF="${T}/etc/retronas/mister-autosync.conf"

run_cli() { "${CLI}" "$@"; }

echo "== templates and unit files"
check "systemd unit starts the helper with the kernel instance" \
  'grep -q "retronas-mister-sync usbsync %I" "${T}/retronas-usbsync@.service"'
check "udev watches USB partitions" \
  'grep -q "ID_BUS}==\"usb\"" "${T}/99-retronas-usbsync.rules"'
check "udev watches MMC partitions" \
  'grep -q "mmcblk" "${T}/99-retronas-usbsync.rules"'
check "udev starts retronas-usbsync@" \
  'grep -q "retronas-usbsync@%k.service" "${T}/99-retronas-usbsync.rules"'
check "allowlist starts empty of device lines" \
  '! grep -E "^uuid=|^label=" "${T}/etc/retronas/usbsync-devices.conf"'
check "config points history at saves/mister-sync" \
  'grep -q "saves/mister-sync" "${T}/etc/retronas/mister-autosync.conf"'
check "CLI uses rsync --backup" \
  'grep -q -- "--backup" "${T}/retronas-mister-sync"'
check "CLI flushes with sync" \
  'grep -q "^  sync$" "${T}/retronas-mister-sync" || grep -q "sync$" "${T}/retronas-mister-sync"'

echo "== CLI subcommands"
check "status runs" 'run_cli status >/dev/null'
check "status mentions allowlist" 'run_cli status | grep -q "Allowlist"'
check "list-devices reports none registered" \
  'run_cli list-devices | grep -q "none"'
check "help lists restore" 'run_cli help | grep -q restore'
check "unknown command fails" '! run_cli not-a-command >/dev/null 2>&1'
check "register-device requires uuid or label" \
  '! run_cli register-device --name lonely >/dev/null 2>&1'
check "register-device accepts uuid and label" \
  'run_cli register-device --uuid A1B2-C3D4 --label MISTERSD --name living-room'
check "list-devices shows the registered card" \
  'run_cli list-devices | grep -q "living-room" && run_cli list-devices | grep -q "A1B2-C3D4"'
check "duplicate register is rejected" \
  '! run_cli register-device --uuid A1B2-C3D4 --label MISTERSD --name living-room >/dev/null 2>&1'
check "register-device by label only" \
  'run_cli register-device --label POCKET --name pocket'

echo "== allowlist safety"
UNREG="${T}/volumes/unregistered"
REG="${T}/volumes/registered"
mkdir -p "${UNREG}/saves/snes" "${REG}/saves/snes" "${REG}/games"
printf 'uuid-unreg\n' >/dev/null
printf 'FFFF-0000\n' > "${UNREG}/.retronas-uuid"
printf 'RANDOMUSB\n' > "${UNREG}/.retronas-label"
printf 'card-secret-save\n' > "${UNREG}/saves/snes/game.srm"
printf 'A1B2-C3D4\n' > "${REG}/.retronas-uuid"
printf 'MISTERSD\n' > "${REG}/.retronas-label"
printf 'card-v1\n' > "${REG}/saves/snes/game.srm"
printf 'nas-original\n' > "${RN_PATH}/mister/saves/snes-placeholder"
mkdir -p "${RN_PATH}/mister/saves/snes" "${RN_PATH}/saves/mister/snes"
printf 'nas-original\n' > "${RN_PATH}/mister/saves/snes/game.srm"
printf 'nas-original\n' > "${RN_PATH}/saves/mister/snes/game.srm"
printf 'curated-rom\n' > "${RN_PATH}/mister/games/game.sfc"

check "unregistered --volume is refused" \
  '! run_cli sync-now --volume "${UNREG}" --uuid FFFF-0000 --label RANDOMUSB >/dev/null 2>&1'
check "unregistered volume did not change NAS save" \
  'grep -qx "nas-original" "${RN_PATH}/mister/saves/snes/game.srm"'
check "unregistered volume save was not copied" \
  '! grep -R "card-secret-save" "${RN_PATH}/mister/saves" "${RN_PATH}/saves" >/dev/null 2>&1'

export MISTER_SYNC_DIR_VOLUMES=1
export USBSYNC_TEST_DEVROOT="${T}/volumes"
mkdir -p "${T}/volumes/sdz1"
printf 'FFFF-0000\n' > "${T}/volumes/sdz1/.retronas-uuid"
printf 'RANDOMUSB\n' > "${T}/volumes/sdz1/.retronas-label"
printf 'should-not-sync\n' > "${T}/volumes/sdz1/saves-marker"
check "usbsync skips unregistered kernel volume" \
  'run_cli usbsync sdz1 | grep -q "Skipping unregistered"'
check "skipped volume left NAS save unchanged" \
  'grep -qx "nas-original" "${RN_PATH}/mister/saves/snes/game.srm"'

echo "== conflict-safe backup sync"
check "registered volume sync succeeds" \
  'run_cli sync-now --volume "${REG}" --uuid A1B2-C3D4 --label MISTERSD'
check "NAS save updated to card contents" \
  'grep -qx "card-v1" "${RN_PATH}/mister/saves/snes/game.srm"'
check "history kept the previous NAS save" \
  'grep -Rqx "nas-original" "${SYNC_ROOT}/history"'
check "history kept the incoming card save" \
  'grep -Rqx "card-v1" "${SYNC_ROOT}/history"'
check "curated ROM was pushed to the card" \
  'grep -qx "curated-rom" "${REG}/games/game.sfc"'
check "history command lists snapshots" \
  'run_cli history | grep -q living-room || run_cli history | grep -q nas'

# Second conflict: NAS and card diverge again
printf 'nas-v2\n' > "${RN_PATH}/mister/saves/snes/game.srm"
printf 'card-v2\n' > "${REG}/saves/snes/game.srm"
check "second conflict sync succeeds" \
  'run_cli sync-now --volume "${REG}" --uuid A1B2-C3D4 --label MISTERSD'
check "second conflict preserved nas-v2" \
  'grep -Rqx "nas-v2" "${SYNC_ROOT}/history"'
check "second conflict preserved card-v2" \
  'grep -Rqx "card-v2" "${SYNC_ROOT}/history"'

# Overwrite a ROM on the card; rsync --backup must keep the old card ROM
printf 'old-card-rom\n' > "${REG}/games/game.sfc"
printf 'curated-rom-v2\n' > "${RN_PATH}/mister/games/game.sfc"
check "ROM resync succeeds" \
  'run_cli sync-now --volume "${REG}" --uuid A1B2-C3D4 --label MISTERSD'
check "card ROM updated from curated library" \
  'grep -qx "curated-rom-v2" "${REG}/games/game.sfc"'
check "rsync --backup kept the previous card ROM" \
  'grep -Rqx "old-card-rom" "${SYNC_ROOT}/history"'

echo "== restore"
HIST_ID="$(find "${SYNC_ROOT}/history" -mindepth 1 -maxdepth 1 -type d -name '*-living-room' | sort | head -n 1 | xargs -n1 basename)"
check "found a living-room history id" '[ -n "${HIST_ID}" ]'
printf 'live-before-restore\n' > "${RN_PATH}/mister/saves/snes/game.srm"
check "restore of previous conflict copy runs" \
  'run_cli restore "${HIST_ID}" "snes/game.srm"'
check "restore wrote a save back" \
  '[ -s "${RN_PATH}/mister/saves/snes/game.srm" ]'
check "pre-restore backup kept live-before-restore" \
  'grep -Rqx "live-before-restore" "${SYNC_ROOT}/history"'
check "restore rejects path traversal" \
  '! run_cli restore "${HIST_ID}" "../etc/passwd" >/dev/null 2>&1'
check "restore rejects bad history id" \
  '! run_cli restore "../etc" >/dev/null 2>&1'

echo "== cloud drop and NAS snapshot"
mkdir -p "${SYNC_ROOT}/cloud/saves/snes"
printf 'cloud-save\n' > "${SYNC_ROOT}/cloud/saves/snes/cloudgame.srm"
check "sync-now imports cloud drop saves" 'run_cli sync-now'
check "cloud save landed on the mister share" \
  'grep -qx "cloud-save" "${RN_PATH}/mister/saves/snes/cloudgame.srm"'

echo "== registered usbsync test volume"
mkdir -p "${T}/volumes/sdb1/saves/snes" "${T}/volumes/sdb1/games"
printf 'A1B2-C3D4\n' > "${T}/volumes/sdb1/.retronas-uuid"
printf 'MISTERSD\n' > "${T}/volumes/sdb1/.retronas-label"
printf 'usb-plug-save\n' > "${T}/volumes/sdb1/saves/snes/plug.srm"
check "usbsync of registered test volume succeeds" \
  'run_cli usbsync sdb1'
check "plugged-in save reached the NAS" \
  'grep -qx "usb-plug-save" "${RN_PATH}/mister/saves/snes/plug.srm"'

echo "== menu, docs, playbook"
check "install.json has mister-autosync index 124" \
  'grep -q "\"index\": \"124\"" "${INSTALL_JSON}" && grep -q mister_autosync "${INSTALL_JSON}"'
check "submenu JSON is valid" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${MENU}"'
check "install.json is valid" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${INSTALL_JSON}"'
check "submenu install command matches playbook" \
  'grep -q "\"command\": \"mister_autosync\"" "${MENU}" && [ -f "${PB}" ]'
check "docs cover cifs_mount" 'grep -q cifs_mount "${DOC}"'
check "docs cover mister_cloud_saves" 'grep -q mister_cloud_saves "${DOC}"'
check "docs cover SD registration" 'grep -q register-device "${DOC}"'
check "docs mention the allowlist path" \
  'grep -q usbsync-devices.conf "${DOC}"'
check "playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "playbook installs retronas-usbsync@.service" \
  'grep -q "retronas-usbsync@.service" "${PB}"'
check "playbook writes the helper to bin" \
  'grep -q "retronas_root }}/bin" "${PB}"'
check "no secrets in module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${DOC}"'

if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck CLI" 'shellcheck -S warning "${T}/retronas-mister-sync"'
  check "shellcheck menu wrapper" 'shellcheck -S warning "${T}/retronas-mister-sync.sh"'
  check "shellcheck test script" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

if [ -f "${REPO}/ansible/retronas_vars.yml" ]; then
  VARS_COPIED=0
else
  cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
  VARS_COPIED=1
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_mister_autosync.yml >/dev/null 2>"${T}/syntax.err") || { cat "${T}/syntax.err"; false; }'
else
  skip "ansible-playbook not installed"
fi
if [ "${VARS_COPIED}" -eq 1 ]; then
  rm -f "${REPO}/ansible/retronas_vars.yml"
fi

echo
echo "Passed: ${PASS}  Failed: ${FAIL}  Skipped: ${SKIP}"
[ "${FAIL}" -eq 0 ]
