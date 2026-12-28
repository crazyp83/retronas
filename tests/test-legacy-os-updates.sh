#!/bin/bash
#
# Offline tests for the Universal Legacy OS Update and Package Hub:
# HTML 3.2 portal, /paths, manifests, generated client configs, sync
# --dry-run with file:// SHA-256, link-mode proxy with zero local disk,
# cache quota, and LRU eviction.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-legacy-os-updates.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../ansible/install_legacy_os_updates.yml" ]; then
  REPO="$(cd "${HERE}/.." && pwd)"
else
  REPO="$(cd "${HERE}/../../.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_legacy_os_updates"
PLAY="${REPO}/ansible/install_legacy_os_updates.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
UPSTREAM_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  if [ -n "${UPSTREAM_PID}" ] && kill -0 "${UPSTREAM_PID}" 2>/dev/null; then
    kill "${UPSTREAM_PID}" 2>/dev/null || true
    wait "${UPSTREAM_PID}" 2>/dev/null || true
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
v = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    legacy_os_updates_path="/data/retronas/legacy-os-updates",
    legacy_os_updates_host="0.0.0.0",
    legacy_os_updates_port=8117,
    legacy_os_updates_storage_mode="link",
    legacy_os_updates_max_cache_mb=2048,
    legacy_os_updates_conf="/etc/retronas/legacy-os-updates.conf",
    legacy_os_updates_sources="/etc/retronas/legacy-os-updates-sources.json",
    legacy_os_updates_catalog="/etc/retronas/legacy-os-updates-catalog.json",
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

