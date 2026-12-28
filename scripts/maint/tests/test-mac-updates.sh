#!/bin/bash
#
# Offline tests for the Classic Mac and legacy macOS Software Update server:
# HTML 3.2 portal, .sucatalog plists, OS 9 query endpoints, CatalogURL helpers,
# import/sync/path CLI, manifests, auto-updater clients, and every OS era.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-mac-updates.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_mac_updates"
PLAY="${REPO}/ansible/install_mac_updates.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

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
MU_PATH="${RN_PATH}/apple/updates"
mkdir -p "${RN_ROOT}/bin/mac_updates" "${RN_ROOT}/scripts" "${MU_PATH}" "${T}/etc" "${T}/import"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${MU_PATH}" <<'PY'
import sys, jinja2
src, dest, root, rpath, mupath = sys.argv[1:6]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    mac_updates_host="127.0.0.1",
    mac_updates_port=18116,
    mac_updates_path=mupath,
    mac_updates_advertise="127.0.0.1",
    mac_updates_afp_share="Mac Updates",
    mac_updates_port80=False,
    mac_updates_storage_mode="link",
    mac_updates_max_cache_mb=2048,
    retronas_mac_updates_port=8116,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "mac-updates.py renders" 'render "${TPL}/mac-updates.py.j2" "${T}/mac-updates.py"'
check "retronas-mac-updates renders" 'render "${TPL}/retronas-mac-updates.j2" "${T}/retronas-mac-updates"'
check "mac-updates.sh renders" 'render "${TPL}/mac-updates.sh.j2" "${T}/mac-updates.sh"'
check "service unit renders" 'render "${TPL}/retronas-mac-updates.service.j2" "${T}/retronas-mac-updates.service"'
check "firewalld xml renders" 'render "${TPL}/retronas-mac-updates.xml.j2" "${T}/retronas-mac-updates.xml"'
check "zones firewalld xml renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-mac-updates.xml.j2" "${T}/zones-mac-updates.xml"'
check "config renders" 'render "${TPL}/mac-updates.conf.j2" "${T}/mac-updates.conf"'
check "sources json renders" 'render "${TPL}/mac-updates-sources.json.j2" "${T}/mac-updates-sources.json"'
check "README renders" 'render "${TPL}/README.txt.j2" "${T}/README.txt"'
check "AFP snippet renders" 'render "${TPL}/afp-mac-updates.conf.j2" "${T}/afp-mac-updates.conf"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/mac-updates.py" "${T}/retronas-mac-updates" "${T}/mac-updates.sh" "${T}/mac-updates.conf" "${T}/README.txt"'

chmod 0755 "${T}/mac-updates.py" "${T}/retronas-mac-updates" "${T}/mac-updates.sh"
cp "${T}/mac-updates.py" "${RN_ROOT}/bin/mac_updates/mac-updates.py"
cp "${T}/retronas-mac-updates" "${RN_ROOT}/bin/retronas-mac-updates"

echo "== syntax"
check "mac-updates.py compiles" '"${PYTHON}" -m py_compile "${T}/mac-updates.py"'
check "retronas-mac-updates bash -n" 'bash -n "${T}/retronas-mac-updates"'
check "mac-updates.sh bash -n" 'bash -n "${T}/mac-updates.sh"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "sources json parses" '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"items\"]" "${T}/mac-updates-sources.json"'
check "default vars mention port 8116" 'grep -q "retronas_mac_updates_port: 8116" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook default port is 8116" 'grep -q "retronas_mac_updates_port | default(8116)" "${PLAY}"'
check "zones template default port is 8116" 'grep -q "default(8116)" "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-mac-updates.xml.j2"'
check "firewalld-zones lists retronas-mac-updates" 'grep -q "retronas-mac-updates" "${ZONES}"'
check "service unit name is retronas-mac-updates" 'grep -q "retronas-mac-updates" "${PLAY}" && grep -q "retronas-mac-updates serve" "${T}/retronas-mac-updates.service"'
check "firewall xml opens 8116/tcp" 'grep -q "port=\"8116\"" "${T}/zones-mac-updates.xml" && grep -q "protocol=\"tcp\"" "${T}/zones-mac-updates.xml"'
check "AFP snippet names the Mac Updates volume" 'grep -q "^\[Mac Updates\]$" "${T}/afp-mac-updates.conf" && grep -q "ea = ad" "${T}/afp-mac-updates.conf"'
check "playbook creates every OS era folder" \
  'grep -q "system1-5" "${PLAY}" && grep -q "macosx-10.0" "${PLAY}" && grep -q "macos-10.15" "${PLAY}" && grep -q "macosx-10.6" "${PLAY}"'
