#!/bin/bash
#
# Maintainer test for the Floppy Disk Manager: renders the templates, creates a 1.44 MB FAT12 image,
# injects and extracts files with mtools, exports FlashFloppy layouts, checks USB safety guards against
# a fake sysfs tree, and validates the menu JSON, playbook YAML and shell scripts.
#
# No root and no physical floppy drive are needed. Needs python3 with jinja2 and pyyaml, mtools and
# dosfstools. Used when found: shellcheck, ansible-playbook.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-floppy-manager.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_floppy_manager"
PLAY="${REPO}/ansible/install_floppy_manager.yml"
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
FLOPPY_ROOT="${RN_PATH}/floppy"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${FLOPPY_ROOT}"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${FLOPPY_ROOT}" <<'PY'
import sys, jinja2
src, dest, root, rpath, floppy = sys.argv[1:6]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    floppy_path=floppy,
    floppy_label="RETRONAS",
    floppy_flashfloppy_host="ibmpc",
    floppy_flashfloppy_interface="ibmpc",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "floppy-manager.sh renders"   'render "${TPL}/floppy-manager.sh.j2" "${RN_ROOT}/scripts/floppy-manager.sh"'
check "floppy-manager.conf renders" 'render "${TPL}/floppy-manager.conf.j2" "${RN_ROOT}/etc/floppy-manager.conf"'
check "floppy-FF.CFG renders"       'render "${TPL}/floppy-FF.CFG.j2" "${RN_ROOT}/etc/floppy-FF.CFG"'
check "floppy-IMG.CFG renders"      'render "${TPL}/floppy-IMG.CFG.j2" "${RN_ROOT}/etc/floppy-IMG.CFG"'
chmod +x "${RN_ROOT}/scripts/floppy-manager.sh"
HELPER="${RN_ROOT}/scripts/floppy-manager.sh"

echo "== syntax"
check "floppy-manager.sh passes bash -n" 'bash -n "${HELPER}"'
check "test script passes bash -n"       'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "floppy-manager.sh passes shellcheck" 'shellcheck -S warning "${HELPER}"'
  check "test script passes shellcheck"       'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

if ! command -v mkfs.fat >/dev/null 2>&1 || ! command -v mcopy >/dev/null 2>&1
then
  fail "mtools and dosfstools are required for the image tests"
  echo
  echo "FLOPPY MANAGER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
  exit 1
fi

fm() {
  FLOPPY_CONF="${RN_ROOT}/etc/floppy-manager.conf" \
  FLOPPY_ROOT="${FLOPPY_ROOT}" \
  FLOPPY_ETC="${RN_ROOT}/etc" \
  RN_PATH="${RN_PATH}" \
  FLOPPY_SYS_BLOCK="${SYS_BLOCK:-${T}/sys/block}" \
  FLOPPY_DEV_DIR="${DEV_DIR:-${T}/dev}" \
  FLOPPY_PROC_MOUNTS="${PROC_MOUNTS:-${T}/mounts}" \
  FLOPPY_MNT="${T}/mnt" \
    bash "${HELPER}" "$@"
}

echo "== image creation, inject, extract"
check "create writes a 1.44 MB image" \
  'fm create bootdisk GAMES >/dev/null && [ "$(stat -c %s "${FLOPPY_ROOT}/images/bootdisk.img")" = 1474560 ]'
check "created image is FAT12" \
  'file "${FLOPPY_ROOT}/images/bootdisk.img" | grep -q "FAT (12 bit)"'
check "created image has 18 sectors/track" \
  'file "${FLOPPY_ROOT}/images/bootdisk.img" | grep -q "sectors/track 18"'
check "create refuses to overwrite" '! fm create bootdisk >/dev/null 2>&1'
mkdir -p "${FLOPPY_ROOT}/files/game"
echo "hello floppy" > "${FLOPPY_ROOT}/files/README.TXT"
echo "loader" > "${FLOPPY_ROOT}/files/game/START.BAT"
check "add copies a file onto the image" \
  'fm add bootdisk "${FLOPPY_ROOT}/files/README.TXT" >/dev/null && fm inspect bootdisk | grep -q "README   TXT"'
