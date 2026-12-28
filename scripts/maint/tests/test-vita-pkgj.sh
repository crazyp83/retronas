#!/bin/bash
#
# Maintainer test for the PS Vita PKGj custom repo module: renders templates,
# checks YAML / Ansible syntax, menu JSON, systemd / firewalld units, synthetic
# .pkg + .zrif TSV generation and column validation, HTTP Range / traversal
# checks, and the helper CLI.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_vita_pkgj"
PLAY="${REPO}/ansible/install_vita_pkgj.yml"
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
  "${PYTHON}" - "$1" "$2" <<'PY'
import sys, jinja2
src, dest = sys.argv[1:3]
ctx = dict(
    my_name="vita_pkgj",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    vita_pkgj_host="0.0.0.0",
    vita_pkgj_port=8101,
    vita_pkgj_path="/data/retronas/vita/pkgj",
    vita_pkgj_advertise="",
    retronas_vita_pkgj_port=8101,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "vita-pkgj-scan.py renders"   'render "${TPL}/vita-pkgj-scan.py.j2" "${T}/vita-pkgj-scan.py"'
check "vita-pkgj-server.py renders" 'render "${TPL}/vita-pkgj-server.py.j2" "${T}/vita-pkgj-server.py"'
check "vita-pkgj.sh renders"        'render "${TPL}/vita-pkgj.sh.j2" "${T}/vita-pkgj.sh"'
check "service unit renders"        'render "${TPL}/retronas-vita-pkgj.service.j2" "${T}/retronas-vita-pkgj.service"'
check "firewalld xml renders"       'render "${TPL}/retronas-vita-pkgj.xml.j2" "${T}/retronas-vita-pkgj.xml"'
check "zones firewalld xml renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-vita-pkgj.xml.j2" "${T}/zones-vita-pkgj.xml"'
check "default vars file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention port 8101" 'grep -q "retronas_vita_pkgj_port: 8101" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook default port is 8101" 'grep -q "retronas_vita_pkgj_port | default(8101)" "${PLAY}"'
check "zones template default port is 8101" 'grep -q "default(8101)" "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-vita-pkgj.xml.j2"'
check "server and scanner fallback port is 8101" 'grep -q "VITA_PKGJ_PORT.*8101" "${T}/vita-pkgj-server.py" && grep -q "VITA_PKGJ_PORT.*8101" "${T}/vita-pkgj-scan.py" && ! grep -q "VITA_PKGJ_PORT.*8100" "${T}/vita-pkgj-server.py" && ! grep -q "VITA_PKGJ_PORT.*8100" "${T}/vita-pkgj-scan.py"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_vita_pkgj_[a-z_]+: \"\{\{ retronas_vita_pkgj_" "${PLAY}" && grep -q "vita_pkgj_port:" "${PLAY}"'

echo "== syntax"
check "vita-pkgj-scan.py compiles"   '[ -s "${T}/vita-pkgj-scan.py" ] && "${PYTHON}" -m py_compile "${T}/vita-pkgj-scan.py"'
check "vita-pkgj-server.py compiles" '[ -s "${T}/vita-pkgj-server.py" ] && "${PYTHON}" -m py_compile "${T}/vita-pkgj-server.py"'
check "vita-pkgj.sh bash -n"         'bash -n "${T}/vita-pkgj.sh"'
check "playbook is valid YAML"       '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_vita_pkgj.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_vita_pkgj.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
check "firewalld template is named retronas-vita-pkgj" 'grep -q "name: retronas-vita-pkgj" "${PLAY}" && [ -f "${TPL}/retronas-vita-pkgj.xml.j2" ]'
check "firewalld-zones lists retronas-vita-pkgj.xml" 'grep -q "retronas-vita-pkgj.xml" "${ZONES}"'
check "service unit name is retronas-vita-pkgj" 'grep -q "retronas-vita-pkgj.service" "${PLAY}" && grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/vita_pkgj/vita-pkgj-server.py " "${T}/retronas-vita-pkgj.service"'
check "service default port 8101" 'grep -q -- "--port 8101" "${T}/retronas-vita-pkgj.service"'
check "firewall xml opens 8101/tcp" 'grep -q "port=\"8101\"" "${T}/retronas-vita-pkgj.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-vita-pkgj.xml"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=/data/retronas$" "${T}/retronas-vita-pkgj.service"'
check "no copyrighted zRIF or PKG payloads in module files" \
  '! grep -rI "KO5ifR1d" "${PLAY}" "${TPL}" "${REPO}/config/menu/vita_pkgj.json"'

echo "== systemd unit"
U="${T}/retronas-vita-pkgj.service"
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "ExecStartPre rebuilds TSV lists" 'grep -q "vita-pkgj-scan.py" "${U}"'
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
matches = [i for i in items if i["id"] == "vita_pkgj"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "119", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "vita_pkgj", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/vita_pkgj.json"))["menu"]
assert sub["id"] == "vita_pkgj"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "vita_pkgj"
assert os.path.exists(repo + "/ansible/install_vita_pkgj.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "check pause", "scan pause", "config pause", "guide pause", "restart pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "script":
        assert i["command"] == "vita-pkgj"
        assert "." not in i["command"]
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-vita-pkgj", i
zones = open(repo + "/ansible/install_firewalld-zones.yml").read()
assert "retronas-vita-pkgj" in zones
readme = open(repo + "/README.md").read()
assert "Optional: PS Vita PKGj custom repo" in readme
assert "test-vita-pkgj.sh" in readme
assert "8101" in readme
PY
}
check "install.json index 119 and vita_pkgj.json" t_menu
check "README documents Vita PKGj" 'grep -q "Optional: PS Vita PKGj custom repo" "${REPO}/README.md" && grep -q "test-vita-pkgj.sh" "${REPO}/README.md"'

echo "== synthetic PKG + zRIF TSV generation"
REPO_DIR="${T}/repo"
mkdir -p "${REPO_DIR}/psv" "${REPO_DIR}/dlc" "${REPO_DIR}/psm" "${REPO_DIR}/psx" "${REPO_DIR}/psp"
"${PYTHON}" - "${REPO_DIR}" <<'PY'
import os, sys

root = sys.argv[1]

def write_pkg(path, content_id, payload):
    header = bytearray(0xC0)
    header[0:4] = b"\x7fPKG"
    header[4:6] = b"\x80\x00"
    header[6:8] = b"\x00\x02"
    raw = content_id.encode("ascii")
    header[0x30:0x30 + len(raw)] = raw
    with open(path, "wb") as handle:
        handle.write(bytes(header) + payload)

write_pkg(os.path.join(root, "psv", "Test Vita Game.pkg"),
          "UP9000-PCSA99999_00-TESTVITAGAME0000", b"TEST-VITA-PKGJ-PAYLOAD-" * 32)
with open(os.path.join(root, "psv", "Test Vita Game.zrif"), "w") as handle:
    handle.write("# user sidecar\nTESTZRIFDATAVALUE0001\n")

write_pkg(os.path.join(root, "dlc", "Test Vita DLC.pkg"),
          "EP9000-PCSB99998_00-TESTVITADLCPKG00", b"TEST-DLC-PAYLOAD")
with open(os.path.join(root, "dlc", "Test Vita DLC.txt"), "w") as handle:
    handle.write("TESTZRIFDLCDATA0002\n")

write_pkg(os.path.join(root, "psm", "Test PSM Game.pkg"),
          "JP9000-NPPA99997_00-TESTPSMGAME00000", b"TEST-PSM-PAYLOAD")

write_pkg(os.path.join(root, "psx", "Test PSX Game.pkg"),
          "UP9000-NPUJ99996_00-TESTPSXGAME00000", b"TEST-PSX-PAYLOAD")

write_pkg(os.path.join(root, "psp", "Test PSP Game.pkg"),
          "UP9000-ULUS99995_00-TESTPSPGAME00000", b"TEST-PSP-PAYLOAD")
PY

PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
BASE="http://127.0.0.1:${PORT}"
check "scanner writes all five TSV lists" \
  '"${PYTHON}" "${T}/vita-pkgj-scan.py" --root "${REPO_DIR}" --base-url "${BASE}" --port "${PORT}" >"${T}/scan.out" && [ -f "${REPO_DIR}/PSV_GAMES.tsv" ] && [ -f "${REPO_DIR}/PSV_DLCS.tsv" ] && [ -f "${REPO_DIR}/PSM_GAMES.tsv" ] && [ -f "${REPO_DIR}/PSX_GAMES.tsv" ] && [ -f "${REPO_DIR}/PSP_GAMES.tsv" ]'

t_tsv() {
  "${PYTHON}" - "${REPO_DIR}" "${BASE}" <<'PY'
import hashlib, os, sys

root, base = sys.argv[1:3]

def rows(name):
    path = os.path.join(root, name)
    with open(path, encoding="utf-8") as handle:
        lines = [line.rstrip("\n") for line in handle if line.strip()]
    assert lines, name
    header = lines[0].split("\t")
    data = [line.split("\t") for line in lines[1:]]
    return header, data

def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        digest.update(handle.read())
    return digest.hexdigest()

# PSV games: PKGj ModeGames columns
header, data = rows("PSV_GAMES.tsv")
assert header[:11] == [
    "Title ID", "Region", "Name", "PKG direct link", "zRIF", "Content ID",
    "Last Modification Date", "Original Name", "File Size", "SHA256", "Required FW",
], header
assert len(data) == 1, data
row = data[0]
assert len(row) >= 11, row
assert row[0] == "PCSA99999", row
assert row[1] == "US", row
assert row[2] == "Test Vita Game", row
assert row[3] == f"{base}/psv/Test%20Vita%20Game.pkg", row
assert row[4] == "TESTZRIFDATAVALUE0001", row
assert row[5] == "UP9000-PCSA99999_00-TESTVITAGAME0000", row
pkg = os.path.join(root, "psv", "Test Vita Game.pkg")
assert row[8] == str(os.path.getsize(pkg)), row
assert row[9] == sha256(pkg), row
assert "\t" not in "".join(row)

# DLC columns
header, data = rows("PSV_DLCS.tsv")
assert header[:9] == [
    "Title ID", "Region", "Name", "PKG direct link", "zRIF", "Content ID",
    "Last Modification Date", "File Size", "SHA256",
], header
assert data[0][0] == "PCSB99998" and data[0][1] == "EU", data[0]
assert data[0][4] == "TESTZRIFDLCDATA0002", data[0]
assert data[0][3].startswith(f"{base}/dlc/"), data[0]

# PSM
header, data = rows("PSM_GAMES.tsv")
assert data[0][0] == "NPPA99997" and data[0][1] == "JP", data[0]
assert data[0][4] == "", data[0]  # no sidecar

# PSX: no zRIF column; Content ID is column 4
header, data = rows("PSX_GAMES.tsv")
assert header[:9] == [
    "Title ID", "Region", "Name", "PKG direct link", "Content ID",
    "Last Modification Date", "Original Name", "File Size", "SHA256",
], header
assert data[0][0] == "NPUJ99996" and data[0][1] == "US", data[0]
assert data[0][4] == "UP9000-NPUJ99996_00-TESTPSXGAME00000", data[0]
assert data[0][3].startswith(f"{base}/psx/"), data[0]

# PSP: Name is column 3, URL column 4, Content column 5, Size column 9
header, data = rows("PSP_GAMES.tsv")
assert header[:11] == [
    "Title ID", "Region", "Type", "Name", "PKG direct link", "Content ID",
    "Last Modification Date", "RAP", "Download .RAP file", "File Size", "SHA256",
], header
assert data[0][0] == "ULUS99995" and data[0][1] == "US", data[0]
assert data[0][2] == "Game", data[0]
assert data[0][3] == "Test PSP Game", data[0]
assert data[0][4].startswith(f"{base}/psp/"), data[0]
assert data[0][5] == "UP9000-ULUS99995_00-TESTPSPGAME00000", data[0]
pkg = os.path.join(root, "psp", "Test PSP Game.pkg")
assert data[0][9] == str(os.path.getsize(pkg)), data[0]
assert data[0][10] == sha256(pkg), data[0]
print("tsv ok")
PY
}
check "TSV columns, zRIF sidecars, sizes, and SHA256" t_tsv

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/vita_pkgj"
cp "${T}/vita-pkgj-scan.py" "${RN_ROOT}/bin/vita_pkgj/vita-pkgj-scan.py"
cp "${T}/vita-pkgj-server.py" "${RN_ROOT}/bin/vita_pkgj/vita-pkgj-server.py"
"${PYTHON}" - "${TPL}/vita-pkgj.sh.j2" "${RN_ROOT}/scripts/vita-pkgj.sh" "${RN_ROOT}" "${REPO_DIR}" "${PORT}" <<'PY'
import sys, jinja2
src, dest, root, repo, port = sys.argv[1:6]
ctx = dict(
    retronas_root=root,
    vita_pkgj_path=repo,
    vita_pkgj_host="127.0.0.1",
    vita_pkgj_port=int(port),
    vita_pkgj_advertise="127.0.0.1",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/scripts/vita-pkgj.sh" "${RN_ROOT}/bin/vita_pkgj/"*.py
helper() {
  VITA_PKGJ_SKIP_SYSTEMD=1 \
  VITA_PKGJ_ROOT="${REPO_DIR}" \
  VITA_PKGJ_SCAN_PY="${RN_ROOT}/bin/vita_pkgj/vita-pkgj-scan.py" \
  VITA_PKGJ_SERVER_PY="${RN_ROOT}/bin/vita_pkgj/vita-pkgj-server.py" \
  VITA_PKGJ_ADVERTISE="127.0.0.1" \
    bash "${RN_ROOT}/scripts/vita-pkgj.sh" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS PS Vita PKGj"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper check check 2>&1)" || true
check "check succeeds after scan and folders exist" 'echo "${OUT}" | grep -q "ok       PSV_GAMES.tsv"'
OUT="$(helper scan scan 2>&1)" || true
check "scan rebuilds lists" 'echo "${OUT}" | grep -q "PSV_GAMES.tsv: 1"'
OUT="$(helper rebuild 2>&1)" || true
check "rebuild is an alias for scan" 'echo "${OUT}" | grep -q "PSV_DLCS.tsv: 1"'
OUT="$(helper config 2>&1)" || true
check "config prints url_games" 'echo "${OUT}" | grep -q "url_games http://127.0.0.1:${PORT}/PSV_GAMES.tsv"'
check "config prints all five PKGj URLs" \
  'echo "${OUT}" | grep -q "url_dlcs " && echo "${OUT}" | grep -q "url_psm_games " && echo "${OUT}" | grep -q "url_psx_games " && echo "${OUT}" | grep -q "url_psp_games "'
OUT="$(helper guide 2>&1)" || true
check "guide mentions config.txt and zRIF sidecars" 'echo "${OUT}" | grep -q "ux0:pkgj/config.txt" && echo "${OUT}" | grep -q "zRIF"'
OUT="$(helper restart 2>&1)" || true
check "restart rebuilds when systemd is skipped" 'echo "${OUT}" | grep -q "systemd skipped"'

echo "== live HTTP server"
"${PYTHON}" "${T}/vita-pkgj-server.py" --host 127.0.0.1 --port "${PORT}" --root "${REPO_DIR}" >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 30); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" "${REPO_DIR}" <<'PY'
import os, sys, urllib.error, urllib.request

base, root = sys.argv[1:3]
health = urllib.request.urlopen(f"{base}/health").read()
assert b"PKGj" in health, health

tsv = urllib.request.urlopen(f"{base}/PSV_GAMES.tsv").read().decode("utf-8")
assert tsv.startswith("Title ID\tRegion\tName\t"), tsv.splitlines()[0]
assert "PCSA99999" in tsv

pkg_url = f"{base}/psv/Test%20Vita%20Game.pkg"
pkg_path = os.path.join(root, "psv", "Test Vita Game.pkg")
size = os.path.getsize(pkg_path)

req_head = urllib.request.Request(pkg_url, method="HEAD")
with urllib.request.urlopen(req_head) as resp:
    assert resp.status == 200
    assert int(resp.headers["Content-Length"]) == size
    assert resp.headers["Accept-Ranges"] == "bytes"

body = urllib.request.urlopen(pkg_url).read()
assert len(body) == size and body[:4] == b"\x7fPKG"

req_range = urllib.request.Request(pkg_url, headers={"Range": "bytes=0-3"})
with urllib.request.urlopen(req_range) as resp:
    assert resp.status == 206
    assert resp.read() == b"\x7fPKG"

# Path traversal rejected
for path in ("/../../etc/passwd", "/psv/../../etc/passwd", "/psv/%2e%2e/%2e%2e/etc/passwd"):
    try:
        urllib.request.urlopen(base + path)
        raise AssertionError("path traversal should have failed: " + path)
    except urllib.error.HTTPError as err:
        assert err.code in (403, 404), err.code

# zRIF sidecars are not served
try:
    urllib.request.urlopen(f"{base}/psv/Test%20Vita%20Game.zrif")
    raise AssertionError("zrif sidecar should not be served")
except urllib.error.HTTPError as err:
    assert err.code == 404, err.code
PY
}
check "TSV GET, PKG GET/HEAD, Range 206, traversal rejection" t_http

echo "== symlink boundary checks"
OUTSIDE="${T}/outside"
mkdir -p "${OUTSIDE}"
"${PYTHON}" - "${REPO_DIR}" "${OUTSIDE}" <<'PY'
import os, sys
root, outside = sys.argv[1:3]
src = os.path.join(root, "psv", "Test Vita Game.pkg")
with open(src, "rb") as handle:
    data = handle.read()
with open(os.path.join(root, "psv", "inside-target.pkg"), "wb") as handle:
    handle.write(data)
os.symlink("inside-target.pkg", os.path.join(root, "psv", "Inside Link.pkg"))
with open(os.path.join(outside, "Outside Game.pkg"), "wb") as handle:
    handle.write(data)
os.symlink(os.path.join(outside, "Outside Game.pkg"), os.path.join(root, "psv", "Outside Link.pkg"))
PY
helper scan >/dev/null
t_links() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" "${REPO_DIR}" <<'PY'
import os, sys, urllib.error, urllib.request
base, root = sys.argv[1:3]
tsv = urllib.request.urlopen(f"{base}/PSV_GAMES.tsv").read().decode("utf-8")
assert "Inside%20Link.pkg" in tsv or "Inside Link.pkg" in tsv, tsv
assert "Outside" not in tsv, tsv
assert urllib.request.urlopen(f"{base}/psv/Inside%20Link.pkg").status == 200
try:
    urllib.request.urlopen(f"{base}/psv/Outside%20Link.pkg")
    raise AssertionError("escaping symlink should not be served")
except urllib.error.HTTPError as err:
    assert err.code == 404, err.code
PY
}
check "inside symlink listed and served, escaping symlink rejected" t_links

echo
echo "VITA PKGJ TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
