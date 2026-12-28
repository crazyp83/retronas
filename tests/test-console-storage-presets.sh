#!/bin/bash
#
# Offline tests for Per-Console USB Gadget + iSCSI Storage Presets.
# Renders the helper into a temporary directory and checks preset definitions,
# dry-run image creation, folder layouts, and USB export when no UDC is present.
# No real USB Device Controller, LIO session, or production install is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-console-storage-presets.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_console_storage_presets"
PLAY="${REPO}/ansible/install_console_storage_presets.yml"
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
IMGDIR="${RN_PATH}/images"
CONF="${T}/retronas-console-storage.conf"
STATE="${T}/state"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${IMGDIR}" \
  "${T}/bin" "${STATE}" "${T}/sys/class/udc" "${T}/config/usb_gadget" "${T}/modules"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${IMGDIR}" <<'PY'
import sys, jinja2
src, dest, root, rpath, imgdir = sys.argv[1:6]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    console_storage_images_path=imgdir,
    ansible_managed="Managed by RetroNAS",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in retronas-console-storage retronas-console-storage.sh retronas-console-storage.conf retronas-console-storage-modules.conf presets.json
do
  check "${NAME} renders" 'render "${TPL}/${NAME}.j2" "${T}/${NAME}"'
done
HELPER="${T}/retronas-console-storage"
chmod 0755 "${HELPER}" "${T}/retronas-console-storage.sh"

# Point the rendered config at the temp images folder
cat > "${CONF}" <<EOF
IMAGE_DIR="${IMGDIR}"
IMAGE_OWNER=""
IMAGE_GROUP=""
UDC=""
MANUFACTURER="RetroNAS"
PRODUCT="Console Storage"
SERIAL="retronas-console-storage"
ISCSI_TARGET_SH="${T}/iscsi-target.sh"
EOF

cat > "${T}/iscsi-target.sh" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/iscsi.log"
exit 0
EOF
chmod 0755 "${T}/iscsi-target.sh"

run_helper() {
  CONSOLE_STORAGE_CONF="${CONF}" \
  IMAGE_DIR="${IMGDIR}" \
  UDC_CLASS="${UDC_CLASS}" \
  CONFIGFS_ROOT="${T}/config" \
  GADGET_ROOT="${GADGET_ROOT}" \
  STATE_DIR="${STATE}" \
  ISCSI_TARGET_SH="${T}/iscsi-target.sh" \
  TARGETCLI_BIN="${T}/bin/targetcli" \
  CONSOLE_STORAGE_MODPROBE="${T}/bin/modprobe" \
  CONSOLE_STORAGE_RMMOD="${T}/bin/rmmod" \
  CONSOLE_STORAGE_MODULE_DIR="${T}/modules" \
  CONSOLE_STORAGE_MOUNT="/bin/true" \
  CONSOLE_STORAGE_NO_ROOT_CHECK=1 \
  CONSOLE_STORAGE_USE_CONFIGFS="${USE_CONFIGFS}" \
  bash "${HELPER}" "$@"
}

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
cat > "${T}/bin/targetcli" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/targetcli.log"
exit 0
EOF
chmod 0755 "${T}/bin/modprobe" "${T}/bin/rmmod" "${T}/bin/targetcli"

echo "== syntax"
check "helper passes bash -n" 'bash -n "${HELPER}"'
check "wrapper passes bash -n" 'bash -n "${T}/retronas-console-storage.sh"'
check "conf is KEY=value"     '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${T}/retronas-console-storage.conf"'
check "conf points at the images folder" 'grep -q "^IMAGE_DIR=\"${IMGDIR}\"$" "${T}/retronas-console-storage.conf"'
check "modules-load lists configfs gadget modules" 'grep -qx libcomposite "${T}/retronas-console-storage-modules.conf" && grep -qx usb_f_mass_storage "${T}/retronas-console-storage-modules.conf"'
check "modules-load.d does not include g_mass_storage" '! grep -qx g_mass_storage "${T}/retronas-console-storage-modules.conf"'
check "presets.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${T}/presets.json"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper passes shellcheck" 'shellcheck -S warning "${HELPER}"'
  check "wrapper passes shellcheck" 'shellcheck -S warning "${T}/retronas-console-storage.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  CREATED_VARS=0
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    CREATED_VARS=1
  fi
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_console_storage_presets.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  if [ "${CREATED_VARS}" -eq 1 ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi

echo "== menu JSON and playbook"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i.get("id") == "console_storage_presets"]
assert len(entry) == 1, entry
assert entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3, entry
assert entry[0]["type"] == "dialog" and entry[0]["command"] == "console_storage_presets", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/console_storage_presets.json"))["menu"]
assert sub["id"] == "console_storage_presets"
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
needed = {"list-presets pause", "status pause", "udc pause", "unexport pause"}
args = {i["args"] for i in sub["items"] if i["type"] == "script"}
assert needed <= args, args
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "retronas-console-storage"
        assert os.path.exists(repo + "/ansible/templates/install_console_storage_presets/retronas-console-storage.sh.j2")
        assert os.path.exists(repo + "/ansible/templates/install_console_storage_presets/retronas-console-storage.j2")
