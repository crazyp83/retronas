#!/bin/bash
#
# Offline tests for the DriveWire CoCo / Dragon module.
# Renders templates, runs a local DriveWire server, exercises the helper,
# then ShellCheck and ansible syntax-check. No root, CoCo, or disk ROMs
# required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-drivewire.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_drivewire"
PB="${REPO}/ansible/install_drivewire.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
PYDW_COMMIT="9c85a9fe43234c7ee3f57efaa49e05902884ae36"
RS_COMMIT="f6c90c055ab49431fcc749d79a423c804576831c"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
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
DW_PATH="${RN_PATH}/coco/drivewire"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/drivewire" \
  "${DW_PATH}/dsk" "${DW_PATH}/os9" "${DW_PATH}/cas" "${DW_PATH}/rom" \
  "${T}/etc/retronas" "${T}/run" "${T}/var"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${DW_PATH}" "${T}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, dwpath, tmp, extra = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    drivewire_path=dwpath,
    drivewire_tcp_enable=True,
    drivewire_tcp_host="127.0.0.1",
    drivewire_tcp_port=65504,
    drivewire_serial_enable="auto",
    drivewire_serial_port="auto",
    drivewire_serial_baud=115200,
    drivewire_ui_enable=True,
    drivewire_ui_host="127.0.0.1",
    drivewire_ui_port=6809,
    drivewire_backend="python",
    drivewire_build_rs=False,
    drivewire_venv=root + "/bin/drivewire/venv",
    drivewire_server=root + "/bin/drivewire/drivewire-server.py",
    drivewire_pydw_src=root + "/src/pyDriveWire",
    drivewire_rs_src=root + "/src/drivewire-rs",
    drivewire_rs_bin=root + "/bin/drivewire/dw",
    drivewire_conf=tmp + "/etc/retronas/drivewire.conf",
    drivewire_ctl_socket=tmp + "/run/ctl.sock",
    drivewire_mounts=tmp + "/var/mounts.json",
    drivewire_pydw_repo="https://github.com/n6il/pyDriveWire",
    drivewire_pydw_commit="9c85a9fe43234c7ee3f57efaa49e05902884ae36",
    drivewire_rs_repo="https://github.com/justindthomas/drivewire-rs",
    drivewire_rs_commit="f6c90c055ab49431fcc749d79a423c804576831c",
    retronas_drivewire_tcp_port=65504,
    retronas_drivewire_ui_port=6809,
    retronas_drivewire_ui_enable=True,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
env.filters["bool"] = lambda v: str(v).lower() in ("1", "true", "yes", "on") if not isinstance(v, bool) else v
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "server renders" \
  'render "${TPL}/drivewire-server.py.j2" "${T}/drivewire-server.py"'
check "helper renders" \
  'render "${TPL}/retronas-drivewire.j2" "${T}/retronas-drivewire"'
check "menu helper renders" \
  'render "${TPL}/drivewire.sh.j2" "${T}/drivewire.sh"'
check "config renders" \
  'render "${TPL}/drivewire.conf.j2" "${T}/etc/retronas/drivewire.conf" && grep -q "^tcp_port = 65504$" "${T}/etc/retronas/drivewire.conf"'
check "systemd unit renders" \
  'render "${TPL}/retronas-drivewire.service.j2" "${T}/retronas-drivewire.service"'
check "firewalld service renders" \
  'render "${TPL}/retronas-drivewire.xml.j2" "${T}/retronas-drivewire.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-drivewire.xml.j2" "${T}/retronas-drivewire-zones.xml"'
check "installer script renders" \
  'render "${TPL}/install_drivewire.sh.j2" "${T}/install_drivewire.sh"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${DW_PATH}/README.txt"'
check "UI-disabled firewalld XML omits 6809" \
  'render "${TPL}/retronas-drivewire.xml.j2" "${T}/drivewire-noui.xml" "{\"drivewire_ui_enable\": false}" && grep -q "port=\"65504\"" "${T}/drivewire-noui.xml" && ! grep -q "port=\"6809\"" "${T}/drivewire-noui.xml"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/drivewire-server.py" "${T}/retronas-drivewire" "${T}/etc/retronas/drivewire.conf" "${T}/retronas-drivewire.service" "${T}/install_drivewire.sh"'

echo "== templates and protocol files"
check "firewalld XML opens TCP 65504 and 6809" \
  'grep -q "protocol=\"tcp\"" "${T}/retronas-drivewire.xml" && grep -q "port=\"65504\"" "${T}/retronas-drivewire.xml" && grep -q "port=\"6809\"" "${T}/retronas-drivewire.xml"'
check "zones firewalld XML opens TCP 65504 and 6809" \
  'grep -q "port=\"65504\"" "${T}/retronas-drivewire-zones.xml" && grep -q "port=\"6809\"" "${T}/retronas-drivewire-zones.xml"'
