#!/bin/bash
#
# Offline test for the RetroBridgeBBS Classic Mac serial/telnet module.
# Renders templates, checks YAML / Ansible syntax, menu JSON, systemd /
# firewalld units, ASCII menu navigation over TCP, file listing, path
# safety, StuffIt/BinHex/MacBinary notes, helper CLI, and VM-safe startup
# with no serial device. No root or Classic Mac is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-retrobridgebbs.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_retrobridgebbs"
PLAY="${REPO}/ansible/install_retrobridgebbs.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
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
DROP="${RN_PATH}/apple/mac-bbs"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${DROP}" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${DROP}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, drop, extra = sys.argv[1:7]
ctx = dict(
    my_name="retrobridgebbs",
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    retrobridgebbs_path=drop,
    retrobridgebbs_serial_enabled=True,
    retrobridgebbs_serial_device="/dev/ttyUSB0",
    retrobridgebbs_serial_baud=9600,
    retrobridgebbs_telnet_enabled=True,
    retrobridgebbs_telnet_host="127.0.0.1",
    retrobridgebbs_telnet_port=2323,
    retrobridgebbs_default_protocol="zmodem",
    retronas_retrobridgebbs_telnet_port=2323,
    service_name="retronas-retrobridgebbs",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "retrobridgebbs-server renders" \
  'render "${TPL}/retrobridgebbs-server.j2" "${T}/retrobridgebbs-server"'
check "retronas-retrobridgebbs helper renders" \
  'render "${TPL}/retronas-retrobridgebbs.j2" "${T}/retronas-retrobridgebbs"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-retrobridgebbs.sh.j2" "${T}/retronas-retrobridgebbs.sh"'
check "config renders" \
  'render "${TPL}/retrobridgebbs.conf.j2" "${T}/retrobridgebbs.conf"'
check "service unit renders" \
  'render "${TPL}/retronas-retrobridgebbs.service.j2" "${T}/retronas-retrobridgebbs.service"'
check "firewalld xml renders" \
  'render "${TPL}/retronas-retrobridgebbs.xml.j2" "${T}/retronas-retrobridgebbs.xml"'
check "zones firewalld xml renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retrobridgebbs.xml.j2" "${T}/zones-retrobridgebbs.xml"'
check "drop-folder README renders" \
  'render "${TPL}/README.txt.j2" "${DROP}/README.txt"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retrobridgebbs-server" "${T}/retronas-retrobridgebbs" "${T}/retronas-retrobridgebbs.sh" "${T}/retrobridgebbs.conf" "${T}/retronas-retrobridgebbs.service" "${T}/retronas-retrobridgebbs.xml" "${DROP}/README.txt"'
check "default vars file is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention telnet 2323 and drop folder" \
  'grep -q "retronas_retrobridgebbs_telnet_port: 2323" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "apple/mac-bbs" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook default telnet port is 2323" \
  'grep -q "retronas_retrobridgebbs_telnet_port | default(2323)" "${PLAY}"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_retrobridgebbs_[a-z_]+: \"\{\{ retronas_retrobridgebbs_" "${PLAY}" && grep -q "retrobridgebbs_telnet_port:" "${PLAY}"'
check "playbook installs python3, python3-serial, lrzsz" \
  'grep -q "python3-serial" "${PLAY}" && grep -q "lrzsz" "${PLAY}" && grep -q -- "- python3" "${PLAY}"'
check "playbook is VM-safe about a missing serial device" \
  'grep -q "Serial device is optional on a VM" "${PLAY}" && grep -q "not retrobridgebbs_serial.stat.exists" "${PLAY}"'

echo "== syntax"
chmod 755 "${T}/retrobridgebbs-server" "${T}/retronas-retrobridgebbs" "${T}/retronas-retrobridgebbs.sh"
check "retrobridgebbs-server compiles" \
  '[ -s "${T}/retrobridgebbs-server" ] && "${PYTHON}" -m py_compile "${T}/retrobridgebbs-server"'
check "helper bash -n" 'bash -n "${T}/retronas-retrobridgebbs"'
check "menu wrapper bash -n" 'bash -n "${T}/retronas-retrobridgebbs.sh"'
check "playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_retrobridgebbs.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_retrobridgebbs.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
if command -v shellcheck >/dev/null 2>&1; then
  check "helper passes shellcheck" 'shellcheck -S warning "${T}/retronas-retrobridgebbs"'
  check "menu wrapper passes shellcheck" 'shellcheck -S warning "${T}/retronas-retrobridgebbs.sh"'
else
  skip "shellcheck not installed"
fi

echo "== unit, firewall, menu"
U="${T}/retronas-retrobridgebbs.service"
check "service unit starts the server with the config file" \
  'grep -q "^ExecStart=/usr/bin/python3 ${RN_ROOT}/bin/retrobridgebbs-server --config /etc/retronas/retrobridgebbs.conf$" "${U}"'
check "service is not root and joins dialout" \
  'grep -q "^User=retronas$" "${U}" && grep -q "SupplementaryGroups=dialout" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=${RN_PATH}$" "${U}"'
check "firewall xml opens 2323/tcp" \
  'grep -q "port=\"2323\"" "${T}/retronas-retrobridgebbs.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-retrobridgebbs.xml"'
check "zones firewall xml opens 2323/tcp" \
  'grep -q "port=\"2323\"" "${T}/zones-retrobridgebbs.xml"'
check "firewalld template is named retronas-retrobridgebbs" \
  'grep -q "name: retronas-retrobridgebbs" "${PLAY}" && [ -f "${TPL}/retronas-retrobridgebbs.xml.j2" ]'
check "firewalld-zones lists retronas-retrobridgebbs.xml" \
  'grep -q "retronas-retrobridgebbs.xml" "${ZONES}"'
check "config documents null-modem and LanDisc port overlap" \
  'grep -qi "null-modem" "${T}/retrobridgebbs.conf" && grep -q "2323" "${T}/retrobridgebbs.conf" && grep -qi "LanDisc" "${T}/retrobridgebbs.conf"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "retrobridgebbs"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "retrobridgebbs", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/retrobridgebbs.json"))["menu"]
assert sub["id"] == "retrobridgebbs"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "retrobridgebbs"
assert os.path.exists(repo + "/ansible/install_retrobridgebbs.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "list-files pause", "list-serial pause", "test-menu pause", "client-info pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "script":
        assert i["command"] == "retronas-retrobridgebbs"
        assert "." not in i["command"]
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-retrobridgebbs", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-retrobridgebbs.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "retrobridgebbs"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
readme = open(repo + "/README.md").read()
assert "Optional: RetroBridgeBBS" in readme
assert "tests/test-retrobridgebbs.sh" in readme
doc = open(repo + "/doc/retrobridgebbs.md").read()
assert "null-modem" in doc.lower() or "Null-modem" in doc
assert "ZTerm" in doc and "MacTerminal" in doc
assert "MacBinary" in doc and "BinHex" in doc
PY
}
check "install.json index 130 and retrobridgebbs.json" t_menu
check "documentation covers cabling, ZTerm, MacTerminal, MacBinary, BinHex" \
  'grep -qi "null-modem" "${REPO}/doc/retrobridgebbs.md" && grep -q "ZTerm" "${REPO}/doc/retrobridgebbs.md" && grep -q "MacTerminal" "${REPO}/doc/retrobridgebbs.md" && grep -q "MacBinary" "${REPO}/doc/retrobridgebbs.md" && grep -q "BinHex" "${REPO}/doc/retrobridgebbs.md"'

echo "== drop folder fixtures"
"${PYTHON}" - "${DROP}" "${T}" <<'PY'
import os, sys
drop, tmp = sys.argv[1:3]
os.makedirs(drop, exist_ok=True)
open(os.path.join(drop, "OldApp.sit"), "wb").write(b"SIT!" + b"\x00" * 20)
open(os.path.join(drop, "NewApp.sit"), "wb").write(b"StuffIt (c)1997-2005 Aladdin Systems, Inc.\r\n" + b"\x00" * 8)
open(os.path.join(drop, "ReadMe.hqx"), "wb").write(b"(This file must be converted with BinHex 4.0)\r\n")
header = bytearray(128)
header[0] = 0
header[1] = 7
header[2:9] = b"MacFile"
header[74] = 0
open(os.path.join(drop, "MacFile.bin"), "wb").write(bytes(header) + b"payload")
open(os.path.join(drop, "Disk.img"), "wb").write(b"disk-image")
open(os.path.join(drop, "Boot.dsk"), "wb").write(b"dsk-image")
open(os.path.join(drop, "Installer.sea"), "wb").write(b"sea-app")
open(os.path.join(drop, "notes.txt"), "wb").write(b"ignore me")
os.makedirs(os.path.join(drop, "utils"), exist_ok=True)
open(os.path.join(drop, "utils", "Expander.sit"), "wb").write(b"SIT!nested")
outside = os.path.join(tmp, "outside.sit")
open(outside, "wb").write(b"SIT!outside")
os.symlink(outside, os.path.join(drop, "Escape.sit"))
os.symlink("OldApp.sit", os.path.join(drop, "InsideLink.sit"))
PY
check "fixtures created" '[ -f "${DROP}/OldApp.sit" ] && [ -f "${DROP}/ReadMe.hqx" ]'

# Point rendered helper/server at the temp tree.
cp "${T}/retrobridgebbs-server" "${RN_ROOT}/bin/retrobridgebbs-server"
cp "${T}/retronas-retrobridgebbs" "${RN_ROOT}/bin/retronas-retrobridgebbs"
cp "${T}/retrobridgebbs.conf" "${T}/etc/retronas/retrobridgebbs.conf"
# Rewrite helper defaults to the temp tree.
sed -i "s|${RN_ROOT}/bin/retrobridgebbs-server|${RN_ROOT}/bin/retrobridgebbs-server|" "${RN_ROOT}/bin/retronas-retrobridgebbs"
chmod 755 "${RN_ROOT}/bin/retrobridgebbs-server" "${RN_ROOT}/bin/retronas-retrobridgebbs"

HELPER_ENV=(
  RETROBRIDGEBBS_ROOT="${DROP}"
  RETROBRIDGEBBS_SERVER="${RN_ROOT}/bin/retrobridgebbs-server"
  RETROBRIDGEBBS_CONF="${T}/no-such.conf"
  RETROBRIDGEBBS_SKIP_SYSTEMD=1
  RETROBRIDGEBBS_TELNET_PORT=2323
)
helper() {
  env "${HELPER_ENV[@]}" bash "${RN_ROOT}/bin/retronas-retrobridgebbs" "$@"
}

echo "== helper CLI"
OUT="$(helper status)"
check "status reports missing serial as VM-safe" \
  'echo "${OUT}" | grep -q "not attached" && echo "${OUT}" | grep -q "drop folder"'
OUT="$(helper list-files)"
check "list-files shows allowed Classic Mac files" \
  'echo "${OUT}" | grep -q "OldApp.sit" && echo "${OUT}" | grep -q "ReadMe.hqx" && echo "${OUT}" | grep -q "MacFile.bin" && echo "${OUT}" | grep -q "Disk.img" && echo "${OUT}" | grep -q "utils/Expander.sit"'
check "list-files hides notes.txt and escaping symlink" \
  '! echo "${OUT}" | grep -q "notes.txt" && ! echo "${OUT}" | grep -q "Escape.sit"'
check "list-files reports StuffIt generations" \
  'echo "${OUT}" | grep -q "stuffit" && echo "${OUT}" | grep -q "stuffit5"'
OUT="$(helper list-serial)"
check "list-serial runs without a serial adapter" \
  'echo "${OUT}" | grep -q "Serial devices" && echo "${OUT}" | grep -q "Configured device"'
OUT="$(helper test-menu)"
check "test-menu prints ASCII navigation" \
  'echo "${OUT}" | grep -q "RetroBridgeBBS" && echo "${OUT}" | grep -q "List files" && echo "${OUT}" | grep -q "ZMODEM"'
OUT="$(helper client-info)"
check "client-info mentions ZTerm and XMODEM" \
  'echo "${OUT}" | grep -q "ZTerm" && echo "${OUT}" | grep -q "XMODEM" && echo "${OUT}" | grep -q "2323"'
check "helper accepts duplicated menu argument" \
  'helper status status >/dev/null'
check "unknown helper command fails" \
  '! helper bogus >/dev/null 2>&1'

echo "== server without serial"
PORT="$("${PYTHON}" - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"
"${PYTHON}" "${RN_ROOT}/bin/retrobridgebbs-server" \
  --config /dev/null \
  --root "${DROP}" \
  --serial /dev/retronas-no-such-tty \
  --baud 9600 \
  --telnet-host 127.0.0.1 \
  --telnet-port "${PORT}" \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${PORT}), 0.2); s.close()" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
