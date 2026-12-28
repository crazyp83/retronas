#!/bin/bash
#
# Maintainer test for the 3DS CIAServer module: renders templates, checks
# playbook YAML and Ansible syntax, HTTP index/download/Range/traversal,
# FBI servefiles payload format, helper CLI, and menu JSON.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_3ds_ciaserver"
PLAY="${REPO}/ansible/install_3ds_ciaserver.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
FBI_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  if [ -n "${FBI_PID}" ] && kill -0 "${FBI_PID}" 2>/dev/null; then
    kill "${FBI_PID}" 2>/dev/null || true
    wait "${FBI_PID}" 2>/dev/null || true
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
  "${PYTHON}" - "$1" "$2" <<'PY'
import sys, jinja2
src, dest = sys.argv[1:3]
ctx = dict(
    my_name="3ds_ciaserver",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    ciaserver_host="0.0.0.0",
    ciaserver_port=8100,
    ciaserver_base_url="",
    ciaserver_root="/data/retronas/3ds",
    ciaserver_fbi_port=5000,
    retronas_3ds_ciaserver_port=8100,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render default vars"
check "3ds-ciaserver-server.py renders" 'render "${TPL}/3ds-ciaserver-server.py.j2" "${T}/3ds-ciaserver-server.py"'
check "3ds-ciaserver.sh renders"        'render "${TPL}/3ds-ciaserver.sh.j2" "${T}/3ds-ciaserver.sh"'
check "service unit renders"            'render "${TPL}/retronas-3ds-ciaserver.service.j2" "${T}/retronas-3ds-ciaserver.service"'
check "firewalld xml renders"           'render "${TPL}/retronas-3ds-ciaserver.xml.j2" "${T}/retronas-3ds-ciaserver.xml"'
check "zones firewalld xml renders"     'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-3ds-ciaserver.xml.j2" "${T}/retronas-3ds-ciaserver-zones.xml"'
check "default vars file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention port 8100"  'grep -q "retronas_3ds_ciaserver_port: 8100" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_3ds_ciaserver_[a-z_]+: \"\{\{ retronas_3ds_ciaserver_" "${PLAY}" && grep -q "ciaserver_port:" "${PLAY}"'

echo "== syntax"
check "3ds-ciaserver-server.py compiles" '[ -s "${T}/3ds-ciaserver-server.py" ] && "${PYTHON}" -m py_compile "${T}/3ds-ciaserver-server.py"'
check "3ds-ciaserver.sh bash -n"        'bash -n "${T}/3ds-ciaserver.sh"'
check "playbook is valid YAML"          '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_firewalld-zones.yml"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_3ds_ciaserver.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi
check "playbook uses ansible.builtin.shell only when needed" \
  '! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "firewalld template is named retronas-3ds-ciaserver" 'grep -q "name: retronas-3ds-ciaserver" "${PLAY}" && [ -f "${TPL}/retronas-3ds-ciaserver.xml.j2" ]'
check "zones installer lists retronas-3ds-ciaserver.xml" 'grep -q "retronas-3ds-ciaserver.xml" "${REPO}/ansible/install_firewalld-zones.yml"'
check "service unit name is retronas-3ds-ciaserver" 'grep -q "retronas-3ds-ciaserver.service" "${PLAY}" && grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/3ds_ciaserver/3ds-ciaserver-server.py " "${T}/retronas-3ds-ciaserver.service"'
check "service default port 8100" 'grep -q -- "--port 8100" "${T}/retronas-3ds-ciaserver.service"'
check "firewall xml opens 8100/tcp" 'grep -q "port=\"8100\"" "${T}/retronas-3ds-ciaserver.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-3ds-ciaserver.xml"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=/data/retronas$" "${T}/retronas-3ds-ciaserver.service"'
check "nginx port 80 is not reused" '! grep -q -- "--port 80" "${T}/retronas-3ds-ciaserver.service" && ! grep -q "port=\"80\"" "${T}/retronas-3ds-ciaserver.xml"'
check "README documents CIAServer" 'grep -q "Optional: 3DS CIAServer" "${REPO}/README.md" && grep -q "test-3ds-ciaserver.sh" "${REPO}/README.md"'

echo "== FBI payload format"
t_payload() {
  "${PYTHON}" - "${T}/3ds-ciaserver-server.py" <<'PY'
import importlib.util, struct, sys
spec = importlib.util.spec_from_file_location("ciaserver", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
url = "http://192.168.1.10:8100/files/cia/homebrew.cia"
payload = mod.fbi_payload_bytes(url)
assert payload[:4] == struct.pack("!L", len(url)), payload[:4]
assert payload[4:] == url.encode("ascii"), payload[4:]
assert mod.parse_fbi_payload(payload) == [url]
multi = mod.fbi_payload_bytes([url, "http://192.168.1.10:8100/files/3dsx/app.3dsx"])
urls = mod.parse_fbi_payload(multi)
assert urls[0] == url and urls[1].endswith("app.3dsx"), urls
# servefiles uses network byte order (!L), not little-endian
assert payload[:4] != struct.pack("<L", len(url)) or len(url) < 256
print("payload ok", len(payload))
PY
}
check "FBI servefiles payload is !L length plus ASCII URL" t_payload
t_cli_payload() {
  "${PYTHON}" "${T}/3ds-ciaserver-server.py" --fbi-payload "http://10.0.0.8:8100/files/cia/a.cia" > "${T}/cli.payload"
  "${PYTHON}" - "${T}/cli.payload" <<'PY'
import struct, sys
payload = open(sys.argv[1], "rb").read()
url = b"http://10.0.0.8:8100/files/cia/a.cia"
assert payload == struct.pack("!L", len(url)) + url, payload
PY
}
check "CLI --fbi-payload matches FBI format" t_cli_payload

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
PKG_ROOT="${T}/3ds"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/3ds_ciaserver" "${PKG_ROOT}/cia" "${PKG_ROOT}/3dsx" "${T}/secret"
cp "${T}/3ds-ciaserver-server.py" "${RN_ROOT}/bin/3ds_ciaserver/3ds-ciaserver-server.py"
"${PYTHON}" - "${TPL}/3ds-ciaserver.sh.j2" "${RN_ROOT}/scripts/3ds-ciaserver.sh" "${RN_ROOT}" "${PKG_ROOT}" <<'PY'
import sys, jinja2
src, dest, root, pkg = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    ciaserver_root=pkg,
    ciaserver_host="127.0.0.1",
    ciaserver_port=8100,
    ciaserver_base_url="",
    ciaserver_fbi_port=5000,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/scripts/3ds-ciaserver.sh" "${RN_ROOT}/bin/3ds_ciaserver/3ds-ciaserver-server.py"
printf 'CIA-TEST-PAYLOAD-BYTES-0123456789' > "${PKG_ROOT}/cia/Homebrew Title.cia"
printf '3DSX-TEST-PAYLOAD' > "${PKG_ROOT}/3dsx/tool.3dsx"
printf 'TOP-SECRET' > "${T}/secret/passwd"
ln -s "${T}/secret/passwd" "${PKG_ROOT}/cia/escape.cia"
ln -s "Homebrew Title.cia" "${PKG_ROOT}/cia/Inside Link.cia"

helper() {
  CIASERVER_SKIP_SYSTEMD=1 \
  CIASERVER_SERVER_PY="${RN_ROOT}/bin/3ds_ciaserver/3ds-ciaserver-server.py" \
  CIASERVER_ROOT="${PKG_ROOT}" \
  CIASERVER_BASE_URL="http://127.0.0.1:8100" \
    bash "${RN_ROOT}/scripts/3ds-ciaserver.sh" "$@"
}

OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS 3DS CIAServer"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper list list 2>&1)" || true
check "list shows cia and 3dsx packages" 'echo "${OUT}" | grep -q "Homebrew Title.cia" && echo "${OUT}" | grep -q "tool.3dsx"'
check "list hides escaping symlink" '! echo "${OUT}" | grep -q "escape.cia"'
check "list shows inside symlink" 'echo "${OUT}" | grep -q "Inside Link.cia"'
OUT="$(helper guide guide 2>&1)" || true
check "guide mentions FBI Scan QR Code" 'echo "${OUT}" | grep -q "Scan QR Code" && echo "${OUT}" | grep -q "Receive URLs over the network"'
OUT="$(helper restart restart 2>&1)" || true
check "restart skips systemd in test mode" 'echo "${OUT}" | grep -q "systemd skipped"'
OUT="$(helper check check 2>&1)" || true
if command -v qrencode >/dev/null 2>&1; then
  check "check reports qrencode present" 'echo "${OUT}" | grep -q "ok       qrencode"'
else
  check "check reports qrencode missing" 'echo "${OUT}" | grep -q "missing  qrencode"'
fi
OUT="$(helper push 2>&1)" || true
check "push without args fails" 'echo "${OUT}" | grep -q "usage: 3ds-ciaserver.sh push"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "3ds_ciaserver"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "114", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "3ds_ciaserver", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
qr = [i for i in items if i["id"] == "3ds_qr"]
assert len(qr) == 1 and qr[0]["index"] == "002", qr
sub = json.load(open(repo + "/config/menu/3ds_ciaserver.json"))["menu"]
assert sub["id"] == "3ds_ciaserver"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "3ds_ciaserver"
assert os.path.exists(repo + "/ansible/install_3ds_ciaserver.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "check pause", "list pause", "guide pause", "restart pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"] == "script":
        assert i["command"] == "3ds-ciaserver", i
        assert "." not in i["command"]
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-3ds-ciaserver", i
print("menu ok")
PY
}
check "install.json index 114 and 3ds_ciaserver.json" t_menu

echo "== live HTTP server"
PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
BASE_URL="http://127.0.0.1:${PORT}"
"${PYTHON}" "${T}/3ds-ciaserver-server.py" \
  --host 127.0.0.1 --port "${PORT}" \
  --root "${PKG_ROOT}" --base-url "${BASE_URL}" \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" "${PKG_ROOT}" <<'PY'
import json, sys, urllib.error, urllib.parse, urllib.request

base, root = sys.argv[1:3]

def fetch(path, method="GET", headers=None):
    req = urllib.request.Request(base + path, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=3) as resp:
            return resp.status, resp.read(), dict(resp.headers)
    except urllib.error.HTTPError as err:
        return err.code, err.read(), dict(err.headers)

status, body, _ = fetch("/health")
health = json.loads(body)
assert status == 200 and health["status"] == "ok", health
names = [p["name"] for p in health["packages"]]
assert "Homebrew Title.cia" in names, names
assert "tool.3dsx" in names, names
assert "escape.cia" not in names, names
assert "Inside Link.cia" in names, names

status, body, _ = fetch("/")
assert status == 200 and b"RetroNAS 3DS CIAServer" in body, body[:200]
assert b"Homebrew Title.cia" in body
assert b"Scan QR Code" in body
assert b"escape.cia" not in body

cia_path = "/files/" + urllib.parse.quote("cia/Homebrew Title.cia")
status, body, headers = fetch(cia_path)
assert status == 200 and body == b"CIA-TEST-PAYLOAD-BYTES-0123456789", body
assert headers.get("Accept-Ranges") == "bytes"

status, body, headers = fetch(cia_path, method="HEAD")
assert status == 200
assert int(headers.get("Content-Length", "0")) == len(b"CIA-TEST-PAYLOAD-BYTES-0123456789")

status, body, headers = fetch(cia_path, headers={"Range": "bytes=0-3"})
assert status == 206, status
assert body == b"CIA-", body
assert headers.get("Content-Range", "").startswith("bytes 0-3/")

status, body, _ = fetch("/files/" + urllib.parse.quote("3dsx/tool.3dsx"))
assert status == 200 and body == b"3DSX-TEST-PAYLOAD"

status, body, _ = fetch("/item/" + urllib.parse.quote("cia/Homebrew Title.cia"))
assert status == 200 and b"Scan QR Code" in body
assert (base + "/files/" + urllib.parse.quote("cia/Homebrew Title.cia")).encode() in body

for path in (
    "/files/../../secret/passwd",
    "/files/%2e%2e/%2e%2e/secret/passwd",
    "/files/cia/escape.cia",
    "/files/cia/../secret/passwd",
    "/qr/../../secret/passwd",
    "/item/cia/escape.cia",
):
    status, body, _ = fetch(path)
    assert status in (400, 404), (path, status, body)
    assert b"TOP-SECRET" not in body, path

status, body, _ = fetch("/files/" + urllib.parse.quote("cia/Inside Link.cia"))
assert status == 200 and body.startswith(b"CIA-TEST-PAYLOAD"), body
PY
}
check "HTTP index, download, HEAD, Range 206, and traversal rejection" t_http

if command -v qrencode >/dev/null 2>&1; then
  t_qr() {
    "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import sys, urllib.parse, urllib.request
base = sys.argv[1]
path = "/qr/" + urllib.parse.quote("cia/Homebrew Title.cia")
with urllib.request.urlopen(base + path, timeout=3) as resp:
    data = resp.read()
    assert resp.status == 200
    assert resp.headers.get("Content-Type") == "image/png"
    assert data.startswith(b"\x89PNG"), data[:8]
print("qr png", len(data))
PY
  }
  check "per-file QR endpoint returns a PNG" t_qr
else
  skip "qrencode not installed"
fi

echo "== FBI push against a mock 3DS listener"
FBI_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" - "${FBI_PORT}" "${T}/fbi.payload" "${T}/fbi.ready" <<'PY' &
import socket, struct, sys
port = int(sys.argv[1])
out = sys.argv[2]
ready = sys.argv[3]
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port))
srv.listen(1)
open(ready, "w").write("ready\n")
srv.settimeout(10)
conn, _ = srv.accept()
hdr = b""
while len(hdr) < 4:
    chunk = conn.recv(4 - len(hdr))
    if not chunk:
        break
    hdr += chunk
