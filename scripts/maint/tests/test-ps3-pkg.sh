#!/bin/bash
#
# Maintainer test for the PS3 PKG module (PKGi / FPKGi+ / ezRemote):
# template render, YAML/playbook syntax, synthetic PS3 PKG header parsing,
# RAP matching, catalog generation, HTTP Range / traversal checks, helper CLI,
# firewalld XML, and menu indexes.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_ps3_pkg"
PLAY="${REPO}/ansible/install_ps3_pkg.yml"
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
    my_name="ps3_pkg",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    ps3_pkg_host="0.0.0.0",
    ps3_pkg_port=8102,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "ps3-pkg-server.py renders" 'render "${TPL}/ps3-pkg-server.py.j2" "${T}/ps3-pkg-server.py"'
check "ps3-pkg.sh renders"        'render "${TPL}/ps3-pkg.sh.j2" "${T}/ps3-pkg.sh"'
check "service unit renders"      'render "${TPL}/retronas-ps3-pkg.service.j2" "${T}/retronas-ps3-pkg.service"'
check "firewalld xml renders"     'render "${TPL}/retronas-ps3-pkg.xml.j2" "${T}/retronas-ps3-pkg.xml"'
check "nginx snippet renders"     'render "${TPL}/nginx-ps3-pkg.conf.j2" "${T}/nginx-ps3-pkg.conf"'
check "zones firewalld xml renders" \
  '"${PYTHON}" - "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-ps3-pkg.xml.j2" "${T}/retronas-ps3-pkg-zones.xml" <<'"'"'PY'"'"'
import sys, jinja2
src, dest = sys.argv[1:3]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render())
PY'

echo "== syntax"
check "ps3-pkg-server.py compiles" '"${PYTHON}" -m py_compile "${T}/ps3-pkg-server.py"'
check "ps3-pkg.sh bash -n"         'bash -n "${T}/ps3-pkg.sh"'
check "playbook is valid YAML"     '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_firewalld-zones.yml"'
check "default vars file is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_ps3_pkg.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== systemd / firewall / playbook"
U="${T}/retronas-ps3-pkg.service"
check "ExecStart runs ps3-pkg-server.py" \
  'grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/ps3_pkg/ps3-pkg-server.py " "${U}"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=/data/retronas$" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "service default port 8102" 'grep -q -- "--port 8102" "${U}"'
check "firewall xml opens 8102/tcp" \
  'grep -q "port=\"8102\"" "${T}/retronas-ps3-pkg.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-ps3-pkg.xml"'
check "zones firewall xml opens 8102/tcp" \
  'grep -q "port=\"8102\"" "${T}/retronas-ps3-pkg-zones.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-ps3-pkg-zones.xml"'
check "playbook uses firewalld service retronas-ps3-pkg" \
  'grep -q "name: retronas-ps3-pkg" "${PLAY}" && grep -q "service: retronas-ps3-pkg" "${PLAY}"'
check "firewalld-zones lists retronas-ps3-pkg.xml" \
  'grep -q "retronas-ps3-pkg.xml" "${REPO}/ansible/install_firewalld-zones.yml"'
check "defaults mention port 8102" 'grep -q "retronas_ps3_pkg_port: 8102" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook default port is 8102" 'grep -q "retronas_ps3_pkg_port | default(8102)" "${PLAY}"'
check "3DS CIA server default stays 8100" 'grep -q "retronas_3ds_ciaserver_port | default(8100)" "${REPO}/ansible/install_3ds_ciaserver.yml"'
check "README documents the module" \
  'grep -q "^## Optional: PS3 PKGi / FPKGi+ / ezRemote" "${REPO}/README.md" && grep -q "8102" "${REPO}/README.md"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== menu"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "ps3_pkg"]
assert len(matches) == 1 and matches[0]["type"] == "dialog" and matches[0]["command"] == "ps3_pkg", matches
assert matches[0]["index"] == "121", matches[0]
idx = [i["index"] for i in items]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
assert len(set(idx)) == len(idx)

sub = json.load(open(repo + "/config/menu/ps3_pkg.json"))["menu"]
assert sub["id"] == "ps3_pkg"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "ps3_pkg"
assert os.path.exists(repo + "/ansible/install_ps3_pkg.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
cmds = {i["args"].split()[0] for i in scripts}
for needed in ("status", "check", "scan", "rebuild", "config", "guide"):
    assert needed in cmds, needed
for i in scripts:
    assert i["command"] == "ps3-pkg"
    assert "." not in i["command"]
    assert i["args"].endswith(" pause")
print("menu ok")
PY
}
check "install.json index 121 and ps3_pkg.json helper commands" t_menu