check "no copyrighted Apple payloads in module files" \
  '! grep -rI "This file is part of Mac OS" "${PLAY}" "${TPL}" "${REPO}/config/menu/mac_updates.json" "${REPO}/doc/mac_updates.md"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_mac_updates.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_mac_updates.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== menu"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "mac_updates"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "mac_updates", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
sub = json.load(open(repo + "/config/menu/mac_updates.json"))["menu"]
assert sub["id"] == "mac_updates"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "mac_updates"
assert os.path.exists(repo + "/ansible/install_mac_updates.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "list pause", "rebuild-catalog pause", "verify pause", "client-info pause", "sync-menu pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "script":
        assert i["command"] == "mac-updates"
assert os.path.isfile(repo + "/doc/mac_updates.md")
readme = open(repo + "/README.md").read()
assert "Optional: Classic Mac and legacy macOS Software Update" in readme
assert "8116" in readme
PY
}
check "install.json index 130 and mac_updates.json" t_menu

export MAC_UPDATES_ROOT="${MU_PATH}"
export MAC_UPDATES_HOST="127.0.0.1"
export MAC_UPDATES_PORT="18116"
export MAC_UPDATES_ADVERTISE="127.0.0.1"
export MAC_UPDATES_SOURCES="${T}/test-sources.json"
export MAC_UPDATES_CONF="${T}/missing.conf"
CLI=("${PYTHON}" "${T}/mac-updates.py" --root "${MU_PATH}" --host 127.0.0.1 --port 18116 --advertise 127.0.0.1)

echo "== import and catalog"
printf 'stand-in system 7.5.5 updater\n' > "${T}/import/OS755Update.sit"
printf 'stand-in mac os 8.6 updater\n' > "${T}/import/Mac_OS_8.6_Update.smi.bin"
printf 'stand-in mac os 9.2.2 updater\n' > "${T}/import/Mac_OS_9.2.2_Update.smi.bin"
printf 'stand-in 10.4.11 combo\n' > "${T}/import/MacOSXUpdCombo10.4.11PPC.dmg"
printf 'stand-in 10.6.8 combo\n' > "${T}/import/MacOSXUpdCombo10.6.8.dmg"
printf 'stand-in 10.15.7 combo\n' > "${T}/import/macOSUpdCombo10.15.7.dmg"
printf 'stand-in system 6.0.8\n' > "${T}/import/System_6.0.8.img"
printf 'stand-in system 5\n' > "${T}/import/System_5.img"

check "import system7" '"${CLI[@]}" import system7 "${T}/import/OS755Update.sit" >/dev/null'
check "import macos8" '"${CLI[@]}" import macos8 "${T}/import/Mac_OS_8.6_Update.smi.bin" >/dev/null'
check "import macos9" '"${CLI[@]}" import macos9 "${T}/import/Mac_OS_9.2.2_Update.smi.bin" >/dev/null'
check "import macosx-10.4" '"${CLI[@]}" import macosx-10.4 "${T}/import/MacOSXUpdCombo10.4.11PPC.dmg" >/dev/null'
check "import macosx-10.6" '"${CLI[@]}" import macosx-10.6 "${T}/import/MacOSXUpdCombo10.6.8.dmg" >/dev/null'
check "import macos-10.15" '"${CLI[@]}" import macos-10.15 "${T}/import/macOSUpdCombo10.15.7.dmg" >/dev/null'
check "import system6" '"${CLI[@]}" import system6 "${T}/import/System_6.0.8.img" >/dev/null'
check "import system1-5" '"${CLI[@]}" import system1-5 "${T}/import/System_5.img" >/dev/null'
check "imported files landed in OS folders" \
  '[ -f "${MU_PATH}/system7/OS755Update.sit" ] && [ -f "${MU_PATH}/macos9/Mac_OS_9.2.2_Update.smi.bin" ] && [ -f "${MU_PATH}/macos-10.15/macOSUpdCombo10.15.7.dmg" ]'

check "rebuild-catalog" '"${CLI[@]}" rebuild-catalog >/dev/null'
check "list shows imported files" '"${CLI[@]}" list | grep -q "OS755Update.sit" && "${CLI[@]}" list | grep -q "MacOSXUpdCombo10.4.11PPC.dmg"'
check "status reports cached files" '"${CLI[@]}" status | grep -q "Cached files:"'
check "verify succeeds" '"${CLI[@]}" verify >/dev/null'
check "client-info prints CatalogURL" '"${CLI[@]}" client-info | grep -q "CatalogURL" && "${CLI[@]}" client-info | grep -q "swscan.apple.com"'

