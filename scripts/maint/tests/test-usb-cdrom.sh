#!/bin/bash
#
# Maintainer test for the USB CD-ROM gadget module.
# Renders templates into a temporary directory and checks ISO selection and
# validation, mock UDC / configfs / modprobe paths, graceful exit when no UDC
# is present, YAML / ansible syntax, menu JSON, the systemd unit and shellcheck.
# No root and no real USB Device Controller are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-usb-cdrom.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_usb_cdrom"
PLAY="${REPO}/ansible/install_usb_cdrom.yml"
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
ISO_DIR="${RN_PATH}/cdrom"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${ISO_DIR}" "${T}/bin" \
  "${T}/sys/class/udc" "${T}/config/usb_gadget" "${T}/state" "${T}/modules"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${ISO_DIR}" <<'PY'
import sys, jinja2
src, dest, root, rpath, iso_dir = sys.argv[1:6]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    usb_cdrom_path=iso_dir,
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

make_iso() {
  local dest="$1" magic="${2:-CD001}"
  mkdir -p "$(dirname "${dest}")"
  dd if=/dev/zero of="${dest}" bs=1 count=32774 status=none
  printf '%s' "${magic}" | dd of="${dest}" bs=1 seek=32769 conv=notrunc status=none
}

echo "== render"
for NAME in retronas-usb-cdrom.sh retronas-usb-cdrom.service retronas-usb-cdrom.conf retronas-usb-cdrom-modules.conf
do
  check "${NAME} renders" 'render "${TPL}/${NAME}.j2" "${T}/${NAME}"'
done
HELPER="${T}/retronas-usb-cdrom.sh"
chmod 0755 "${HELPER}"
cp "${T}/retronas-usb-cdrom.conf" "${RN_ROOT}/etc/retronas-usb-cdrom.conf"

echo "== syntax"
check "helper passes bash -n" 'bash -n "${HELPER}"'
check "conf is KEY=value"     '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${T}/retronas-usb-cdrom.conf"'
check "conf points at the ISO folder" 'grep -q "^ISO_DIR=\"${ISO_DIR}\"$" "${T}/retronas-usb-cdrom.conf"'
check "modules-load lists configfs gadget modules" 'grep -qx libcomposite "${T}/retronas-usb-cdrom-modules.conf" && grep -qx usb_f_mass_storage "${T}/retronas-usb-cdrom-modules.conf"'
check "modules-load.d does not include g_mass_storage" '! grep -qx g_mass_storage "${T}/retronas-usb-cdrom-modules.conf"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper passes shellcheck" 'shellcheck -S warning "${HELPER}"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_usb_cdrom.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== systemd unit"
U="${T}/retronas-usb-cdrom.service"
check "oneshot RemainAfterExit" 'grep -q "^Type=oneshot$" "${U}" && grep -q "^RemainAfterExit=yes$" "${U}"'
check "starts and stops the helper" 'grep -q "^ExecStart=${RN_ROOT}/scripts/retronas-usb-cdrom.sh start$" "${U}" && grep -q "^ExecStop=${RN_ROOT}/scripts/retronas-usb-cdrom.sh stop$" "${U}"'
check "does not restart in a loop" 'grep -q "^Restart=no$" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  sed -e 's#^\(Exec[A-Za-z]*=-\{0,1\}\)[^ ]*#\1/bin/true#' "${U}" > "${T}/verify-usb-cdrom.service"
  check "systemd-analyze finds no unknown settings" '! systemd-analyze verify "${T}/verify-usb-cdrom.service" 2>&1 | grep "verify-usb-cdrom.service:.*\(Unknown\|Failed\|Invalid\)"'
else
  skip "systemd-analyze not installed"
fi