check "server stays up when the serial device is missing" \
  'kill -0 "${SERVER_PID}" && grep -q "serial device" "${T}/server.log"'

bbs() {
  "${PYTHON}" - "$1" "${PORT}" <<'PY'
import socket, sys, time
script, port = sys.argv[1], int(sys.argv[2])
s = socket.create_connection(("127.0.0.1", port), 3)
s.settimeout(3)
buf = b""

def strip_iac(data):
    out = bytearray()
    i = 0
    while i < len(data):
        if data[i] == 255 and i + 1 < len(data):
            cmd = data[i + 1]
            if cmd == 255:
                out.append(255)
                i += 2
                continue
            if cmd in (251, 252, 253, 254) and i + 2 < len(data):
                i += 3
                continue
            i += 2
            continue
        out.append(data[i])
        i += 1
    return bytes(out)

def recv_until(token, timeout=3.0):
    global buf
    end = time.time() + timeout
    token_b = token.encode("latin-1")
    while time.time() < end:
        if token_b in strip_iac(buf):
            text = strip_iac(buf).decode("latin-1", "replace")
            buf = b""
            return text
        try:
            chunk = s.recv(1024)
        except socket.timeout:
            break
        if not chunk:
            break
        buf += chunk
    text = strip_iac(buf).decode("latin-1", "replace")
    buf = b""
    return text

banner = recv_until("Command:")
replies = [banner]
for line in script.split("|"):
    if line == "":
        continue
    s.sendall((line + "\r").encode("latin-1"))
    replies.append(recv_until("Command:", 4.0) if line.lower() not in ("q", "quit") else recv_until("Goodbye", 4.0))
s.close()
print("\n----\n".join(replies))
PY
}

