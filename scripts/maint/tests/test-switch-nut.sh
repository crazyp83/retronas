#!/bin/bash
#
# Maintainer test for the Switch NUT / Tinfoil LAN module: renders templates,
# checks Ansible syntax, menu JSON, systemd unit, helper CLI, HTTP Range,
# Tinfoil JSON index, directory listing, DBI URLList, path-traversal blocking,
# and optional Basic Auth.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_switch_nut"
PLAY="${REPO}/ansible/install_switch_nut.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
AUTH_PID=""
cleanup() {
  for pid in "${SERVER_PID}" "${AUTH_PID}"; do
    if [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      wait "${pid}" 2>/dev/null || true
    fi
  done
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
    my_name="switch_nut",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    switch_nut_host="0.0.0.0",
    switch_nut_port=9000,
    switch_nut_roms_dir="/data/retronas/roms/nintendo/switch",
    switch_nut_user="",
    switch_nut_pass="",
    retronas_switch_nut_port=9000,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "switch-nut-server.py renders" 'render "${TPL}/switch-nut-server.py.j2" "${T}/switch-nut-server.py"'
check "switch-nut.sh renders"        'render "${TPL}/switch-nut.sh.j2" "${T}/switch-nut.sh"'
check "service unit renders"         'render "${TPL}/retronas-switch-nut.service.j2" "${T}/retronas-switch-nut.service"'
check "firewalld xml renders"        'render "${TPL}/retronas-switch-nut.xml.j2" "${T}/retronas-switch-nut.xml"'
check "env file renders"             'render "${TPL}/switch-nut.env.j2" "${T}/switch-nut.env"'
check "zones firewalld xml renders"  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-switch-nut.xml.j2" "${T}/retronas-switch-nut-zones.xml"'
check "default vars file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention port 9000" 'grep -q "retronas_switch_nut_port: 9000" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_switch_nut_[a-z_]+: \"\{\{ retronas_switch_nut_" "${PLAY}" && grep -q "switch_nut_port:" "${PLAY}"'

echo "== syntax"
check "switch-nut-server.py compiles" '[ -s "${T}/switch-nut-server.py" ] && "${PYTHON}" -m py_compile "${T}/switch-nut-server.py"'
check "switch-nut.sh bash -n"        'bash -n "${T}/switch-nut.sh"'
check "playbook is valid YAML"       '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_switch_nut.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
check "firewalld template is named retronas-switch-nut" 'grep -q "name: retronas-switch-nut" "${PLAY}" && [ -f "${TPL}/retronas-switch-nut.xml.j2" ]'
check "service unit name is retronas-switch-nut" 'grep -q "retronas-switch-nut.service" "${PLAY}" && grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/switch_nut/switch-nut-server.py " "${T}/retronas-switch-nut.service"'
check "service default port 9000" 'grep -q -- "--port 9000" "${T}/retronas-switch-nut.service"'
check "firewall xml opens 9000/tcp" 'grep -q "port=\"9000\"" "${T}/retronas-switch-nut.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-switch-nut.xml"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=/data/retronas$" "${T}/retronas-switch-nut.service"'
check "env file mode 0600 in playbook" 'grep -q "switch-nut.env" "${PLAY}" && grep -q "mode: \"0600\"" "${PLAY}"'
check "no copyrighted keys or titles shipped" \
  '! grep -RIiE "BEGIN (RSA|OPENSSH)|prod\.keys|title\.keys" "${PLAY}" "${TPL}" "${REPO}/ansible/retronas_vars.yml.default"'

echo "== systemd unit"
U="${T}/retronas-switch-nut.service"
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== menu & playbook consistency"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "switch_nut"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "120", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "switch_nut", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/switch_nut.json"))["menu"]
assert sub["id"] == "switch_nut"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "switch_nut"
assert os.path.exists(repo + "/ansible/install_switch_nut.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "check pause", "scan pause", "tinfoil-config pause", "guide pause", "restart pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"] == "script":
        assert i["command"] == "switch-nut", i
        assert os.path.exists(repo + "/ansible/templates/install_switch_nut/switch-nut.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-switch-nut", i
zones = [p for p in __import__("yaml").safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-switch-nut.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "switch_nut"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu ok")
PY
}
check "install.json index 120 and switch_nut.json" t_menu
check "README documents Switch NUT" 'grep -q "Optional: Switch NUT" "${REPO}/README.md" && grep -q "test-switch-nut.sh" "${REPO}/README.md"'

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
ROMS="${T}/roms"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/switch_nut" "${ROMS}/updates" "${T}/secret"
cp "${T}/switch-nut-server.py" "${RN_ROOT}/bin/switch_nut/switch-nut-server.py"
"${PYTHON}" - "${TPL}/switch-nut.sh.j2" "${RN_ROOT}/scripts/switch-nut.sh" "${RN_ROOT}" "${ROMS}" <<'PY'
import sys, jinja2
src, dest, root, roms = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    switch_nut_host="127.0.0.1",
    switch_nut_port=9000,
    switch_nut_roms_dir=roms,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/scripts/switch-nut.sh" "${RN_ROOT}/bin/switch_nut/switch-nut-server.py"
helper() {
  SWITCH_NUT_SKIP_SYSTEMD=1 \
  SWITCH_NUT_SERVER_PY="${RN_ROOT}/bin/switch_nut/switch-nut-server.py" \
  SWITCH_NUT_ROMS_DIR="${ROMS}" \
  SWITCH_NUT_ENV="${T}/switch-nut.env" \
    bash "${RN_ROOT}/scripts/switch-nut.sh" "$@"
}

printf 'NSP-TEST-PAYLOAD-BYTES-0123456789' > "${ROMS}/Test Homebrew [0100ABCDEF012000][v0].nsp"
printf 'NSZ-COMPRESSED-STANDIN' > "${ROMS}/updates/Test Update.nsz"
printf 'XCI-CART-STANDIN-DATA' > "${ROMS}/Test Cart.xci"
printf 'XCZ-COMPRESSED-CART' > "${ROMS}/Test Cart.xcz"
printf 'not-a-title' > "${ROMS}/readme.txt"
printf 'TOP-SECRET' > "${T}/secret/passwd"
ln -s "${T}/secret/passwd" "${ROMS}/escape.nsp"
ln -s "Test Homebrew [0100ABCDEF012000][v0].nsp" "${ROMS}/Inside Link.nsp"

OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS Switch NUT"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper scan scan 2>&1)" || true
check "scan lists indexed titles" 'echo "${OUT}" | grep -q "count:" && echo "${OUT}" | grep -q "nsp:"'
OUT="$(helper tinfoil-config tinfoil-config 2>&1)" || true
check "tinfoil-config prints shop and DBI URLs" \
  'echo "${OUT}" | grep -q "index.json" && echo "${OUT}" | grep -q "ApacheHTTP" && echo "${OUT}" | grep -q "URLList"'
OUT="$(helper guide guide 2>&1)" || true
check "guide mentions Tinfoil and DBI" 'echo "${OUT}" | grep -q "Tinfoil" && echo "${OUT}" | grep -q "DBI"'
OUT="$(helper restart restart 2>&1)" || true
check "restart is accepted by helper" 'echo "${OUT}" | grep -q "restart skipped"'
OUT="$(helper check check 2>&1)" || true
check "check succeeds when server and ROM folder exist" 'echo "${OUT}" | grep -q "ok       server"'
OUT="$(helper bogus 2>&1)" || true
check "unknown helper command fails" '! helper bogus >/dev/null 2>&1'

echo "== scan counts"
SCAN_JSON="$("${PYTHON}" "${T}/switch-nut-server.py" --roms-dir "${ROMS}" --scan-json)"
t_scan() {
  "${PYTHON}" - "${SCAN_JSON}" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
assert data["count"] == 5, data  # nsp, nsz, xci, xcz, inside symlink; escape skipped
names = sorted(item["path"] for item in data["files"])
assert "escape.nsp" not in names, names
assert "Inside Link.nsp" in names, names
assert data["counts"]["nsp"] == 2, data["counts"]
assert data["counts"]["nsz"] == 1
assert data["counts"]["xci"] == 1
assert data["counts"]["xcz"] == 1
assert data["total_bytes"] > 0
PY
}
check "scan skips escaping symlink and counts title types" t_scan

echo "== live HTTP server"
PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/switch-nut-server.py" --host 127.0.0.1 --port "${PORT}" --roms-dir "${ROMS}" --env-file /dev/null \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import json, sys, urllib.error, urllib.parse, urllib.request

base = sys.argv[1]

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
assert health["count"] == 5, health
assert health["auth"] is False, health

status, body, headers = fetch("/index.json")
index = json.loads(body)
assert status == 200 and "files" in index, index
urls = [item["url"] if isinstance(item, dict) else item for item in index["files"]]
assert any(u.endswith(".nsp") or ".nsp" in u for u in urls), urls
assert any("Test%20Cart.xci" in u or u.endswith("Test Cart.xci") for u in urls), urls
for item in index["files"]:
    assert "url" in item and "size" in item and item["size"] > 0, item
assert "success" in index

status, body, _ = fetch("/")
assert status == 200 and b"Index of /" in body, body[:200]
assert b"Test Homebrew" in body
assert b"updates/" in body
assert b"escape.nsp" not in body
assert b"readme.txt" not in body

status, body, _ = fetch("/updates/")
assert status == 200 and b"Test Update.nsz" in body

status, body, _ = fetch("/?DBI")
assert status == 200 and b"|" in body
assert b"Test Cart.xci|" in body or b"Test%20Cart.xci" in body

nsp_path = "/Test%20Homebrew%20%5B0100ABCDEF012000%5D%5Bv0%5D.nsp"
status, body, headers = fetch(nsp_path, method="HEAD")
assert status == 200, status
assert headers.get("Accept-Ranges") == "bytes" or headers.get("accept-ranges") == "bytes"
size = int(headers.get("Content-Length") or headers.get("content-length"))
assert size == len(b"NSP-TEST-PAYLOAD-BYTES-0123456789")

status, body, _ = fetch(nsp_path)
assert status == 200 and body == b"NSP-TEST-PAYLOAD-BYTES-0123456789"

status, body, headers = fetch(nsp_path, headers={"Range": "bytes=0-3"})
assert status == 206, status
assert body == b"NSP-", body
cr = headers.get("Content-Range") or headers.get("content-range")
assert cr.startswith("bytes 0-3/"), cr

status, body, _ = fetch(nsp_path, headers={"Range": "bytes=4-"})
assert status == 206 and body.startswith(b"TEST-PAYLOAD"), body

status, body, _ = fetch("/Inside%20Link.nsp")
assert status == 200 and body.startswith(b"NSP-TEST"), body

for path in (
    "/../../etc/passwd",
    "/%2e%2e/%2e%2e/secret/passwd",
    "/escape.nsp",
    "/updates/../../secret/passwd",
    "/readme.txt",
):
    status, body, _ = fetch(path)
    assert status in (400, 404), (path, status, body)
    assert b"TOP-SECRET" not in body, path
PY
}
check "index.json, listing, DBI, GET, HEAD, Range 206, traversal guard" t_http

echo "== Basic Auth"
AUTH_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/switch-nut-server.py" --host 127.0.0.1 --port "${AUTH_PORT}" --roms-dir "${ROMS}" \
  --user lanuser --pass lanpass --env-file /dev/null >"${T}/auth.log" 2>&1 &
AUTH_PID=$!
for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request,urllib.error
try:
    urllib.request.urlopen('http://127.0.0.1:${AUTH_PORT}/health', timeout=1)
except urllib.error.HTTPError as e:
    raise SystemExit(0 if e.code == 401 else 1)
except Exception:
    raise SystemExit(1)
raise SystemExit(1)
" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_auth() {
  "${PYTHON}" - "http://127.0.0.1:${AUTH_PORT}" <<'PY'
import base64, json, sys, urllib.error, urllib.request
base = sys.argv[1]

def fetch(path, user=None, password=None):
    req = urllib.request.Request(base + path)
    if user is not None:
        token = base64.b64encode(("%s:%s" % (user, password)).encode("utf-8")).decode("ascii")
        req.add_header("Authorization", "Basic " + token)
    try:
        with urllib.request.urlopen(req, timeout=3) as resp:
            return resp.status, resp.read(), dict(resp.headers)
    except urllib.error.HTTPError as err:
        return err.code, err.read(), dict(err.headers)

status, body, headers = fetch("/index.json")
assert status == 401, status
www = headers.get("WWW-Authenticate") or headers.get("www-authenticate") or ""
assert "Basic" in www, headers

status, body, _ = fetch("/index.json", "lanuser", "wrong")
assert status == 401, status

status, body, _ = fetch("/health", "lanuser", "lanpass")
health = json.loads(body)
assert status == 200 and health["auth"] is True, health

status, body, _ = fetch("/index.json", "lanuser", "lanpass")
index = json.loads(body)
assert status == 200 and index["files"], index
PY
}
check "Basic Auth rejects missing/wrong credentials and accepts the configured pair" t_auth

