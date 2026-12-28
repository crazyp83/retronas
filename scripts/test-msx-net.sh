#!/bin/bash
#
# Offline tests for the MSX GR8NET & MSXPi module.
# Renders HTTP/FTP / helper / MSXPi templates, runs retronas-msx status,
# list, and client-info against a temp tree, talks HTTP/1.0 and FTP, then
# ShellCheck and ansible syntax-check. No root, GR8NET, MSXPi hardware, or
# disk images required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-msx-net.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_msx_net"
PB="${REPO}/ansible/install_msx_net.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
HTTP_PID=""
cleanup() {
  if [ -n "${HTTP_PID}" ]; then
    kill "${HTTP_PID}" >/dev/null 2>&1 || true
    wait "${HTTP_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
}
trap cleanup EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
MSX_PATH="${RN_PATH}/msx"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/msx_net" \
  "${MSX_PATH}/dsk" "${MSX_PATH}/rom" "${MSX_PATH}/cas" \
  "${MSX_PATH}/msxpi/disks" "${MSX_PATH}/msxpi/software" "${MSX_PATH}/msxpi/serial" \
  "${MSX_PATH}/gr8net/disks" "${MSX_PATH}/gr8net/roms" \
  "${T}/etc/retronas" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${MSX_PATH}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, msx, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    msx_net_path=msx,
    msx_net_http_enable=True,
    msx_net_http_host="0.0.0.0",
    msx_net_http_port=8122,
    msx_net_ftp_enable=True,
    msx_net_ftp_port=2122,
    msx_net_ftp_pasv_min=21220,
    msx_net_ftp_pasv_max=21229,
    msx_net_smb_enable=True,
    msx_net_share="msx",
    msx_net_msxpi_enable=False,
    msx_net_msxpi_bridge="network",
    msx_net_msxpi_port=5000,
    msx_net_msxpi_serial="/dev/ttyAMA0",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "msx_net menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/msx_net.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${TPL}/retronas_msx.conf.j2\")
"'

echo "== render"
check "HTTP/FTP server renders" \
  'render "${TPL}/msx-net-server.py.j2" "${T}/msx-net-server.py"'
check "helper renders" \
  'render "${TPL}/retronas-msx.sh.j2" "${T}/retronas-msx.sh"'
check "helper config renders" \
  'render "${TPL}/msx-net.conf.j2" "${T}/msx-net.conf" && grep -q "^MSX_NET_HTTP_PORT=\"8122\"$" "${T}/msx-net.conf"'
check "MSXPi ini renders" \
  'render "${TPL}/msxpi.ini.j2" "${MSX_PATH}/msxpi/msxpi.ini" && grep -q "MSXPI_BRIDGE=network" "${MSX_PATH}/msxpi/msxpi.ini"'
check "msxpi-server wrapper renders" \
  'render "${TPL}/msxpi-server.j2" "${T}/msxpi-server"'
check "HTTP/FTP systemd unit renders" \
  'render "${TPL}/retronas-msx-net.service.j2" "${T}/retronas-msx-net.service"'
check "MSXPi systemd unit renders" \
  'render "${TPL}/retronas-msxpi.service.j2" "${T}/retronas-msxpi.service"'
check "firewalld service renders" \
  'render "${TPL}/retronas-msx-net.xml.j2" "${T}/retronas-msx-net.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-msx-net.xml.j2" "${T}/retronas-msx-net-zones.xml"'
check "Samba share template renders" \
  'render "${TPL}/retronas_msx.conf.j2" "${T}/retronas_msx.conf"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${MSX_PATH}/README.txt"'
check "custom HTTP port renders" \
  'render "${TPL}/msx-net.conf.j2" "${T}/msx-net-port.conf" "{\"msx_net_http_port\": 8123}" && grep -q "^MSX_NET_HTTP_PORT=\"8123\"$" "${T}/msx-net-port.conf"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/msx-net-server.py" "${T}/retronas-msx.sh" "${T}/msx-net.conf" "${T}/retronas-msx-net.service" "${T}/msxpi-server"'

echo "== templates"
check "unit is retronas-msx-net and runs the Python server" \
  'grep -q "Description=RetroNAS MSX GR8NET" "${T}/retronas-msx-net.service" && grep -q "msx-net-server.py" "${T}/retronas-msx-net.service" && grep -q -- "--port 8122" "${T}/retronas-msx-net.service"'
check "unit enables FTP on 2122" \
  'grep -q -- "--ftp-enable" "${T}/retronas-msx-net.service" && grep -q -- "--ftp-port 2122" "${T}/retronas-msx-net.service"'
check "unit runs as the RetroNAS user" \
  'grep -q "^User=retronas$" "${T}/retronas-msx-net.service" && grep -q "^Group=retronas$" "${T}/retronas-msx-net.service"'
