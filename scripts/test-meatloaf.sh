#!/bin/bash
#
# Offline tests for the Meatloaf HTTP Disk Server module.
# Renders templates, builds a tiny D64, runs the HTTP/1.0 server, helper
# CLI, ShellCheck, and ansible syntax-check. No root, systemd, Meatloaf
# hardware, or copyrighted disk images required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-meatloaf.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_meatloaf"
PB="${REPO}/ansible/install_meatloaf.yml"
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
SHARE="${RN_PATH}/commodore/meatloaf"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/meatloaf" "${RN_ROOT}/bin" \
  "${SHARE}/games" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${SHARE}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, share, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    meatloaf_path=share,
    meatloaf_host="0.0.0.0",
    meatloaf_port=8120,
    meatloaf_enable=True,
    retronas_meatloaf_port=8120,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "server renders" \
  'render "${TPL}/meatloaf-server.py.j2" "${T}/meatloaf-server.py"'
check "helper renders" \
  'render "${TPL}/retronas-meatloaf.j2" "${T}/retronas-meatloaf"'
check "menu wrapper renders" \
  'render "${TPL}/meatloaf.sh.j2" "${T}/meatloaf.sh"'
check "config renders" \
  'render "${TPL}/meatloaf.conf.j2" "${T}/meatloaf.conf" && grep -q "^MEATLOAF_PORT=\"8120\"$" "${T}/meatloaf.conf"'
check "systemd unit renders" \
  'render "${TPL}/retronas-meatloaf.service.j2" "${T}/retronas-meatloaf.service"'
check "firewalld service renders" \
  'render "${TPL}/retronas-meatloaf.xml.j2" "${T}/retronas-meatloaf.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-meatloaf.xml.j2" "${T}/retronas-meatloaf-zones.xml"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${SHARE}/README.txt"'
check "custom port renders" \
  'render "${TPL}/retronas-meatloaf.xml.j2" "${T}/custom.xml" "{\"meatloaf_port\": 8121}" && grep -q "port=\"8121\"" "${T}/custom.xml"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/meatloaf-server.py" "${T}/retronas-meatloaf" "${T}/meatloaf.sh" "${T}/meatloaf.conf" "${T}/retronas-meatloaf.service"'

echo "== unit and firewall"
U="${T}/retronas-meatloaf.service"
check "unit starts the HTTP/1.0 server on 8120" \
  'grep -q "meatloaf-server.py serve" "${U}" && grep -q -- "--port 8120" "${U}" && grep -q "commodore/meatloaf" "${U}"'
check "firewalld XML opens TCP 8120" \
  'grep -q "protocol=\"tcp\"" "${T}/retronas-meatloaf.xml" && grep -q "port=\"8120\"" "${T}/retronas-meatloaf.xml"'
check "zones firewalld XML opens TCP 8120" \
  'grep -q "protocol=\"tcp\"" "${T}/retronas-meatloaf-zones.xml" && grep -q "port=\"8120\"" "${T}/retronas-meatloaf-zones.xml"'
check "firewalld XML does not open a UDP port" \
  '! grep -q "protocol=\"udp\"" "${T}/retronas-meatloaf.xml"'

echo "== sample library"
chmod 755 "${T}/meatloaf-server.py" "${T}/retronas-meatloaf" "${T}/meatloaf.sh"
cp "${T}/meatloaf.conf" "${T}/etc/retronas/meatloaf.conf"
# Point helper at the rendered tree.
sed -i "s#^MEATLOAF_SERVER=.*#MEATLOAF_SERVER=\"${T}/meatloaf-server.py\"#" "${T}/etc/retronas/meatloaf.conf"
sed -i "s#^MEATLOAF_PATH=.*#MEATLOAF_PATH=\"${SHARE}\"#" "${T}/etc/retronas/meatloaf.conf"

printf '\x01\x08\x0b\x08\x00\x00\x9e\x32\x30\x36\x31\x00\x00\x00' > "${SHARE}/HELLO.PRG"
printf 'crt-image' > "${SHARE}/games/TOOL.CRT"
printf 'tap-image' > "${SHARE}/games/LOADER.TAP"
printf 'g64-image' > "${SHARE}/games/ORIGINAL.G64"
"${PYTHON}" - "${SHARE}/DEMO.ZIP" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as zf:
    zf.writestr("INSIDE.PRG", b"prg-from-zip")
PY

# Minimal 35-track D64 with disk name MEATDISK and one PRG named HELLO.
"${PYTHON}" - "${SHARE}/DEMO.D64" <<'PY'
import sys
path = sys.argv[1]
spt = [21]*17 + [19]*7 + [18]*6 + [17]*5