PY
}
t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" <<'PY'
import os, sys, yaml
play, tpl = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["my_file"] == "install_console_storage_presets"
assert v["module_name"] == "console_storage_presets"
for t in v["templates"]:
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
conf = [t for t in v["templates"] if t["name"] == "retronas-console-storage.conf"][0]
assert conf.get("force") == "no", "conf would be overwritten"
cli = [t for t in v["templates"] if t["name"] == "retronas-console-storage"][0]
assert cli["dest"].endswith("/bin"), cli
text = open(play).read()
assert "failed_when: false" in text
assert "g_mass_storage" not in text.split("modprobe")[1].split("Check USB Device Controller")[0]
assert "dosfstools" in text and "targetcli-fb" in text
assert "retronas_console_storage_path" in text
PY
}
check "menu entries, index 124, script actions" t_menu
check "playbook templates, conf force=no, UDC-safe tasks" t_playbook
check "defaults mention the console storage path" 'grep -q "retronas_console_storage_path" "${REPO}/ansible/retronas_vars.yml.default"'
check "documentation describes the presets" 'grep -q "Wii / vWii" "${REPO}/doc/console_storage_presets.md" && grep -q "/wbfs" "${REPO}/doc/console_storage_presets.md" && grep -q "export-usb" "${REPO}/doc/console_storage_presets.md"'
check "README documents the module" 'grep -q "^## Optional: Per-console USB gadget + iSCSI storage presets" "${REPO}/README.md"'
check "helper is original RetroNAS code" '! grep -qiE "frank1119|CD-berry" "${HELPER}"'
check "helper uses configfs and g_mass_storage fallback" 'grep -q "g_mass_storage" "${HELPER}" && grep -q "usb_gadget" "${HELPER}"'
check "playbook never loads g_mass_storage" '! grep -E "^[^#]*modprobe g_mass_storage" "${PLAY}"'
check "no secrets in the new files" '! grep -RIE "BEGIN (RSA |OPENSSH )?PRIVATE KEY|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}" "${PLAY}" "${TPL}" "${REPO}/doc/console_storage_presets.md" "${REPO}/config/menu/console_storage_presets.json"'

echo "== preset definitions"
UDC_CLASS="${T}/no-such-udc"
GADGET_ROOT="${T}/config/usb_gadget"
USE_CONFIGFS=1
check "list-presets prints every curated id" \
  'run_helper list-presets >"${T}/presets.out" && grep -q "^wii " "${T}/presets.out" && grep -q "^ps2 " "${T}/presets.out" && grep -q "^ps3 " "${T}/presets.out" && grep -q "^xbox360 " "${T}/presets.out" && grep -q "^psclassic " "${T}/presets.out" && grep -q "^snesclassic " "${T}/presets.out" && grep -q "^nesclassic " "${T}/presets.out" && grep -q "^genesmini " "${T}/presets.out" && grep -q "^win9x " "${T}/presets.out" && grep -q "^winxp " "${T}/presets.out"'
check "Wii preset documents 32 KB clusters and /wbfs /games" \
  'grep -E "^wii " "${T}/presets.out" | grep -q 32768 && grep -E "^wii " "${T}/presets.out" | grep -q /wbfs && grep -E "^wii " "${T}/presets.out" | grep -q /games'
check "PS2 preset documents the OPL folders" \
  'grep -E "^ps2 " "${T}/presets.out" | grep -q /DVD && grep -E "^ps2 " "${T}/presets.out" | grep -q /CD && grep -E "^ps2 " "${T}/presets.out" | grep -q /ART && grep -E "^ps2 " "${T}/presets.out" | grep -q /VMC && grep -E "^ps2 " "${T}/presets.out" | grep -q /CFG'