t_plist() {
  "${PYTHON}" - "${MU_PATH}/catalogs/index.sucatalog" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as handle:
    data = plistlib.load(handle)
assert data["CatalogVersion"] == 2
assert "Products" in data and isinstance(data["Products"], dict)
assert "IndexDate" in data and "ApplePostURL" in data
assert data["Products"], "expected at least one OS X product"
for pid, product in data["Products"].items():
    assert "Packages" in product and product["Packages"]
    pkg = product["Packages"][0]
    assert "URL" in pkg and "Size" in pkg
    assert pkg["URL"].startswith("http://")
PY
}
check "index.sucatalog is a valid Apple plist" t_plist
check "per-version sucatalogs exist" \
  '[ -f "${MU_PATH}/catalogs/10.2.sucatalog" ] && [ -f "${MU_PATH}/catalogs/10.4.sucatalog" ] && [ -f "${MU_PATH}/catalogs/10.6.sucatalog" ] && [ -f "${MU_PATH}/catalogs/10.15.sucatalog" ] && [ -f "${MU_PATH}/catalogs/others/index-leopard.merged-1.sucatalog" ] && [ -f "${MU_PATH}/catalogs/others/index-leopard-snowleopard.merged-1.sucatalog" ]'
check "10.4 sucatalog parses" '"${PYTHON}" -c "import plistlib; plistlib.load(open(\"${MU_PATH}/catalogs/10.4.sucatalog\",\"rb\"))"'

echo "== path planner"
check "path 7.5 68k stops at 8.1" \
  '"${CLI[@]}" path 7.5 --arch 68k | grep -q "7.5.3" && "${CLI[@]}" path 7.5 --arch 68k | grep -q "7.5.5" && "${CLI[@]}" path 7.5 --arch 68k | grep -q "8.1" && "${CLI[@]}" path 7.5 --arch 68k | grep -q "68k Macs max out at Mac OS 8.1" && ! "${CLI[@]}" path 7.5 --arch 68k | grep -q "9.2.2"'
check "path 7.5.3 ppc includes 7.5.5" \
  '"${CLI[@]}" path 7.5.3 --arch ppc | grep -q "7.5.5"'
check "path 8.0 includes 8.1" \
  '"${CLI[@]}" path 8.0 --arch ppc | grep -q "8.1"'
check "path 8.5 includes 8.6" \
  '"${CLI[@]}" path 8.5 --arch ppc | grep -q "8.6"'
check "path 9.0 ppc walks 9.1 9.2.1 9.2.2" \
  '"${CLI[@]}" path 9.0 --arch ppc | grep -q "9.1" && "${CLI[@]}" path 9.0 --arch ppc | grep -q "9.2.1" && "${CLI[@]}" path 9.0 --arch ppc | grep -q "9.2.2"'
check "path 9.0 marks local 9.2.2" \
  '"${CLI[@]}" path 9.0 --arch ppc | grep -q "\[LOCAL\] Mac OS 9.2.2 Update"'
check "path 10.4 lists combo and rn-mac-update note" \
  '"${CLI[@]}" path 10.4 --arch ppc | grep -q "10.4.11" && "${CLI[@]}" path 10.4 --arch ppc | grep -q "rn-mac-update.sh"'
check "path 10.15 lists Catalina combo" \
  '"${CLI[@]}" path 10.15 --arch ppc | grep -q "10.15.7"'
check "path 6.0 mentions System 6.0.8" \
  '"${CLI[@]}" path 6.0 --arch 68k | grep -q "6.0.8"'

echo "== sync"
SYNC_SRC="${T}/sync-src"
mkdir -p "${SYNC_SRC}"
printf 'local file url updater\n' > "${SYNC_SRC}/CarbonLib.smi.bin"
SHA="$("${PYTHON}" -c "import hashlib; print(hashlib.sha256(open('${SYNC_SRC}/CarbonLib.smi.bin','rb').read()).hexdigest())")"
cat > "${T}/test-sources.json" <<EOF
{
  "schema_version": 1,
  "items": [
    {
      "id": "carbonlib-test",
      "os": "macos9",
      "title": "CarbonLib",
      "filename": "CarbonLib.smi.bin",
      "urls": ["file://${SYNC_SRC}/CarbonLib.smi.bin"],
      "sha256": "${SHA}"
    },
    {
      "id": "missing-url",
      "os": "system7",
      "title": "No URL item",
      "filename": "missing.sit",
      "urls": [],
      "sha256": ""
    }
  ]
}
EOF
check "sources manifest parses" '"${PYTHON}" -c "import json; json.load(open(\"${T}/test-sources.json\"))"'
check "sync --dry-run does not write the file" \
  '"${CLI[@]}" sync --os macos9 --dry-run | grep -q "DRY-RUN" && [ ! -f "${MU_PATH}/macos9/CarbonLib.smi.bin" ]'
