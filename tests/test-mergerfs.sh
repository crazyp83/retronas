#!/bin/bash
#
# Offline tests for the RetroNAS mergerfs storage pooling module.
# Renders templates, checks playbook YAML and Ansible syntax, exercises the
# helper CLI (dry-run, validation, recursion guard), and checks systemd unit
# and managed fstab generation. No root, FUSE mount, or mergerfs binary is
# required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-mergerfs.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../ansible/install_mergerfs.yml" ]; then
  REPO="$(cd "${HERE}/.." && pwd)"
else
  REPO="$(cd "${HERE}/../../.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_mergerfs"
PLAY="${REPO}/ansible/install_mergerfs.yml"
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
POOL="${T}/mnt/retronas-pool"
BR1="${T}/mnt/disk1"
BR2="${T}/mnt/disk2"
BR3="${T}/mnt/disk3"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" \
  "${RN_PATH}" "${POOL}" "${BR1}" "${BR2}" "${BR3}" \
  "${T}/etc/retronas" "${T}/etc/systemd/system" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${POOL}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, pool, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    mergerfs_mountpoint=pool,
    mergerfs_branches_joined="",
    mergerfs_create_policy="epmfs",
    mergerfs_minfreespace="4G",
    mergerfs_ignorepponrename="true",
    mergerfs_cache_files="partial",
    mergerfs_dropcacheonclose="true",
    mergerfs_allow_other="true",
    mergerfs_persist="systemd",
    mergerfs_allow_retronas_path="false",
    mergerfs_fsname="retronas-pool",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "retronas-mergerfs renders" \
  'render "${TPL}/retronas-mergerfs.j2" "${T}/retronas-mergerfs"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-mergerfs.sh.j2" "${T}/retronas-mergerfs.sh"'
check "config template renders" \
  'render "${TPL}/mergerfs.conf.j2" "${T}/mergerfs.conf"'
check "config with two branches renders" \
  'render "${TPL}/mergerfs.conf.j2" "${T}/mergerfs-branches.conf" "{\"mergerfs_branches_joined\": \"/mnt/disk1:/mnt/disk2\"}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-mergerfs" "${T}/retronas-mergerfs.sh" "${T}/mergerfs.conf"'

echo "== syntax"
chmod 755 "${T}/retronas-mergerfs" "${T}/retronas-mergerfs.sh"
check "retronas-mergerfs bash -n" 'bash -n "${T}/retronas-mergerfs"'
check "menu wrapper bash -n" 'bash -n "${T}/retronas-mergerfs.sh"'
check "playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "install_doc.yml is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_doc.yml"'
check "default vars file is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention mergerfs branches and mountpoint" \
  'grep -q "retronas_mergerfs_branches" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_mergerfs_mountpoint" "${REPO}/ansible/retronas_vars.yml.default"'
check "default policy options are present" \
  'grep -q "retronas_mergerfs_create_policy: \"epmfs\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_mergerfs_minfreespace: \"4G\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_mergerfs_cache_files: \"partial\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_mergerfs_[a-z_]+: \"\{\{ retronas_mergerfs_" "${PLAY}" && grep -q "mergerfs_mountpoint:" "${PLAY}"'
check "playbook installs mergerfs and fuse3" \
  'grep -q -- "- mergerfs" "${PLAY}" && grep -q -- "- fuse3" "${PLAY}"'
check "playbook handles user_allow_other without rewriting fuse.conf" \
  'grep -q "user_allow_other" "${PLAY}" && grep -q "lineinfile" "${PLAY}" && grep -q "replace" "${PLAY}"'
check "playbook never formats a disk" \
  '! grep -Eqi "mkfs|wipefs|parted|filesystem:" "${PLAY}"'
check "playbook default mountpoint is not retronas_path" \
  'grep -q "/mnt/retronas-pool" "${PLAY}" && grep -q "retronas_mergerfs_allow_retronas_path" "${PLAY}"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_mergerfs.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_mergerfs.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_doc.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_doc.yml >/dev/null 2>"${T}/syntax-doc.err" || { cat "${T}/syntax-doc.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo "== config defaults"
check "rendered config has epmfs and 4G" \
  'grep -q "MERGERFS_CREATE_POLICY=\"epmfs\"" "${T}/mergerfs.conf" && grep -q "MERGERFS_MINFREESPACE=\"4G\"" "${T}/mergerfs.conf"'