# helper should report auth when the env file has credentials
cat > "${T}/switch-nut.env" <<'EOF'
SWITCH_NUT_USER=lanuser
SWITCH_NUT_PASS=lanpass
EOF
chmod 0600 "${T}/switch-nut.env"
OUT="$(helper tinfoil-config 2>&1)" || true
check "tinfoil-config mentions Basic Auth without printing the password" \
  'echo "${OUT}" | grep -q "Basic Auth is enabled" && echo "${OUT}" | grep -q "lanuser" && ! echo "${OUT}" | grep -q "lanpass"'

# Blank Basic Auth must not be treated as enabled. An empty "SWITCH_NUT_USER="
# assignment used to be read back as the literal key, which printed
# SWITCH_NUT_USER=:PASSWORD in the example URL.
blank_auth_clean() {
  echo "${OUT}" | grep -q "Basic Auth is disabled" \
    && ! echo "${OUT}" | grep -q "Basic Auth is enabled" \
    && ! echo "${OUT}" | grep -q "SWITCH_NUT_USER" \
    && ! echo "${OUT}" | grep -q ":PASSWORD@" \
    && ! echo "${OUT}" | grep -Eq 'http://[^/[:space:]]+@'
}
printf 'SWITCH_NUT_USER=\nSWITCH_NUT_PASS=\n' > "${T}/switch-nut.env"
OUT="$(helper tinfoil-config 2>&1)" || true
check "tinfoil-config with blank Basic Auth prints a clean unauthenticated URL" blank_auth_clean
printf 'SWITCH_NUT_USER=""\nSWITCH_NUT_PASS=""\n' > "${T}/switch-nut.env"
OUT="$(helper tinfoil-config 2>&1)" || true
check "tinfoil-config with quoted empty Basic Auth prints a clean unauthenticated URL" blank_auth_clean
printf 'SWITCH_NUT_USER= \nSWITCH_NUT_PASS= \n' > "${T}/switch-nut.env"
OUT="$(helper tinfoil-config 2>&1)" || true
check "tinfoil-config with whitespace Basic Auth prints a clean unauthenticated URL" blank_auth_clean
printf 'SWITCH_NUT_USER=lanuser\nSWITCH_NUT_PASS=\n' > "${T}/switch-nut.env"
OUT="$(helper tinfoil-config 2>&1)" || true
check "tinfoil-config with a user but blank password stays unauthenticated" blank_auth_clean

echo
echo "SWITCH NUT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