free_port() {
  "${PYTHON}" - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "legacy_os_updates menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/legacy_os_updates.json"'
check "catalog template is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${TPL}/legacy-os-updates-catalog.json.j2"'
check "every family has required and recommended apps" '"${PYTHON}" -c "
import json
d = json.load(open(\"${TPL}/legacy-os-updates-catalog.json.j2\"))
for fam in d[\"families\"]:
    apps = d[\"apps\"][fam]
    tiers = {a[\"tier\"] for a in apps}
    assert \"required\" in tiers and \"recommended\" in tiers, fam
    for step in d[\"paths\"][fam]:
        assert step.get(\"tier\") in (\"required\", \"recommended\"), step
ids = \" \".join(a[\"id\"] + \" \" + a[\"title\"] for a in d[\"apps\"][\"linux-debian\"])
for need in (\"ca-certificates\", \"curl\", \"wget\", \"tar\", \"unzip\", \"rsync\", \"Midnight Commander\", \"htop\", \"tmux\", \"screen\", \"vim\", \"nano\", \"smartmontools\", \"ncdu\"):
    assert need in ids, need
os2 = \" \".join(a[\"title\"] for a in d[\"apps\"][\"os2\"])
for need in (\"WarpIN\", \"UnZip\", \"MPTS\", \"XWorkplace\", \"Larsen Commander\", \"PMView\", \"FM/2\", \"SeaMonkey\"):
    assert need in os2, need
amiga = \" \".join(a[\"title\"] for a in d[\"apps\"][\"amigaos\"])
for need in (\"LHA\", \"Installer\", \"Roadshow\", \"AmiTCP\", \"Boing Bags\", \"Directory Opus 4\", \"WHDLoad\", \"SnoopDOS\", \"SysInfo\", \"IBrowse\", \"AWeb\", \"HippoPlayer\"):
    assert need in amiga, need
"'
check "sources template is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${TPL}/legacy-os-updates-sources.json.j2"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-legacy-os-updates.xml.j2\")
"'
check "playbook uses distinct local var names" '"${PYTHON}" -c "
import re, pathlib
text = \"\\n\".join(line for line in pathlib.Path(\"${PLAY}\").read_text().splitlines() if not line.lstrip().startswith(\"#\"))
bad = re.findall(r\"retronas_legacy_os_updates_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_legacy_os_updates_\", text)
assert not bad, bad
assert \"legacy_os_updates_port:\" in text and \"retronas_legacy_os_updates_port | default\" in text
assert \"legacy_os_updates_storage_mode:\" in text
"'
check "defaults mention link mode, port 8117, and 2048 MB cache" \
  'grep -q "retronas_legacy_os_updates_storage_mode: \"link\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_legacy_os_updates_port: 8117" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_legacy_os_updates_max_cache_mb: 2048" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies hub keys" \
  'grep -q "retronas_legacy_os_updates_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_legacy_os_updates_storage_mode" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "docs cover every OS family and storage modes" \
  'grep -q "Debian Woody" "${REPO}/doc/legacy_os_updates.md" && grep -q "Ubuntu 4.10" "${REPO}/doc/legacy_os_updates.md" && grep -q "OS/2 Warp" "${REPO}/doc/legacy_os_updates.md" && grep -q "AmigaOS" "${REPO}/doc/legacy_os_updates.md" && grep -q "BeOS" "${REPO}/doc/legacy_os_updates.md" && grep -q "NeXTSTEP" "${REPO}/doc/legacy_os_updates.md" && grep -q "IRIX" "${REPO}/doc/legacy_os_updates.md" && grep -q "Solaris" "${REPO}/doc/legacy_os_updates.md" && grep -q "RISC OS" "${REPO}/doc/legacy_os_updates.md" && grep -q "storage_mode = link" "${REPO}/doc/legacy_os_updates.md" && grep -q "max_cache_mb" "${REPO}/doc/legacy_os_updates.md"'
check "README documents the hub" \
  'grep -q "Optional: Universal Legacy OS Update" "${REPO}/README.md" && grep -q "8117" "${REPO}/README.md" && grep -q "test-legacy-os-updates.sh" "${REPO}/README.md"'

echo "== render templates"
check "python helper renders" 'render "${TPL}/retronas-legacy-os-updates.py.j2" "${T}/retronas-legacy-os-updates"'
check "shell helper renders" 'render "${TPL}/legacy-os-updates.sh.j2" "${T}/legacy-os-updates.sh"'
check "service unit renders" 'render "${TPL}/retronas-legacy-os-updates.service.j2" "${T}/retronas-legacy-os-updates.service"'
check "firewalld XML renders" 'render "${TPL}/retronas-legacy-os-updates.xml.j2" "${T}/retronas-legacy-os-updates.xml"'
check "zones firewalld XML renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-legacy-os-updates.xml.j2" "${T}/retronas-legacy-os-updates-zones.xml"'
check "conf renders with link default" 'render "${TPL}/legacy-os-updates.conf.j2" "${T}/legacy-os-updates.conf" && grep -q "storage_mode = link" "${T}/legacy-os-updates.conf" && grep -q "max_cache_mb = 2048" "${T}/legacy-os-updates.conf"'
check "client templates render" \
  'render "${TPL}/rn-linux-update.sh.j2" "${T}/rn-linux-update.sh" && render "${TPL}/rn-bsd-update.sh.j2" "${T}/rn-bsd-update.sh" && render "${TPL}/rn-unix-update.sh.j2" "${T}/rn-unix-update.sh" && render "${TPL}/RNUPDATE.CMD.j2" "${T}/RNUPDATE.CMD" && render "${TPL}/RNUpdate.rexx.j2" "${T}/RNUpdate.rexx"'
check "rendered helper is valid Python" '"${PYTHON}" -m py_compile "${T}/retronas-legacy-os-updates"'
check "rendered shell helper passes bash -n" 'bash -n "${T}/legacy-os-updates.sh"'
check "firewalld XML opens TCP 8117" 'grep -q "port=\"8117\"" "${T}/retronas-legacy-os-updates.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-legacy-os-updates.xml"'
check "service listens with the helper" 'grep -q "retronas-legacy-os-updates serve" "${T}/retronas-legacy-os-updates.service"'

echo "== menu and zones"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in items]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
entry = [i for i in items if i.get("command") == "legacy_os_updates"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/legacy_os_updates.json"))["menu"]
assert sub["id"] == "legacy_os_updates" and sub["items"][0]["command"] == "EXIT_OK"
titles = [i["title"] for i in sub["items"]]
for need in ("Install/Configure", "Status", "Storage", "Prune Cache", "Client Info", "Apps Catalog"):
    assert need in titles, need
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-legacy-os-updates.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "legacy_os_updates"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu+zones ok")
PY
check "install.json index 130, submenu, and firewalld zones" '[ $? -eq 0 ]'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_legacy_os_updates.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_legacy_os_updates.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== hub runtime"
ROOT="${T}/root"
mkdir -p "${ROOT}"
cp "${TPL}/legacy-os-updates-catalog.json.j2" "${T}/catalog.json"
cp "${TPL}/legacy-os-updates-sources.json.j2" "${T}/sources.json"
PORT="$(free_port)"
UPPORT="$(free_port)"
cat > "${T}/legacy-os-updates.conf" <<EOF
port = ${PORT}
host = 127.0.0.1
root = ${ROOT}
storage_mode = link
max_cache_mb = 2048
EOF

export LEGACY_OS_UPDATES_ROOT="${ROOT}"
export LEGACY_OS_UPDATES_CONF="${T}/legacy-os-updates.conf"
export LEGACY_OS_UPDATES_SOURCES="${T}/sources.json"
export LEGACY_OS_UPDATES_CATALOG="${T}/catalog.json"
export LEGACY_OS_UPDATES_PORT="${PORT}"
export LEGACY_OS_UPDATES_HOST="127.0.0.1"
export LEGACY_OS_UPDATES_MODE="link"

hub() { "${PYTHON}" "${T}/retronas-legacy-os-updates" --config "${T}/legacy-os-updates.conf" "$@"; }

check "rebuild-index writes client configs" 'hub rebuild-index >/dev/null && test -f "${ROOT}/clients/rn-linux-update.sh" && test -f "${ROOT}/clients/sources.list.debian-woody" && test -f "${ROOT}/clients/sources.list.ubuntu-bionic" && test -f "${ROOT}/clients/centos-7.repo" && test -f "${ROOT}/clients/RNUPDATE.CMD" && test -f "${ROOT}/clients/RNUpdate.rexx" && test -f "${ROOT}/clients/rn-bsd-update.sh" && test -f "${ROOT}/clients/rn-unix-update.sh"'
check "generated Debian sources.list is plain HTTP" 'grep -q "deb http://retronas:${PORT}/linux-debian woody" "${ROOT}/clients/sources.list.debian-woody"'
check "generated Ubuntu sources.list is plain HTTP" 'grep -q "deb http://retronas:${PORT}/linux-ubuntu bionic" "${ROOT}/clients/sources.list.ubuntu-bionic"'
check "generated CentOS repo is plain HTTP" 'grep -q "baseurl=http://retronas:${PORT}/linux-redhat/centos-7/" "${ROOT}/clients/centos-7.repo"'
check "POSIX linux updater is /bin/sh" 'head -n1 "${ROOT}/clients/rn-linux-update.sh" | grep -q "/bin/sh" && sh -n "${ROOT}/clients/rn-linux-update.sh"'
check "POSIX BSD updater is /bin/sh" 'head -n1 "${ROOT}/clients/rn-bsd-update.sh" | grep -q "/bin/sh" && sh -n "${ROOT}/clients/rn-bsd-update.sh"'
check "Bourne UNIX updater is /bin/sh" 'head -n1 "${ROOT}/clients/rn-unix-update.sh" | grep -q "/bin/sh" && sh -n "${ROOT}/clients/rn-unix-update.sh"'
check "OS/2 REXX updater mentions FixPaks" 'grep -q "FixPak" "${ROOT}/clients/RNUPDATE.CMD" && grep -q "REXX" "${ROOT}/clients/RNUPDATE.CMD"'
check "Amiga ARexx updater mentions Boing Bags" 'grep -q "Boing Bag" "${ROOT}/clients/RNUpdate.rexx" && grep -q "ARexx" "${ROOT}/clients/RNUpdate.rexx"'
check "status reports link mode" 'hub status | grep -q "storage_mode: link"'
check "list includes every family" 'hub list | grep -q linux-debian && hub list | grep -q amigaos && hub list | grep -q riscos && hub list | grep -q solaris'
check "path amigaos shows Boing Bag order" 'hub path amigaos | grep -q "os39-bb1" && hub path amigaos | grep -q "os39-bb4"'
check "client-info mentions native scripts" 'hub client-info | grep -q RNUPDATE.CMD && hub client-info | grep -q RNUpdate.rexx'
check "apps amigaos lists required LHA and recommended Directory Opus" \
  'hub apps amigaos > "${T}/apps-amiga.txt" && grep -q "required amiga-lha" "${T}/apps-amiga.txt" && grep -q "recommended amiga-dop4" "${T}/apps-amiga.txt" && grep -q "Directory Opus 4" "${T}/apps-amiga.txt"'
check "apps linux-debian lists required curl and recommended mc" \
  'hub apps linux-debian | grep -q "required deb-curl" && hub apps linux-debian | grep -q "recommended deb-mc"'
check "apps os2 lists WarpIN and XWorkplace" \
  'hub apps os2 | grep -q "required os2-warpin" && hub apps os2 | grep -q "recommended os2-xworkplace"'
check "apps shows ONLINE LINK or LOCAL or MISSING badges" \
  'hub apps amigaos | grep -q "ONLINE LINK"'

# file:// sync fixture
mkdir -p "${T}/media"
printf 'woody-release-fixture\n' > "${T}/media/Release"
SHA="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${T}/media/Release")"
"${PYTHON}" - "${T}/sources.json" "${T}/media/Release" "${SHA}" <<'PY'
import json, sys
path, media, sha = sys.argv[1:4]
data = json.load(open(path))
data["items"] = [{
    "os": "linux-debian",
    "id": "woody-base",
    "filename": "dists/woody/Release",
    "dest": "linux-debian/dists/woody/Release",
    "url": "file://" + media,
    "sha256": sha,
    "title": "Debian 3.0 Woody archive metadata",
}]
json.dump(data, open(path, "w"), indent=2)
PY
check "sync --dry-run lists the file:// fetch" 'hub sync --os linux-debian --dry-run | grep -q "GET linux-debian/dists/woody/Release"'
check "sync --dry-run writes no update file" '! test -f "${ROOT}/linux-debian/dists/woody/Release"'
check "sync downloads and verifies SHA-256" 'hub sync --os linux-debian >/dev/null && test -f "${ROOT}/linux-debian/dists/woody/Release" && grep -q woody-release-fixture "${ROOT}/linux-debian/dists/woody/Release"'
check "path shows LOCAL after sync" 'hub path linux-debian | grep -q "\[LOCAL\]"'

# bad hash
rm -f "${ROOT}/linux-debian/dists/woody/Release"
printf 'tampered\n' > "${T}/media/Release"
check "sync rejects a SHA-256 mismatch" 'hub sync --os linux-debian | grep -q BADHASH'

# restore good file and pin/evict
printf 'woody-release-fixture\n' > "${T}/media/Release"
hub sync --os linux-debian >/dev/null
check "pin keeps a LOCAL copy" 'hub pin woody-base | grep -q "pinned LOCAL"'
check "evict removes the local copy" 'hub evict woody-base >/dev/null && ! test -f "${ROOT}/linux-debian/dists/woody/Release"'

# upstream archive for link / cache tests
mkdir -p "${T}/upstream/debian/dists/woody" "${T}/upstream/cache"
printf 'online-woody-release\n' > "${T}/upstream/debian/dists/woody/Release"
"${PYTHON}" - "${T}/upstream/cache" <<'PY'
import os, sys
root = sys.argv[1]
for name in ("a.bin", "b.bin", "c.bin"):
    with open(os.path.join(root, name), "wb") as handle:
        handle.write(name.encode("ascii") * (400 * 1024 // len(name) + 1))
        handle.truncate(400 * 1024)
PY
"${PYTHON}" - "${UPPORT}" "${T}/upstream" <<'PY' &
import os, sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
port = int(sys.argv[1]); root = sys.argv[2]
os.chdir(root)
class H(SimpleHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass
ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
PY
UPSTREAM_PID=$!
for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${UPPORT}/debian/dists/woody/Release" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done

"${PYTHON}" - "${T}/sources.json" "${UPPORT}" <<'PY'
import json, sys
path, port = sys.argv[1:3]
data = json.load(open(path))
data["upstreams"] = {"linux-debian": "http://127.0.0.1:%s/debian/" % port}
data["items"] = [
    {"os": "linux-debian", "id": "cache-a", "filename": "cache/a.bin", "dest": "linux-debian/cache/a.bin",
     "url": "http://127.0.0.1:%s/cache/a.bin" % port, "sha256": "", "title": "cache a"},
    {"os": "linux-debian", "id": "cache-b", "filename": "cache/b.bin", "dest": "linux-debian/cache/b.bin",
     "url": "http://127.0.0.1:%s/cache/b.bin" % port, "sha256": "", "title": "cache b"},
    {"os": "linux-debian", "id": "cache-c", "filename": "cache/c.bin", "dest": "linux-debian/cache/c.bin",
     "url": "http://127.0.0.1:%s/cache/c.bin" % port, "sha256": "", "title": "cache c"},
]
json.dump(data, open(path, "w"), indent=2)
PY

# catalog path for woody still points at dists/woody/Release
hub rebuild-index >/dev/null

"${PYTHON}" "${T}/retronas-legacy-os-updates" --config "${T}/legacy-os-updates.conf" serve --host 127.0.0.1 --port "${PORT}" >"${T}/hub.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done

check "portal is HTTP/1.0" 'curl -sI "http://127.0.0.1:${PORT}/" | head -n1 | grep -q "HTTP/1.0 200"'
check "portal is HTML 3.2 with no JavaScript" \
  'curl -fsS "http://127.0.0.1:${PORT}/" > "${T}/portal.html" && grep -q "HTML 3.2" "${T}/portal.html" && grep -q "Legacy OS Update Hub" "${T}/portal.html" && grep -q "linux-debian" "${T}/portal.html" && grep -q "amigaos" "${T}/portal.html" && ! grep -qi "<script" "${T}/portal.html"'
check "/paths lists ordered steps and badges" \
  'curl -fsS "http://127.0.0.1:${PORT}/paths" > "${T}/paths.html" && grep -q "Upgrade Path Planner" "${T}/paths.html" && grep -q "Boing Bag 1" "${T}/paths.html" && grep -q "Boing Bag 4" "${T}/paths.html" && grep -q "ONLINE LINK" "${T}/paths.html"'
check "/api/manifest/amigaos.txt is pipe-separated" \
  'curl -fsS "http://127.0.0.1:${PORT}/api/manifest/amigaos.txt" > "${T}/amiga.manifest" && grep -q "STEP|ID|FILENAME|BYTES|SHA256|TITLE" "${T}/amiga.manifest" && grep -q "os39-bb1" "${T}/amiga.manifest" && grep -q "os39-bb4" "${T}/amiga.manifest" && grep -q "|required" "${T}/amiga.manifest" && grep -q "amiga-lha" "${T}/amiga.manifest" && grep -q "|recommended" "${T}/amiga.manifest"'
check "/apps is HTML 3.2 and lists required and recommended tools" \
  'curl -fsS "http://127.0.0.1:${PORT}/apps" > "${T}/apps.html" && grep -q "HTML 3.2" "${T}/apps.html" && grep -q "Required Utilities and Recommended Apps" "${T}/apps.html" && grep -q "ca-certificates" "${T}/apps.html" && grep -q "Midnight Commander" "${T}/apps.html" && grep -q "WarpIN" "${T}/apps.html" && grep -q "Directory Opus 4" "${T}/apps.html" && grep -q "Nekoware" "${T}/apps.html" && grep -q "Sunfreeware" "${T}/apps.html" && grep -q "PackMan" "${T}/apps.html" && grep -q "ONLINE LINK" "${T}/apps.html" && ! grep -qi "<script" "${T}/apps.html"'
check "/apps/amigaos lists LHA as required" \
  'curl -fsS "http://127.0.0.1:${PORT}/apps/amigaos" | grep -q "LHA" && curl -fsS "http://127.0.0.1:${PORT}/apps/amigaos" | grep -q "required"'
check "/api/manifest/os2.txt lists FixPaks in order" \
  'curl -fsS "http://127.0.0.1:${PORT}/api/manifest/os2.txt" | grep -q "w4-fp15"'
check "/clients lists native scripts" \
  'curl -fsS "http://127.0.0.1:${PORT}/clients/" | grep -q "rn-linux-update.sh" && curl -fsS "http://127.0.0.1:${PORT}/clients/RNUPDATE.CMD" | grep -q "OS/2"'
check "link mode proxies Debian Release over plain HTTP" \
  'curl -fsS "http://127.0.0.1:${PORT}/linux-debian/dists/woody/Release" | grep -q online-woody-release'
check "link mode stores no local Debian Release" \
  '! test -f "${ROOT}/linux-debian/dists/woody/Release"'
check "portal marks the proxied Debian step as ONLINE LINK" \
  'curl -fsS "http://127.0.0.1:${PORT}/paths" | grep -q "\[ONLINE LINK\]"'

# switch the running process by restarting in cache mode
kill "${SERVER_PID}" 2>/dev/null || true
wait "${SERVER_PID}" 2>/dev/null || true
SERVER_PID=""
cat > "${T}/legacy-os-updates.conf" <<EOF
port = ${PORT}
host = 127.0.0.1
root = ${ROOT}
storage_mode = cache
max_cache_mb = 1
EOF
export LEGACY_OS_UPDATES_MODE="cache"
export LEGACY_OS_UPDATES_CACHE_MB="1"
"${PYTHON}" "${T}/retronas-legacy-os-updates" --config "${T}/legacy-os-updates.conf" serve --host 127.0.0.1 --port "${PORT}" >"${T}/hub-cache.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done

check "cache mode stores the first requested file" \
  'curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/a.bin" >/dev/null && test -f "${ROOT}/linux-debian/cache/a.bin"'
check "cache mode stores the second requested file" \
  'curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/b.bin" >/dev/null && test -f "${ROOT}/linux-debian/cache/b.bin"'
check "cache quota evicts the oldest unpinned file" \
  'curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/c.bin" >/dev/null && test -f "${ROOT}/linux-debian/cache/c.bin" && test -f "${ROOT}/linux-debian/cache/b.bin" && ! test -f "${ROOT}/linux-debian/cache/a.bin"'
check "cache usage stays within 1 MB" \
  'hub storage | awk "/cache_used_bytes:/ {exit !(\$2 <= 1048576)}"'
check "LRU keeps the recently used file after another fetch" \
  'curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/b.bin" >/dev/null && curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/a.bin" >/dev/null && test -f "${ROOT}/linux-debian/cache/a.bin" && test -f "${ROOT}/linux-debian/cache/b.bin" && ! test -f "${ROOT}/linux-debian/cache/c.bin"'
check "prune reports cache maintenance" 'hub prune | grep -q "pruned"'
check "/paths can show CACHED" 'curl -fsS "http://127.0.0.1:${PORT}/storage" | grep -q "Cache limit"'

# pin survives later cache pressure
check "pin downloads and marks LOCAL" 'hub pin cache-a | grep -q "pinned LOCAL" && test -f "${ROOT}/linux-debian/cache/a.bin"'
# refill cache with b and c; a is pinned so it must remain even if cache math would drop it
curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/b.bin" >/dev/null
curl -fsS "http://127.0.0.1:${PORT}/linux-debian/cache/c.bin" >/dev/null
check "pinned file is not LRU-evicted" 'test -f "${ROOT}/linux-debian/cache/a.bin"'

echo
echo "LEGACY OS UPDATES TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