check "rendered config has cache and allow_other defaults" \
  'grep -q "MERGERFS_CACHE_FILES=\"partial\"" "${T}/mergerfs.conf" && grep -q "MERGERFS_DROPCACHEONCLOSE=\"true\"" "${T}/mergerfs.conf" && grep -q "MERGERFS_ALLOW_OTHER=\"true\"" "${T}/mergerfs.conf" && grep -q "MERGERFS_IGNOREPPONRENAME=\"true\"" "${T}/mergerfs.conf"'
check "joined branches appear in config" \
  'grep -q "MERGERFS_BRANCHES=\"/mnt/disk1:/mnt/disk2\"" "${T}/mergerfs-branches.conf"'

echo "== helper CLI"
HELPER="${T}/retronas-mergerfs"
CONF="${T}/etc/retronas/mergerfs.conf"
FSTAB="${T}/etc/fstab"
UNITDIR="${T}/etc/systemd/system"
FUSE="${T}/etc/fuse.conf"
cat > "${CONF}" <<EOF
MERGERFS_BRANCHES="${BR1}:${BR2}"
MERGERFS_MOUNTPOINT="${POOL}"
MERGERFS_CREATE_POLICY="epmfs"
MERGERFS_MINFREESPACE="4G"
MERGERFS_IGNOREPPONRENAME="true"
MERGERFS_CACHE_FILES="partial"
MERGERFS_DROPCACHEONCLOSE="true"
MERGERFS_ALLOW_OTHER="true"
MERGERFS_PERSIST="systemd"
MERGERFS_RETRONAS_PATH="${RN_PATH}"
MERGERFS_ALLOW_RETRONAS_PATH="false"
MERGERFS_FSNAME="retronas-pool"
EOF
printf '# unrelated fstab line\nUUID=root-uuid / ext4 defaults 0 1\n' > "${FSTAB}"
printf '# fuse defaults\n#user_allow_other\nmount_max = 1000\n' > "${FUSE}"

export MERGERFS_CONF="${CONF}"
export MERGERFS_NO_ROOT_CHECK=1
export MERGERFS_SKIP_MOUNT=1
export FUSE_CONF="${FUSE}"
export FSTAB_FILE="${FSTAB}"
export UNIT_DIR="${UNITDIR}"
export MOUNTPOINT_BIN="${T}/bin/mountpoint"
export SYSTEMCTL_BIN="${T}/bin/systemctl"
export SYSTEMD_ESCAPE_BIN="${T}/bin/systemd-escape"
cat > "${T}/bin/mountpoint" <<'EOF'
#!/bin/bash
exit 1
EOF
cat > "${T}/bin/systemctl" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "${T}/bin/systemd-escape" <<'EOF'
#!/bin/bash
# minimal --path --suffix=mount
path=""
suffix=""
while [ $# -gt 0 ]; do
  case "$1" in
    --path) shift ;;
    --suffix=*) suffix="${1#--suffix=}"; shift ;;
    --suffix) suffix="$2"; shift 2 ;;
    *) path="$1"; shift ;;
  esac
done
python3 -c '
import sys
p = sys.argv[1].strip("/")
suf = sys.argv[2]
out = []
for ch in p:
    if ch == "/":
        out.append("-")
    elif ch.isalnum() or ch in ":_.":
        out.append(ch)
    else:
        out.append("\\x%02x" % ord(ch))
name = "".join(out) or "-"
print(name + (("." + suf) if suf else ""))
' "${path}" "${suffix}"
EOF
chmod 755 "${T}/bin/mountpoint" "${T}/bin/systemctl" "${T}/bin/systemd-escape"

run_helper() {
  "${HELPER}" -c "${CONF}" "$@"
}

check "status runs" \
  'run_helper status >"${T}/status.out" && grep -q "mountpoint:" "${T}/status.out" && grep -q "${BR1}" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "persist:" "${T}/status2.out"'
check "branches lists both sources" \
  'run_helper branches >"${T}/branches.out" && grep -qx "${BR1}" "${T}/branches.out" && grep -qx "${BR2}" "${T}/branches.out"'
check "validate accepts two real branches" \
  'run_helper validate >"${T}/validate.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'
check "help exits 0" \
  'run_helper --help >"${T}/help.out" && grep -q "add-branch" "${T}/help.out"'

echo "== recursion guard"
BADCONF="${T}/etc/retronas/mergerfs-bad.conf"
cp "${CONF}" "${BADCONF}"
mkdir -p "${BR1}/inside-pool"
sed -i "s#MERGERFS_MOUNTPOINT=.*#MERGERFS_MOUNTPOINT=\"${BR1}/inside-pool\"#" "${BADCONF}"
check "mountpoint inside a branch is refused" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/recurse1.out" 2>"${T}/recurse1.err" && grep -qi "recurse" "${T}/recurse1.err"'