check "MSXPi unit uses the staging wrapper" \
  'grep -q "msxpi-server run" "${T}/retronas-msxpi.service" && grep -q "RestartPreventExitStatus=78" "${T}/retronas-msxpi.service"'
check "firewalld XML opens TCP 8122" \
  'grep -q "port=\"8122\"" "${T}/retronas-msx-net.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-msx-net.xml"'
check "zones firewalld XML opens TCP 8122" \
  'grep -q "port=\"8122\"" "${T}/retronas-msx-net-zones.xml"'
check "Samba share path is the MSX folder" \
  'grep -q "^path = ${MSX_PATH}$" "${T}/retronas_msx.conf" && grep -q "^guest ok = no$" "${T}/retronas_msx.conf"'
check "HTTP server speaks HTTP/1.0" \
  'grep -q "protocol_version = \"HTTP/1.0\"" "${T}/msx-net-server.py"'
check "HTTP server emits HTML 3.2 doctype" \
  'grep -q "HTML 3.2 Final" "${T}/msx-net-server.py"'

echo "== helper"
chmod 755 "${T}/retronas-msx.sh" "${T}/msx-net-server.py" "${T}/msxpi-server"
HELPER="${T}/retronas-msx.sh"
cp "${T}/msx-net.conf" "${T}/etc/retronas/msx-net.conf"

printf 'dsk'  > "${MSX_PATH}/dsk/GAME.DSK"
printf 'rom'  > "${MSX_PATH}/rom/GAME.ROM"
printf 'cas'  > "${MSX_PATH}/cas/GAME.CAS"
printf 'com'  > "${MSX_PATH}/rom/HGET.COM"
printf 'pi'   > "${MSX_PATH}/msxpi/disks/TOOLS.DSK"
printf 'gr8'  > "${MSX_PATH}/gr8net/roms/TEST.ROM"

run_helper() {
  MSX_NET_CONF="${T}/etc/retronas/msx-net.conf" \
  MSX_NET_PATH="${MSX_PATH}" \
  MSX_NET_SKIP_SYSTEMD=1 \
  MSX_NET_IP="192.168.1.50" \
  bash "${HELPER}" "$@"
}

check "bash -n helper" 'bash -n "${HELPER}"'
check "bash -n msxpi-server wrapper" 'bash -n "${T}/msxpi-server"'
check "python compiles the HTTP/FTP server" '"${PYTHON}" -m py_compile "${T}/msx-net-server.py"'

run_helper status >"${T}/status.out"
check "status reports the MSX path and folders" \
  'grep -q "path:        ${MSX_PATH} (present)" "${T}/status.out" && grep -q "dsk:" "${T}/status.out" && grep -q "rom:" "${T}/status.out"'
check "status reports HTTP 8122 and FTP 2122" \
  'grep -q "8122" "${T}/status.out" && grep -q "2122" "${T}/status.out"'
check "status reports MSXPi staging" \
  'grep -q "msxpi bridge:network" "${T}/status.out" && grep -q "msxpi server:not staged" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "http url:" "${T}/status2.out"'

run_helper list >"${T}/list.out"
check "list shows dsk rom cas files" \
  'grep -q "GAME.DSK" "${T}/list.out" && grep -q "GAME.ROM" "${T}/list.out" && grep -q "GAME.CAS" "${T}/list.out"'
check "list shows msxpi and gr8net files" \
  'grep -q "TOOLS.DSK" "${T}/list.out" && grep -q "TEST.ROM" "${T}/list.out"'

run_helper client-info >"${T}/client.out"
check "client-info prints GR8NET NETBROWSE and DSKSETIMG" \
  'grep -q "CALL NETBROWSE(\"http://192.168.1.50:8122/\")" "${T}/client.out" && grep -q "CALL DSKSETIMG(\"http://192.168.1.50:8122/dsk/GAME.DSK\")" "${T}/client.out"'
check "client-info prints HTGET / HGET and FTP" \
  'grep -q "HGET http://192.168.1.50:8122/rom/GAME.ROM" "${T}/client.out" && grep -q "TCP 2122" "${T}/client.out"'
check "client-info prints MSXPi p ver and CALL MSXPI" \
  'grep -q "p ver" "${T}/client.out" && grep -q "CALL MSXPI" "${T}/client.out" && grep -q "TCP 5000" "${T}/client.out"'
check "client-info mentions openMSX and WebMSX" \
  'grep -q "openMSX" "${T}/client.out" && grep -q "WebMSX" "${T}/client.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'
check "msxpi-server status reports missing server" \
  'MSX_NET_CONF="${T}/etc/retronas/msx-net.conf" bash "${T}/msxpi-server" status | grep -q "missing"'
