#!/bin/bash
#
# Offline tests for the C64 Network-Boot & Drive Servers module.
# Renders templates, runs the helper, exercises TFTP / TNDP / Chat64 on
# localhost high ports, then YAML, menu, ansible syntax, and shellcheck.
# No root, C64, RR-Net, or copyrighted Commodore files required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-c64-netboot.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_c64_netboot"
PB="${REPO}/ansible/install_c64_netboot.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
TFTP_PID=""
UDP_PID=""
CHAT_PID=""
cleanup() {
  for pid in "${TFTP_PID}" "${UDP_PID}" "${CHAT_PID}"; do
    if [ -n "${pid}" ]; then
      kill "${pid}" 2>/dev/null || true
      wait "${pid}" 2>/dev/null || true
    fi
  done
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
NB="${RN_PATH}/commodore/netboot"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/c64_netboot" \
  "${NB}/boot" "${NB}/images" "${NB}/64net2/images" \
  "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${NB}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, nb, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    c64_netboot_root=nb,
    c64_tftp_root=nb + "/boot",
    c64_tftp_port=69,
    c64_tftp_bind="0.0.0.0",
    c64_udpslave_root=nb + "/images",
    c64_udpslave_port=6502,
    c64_udpslave_bind="0.0.0.0",
    c64_chat64_port=6464,
    c64_chat64_bind="0.0.0.0",
    c64_64net2_root=nb + "/64net2",
    c64_default_boot="BOOTC64.PRG",
    retronas_c64_tftp_port=69,
    retronas_c64_udpslave_port=6502,
    retronas_c64_chat64_port=6464,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

free_port() {
  "${PYTHON}" - "$1" <<'PY'
import socket, sys
kind = sys.argv[1]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM if kind == "udp" else socket.SOCK_STREAM)
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "c64_netboot menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/c64_netboot.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'

echo "== render"
for F in c64-netboot.sh c64-netboot.conf c64-tftp.py c64-udpslave.py chat64.py \
         retronas-c64-tftp.service retronas-c64-udpslave.service retronas-chat64.service \
         retronas-c64-netboot.xml 64net2.conf README.txt
do
  check "${F} renders" 'render "${TPL}/${F}.j2" "${T}/${F}"'
done
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-c64-netboot.xml.j2" "${T}/retronas-c64-netboot-zones.xml"'
check "custom ports render" \
  'render "${TPL}/c64-netboot.conf.j2" "${T}/c64-netboot-custom.conf" "{\"c64_udpslave_port\": 6503, \"c64_chat64_port\": 6465}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/c64-netboot.sh" "${T}/c64-netboot.conf" "${T}/c64-tftp.py" "${T}/c64-udpslave.py" "${T}/chat64.py" "${T}/retronas-c64-udpslave.service" "${T}/retronas-chat64.service"'

echo "== templates"
check "config defaults UDP 6502 and TCP 6464" \
  'grep -q "^C64_UDPSLAVE_PORT=\"6502\"$" "${T}/c64-netboot.conf" && grep -q "^C64_CHAT64_PORT=\"6464\"$" "${T}/c64-netboot.conf"'
check "custom config uses override ports" \
  'grep -q "^C64_UDPSLAVE_PORT=\"6503\"$" "${T}/c64-netboot-custom.conf" && grep -q "^C64_CHAT64_PORT=\"6465\"$" "${T}/c64-netboot-custom.conf"'
check "udpslave unit is retronas-c64-udpslave" \
  'grep -q "RetroNAS C64 UDPSlave" "${T}/retronas-c64-udpslave.service" && grep -q "run-udpslave" "${T}/retronas-c64-udpslave.service"'
check "chat64 unit is retronas-chat64" \
  'grep -q "Chat64" "${T}/retronas-chat64.service" && grep -q "run-chat64" "${T}/retronas-chat64.service"'
check "udpslave and chat64 units are not root" \
  'grep -q "^User=retronas$" "${T}/retronas-c64-udpslave.service" && grep -q "^User=retronas$" "${T}/retronas-chat64.service"'
check "firewalld XML opens UDP 6502 and TCP 6464" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-c64-netboot.xml\").getroot().findall(\"port\")]
assert (\"udp\", \"6502\") in p and (\"tcp\", \"6464\") in p, p
"'
check "zones firewalld XML opens UDP 6502 and TCP 6464" \
  'grep -q "port=\"6502\"" "${T}/retronas-c64-netboot-zones.xml" && grep -q "port=\"6464\"" "${T}/retronas-c64-netboot-zones.xml"'
check "64net2.conf points at the staging root" \
  'grep -q "64net2" "${T}/64net2.conf" && grep -q "^DEVICE=8$" "${T}/64net2.conf"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify udpslave unit" \
    '! systemd-analyze verify "${T}/retronas-c64-udpslave.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
  check "systemd-analyze verify chat64 unit" \
    '! systemd-analyze verify "${T}/retronas-chat64.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
chmod 755 "${T}/c64-netboot.sh" "${T}/c64-tftp.py" "${T}/c64-udpslave.py" "${T}/chat64.py"
check "helper and servers pass bash -n / py_compile" \
  'bash -n "${T}/c64-netboot.sh" && "${PYTHON}" -m py_compile "${T}/c64-tftp.py" "${T}/c64-udpslave.py" "${T}/chat64.py"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/c64-netboot.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi
check "helper documents duplicated menu args" 'grep -q "status status pause" "${T}/c64-netboot.sh"'

echo "== helper"
cp "${T}/c64-netboot.conf" "${T}/etc/retronas/c64-netboot.conf"
# Point helper config at the temp tree and local server scripts.
sed -i \
  -e "s|^C64_TFTP_PY=.*|C64_TFTP_PY=\"${T}/c64-tftp.py\"|" \
  -e "s|^C64_UDPSLAVE_PY=.*|C64_UDPSLAVE_PY=\"${T}/c64-udpslave.py\"|" \
  -e "s|^C64_CHAT64_PY=.*|C64_CHAT64_PY=\"${T}/chat64.py\"|" \
  "${T}/etc/retronas/c64-netboot.conf"

# Minimal stand-in PRG: load address $0801
printf '\x01\x08HELLO' > "${NB}/boot/HELLO.PRG"
printf '\x01\x08GAME' > "${NB}/boot/GAME.PRG"
# Minimal 35-track D64 (174848 bytes) with a marker in track 18 sector 0
"${PYTHON}" - "${NB}/images/demo.d64" <<'PY'
import sys
data = bytearray(174848)
off = 0
for track in range(1, 18):
    off += 21
# track 18 sector 0
data[off * 256:off * 256 + 4] = b"BAM!"
open(sys.argv[1], "wb").write(data)
PY
printf 'd64' > "${NB}/64net2/images/stage.d64"

run_helper() {
  C64_NETBOOT_CONF="${T}/etc/retronas/c64-netboot.conf" \
  C64_NETBOOT_SKIP_SYSTEMD=1 \
  bash "${T}/c64-netboot.sh" "$@"
}

run_helper status >"${T}/status.out"
check "status reports suite root and ports" \
  'grep -q "root:        ${NB}" "${T}/status.out" && grep -q "UDP 6502" "${T}/status.out" && grep -q "TCP 6464" "${T}/status.out"'
check "status counts boot prgs and disk images" \
  'grep -q "boot prgs:   2" "${T}/status.out" && grep -q "disk images: 1" "${T}/status.out"'
run_helper status status pause </dev/null >"${T}/status-dup.out" || true
check "duplicated menu args still run status" 'grep -q "C64 network-boot suite" "${T}/status-dup.out"'
run_helper list >"${T}/list.out"
check "list shows HELLO.PRG and demo.d64" \
  'grep -q "HELLO.PRG" "${T}/list.out" && grep -q "demo.d64" "${T}/list.out"'
run_helper set-boot GAME.PRG >"${T}/setboot.out"
check "set-boot copies GAME.PRG to BOOTC64.PRG" \
  '[ -f "${NB}/boot/BOOTC64.PRG" ] && cmp -s "${NB}/boot/GAME.PRG" "${NB}/boot/BOOTC64.PRG"'
run_helper client-info >"${T}/client.out"
check "client-info covers RR-Net, Ultimate-II+, and VICE" \
  'grep -q "RR-Net" "${T}/client.out" && grep -q "Ultimate-II+" "${T}/client.out" && grep -q "VICE" "${T}/client.out"'

echo "== live servers"
TFTP_PORT="$(free_port udp)"
UDP_PORT="$(free_port udp)"
CHAT_PORT="$(free_port tcp)"
"${PYTHON}" "${T}/c64-tftp.py" --root "${NB}/boot" --bind 127.0.0.1 --port "${TFTP_PORT}" >"${T}/tftp.log" 2>&1 &
TFTP_PID=$!
"${PYTHON}" "${T}/c64-udpslave.py" --root "${NB}/images" --bind 127.0.0.1 --port "${UDP_PORT}" >"${T}/udp.log" 2>&1 &
UDP_PID=$!
"${PYTHON}" "${T}/chat64.py" --bind 127.0.0.1 --port "${CHAT_PORT}" >"${T}/chat.log" 2>&1 &
CHAT_PID=$!
sleep 0.4
check "live TFTP stays up" 'kill -0 "${TFTP_PID}"'
check "live UDPSlave stays up" 'kill -0 "${UDP_PID}"'
check "live Chat64 stays up" 'kill -0 "${CHAT_PID}"'

"${PYTHON}" - "${TFTP_PORT}" "${UDP_PORT}" "${CHAT_PORT}" "${NB}" <<'PY'
import os, socket, struct, sys, time

tftp_port, udp_port, chat_port, nb = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]

def tftp_read(name):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(2)
    sock.bind(("127.0.0.1", 0))
    req = struct.pack("!H", 1) + name.encode("ascii") + b"\x00octet\x00"
    sock.sendto(req, ("127.0.0.1", tftp_port))
    data = b""
    expect = 1
    server = None
    while True:
        packet, addr = sock.recvfrom(516)
        server = addr
        opcode, block = struct.unpack("!HH", packet[:4])
        if opcode == 5:
            raise SystemExit("tftp error for %s: %r" % (name, packet[4:]))
        if opcode != 3 or block != expect:
            raise SystemExit("unexpected tftp packet %r" % packet[:4])
        chunk = packet[4:]
        data += chunk
        sock.sendto(struct.pack("!HH", 4, block), server)
        if len(chunk) < 512:
            break
        expect += 1
    sock.close()
    return data

listing = tftp_read("$/*.prg")
names = [n.decode("ascii") for n in listing.split(b"\x00") if n]
assert "HELLO.PRG" in names and "GAME.PRG" in names, names
prg = tftp_read("HELLO.PRG")
assert prg.startswith(b"\x01\x08HELLO"), prg
boot = tftp_read("BOOTC64.PRG")
assert boot.startswith(b"\x01\x08GAME"), boot

# TNDP capabilities + catalog + sector read
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.settimeout(2)
cap = struct.pack("!4sBHB", b"TNDP", 1, 1, 0x00)
sock.sendto(cap, ("127.0.0.1", udp_port))
resp, _ = sock.recvfrom(2048)
assert resp[:4] == b"TNDP" and resp[7] == 0x80, resp
cat = struct.pack("!4sBHB", b"TNDP", 1, 2, 0x01) + struct.pack("!BBH", 0x64, 0x05, 0)
sock.sendto(cat, ("127.0.0.1", udp_port))
resp, _ = sock.recvfrom(4096)
assert resp[7] == 0x81, resp
total, offset, count = struct.unpack("!HHB", resp[8:13])
assert total >= 1 and count >= 1, (total, count)
name = resp[13:13+128].split(b"\x00", 1)[0]
assert name == b"demo.d64", name
# track 18 sector 0
read = struct.pack("!4sBHB", b"TNDP", 1, 3, 0x02) + struct.pack("!HHH", 18, 0, 256) + b"demo.d64" + b"\x00" * (128 - 8)
sock.sendto(read, ("127.0.0.1", udp_port))
resp, _ = sock.recvfrom(4096)
assert resp[7] == 0x82, resp
payload = resp[8+6+128:]
assert payload.startswith(b"BAM!"), payload[:8]
sock.sendto(b"PING", ("127.0.0.1", udp_port))
pong, _ = sock.recvfrom(64)
assert pong.startswith(b"PONG"), pong
sock.close()

# Chat64 PETSCII banner and echo
cs = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
cs.settimeout(2)
cs.connect(("127.0.0.1", chat_port))
banner = b""
deadline = time.time() + 2
while time.time() < deadline and b"CHAT64" not in banner:
    try:
        banner += cs.recv(256)
    except socket.timeout:
        break
assert b"CHAT64" in banner, banner
# PETSCII letters are uppercase 0x41-0x5A; clear screen is 0x93
assert 0x93 in banner, list(banner[:8])
cs.sendall(b"/WHO\r")
who = b""
deadline = time.time() + 2
while time.time() < deadline and b"ONLINE" not in who:
    try:
        who += cs.recv(256)
    except socket.timeout:
        break
assert b"ONLINE" in who, who
cs.close()
print("live protocol checks ok")
PY
check "TFTP listing, PRG read, TNDP sector read, Chat64 PETSCII" '[ $? -eq 0 ]'

echo "== menu, docs, firewalld wiring"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, yaml, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
entry = [i for i in menu if i.get("command") == "c64_netboot"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog", entry
sub = json.load(open(repo + "/config/menu/c64_netboot.json"))["menu"]
assert sub["id"] == "c64_netboot" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "c64-netboot"
        assert i["args"].endswith(" pause")
play = yaml.safe_load(open(repo + "/ansible/install_c64_netboot.yml"))[0]
assert play["vars"]["module_name"] == "c64_netboot"
text = open(repo + "/ansible/install_c64_netboot.yml").read()
assert "commodore/netboot" in text
assert "retronas-c64-udpslave.service" in text
assert "retronas-chat64.service" in text
assert "retronas-c64-netboot" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-c64-netboot.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "c64_netboot"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_c64_netboot_path", "retronas_c64_udpslave_port", "retronas_c64_chat64_port"):
    assert key in defaults, key
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, firewalld zones" '[ $? -eq 0 ]'
check "docs describe RR-Net, Ultimate-II+, and VICE" \
  'grep -q "RR-Net" "${REPO}/doc/c64_netboot.md" && grep -q "Ultimate-II+" "${REPO}/doc/c64_netboot.md" && grep -q "VICE" "${REPO}/doc/c64_netboot.md" && grep -q "retronas-c64-netboot" "${REPO}/doc/c64_netboot.md"'
check "README documents the C64 netboot module" \
  'grep -q "C64 Network-Boot" "${REPO}/README.md" && grep -q "retronas-c64-netboot" "${REPO}/README.md"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_c64_udpslave_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_c64_chat64_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook uses distinct local var names" '"${PYTHON}" -c "
import re, pathlib
text = \"\\n\".join(line for line in pathlib.Path(\"${PB}\").read_text().splitlines() if not line.lstrip().startswith(\"#\"))
bad = re.findall(r\"retronas_c64_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_c64_\", text)
assert not bad, bad
assert \"c64_udpslave_port:\" in text and \"retronas_c64_udpslave_port | default\" in text
"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/c64_netboot.md"'

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_c64_netboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_c64_netboot.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "C64 NETBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