check "sync file:// download verifies SHA-256" \
  '"${CLI[@]}" sync --os macos9 >/dev/null && [ -f "${MU_PATH}/macos9/CarbonLib.smi.bin" ] && [ "$("${PYTHON}" -c "import hashlib; print(hashlib.sha256(open(\"${MU_PATH}/macos9/CarbonLib.smi.bin\",\"rb\").read()).hexdigest())")" = "${SHA}" ]'
check "sync rebuilds catalog after download" \
  'grep -q "CarbonLib.smi.bin" "${MU_PATH}/catalogs/index.json"'
check "sync --os all --dry-run parses every era" \
  '"${CLI[@]}" sync --os all --dry-run | grep -q "DRY-RUN"'

echo "== HTTP/1.0 server"
"${CLI[@]}" serve >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:18116/" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done

HTTP_VER="$(curl -sS -D - -o /dev/null "http://127.0.0.1:18116/" | tr -d '\r' | awk 'NR==1{print $1}')"
check "portal speaks HTTP/1.0" '[ "${HTTP_VER}" = "HTTP/1.0" ]'
PORTAL="$(curl -fsS "http://127.0.0.1:18116/")"
check "portal is HTML 3.2 with no JavaScript" \
  'echo "${PORTAL}" | grep -q "HTML 3.2" && echo "${PORTAL}" | grep -q "Mac OS 9" && echo "${PORTAL}" | grep -q "System 6" && echo "${PORTAL}" | grep -q "10.15" && ! echo "${PORTAL}" | grep -qi "<script"'
check "portal links the path planner" 'echo "${PORTAL}" | grep -q "/paths"'
check "portal links the apps catalog" 'echo "${PORTAL}" | grep -q "/apps"'
check "portal lists imported 7.5.5 and 9.2.2 files" \
  'echo "${PORTAL}" | grep -q "OS755Update.sit" && echo "${PORTAL}" | grep -q "Mac_OS_9.2.2_Update.smi.bin"'

PATHS="$(curl -fsS "http://127.0.0.1:18116/paths")"
check "/paths is HTML 3.2" 'echo "${PATHS}" | grep -q "HTML 3.2" && ! echo "${PATHS}" | grep -qi "<script"'
check "/paths covers 68k 7.5 and PPC 9.0 chains" \
  'echo "${PATHS}" | grep -q "Start at 7.5 (68k)" && echo "${PATHS}" | grep -q "Start at 9.0 (ppc)" && echo "${PATHS}" | grep -q "\[LOCAL\]" && echo "${PATHS}" | grep -q "Start at 10.15"'
check "portal badges local imported files" 'echo "${PORTAL}" | grep -q "\[LOCAL\]"'

CATALOG_BODY="${T}/index.sucatalog"
curl -fsS "http://127.0.0.1:18116/content/catalogs/index.sucatalog" -o "${CATALOG_BODY}"
check "HTTP catalog is a valid plist" '"${PYTHON}" -c "import plistlib; d=plistlib.load(open(\"${CATALOG_BODY}\",\"rb\")); assert d[\"CatalogVersion\"]==2 and d[\"Products\"]"'

OS9_SCAN="$(curl -fsS "http://127.0.0.1:18116/scanningpoints/scanningpoint.xml")"
check "OS 9 scan endpoint lists cached 9.2.2" 'echo "${OS9_SCAN}" | grep -q "Mac_OS_9.2.2_Update.smi.bin"'
OS9_QUERY="$(curl -fsS -X POST --data "installed=1" "http://127.0.0.1:18116/WebObjects/SoftwareUpdatesServer")"
check "OS 9 query endpoint answers POST" 'echo "${OS9_QUERY}" | grep -q "Mac OS 9 Software Update" && echo "${OS9_QUERY}" | grep -q "Mac_OS_9.2.2_Update.smi.bin"'
HOST_SCAN="$(curl -fsS -H "Host: swscan.apple.com" "http://127.0.0.1:18116/")"
check "swscan.apple.com Host header returns the OS 9 scan catalog" 'echo "${HOST_SCAN}" | grep -q "Mac_OS_9.2.2_Update.smi.bin"'

SETCMD="$(curl -fsS "http://127.0.0.1:18116/clients/set-catalog.command")"
RESETCMD="$(curl -fsS "http://127.0.0.1:18116/clients/reset-catalog.command")"
check "set-catalog.command writes CatalogURL" \
  'echo "${SETCMD}" | grep -q "defaults write /Library/Preferences/com.apple.SoftwareUpdate CatalogURL" && echo "${SETCMD}" | grep -q "index.sucatalog"'
check "reset-catalog.command clears CatalogURL" \
  'echo "${RESETCMD}" | grep -q "defaults delete /Library/Preferences/com.apple.SoftwareUpdate CatalogURL"'