if len(hdr) != 4:
    raise SystemExit("short FBI header")
(length,) = struct.unpack("!L", hdr)
body = b""
while len(body) < length:
    chunk = conn.recv(length - len(body))
    if not chunk:
        break
    body += chunk
open(out, "wb").write(hdr + body)
conn.sendall(b"\x00")
conn.close()
srv.close()
PY
FBI_PID=$!
for _ in $(seq 1 40); do
  [ -f "${T}/fbi.ready" ] && break
  sleep 0.1
done

PUSH_OUT="$(
  CIASERVER_SKIP_SYSTEMD=1 \
  CIASERVER_SERVER_PY="${RN_ROOT}/bin/3ds_ciaserver/3ds-ciaserver-server.py" \
  CIASERVER_ROOT="${PKG_ROOT}" \
  CIASERVER_BASE_URL="${BASE_URL}" \
  CIASERVER_FBI_PORT="${FBI_PORT}" \
    bash "${RN_ROOT}/scripts/3ds-ciaserver.sh" push 127.0.0.1 "Homebrew Title.cia" 2>&1
)" || true
wait "${FBI_PID}" 2>/dev/null || true
FBI_PID=""

t_push() {
  "${PYTHON}" - "${T}/fbi.payload" "${BASE_URL}" <<'PY'
import struct, sys, urllib.parse
payload = open(sys.argv[1], "rb").read()
base = sys.argv[2]
(length,) = struct.unpack("!L", payload[:4])
body = payload[4:]
assert len(body) == length, (length, len(body), payload)
url = body.decode("ascii")
expected = base + "/files/" + urllib.parse.quote("cia/Homebrew Title.cia")
assert url == expected, (url, expected)
print("push url", url)
PY
}
check "helper push sends FBI length-prefixed LAN URL" t_push
check "helper push reports FBI acknowledgement" 'echo "${PUSH_OUT}" | grep -q "FBI acknowledged"'

echo
echo "3DS CIASERVER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