echo "== synthetic PKG header, RAP match, catalogs"
PKG_DIR="${T}/pkg"
mkdir -p "${PKG_DIR}/games" "${PKG_DIR}/updates" "${PKG_DIR}/dlc" "${PKG_DIR}/themes" "${PKG_DIR}/rap"
"${PYTHON}" - "${PKG_DIR}" <<'PY'
import os, struct, sys
pkg_dir = sys.argv[1]

def write_pkg(path, content_id, payload, content_type=None, package_type=None):
    header = bytearray(0xC0)
    header[0:4] = b"\x7fPKG"
    header[4:6] = struct.pack(">H", 0x8000)
    header[6:8] = struct.pack(">H", 0x0001)
    header[8:12] = struct.pack(">I", 0xC0)
    metas = []
    if content_type is not None:
        metas.append((0x02, struct.pack(">I", content_type)))
    if package_type is not None:
        metas.append((0x03, struct.pack(">I", package_type)))
    header[12:16] = struct.pack(">I", len(metas))
    header[16:20] = struct.pack(">I", 0x80)
    cid = content_id.encode("ascii")
    header[0x30:0x30 + len(cid)] = cid
    body = bytes(header)
    meta = b""
    for ident, data in metas:
        meta += struct.pack(">II", ident, len(data)) + data
    # pad so the file is larger than the header
    blob = body + meta + payload
    total = len(blob)
    blob = bytearray(blob)
    blob[0x18:0x20] = struct.pack(">Q", total)
    with open(path, "wb") as handle:
        handle.write(blob)

write_pkg(
    os.path.join(pkg_dir, "games", "Test Homebrew Game.pkg"),
    "UP0001-TEST99999_00-TESTGAME00000000",
    b"TEST-PS3-PKG-PAYLOAD-" * 32,
    content_type=0x05,
)
write_pkg(
    os.path.join(pkg_dir, "updates", "Test Homebrew Update.pkg"),
    "EP0001-TEST99999_00-TESTUPDATE000000",
    b"UPDATE-PAYLOAD",
    package_type=0x10,
)
write_pkg(
    os.path.join(pkg_dir, "dlc", "Test DLC Pack.pkg"),
    "UP0001-TEST99999_00-TESTDLC000000000",
    b"DLC-PAYLOAD",
    content_type=0x04,
)
write_pkg(
    os.path.join(pkg_dir, "themes", "Test Theme.pkg"),
    "JP0001-TEST99999_00-TESTTHEME0000000",
    b"THEME-PAYLOAD",
    content_type=0x09,
)
# Matching RAP: 16 dummy bytes, not a real licence key.
with open(os.path.join(pkg_dir, "rap", "UP0001-TEST99999_00-TESTGAME00000000.rap"), "wb") as handle:
    handle.write(bytes(range(16)))
# Unrelated RAP must not match the game.
with open(os.path.join(pkg_dir, "rap", "UNRELATED.rap"), "wb") as handle:
    handle.write(b"\xff" * 16)
PY

check "rebuild writes catalogs" \
  '"${PYTHON}" "${T}/ps3-pkg-server.py" --pkg-dir "${PKG_DIR}" --base-url "http://retronas.test:8102" --rebuild >"${T}/rebuild.out"'

t_parse() {
  "${PYTHON}" - "${T}/ps3-pkg-server.py" "${PKG_DIR}" <<'PY'
import importlib.util, os, sys
server, pkg_dir = sys.argv[1:3]
spec = importlib.util.spec_from_file_location("ps3pkg", server)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

game = os.path.join(pkg_dir, "games", "Test Homebrew Game.pkg")
info = mod.parse_pkg_header(game)
assert info["valid"] is True, info
assert info["content_id"] == "UP0001-TEST99999_00-TESTGAME00000000", info
assert info["title_id"] == "TEST99999", info
assert info["content_type"] == 0x05, info

theme = mod.parse_pkg_header(os.path.join(pkg_dir, "themes", "Test Theme.pkg"))
assert theme["content_type"] == 0x09, theme
assert theme["title_id"] == "TEST99999", theme

records = mod.scan_packages(pkg_dir, compute_checksum=True)
assert len(records) == 4, records
by_name = {r["filename"]: r for r in records}
game_r = by_name["Test Homebrew Game.pkg"]
assert game_r["category"] == "games", game_r
assert game_r["rap_matched"] is True, game_r
assert game_r["rap_hex"] == bytes(range(16)).hex().upper()
assert game_r["checksum"] and len(game_r["checksum"]) == 64
assert by_name["Test Homebrew Update.pkg"]["category"] == "updates"
assert by_name["Test DLC Pack.pkg"]["category"] == "dlc"
assert by_name["Test Theme.pkg"]["category"] == "themes"
assert by_name["Test Homebrew Update.pkg"]["rap_matched"] is False

# scan CLI must not print RAP hex
print("parse ok")
PY
}
check "PKG header parse, title id, category, RAP match" t_parse

