#!/bin/bash
#
# Offline tests for the Amiga Fizz / amiga-smbfs module.
# Renders Samba, Fizz, helper and client-script templates, runs
# retronas-amiga-net against a temp tree, then ShellCheck and ansible
# syntax-check. No root, Samba daemon, Amiga, or disk images required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-amiga-net.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_amiga_net"
PB="${REPO}/ansible/install_amiga_net.yml"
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
AMIGA_PATH="${RN_PATH}/amiga"
ROMS="${RN_PATH}/roms/commodore/amiga"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/amiga_net" \
  "${AMIGA_PATH}/adf" "${AMIGA_PATH}/whdload" "${AMIGA_PATH}/lha" \
  "${AMIGA_PATH}/hdf" "${AMIGA_PATH}/clients" "${ROMS}" \
  "${T}/etc/samba" "${T}/etc/retronas" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${AMIGA_PATH}" "${ROMS}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, amiga, roms, extra = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    amiga_net_path=amiga,
    amiga_net_roms=roms,
    amiga_net_share="amiga",
    amiga_net_guest=False,
    amiga_net_smb_server="retrosmb",
    amiga_net_workgroup="WORKGROUP",
    amiga_net_fizz_enable=True,
    amiga_net_fizz_port=8123,
    amiga_net_fizz_readonly=False,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper renders" \
  'render "${TPL}/retronas-amiga-net.sh.j2" "${T}/retronas-amiga-net.sh"'
check "Samba share template renders" \
  'render "${TPL}/retronas_amiga.conf.j2" "${T}/retronas_amiga.conf"'
check "helper config renders" \
  'render "${TPL}/amiga-net.conf.j2" "${T}/amiga-net.conf" && grep -q "^AMIGA_NET_FIZZ_PORT=\"8123\"$" "${T}/amiga-net.conf"'
check "Fizz systemd unit renders" \
  'render "${TPL}/retronas-amiga-fizz.service.j2" "${T}/retronas-amiga-fizz.service"'
check "Fizz firewalld service renders" \
  'render "${TPL}/retronas-amiga-fizz.xml.j2" "${T}/retronas-amiga-fizz.xml"'
check "zones Fizz firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-amiga-fizz.xml.j2" "${T}/retronas-amiga-fizz-zones.xml"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${AMIGA_PATH}/README.txt"'
check "Mount-RetroNAS renders" \
  'render "${TPL}/Mount-RetroNAS.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS"'
check "smbfs script renders" \
  'render "${TPL}/Mount-RetroNAS-smbfs.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS-smbfs"'
check "Roadshow script renders" \
  'render "${TPL}/Mount-RetroNAS-Roadshow.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS-Roadshow"'
check "AmiTCP script renders" \
  'render "${TPL}/Mount-RetroNAS-AmiTCP.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS-AmiTCP"'
check "MiamiDX script renders" \
  'render "${TPL}/Mount-RetroNAS-MiamiDX.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS-MiamiDX"'
check "Fizz script renders" \
  'render "${TPL}/Mount-RetroNAS-fizz.j2" "${AMIGA_PATH}/clients/Mount-RetroNAS-fizz"'
check "guest-enabled share renders" \
  'render "${TPL}/retronas_amiga.conf.j2" "${T}/share-guest.conf" "{\"amiga_net_guest\": true}"'
check "readonly Fizz unit renders" \
  'render "${TPL}/retronas-amiga-fizz.service.j2" "${T}/fizz-ro.service" "{\"amiga_net_fizz_readonly\": true}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-amiga-net.sh" "${T}/retronas_amiga.conf" "${T}/amiga-net.conf" "${T}/retronas-amiga-fizz.service" "${AMIGA_PATH}/clients/Mount-RetroNAS"'