RNSH="$(curl -fsS "http://127.0.0.1:18116/clients/rn-mac-update.sh")"
check "rn-mac-update.sh installs local pkg/dmg files" \
  'echo "${RNSH}" | grep -q "installer -pkg" && echo "${RNSH}" | grep -q "hdiutil attach"'

MAN7="$(curl -fsS "http://127.0.0.1:18116/api/manifest/system7.txt")"
MAN8="$(curl -fsS "http://127.0.0.1:18116/api/manifest/macos8.txt")"
MAN9="$(curl -fsS "http://127.0.0.1:18116/api/manifest/macos9.txt")"
MAN6="$(curl -fsS "http://127.0.0.1:18116/api/manifest/system6.txt")"
MAN15="$(curl -fsS "http://127.0.0.1:18116/api/manifest/10.15.txt")"
check "system7 manifest uses STEP|ID|FILENAME|BYTES|SHA256|TITLE" \
  'echo "${MAN7}" | grep -q "STEP|ID|FILENAME|BYTES|SHA256|TITLE" && echo "${MAN7}" | grep -q "OS755Update.sit"'
check "system7 manifest tags required utilities" \
  'echo "${MAN7}" | grep -q "TIER|CATEGORY" && echo "${MAN7}" | grep -q "required|utility" && echo "${MAN7}" | grep -q "StuffIt Expander"'
check "macos8 and macos9 manifests list cached updaters" \
  'echo "${MAN8}" | grep -q "Mac_OS_8.6_Update.smi.bin" && echo "${MAN9}" | grep -q "Mac_OS_9.2.2_Update.smi.bin"'
check "system6 and 10.15 manifests are served" \
  'echo "${MAN6}" | grep -q "System_6.0.8.img" && echo "${MAN15}" | grep -q "macOSUpdCombo10.15.7.dmg"'

APPLE="$(curl -fsS "http://127.0.0.1:18116/clients/RetroNAS-Auto-Updater.applescript")"
SYS6="$(curl -fsS "http://127.0.0.1:18116/READ_ME_SYSTEM6.txt")"
check "AppleScript client detects sysv and reads the AFP manifest" \
  'echo "${APPLE}" | grep -q "system attribute \"sysv\"" && echo "${APPLE}" | grep -q "RetroNAS Installed Updates" && echo "${APPLE}" | grep -q "Mac Updates"'
check "System 6 helper documents numbered AFP folders" \
  'echo "${SYS6}" | grep -q "numbered" && echo "${SYS6}" | grep -q "01_"'
check "numbered System 6 folder was generated" \
  'ls "${MU_PATH}/system6/numbered" | grep -q "^01_"'
check "AppleScript is also at the AFP volume root" \
  '[ -f "${MU_PATH}/RetroNAS-Auto-Updater.applescript" ]'

echo "== apps catalog"
APPS_HTML="$(curl -fsS "http://127.0.0.1:18116/apps")"
APPS9_HTML="$(curl -fsS "http://127.0.0.1:18116/apps/macos9")"
check "/apps is HTML 3.2 with no JavaScript" \
  'echo "${APPS_HTML}" | grep -q "HTML 3.2" && echo "${APPS_HTML}" | grep -q "Required Utilities" && echo "${APPS_HTML}" | grep -q "Recommended Everyday" && ! echo "${APPS_HTML}" | grep -qi "<script"'
check "/apps/macos9 lists required and recommended apps" \
  'echo "${APPS9_HTML}" | grep -q "StuffIt Expander 7.0.3" && echo "${APPS9_HTML}" | grep -q "Disk Copy 6.3.3" && echo "${APPS9_HTML}" | grep -q "Classilla" && echo "${APPS9_HTML}" | grep -q "GraphicConverter"'
check "apps macos9 lists required utilities and recommended apps" \
  '"${CLI[@]}" apps macos9 | grep -q "Required Utilities" && "${CLI[@]}" apps macos9 | grep -q "StuffIt Expander 7.0.3" && "${CLI[@]}" apps macos9 | grep -q "Classilla" && "${CLI[@]}" apps macos9 | grep -q "ONLINE LINK"'
check "apps system6 lists Disk Copy and ResEdit" \
  '"${CLI[@]}" apps system6 | grep -q "Disk Copy 4.2" && "${CLI[@]}" apps system6 | grep -q "ResEdit" && "${CLI[@]}" apps system6 | grep -q "SCSIProbe"'
check "apps 10.4 lists Unarchiver, OnyX, and TenFourFox" \
  '"${CLI[@]}" apps 10.4 | grep -q "The Unarchiver" && "${CLI[@]}" apps 10.4 | grep -q "OnyX 10.4" && "${CLI[@]}" apps 10.4 | grep -q "TenFourFox" && "${CLI[@]}" apps 10.4 | grep -q "Tigerbrew"'
