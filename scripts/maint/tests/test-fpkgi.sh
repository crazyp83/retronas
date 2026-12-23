#!/bin/bash
#
# Maintainer test for the PS4 FPKGi module: renders templates, checks playbook
# syntax, menu JSON, systemd unit, and runs a live HTTP test against a
# temporary package directory (catalog JSON, config.json, full GET, HEAD,
# Range 206, cover image, and path-traversal rejection).
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_fpkgi"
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
    my_name="fpkgi",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    fpkgi_host="0.0.0.0",
    fpkgi_port=8098,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "fpkgi-server.py renders"  'render "${TPL}/fpkgi-server.py.j2" "${T}/fpkgi-server.py"'
check "fpkgi.service renders"    'render "${TPL}/fpkgi.service.j2" "${T}/fpkgi.service"'
check "fpkgi-status.sh renders"  'render "${TPL}/fpkgi-status.sh.j2" "${T}/fpkgi-status.sh"'

echo "== syntax"
check "fpkgi-server.py compiles" '"${PYTHON}" -m py_compile "${T}/fpkgi-server.py"'
check "fpkgi-status.sh bash -n"  'bash -n "${T}/fpkgi-status.sh"'
check "playbook is valid YAML"   '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_fpkgi.yml"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_fpkgi.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== systemd unit"
U="${T}/fpkgi.service"
check "ExecStart runs fpkgi-server.py" 'grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/fpkgi/fpkgi-server.py " "${U}"'
check "RequiresMountsFor set"          'grep -q "^RequiresMountsFor=/data/retronas$" "${U}"'
check "WantedBy multi-user.target"     'grep -q "^WantedBy=multi-user.target$" "${U}"'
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
matches = [i for i in items if i["id"] == "fpkgi"]
assert len(matches) == 1 and matches[0]["type"] == "dialog" and matches[0]["command"] == "fpkgi", matches
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"

sub = json.load(open(repo + "/config/menu/fpkgi.json"))["menu"]
assert sub["id"] == "fpkgi"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "fpkgi"
assert os.path.exists(repo + "/ansible/install_fpkgi.yml")
PY
}
check "install.json and fpkgi.json valid" t_menu

echo "== live HTTP server functional tests"
PKG_DIR="${T}/pkg"
mkdir -p "${PKG_DIR}/updates"
"${PYTHON}" - "${PKG_DIR}" <<'PY'
import os, sys
pkg_dir = sys.argv[1]
# Synthetic non-copyrighted test package with PS4 PKG magic + content_id
header = bytearray(0x80)
header[0:4] = b"\x7fCNT"
cid = b"UP0001-CUSA99999_00-TESTGAME00000000"
header[0x40:0x40 + len(cid)] = cid
payload = bytes(header) + b"TEST-FPKGI-PAYLOAD-" * 64
with open(os.path.join(pkg_dir, "Test Homebrew Game v1.00.pkg"), "wb") as f:
    f.write(payload)
with open(os.path.join(pkg_dir, "Test Homebrew Game v1.00.png"), "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n")
with open(os.path.join(pkg_dir, "updates", "Test Update [EUR] v1.01.pkg"), "wb") as f:
    f.write(b"UPDATE-PAYLOAD-BYTES")
PY

PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/fpkgi-server.py" --host 127.0.0.1 --port "${PORT}" --pkg-dir "${PKG_DIR}" >"${T}/server.log" 2>&1 &
SERVER_PID=$!

# Wait for server to listen
for _ in $(seq 1 30); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import json, sys, urllib.error, urllib.request

base = sys.argv[1]

# 1. Health endpoint
health = json.loads(urllib.request.urlopen(f"{base}/health").read())
assert health["status"] == "ok" and health["total_packages"] == 2, health