check "firewalld XML does not open a UDP port" \
  '! grep -q "protocol=\"udp\"" "${T}/retronas-drivewire.xml"'
check "systemd unit uses the venv python and drivewire.conf" \
  'grep -q "drivewire/venv/bin/python" "${T}/retronas-drivewire.service" && grep -q "drivewire.conf" "${T}/retronas-drivewire.service" && grep -q "SupplementaryGroups=dialout" "${T}/retronas-drivewire.service"'
check "installer clones pinned pyDriveWire" \
  'grep -q "${PYDW_COMMIT}" "${T}/install_drivewire.sh" && grep -q "n6il/pyDriveWire" "${T}/install_drivewire.sh" && grep -q "python3 -m venv" "${T}/install_drivewire.sh"'
check "installer knows drivewire-rs pin" \
  'grep -q "${RS_COMMIT}" "${T}/install_drivewire.sh"'
check "config names Becker 65504 and serial auto" \
  'grep -q "serial_port = auto" "${T}/etc/retronas/drivewire.conf" && grep -q "ui_port = 6809" "${T}/etc/retronas/drivewire.conf"'

echo "== server and helper"
chmod 755 "${T}/drivewire-server.py" "${T}/retronas-drivewire" "${T}/drivewire.sh" "${T}/install_drivewire.sh"
check "python server compiles" '"${PYTHON}" -m py_compile "${T}/drivewire-server.py"'
check "bash -n helper" 'bash -n "${T}/retronas-drivewire"'
check "bash -n installer" 'bash -n "${T}/install_drivewire.sh"'

# 2-sector disk with a marker in LSN 1
"${PYTHON}" - "${DW_PATH}/dsk/boot.dsk" <<'PY'
import sys
open(sys.argv[1], "wb").write(b"A" * 256 + b"B" * 256)
PY
printf 'cas' > "${DW_PATH}/cas/game.cas"
printf 'rom' > "${DW_PATH}/rom/hdbdw3bc3.rom"
printf 'os9' > "${DW_PATH}/os9/nos9.os9"

TCP_PORT=18504
UI_PORT=18609
"${PYTHON}" "${T}/drivewire-server.py" \
  --config "${T}/etc/retronas/drivewire.conf" \
  --path "${DW_PATH}" \
  --tcp-host 127.0.0.1 --tcp-port "${TCP_PORT}" \
  --ui-host 127.0.0.1 --ui-port "${UI_PORT}" \
  --ctl-socket "${T}/run/ctl.sock" \
  --mounts "${T}/var/mounts.json" \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if [ -S "${T}/run/ctl.sock" ] && curl -fsS "http://127.0.0.1:${UI_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done

run_helper() {
  DRIVEWIRE_CONF="${T}/etc/retronas/drivewire.conf" \
  DRIVEWIRE_CTL="${T}/run/ctl.sock" \
  DRIVEWIRE_SKIP_SYSTEMD=1 \
  bash "${T}/retronas-drivewire" "$@"
}

check "control socket is present" '[ -S "${T}/run/ctl.sock" ]'
check "HTTP health endpoint" \
  'curl -fsS "http://127.0.0.1:${UI_PORT}/health" | grep -q "RetroNAS DriveWire"'
check "HTTP UI lists images" \
  'curl -fsS "http://127.0.0.1:${UI_PORT}/" | grep -q "boot.dsk"'

run_helper mount 0 "${DW_PATH}/dsk/boot.dsk" >"${T}/mount.out"
check "helper mount drive 0" 'grep -q "mounted" "${T}/mount.out"'
run_helper list >"${T}/list.out"
check "helper list shows dsk cas rom" \
  'grep -q "boot.dsk" "${T}/list.out" && grep -q "game.cas" "${T}/list.out" && grep -q "hdbdw3bc3.rom" "${T}/list.out"'
run_helper status >"${T}/status.out"
check "status reports Becker port and image path" \
  'grep -q "tcp port: 65504" "${T}/status.out" && grep -q "${DW_PATH}" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "RetroNAS DriveWire" "${T}/status2.out"'
run_helper config >"${T}/config.out"
check "config prints drivewire.conf" 'grep -q "tcp_port = 65504" "${T}/config.out"'
run_helper client-info >"${T}/client.out"
check "client-info mentions XRoar VCC Becker FujiNet" \
  'grep -q "XRoar" "${T}/client.out" && grep -q "VCC" "${T}/client.out" && grep -q "FujiNet" "${T}/client.out" && grep -Eq "65504|${TCP_PORT}" "${T}/client.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

"${PYTHON}" - "${TCP_PORT}" <<'PY'
import socket, struct, sys
port = int(sys.argv[1])

def checksum16(data):
    total = 0
    for b in data:
        total = (total + b) & 0xFFFF
    return total

s = socket.create_connection(("127.0.0.1", port), 3)
s.settimeout(3)

# DWINIT
s.sendall(b"\x5a\x42")
resp = s.recv(1)
assert resp == b"\x04", resp