check "apps 10.15 lists Catalina maintenance tools" \
  '"${CLI[@]}" apps 10.15 | grep -q "OnyX 10.15" && "${CLI[@]}" apps 10.15 | grep -q "AquaFox" && "${CLI[@]}" apps 10.15 | grep -q "MacPorts"'
printf 'stand-in stuffit expander\n' > "${T}/import/StuffIt_Expander_7.0.3.sit"
check "imported required utility is badged LOCAL" \
  '"${CLI[@]}" import macos9 "${T}/import/StuffIt_Expander_7.0.3.sit" >/dev/null && "${CLI[@]}" apps macos9 | grep -q "\[LOCAL\] StuffIt Expander 7.0.3"'

echo "== modern hardware and ai-discover"
check "/apps/macos9 lists modern hardware compatibility" \
  'echo "${APPS9_HTML}" | grep -q "Modern Hardware Compatibility" && echo "${APPS9_HTML}" | grep -q "MacOS9-USB2-EHCI" && echo "${APPS9_HTML}" | grep -q "MacOS9-Airport-Extreme" && echo "${APPS9_HTML}" | grep -q "MacOS9-Bluetooth" && echo "${APPS9_HTML}" | grep -q "ai-discover"'
check "/apps/macos9 lists G4 MDD FW800 and unsupported-G4 extras" \
  'echo "${APPS9_HTML}" | grep -q "USB2_MDD_G4_FW800_ROM.hqx" && echo "${APPS9_HTML}" | grep -q "MDD_G4_EHCI_Ext.bin" && echo "${APPS9_HTML}" | grep -q "Mac_OS_9.2.2_Unsupported_G4s.iso" && echo "${APPS9_HTML}" | grep -q "PowerMac3,6" && echo "${APPS9_HTML}" | grep -q "PowerMac10,1" && echo "${APPS9_HTML}" | grep -q "PowerMac6,4" && echo "${APPS9_HTML}" | grep -q "PowerMac6,1" && echo "${APPS9_HTML}" | grep -q "PowerBook6,3" && echo "${APPS9_HTML}" | grep -q "PowerBook5,1" && echo "${APPS9_HTML}" | grep -q "OS9Forever" && echo "${APPS9_HTML}" | grep -q "OS9 Helper" && echo "${APPS9_HTML}" | grep -q "PowerBook Wallstreet" && echo "${APPS9_HTML}" | grep -q "Mac mini G4" && echo "${APPS9_HTML}" | grep -q "iBook G4" && echo "${APPS9_HTML}" | grep -q "MacOS9-FW800-FireWire" && echo "${APPS9_HTML}" | grep -q "MacOS9-Sleep-Assistant" && echo "${APPS9_HTML}" | grep -q "MacOS9-G4-CPU-Temp" && echo "${APPS9_HTML}" | grep -q "MacOS9-SiI3512-eSATA" && echo "${APPS9_HTML}" | grep -q "G4-Mac-Mini-Audio" && echo "${APPS9_HTML}" | grep -q "G4-Mac-Mini-VBL-Fix" && echo "${APPS9_HTML}" | grep -q "Drive Setup 1.9.2" && echo "${APPS9_HTML}" | grep -q "Disk Copy 6.5b13" && echo "${APPS9_HTML}" | grep -q "Virtual CD/DVD-ROM Utility" && echo "${APPS9_HTML}" | grep -q "Thursby DAVE" && echo "${APPS9_HTML}" | grep -q "QuickTime 6.0.3" && echo "${APPS9_HTML}" | grep -q "FW400 BootROM"'
check "/apps/macos9 lists ResFork OS 9 essentials" \
  'echo "${APPS9_HTML}" | grep -q "OpenGL 1.2.4" && echo "${APPS9_HTML}" | grep -q "AppleShare Client 3.9.2" && echo "${APPS9_HTML}" | grep -q "Sonnet Tempo SATA" && echo "${APPS9_HTML}" | grep -q "FirmTek SeriTek/1S2" && echo "${APPS9_HTML}" | grep -q "USB Adapter Card Support 1.4.1" && echo "${APPS9_HTML}" | grep -q "Radeon 9000/9200" && echo "${APPS9_HTML}" | grep -q "GeForce4 MX/Ti" && echo "${APPS9_HTML}" | grep -q "Drive Setup 2.0.7" && echo "${APPS9_HTML}" | grep -q "Lido 7.56" && echo "${APPS9_HTML}" | grep -q "Toast Titanium 5.2.1" && echo "${APPS9_HTML}" | grep -q "FileTyper" && echo "${APPS9_HTML}" | grep -q "Snitch" && echo "${APPS9_HTML}" | grep -q "DiskWarrior 2.1.1" && echo "${APPS9_HTML}" | grep -q "TomeViewer" && echo "${APPS9_HTML}" | grep -q "SoundApp 2.7.3" && echo "${APPS9_HTML}" | grep -q "resource forks"'