check "add copies a folder onto the image" \
  'fm add bootdisk "${FLOPPY_ROOT}/files/game" >/dev/null && fm inspect bootdisk | grep -q "START    BAT"'
check "extract restores the injected file" \
  'fm extract bootdisk "${T}/extract" >/dev/null && grep -q "hello floppy" "${T}/extract/README.TXT"'
check "populate fills a new image from a folder" \
  'fm populate packed "${FLOPPY_ROOT}/files" >/dev/null && fm inspect packed | grep -q "README   TXT"'
check "list shows the images" 'fm list | grep -q bootdisk.img && fm list | grep -q packed.img'
check "inspect rejects a wrong-size file" \
  'dd if=/dev/zero of="${FLOPPY_ROOT}/images/short.img" bs=512 count=10 status=none && ! fm inspect short >/dev/null 2>&1'
rm -f "${FLOPPY_ROOT}/images/short.img"

echo "== FlashFloppy export"
check "native export copies images and writes CFG files" \
  'fm flashfloppy-export native >/dev/null && [ -f "${FLOPPY_ROOT}/flashfloppy/bootdisk.img" ] && [ -f "${FLOPPY_ROOT}/flashfloppy/FF.CFG" ] && [ -f "${FLOPPY_ROOT}/flashfloppy/IMG.CFG" ] && [ -f "${FLOPPY_ROOT}/flashfloppy/IMAGE_A.CFG" ]'
check "FF.CFG sets host and interface" \
  'grep -q "host = ibmpc" "${FLOPPY_ROOT}/flashfloppy/FF.CFG" && grep -q "interface = ibmpc" "${FLOPPY_ROOT}/flashfloppy/FF.CFG"'
check "IMG.CFG describes 1.44 MB geometry" \
  'grep -q "\[::1474560\]" "${FLOPPY_ROOT}/flashfloppy/IMG.CFG" && grep -q "secs = 18" "${FLOPPY_ROOT}/flashfloppy/IMG.CFG"'
check "indexed export writes DSKA slots and SLOTS.TXT" \
  'fm flashfloppy-export indexed >/dev/null && [ -f "${FLOPPY_ROOT}/flashfloppy/DSKA0000.IMG" ] && [ -f "${FLOPPY_ROOT}/flashfloppy/DSKA0001.IMG" ] && grep -q "DSKA0000.IMG" "${FLOPPY_ROOT}/flashfloppy/SLOTS.TXT"'
check "indexed export does not keep native names" \
  '[ ! -f "${FLOPPY_ROOT}/flashfloppy/bootdisk.img" ]'
check "flashfloppy-config rewrites the helpers" \
  'rm -f "${FLOPPY_ROOT}/flashfloppy/FF.CFG" && fm flashfloppy-config >/dev/null && [ -f "${FLOPPY_ROOT}/flashfloppy/FF.CFG" ]'

echo "== USB safety guards"
SYS_BLOCK="${T}/sys/block"
DEV_DIR="${T}/dev"
PROC_MOUNTS="${T}/mounts"
mkdir -p "${SYS_BLOCK}" "${DEV_DIR}" "${T}/sys/devices/pci0000:00/0000:00:14.0/usb1/1-1/host1/target1:0:0/1:0:0:0" \
         "${T}/sys/devices/pci0000:00/0000:00:1f.2/ata1/host0/target0:0:0/0:0:0:0" \
         "${T}/sys/devices/pci0000:00/0000:00:14.0/usb1/1-2/host2/target2:0:0/2:0:0:0"

mkdisk() {
  # mkdisk NAME REMOVABLE SECTORS DEVPATH
  local name="$1" rem="$2" sectors="$3" devpath="$4"
  mkdir -p "${SYS_BLOCK}/${name}"
  echo "${rem}" > "${SYS_BLOCK}/${name}/removable"
  echo "${sectors}" > "${SYS_BLOCK}/${name}/size"
  ln -sfn "${devpath}" "${SYS_BLOCK}/${name}/device"
}