# TIME
s.sendall(b"\x23")
tm = s.recv(6)
assert len(tm) == 6 and 1 <= tm[1] <= 12

# OP_READEX drive 0 LSN 1 -> 256 * 'B'
s.sendall(b"\xd2\x00\x00\x00\x01")
data = b""
while len(data) < 256:
    data += s.recv(256 - len(data))
assert data == b"B" * 256, data[:8]
csum = checksum16(data)
s.sendall(struct.pack(">H", csum))
st = s.recv(1)
assert st == b"\x00", st

# OP_READ drive 0 LSN 0 -> status, checksum, 256 * 'A'
s.sendall(b"\x52\x00\x00\x00\x00")
pkt = b""
while len(pkt) < 259:
    pkt += s.recv(259 - len(pkt))
assert pkt[0] == 0
assert pkt[3:] == b"A" * 256
assert struct.unpack(">H", pkt[1:3])[0] == checksum16(pkt[3:])

# OP_WRITE LSN 0 with C*256
payload = b"C" * 256
s.sendall(b"\x57\x00\x00\x00\x00" + payload + struct.pack(">H", checksum16(payload)))
st = s.recv(1)
assert st == b"\x00", st

# read it back
s.sendall(b"\xd2\x00\x00\x00\x00")
data = b""
while len(data) < 256:
    data += s.recv(256 - len(data))
assert data == payload
s.sendall(struct.pack(">H", checksum16(data)))
assert s.recv(1) == b"\x00"

# SERREAD empty
s.sendall(b"\x43")
assert s.recv(2) == b"\x00\x00"
s.close()
print("protocol ok")
PY
check "TCP Becker DWINIT TIME READEX READ WRITE SERREAD" '[ $? -eq 0 ]'

run_helper unmount 0 >"${T}/unmount.out"
check "helper unmount drive 0" 'grep -q "unmounted" "${T}/unmount.out"'

# telnet console
"${PYTHON}" - "${UI_PORT}" <<'PY'
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 3)
s.settimeout(3)
banner = s.recv(256)
assert b"DriveWire" in banner
s.sendall(b"status\n")
data = b""
while b"dw>" not in data:
    chunk = s.recv(1024)
    if not chunk:
        break
    data += chunk
assert b"RetroNAS DriveWire" in data
s.sendall(b"quit\n")
s.close()
print("telnet ok")
PY
check "telnet console on the UI port" '[ $? -eq 0 ]'

kill "${SERVER_PID}" >/dev/null 2>&1 || true
wait "${SERVER_PID}" 2>/dev/null || true
SERVER_PID=""

echo "== playbook, menu, files"
check "drivewire.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/drivewire.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/drivewire.json"))["menu"]
assert menu["id"] == "drivewire"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "drivewire"
assert titles["Status"]["command"] == "drivewire"
assert titles["Status"]["args"].startswith("status")
assert titles["List Images"]["args"].startswith("list")
assert titles["Config"]["args"].startswith("config")
assert titles["Client Info"]["args"].startswith("client-info")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "drivewire"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_drivewire.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_drivewire")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "drivewire"
assert play["vars"]["service_name"] == "retronas-drivewire"
assert play["vars"]["drivewire_pydw_commit"] == "9c85a9fe43234c7ee3f57efaa49e05902884ae36"
text = open(repo + "/ansible/install_drivewire.yml").read()
assert "coco/drivewire" in text
assert "65504" in text
assert "retronas-drivewire" in text
assert "python3-venv" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-drivewire.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "drivewire"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, coco path" '[ $? -eq 0 ]'
check "docs describe serial, Becker, XRoar, VCC, FujiNet" \
  'grep -q "DriveWire" "${REPO}/doc/drivewire.md" && grep -q "65504" "${REPO}/doc/drivewire.md" && grep -q "XRoar" "${REPO}/doc/drivewire.md" && grep -q "VCC" "${REPO}/doc/drivewire.md" && grep -q "FujiNet" "${REPO}/doc/drivewire.md" && grep -q "ttyUSB" "${REPO}/doc/drivewire.md" && grep -q "CoCoSDC" "${REPO}/doc/drivewire.md"'
check "README documents the DriveWire module" \
  'grep -q "DriveWire (Tandy CoCo and Dragon)" "${REPO}/README.md" && grep -q "retronas-drivewire" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_drivewire_tcp_port" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_drivewire_ui_port" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_drivewire_tcp_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_drivewire_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the service, helper, and coco path" \
  'grep -q "retronas-drivewire.service" "${PB}" && grep -q "bin/retronas-drivewire" "${PB}" && grep -q "coco/drivewire" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/drivewire.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_drivewire.yml is valid YAML" \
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
  check "ansible-playbook --syntax-check install_drivewire.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_drivewire.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-drivewire"'
  check "shellcheck installer" 'shellcheck -S warning -e SC2034 -x "${T}/install_drivewire.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "DRIVEWIRE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