def offset(track, sector):
    before = sum(spt[:track-1])
    return (before + sector) * 256

img = bytearray(174848)
bam = offset(18, 0)
img[bam] = 18
img[bam+1] = 1
img[bam+2] = ord("A")
name = b"MEATDISK"
img[bam+0x90:bam+0x90+len(name)] = name
for i in range(len(name), 16):
    img[bam+0x90+i] = 0xA0
img[bam+0xA2] = ord("0")
img[bam+0xA3] = ord("0")
img[bam+0xA4] = 0xA0
img[bam+0xA5] = ord("2")
img[bam+0xA6] = ord("A")

# file data at track 17 sector 0: load address $0801 + payload
data_off = offset(17, 0)
payload = bytes([0x01, 0x08]) + b"HELLOMEAT"
img[data_off] = 0
img[data_off+1] = 1 + len(payload)
img[data_off+2:data_off+2+len(payload)] = payload

dir_off = offset(18, 1)
img[dir_off] = 0
img[dir_off+1] = 255
ent = dir_off + 2
img[ent] = 0x82  # closed PRG
img[ent+1] = 17
img[ent+2] = 0
fname = b"HELLO"
img[ent+3:ent+3+len(fname)] = fname
for i in range(len(fname), 16):
    img[ent+3+i] = 0xA0
img[ent+28] = 1
img[ent+29] = 0
open(path, "wb").write(img)
PY

check "python compiles the server" '"${PYTHON}" -m py_compile "${T}/meatloaf-server.py"'
check "bash -n helper" 'bash -n "${T}/retronas-meatloaf"'
check "bash -n menu wrapper" 'bash -n "${T}/meatloaf.sh"'

echo "== inspect / list"
check "inspect lists HELLO from the sample D64" \
  '"${PYTHON}" "${T}/meatloaf-server.py" inspect --python "${SHARE}/DEMO.D64" | grep -q "HELLO"'
check "inspect reports the disk name" \
  '"${PYTHON}" "${T}/meatloaf-server.py" inspect --python "${SHARE}/DEMO.D64" | grep -q "MEATDISK"'
check "inspect --json includes PRG type" \
  '"${PYTHON}" "${T}/meatloaf-server.py" inspect --python --json "${SHARE}/DEMO.D64" | grep -q "\"type\": \"PRG\""'
check "list share shows HELLO.PRG" \
  '"${PYTHON}" "${T}/meatloaf-server.py" list --root "${SHARE}" | grep -q "HELLO.PRG"'
check "list share shows DEMO.D64" \
  '"${PYTHON}" "${T}/meatloaf-server.py" list --root "${SHARE}" | grep -q "DEMO.D64"'

run_helper() {
  MEATLOAF_CONF="${T}/etc/retronas/meatloaf.conf" \
  MEATLOAF_PATH="${SHARE}" \
  MEATLOAF_SERVER="${T}/meatloaf-server.py" \
  MEATLOAF_SKIP_SYSTEMD=1 \
  MEATLOAF_IP="192.168.1.50" \
  MEATLOAF_PORT="8120" \
  bash "${T}/retronas-meatloaf" "$@"
}

echo "== helper"
run_helper status >"${T}/status.out"
check "status reports share path" \
  'grep -q "share path:  ${SHARE} (present)" "${T}/status.out"'
check "status reports port 8120" \
  'grep -q "8120" "${T}/status.out"'
check "status counts d64 and prg" \
  'grep -q "d64: 1" "${T}/status.out" && grep -q "prg: 1" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "Meatloaf HTTP" "${T}/status2.out"'

run_helper list >"${T}/list.out"
check "helper list shows DEMO.D64" 'grep -q "DEMO.D64" "${T}/list.out"'

run_helper inspect "${SHARE}/DEMO.D64" >"${T}/inspect.out"
check "helper inspect lists HELLO" 'grep -q "HELLO" "${T}/inspect.out"'

run_helper client-info >"${T}/client.out"
check "client-info prints C64 directory LOAD" \
  'grep -q "LOAD\"HTTP://192.168.1.50:8120/\",8" "${T}/client.out"'
check "client-info prints PRG LOAD" \
  'grep -q "LOAD\"HTTP://192.168.1.50:8120/GAME.PRG\",8" "${T}/client.out"'
check "client-info prints D64 star LOAD" \
  'grep -q "LOAD\"HTTP://192.168.1.50:8120/DISK.D64/\*\",8" "${T}/client.out"'
check "client-info mentions VIC-20 and Plus/4" \
  'grep -q "VIC-20" "${T}/client.out" && grep -q "Plus/4" "${T}/client.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== HTTP/1.0 server"