check "PS3 preset documents /PS3ISO /GAMES /packages" \
  'grep -E "^ps3 " "${T}/presets.out" | grep -q /PS3ISO && grep -E "^ps3 " "${T}/presets.out" | grep -q /GAMES && grep -E "^ps3 " "${T}/presets.out" | grep -q /packages'
check "Xbox 360 preset documents Content/0000000000000000" \
  'grep -E "^xbox360 " "${T}/presets.out" | grep -q /Content/0000000000000000'
check "Windows presets are raw LUN images" \
  'grep -E "^win9x " "${T}/presets.out" | grep -q "raw LUN" && grep -E "^winxp " "${T}/presets.out" | grep -q ntfs'
check "presets.json matches the helper ids" \
  '"${PYTHON}" -c "import json,sys; ids=[p[\"id\"] for p in json.load(open(sys.argv[1]))[\"presets\"]]; assert ids==[\"wii\",\"ps2\",\"ps3\",\"xbox360\",\"psclassic\",\"snesclassic\",\"nesclassic\",\"genesmini\",\"win9x\",\"winxp\"], ids" "${T}/presets.json"'
check "unknown preset is rejected" \
  '! run_helper create-image gamecube 64M >"${T}/badpreset.out" 2>"${T}/badpreset.err" && grep -qi "unknown preset" "${T}/badpreset.err"'

echo "== dry-run image creation"
check "dry-run create-image writes no file" \
  'run_helper -n create-image wii 64M >"${T}/dry.out" && [ ! -e "${IMGDIR}/wii-64m.img" ] && grep -q "\[dry-run\]" "${T}/dry.out" && grep -q "truncate" "${T}/dry.out" && grep -q "mkfs.vfat" "${T}/dry.out" && grep -q "32768" "${T}/dry.out"'
check "dry-run PS2 create lists OPL folders" \
  'run_helper --dry-run create-image ps2 64M >"${T}/dryps2.out" && [ ! -e "${IMGDIR}/ps2-64m.img" ] && grep -q "/DVD" "${T}/dryps2.out" && grep -q "mmd" "${T}/dryps2.out"'
check "dry-run rejects a tiny image" \
  '! run_helper -n create-image wii 1M >"${T}/tiny.out" 2>"${T}/tiny.err" && grep -qi "32 MiB" "${T}/tiny.err"'
check "path traversal image names are rejected" \
  '! run_helper inspect "../outside.img" >"${T}/trav.out" 2>"${T}/trav.err" && grep -qiE "inside|cannot contain" "${T}/trav.err"'