echo "== menu JSON and playbook"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i.get("id") == "usb_cdrom"]
assert len(entry) == 1, entry
assert entry[0]["index"] == "106", entry
assert entry[0]["type"] == "dialog" and entry[0]["command"] == "usb_cdrom", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/usb_cdrom.json"))["menu"]
assert sub["id"] == "usb_cdrom"
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
needed = {"select pause", "eject pause", "swap pause", "udc pause"}
args = {i["args"] for i in sub["items"] if i["type"] == "script"}
assert needed <= args, args
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "retronas-usb-cdrom"
        assert os.path.exists(repo + "/ansible/templates/install_usb_cdrom/retronas-usb-cdrom.sh.j2")
    elif i["type"].startswith("service_"):
        assert i["command"] == "retronas-usb-cdrom"
        assert os.path.exists(repo + "/ansible/templates/install_usb_cdrom/retronas-usb-cdrom.service.j2")
PY
}
t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" <<'PY'
import os, sys, yaml
play, tpl = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["my_file"] == "install_usb_cdrom"
assert v["service_name"] == "retronas-usb-cdrom"
for t in v["templates"]:
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
conf = [t for t in v["templates"] if t["name"] == "retronas-usb-cdrom.conf"][0]
assert conf.get("force") == "no", "conf would be overwritten"
text = open(play).read()
assert "CD-berry" in text
assert "retronas_usb_cdrom_path" in text
assert "failed_when: false" in text
assert "g_mass_storage" not in text.split("modprobe")[1].split("Enable the USB CD-ROM")[0]
PY
}
check "menu entries, index 106, script actions" t_menu
check "playbook templates, conf force=no, UDC-safe tasks" t_playbook
check "defaults mention the ISO folder" 'grep -q "retronas_usb_cdrom_path" "${REPO}/ansible/retronas_vars.yml.default"'
check "README documents the module" 'grep -q "^## Optional: USB CD-ROM emulator" "${REPO}/README.md" && grep -q "sys/class/udc" "${REPO}/README.md"'
check "helper is original RetroNAS code" '! grep -qiE "frank1119|CD-berry" "${HELPER}"'
check "helper uses configfs and g_mass_storage cdrom/ro" 'grep -q "cdrom" "${HELPER}" && grep -q "g_mass_storage" "${HELPER}" && grep -q "usb_gadget" "${HELPER}"'

# stand-in ISO images
make_iso "${ISO_DIR}/game.iso"
make_iso "${ISO_DIR}/disc2.iso" "BEA01"
make_iso "${ISO_DIR}/subdir/extra.iso"
printf 'not-an-iso' > "${ISO_DIR}/notes.txt"
: > "${ISO_DIR}/empty.iso"
make_iso "${RN_PATH}/outside.iso"
ln -s "${RN_PATH}/outside.iso" "${ISO_DIR}/escape.iso"
printf 'XXXXX' > "${T}/badmagic.iso"
dd if=/dev/zero of="${ISO_DIR}/badmagic.iso" bs=1 count=32774 status=none

cat > "${T}/bin/modprobe" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/modprobe.log"
if [ "\${1:-}" = "g_mass_storage" ]; then
  mkdir -p "${T}/modules/g_mass_storage"
fi
exit 0
EOF
cat > "${T}/bin/rmmod" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/rmmod.log"
if [ "\${1:-}" = "g_mass_storage" ]; then
  rm -rf "${T}/modules/g_mass_storage"
fi
exit 0
EOF
chmod 0755 "${T}/bin/modprobe" "${T}/bin/rmmod"

run_helper() {
  USB_CDROM_CONF="${RN_ROOT}/etc/retronas-usb-cdrom.conf" \
  USB_CDROM_ISO_DIR="${ISO_DIR}" \
  USB_CDROM_UDC_CLASS="${UDC_CLASS}" \
  USB_CDROM_CONFIGFS_ROOT="${T}/config" \
  USB_CDROM_GADGET_ROOT="${GADGET_ROOT}" \
  USB_CDROM_STATE_DIR="${T}/state" \
  USB_CDROM_MODPROBE="${T}/bin/modprobe" \
  USB_CDROM_RMMOD="${T}/bin/rmmod" \
  USB_CDROM_MODULE_DIR="${T}/modules" \
  USB_CDROM_USE_CONFIGFS="${USE_CONFIGFS}" \
  USB_CDROM_MOUNT="/bin/true" \
  bash "${HELPER}" "$@"
}