check "apps macos9 lists modern-hardware badges" \
  '"${CLI[@]}" apps macos9 | grep -q "Modern Hardware Compatibility" && "${CLI[@]}" apps macos9 | grep -q "MacOS9-USB2-EHCI" && "${CLI[@]}" apps macos9 | grep -q "modern-hardware" && "${CLI[@]}" apps macos9 | grep -q "ONLINE LINK"'
check "apps system6 lists Clarice and BlueSCSI" \
  '"${CLI[@]}" apps system6 | grep -q "Clarice" && "${CLI[@]}" apps system6 | grep -q "BlueSCSI"'
check "/paths lists modern hardware for 9.2.1 and 6.0" \
  'echo "${PATHS}" | grep -q "Modern Hardware Compatibility" && echo "${PATHS}" | grep -q "MacOS9-USB2-EHCI" && echo "${PATHS}" | grep -q "Clarice"'
BEFORE_DISCOVER="$(find "${MU_PATH}" -type f | wc -l)"
check "ai-discover without lookup prints curated JSON and downloads nothing" \
  'MAC_UPDATES_AI_BIN="${T}/missing-ai-lookup" "${CLI[@]}" ai-discover --os macos9 >"${T}/discover-offline.json" && "${PYTHON}" -c "import json; d=json.load(open(\"${T}/discover-offline.json\")); assert d[\"downloaded\"] is False; ids=[i[\"id\"] for i in d[\"items\"]]; assert \"macos9-usb2-ehci\" in ids; assert \"opengl-124-9\" in ids; assert \"macos9-fw800-firewire\" in ids; assert \"os9forever-9\" in ids" && [ "$(find "${MU_PATH}" -type f | wc -l)" = "${BEFORE_DISCOVER}" ]'
cat > "${T}/retronas-ai-lookup" <<'EOF'
#!/bin/sh
# Offline mock of retronas-ai-lookup for ai-discover tests.
printf '%s\n' '{"ok": true, "answer": "New OS 9 USB driver https://macos9lives.com/discover-usb2.sit", "search": [{"title": "MacOS9 USB2 rediscovery", "url": "https://macos9lives.com/discover-usb2.sit"}]}'
EOF
chmod 0755 "${T}/retronas-ai-lookup"
check "ai-discover mocked lookup adds forum suggestions without downloading" \
  'MAC_UPDATES_AI_BIN="${T}/retronas-ai-lookup" "${CLI[@]}" ai-discover --os macos9 >"${T}/discover-mock.json" && "${PYTHON}" -c "import json; d=json.load(open(\"${T}/discover-mock.json\")); assert d[\"downloaded\"] is False; assert d[\"lookup_used\"] is True; urls=[u for i in d[\"items\"] for u in i.get(\"urls\") or []]; assert \"https://macos9lives.com/discover-usb2.sit\" in urls; assert \"68kMLA\" in d[\"forums\"] and \"MacOS9Lives\" in d[\"forums\"]" && [ ! -f "${MU_PATH}/macos9/discover-usb2.sit" ] && [ "$(find "${MU_PATH}" -type f | wc -l)" = "${BEFORE_DISCOVER}" ]'

echo "== lean storage"
LINK_ROOT="${T}/link-root"
mkdir -p "${LINK_ROOT}"
LINK_SRC="${T}/link-src"
mkdir -p "${LINK_SRC}"
printf 'online-only updater payload\n' > "${LINK_SRC}/Mac_OS_9.1_Update.smi.sit"
LINK_SHA="$("${PYTHON}" -c "import hashlib; print(hashlib.sha256(open('${LINK_SRC}/Mac_OS_9.1_Update.smi.sit','rb').read()).hexdigest())")"
cat > "${T}/link-sources.json" <<EOF
{
  "schema_version": 1,
  "items": [
    {
      "id": "macos91-online",
      "os": "macos9",
      "title": "Mac OS 9.1 Update",
      "filename": "Mac_OS_9.1_Update.smi.sit",
      "urls": ["file://${LINK_SRC}/Mac_OS_9.1_Update.smi.sit"],
      "sha256": "${LINK_SHA}"
    }
  ]
}
EOF
LINK_CLI=("${PYTHON}" "${T}/mac-updates.py" --root "${LINK_ROOT}" --host 127.0.0.1 --port 18117 --advertise 127.0.0.1 --storage-mode link)
export MAC_UPDATES_SOURCES="${T}/link-sources.json"
export MAC_UPDATES_STORAGE_MODE="link"
check "link mode storage reports ONLINE LINK" \
  '"${LINK_CLI[@]}" storage | grep -q "ONLINE LINK" && "${LINK_CLI[@]}" storage | grep -q "macos91-online"'