echo "== real image creation and folder layout"
if command -v mkfs.vfat >/dev/null 2>&1 && command -v sfdisk >/dev/null 2>&1 && command -v mmd >/dev/null 2>&1
then
  check "create-image wii builds a 64M FAT32 image" \
    'run_helper create-image wii 64M >"${T}/wii.out" && [ -f "${IMGDIR}/wii-64m.img" ]'
  check "Wii image has an MBR signature" \
    '"${PYTHON}" -c "import sys; d=open(sys.argv[1],\"rb\").read(512); assert d[510:512]==b\"\\x55\\xaa\"; assert d[450]==0x0c" "${IMGDIR}/wii-64m.img"'
  check "Wii image uses 32 KB clusters" \
    '"${PYTHON}" -c "import struct,sys; f=open(sys.argv[1],\"rb\"); f.seek(2048*512); bs=f.read(512); bps=struct.unpack_from(\"<H\", bs, 11)[0]; assert bps*bs[13]==32768, bps*bs[13]" "${IMGDIR}/wii-64m.img"'
  check "Wii layout contains /wbfs and /games" \
    'MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/wii-64m.img@@1048576" :: >"${T}/wii.mdir" && grep -qi wbfs "${T}/wii.mdir" && grep -qi games "${T}/wii.mdir"'
  check "inspect reports the Wii layout" \
    'run_helper inspect wii-64m.img >"${T}/wii.inspect" && grep -q "cluster:   32768" "${T}/wii.inspect" && grep -qi wbfs "${T}/wii.inspect"'

  check "create-image ps2 builds the OPL layout" \
    'run_helper create-image ps2 64M >"${T}/ps2.out" && [ -f "${IMGDIR}/ps2-64m.img" ]'
  check "PS2 layout contains DVD CD ART VMC CFG" \
    'MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/ps2-64m.img@@1048576" :: >"${T}/ps2.mdir" && grep -q DVD "${T}/ps2.mdir" && grep -q CD "${T}/ps2.mdir" && grep -q ART "${T}/ps2.mdir" && grep -q VMC "${T}/ps2.mdir" && grep -q CFG "${T}/ps2.mdir"'

  check "create-image ps3 builds the PS3 layout" \
    'run_helper create-image ps3 64M >"${T}/ps3.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/ps3-64m.img@@1048576" :: >"${T}/ps3.mdir" && grep -q PS3ISO "${T}/ps3.mdir" && grep -q GAMES "${T}/ps3.mdir" && grep -qi packages "${T}/ps3.mdir"'

  check "create-image xbox360 builds Content/0000000000000000" \
    'run_helper create-image xbox360 64M >"${T}/x360.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/xbox360-64m.img@@1048576" -/ :: >"${T}/x360.mdir" && grep -q 0000000000000000 "${T}/x360.mdir"'

  check "create-image psclassic builds /games" \
    'run_helper create-image psclassic 64M >"${T}/psc.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/psclassic-64m.img@@1048576" :: >"${T}/psc.mdir" && grep -qi games "${T}/psc.mdir"'
  check "create-image snesclassic builds /games and /hakchi" \
    'run_helper create-image snesclassic 64M >"${T}/snes.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/snesclassic-64m.img@@1048576" :: >"${T}/snes.mdir" && grep -qi games "${T}/snes.mdir" && grep -qi hakchi "${T}/snes.mdir"'
  check "create-image nesclassic builds /games and /hakchi" \
    'run_helper create-image nesclassic 64M >"${T}/nes.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/nesclassic-64m.img@@1048576" :: >"${T}/nes.mdir" && grep -qi games "${T}/nes.mdir" && grep -qi hakchi "${T}/nes.mdir"'
  check "create-image genesmini builds /games" \
    'run_helper create-image genesmini 64M >"${T}/gen.out" && MTOOLS_SKIP_CHECK=1 mdir -i "${IMGDIR}/genesmini-64m.img@@1048576" :: >"${T}/gen.mdir" && grep -qi games "${T}/gen.mdir"'

  check "create-image win9x builds a FAT32 LUN" \
    'run_helper create-image win9x 64M >"${T}/win9x.out" && [ -f "${IMGDIR}/win9x-64m.img" ] && "${PYTHON}" -c "import sys; d=open(sys.argv[1],\"rb\").read(512); assert d[510:512]==b\"\\x55\\xaa\"" "${IMGDIR}/win9x-64m.img"'

  check "refuses to overwrite an existing image" \
    '! run_helper create-image wii 64M >"${T}/exists.out" 2>"${T}/exists.err" && grep -qi "already exists" "${T}/exists.err"'
else
  skip "mkfs.vfat / sfdisk / mtools not installed"
fi

if command -v mkfs.ntfs >/dev/null 2>&1
then
  check "create-image winxp builds an NTFS LUN" \
    'run_helper create-image winxp 64M >"${T}/winxp.out" && [ -f "${IMGDIR}/winxp-64m.img" ] && "${PYTHON}" -c "import sys; f=open(sys.argv[1],\"rb\"); mbr=f.read(512); assert mbr[510:512]==b\"\\x55\\xaa\"; assert mbr[450]==0x07; f.seek(2048*512); bs=f.read(512); assert b\"NTFS\" in bs" "${IMGDIR}/winxp-64m.img"'
else
  skip "mkfs.ntfs not installed"
fi

echo "== UDC-absent USB export"
UDC_CLASS="${T}/no-such-udc"
: > "${T}/modprobe.log"
check "missing /sys/class/udc is reported, udc exits 1" \
  '! run_helper udc >"${T}/missudc.out" && grep -q "No USB Device Controller" "${T}/missudc.out" && grep -q "missing" "${T}/missudc.out"'
mkdir -p "${T}/empty-udc"
UDC_CLASS="${T}/empty-udc"
check "empty /sys/class/udc is reported" \
  '! run_helper udc >"${T}/emptyudc.out" && grep -q "empty" "${T}/emptyudc.out"'