echo "== ISO selection and validation"
UDC_CLASS="${T}/sys/class/udc"
GADGET_ROOT="${T}/config/usb_gadget"
USE_CONFIGFS=1
check "lists ISO images, including a subfolder" 'run_helper list >"${T}/list.out" && grep -q "game.iso" "${T}/list.out" && grep -q "subdir/extra.iso" "${T}/list.out"'
check "rejects a missing ISO" '! run_helper select missing.iso >"${T}/miss.out" 2>"${T}/miss.err" && grep -qi "not found" "${T}/miss.err"'
check "rejects a non-iso file" '! run_helper select notes.txt >"${T}/txt.out" 2>"${T}/txt.err" && grep -qi "Only .iso" "${T}/txt.err"'
check "rejects an empty ISO" '! run_helper select empty.iso >"${T}/empty.out" 2>"${T}/empty.err" && grep -qi "empty" "${T}/empty.err"'
check "rejects a file without ISO9660/UDF magic" '! run_helper select badmagic.iso >"${T}/magic.out" 2>"${T}/magic.err" && grep -qi "ISO9660" "${T}/magic.err"'
check "rejects path traversal" '! run_helper select "../outside.iso" >"${T}/trav.out" 2>"${T}/trav.err" && grep -qi "inside" "${T}/trav.err"'
check "rejects an absolute path outside the ISO folder" '! run_helper select "${RN_PATH}/outside.iso" >"${T}/abs.out" 2>"${T}/abs.err" && grep -qi "inside" "${T}/abs.err"'
check "rejects a symlink that leaves the ISO folder" '! run_helper select escape.iso >"${T}/esc.out" 2>"${T}/esc.err" && grep -qi "inside" "${T}/esc.err"'
check "accepts a UDF image" 'run_helper select disc2.iso >"${T}/udf.out" && grep -q "disc2.iso" "${T}/state/current.iso"'

echo "== no UDC: missing and empty class paths"
UDC_CLASS="${T}/no-such-udc"
check "missing /sys/class/udc is reported, udc exits 1" '! run_helper udc >"${T}/missudc.out" && grep -q "No USB Device Controller" "${T}/missudc.out" && grep -q "missing" "${T}/missudc.out"'
check "start without a UDC class exits 0" 'run_helper start >"${T}/startmiss.out" && grep -q "No USB Device Controller" "${T}/startmiss.out"'
mkdir -p "${T}/empty-udc"
UDC_CLASS="${T}/empty-udc"
check "empty /sys/class/udc is reported" '! run_helper udc >"${T}/emptyudc.out" && grep -q "empty" "${T}/emptyudc.out"'
check "select without UDC still saves a valid ISO" 'run_helper select game.iso >"${T}/selnoudc.out" && grep -q "game.iso" "${T}/state/current.iso" && grep -q "No USB Device Controller" "${T}/selnoudc.out"'
check "status without UDC does not crash" 'run_helper status >"${T}/statnoudc.out" && grep -q "No USB Device Controller" "${T}/statnoudc.out"'
check "eject without UDC clears the selection" 'run_helper eject >"${T}/ejectnoudc.out" && [ ! -f "${T}/state/current.iso" ]'