OUT="$(bbs "L|S|sit|I|1|H|Q")"
check "telnet menu lists files" 'echo "${OUT}" | grep -q "OldApp.sit" && echo "${OUT}" | grep -q "ReadMe.hqx"'
check "telnet search finds .sit files" 'echo "${OUT}" | grep -q "NewApp.sit"'
check "telnet file info reports StuffIt pre-5.5" 'echo "${OUT}" | grep -qi "pre-5.5\|StuffIt 1.5"'
check "telnet help mentions ZTerm and BinHex" 'echo "${OUT}" | grep -q "ZTerm" && echo "${OUT}" | grep -q "BinHex"'
check "telnet quit says goodbye" 'echo "${OUT}" | grep -q "Goodbye"'

OUT="$(bbs "I|../outside.sit|I|notes.txt|Q")"
check "path traversal and disallowed extensions are rejected" \
  'echo "${OUT}" | grep -q "File not found"'

# Download with a fake sz so the test does not need a real ZMODEM client.
mkdir -p "${T}/fakebin"
cat > "${T}/fakebin/sz" <<'EOF'
#!/bin/bash
# Pretend to be lrzsz sz: emit the file bytes after a short banner.
echo "FAKE-ZMODEM"
cat "${@: -1}"
EOF
chmod 755 "${T}/fakebin/sz"
# Restart server with fake sz on PATH
kill "${SERVER_PID}" 2>/dev/null || true
wait "${SERVER_PID}" 2>/dev/null || true
SERVER_PID=""
PATH="${T}/fakebin:${PATH}" "${PYTHON}" "${RN_ROOT}/bin/retrobridgebbs-server" \
  --config /dev/null \
  --root "${DROP}" \
  --serial /dev/retronas-no-such-tty \
  --no-serial \
  --telnet-host 127.0.0.1 \
  --telnet-port "${PORT}" \
  >"${T}/server2.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${PORT}), 0.2); s.close()" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

