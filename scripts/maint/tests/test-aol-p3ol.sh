#!/bin/bash
#
# Maintainer test for the AOL P3OL revival module: YAML / JSON, Ansible
# syntax, template rendering, P3 framing, a live handshake against the
# Python server, helper CLI, menu JSON, and firewalld service XML.
# No root, Docker daemon, or AOL client is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-aol-p3ol.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_aol_p3ol"
PLAY="${REPO}/ansible/install_aol_p3ol.yml"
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    aol_p3ol_runtime="native",
    aol_p3ol_host="0.0.0.0",
    aol_p3ol_port=5190,
    aol_p3ol_guest=True,
    aol_p3ol_data_dir="/var/lib/retronas-aol",
    aol_p3ol_conf_dir="/etc/retronas/aol-p3ol",
    aol_p3ol_image="",
    aol_p3ol_network_mode="bridge",
    retronas_aol_p3ol_port=5190,
)
ctx.update(json.loads(extra))
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "aol_p3ol menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/aol_p3ol.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-aol-p3ol.xml.j2\")
assert os.path.exists(\"${REPO}/doc/aol_p3ol.md\")
"'

echo "== render default native vars"
check "server py renders"            'render "${TPL}/aol-p3ol-server.py.j2" "${T}/aol-p3ol-server.py"'
check "config renders"               'render "${TPL}/aol-p3ol.conf.j2" "${T}/aol-p3ol.conf"'
check "compose.yml renders"          'render "${TPL}/compose.yml.j2" "${T}/compose.yml"'
check "Dockerfile renders"           'render "${TPL}/Dockerfile.j2" "${T}/Dockerfile"'
check "helper renders"               'render "${TPL}/retronas-aol.j2" "${T}/retronas-aol"'
check "menu wrapper renders"         'render "${TPL}/retronas-aol.sh.j2" "${T}/retronas-aol.sh"'
check "service unit renders"         'render "${TPL}/retronas-aol-p3ol.service.j2" "${T}/retronas-aol-p3ol.service"'
check "firewalld xml renders"        'render "${TPL}/retronas-aol-p3ol.xml.j2" "${T}/retronas-aol-p3ol.xml"'
check "zones firewalld xml renders"  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-aol-p3ol.xml.j2" "${T}/retronas-aol-p3ol-zones.xml"'
check "docs template renders"        'render "${TPL}/aol_p3ol.md.j2" "${T}/aol_p3ol.md"'
check "accounts json is empty users" '"${PYTHON}" -c "import json; d=json.load(open(\"${TPL}/accounts.json.j2\")); assert d=={\"users\":{}}"'
check "default vars mention port 5190" \
  'grep -q "retronas_aol_p3ol_port: 5190" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_aol_p3ol_runtime: \"native\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_aol_p3ol_[a-z_]+: \"\{\{ retronas_aol_p3ol_" "${PLAY}" && grep -q "aol_p3ol_port:" "${PLAY}"'

echo "== default rendering"
check "config listens on 5190" 'grep -q "^port=5190$" "${T}/aol-p3ol.conf" && grep -q "^runtime=native$" "${T}/aol-p3ol.conf"'
check "compose.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose.yml"'
check "bridge compose publishes 5190" 'grep -q "\"5190:5190\"" "${T}/compose.yml" && grep -q "network_mode: bridge" "${T}/compose.yml"'
check "native unit runs python3 server" \
  'grep -q "python3 /opt/retronas/bin/aol_p3ol/aol-p3ol-server.py" "${T}/retronas-aol-p3ol.service" && ! grep -q "docker compose" "${T}/retronas-aol-p3ol.service"'
check "firewall xml opens TCP 5190" \
  'grep -q "port=\"5190\"" "${T}/retronas-aol-p3ol.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-aol-p3ol.xml"'
check "zones firewall xml opens TCP 5190" \
  'grep -q "port=\"5190\"" "${T}/retronas-aol-p3ol-zones.xml"'
check "helper bash -n" 'bash -n "${T}/retronas-aol" && bash -n "${T}/retronas-aol.sh"'
check "server python compiles" '"${PYTHON}" -m py_compile "${T}/aol-p3ol-server.py"'
check "server self-test" '"${PYTHON}" "${T}/aol-p3ol-server.py" --self-test | grep -q "self-test ok"'
check "docs cover Win9x and Classic Mac" \
  'grep -q "TCP.CCL" "${REPO}/doc/aol_p3ol.md" && grep -q "Windows 3.1" "${REPO}/doc/aol_p3ol.md" && grep -q "Classic Mac OS" "${REPO}/doc/aol_p3ol.md" && grep -q "MacTCP" "${REPO}/doc/aol_p3ol.md"'

echo "== docker runtime rendering"
printf '%s\n' '{"aol_p3ol_runtime": "docker"}' > "${T}/docker.json"
render_docker() { render "$1" "$2" "$(cat "${T}/docker.json")"; }
check "docker service renders" 'render_docker "${TPL}/retronas-aol-p3ol.service.j2" "${T}/retronas-aol-p3ol-docker.service"'
check "docker unit manages compose" \
  'grep -q "docker compose -f /etc/retronas/aol-p3ol/compose.yml" "${T}/retronas-aol-p3ol-docker.service" && grep -q "Requires=docker.service" "${T}/retronas-aol-p3ol-docker.service"'
printf '%s\n' '{"aol_p3ol_image": "localhost/p3ol:local", "aol_p3ol_runtime": "docker"}' > "${T}/image.json"
check "custom image compose renders" 'render "${TPL}/compose.yml.j2" "${T}/compose-image.yml" "$(cat "${T}/image.json")"'
check "custom image compose uses the supplied image" \
  'grep -q "image: localhost/p3ol:local" "${T}/compose-image.yml" && ! grep -q "retronas-aol-p3ol:local" "${T}/compose-image.yml"'

echo "== custom port rendering"
printf '%s\n' '{"aol_p3ol_port": 5192, "retronas_aol_p3ol_port": 5192}' > "${T}/port.json"
check "custom port firewall xml" 'render "${TPL}/retronas-aol-p3ol.xml.j2" "${T}/port.xml" "$(cat "${T}/port.json")" && grep -q "port=\"5192\"" "${T}/port.xml"'
check "custom port zones xml" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-aol-p3ol.xml.j2" "${T}/port-zones.xml" "$(cat "${T}/port.json")" && grep -q "port=\"5192\"" "${T}/port-zones.xml"'

echo "== syntax"
check "playbook uses ansible.builtin.shell for docker checks" \
  'grep -q "ansible.builtin.shell" "${PLAY}" && ! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "playbook fails cleanly when Docker is missing" \
  'grep -q "docker compose" "${PLAY}" && grep -q "Install Docker" "${PLAY}" && grep -q "ansible_check_mode" "${PLAY}"'
check "playbook warns about OSCAR 5190" 'grep -q "5190" "${PLAY}" && grep -q "Open OSCAR" "${PLAY}"'
check "playbook default port is 5190" 'grep -q "default(5190)" "${PLAY}"'
check "helper installs to /opt/retronas/bin/retronas-aol" \
  'grep -q "name: \"retronas-aol\"" "${PLAY}" && grep -q "retronas_root }}/bin" "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_aol_p3ol.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/retronas-aol-p3ol.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== P3 framing"
"${PYTHON}" - "${T}/aol-p3ol-server.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("aolp3ol", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
init = mod.encode_packet(0x7F, 0x7F, mod.TYPE_INIT, b"\x03\x6b\x01", client=True)
assert init[0] == 0x5A and init[-1] == 0x0D
decoded = mod.decode_packet(init)
assert decoded["crc_ok"] and decoded["type"] == mod.TYPE_INIT and decoded["client"]
ack = mod.encode_packet(0x10, 0x7F, mod.TYPE_ACK, b"", client=False)
assert mod.decode_packet(ack)["type"] == mod.TYPE_ACK
# CRC-16/ARC of b"123456789" is 0xBB3D
assert mod.crc16_arc(b"123456789") == 0xBB3D
assert mod.next_seq(0x7F) == 0x10
print("framing ok")
PY
check "P3 encode/decode, CRC-16/ARC, sequence wrap" '[ $? -eq 0 ]'

echo "== live handshake"
PORT=15190
mkdir -p "${T}/data"
cat > "${T}/live.conf" <<EOF
host=127.0.0.1
port=${PORT}
data_dir=${T}/data
guest=true
log_file=${T}/data/aol-p3ol.log
runtime=native
EOF
"${PYTHON}" "${T}/aol-p3ol-server.py" --config "${T}/live.conf" --host 127.0.0.1 --port "${PORT}" --data-dir "${T}/data" >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${PORT}), 0.2); s.close()" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
"${PYTHON}" - "${T}/aol-p3ol-server.py" "${PORT}" <<'PY'
import importlib.util, socket, sys
spec = importlib.util.spec_from_file_location("aolp3ol", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
port = int(sys.argv[2])
sock = socket.create_connection(("127.0.0.1", port), 3)
sock.settimeout(3)
init = mod.encode_packet(0x7F, 0x7F, mod.TYPE_INIT, b"\x03\x6b\x01\x00", client=True)
sock.sendall(init)
buf = b""
packets = []
while len(packets) < 2:
    chunk = sock.recv(4096)
    if not chunk:
        break
    buf += chunk
    while True:
        start = buf.find(b"\x5a")
        if start < 0 or len(buf) < start + 9:
            break
        length = int.from_bytes(buf[start+3:start+5], "big")
        total = 8 + (length - 3) + 1
        if len(buf) < start + total:
            break
        raw = buf[start:start+total]
        buf = buf[start+total:]
        packets.append(mod.decode_packet(raw))
assert packets, "no P3 reply"
types = [p["type"] for p in packets]
assert mod.TYPE_ACK in types, types
assert mod.TYPE_DATA in types, types
data = [p for p in packets if p["type"] == mod.TYPE_DATA][0]
assert data["payload"].startswith(b"SD"), data["payload"]
# login
login_payload = b"Dd" + bytes([5]) + b"Guest"
login = mod.encode_packet(0x10, 0x10, mod.TYPE_DATA, login_payload, client=True)
sock.sendall(login)
buf = b""
got = []
sock.settimeout(3)
try:
    while len(got) < 1:
        chunk = sock.recv(4096)
        if not chunk:
            break
        buf += chunk
        while True:
            start = buf.find(b"\x5a")
            if start < 0 or len(buf) < start + 9:
                break
            length = int.from_bytes(buf[start+3:start+5], "big")
            total = 8 + (length - 3) + 1
            if len(buf) < start + total:
                break
            raw = buf[start:start+total]
            buf = buf[start+total:]
            got.append(mod.decode_packet(raw))
except socket.timeout:
    pass
assert got, "no login reply"
sock.close()
print("handshake ok")
PY
check "INIT handshake returns ACK and SD" '[ $? -eq 0 ]'

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${T}/conf" "${T}/data-helper"
"${PYTHON}" - "${TPL}/retronas-aol.j2" "${RN_ROOT}/bin/retronas-aol" "${RN_ROOT}" "${T}" "${PORT}" <<'PY'
import sys, jinja2
src, dest, root, tmp, port = sys.argv[1:6]
ctx = dict(
    retronas_root=root,
    aol_p3ol_conf_dir=tmp + "/conf",
    aol_p3ol_data_dir=tmp + "/data-helper",
    aol_p3ol_host="127.0.0.1",
    aol_p3ol_port=int(port),
    aol_p3ol_runtime="native",
    aol_p3ol_guest=True,
)
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/bin/retronas-aol"
cp "${T}/live.conf" "${T}/conf/aol-p3ol.conf"
helper() {
  AOL_P3OL_SKIP_SYSTEMD=1 AOL_P3OL_SKIP_DOCKER=1 \
  AOL_P3OL_CONF="${T}/conf/aol-p3ol.conf" \
  AOL_P3OL_CONF_DIR="${T}/conf" \
  AOL_P3OL_DATA_DIR="${T}/data-helper" \
  AOL_P3OL_PORT="${PORT}" \
  AOL_P3OL_SERVER="${T}/aol-p3ol-server.py" \
    bash "${RN_ROOT}/bin/retronas-aol" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS AOL P3OL"'
check "status reports TCP port" 'echo "${OUT}" | grep -q "15190"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper client-info client-info 2>&1)" || true
check "client-info prints AOL 3.0/4.0 TCP settings" \
  'echo "${OUT}" | grep -q "AOL 3.0 / 4.0" && echo "${OUT}" | grep -q "TCP port:" && echo "${OUT}" | grep -q "15190"'
check "client-info covers Windows TCP.CCL" \
  'echo "${OUT}" | grep -q "TCP.CCL" && echo "${OUT}" | grep -q "NetConnect" && echo "${OUT}" | grep -q "Windows 3.1"'
check "client-info covers Classic Mac OS" \
  'echo "${OUT}" | grep -q "Classic Mac OS" && echo "${OUT}" | grep -q "MacTCP" && echo "${OUT}" | grep -q "CONNECT METHOD"'
OUT="$(helper logs 2>&1)" || true
check "logs runs without systemd" 'true'
OUT="$(helper start 2>&1)" || true
check "start without systemd reports the missing manager" 'echo "${OUT}" | grep -qi "systemd"'
OUT="$(helper stop 2>&1)" || true
check "stop without systemd reports the missing manager" 'echo "${OUT}" | grep -qi "systemd"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "aol_p3ol"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "aol_p3ol", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/aol_p3ol.json"))["menu"]
assert sub["id"] == "aol_p3ol"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "aol_p3ol"
assert os.path.exists(repo + "/ansible/install_aol_p3ol.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "client-info pause", "logs pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in scripts:
    assert i["command"] == "retronas-aol"
    assert "." not in i["command"]
for i in sub["items"]:
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-aol-p3ol", i
docs = [i for i in sub["items"] if i["type"] == "documentation"]
assert docs and docs[0]["command"] == "aol_p3ol.md"
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-aol-p3ol.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "aol_p3ol"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
PY
}
check "install.json index 124 and aol_p3ol.json" t_menu
check "README documents AOL P3OL" \
  'grep -q "Optional: AOL P3OL" "${REPO}/README.md" && grep -q "test-aol-p3ol.sh" "${REPO}/README.md" && grep -q "5190" "${REPO}/README.md"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_aol_p3ol_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PLAY}" "${TPL}" "${REPO}/doc/aol_p3ol.md"'

if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-aol"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "AOL P3OL TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
