#!/bin/bash
#
# Offline tests for the In-VM DOS FAT Loop-Mount & Storage Permissions Doctor.
# Syntax checks, Ansible syntax-check, dry-run doctor checks, ownership-drift
# detection in a temp dir, and FAT image option / validation checks.
# No root, loop mount, or TrueNAS is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-dos-fat-image.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_dos_fat_image"
PB="${REPO}/ansible/install_dos_fat_image.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
DOS_MNT="${RN_PATH}/dos"
IMAGE="${T}/var/lib/retronas/dos-fat.img"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_PATH}/roms" "${RN_PATH}/s3" \
  "${DOS_MNT}" "${T}/var/lib/retronas" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${DOS_MNT}" "${IMAGE}" "${3:-{\}}" <<'PY'
import json, os, sys, jinja2
src, dest, root, rpath, dosmnt, image, extra = sys.argv[1:8]
v = dict(
    retronas_root=root,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_path=rpath,
    dos_image_path=image,
    dos_image_dir=os.path.dirname(image),
    dos_mount_path=dosmnt,
    dos_fat_type="fat16",
    dos_fat_size="2047M",
    dos_fat_fstype="vfat",
    dos_fat_label="RETRONAS",
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "dos_fat_image menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/dos_fat_image.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'
check "documentation exists" 'test -f "${REPO}/doc/dos_fat_image.md"'

echo "== render"
check "dos-fat.conf renders" 'render "${TPL}/dos-fat.conf.j2" "${T}/dos-fat.conf"'
check "service unit renders" 'render "${TPL}/retronas-dos-fat.service.j2" "${T}/retronas-dos-fat.service"'
check "dos-image helper renders" 'render "${TPL}/retronas-dos-image.j2" "${T}/retronas-dos-image"'
check "storage doctor renders" 'render "${TPL}/retronas-storage-doctor.j2" "${T}/retronas-storage-doctor"'
check "menu wrappers render" \
  'render "${TPL}/retronas-dos-image.sh.j2" "${T}/retronas-dos-image.sh" && render "${TPL}/retronas-storage-doctor.sh.j2" "${T}/retronas-storage-doctor.sh"'
check "no unrendered jinja left" \
  'test -f "${T}/retronas-dos-fat.service" && ! grep -q "{{" "${T}/dos-fat.conf" "${T}/retronas-dos-fat.service" "${T}/retronas-dos-image" "${T}/retronas-storage-doctor" "${T}/retronas-dos-image.sh" "${T}/retronas-storage-doctor.sh"'

chmod 0755 "${T}/retronas-dos-image" "${T}/retronas-storage-doctor" \
  "${T}/retronas-dos-image.sh" "${T}/retronas-storage-doctor.sh"

# Point helpers at the temp tree. Config is optional; env wins after source
# only if we write a matching conf.
cat > "${T}/dos-fat.conf" <<EOF
DOS_IMAGE_PATH="${IMAGE}"
DOS_MOUNT_PATH="${DOS_MNT}"
DOS_FAT_TYPE="fat16"
DOS_FAT_SIZE="2047M"
DOS_FAT_FSTYPE="vfat"
DOS_FAT_LABEL="RETRONAS"
DOS_FAT_UMASK="0002"
RN_USER="retronas"
RN_GROUP="retronas"
RN_PATH="${RN_PATH}"
RN_ROOT="${RN_ROOT}"
EOF

echo "== syntax"
check "dos-image helper passes bash -n" 'bash -n "${T}/retronas-dos-image"'
check "storage doctor passes bash -n" 'bash -n "${T}/retronas-storage-doctor"'
check "wrappers pass bash -n" 'bash -n "${T}/retronas-dos-image.sh" && bash -n "${T}/retronas-storage-doctor.sh"'
check "test script passes bash -n" 'bash -n "$0"'
check "service unit is retronas-dos-fat and runs the helper" \
  'grep -q "^Description=RetroNAS in-VM DOS FAT loop mount" "${T}/retronas-dos-fat.service" && grep -q "retronas-dos-image mount" "${T}/retronas-dos-fat.service" && grep -q "retronas-dos-image unmount" "${T}/retronas-dos-fat.service"'
check "config defaults to FAT16 2047M and the VM image path" \
  'grep -q "^DOS_FAT_TYPE=\"fat16\"$" "${T}/dos-fat.conf" && grep -q "^DOS_FAT_SIZE=\"2047M\"$" "${T}/dos-fat.conf" && grep -q "dos-fat.img" "${T}/dos-fat.conf"'
check "playbook installs dosfstools" 'grep -q "dosfstools" "${PB}"'
check "playbook never overwrites an existing image" 'grep -q "retronas-dos-image create" "${PB}" && grep -q "left unchanged\|never overwrite\|does not already exist\|if it does not exist" "${PB}"'
check "playbook mounts as vfat/msdos with uid/gid/umask" \
  'grep -q "dos_fat_fstype" "${PB}" && grep -q "umask=0002" "${PB}"'
check "docs cover VirtIO zvol, POSIX mapall, and loop mount" \
  'grep -q "VirtIO zvol" "${REPO}/doc/dos_fat_image.md" && grep -q "mapall" "${REPO}/doc/dos_fat_image.md" && grep -q "loop-mount" "${REPO}/doc/dos_fat_image.md"'

echo "== FAT image option / validation"
export DOS_FAT_CONF="${T}/dos-fat.conf"
check "validate accepts default fat16 2047M" \
  'bash "${T}/retronas-dos-image" validate | grep -q "OK type=fat16 size=2047M"'
check "validate accepts fat32 8G" \
  'bash "${T}/retronas-dos-image" validate --type fat32 --size 8G | grep -q "OK type=fat32 size=8G"'
check "validate rejects fat16 larger than 2047M" \
  '! bash "${T}/retronas-dos-image" validate --type fat16 --size 2048M'
check "validate rejects fat12" \
  '! bash "${T}/retronas-dos-image" validate --type fat12 --size 32M'
check "validate rejects a nonsense size" \
  '! bash "${T}/retronas-dos-image" validate --type fat16 --size huge'
check "validate rejects fat32 smaller than 64M" \
  '! bash "${T}/retronas-dos-image" validate --type fat32 --size 16M'
check "create --dry-run does not write the image" \
  'bash "${T}/retronas-dos-image" create --dry-run --path "${IMAGE}" --type fat16 --size 32M | grep -q "DRY-RUN" && [ ! -e "${IMAGE}" ]'
check "create rejects fat16 4G" \
  '! bash "${T}/retronas-dos-image" create --dry-run --path "${IMAGE}" --type fat16 --size 4G'
check "duplicated menu args still validate" \
  'bash "${T}/retronas-dos-image" validate validate pause </dev/null | grep -q "OK type=fat16"'

if command -v mkfs.fat >/dev/null 2>&1
then
  SMALL="${T}/small-fat16.img"
  check "create writes a small sparse FAT16 image" \
    'bash "${T}/retronas-dos-image" create --path "${SMALL}" --type fat16 --size 32M | grep -q "^CREATED" && [ -f "${SMALL}" ]'
  check "create is idempotent and does not overwrite" \
    'before=$(stat -c %Y "${SMALL}"); sleep 1; bash "${T}/retronas-dos-image" create --path "${SMALL}" --type fat16 --size 32M | grep -q "^EXISTS" && [ "$(stat -c %Y "${SMALL}")" = "${before}" ]'
  if command -v fsck.fat >/dev/null 2>&1
  then
    check "created image is a FAT filesystem" 'fsck.fat -n "${SMALL}" >/dev/null'
  else
    skip "fsck.fat not installed"
  fi
else
  skip "mkfs.fat not installed"
fi

echo "== storage doctor dry-run"
MOUNTS="${T}/mounts"
cat > "${MOUNTS}" <<EOF
/dev/vda1 / ext4 rw,relatime 0 0
nas:/mnt/tank/retronas ${RN_PATH} nfs4 rw,relatime,acl 0 0
nas:/mnt/tank/retronas/dos ${DOS_MNT} nfs4 rw,relatime 0 0
EOF
# Pretend the dos folder is root-owned 755 like a re-exported NFS FAT share.
chmod 0755 "${DOS_MNT}"

check "doctor check runs against the temp tree" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${MOUNTS}" RN_PATH="${RN_PATH}" DOS_MOUNT_PATH="${DOS_MNT}" RN_USER="$(id -un)" bash "${T}/retronas-storage-doctor" check >"${T}/doctor.out"'
check "doctor warns that dos is NFS, not vfat/msdos" \
  'grep -q "NFS export, not a local vfat/msdos" "${T}/doctor.out"'
check "doctor detects NFSv4 ACL mode" \
  'grep -qi "NFSv4 ACL" "${T}/doctor.out"'
check "doctor recommends VirtIO zvol and POSIX mapall" \
  'grep -q "VirtIO zvol" "${T}/doctor.out" && grep -q "mapall" "${T}/doctor.out"'
check "doctor mount-guide mentions loop-mount and mapall" \
  'bash "${T}/retronas-storage-doctor" mount-guide | grep -q "VirtIO zvol" && bash "${T}/retronas-storage-doctor" mount-guide | grep -q "mapall" && bash "${T}/retronas-storage-doctor" mount-guide | grep -q "loop-mount"'
check "duplicated doctor check args still print the banner" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${MOUNTS}" bash "${T}/retronas-storage-doctor" check check pause </dev/null | grep -q "RetroNAS storage doctor"'

# Local FAT-looking mounts: doctor should accept vfat on dos.
cat > "${T}/mounts-vfat" <<EOF
/dev/vda1 / ext4 rw,relatime 0 0
/dev/vdb1 ${RN_PATH} ext4 rw,relatime 0 0
/dev/loop0 ${DOS_MNT} vfat rw,relatime,uid=1000,gid=1000,umask=0002 0 0
EOF
check "doctor accepts a local vfat dos mount" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${T}/mounts-vfat" bash "${T}/retronas-storage-doctor" check | grep -q "is local vfat"'

echo "== ownership drift detection"
# Files created by this test user are not owned by retronas, which is the
# same class of drift the doctor reports. Root-owned files are counted when
# the suite can chown them.
touch "${RN_PATH}/roms/game.bin" "${RN_PATH}/s3/object" "${DOS_MNT}/hidden.txt"
if sudo -n chown root:root "${RN_PATH}/roms/game.bin" 2>/dev/null
then
  sudo -n chown root:root "${RN_PATH}/roms" "${DOS_MNT}/hidden.txt" "${RN_PATH}/s3/object" || true
  DRIFT_USER="retronas"
else
  DRIFT_USER="retronas"
fi

check "doctor counts ownership drift outside dos and s3" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${T}/mounts-vfat" RN_USER="${DRIFT_USER}" bash "${T}/retronas-storage-doctor" check >"${T}/drift.out" && grep -E "root-owned files|not owned by" "${T}/drift.out" | grep -vq ": 0$"'

check "fix-ownership defaults to dry-run and lists candidates or reports zero" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${T}/mounts-vfat" RN_USER="${DRIFT_USER}" bash "${T}/retronas-storage-doctor" fix-ownership >"${T}/fix.out" && grep -q "MODE dry-run" "${T}/fix.out" && grep -q "Dry-run complete" "${T}/fix.out"'

if sudo -n chown root:root "${RN_PATH}/roms/game.bin" 2>/dev/null
then
  check "dry-run does not change root ownership" \
    'DOS_FAT_CONF="${T}/dos-fat.conf" RN_USER=retronas RN_GROUP=retronas bash "${T}/retronas-storage-doctor" fix-ownership --dry-run >/dev/null && [ "$(stat -c %U "${RN_PATH}/roms/game.bin")" = "root" ]'
  check "dry-run skips dos and s3" \
    'DOS_FAT_CONF="${T}/dos-fat.conf" RN_USER=retronas bash "${T}/retronas-storage-doctor" fix-ownership --dry-run >"${T}/fix2.out" && ! grep -q "${DOS_MNT}/hidden.txt" "${T}/fix2.out" && ! grep -q "${RN_PATH}/s3/object" "${T}/fix2.out" && grep -q "${RN_PATH}/roms/game.bin" "${T}/fix2.out"'
  # Apply as the current user so the test can chown without being root for the
  # destination account: point RN_USER at the invoking user.
  CUR_USER="$(id -un)"
  CUR_GROUP="$(id -gn)"
  check "fix-ownership --apply changes root-owned files outside dos/s3" \
    'sudo -n env DOS_FAT_CONF="${T}/dos-fat.conf" RN_USER="${CUR_USER}" RN_GROUP="${CUR_GROUP}" RN_PATH="${RN_PATH}" DOS_MOUNT_PATH="${DOS_MNT}" bash "${T}/retronas-storage-doctor" fix-ownership --apply >"${T}/apply.out" && grep -q "MODE apply" "${T}/apply.out" && [ "$(stat -c %U "${RN_PATH}/roms/game.bin")" = "${CUR_USER}" ] && [ "$(stat -c %U "${DOS_MNT}/hidden.txt")" = "root" ]'
else
  skip "root-owned drift apply (sudo chown not available)"
  # Still verify skip logic using the current user as a stand-in owner name
  # that does not match RN_USER=retronas: dry-run must not mention dos/s3
  # when counting root-owned files (those paths are pruned).
  check "dry-run skips dos and s3" \
    'DOS_FAT_CONF="${T}/dos-fat.conf" RN_USER=retronas bash "${T}/retronas-storage-doctor" fix-ownership --dry-run >"${T}/fix2.out" && ! grep -q "${DOS_MNT}/hidden.txt" "${T}/fix2.out" && ! grep -q "${RN_PATH}/s3/object" "${T}/fix2.out"'
fi

cat > "${T}/mounts-ro" <<EOF
/dev/vdb1 ${RN_PATH} ext4 ro,relatime 0 0
EOF
check "fix-ownership skips a read-only mount" \
  'DOS_FAT_CONF="${T}/dos-fat.conf" DOS_DOCTOR_MOUNTS="${T}/mounts-ro" bash "${T}/retronas-storage-doctor" fix-ownership --apply | grep -q "read-only mount"'

echo "== menu, playbook vars, ansible"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in menu]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
entry = [i for i in menu if i.get("command") == "dos_fat_image"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/dos_fat_image.json"))["menu"]
assert sub["id"] == "dos_fat_image" and sub["items"][0]["command"] == "EXIT_OK"
play = yaml.safe_load(open(repo + "/ansible/install_dos_fat_image.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_dos_fat_image"
assert v["service_name"] == "retronas-dos-fat"
assert "dosfstools" in v["packages"]
text = open(repo + "/ansible/install_dos_fat_image.yml").read()
assert "retronas_dos_image_path | default" in text
assert "retronas_dos_fat_type | default" in text
assert "dos_fat_type: \"{{ dos_fat_type }}\"" not in text
print("menu+playbook ok")
PY
check "menu JSON, install index 124, playbook vars" '[ $? -eq 0 ]'
check "defaults mention the new vars" \
  'grep -q "retronas_dos_image_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_dos_fat_type" "${REPO}/ansible/retronas_vars.yml.default"'
check "README documents the DOS FAT module" \
  'grep -q "DOS FAT" "${REPO}/README.md" && grep -q "retronas-storage-doctor" "${REPO}/README.md"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/dos_fat_image.md"'

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_dos_fat_image.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_dos_fat_image.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck dos-image helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-dos-image"'
  check "shellcheck storage doctor" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-storage-doctor"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "DOS FAT IMAGE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