check "export-usb without a UDC exits 0 and does not load g_mass_storage" \
  'run_helper export-usb wii-64m.img >"${T}/nousb.out" && grep -q "No USB Device Controller" "${T}/nousb.out" && ! grep -q g_mass_storage "${T}/modprobe.log" && [ ! -f "${STATE}/usb.image" ]'
check "dry-run export-usb without a UDC is safe" \
  'run_helper -n export-usb wii-64m.img >"${T}/dryusb.out" && grep -q "No USB Device Controller" "${T}/dryusb.out" && grep -q "USB export skipped" "${T}/dryusb.out"'
check "status without a UDC does not crash" \
  'run_helper status >"${T}/stat.out" && grep -q "No USB Device Controller" "${T}/stat.out" && grep -q "${IMGDIR}" "${T}/stat.out"'

echo "== mock UDC + configfs USB export"
UDC_CLASS="${T}/sys/class/udc"
mkdir -p "${UDC_CLASS}/fe980000.usb"
echo "not attached" > "${UDC_CLASS}/fe980000.usb/state"
GADGET_ROOT="${T}/config/usb_gadget"
USE_CONFIGFS=1
: > "${T}/modprobe.log"
if [ -f "${IMGDIR}/wii-64m.img" ]
then
  check "udc lists the mock controller" 'run_helper udc >"${T}/udcok.out" && grep -q "fe980000.usb" "${T}/udcok.out"'
  check "export-usb binds a configfs mass-storage gadget" \
    'run_helper export-usb wii-64m.img >"${T}/usbcfg.out" && [ "$(cat "${GADGET_ROOT}/retronas_console/UDC")" = "fe980000.usb" ] && [ "$(cat "${GADGET_ROOT}/retronas_console/functions/mass_storage.0/lun.0/cdrom")" = "0" ] && [ "$(cat "${GADGET_ROOT}/retronas_console/functions/mass_storage.0/lun.0/file")" = "$(realpath "${IMGDIR}/wii-64m.img")" ]'
  check "configfs export does not load g_mass_storage" '! grep -q "g_mass_storage" "${T}/modprobe.log"'
  check "export-iscsi refuses an image that is exported over USB" \
    '! run_helper export-iscsi wii-64m.img >"${T}/both.out" 2>"${T}/both.err" && grep -qi "exported over USB" "${T}/both.err"'
  check "unexport tears the gadget down and keeps the image" \
    'run_helper unexport wii-64m.img >"${T}/unexp.out" && [ ! -d "${GADGET_ROOT}/retronas_console" ] && [ -f "${IMGDIR}/wii-64m.img" ] && [ ! -f "${STATE}/usb.image" ]'
else
  skip "Wii image was not created, mock USB export skipped"
fi

echo "== iSCSI export"
: > "${T}/iscsi.log"
if [ -f "${IMGDIR}/win9x-64m.img" ]
then
  check "dry-run export-iscsi calls the iSCSI helper" \
    'run_helper -n export-iscsi win9x-64m.img >"${T}/dryiscsi.out" && grep -q "export-iscsi" "${T}/dryiscsi.out" && grep -q "map win9x-64m.img" "${T}/dryiscsi.out"'
  check "export-iscsi maps the image through iscsi-target.sh" \
    'run_helper export-iscsi win9x-64m.img >"${T}/iscsi.out" && grep -q "map win9x-64m.img" "${T}/iscsi.log" && grep -q "win9x-64m.img" "${STATE}/iscsi.image"'
  check "unexport unmaps the iSCSI LUN and keeps the image" \
    'run_helper unexport win9x-64m.img >"${T}/uniscsi.out" && grep -q "unmap win9x-64m.img" "${T}/iscsi.log" && [ -f "${IMGDIR}/win9x-64m.img" ] && [ ! -f "${STATE}/iscsi.image" ]'
else
  skip "Win9x image was not created, iSCSI export skipped"
fi

echo "== menu-style duplicate args and pause stripping"
check "script_runner duplicate command word is accepted" \
  'run_helper list-presets list-presets >"${T}/dup.out" && grep -q "^wii " "${T}/dup.out"'
check "pause is stripped from args" \
  'printf "\n" | run_helper list-presets pause >"${T}/pause.out" && grep -q "^ps2 " "${T}/pause.out"'

echo
echo "CONSOLE STORAGE PRESETS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