echo "== Samba snippet"
S="${T}/retronas_amiga.conf"
check "share path is the Amiga folder" 'grep -q "^path = ${AMIGA_PATH}$" "${S}"'
check "guest ok = no by default"        'grep -q "^guest ok = no$" "${S}" && grep -q "^valid users = retronas$" "${S}"'
check "writeable share for the RetroNAS user" \
  'grep -q "^writeable = yes$" "${S}" && grep -q "^force user = retronas$" "${S}" && grep -q "^write list = retronas$" "${S}"'
check "follow and wide links for the adf symlink" \
  'grep -q "^follow symlinks = yes$" "${S}" && grep -q "^wide links = yes$" "${S}"'
check "oplocks and encryption off for amiga-smbfs" \
  'grep -q "^oplocks = no$" "${S}" && grep -q "^smb encrypt = off$" "${S}"'
check "share comment mentions Amiga" 'grep -qi "amiga" "${S}"'
check "guest enabled share is guest ok" \
  'grep -q "^guest ok = yes$" "${T}/share-guest.conf"'
check "share snippet does not set a share-level min protocol" \
  '! grep -Eqi "^[[:space:]]*(server )?min protocol" "${S}"'

cat > "${T}/etc/samba/smb.conf" <<EOF
[global]
   min protocol = CORE
   max protocol = SMB3
   ntlm auth = yes

[amiga]
   include = ${T}/retronas_amiga.conf
EOF
cp "${T}/retronas_amiga.conf" "${T}/etc/samba/retronas_amiga.conf"

echo "== Fizz unit and firewall"
check "Fizz unit starts fitz-serve on TCP 8123" \
  'grep -q "fitz-serve ${AMIGA_PATH} PORT 8123" "${T}/retronas-amiga-fizz.service" && grep -q "User=retronas" "${T}/retronas-amiga-fizz.service"'
check "readonly unit adds RO" 'grep -q " PORT 8123 LINKS SERVICE retronas RO$" "${T}/fizz-ro.service"'
check "firewalld XML opens TCP 8123" \
  'grep -q "port=\"8123\"" "${T}/retronas-amiga-fizz.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-amiga-fizz.xml"'
check "firewalld XML opens Fitz discovery UDP 17710" \
  'grep -q "port=\"17710\"" "${T}/retronas-amiga-fizz.xml" && grep -q "protocol=\"udp\"" "${T}/retronas-amiga-fizz.xml"'
check "zones firewalld XML uses default TCP 8123" \
  'grep -q "port=\"8123\"" "${T}/retronas-amiga-fizz-zones.xml"'

echo "== client scripts"
check "generic mount script tries Fitz then smbfs" \
  'grep -q "C:fitz mount" "${AMIGA_PATH}/clients/Mount-RetroNAS" && grep -q "C:smbfs" "${AMIGA_PATH}/clients/Mount-RetroNAS"'
check "smbfs script uses service=//retrosmb/amiga" \
  'grep -q "SERVICE=//retrosmb/amiga" "${AMIGA_PATH}/clients/Mount-RetroNAS-smbfs"'
check "Roadshow script mentions AddNetInterface" \
  'grep -q "AddNetInterface" "${AMIGA_PATH}/clients/Mount-RetroNAS-Roadshow" && grep -q "smbfs" "${AMIGA_PATH}/clients/Mount-RetroNAS-Roadshow"'
check "AmiTCP script mentions AmiTCP" \
  'grep -q "AmiTCP" "${AMIGA_PATH}/clients/Mount-RetroNAS-AmiTCP"'
check "MiamiDX script mentions MiamiDX" \
  'grep -q "MiamiDX" "${AMIGA_PATH}/clients/Mount-RetroNAS-MiamiDX"'
check "Fizz script mounts port 8123" \
  'grep -q "fitz mount" "${AMIGA_PATH}/clients/Mount-RetroNAS-fizz" && grep -q ":8123" "${AMIGA_PATH}/clients/Mount-RetroNAS-fizz"'
check "client scripts do not contain a real password" \
  '! grep -R "PASSWORD=retronas" "${AMIGA_PATH}/clients" && grep -q "YOURPASSWORD" "${AMIGA_PATH}/clients/Mount-RetroNAS-smbfs"'