# system disk: large, not removable, SATA, mounted at /
mkdisk sda 0 16777216 "${T}/sys/devices/pci0000:00/0000:00:1f.2/ata1/host0/target0:0:0/0:0:0:0"
dd if=/dev/zero of="${DEV_DIR}/sda" bs=512 count=16 status=none
# USB floppy: removable, 1.44 MB, USB path
mkdisk sdb 1 2880 "${T}/sys/devices/pci0000:00/0000:00:14.0/usb1/1-1/host1/target1:0:0/1:0:0:0"
dd if=/dev/zero of="${DEV_DIR}/sdb" bs=512 count=2880 status=none
mkfs.fat -F 12 -I -n USBFLOP "${DEV_DIR}/sdb" >/dev/null
# large USB stick: removable and USB, but far bigger than a floppy
mkdisk sdc 1 31250000 "${T}/sys/devices/pci0000:00/0000:00:14.0/usb1/1-2/host2/target2:0:0/2:0:0:0"
dd if=/dev/zero of="${DEV_DIR}/sdc" bs=512 count=16 status=none
# internal floppy-sized disk that is not USB and not removable
mkdisk sdd 0 2880 "${T}/sys/devices/pci0000:00/0000:00:1f.2/ata1/host0/target0:0:0/0:0:0:0"
dd if=/dev/zero of="${DEV_DIR}/sdd" bs=512 count=2880 status=none

cat > "${PROC_MOUNTS}" <<EOF
${DEV_DIR}/sda1 / ext4 rw 0 0
${DEV_DIR}/sda2 /boot ext4 rw 0 0
EOF

check "usb-list accepts the USB floppy" 'fm usb-list | grep -q "${DEV_DIR}/sdb"'
check "usb-list rejects the system disk" 'fm usb-list | grep "sda" | grep -q "system disk\|larger than a floppy\|not removable"'
check "usb-list rejects a large USB stick" 'fm usb-list | grep "sdc" | grep -q "larger than a floppy"'
check "usb-list rejects a non-USB floppy-sized disk" 'fm usb-list | grep "sdd" | grep -q "not removable\|not a USB device"'
check "usb-write refuses the system disk even with --yes" \
  '! fm usb-write sda bootdisk --yes >/dev/null 2>&1'
check "usb-write refuses a large USB stick even with --yes" \
  '! fm usb-write sdc bootdisk --yes >/dev/null 2>&1'
check "usb-write refuses a non-USB disk even with --yes" \
  '! fm usb-write sdd bootdisk --yes >/dev/null 2>&1'
check "usb-write refuses nvme names" '! fm usb-write nvme0n1 bootdisk --yes >/dev/null 2>&1'
check "usb-write without confirmation does not write" \
  '! fm usb-write sdb bootdisk </dev/null >/dev/null 2>&1 && ! grep -q GAMES "${DEV_DIR}/sdb"'
check "usb-write --yes writes the image to the USB floppy" \
  'fm usb-write sdb bootdisk --yes >/dev/null && cmp -s "${FLOPPY_ROOT}/images/bootdisk.img" "${DEV_DIR}/sdb"'
check "usb-read dumps the USB floppy to an image" \
  'fm usb-read sdb fromusb >/dev/null && cmp -s "${DEV_DIR}/sdb" "${FLOPPY_ROOT}/images/fromusb.img"'
check "usb-put refuses the system disk" \
  '! fm usb-put sda "${FLOPPY_ROOT}/files/README.TXT" --yes >/dev/null 2>&1'
check "usb-get reads files from the USB floppy" \
  'fm usb-get sdb "${T}/usbget" >/dev/null && grep -q "hello floppy" "${T}/usbget/README.TXT"'
check "usb-mount refuses the system disk" '! fm usb-mount sda --yes >/dev/null 2>&1'
check "usb-mount without confirmation does not mount" \
  '! fm usb-mount sdb </dev/null >/dev/null 2>&1'
check "a mounted USB floppy is not overwritten" \
  'echo "${DEV_DIR}/sdb /mnt/retronas-floppy vfat rw 0 0" >> "${PROC_MOUNTS}" && ! fm usb-write sdb packed --yes >/dev/null 2>&1'