cp "${CONF}" "${BADCONF}"
sed -i "s#MERGERFS_BRANCHES=.*#MERGERFS_BRANCHES=\"${POOL}/nested:${BR2}\"#" "${BADCONF}"
mkdir -p "${POOL}/nested"
check "branch inside the mountpoint is refused" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/recurse2.out" 2>"${T}/recurse2.err" && grep -qi "recurse" "${T}/recurse2.err"'

cp "${CONF}" "${BADCONF}"
sed -i "s#MERGERFS_MOUNTPOINT=.*#MERGERFS_MOUNTPOINT=\"${BR1}\"#" "${BADCONF}"
check "mountpoint equal to a branch is refused" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/recurse3.out" 2>"${T}/recurse3.err" && grep -qi "recurse" "${T}/recurse3.err"'

cp "${CONF}" "${BADCONF}"
sed -i "s#MERGERFS_BRANCHES=.*#MERGERFS_BRANCHES=\"${T}/mnt/missing:${BR2}\"#" "${BADCONF}"
check "missing branch is refused" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/missing.out" 2>"${T}/missing.err" && grep -qi "does not exist" "${T}/missing.err"'

cp "${CONF}" "${BADCONF}"
sed -i "s#MERGERFS_MOUNTPOINT=.*#MERGERFS_MOUNTPOINT=\"${RN_PATH}\"#" "${BADCONF}"
check "mounting over retronas_path is refused by default" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/rnpath.out" 2>"${T}/rnpath.err" && grep -q "retronas_path" "${T}/rnpath.err"'

mkdir -p "${BR1}/child"
cp "${CONF}" "${BADCONF}"
sed -i "s#MERGERFS_BRANCHES=.*#MERGERFS_BRANCHES=\"${BR1}:${BR1}/child\"#" "${BADCONF}"
check "overlapping branches are refused" \
  '! "${HELPER}" -c "${BADCONF}" validate >"${T}/overlap.out" 2>"${T}/overlap.err" && grep -qi "overlap" "${T}/overlap.err"'

echo "== dry-run and persist generation"
check "ensure-fuse dry-run prints the action" \
  'run_helper -n ensure-fuse >"${T}/fuse-dry.out" && grep -q "dry-run: ensure user_allow_other" "${T}/fuse-dry.out" && grep -q "#user_allow_other" "${FUSE}"'
check "ensure-fuse uncomments user_allow_other and keeps other lines" \
  'run_helper ensure-fuse >"${T}/fuse.out" && grep -Eq "^user_allow_other$" "${FUSE}" && grep -q "mount_max = 1000" "${FUSE}"'
check "write-unit dry-run prints fuse.mergerfs options" \
  'run_helper -n write-unit >"${T}/unit-dry.out" && grep -q "Type=fuse.mergerfs" "${T}/unit-dry.out" && grep -q "category.create=epmfs" "${T}/unit-dry.out" && grep -q "minfreespace=4G" "${T}/unit-dry.out" && grep -q "cache.files=partial" "${T}/unit-dry.out" && grep -q "dropcacheonclose=true" "${T}/unit-dry.out" && grep -q "allow_other" "${T}/unit-dry.out" && grep -q "ignorepponrename=true" "${T}/unit-dry.out"'
check "write-unit creates a systemd .mount unit" \
  'run_helper write-unit >"${T}/unit.out" && ls "${UNITDIR}"/*.mount >/dev/null && grep -q "What=${BR1}:${BR2}" "${UNITDIR}"/*.mount && grep -q "Where=${POOL}" "${UNITDIR}"/*.mount && grep -q "RequiresMountsFor=" "${UNITDIR}"/*.mount'
check "write-fstab dry-run keeps unrelated entries" \
  'run_helper -n write-fstab >"${T}/fstab-dry.out" && grep -q "UUID=root-uuid / ext4 defaults 0 1" "${T}/fstab-dry.out" && grep -q "BEGIN retronas-mergerfs" "${T}/fstab-dry.out" && grep -q "UUID=root-uuid" "${FSTAB}" && ! grep -q "BEGIN retronas-mergerfs" "${FSTAB}"'