echo "== helper"
chmod 755 "${T}/retronas-amiga-net.sh"
HELPER="${T}/retronas-amiga-net.sh"
cp "${T}/amiga-net.conf" "${T}/etc/retronas/amiga-net.conf"
printf 'adf' > "${ROMS}/Lotus.adf"
rm -rf "${AMIGA_PATH}/adf"
ln -s "${ROMS}" "${AMIGA_PATH}/adf"
printf 'lha' > "${AMIGA_PATH}/lha/tool.lha"
printf 'hdf' > "${AMIGA_PATH}/hdf/work.hdf"
printf 'whd' > "${AMIGA_PATH}/whdload/readme.txt"
printf 'fitz-serve' > "${RN_ROOT}/bin/amiga_net/fitz-serve"

run_helper() {
  AMIGA_NET_CONF="${T}/etc/retronas/amiga-net.conf" \
  AMIGA_NET_PATH="${AMIGA_PATH}" \
  AMIGA_NET_ROMS="${ROMS}" \
  AMIGA_NET_SHARE="amiga" \
  AMIGA_NET_USER="retronas" \
  AMIGA_NET_SMB_CONF="${T}/etc/samba/smb.conf" \
  AMIGA_NET_SMB_SHARE_CONF="${T}/etc/samba/retronas_amiga.conf" \
  AMIGA_NET_CLIENTS="${AMIGA_PATH}/clients" \
  AMIGA_NET_FIZZ_BIN="${RN_ROOT}/bin/amiga_net/fitz-serve" \
  AMIGA_NET_SKIP_SYSTEMD=1 \
  AMIGA_NET_IP="192.168.1.50" \
  bash "${HELPER}" "$@"
}

check "bash -n helper" 'bash -n "${HELPER}"'

run_helper status >"${T}/status.out"
check "status reports share and rom paths" \
  'grep -q "share path: ${AMIGA_PATH} (present)" "${T}/status.out" && grep -q "rom path:   ${ROMS} (present)" "${T}/status.out"'
check "status reports samba included" \
  'grep -q "samba share: \[amiga\] included" "${T}/status.out"'
check "status reports Fizz port 8123" \
  'grep -q "fizz port:  TCP 8123" "${T}/status.out"'
check "status reports server IP" \
  'grep -q "server ip:  192.168.1.50" "${T}/status.out"'

run_helper status status >"${T}/status-dup.out"
check "duplicated menu argument still runs status" \
  'grep -q "RetroNAS Amiga networking" "${T}/status-dup.out"'

run_helper list >"${T}/list.out"
check "list shows the five folders" \
  'grep -q "^adf/" "${T}/list.out" && grep -q "^whdload/" "${T}/list.out" && grep -q "^lha/" "${T}/list.out" && grep -q "^hdf/" "${T}/list.out" && grep -q "^clients/" "${T}/list.out"'
check "list shows sample files" \
  'grep -q "Lotus.adf" "${T}/list.out" && grep -q "tool.lha" "${T}/list.out" && grep -q "work.hdf" "${T}/list.out"'

run_helper client-script smbfs >"${T}/script-smbfs.out"
check "client-script smbfs prints the smbfs mount" \
  'grep -q "SERVICE=//retrosmb/amiga" "${T}/script-smbfs.out"'
run_helper client-script smbfs roadshow >"${T}/script-roadshow.out"
check "client-script smbfs roadshow prints the Roadshow script" \
  'grep -q "AddNetInterface" "${T}/script-roadshow.out"'
run_helper client-script smbfs amitcp >"${T}/script-amitcp.out"
check "client-script smbfs amitcp prints the AmiTCP script" \
  'grep -q "AmiTCP" "${T}/script-amitcp.out"'
run_helper client-script smbfs miamidx >"${T}/script-miami.out"
check "client-script smbfs miamidx prints the MiamiDX script" \
  'grep -q "MiamiDX" "${T}/script-miami.out"'