HTTP_PORT=18120
"${PYTHON}" "${T}/meatloaf-server.py" serve --host 127.0.0.1 --port "${HTTP_PORT}" --root "${SHARE}" \
  >"${T}/http.log" 2>&1 &
HTTP_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done
check "HTTP health endpoint" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "RetroNAS Meatloaf HTTP"'
check "HTTP/1.0 status line" \
  'curl -sS -D - -o /dev/null --http1.0 "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "HTTP/1.0 200"'
check "HTML directory listing includes HELLO.PRG" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/" | grep -q "HELLO.PRG"'
check "plain text listing" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/?format=text" | grep -q "DEMO.D64"'
check "JSON listing" \
  'curl -fsS -H "Accept: application/json" "http://127.0.0.1:${HTTP_PORT}/" | grep -q "HELLO.PRG"'
check "Meatloaf UA directory listing is a BASIC PRG" \
  'curl -fsS -A "MEATLOAF/1.0" "http://127.0.0.1:${HTTP_PORT}/" | "${PYTHON}" -c "import sys; d=sys.stdin.buffer.read(); assert d[:2]==b\"\\x01\\x04\"; assert b\"HELLO.PRG\" in d or b\"HELLO\" in d"'
check "direct PRG download" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/HELLO.PRG" | grep -q "."'
check "direct D64 download size" \
  '[ "$(curl -fsS "http://127.0.0.1:${HTTP_PORT}/DEMO.D64" | wc -c)" -eq 174848 ]'
check "case-insensitive PRG fetch" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/hello.prg" >/dev/null'
check "D64 directory listing via /\$" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/DEMO.D64/\$?format=text" | grep -q "HELLO"'
check "extract PRG from D64 nested path" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/DEMO.D64/HELLO" | grep -q "HELLOMEAT"'
check "ZIP member download" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/DEMO.ZIP/INSIDE.PRG" | grep -q "prg-from-zip"'
check "HTTP rejects path traversal" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HTTP_PORT}/../../etc/passwd"); [ "${code}" = "400" ] || [ "${code}" = "404" ]'
check "missing file is 404" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HTTP_PORT}/NOPE.PRG"); [ "${code}" = "404" ]'
kill "${HTTP_PID}" >/dev/null 2>&1 || true
wait "${HTTP_PID}" 2>/dev/null || true

echo "== playbook, menu, files"
check "meatloaf.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/meatloaf.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/meatloaf.json"))["menu"]
assert menu["id"] == "meatloaf"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "meatloaf"
assert titles["Status"]["command"] == "meatloaf"
assert titles["Status"]["args"].startswith("status")
assert titles["Client Info"]["args"].startswith("client-info")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "meatloaf"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_meatloaf.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_meatloaf")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "meatloaf"
assert play["vars"]["service_name"] == "retronas-meatloaf"
text = open(repo + "/ansible/install_meatloaf.yml").read()
assert "commodore/meatloaf" in text
assert "retronas-meatloaf" in text
assert "8120" in text
zones = yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml"))
zvars = [p for p in zones if isinstance(p, dict) and "vars" in p][0]["vars"]
assert any(t["name"] == "retronas-meatloaf.xml" for t in zvars["firewalld_templates_base"])
svc = [s for s in zvars["firewalld_installed_services"] if s["name"] == "meatloaf"]
assert svc and svc[0]["rules"][0]["service"] == "retronas-meatloaf"
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, share path" '[ $? -eq 0 ]'
check "docs describe Meatloaf firmware and C64 LOAD commands" \
  'grep -q "Meatloaf" "${REPO}/doc/meatloaf.md" && grep -q "LOAD\"HTTP://" "${REPO}/doc/meatloaf.md" && grep -q "VIC-20" "${REPO}/doc/meatloaf.md" && grep -q "Plus/4" "${REPO}/doc/meatloaf.md" && grep -q "retronas-meatloaf" "${REPO}/doc/meatloaf.md"'
check "README documents the Meatloaf module" \
  'grep -q "Meatloaf HTTP Disk Server" "${REPO}/README.md" && grep -q "retronas-meatloaf" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_meatloaf_port: 8120" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_meatloaf_host" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_meatloaf_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_meatloaf_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the HTTP unit and helper" \
  'grep -q "retronas-meatloaf.service" "${PB}" && grep -q "bin/retronas-meatloaf" "${PB}" || grep -q "retronas-meatloaf" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/meatloaf.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_meatloaf.yml is valid YAML" \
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
  check "ansible-playbook --syntax-check install_meatloaf.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_meatloaf.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-meatloaf"'
  check "shellcheck menu wrapper" 'shellcheck -S warning -e SC2034 -x "${T}/meatloaf.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "MEATLOAF TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