echo "== mock UDC + configfs"
UDC_CLASS="${T}/sys/class/udc"
mkdir -p "${UDC_CLASS}/fe980000.usb"
echo "not attached" > "${UDC_CLASS}/fe980000.usb/state"
: > "${T}/modprobe.log"
check "udc lists the mock controller" 'run_helper udc >"${T}/udcok.out" && grep -q "fe980000.usb" "${T}/udcok.out"'
check "start binds a configfs CD-ROM gadget" 'run_helper start >"${T}/startcfg.out" && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/UDC")" = "fe980000.usb" ] && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/functions/mass_storage.0/lun.0/cdrom")" = "1" ] && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/functions/mass_storage.0/lun.0/ro")" = "1" ]'
check "select mounts the ISO on the LUN" 'run_helper select game.iso >"${T}/selcfg.out" && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/functions/mass_storage.0/lun.0/file")" = "$(realpath "${ISO_DIR}/game.iso")" ]'
check "swap replaces the ISO" 'run_helper swap disc2.iso >"${T}/swap.out" && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/functions/mass_storage.0/lun.0/file")" = "$(realpath "${ISO_DIR}/disc2.iso")" ]'
check "eject clears the LUN file and keeps the gadget" 'run_helper eject >"${T}/eject.out" && [ -z "$(cat "${GADGET_ROOT}/retronas_cdrom/functions/mass_storage.0/lun.0/file")" ] && [ "$(cat "${GADGET_ROOT}/retronas_cdrom/UDC")" = "fe980000.usb" ]'
check "stop tears the gadget down" 'run_helper stop >"${T}/stop.out" && [ ! -d "${GADGET_ROOT}/retronas_cdrom" ]'
check "modprobe was used for gadget modules" 'grep -q "libcomposite" "${T}/modprobe.log"'
check "configfs start does not load g_mass_storage" '! grep -q "g_mass_storage" "${T}/modprobe.log"'
check "stop leaves a foreign g_mass_storage module loaded" 'mkdir -p "${T}/modules/g_mass_storage" && rm -f "${T}/state/backend" && : > "${T}/rmmod.log" && run_helper stop >"${T}/stopforeign.out" && ! grep -q "g_mass_storage" "${T}/rmmod.log" && [ -d "${T}/modules/g_mass_storage" ]'

echo "== mock UDC + g_mass_storage fallback"
USE_CONFIGFS=0
GADGET_ROOT="${T}/no-configfs"
: > "${T}/modprobe.log"
: > "${T}/rmmod.log"
check "legacy start uses g_mass_storage cdrom=1 ro=1" 'run_helper start >"${T}/legstart.out" && grep -q "g_mass_storage" "${T}/modprobe.log" && grep -q "cdrom=1" "${T}/modprobe.log" && grep -q "ro=1" "${T}/modprobe.log"'
check "legacy select passes the ISO file=" 'run_helper select game.iso >"${T}/legsel.out" && grep -q "file=$(realpath "${ISO_DIR}/game.iso")" "${T}/modprobe.log"'
check "legacy eject reloads without a file" 'run_helper eject >"${T}/legeject.out" && grep -q "g_mass_storage" "${T}/rmmod.log"'
check "legacy stop unloads g_mass_storage" 'run_helper stop >"${T}/legstop.out" && grep -q "g_mass_storage" "${T}/rmmod.log"'
check "stop does not unload g_mass_storage without BACKEND_FILE" 'mkdir -p "${T}/modules/g_mass_storage" && rm -f "${T}/state/backend" && : > "${T}/rmmod.log" && run_helper stop >"${T}/stopnobackend.out" && ! grep -q "g_mass_storage" "${T}/rmmod.log" && [ -d "${T}/modules/g_mass_storage" ]'

echo "== menu-style duplicate args and pause stripping"
USE_CONFIGFS=1
GADGET_ROOT="${T}/config/usb_gadget"
check "script_runner duplicate command word is accepted" 'run_helper select select game.iso >"${T}/dup.out" && grep -q "game.iso" "${T}/state/current.iso"'
check "pause is stripped from args" 'printf "\n" | run_helper list pause >"${T}/pause.out" && grep -q "game.iso" "${T}/pause.out"'

echo
echo "USB CD-ROM TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