run_helper client-script fizz >"${T}/script-fizz.out"
check "client-script fizz prints the Fitz mount" \
  'grep -q "fitz mount" "${T}/script-fizz.out" && grep -q "8123" "${T}/script-fizz.out"'
check "client-script rejects an unknown kind" \
  '! run_helper client-script nfs >/dev/null 2>"${T}/script-bad.err"'

run_helper client-info >"${T}/info.out"
check "client-info covers Roadshow, AmiTCP, MiamiDX, Fizz and UAE" \
  'grep -q "Roadshow" "${T}/info.out" && grep -q "AmiTCP" "${T}/info.out" && grep -q "MiamiDX" "${T}/info.out" && grep -q "Fizz" "${T}/info.out" && grep -q "FS-UAE" "${T}/info.out" && grep -q "WinUAE" "${T}/info.out"'
check "client-info prints the live IP and port" \
  'grep -q "192.168.1.50" "${T}/info.out" && grep -q "8123" "${T}/info.out"'

echo "== playbook, menu, files"
check "amiga_net.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/amiga_net.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/amiga_net.json"))["menu"]
assert menu["id"] == "amiga_net"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "amiga_net"
assert titles["Status"]["command"] == "retronas-amiga-net"
assert titles["Status"]["args"].startswith("status")
assert titles["List"]["args"].startswith("list")
assert titles["smbfs script"]["args"].startswith("client-script smbfs")
assert titles["Fizz script"]["args"].startswith("client-script fizz")
assert titles["Client info"]["args"].startswith("client-info")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "amiga_net"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_amiga_net.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_amiga_net")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "amiga_net"
assert play["vars"]["amiga_net_fitz_sha256"] == "12b92296384dcfcf48455f52cefb806c5a434c1f4cc8187c3500e322af1a05cc"
text = open(repo + "/ansible/install_amiga_net.yml").read()
assert "retronas_amiga.conf" in text
assert "retronas-amiga-fizz" in text
assert "retronas-amiga-net" in text
assert "home.sm41.de/projects/fitz/Fitz.zip" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-amiga-fizz.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "amiga_net"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, Fitz pin, zones" '[ $? -eq 0 ]'
check "docs describe Fizz, smbfs, Roadshow, AmiTCP, MiamiDX and UAE" \
  'grep -q "Fizz" "${REPO}/doc/amiga_net.md" && grep -q "amiga-smbfs" "${REPO}/doc/amiga_net.md" && grep -q "Roadshow" "${REPO}/doc/amiga_net.md" && grep -q "AmiTCP" "${REPO}/doc/amiga_net.md" && grep -q "MiamiDX" "${REPO}/doc/amiga_net.md" && grep -q "FS-UAE" "${REPO}/doc/amiga_net.md" && grep -q "WinUAE" "${REPO}/doc/amiga_net.md" && grep -q "AmigaOS 3.1" "${REPO}/doc/amiga_net.md"'
check "README documents the Amiga net module" \
  'grep -q "Amiga Fizz and amiga-smbfs" "${REPO}/README.md" && grep -q "retronas-amiga-net" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_amiga_net_share" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_amiga_net_fizz_port" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_amiga_net_share" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_amiga_net_fizz_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the share include and Fizz unit" \
  'grep -q "retronas_amiga.conf" "${PB}" && grep -q "retronas-amiga-fizz" "${PB}" && grep -q "bin/retronas-amiga-net" "${PB}"'
check "playbook does not raise the global Samba min protocol" \
  '! grep -Eq "option:[[:space:]]*\"?min protocol|server min protocol[[:space:]]*=" "${PB}"'
check "playbook restores my_file after the Samba role" \
  'grep -q "restore playbook template directory after the Samba role" "${PB}" && grep -q "restore template directory after the Samba role" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/amiga_net.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_amiga_net.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
  check "defaults file is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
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
  check "ansible-playbook --syntax-check install_amiga_net.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_amiga_net.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/ansible-zones.err") || { cat "${T}/ansible-zones.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-amiga-net.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "AMIGA NET TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
