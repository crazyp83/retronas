#!/bin/bash
#
# Offline tests for the NeXT Legacy bootpd + PDP-11 TU58FS module.
# Renders templates, registers a BOOTP host, mounts a stand-in .dsk,
# speaks TU58 RSP over TCP, checks BOOTP replies, menus, firewalld XML,
# and ansible syntax. No NeXT, PDP-11, or copyrighted images required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-next-pdp11.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_next_pdp11"
PB="${REPO}/ansible/install_next_pdp11.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
BOOTPD_PID=""
TU58_PID=""
cleanup() {
  if [ -n "${BOOTPD_PID}" ]; then
    kill "${BOOTPD_PID}" 2>/dev/null || true
    wait "${BOOTPD_PID}" 2>/dev/null || true
  fi
  if [ -n "${TU58_PID}" ]; then
    kill "${TU58_PID}" 2>/dev/null || true
    wait "${TU58_PID}" 2>/dev/null || true
  fi
  chmod -R u+w "${T}" 2>/dev/null || true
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
NEXT_PATH="${RN_PATH}/next/netboot"
TU58_PATH="${RN_PATH}/pdp11/tu58"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${NEXT_PATH}" "${TU58_PATH}/images" \
  "${T}/etc/retronas" "${T}/state"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${NEXT_PATH}" "${TU58_PATH}" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, root, rpath, next_path, tu58_path, extra = sys.argv[1:8]
v = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    next_netboot_dir=next_path,
    pdp11_tu58_dir=tu58_path,
    next_server_ip="192.168.1.10",
    next_subnet="255.255.255.0",
    next_gateway="192.168.1.1",
    next_bootfile="mach",
    tu58_port=8125,
    tu58_serial="",
    tu58_baud=38400,
    tu58_bind="127.0.0.1",
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "next_pdp11 menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/next_pdp11.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))
play = [p for p in v if isinstance(p, dict) and \"vars\" in p][0]
need = [t[\"name\"] for t in play[\"vars\"][\"templates\"]] + [n[\"name\"] + \".xml\" for n in play[\"vars\"][\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${TPL}/next-README.txt.j2\")
assert os.path.exists(\"${TPL}/tu58-README.txt.j2\")
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-next-pdp11.xml.j2\")
"'

echo "== render"
check "helper CLI renders" 'render "${TPL}/retronas-next-pdp11.j2" "${RN_ROOT}/bin/retronas-next-pdp11" && chmod 0755 "${RN_ROOT}/bin/retronas-next-pdp11"'
check "menu wrapper renders" 'render "${TPL}/next-pdp11.sh.j2" "${RN_ROOT}/scripts/next-pdp11.sh" && chmod 0755 "${RN_ROOT}/scripts/next-pdp11.sh"'
check "bootpd daemon renders" 'render "${TPL}/next-bootpd.py.j2" "${RN_ROOT}/scripts/next-bootpd.py" && chmod 0755 "${RN_ROOT}/scripts/next-bootpd.py"'
check "tu58fs daemon renders" 'render "${TPL}/tu58fs.py.j2" "${RN_ROOT}/scripts/tu58fs.py" && chmod 0755 "${RN_ROOT}/scripts/tu58fs.py"'
check "config renders" 'render "${TPL}/next-pdp11.conf.j2" "${T}/etc/retronas/next-pdp11.conf"'
check "tu58fs unit renders" 'render "${TPL}/retronas-tu58fs.service.j2" "${T}/retronas-tu58fs.service"'
check "bootpd unit renders" 'render "${TPL}/retronas-next-bootpd.service.j2" "${T}/retronas-next-bootpd.service"'
check "firewalld service renders" 'render "${TPL}/retronas-next-pdp11.xml.j2" "${T}/retronas-next-pdp11.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-next-pdp11.xml.j2" "${T}/retronas-next-pdp11-zones.xml" "{\"retronas_tu58_port\": 8125}"'
check "NeXT README renders" 'render "${TPL}/next-README.txt.j2" "${NEXT_PATH}/README.txt"'
check "TU58 README renders" 'render "${TPL}/tu58-README.txt.j2" "${TU58_PATH}/README.txt"'
check "rendered files have no leftover jinja" \
  '! grep -q "{{" "${RN_ROOT}/bin/retronas-next-pdp11" "${RN_ROOT}/scripts/next-bootpd.py" "${RN_ROOT}/scripts/tu58fs.py" "${T}/etc/retronas/next-pdp11.conf" "${T}/retronas-next-pdp11.xml"'

# Point the helper at the temp tree.
CONF="${T}/etc/retronas/next-pdp11.conf"
# Rewrite paths in the rendered conf so prepare uses the temp folders.
cat > "${CONF}" <<EOF
NEXT_PATH="${NEXT_PATH}"
TU58_PATH="${TU58_PATH}"
NEXT_SERVER_IP="192.168.1.10"
NEXT_SUBNET="255.255.255.0"
NEXT_GATEWAY="192.168.1.1"
NEXT_BOOTFILE="mach"
TU58_PORT="18125"
TU58_BIND="127.0.0.1"
TU58_SERIAL=""
TU58_BAUD="38400"
NEXT_BOOTP_ENABLE="0"
EOF

HELPER="${RN_ROOT}/bin/retronas-next-pdp11"
export NEXT_PDP11_CONF="${CONF}"
export NEXT_PDP11_STATE="${T}/state"

echo "== helper prepare / hosts / drives"
check "prepare creates bootptab, dnsmasq, NFS snippet, TFTP staging" \
  '"${HELPER}" prepare >/dev/null && [ -f "${NEXT_PATH}/bootptab" ] && [ -f "${NEXT_PATH}/dnsmasq-next.conf" ] && [ -f "${NEXT_PATH}/exports.nfsv2" ] && [ -d "${NEXT_PATH}/private/tftpboot" ]'
check "bootptab starts with TFTP dir and default mach" \
  'awk "NF && \$1 !~ /^#/ {print; c++} c==2 {exit}" "${NEXT_PATH}/bootptab" | grep -q "private/tftpboot" && awk "NF && \$1 !~ /^#/ {print; c++} c==2 {exit}" "${NEXT_PATH}/bootptab" | tail -1 | grep -qx mach'
check "dnsmasq drop-in enables TFTP and boot file mach" \
  'grep -q "^enable-tftp$" "${NEXT_PATH}/dnsmasq-next.conf" && grep -q "tftp-root=${NEXT_PATH}/private/tftpboot" "${NEXT_PATH}/dnsmasq-next.conf" && grep -q "dhcp-boot=mach" "${NEXT_PATH}/dnsmasq-next.conf"'
check "NFS snippet exports Clients for NFSv2" \
  'grep -q "${NEXT_PATH}/Clients" "${NEXT_PATH}/exports.nfsv2" && grep -q "NFSv2" "${NEXT_PATH}/exports.nfsv2"'
check "next-add-host registers a client" \
  '"${HELPER}" next-add-host nextcube1 00:00:0f:01:02:03 192.168.1.50 mach >/dev/null && grep -q "nextcube1 00:00:0f:01:02:03 192.168.1.50 mach" "${NEXT_PATH}/hosts.db"'
check "next-list shows the new host" \
  '"${HELPER}" next-list | grep -q nextcube1'
check "bootptab has NeXT table row and vm=auto stanza" \
  'grep -q "nextcube1 1 00:00:0f:01:02:03 192.168.1.50 mach" "${NEXT_PATH}/bootptab" && grep -q "vm=auto" "${NEXT_PATH}/bootptab" && grep -q "ha=00000f010203" "${NEXT_PATH}/bootptab"'
check "dnsmasq drop-in has the host MAC" \
  'grep -q "dhcp-host=00:00:0f:01:02:03" "${NEXT_PATH}/dnsmasq-next.conf"'
check "next-add-host rejects a bad MAC" \
  '! "${HELPER}" next-add-host bad not-a-mac 192.168.1.51 mach >/dev/null 2>&1'

# Stand-in 262144-byte TU58 image with a marker in block 0.
"${PYTHON}" - "${TU58_PATH}/images/rt11.dsk" <<'PY'
import sys
path = sys.argv[1]
data = bytearray(262144)
data[0:8] = b"RETRODD0"
open(path, "wb").write(data)
PY
check "tu58-mount maps drive 0 to the stand-in image" \
  '"${HELPER}" tu58-mount 0 rt11.dsk >/dev/null && grep -q "^0 ${TU58_PATH}/images/rt11.dsk w$" "${TU58_PATH}/drives.conf"'
check "tu58-list shows the image and DD0" \
  '"${HELPER}" tu58-list | grep -q rt11.dsk && "${HELPER}" tu58-list | grep -q "DD0:"'
check "tu58-mount rejects a non dsk/tap file" \
  'echo x > "${TU58_PATH}/images/notes.txt" && ! "${HELPER}" tu58-mount 1 notes.txt >/dev/null 2>&1'
check "client-info documents ben, Previous, DD0, SimH, TCP 8125" \
  '"${HELPER}" client-info | grep -q "ben" && "${HELPER}" client-info | grep -q Previous && "${HELPER}" client-info | grep -q "DD0:" && "${HELPER}" client-info | grep -q SimH && "${HELPER}" client-info | grep -q 8125'
check "status reports folders and BOOTP disabled" \
  '"${HELPER}" status | grep -q "NeXT folder" && "${HELPER}" status | grep -q "BOOTP enable:  no"'

echo "== TU58 RSP over TCP"
TU58_PORT=18125
"${PYTHON}" "${RN_ROOT}/scripts/tu58fs.py" --config "${CONF}" --port "${TU58_PORT}" --bind 127.0.0.1 \
  >"${T}/tu58fs.log" 2>&1 &
TU58_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${TU58_PORT}), 0.2); s.close()" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
check "tu58fs accepts INIT, READ block 0, WRITE, READ back" '"${PYTHON}" - "${TU58_PORT}" <<'"'"'PY'"'"'
import socket, sys

def checksum(data):
    buf = data if len(data) % 2 == 0 else data + b"\x00"
    total = 0
    for i in range(0, len(buf), 2):
        total += buf[i] | (buf[i+1] << 8)
        total = (total & 0xFFFF) + (total >> 16)
    return total & 0xFFFF

def pack(payload):
    c = checksum(payload)
    return payload + bytes((c & 0xFF, (c >> 8) & 0xFF))

def cmd(op, unit, count, block):
    body = bytes((2, 10, op, 0, unit, 0, 0, 0, count & 0xFF, (count >> 8) & 0xFF, block & 0xFF, (block >> 8) & 0xFF))
    return pack(body)

def recv_exact(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise SystemExit("short read")
        buf += chunk
    return buf

port = int(sys.argv[1])
s = socket.create_connection(("127.0.0.1", port), 2)
s.settimeout(2)
s.sendall(b"\x04")
assert recv_exact(s, 1) == b"\x10", "INIT must return CONTINUE"
s.sendall(cmd(2, 0, 512, 0))
data = b""
while len(data) < 512:
    flag = recv_exact(s, 1)[0]
    assert flag == 1, flag
    n = recv_exact(s, 1)[0]
    chunk = recv_exact(s, n + 2)
    data += chunk[:n]
assert data[:8] == b"RETRODD0", data[:8]
end = recv_exact(s, 14)
assert end[0] == 2 and end[2] == 0x40 and end[3] == 0, end
payload = b"HELLO-TU58-WRITE"
s.sendall(cmd(3, 0, len(payload), 1))
assert recv_exact(s, 1) == b"\x10"
s.sendall(pack(bytes((1, len(payload))) + payload))
end = recv_exact(s, 14)
assert end[3] == 0, end
s.sendall(cmd(2, 0, len(payload), 1))
flag = recv_exact(s, 1)[0]
n = recv_exact(s, 1)[0]
chunk = recv_exact(s, n + 2)
assert chunk[:n] == payload, chunk[:n]
end = recv_exact(s, 14)
assert end[3] == 0
s.close()
print("rsp ok")
PY'
check "tu58fs log mentions the listen port" 'grep -q "18125" "${T}/tu58fs.log"'

echo "== NeXT BOOTP reply"
BOOTP_PORT=18067
"${PYTHON}" "${RN_ROOT}/scripts/next-bootpd.py" --config "${CONF}" --bind 127.0.0.1 --port "${BOOTP_PORT}" \
  >"${T}/bootpd.log" 2>&1 &
BOOTPD_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if grep -q "listening" "${T}/bootpd.log" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
check "BOOTP reply for a registered NeXT MAC carries IP and mach" '"${PYTHON}" - "${BOOTP_PORT}" <<'"'"'PY'"'"'
import socket, struct, sys

def bootp_request(mac_hex, rfc1048=False):
    mac = bytes.fromhex(mac_hex)
    pkt = struct.pack("!BBBBIHH", 1, 1, 6, 0, 0xAABBCCDD, 0, 0x8000)
    pkt += b"\x00" * 16
    pkt += mac + b"\x00" * 10
    pkt += b"\x00" * 64
    pkt += b"\x00" * 128
    if rfc1048:
        pkt += b"\x63\x82\x53\x63" + b"\xff"
        pkt = pkt.ljust(300, b"\x00")
    else:
        pkt += b"\x00" * 64
    return pkt

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(2)
s.bind(("127.0.0.1", 0))
s.sendto(bootp_request("00000f010203", rfc1048=False), ("127.0.0.1", port))
data, _ = s.recvfrom(2048)
assert data[0] == 2, data[0]
yiaddr = socket.inet_ntoa(data[16:20])
assert yiaddr == "192.168.1.50", yiaddr
bootfile = data[108:236].split(b"\x00", 1)[0]
assert bootfile == b"mach", bootfile
# classic NeXT request: no DHCP magic in the reply
assert not data[236:].startswith(b"\x63\x82\x53\x63")
s.sendto(bootp_request("00000f010203", rfc1048=True), ("127.0.0.1", port))
data, _ = s.recvfrom(2048)
assert data[236:].startswith(b"\x63\x82\x53\x63")
# unknown MAC is ignored
s.sendto(bootp_request("00000f000000", rfc1048=False), ("127.0.0.1", port))
try:
    s.recvfrom(2048)
    raise SystemExit("unknown MAC should be ignored")
except socket.timeout:
    pass
s.close()
print("bootp ok")
PY'

echo "== playbook, menus, zones, defaults, README and doc"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = [p for p in yaml.safe_load(open(repo + "/ansible/install_next_pdp11.yml")) if isinstance(p, dict) and "vars" in p][0]
assert play["vars"]["module_name"] == "next_pdp11"
text = open(repo + "/ansible/install_next_pdp11.yml").read()
assert "next/netboot" in text
assert "pdp11/tu58" in text
assert "retronas-tu58fs.service" in text
assert "retronas-next-pdp11" in text
assert "private/tftpboot" in text or "next_netboot_dir" in text
bad = __import__("re").findall(r"retronas_tu58_port:\s*\"\{\{\s*retronas_tu58_port", text)
assert not bad, bad
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-next-pdp11.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "next_pdp11"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_tu58_port", "retronas_next_bootfile", "retronas_pdp11_tu58_path"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: NeXT bootpd and PDP-11 TU58FS" in readme
assert "8125" in readme and "ben" in readme
doc = open(repo + "/doc/next_pdp11.md").read()
assert "ben" in doc and "Previous" in doc and "DD0:" in doc and "SimH" in doc
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "next_pdp11"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/next_pdp11.json"))["menu"]
assert sub["id"] == "next_pdp11" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "next-pdp11"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_next_pdp11/next-pdp11.sh.j2")
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults, README and doc" '[ $? -eq 0 ]'
check "install.json index 130" 'grep -q "\"index\": \"130\"" "${REPO}/config/menu/install.json" && grep -q "\"command\": \"next_pdp11\"" "${REPO}/config/menu/install.json"'
check "update-retronas_vars.sh copies the new keys" \
  'grep -q "retronas_tu58_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_next_bootfile" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "firewalld XML opens UDP 67/69 and TCP 8125" \
  'grep -q "protocol=\"udp\" port=\"67\"" "${T}/retronas-next-pdp11.xml" && grep -q "protocol=\"udp\" port=\"69\"" "${T}/retronas-next-pdp11.xml" && grep -q "protocol=\"tcp\" port=\"8125\"" "${T}/retronas-next-pdp11.xml"'
check "multinic test expects retronas-next-pdp11.xml" \
  'grep -q "retronas-next-pdp11.xml" "${REPO}/scripts/maint/tests/test-firewalld-multinic.sh"'

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_next_pdp11.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_next_pdp11.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${RN_ROOT}/bin/retronas-next-pdp11"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "NEXT PDP11 TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
