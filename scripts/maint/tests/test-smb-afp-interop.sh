#!/bin/bash
#
# Maintainer test for Samba + Netatalk shared-folder interop: renders templates,
# checks drop-in / afp preset keys, runs the helper status/check/audit/guide
# against a temporary tree, validates menu JSON, playbook YAML and shellcheck.
# No root, Samba daemon, or Netatalk daemon is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-smb-afp-interop.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_smb_afp_interop"
PB="${REPO}/ansible/install_smb_afp_interop.yml"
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
mkdir -p "${RN_ROOT}/scripts" "${RN_PATH}" "${T}/etc/samba" "${T}/etc/retronas" "${T}/etc/netatalk"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, extra = sys.argv[1:6]
ctx = dict(
    retronas_path=rpath, retronas_user="retronas", retronas_group="retronas",
    retronas_root=root,
    smb_afp_path=rpath,
    smb_afp_ea="samba",
    smb_afp_afp_conf=root + "/bin/netatalk4/etc/afp.conf",
    smb_afp_afp_include=root + "/etc/afp-smb-interop.conf",
    smb_afp_set_appledouble=True,
    retronas_smb_afp_ea="samba",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "Samba drop-in renders"          'render "${TPL}/retronas_smb_afp_interop.conf.j2" "${T}/dropin.conf"'
check "Netatalk preset renders"        'render "${TPL}/afp-interop.conf.j2" "${T}/afp-interop.conf"'
check "helper config renders"          'render "${TPL}/smb-afp-interop.conf.j2" "${T}/helper.conf"'
check "helper script renders"          'render "${TPL}/smb-afp-interop.sh.j2" "${T}/smb-afp-interop.sh"'
check "preset without appledouble"     'render "${TPL}/afp-interop.conf.j2" "${T}/afp-no-ad.conf" "{\"smb_afp_set_appledouble\": false}"'
check "preset with ea = sys"           'render "${TPL}/afp-interop.conf.j2" "${T}/afp-sys.conf" "{\"smb_afp_ea\": \"sys\"}"'
check "Samba role share template still renders" \
  'render "${REPO}/ansible/roles/retronas.role.samba/templates/retronas.conf.j2" "${T}/retronas.conf" "{\"retronas_smb_afp_interop\": true}"'

echo "== Samba drop-in"
D="${T}/dropin.conf"
check "vfs objects catia fruit streams_xattr" 'grep -q "^vfs objects = catia fruit streams_xattr$" "${D}"'
check "fruit:metadata = netatalk"             'grep -q "^fruit:metadata = netatalk$" "${D}"'
check "fruit:resource = file"                 'grep -q "^fruit:resource = file$" "${D}"'
check "fruit:encoding = native"               'grep -q "^fruit:encoding = native$" "${D}"'
check "fruit:locking = netatalk"              'grep -q "^fruit:locking = netatalk$" "${D}"'
check "streams_xattr prefix and store type"   'grep -q "^streams_xattr:prefix = user.$" "${D}" && grep -q "^streams_xattr:store_stream_type = no$" "${D}"'
check "veto files cover Netatalk metadata"    'grep -q "AppleDB" "${D}" && grep -q "AppleDesktop" "${D}" && grep -q "AppleDouble" "${D}"'
check "delete veto files = yes"               'grep -q "^delete veto files = yes$" "${D}"'
check "hide files covers Trash and Temporary" 'grep -q "Network Trash Folder" "${D}" && grep -q "Temporary Items" "${D}"'
check "share-level oplocks disabled"          'grep -q "^oplocks = no$" "${D}" && grep -q "^smb2 leases = no$" "${D}"'
check "drop-in does not set min protocol"     '! grep -q "min protocol" "${D}"'
check "drop-in does not set lanman/ntlm"      '! grep -Eq "lanman auth|ntlm auth" "${D}"'

echo "== Netatalk preset"
A="${T}/afp-interop.conf"
check "ea = samba"                            'grep -q "^ea = samba$" "${A}"'
check "multi protocol = yes"                  'grep -q "^multi protocol = yes$" "${A}"'
check "umask = 0002"                          'grep -q "^umask = 0002$" "${A}"'
check "veto message = yes"                    'grep -q "^veto message = yes$" "${A}"'
check "vol preset section exists"             'grep -q "^\[smb-afp-interop\]$" "${A}"'
check "appledouble = ea on 4.0/4.1 render"    'grep -q "^appledouble = ea$" "${A}"'
check "appledouble omitted when unsupported"  '! grep -q "appledouble" "${T}/afp-no-ad.conf"'
check "ea = sys render"                       'grep -q "^ea = sys$" "${T}/afp-sys.conf"'
check "veto files include Trash and Temporary" 'grep -q "Network Trash Folder" "${A}" && grep -q "Temporary Items" "${A}"'

echo "== Samba share template"
check "interop share includes the drop-in"    'grep -q "include = /etc/samba/retronas_smb_afp_interop.conf" "${T}/retronas.conf"'
check "default share template has no fruit" \
  'render "${REPO}/ansible/roles/retronas.role.samba/templates/retronas.conf.j2" "${T}/retronas-plain.conf" && ! grep -q "fruit:" "${T}/retronas-plain.conf"'

echo "== helper"
chmod 755 "${T}/smb-afp-interop.sh"
# Point the helper at the temporary tree. Do not source a live /etc file.
mkdir -p "${RN_ROOT}/bin/netatalk4/etc"
cat > "${T}/etc/samba/smb.conf" <<EOF
[global]
   min protocol = CORE
   lanman auth = yes
   ntlm auth = yes
[retronas]
   include = ${T}/etc/samba/retronas.conf
EOF
cat > "${T}/etc/samba/retronas.conf" <<EOF
path = ${RN_PATH}
include = ${T}/dropin.conf
EOF
cp "${T}/dropin.conf" "${T}/etc/samba/retronas_smb_afp_interop.conf"
# helper looks for the real drop-in path unless overridden
cp "${T}/afp-interop.conf" "${T}/etc/retronas/afp-smb-interop.conf"
cat > "${RN_ROOT}/bin/netatalk4/etc/afp.conf" <<EOF
[Global]
hostname = retroafp
include = ${T}/etc/retronas/afp-smb-interop.conf

[smb-afp-interop]
ea = samba

[retronas]
path = ${RN_PATH}
vol preset = smb-afp-interop
ea = samba
appledouble = ea
EOF
echo enabled > "${T}/etc/retronas/smb-afp-interop.enabled"
# fake testparm
cat > "${T}/testparm" <<'EOF'
#!/bin/bash
exit 0
EOF
chmod 755 "${T}/testparm"

HELPER_ENV=(
  SMB_AFP_CONF=/dev/null
  SMB_AFP_SHARE="${RN_PATH}"
  SMB_AFP_SMB_CONF="${T}/etc/samba/smb.conf"
  SMB_AFP_DROPIN="${T}/dropin.conf"
  SMB_AFP_SHARE_CONF="${T}/etc/samba/retronas.conf"
  SMB_AFP_AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf"
  SMB_AFP_AFP_INCLUDE="${T}/etc/retronas/afp-smb-interop.conf"
  SMB_AFP_EA=samba
  SMB_AFP_MARKER="${T}/etc/retronas/smb-afp-interop.enabled"
  SMB_AFP_TESTPARM="${T}/testparm"
)

run_helper() {
  env "${HELPER_ENV[@]}" bash "${T}/smb-afp-interop.sh" "$@"
}

check "status runs"                    'run_helper status >"${T}/status.out" && grep -q "shared-folder interop" "${T}/status.out"'
check "guide mentions ea = samba"      'run_helper guide >"${T}/guide.out" && grep -q "ea = samba" "${T}/guide.out" && grep -q "streams_xattr" "${T}/guide.out"'
check "guide says audit is read-only"  'grep -q "read-only" "${T}/guide.out"'
check "menu duplicate args accepted"   'run_helper status status >"${T}/status2.out" && grep -q "share" "${T}/status2.out"'
check "unknown command exits 2"        'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

# aligned tree should pass check (xattr depends on the temp filesystem)
if python3 - "${RN_PATH}" <<'PY'
import os, sys
p = os.path.join(sys.argv[1], ".probe")
try:
    open(p, "wb").close()
    os.setxattr(p, "user.retronas.test", b"1")
    os.remove(p)
except Exception:
    try:
        os.remove(p)
    except OSError:
        pass
    sys.exit(1)
PY
then
  check "check passes on an aligned tree" 'run_helper check >"${T}/check.out" && grep -q "CHECK RESULT: 0 failed" "${T}/check.out"'
else
  skip "temp filesystem has no user xattr (check pass path)"
  check "check reports missing xattr support" 'run_helper check >"${T}/check.out"; grep -q "extended attributes" "${T}/check.out"'
fi

# break the drop-in and expect check to fail
cp "${T}/dropin.conf" "${T}/dropin.bak"
sed -i 's/fruit:locking = netatalk/fruit:locking = none/' "${T}/dropin.conf"
check "check fails when fruit:locking is wrong" 'run_helper check >"${T}/check-bad.out"; [ $? -ne 0 ] && grep -q "fruit:locking" "${T}/check-bad.out"'
mv "${T}/dropin.bak" "${T}/dropin.conf"

echo "== audit (read-only)"
mkdir -p "${RN_PATH}/docs/.AppleDouble" "${RN_PATH}/pics"
echo data > "${RN_PATH}/docs/readme.txt"
echo sidecar > "${RN_PATH}/docs/.AppleDouble/readme.txt"
echo orphan > "${RN_PATH}/docs/.AppleDouble/missing.txt"
echo fork > "${RN_PATH}/pics/._photo.jpg"
echo both > "${RN_PATH}/pics/photo.jpg"
mkdir -p "${RN_PATH}/pics/.AppleDouble"
echo mixed > "${RN_PATH}/pics/.AppleDouble/photo.jpg"
BEFORE="$(find "${RN_PATH}" | sort | cksum)"
check "audit reports orphan and mixed layouts" \
  'run_helper audit "${RN_PATH}" >"${T}/audit.out" && grep -q "orphan" "${T}/audit.out" && grep -q "conflict" "${T}/audit.out"'
AFTER="$(find "${RN_PATH}" | sort | cksum)"
check "audit does not change the tree" '[ "${BEFORE}" = "${AFTER}" ]'
check "audit of a missing path fails" 'run_helper audit "${T}/no-such-share" >"${T}/audit-miss.out"; grep -q "FAIL" "${T}/audit-miss.out"'

echo "== playbook, menu, files"
check "smb_afp_interop.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/smb_afp_interop.json"'
check "install.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/smb_afp_interop.json"))["menu"]
assert menu["id"] == "smb_afp_interop"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Status"]["command"] == "smb-afp-interop" and scripts["Status"]["args"].startswith("status")
assert scripts["Check"]["args"].startswith("check")
assert scripts["Audit"]["args"].startswith("audit")
assert scripts["Guide"]["args"].startswith("guide")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "smb_afp_interop"]
assert len(e) == 1 and e[0]["index"] == "116" and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_smb_afp_interop.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_smb_afp_interop")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "smb_afp_interop"
print("menu+playbook ok")
PY
check "menu JSON, install index 116, templates" '[ $? -eq 0 ]'
check "README documents the preset and ea = samba" \
  'grep -q "smb-afp-interop" "${REPO}/README.md" && grep -q "ea = samba" "${REPO}/README.md" && grep -q "streams_xattr" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_smb_afp_ea" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_smb_afp_allow_ea_convert" "${REPO}/ansible/retronas_vars.yml.default"'