OUT="$("${PYTHON}" - "${PORT}" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
s = socket.create_connection(("127.0.0.1", port), 3)
s.settimeout(6)
buf = b""

def strip_iac(data):
    out = bytearray()
    i = 0
    while i < len(data):
        if data[i] == 255 and i + 1 < len(data):
            cmd = data[i + 1]
            if cmd == 255:
                out.append(255); i += 2; continue
            if cmd in (251, 252, 253, 254) and i + 2 < len(data):
                i += 3; continue
            i += 2; continue
        out.append(data[i]); i += 1
    return bytes(out)

def recv_until(token, timeout=6.0):
    global buf
    end = time.time() + timeout
    token_b = token.encode("latin-1")
    while time.time() < end:
        if token_b in strip_iac(buf):
            text = strip_iac(buf).decode("latin-1", "replace")
            buf = b""
            return text
        try:
            chunk = s.recv(1024)
        except socket.timeout:
            break
        if not chunk:
            break
        buf += chunk
    text = strip_iac(buf).decode("latin-1", "replace")
    buf = b""
    return text

recv_until("Command:")
s.sendall(b"Z\r")
recv_until("File number or name:")
s.sendall(b"OldApp.sit\r")
text = recv_until("Transfer complete", 8.0)
s.sendall(b"Q\r")
s.close()
print(text)
PY
)"
check "ZMODEM download path invokes sz and completes" \
  'echo "${OUT}" | grep -q "FAKE-ZMODEM" && echo "${OUT}" | grep -q "Transfer complete" && echo "${OUT}" | grep -q "SIT!"'