t_catalog() {
  "${PYTHON}" - "${PKG_DIR}" <<'PY'
import os, sys
pkg = sys.argv[1]
games = open(os.path.join(pkg, "pkgi_games.txt")).read().splitlines()
assert games[0] == "contentid,type,name,description,rap,url,size,checksum", games[0]
assert len(games) == 2, games
row = games[1].split(",")
assert row[0] == "UP0001-TEST99999_00-TESTGAME00000000", row
assert row[1] == "1", row
assert row[2] == "Test Homebrew Game", row
assert row[4] == bytes(range(16)).hex().upper(), row
assert row[5] == "http://retronas.test:8102/pkg/games/Test%20Homebrew%20Game.pkg", row
assert int(row[6]) > 0xC0, row
assert len(row[7]) == 64, row

updates = open(os.path.join(pkg, "pkgi_updates.txt")).read().splitlines()
assert len(updates) == 2 and updates[1].split(",")[1] == "6", updates
dlcs = open(os.path.join(pkg, "pkgi_dlcs.txt")).read().splitlines()
assert len(dlcs) == 2 and dlcs[1].split(",")[1] == "2", dlcs
themes = open(os.path.join(pkg, "pkgi_themes.txt")).read().splitlines()
assert len(themes) == 2 and themes[1].split(",")[1] == "3", themes
mixed = open(os.path.join(pkg, "pkgi.txt")).read().splitlines()
assert len(mixed) == 5, mixed
db = open(os.path.join(pkg, "dbformat.txt")).read().splitlines()
assert db[0] == "," and "contentid" in db[1], db
cfg = open(os.path.join(pkg, "config.txt")).read()
assert "url_games http://retronas.test:8102/pkgi_games.txt" in cfg, cfg
print("catalog ok")
PY
}
check "PKGi CSV catalogs, dbformat.txt and config.txt" t_catalog

echo "== helper CLI"
export PS3_PKG_DIR="${PKG_DIR}"
export PS3_PKG_SERVER="${T}/ps3-pkg-server.py"
export PS3_PKG_PORT=8102
export PS3_PKG_BASE_URL="http://retronas.test:8102"
export PYTHON
chmod +x "${T}/ps3-pkg.sh"
check "helper status" 'bash "${T}/ps3-pkg.sh" status | grep -q "PS3 PKG"'
check "helper scan hides RAP hex" \
  'bash "${T}/ps3-pkg.sh" scan >"${T}/scan.json" && grep -q "TEST99999" "${T}/scan.json" && ! grep -q "$(python3 -c "print(bytes(range(16)).hex().upper())")" "${T}/scan.json"'
check "helper rebuild" 'bash "${T}/ps3-pkg.sh" rebuild | grep -q "Rebuilt PKGi catalogs"'
check "helper config prints PKGi path and ezRemote URL" \
  'bash "${T}/ps3-pkg.sh" config >"${T}/config.out" && grep -q "NP00PKGI3/USRDIR/config.txt" "${T}/config.out" && grep -q "url_games http://retronas.test:8102/pkgi_games.txt" "${T}/config.out" && grep -q "http://retronas.test:8102/" "${T}/config.out"'
check "helper guide mentions PKGi and ezRemote" \
  'bash "${T}/ps3-pkg.sh" guide | grep -q "PKGi PS3" && bash "${T}/ps3-pkg.sh" guide | grep -q "ezRemote"'
check "helper accepts duplicated menu args" \
  'bash "${T}/ps3-pkg.sh" status status | grep -q "PKG directory"'
check "helper check validates folders" \
  'bash "${T}/ps3-pkg.sh" check | grep -q "check passed"'