# 2. GAMES.json catalog
games = json.loads(urllib.request.urlopen(f"{base}/GAMES.json").read())
assert "DATA" in games and len(games["DATA"]) == 1, games
pkg_url, meta = next(iter(games["DATA"].items()))
assert pkg_url.startswith(f"{base}/pkg/"), pkg_url
assert meta["title_id"] == "CUSA99999", meta
assert meta["region"] == "USA", meta
assert meta["version"] == "1.00", meta
assert meta["size"] == 0x80 + len(b"TEST-FPKGI-PAYLOAD-") * 64, meta
assert meta["cover_url"] and meta["cover_url"].startswith(f"{base}/cover/"), meta

# 3. UPDATES.json catalog
updates = json.loads(urllib.request.urlopen(f"{base}/UPDATES.json").read())
assert len(updates["DATA"]) == 1, updates
u_url, u_meta = next(iter(updates["DATA"].items()))
assert u_meta["region"] == "EUR" and u_meta["version"] == "1.01", u_meta

# 4. config.json helper
cfg = json.loads(urllib.request.urlopen(f"{base}/config.json").read())
assert cfg["preferences"]["application"]["populateViaWeb"] is True
assert cfg["preferences"]["content_urls"]["games"] == f"{base}/GAMES.json"

# 5. Full GET and HEAD on test package
req_head = urllib.request.Request(pkg_url, method="HEAD")
with urllib.request.urlopen(req_head) as r:
    assert r.status == 200
    assert int(r.headers["Content-Length"]) == meta["size"]
    assert r.headers["Accept-Ranges"] == "bytes"

body = urllib.request.urlopen(pkg_url).read()
assert len(body) == meta["size"] and body[:4] == b"\x7fCNT"

# 6. HTTP Range request (206 Partial Content)
req_range = urllib.request.Request(pkg_url, headers={"Range": "bytes=0-3"})
with urllib.request.urlopen(req_range) as r:
    assert r.status == 206
    assert r.read() == b"\x7fCNT"

# 7. Cover image fetch
cover = urllib.request.urlopen(meta["cover_url"]).read()
assert cover.startswith(b"\x89PNG")

# 8. Path traversal rejected
try:
    urllib.request.urlopen(f"{base}/pkg/../../etc/passwd")
    raise AssertionError("path traversal should have failed")
except urllib.error.HTTPError as e:
    assert e.code in (403, 404), e.code
PY
}
check "catalog, config, GET, HEAD, Range 206, cover, and traversal rejection" t_http

echo "== symlinked packages"
OUTSIDE_DIR="${T}/outside"
mkdir -p "${OUTSIDE_DIR}"
"${PYTHON}" - "${PKG_DIR}" "${OUTSIDE_DIR}" <<'PY'
import os, sys
pkg_dir, outside = sys.argv[1:3]
with open(os.path.join(pkg_dir, "Test Homebrew Game v1.00.pkg"), "rb") as src:
    data = src.read()
# A symlink whose target is inside the root should be listed and served.
with open(os.path.join(pkg_dir, "inside-target.pkg"), "wb") as f:
    f.write(data)
os.symlink("inside-target.pkg", os.path.join(pkg_dir, "Inside Link.pkg"))
# A symlink whose target is outside the root should not be advertised.
with open(os.path.join(outside, "Outside Game.pkg"), "wb") as f:
    f.write(data)
os.symlink(os.path.join(outside, "Outside Game.pkg"), os.path.join(pkg_dir, "Outside Link.pkg"))
PY
t_links() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import json, sys, urllib.error, urllib.parse, urllib.request
base = sys.argv[1]
games = json.loads(urllib.request.urlopen(f"{base}/GAMES.json").read())["DATA"]
names = sorted(urllib.parse.unquote(u.rsplit("/", 1)[1]) for u in games)
assert "Inside Link.pkg" in names, names
assert "Outside Link.pkg" not in names, names
# Every advertised URL must be downloadable
for u in games:
    assert urllib.request.urlopen(u).status == 200, u
try:
    urllib.request.urlopen(f"{base}/pkg/Outside%20Link.pkg")
    raise AssertionError("escaping symlink should not be served")
except urllib.error.HTTPError as e:
    assert e.code == 404, e.code
PY
}
check "inside symlink listed and served, escaping symlink not advertised" t_links

echo
echo "FPKGI TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