cp "${DEV_DIR}/sdb" "${T}/sdb.before-put"
check "usb-put refuses a mounted USB floppy" \
  '! fm usb-put sdb "${FLOPPY_ROOT}/files/README.TXT" --yes >/dev/null 2>&1 && cmp -s "${T}/sdb.before-put" "${DEV_DIR}/sdb"'
check "usb-mount refuses an already mounted USB floppy" \
  '! fm usb-mount sdb --yes >/dev/null 2>&1'

echo "== playbook, menu, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "installer lists every template it uses" \
  'for f in floppy-manager.sh floppy-manager.conf floppy-FF.CFG floppy-IMG.CFG; do grep -q "name: \"$f\"" "${PLAY}" && [ -f "${TPL}/$f.j2" ] || exit 1; done'
check "installer uses mtools and dosfstools" 'grep -q mtools "${PLAY}" && grep -q dosfstools "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_floppy_manager.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

cat > "${T}/menu.py" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = lambda n: json.load(open("%s/config/menu/%s.json" % (repo, n)))["menu"]
items = menu("install")["items"]
ix = [i["index"] for i in items]
assert len(ix) == len(set(ix)), "duplicate install index"
entry = [i for i in items if i["id"] == "floppy_manager"]
assert len(entry) == 1 and entry[0]["index"] == "104" and entry[0]["type"] == "dialog"
assert entry[0]["command"] == "floppy_manager"
assert os.path.exists(repo + "/ansible/install_floppy_manager.yml")
sub = menu("floppy_manager")
assert sub["id"] == "floppy_manager"
six = [i["index"] for i in sub["items"]]
assert six == sorted(set(six)), six
assert sub["items"][0]["command"] == "EXIT_OK"
keys = {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}
known = {
    "status", "create", "list", "inspect", "add", "extract", "populate",
    "flashfloppy-export", "flashfloppy-config",
    "usb-list", "usb-read", "usb-write", "usb-put", "usb-get", "usb-mount", "usb-umount",
}
for i in sub["items"]:
    assert set(i) == keys, i
    if i["type"] == "install":
        assert i["command"] == "floppy_manager"
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "floppy-manager", i
        assert "." not in i["command"]
        assert i["args"].split()[0] in known, i
        assert i["args"].endswith(" pause"), i
        assert os.path.exists(repo + "/ansible/templates/install_floppy_manager/floppy-manager.sh.j2")
print("menu ok")
PY
check "menu JSON: install index 104, script commands, unique indexes" '"${PYTHON}" "${T}/menu.py" "${REPO}"'
check "documented in the README" \
  'grep -q "^## Optional: Floppy Disk Manager" "${REPO}/README.md" && grep -q "floppy/flashfloppy" "${REPO}/README.md" && ! awk "/^## Optional: Floppy Disk Manager/{f=1;next} /^## /{f=0} f" "${REPO}/README.md" | grep -q "Samba share"'
check "defaults mention the floppy path" 'grep -q retronas_floppy_path "${REPO}/ansible/retronas_vars.yml.default"'

echo "== regression: failed create and installer tool check"
check "installer does not pass the shell builtin command -v to ansible.builtin.command"   '! grep -Eq "ansible\.builtin\.command:[[:space:]]*"?command -v" "${PLAY}" && grep -Eq "ansible\.builtin\.shell:[[:space:]]*"?command -v" "${PLAY}"'
RO="${T}/readonly-floppy"
mkdir -p "${RO}/images" "${RO}/files" "${RO}/flashfloppy"
chmod a-w "${RO}/images"
if [ "$(id -u)" -eq 0 ]
then
  skip "non-writable create check needs a non-root user"
else
  check "create in a non-writable folder exits non-zero and does not print Created"     'out="$(FLOPPY_CONF="${RN_ROOT}/etc/floppy-manager.conf" FLOPPY_IMAGES="${RO}/images" FLOPPY_ETC="${RN_ROOT}/etc" bash "${HELPER}" create denied 2>&1)"; rc=$?; [ "${rc}" -ne 0 ] && ! printf "%s" "${out}" | grep -q "Created" && [ ! -e "${RO}/images/denied.img" ]'
fi
chmod u+w "${RO}/images"

echo
echo "FLOPPY MANAGER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