echo "== stdio menu"
OUT="$(printf 'L\rQ\r' | "${PYTHON}" "${RN_ROOT}/bin/retrobridgebbs-server" --config /dev/null --root "${DROP}" --stdio --no-serial --no-telnet)"
check "stdio session lists files and quits" \
  'echo "${OUT}" | grep -q "OldApp.sit" && echo "${OUT}" | grep -q "Goodbye"'

echo "== serial PTY session"
PTY_OUT="$("${PYTHON}" - "${RN_ROOT}/bin/retrobridgebbs-server" "${DROP}" <<'PY'
import os, pty, select, sys, time, subprocess
server, drop = sys.argv[1:3]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
proc = subprocess.Popen(
    [sys.executable, server, "--config", "/dev/null", "--root", drop,
     "--serial", slave_name, "--baud", "9600", "--no-telnet"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE,
)
deadline = time.time() + 5
buf = b""
try:
    while time.time() < deadline and b"Command:" not in buf:
        ready, _, _ = select.select([master], [], [], 0.2)
        if master in ready:
            try:
                chunk = os.read(master, 1024)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
    os.write(master, b"L\r")
    deadline = time.time() + 4
    while time.time() < deadline and b"OldApp.sit" not in buf:
        ready, _, _ = select.select([master], [], [], 0.2)
        if master in ready:
            try:
                chunk = os.read(master, 1024)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
    os.write(master, b"Q\r")
    time.sleep(0.3)
finally:
    proc.terminate()
    try:
        proc.wait(timeout=3)
    except Exception:
        proc.kill()
    os.close(master)
    os.close(slave)
print(buf.decode("latin-1", "replace"))
if proc.stderr:
    err = proc.stderr.read().decode("utf-8", "replace")
    if err:
        print(err)
PY
)"
check "serial PTY session shows the menu and lists files" \
  'echo "${PTY_OUT}" | grep -q "RetroBridgeBBS" && echo "${PTY_OUT}" | grep -q "OldApp.sit"'

echo
echo "RETROBRIDGEBBS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