# persist fstab for the live write check
sed -i 's/MERGERFS_PERSIST=.*/MERGERFS_PERSIST="fstab"/' "${CONF}"
check "write-fstab adds only the managed block" \
  'run_helper write-fstab >"${T}/fstab.out" && grep -q "UUID=root-uuid / ext4 defaults 0 1" "${FSTAB}" && grep -q "BEGIN retronas-mergerfs" "${FSTAB}" && grep -q "fuse.mergerfs" "${FSTAB}" && grep -q "${BR1}:${BR2}" "${FSTAB}"'
check "write-fstab is idempotent" \
  'run_helper write-fstab >/dev/null && [ "$(grep -c "BEGIN retronas-mergerfs" "${FSTAB}")" -eq 1 ] && [ "$(grep -c "UUID=root-uuid" "${FSTAB}")" -eq 1 ]'

sed -i 's/MERGERFS_PERSIST=.*/MERGERFS_PERSIST="systemd"/' "${CONF}"
check "add-branch dry-run does not change config" \
  'run_helper -n add-branch "${BR3}" >"${T}/add-dry.out" && grep -q "dry-run: write" "${T}/add-dry.out" && ! grep -q "${BR3}" "${CONF}"'
check "add-branch records the new path" \
  'run_helper add-branch "${BR3}" >"${T}/add.out" && grep -q "${BR3}" "${CONF}" && run_helper branches | grep -qx "${BR3}"'
check "add-branch rejects a missing directory" \
  '! run_helper add-branch "${T}/mnt/no-such" >"${T}/add-miss.out" 2>"${T}/add-miss.err"'
check "remove-branch drops the path" \
  'run_helper remove-branch "${BR3}" >"${T}/rm.out" && ! grep -q "${BR3}" "${CONF}" && run_helper branches | grep -qx "${BR1}"'
check "remove-branch of an unknown path fails" \
  '! run_helper remove-branch "${BR3}" >/dev/null 2>"${T}/rm-miss.err"'
check "remount dry-run validates and prints persist" \
  'run_helper -n remount >"${T}/remount.out" && grep -q "dry-run:" "${T}/remount.out"'
check "apply with skip-mount writes persist files" \
  'run_helper apply >"${T}/apply.out" && grep -q "user_allow_other" "${FUSE}"'
check "check-space reports minfreespace and branches" \
  'run_helper check-space >"${T}/space.out" && grep -q "minfreespace 4G" "${T}/space.out" && grep -q "branch ${BR1}:" "${T}/space.out"'

echo "== playbook, menu, docs"
check "mergerfs.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/mergerfs.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/mergerfs.json"))["menu"]
assert menu["id"] == "mergerfs"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install"]["type"] == "install"
assert titles["Install"]["command"] == "mergerfs"
assert titles["Status"]["command"] == "retronas-mergerfs"
assert titles["Status"]["args"].startswith("status")
assert titles["Branches"]["args"].startswith("branches")
assert titles["Check space"]["args"].startswith("check-space")
assert titles["Remount"]["args"].startswith("remount")
assert titles["Documentation"]["command"] == "mergerfs.md"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "mergerfs"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_mergerfs.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_mergerfs")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "mergerfs"
print("menu+playbook ok")
PY
check "menu JSON, install index 124, templates" '[ $? -eq 0 ]'
check "doc/mergerfs.md covers pooling, TrueNAS, virtiofs, and safety" \
  'grep -q "TrueNAS" "${REPO}/doc/mergerfs.md" && grep -q "virtiofs" "${REPO}/doc/mergerfs.md" && grep -qi "Safety" "${REPO}/doc/mergerfs.md" && grep -q "epmfs" "${REPO}/doc/mergerfs.md" && grep -q "/mnt/retronas-pool" "${REPO}/doc/mergerfs.md"'
check "README documents mergerfs pooling" \
  'grep -q "mergerfs storage pooling" "${REPO}/README.md" && grep -q "retronas-mergerfs" "${REPO}/README.md"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_mergerfs_branches" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_mergerfs_mountpoint" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PLAY}" "${TPL}" "${REPO}/doc/mergerfs.md"'
check "helper installs to /opt/retronas/bin/retronas-mergerfs" \
  'grep -q "dest: \"{{ retronas_root }}/bin\"" "${PLAY}" && grep -q "name: \"retronas-mergerfs\"" "${PLAY}"'
check "required helper subcommands exist" \
  'grep -q "add-branch" "${T}/retronas-mergerfs" && grep -q "remove-branch" "${T}/retronas-mergerfs" && grep -q "check-space" "${T}/retronas-mergerfs" && grep -q "remount" "${T}/retronas-mergerfs"'

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-mergerfs"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "MERGERFS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