check "default retronas_smb_afp_ea is auto" \
  'grep -q "^retronas_smb_afp_ea: \"auto\"$" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook defaults the EA mode to auto" \
  'grep -Eq "retronas_smb_afp_ea \| default\(.auto.\)" "${PB}" && ! grep -Eq "retronas_smb_afp_ea \| default\(.samba.\)" "${PB}"'
check "playbook refuses a silent ea conversion" 'grep -q "allow_ea_convert" "${PB}" && grep -q "xattr" "${PB}"'
check "playbook leaves a marker and drop-in" 'grep -q "smb-afp-interop.enabled" "${PB}" && grep -q "retronas_smb_afp_interop.conf" "${PB}"'
check "PS2 share template still has no fruit" '! grep -q "fruit:" "${REPO}/ansible/templates/install_ps2_openps2loader/retronas_ps2.conf.j2"'
check "Samba global role still sets min protocol CORE" 'grep -q "min protocol" "${REPO}/ansible/roles/retronas.role.samba/vars/main.yaml" && grep -q "CORE" "${REPO}/ansible/roles/retronas.role.samba/vars/main.yaml"'
check "no secrets in the module files" '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_smb_afp_interop.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
else
  skip "YAML check (python yaml missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_smb_afp_interop.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_smb_afp_interop.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi


echo "== EA auto-selection"
EA_TASKS="${REPO}/ansible/tasks/smb_afp_ea_mode.yml"
check "EA selection tasks exist" '[ -f "${EA_TASKS}" ]'

write_afp() {
  # write_afp FILE [ea]
  local file="$1" ea="${2:-}"
  mkdir -p "$(dirname "${file}")"
  {
    echo "[Global]"
    echo "hostname = retroafp"
    echo
    echo "[retronas]"
    echo "path = ${RN_PATH}"
    if [ -n "${ea}" ]; then
      echo "ea = ${ea}"
    fi
  } > "${file}"
}

run_ea_select() {
  # run_ea_select SHARE AFP REQUEST ALLOW OUT
  local share="$1" afp="$2" request="$3" allow="$4" out="$5"
  local pb="${T}/ea-select.yml"
  cat > "${pb}" <<EOF
- hosts: localhost
  gather_facts: false
  vars:
    smb_afp_path: "${share}"
    smb_afp_afp_conf: "${afp}"
    smb_afp_ea: "${request}"
    smb_afp_allow_ea_convert: ${allow}
  tasks:
    - ansible.builtin.include_tasks: "${EA_TASKS}"
    - ansible.builtin.debug:
        msg: "RESOLVED_EA={{ smb_afp_ea }}"
EOF
  (
    cd "${REPO}/ansible" &&
    ANSIBLE_CONFIG="${T}/ansible.cfg" \
    ANSIBLE_LOCALHOST_WARNING=False \
    ANSIBLE_RETRY_FILES_ENABLED=False \
    "${ANSIBLE_PLAYBOOK}" -i localhost, -c local "${pb}"
  ) >"${out}" 2>&1
}

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"

  POP="${T}/ea-populated"
  EMPTY="${T}/ea-empty"
  mkdir -p "${POP}" "${EMPTY}"
  echo rom > "${POP}/game.bin"

  write_afp "${T}/afp-sys.conf" ""
  run_ea_select "${POP}" "${T}/afp-sys.conf" "auto" "false" "${T}/ea-auto-pop.out"
  check "default auto on a populated ea = sys share selects ea = sys" \
    'grep -q "RESOLVED_EA=sys" "${T}/ea-auto-pop.out" && ! grep -q "fatal:" "${T}/ea-auto-pop.out" && grep -q "failed=0" "${T}/ea-auto-pop.out"'

  run_ea_select "${POP}" "${T}/afp-sys.conf" "" "false" "${T}/ea-unset-pop.out"
  check "unset EA mode on a populated ea = sys share selects ea = sys" \
    'grep -q "RESOLVED_EA=sys" "${T}/ea-unset-pop.out" && grep -q "failed=0" "${T}/ea-unset-pop.out"'

  run_ea_select "${EMPTY}" "${T}/afp-sys.conf" "auto" "false" "${T}/ea-auto-empty.out"
  check "auto on an empty ea = sys share selects ea = samba" \
    'grep -q "RESOLVED_EA=samba" "${T}/ea-auto-empty.out" && grep -q "failed=0" "${T}/ea-auto-empty.out"'

  write_afp "${T}/afp-samba.conf" "samba"
  run_ea_select "${POP}" "${T}/afp-samba.conf" "auto" "false" "${T}/ea-auto-samba.out"
  check "auto keeps ea = samba when Netatalk already uses ea = samba" \
    'grep -q "RESOLVED_EA=samba" "${T}/ea-auto-samba.out" && grep -q "failed=0" "${T}/ea-auto-samba.out"'

  run_ea_select "${POP}" "${T}/afp-sys.conf" "samba" "false" "${T}/ea-explicit-samba.out"
  check "explicit samba on a populated ea = sys share is refused" \
    '! grep -q "RESOLVED_EA=samba" "${T}/ea-explicit-samba.out" && grep -q "refuse a silent ea = sys to ea = samba conversion" "${T}/ea-explicit-samba.out" && grep -Eq "failed=[1-9]" "${T}/ea-explicit-samba.out"'

  run_ea_select "${POP}" "${T}/afp-sys.conf" "samba" "true" "${T}/ea-explicit-allow.out"
  check "explicit samba is allowed with retronas_smb_afp_allow_ea_convert" \
    'grep -q "RESOLVED_EA=samba" "${T}/ea-explicit-allow.out" && grep -q "failed=0" "${T}/ea-explicit-allow.out"'

  run_ea_select "${POP}" "${T}/afp-sys.conf" "sys" "false" "${T}/ea-explicit-sys.out"
  check "explicit sys on a populated ea = sys share stays sys" \
    'grep -q "RESOLVED_EA=sys" "${T}/ea-explicit-sys.out" && grep -q "failed=0" "${T}/ea-explicit-sys.out"'
else
  skip "EA auto-selection (ansible-playbook missing)"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/smb-afp-interop.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
  check "shellcheck reports 0 failures" 'shellcheck -S warning -e SC2034 -x "${T}/smb-afp-interop.sh" "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "SMB AFP INTEROP TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