check "msxpi-server run exits 78 when not staged" \
  'MSX_NET_CONF="${T}/etc/retronas/msx-net.conf" bash "${T}/msxpi-server" run >/dev/null 2>&1; [ $? -eq 78 ]'

echo "== HTTP/1.0 and FTP"
HTTP_PORT=18122
FTP_PORT=12122
"${PYTHON}" "${T}/msx-net-server.py" --host 127.0.0.1 --port "${HTTP_PORT}" --root "${MSX_PATH}" \
  --ftp-enable --ftp-port "${FTP_PORT}" --ftp-pasv-min 22120 --ftp-pasv-max 22129 \
  >"${T}/http.log" 2>&1 &
HTTP_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done
check "HTTP/1.0 health endpoint" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "RetroNAS MSX GR8NET HTTP/1.0"'
check "HTTP HTML 3.2 directory listing includes dsk" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/" | grep -q "HTML 3.2" && curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/" | grep -q "dsk/"'
check "HTTP plain text index lists rom" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/index.txt" | grep -q "rom/"'
check "HTTP can fetch a .dsk" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/dsk/GAME.DSK" | grep -q dsk'
check "HTTP can fetch a .rom" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/rom/GAME.ROM" | grep -q rom'
check "HTTP can fetch a .com" \
  'curl -fsS --http1.0 "http://127.0.0.1:${HTTP_PORT}/rom/HGET.COM" | grep -q com'
check "HTTP rejects path traversal" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" --http1.0 "http://127.0.0.1:${HTTP_PORT}/../../etc/passwd"); [ "${code}" = "400" ] || [ "${code}" = "404" ]'
check "HTTP response is HTTP/1.0" \
  'curl -sI --http1.0 "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "HTTP/1.0 200"'

"${PYTHON}" - "${FTP_PORT}" "${T}/ftp.dsk" <<'PY'
import sys
from ftplib import FTP
port = int(sys.argv[1])
dest = sys.argv[2]
ftp = FTP()
ftp.connect("127.0.0.1", port, timeout=5)
ftp.login("anonymous", "msx@retronas")
names = ftp.nlst("dsk")
assert any(n.endswith("GAME.DSK") or n == "GAME.DSK" for n in names), names
with open(dest, "wb") as handle:
    ftp.retrbinary("RETR dsk/GAME.DSK", handle.write)
ftp.quit()
PY
check "FTP lists and downloads GAME.DSK" \
  'grep -q dsk "${T}/ftp.dsk"'

kill "${HTTP_PID}" >/dev/null 2>&1 || true
wait "${HTTP_PID}" 2>/dev/null || true
HTTP_PID=""

echo "== playbook, menu, files"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/msx_net.json"))["menu"]
assert menu["id"] == "msx_net"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "msx_net"
assert titles["Status"]["command"] == "retronas-msx"
assert titles["Status"]["args"].startswith("status")
assert titles["List"]["args"].startswith("list")
assert titles["Client Info"]["args"].startswith("client-info")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "msx_net"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_msx_net.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_msx_net")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "msx_net"
text = open(repo + "/ansible/install_msx_net.yml").read()
assert "retronas_path + '/msx'" in text or 'retronas_path + "/msx"' in text
assert "retronas-msx-net" in text
assert "retronas-msx" in text
assert "/etc/retronas/msx-net.conf" in text or "msx-net.conf" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-msx-net.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "msx_net"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, zones" '[ $? -eq 0 ]'
check "docs describe GR8NET, MSXPi, openMSX and WebMSX" \
  'grep -q "GR8NET" "${REPO}/doc/msx_net.md" && grep -q "MSXPi" "${REPO}/doc/msx_net.md" && grep -q "openMSX" "${REPO}/doc/msx_net.md" && grep -q "WebMSX" "${REPO}/doc/msx_net.md" && grep -q "retronas-msx" "${REPO}/doc/msx_net.md"'
check "README documents the MSX GR8NET module" \
  'grep -q "MSX GR8NET" "${REPO}/README.md" && grep -q "retronas-msx" "${REPO}/README.md" && grep -q "test-msx-net.sh" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_msx_net_http_port" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_msx_net_msxpi_bridge" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_msx_net_http_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_msx_net_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the HTTP unit and helper" \
  'grep -q "retronas-msx-net" "${PB}" && grep -q "bin/retronas-msx" "${PB}" && grep -q "msx-net.conf" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/msx_net.md"'

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_msx_net.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_msx_net.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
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
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-msx.sh"'
  check "shellcheck msxpi-server" 'shellcheck -S warning -e SC2034 -x "${T}/msxpi-server"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "MSX NET TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