echo "== live HTTP server"
PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/ps3-pkg-server.py" --host 127.0.0.1 --port "${PORT}" --pkg-dir "${PKG_DIR}" --base-url "http://127.0.0.1:${PORT}" >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" "${PKG_DIR}" <<'PY'
import json, os, sys, urllib.error, urllib.request
base, pkg_dir = sys.argv[1:3]

health = json.loads(urllib.request.urlopen(base + "/health").read())
assert health["status"] == "ok" and health["total_packages"] == 4, health
assert health["rap_matched"] == 1, health

games = urllib.request.urlopen(base + "/pkgi_games.txt").read().decode()
assert "Test Homebrew Game" in games
assert bytes(range(16)).hex().upper() in games

cfg = urllib.request.urlopen(base + "/config.txt").read().decode()
assert "/pkgi_games.txt" in cfg

listing = urllib.request.urlopen(base + "/").read().decode()
assert "games/" in listing and "rap/" in listing

pkg_url = base + "/pkg/games/Test%20Homebrew%20Game.pkg"
req_head = urllib.request.Request(pkg_url, method="HEAD")
with urllib.request.urlopen(req_head) as resp:
    assert resp.status == 200
    size = int(resp.headers["Content-Length"])
    assert resp.headers["Accept-Ranges"] == "bytes"
    assert size == os.path.getsize(os.path.join(pkg_dir, "games", "Test Homebrew Game.pkg"))

body = urllib.request.urlopen(pkg_url).read()
assert body[:4] == b"\x7fPKG"

req_range = urllib.request.Request(pkg_url, headers={"Range": "bytes=0-3"})
with urllib.request.urlopen(req_range) as resp:
    assert resp.status == 206
    assert resp.read() == b"\x7fPKG"

rap = urllib.request.urlopen(base + "/rap/UP0001-TEST99999_00-TESTGAME00000000.rap").read()
assert rap == bytes(range(16))

# Direct relative URL used by directory listing / nginx-style paths
direct = urllib.request.urlopen(base + "/games/Test%20Homebrew%20Game.pkg").read()
assert direct[:4] == b"\x7fPKG"

for bad in (
    base + "/pkg/../../etc/passwd",
    base + "/pkg/..%2f..%2fetc/passwd",
    base + "/rap/../../etc/passwd",
    base + "/../../etc/passwd",
):
    try:
        urllib.request.urlopen(bad)
        raise AssertionError("path traversal should have failed: " + bad)
    except urllib.error.HTTPError as err:
        assert err.code in (403, 404), (bad, err.code)
print("http ok")
PY
}
check "health, catalogs, listing, GET, HEAD, Range 206, RAP, traversal rejection" t_http

echo "== symlink boundary"
OUTSIDE="${T}/outside"
mkdir -p "${OUTSIDE}"
"${PYTHON}" - "${PKG_DIR}" "${OUTSIDE}" <<'PY'
import os, sys
pkg, outside = sys.argv[1:3]
src = os.path.join(pkg, "games", "Test Homebrew Game.pkg")
os.symlink("Test Homebrew Game.pkg", os.path.join(pkg, "games", "Inside Link.pkg"))
with open(os.path.join(outside, "Outside Game.pkg"), "wb") as handle:
    handle.write(open(src, "rb").read())
os.symlink(os.path.join(outside, "Outside Game.pkg"), os.path.join(pkg, "games", "Outside Link.pkg"))
PY
check "rebuild after symlink fixtures" \
  '"${PYTHON}" "${T}/ps3-pkg-server.py" --pkg-dir "${PKG_DIR}" --base-url "http://127.0.0.1:${PORT}" --rebuild >/dev/null'
t_links() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import sys, urllib.error, urllib.request
base = sys.argv[1]
games = urllib.request.urlopen(base + "/pkgi_games.txt").read().decode()
assert "Inside%20Link.pkg" in games or "Inside Link.pkg" in games, games
assert "Outside" not in games, games
assert urllib.request.urlopen(base + "/pkg/games/Inside%20Link.pkg").status == 200
try:
    urllib.request.urlopen(base + "/pkg/games/Outside%20Link.pkg")
    raise AssertionError("escaping symlink should not be served")
except urllib.error.HTTPError as err:
    assert err.code == 404, err.code
print("links ok")
PY
}
check "inside symlink listed and served, escaping symlink rejected" t_links

echo
echo "PS3 PKG TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