check "link mode does not store the online file" \
  '[ ! -f "${LINK_ROOT}/macos9/Mac_OS_9.1_Update.smi.sit" ]'
"${LINK_CLI[@]}" serve >"${T}/link-server.log" 2>&1 &
LINK_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:18117/" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done
LINK_PORTAL="$(curl -fsS "http://127.0.0.1:18117/")"
LINK_PATHS="$(curl -fsS "http://127.0.0.1:18117/paths")"
check "link portal badges ONLINE LINK" 'echo "${LINK_PORTAL}" | grep -q "\[ONLINE LINK\]" && echo "${LINK_PORTAL}" | grep -q "/proxy/macos91-online"'
check "link /paths badges ONLINE LINK" 'echo "${LINK_PATHS}" | grep -q "\[ONLINE LINK\]"'
PROXY_BODY="$(curl -fsS "http://127.0.0.1:18117/proxy/macos91-online")"
check "link proxy returns the online payload" 'echo "${PROXY_BODY}" | grep -q "online-only updater payload"'
check "link proxy still does not store the file" '[ ! -f "${LINK_ROOT}/macos9/Mac_OS_9.1_Update.smi.sit" ]'
kill "${LINK_PID}" 2>/dev/null || true
wait "${LINK_PID}" 2>/dev/null || true

CACHE_ROOT="${T}/cache-root"
mkdir -p "${CACHE_ROOT}"
CACHE_A="${T}/cache-a.bin"
CACHE_B="${T}/cache-b.bin"
# Two payloads larger than a tiny cache cap so LRU eviction must run.
"${PYTHON}" -c "open('${CACHE_A}','wb').write(b'A'*800); open('${CACHE_B}','wb').write(b'B'*800)"
cat > "${T}/cache-sources.json" <<EOF
{
  "schema_version": 1,
  "items": [
    {
      "id": "cache-a",
      "os": "macos9",
      "title": "Cache A",
      "filename": "cache-a.bin",
      "urls": ["file://${CACHE_A}"],
      "sha256": "",
      "size": 800
    },
    {
      "id": "cache-b",
      "os": "macos9",
      "title": "Cache B",
      "filename": "cache-b.bin",
      "urls": ["file://${CACHE_B}"],
      "sha256": "",
      "size": 800
    }
  ]
}
EOF
export MAC_UPDATES_SOURCES="${T}/cache-sources.json"
export MAC_UPDATES_STORAGE_MODE="cache"
export MAC_UPDATES_MAX_CACHE_MB="0.001"
CACHE_CLI=("${PYTHON}" "${T}/mac-updates.py" --root "${CACHE_ROOT}" --host 127.0.0.1 --port 18118 --advertise 127.0.0.1 --storage-mode cache --max-cache-mb 0.001)
"${CACHE_CLI[@]}" serve >"${T}/cache-server.log" 2>&1 &
CACHE_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:18118/" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done
curl -fsS "http://127.0.0.1:18118/proxy/cache-a" >/dev/null
check "cache mode stores the first requested file" '[ -f "${CACHE_ROOT}/macos9/cache-a.bin" ]'
check "cache mode badges CACHED after fetch" '"${CACHE_CLI[@]}" storage | grep -q "CACHED"'
sleep 0.2
curl -fsS "http://127.0.0.1:18118/proxy/cache-b" >/dev/null
check "quota enforcement evicts the oldest unpinned cache file" \
  '[ -f "${CACHE_ROOT}/macos9/cache-b.bin" ] && [ ! -f "${CACHE_ROOT}/macos9/cache-a.bin" ]'
check "prune keeps cache under the cap" \
  '"${CACHE_CLI[@]}" prune >/dev/null && "${PYTHON}" -c "import os; root=\"${CACHE_ROOT}/macos9\"; total=sum(os.path.getsize(os.path.join(root,n)) for n in os.listdir(root) if os.path.isfile(os.path.join(root,n))); assert total <= 1200, total"'
check "pin keeps a file across eviction" \
  '"${CACHE_CLI[@]}" pin cache-b >/dev/null && "${CACHE_CLI[@]}" storage | grep -q "LOCAL" && [ -f "${CACHE_ROOT}/macos9/cache-b.bin" ]'
check "evict removes a hosted file" \
  '"${CACHE_CLI[@]}" evict cache-b >/dev/null && [ ! -f "${CACHE_ROOT}/macos9/cache-b.bin" ]'
kill "${CACHE_PID}" 2>/dev/null || true
wait "${CACHE_PID}" 2>/dev/null || true

echo
echo "MAC UPDATES TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
