#!/bin/bash
#
# Offline tests for the RetroNAS Legacy Windows Update Mirror.
# Renders templates, checks HTTP/1.0 endpoints, .reg / hosts / PAC, manifests,
# auto-updater scripts, path planner, sync --dry-run, file:// SHA-256, and menu JSON.
# No live internet, Samba daemon, or Microsoft binaries are required.
#
#   PYTHON=python3 ANSIBLE_PLAYBOOK=ansible-playbook tests/test-win-updates.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../ansible/install_legacy_winupdate.yml" ]; then
  REPO="$(cd "${HERE}/.." && pwd)"
else
  REPO="$(cd "${HERE}/../../.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_legacy_winupdate"
PLAY="${REPO}/ansible/install_legacy_winupdate.yml"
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
    win_updates_host="0.0.0.0",
    win_updates_port=8115,
    win_updates_path="/data/retronas/windows/updates",
    win_updates_advertise="",
    win_updates_guest=True,
    win_updates_sources="/etc/retronas/win-updates-sources.json",
    win_updates_conf="/etc/retronas/win-updates.conf",
    win_updates_storage="link",
    win_updates_max_cache_mb=2048,
    retronas_win_updates_port=8115,
)
ctx.update(json.loads(extra))
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render / syntax"
check "winupdate.py renders" 'render "${TPL}/winupdate.py.j2" "${T}/winupdate.py"'
check "winupdate_server.py renders" 'render "${TPL}/winupdate_server.py.j2" "${T}/winupdate_server.py"'
check "CLI wrapper renders" 'render "${TPL}/retronas-win-updates.j2" "${T}/retronas-win-updates"'
check "slipstream CLI wrapper renders" 'render "${TPL}/retronas-win-slipstream.j2" "${T}/retronas-win-slipstream"'
check "slipstream.py renders" 'render "${TPL}/slipstream.py.j2" "${T}/slipstream.py"'
check "drivershare.py renders" 'render "${TPL}/drivershare.py.j2" "${T}/drivershare.py"'
check "menu helper renders" 'render "${TPL}/legacy-winupdate.sh.j2" "${T}/legacy-winupdate.sh"'
check "service unit renders" 'render "${TPL}/retronas-winupdate.service.j2" "${T}/retronas-winupdate.service"'
check "firewalld xml renders" 'render "${TPL}/retronas-winupdate.xml.j2" "${T}/retronas-winupdate.xml"'
check "zones firewalld xml renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-winupdate.xml.j2" "${T}/zones-winupdate.xml"'
check "samba share renders" 'render "${TPL}/retronas_win_updates.conf.j2" "${T}/share.conf"'
check "sources json renders" 'render "${TPL}/win-updates-sources.json.j2" "${T}/sources.json"'
check "helper conf renders" 'render "${TPL}/win-updates.conf.j2" "${T}/win-updates.conf"'
check "README.txt renders" 'render "${TPL}/README.txt.j2" "${T}/README.txt"'
check "python modules compile" '"${PYTHON}" -m py_compile "${T}/winupdate.py" "${T}/winupdate_server.py" "${T}/slipstream.py" "${T}/drivershare.py"'
check "CLI and helper bash -n" 'bash -n "${T}/retronas-win-updates" && bash -n "${T}/retronas-win-slipstream" && bash -n "${T}/legacy-winupdate.sh"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "default vars mention port 8115" 'grep -q "retronas_win_updates_port: 8115" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook default port is 8115" 'grep -q "retronas_win_updates_port | default(8115)" "${PLAY}"'
check "firewall xml opens 8115/tcp" 'grep -q "port=\"8115\"" "${T}/retronas-winupdate.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-winupdate.xml"'
check "service unit name is retronas-winupdate" 'grep -q "retronas-winupdate.service" "${PLAY}" && grep -q "winupdate_server.py" "${T}/retronas-winupdate.service"'
check "samba share is win-updates path" 'grep -q "path = /data/retronas/windows/updates" "${T}/share.conf" && grep -q "mangled names = yes" "${T}/share.conf"'
check "sources manifest is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${T}/sources.json"'
check "sources include dos and win3x packs" 'grep -q "\"os\": \"dos\"" "${T}/sources.json" && grep -q "MTCP.ZIP" "${T}/sources.json" && grep -q "WIN32S.EXE" "${T}/sources.json" && grep -q "TCP32B.EXE" "${T}/sources.json"'
check "sources fill verified URLs and mark the rest supply your own file" \
  'grep -q "HimemX/releases/download/v3.40/HimemX340.zip" "${T}/sources.json" && grep -q "LegacyUpdate-1.14.1.exe" "${T}/sources.json" && grep -q "supply your own file" "${T}/sources.json" && ! grep -q "\"os\": \"vista\"" "${T}/sources.json" && grep -q "DX80A" "${T}/sources.json" && ! grep -q "\"os\": \"win95\".*KERNELX" "${T}/sources.json" && ! grep -q "\"os\": \"win3x\".*SOFTGPU" "${T}/sources.json"'
check "sources tag required and recommended apps" \
  'grep -q "\"tier\": \"required\"" "${T}/sources.json" && grep -q "\"tier\": \"recommended\"" "${T}/sources.json" && grep -q "SHSUCDX" "${T}/sources.json" && grep -q "NUSB36" "${T}/sources.json" && grep -q "NOTEPAD" "${T}/sources.json"'
check "playbook creates dos win3x and 9x folders" \
  'grep -q "dos" "${PLAY}" && grep -q "win3x" "${PLAY}" && grep -q "win95" "${PLAY}" && grep -q "win98" "${PLAY}" && grep -q "winme" "${PLAY}" && grep -q "winnt4" "${PLAY}" && grep -q "win2000" "${PLAY}" && grep -q "win81" "${PLAY}" && grep -q "win2003" "${PLAY}" && grep -q "win8" "${PLAY}" && grep -q "win10" "${PLAY}" && grep -q "drivers" "${PLAY}"'
check "no Microsoft binaries committed in module files" \
  '! find "${TPL}" "${PLAY}" -iname "*.exe" -o -iname "*.msu" -o -iname "*.cab" | grep -q .'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_legacy_winupdate.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_legacy_winupdate.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== cache, CLI, path planner"
ROOT="${T}/cache"
mkdir -p "${ROOT}"
for d in dos win3x win95 win98 winme winnt4 win2000 winxp win2003 winvista win7 win8 win81 win10 wsusoffline legacyupdate wur certs clients drivers; do
  mkdir -p "${ROOT}/${d}"
done
mkdir -p "${ROOT}/vista"
printf 'MZ-vista-user' > "${ROOT}/vista/USERKEEP.EXE"
printf 'vista-conflict-copy' > "${ROOT}/vista/CONFLICT.EXE"
printf 'winvista-conflict-copy' > "${ROOT}/winvista/CONFLICT.EXE"
printf 'MZ-dos-stepup' > "${ROOT}/dos/DOS622SU.EXE"
printf 'MZ-mtcp' > "${ROOT}/dos/MTCP.ZIP"
printf 'MZ-win32s' > "${ROOT}/win3x/WIN32S.EXE"
printf 'MZ-root' > "${ROOT}/certs/ROOTSUPD.EXE"
printf 'MZ-legacy' > "${ROOT}/legacyupdate/LEGACYUPD.EXE"
printf 'MZ-xpsp3' > "${ROOT}/winxp/XPSP3.EXE"
CLI() {
  WIN_UPDATES_ADVERTISE=192.0.2.10 "${PYTHON}" "${T}/winupdate.py" --root "${ROOT}" --port 18115 --sources "${T}/sources.json" "$@"
}
check "rebuild-index writes landing page and manifests" 'CLI rebuild-index >"${T}/rebuild.out" && [ -f "${ROOT}/index.html" ] && [ -f "${ROOT}/api/manifest/dos.txt" ] && [ -f "${ROOT}/clients/RNUPDATE.BAT" ]'
check "vista folder migrates into winvista without losing the user file" \
  '[ -f "${ROOT}/winvista/USERKEEP.EXE" ] && grep -q "MZ-vista-user" "${ROOT}/winvista/USERKEEP.EXE"'
check "vista migration keeps both files and reports a name conflict" \
  'grep -q "winvista-conflict-copy" "${ROOT}/winvista/CONFLICT.EXE" && grep -q "vista-conflict-copy" "${ROOT}/winvista/CONFLICT.EXE.from-vista" && grep -q "Vista migration conflict" "${T}/rebuild.out"'
check "driver share folders and readmes exist" \
  '[ -d "${ROOT}/drivers/WINXP/Graphics" ] && [ -d "${ROOT}/drivers/DOS/GRAPHICS" ] && [ -f "${ROOT}/drivers/WINXP/README.txt" ] && [ -f "${ROOT}/drivers/DOS/README.TXT" ] && grep -q "PATCHMEM" "${ROOT}/drivers/WIN9X/Chipset/"*.txt && grep -qi "link only" "${ROOT}/drivers/WIN9X/Chipset/"*PATCHMEM*'
check "status lists dos and win3x" 'CLI status | grep -q "dos" && CLI status | grep -q "win3x"'
check "list shows cached DOS step-up" 'CLI list | grep -q "dos/DOS622SU.EXE"'
check "path winxp shows LOCAL XPSP3 and MISSING IE8" \
  'CLI path winxp | grep -q "\[LOCAL\].*XPSP3" && CLI path winxp | grep -q "\[MISSING\].*IE8XP"'
check "path dos shows LOCAL DOS622SU and MTCP" \
  'CLI path dos | grep -q "\[LOCAL\].*DOS622SU" && CLI path dos | grep -q "\[LOCAL\].*MTCP"'
check "path win3x shows LOCAL WIN32S and MISSING TCP32B" \
  'CLI path win3x | grep -q "\[LOCAL\].*WIN32S" && CLI path win3x | grep -q "\[MISSING\].*TCP32B"'
check "path vista alias works" 'CLI path vista | grep -q "Upgrade path for winvista"'
check "client-info prints reg and hosts URLs" \
  'CLI client-info | grep -q "retronas-wu.reg" && CLI client-info | grep -q "clients/hosts"'
IMPORT_SRC="${T}/import-src"
mkdir -p "${IMPORT_SRC}"
printf 'MZ-ctmouse' > "${IMPORT_SRC}/CTMOUSE.EXE"
check "import dos copies files" 'CLI import dos "${IMPORT_SRC}" && [ -f "${ROOT}/dos/CTMOUSE.EXE" ]'
check "verify-checksums passes after rebuild" 'CLI rebuild-index && CLI verify-checksums | grep -q "checked"'

echo "== manifests"
check "dos manifest uses pipe format and 8.3 names" \
  'grep -q "STEP|ID|FILENAME|BYTES|SHA256|TITLE|TIER|CATEGORY" "${ROOT}/api/manifest/dos.txt" && grep -q "|DOS622SU|DOS622SU.EXE|" "${ROOT}/api/manifest/dos.txt" && grep -q "|MTCP|MTCP.ZIP|" "${ROOT}/api/manifest/dos.txt" && grep -q "|required|" "${ROOT}/api/manifest/dos.txt"'
check "recommended DOS apps stay out of the auto-updater until cached" \
  '! grep -q "|VOLKOV|" "${ROOT}/api/manifest/dos.txt"'
check "win3x manifest lists WIN32S" 'grep -q "|WIN32S|WIN32S.EXE|" "${ROOT}/api/manifest/win3x.txt"'
check "winxp manifest lists XPSP3" 'grep -q "|XPSP3|XPSP3.EXE|" "${ROOT}/api/manifest/winxp.txt"'
check "manifest sha256 is 64 hex chars" \
  '"${PYTHON}" -c "
import re
for line in open(\"${ROOT}/api/manifest/dos.txt\"):
    if line.startswith(\"#\") or not line.strip():
        continue
    parts=line.strip().split(\"|\")
    assert len(parts)==8, parts
    assert parts[6] in (\"required\", \"recommended\"), parts
    assert parts[7] in (\"system-update\", \"runtime\", \"utility\", \"everyday\", \"maintenance\", \"modern-hardware\"), parts
    assert re.fullmatch(r\"[0-9a-f]{64}\", parts[4]), parts
"'

echo "== client scripts"
check "RNUPDATE.BAT uses HTGET and receipt log" \
  'grep -q "HTGET" "${ROOT}/clients/RNUPDATE.BAT" && grep -q "RNUPDATE.LOG" "${ROOT}/clients/RNUPDATE.BAT" && grep -q "/api/manifest/" "${ROOT}/clients/RNUPDATE.BAT"'
check "rnupdate.bat supports /AUTO and calls vbs" \
  'grep -q "/AUTO" "${ROOT}/clients/rnupdate.bat" && grep -q "rnupdate.vbs" "${ROOT}/clients/rnupdate.bat"'
check "rnupdate.vbs detects OS and reads manifests" \
  'grep -q "DetectOS" "${ROOT}/clients/rnupdate.vbs" && grep -q "/api/manifest/" "${ROOT}/clients/rnupdate.vbs" && grep -q "rnupdate.log" "${ROOT}/clients/rnupdate.vbs"'
check "DOS steps bat is 8.3 friendly" 'grep -q "HTGET" "${ROOT}/clients/dos-steps.bat" && grep -q "DOS622SU.EXE" "${ROOT}/clients/dos-steps.bat"'

echo "== .reg / hosts / PAC"
check "generated .reg sets WUServer WUStatusServer UseWUServer" \
  'grep -q "WUServer" "${ROOT}/clients/retronas-wu.reg" && grep -q "WUStatusServer" "${ROOT}/clients/retronas-wu.reg" && grep -q "UseWUServer" "${ROOT}/clients/retronas-wu.reg" && grep -q "WindowsUpdate" "${ROOT}/clients/retronas-wu.reg"'
check "hosts snippet maps Microsoft Update names" \
  'grep -q "windowsupdate.microsoft.com" "${ROOT}/clients/hosts" && grep -q "v4.windowsupdate.microsoft.com" "${ROOT}/clients/hosts" && grep -q "download.windowsupdate.com" "${ROOT}/clients/hosts"'
check "PAC mentions windowsupdate and WebOne 8080" \
  'grep -q "windowsupdate.microsoft.com" "${ROOT}/clients/retronas-wu.pac" && grep -q "8080" "${ROOT}/clients/retronas-wu.pac"'

echo "== sync dry-run and file:// download"
PAYLOAD="${T}/payload-ie8.bin"
printf 'synthetic-ie8-payload' > "${PAYLOAD}"
SHA="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${PAYLOAD}")"
cat > "${T}/sync-sources.json" <<EOF
{
  "schema_version": 1,
  "items": [
    {"os": "winxp", "id": "IE8XP", "filename": "IE8XP.EXE", "title": "IE8", "url": "file://${PAYLOAD}", "sha256": "${SHA}", "dest": "winxp/IE8XP.EXE"},
    {"os": "dos", "id": "HIMEMX", "filename": "HIMEMX.EXE", "title": "HIMEMX", "url": "", "sha256": "", "dest": "dos/HIMEMX.EXE"}
  ]
}
EOF
check "sync --dry-run does not write the payload" \
  'CLI --sources "${T}/sync-sources.json" sync --os winxp --dry-run | grep -q "DRY-RUN" && [ ! -f "${ROOT}/winxp/IE8XP.EXE" ]'
check "sync file:// downloads and verifies sha256" \
  'CLI --sources "${T}/sync-sources.json" sync --os winxp && [ -f "${ROOT}/winxp/IE8XP.EXE" ] && cmp -s "${PAYLOAD}" "${ROOT}/winxp/IE8XP.EXE"'
check "sync refreshes the sharing index" 'grep -q "IE8XP.EXE" "${ROOT}/index.html" && grep -q "|IE8XP|IE8XP.EXE|" "${ROOT}/api/manifest/winxp.txt"'
BADSHA="0000000000000000000000000000000000000000000000000000000000000000"
cat > "${T}/bad-sources.json" <<EOF
{"items":[{"os":"winxp","id":"BAD","filename":"BAD.EXE","title":"bad","url":"file://${PAYLOAD}","sha256":"${BADSHA}","dest":"winxp/BAD.EXE"}]}
EOF
check "sync fails on sha256 mismatch" '! CLI --sources "${T}/bad-sources.json" sync --os winxp >/dev/null 2>&1'

echo "== HTTP/1.0 server"
PORT=18115
WIN_UPDATES_ADVERTISE=192.0.2.10 "${PYTHON}" "${T}/winupdate_server.py" "${ROOT}" 127.0.0.1 "${PORT}" >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if curl -s -o /dev/null "http://127.0.0.1:${PORT}/"; then
    break
  fi
  sleep 0.1
done
HTTP10() { curl -s -D - -o "${T}/body" --http1.0 "$@"; }
check "landing page is HTTP/1.0 HTML 3.2" \
  'HTTP10 "http://127.0.0.1:${PORT}/" | grep -q "HTTP/1.0 200" && grep -q "HTML 3.2" "${T}/body" && grep -q "win3x" "${T}/body" && grep -q "dos" "${T}/body"'
check "landing page has no javascript" '! grep -qi "<script" "${T}/body"'
check "/paths planner lists every OS" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/paths" > "${T}/paths.html" && grep -q "dos" "${T}/paths.html" && grep -q "win81" "${T}/paths.html"'
check "/paths/winxp shows LOCAL and MISSING badges" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/winxp" > "${T}/pathxp.html" && grep -q "\[LOCAL\]" "${T}/pathxp.html" && grep -q "\[MISSING\]" "${T}/pathxp.html"'
check "landing page shows LOCAL badges" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/" | grep -q "\[LOCAL\]"'
check "/paths/dos and /paths/win3x exist" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/dos" | grep -q "DOS622SU" && curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/win3x" | grep -q "WIN32S"'
check "GET /clients/retronas-wu.reg" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/clients/retronas-wu.reg" > "${T}/wu.reg" && grep -q "WUServer" "${T}/wu.reg" && grep -q "UseWUServer" "${T}/wu.reg" && grep -q "192.0.2.10:18115" "${T}/wu.reg"'
check "GET /clients/hosts" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/clients/hosts" > "${T}/hosts" && grep -q "windowsupdate.microsoft.com" "${T}/hosts" && grep -q "192.0.2.10" "${T}/hosts"'
check "GET /api/manifest/dos.txt" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/api/manifest/dos.txt" > "${T}/dosman.txt" && grep -q "DOS622SU" "${T}/dosman.txt"'
check "GET /api/manifest/win3x.txt" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/api/manifest/win3x.txt" | grep -q "WIN32S"'
check "GET auto-updater scripts" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/clients/RNUPDATE.BAT" | grep -q "HTGET" && curl -s --http1.0 "http://127.0.0.1:${PORT}/clients/rnupdate.vbs" | grep -q "DetectOS"'
check "GET cached file" 'curl -s --http1.0 "http://127.0.0.1:${PORT}/winxp/XPSP3.EXE" | grep -q "MZ-xpsp3"'
check "path traversal is rejected" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" --http1.0 --path-as-is "http://127.0.0.1:${PORT}/../../etc/passwd"); [ "${code}" = "403" ] || [ "${code}" = "404" ]'
check "WSUS GetConfig SOAP over HTTP" \
  'curl -s --http1.0 -X POST -H "SOAPAction: http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService/GetConfig" "http://127.0.0.1:${PORT}/ClientWebService/client.asmx" | grep -q "GetConfigResponse"'
check "Host windowsupdate.microsoft.com serves landing page" \
  'curl -s --http1.0 -H "Host: windowsupdate.microsoft.com" "http://127.0.0.1:${PORT}/" | grep -q "Legacy Windows Update Mirror"'

echo "== required utilities and recommended apps"
check "CLI apps dos lists required and recommended tools" \
  'CLI apps dos | grep -q "Required Utilities" && CLI apps dos | grep -q "HIMEMX" && CLI apps dos | grep -q "SHSUCDX" && CLI apps dos | grep -q "Recommended Everyday" && CLI apps dos | grep -q "VOLKOV" && CLI apps dos | grep -q "\[LOCAL\].*CTMOUSE"'
check "CLI apps win98 lists NUSB and KernelEx" \
  'CLI apps win98 | grep -q "NUSB36" && CLI apps win98 | grep -q "KERNELX" && CLI apps win98 | grep -q "WINAMP"'
check "CLI apps win95 lists DirectX 8.0a and not KernelEx or HDA2" \
  'CLI apps win95 | grep -q "DX80A" && CLI apps win95 | grep -q "8.0a" && ! CLI apps win95 | grep -q "KERNELX" && ! CLI apps win95 | grep -q "HDA2"'
check "CLI apps win3x keeps HDA2 and drops SoftGPU and NUSB" \
  'CLI apps win3x | grep -q "HDA2" && ! CLI apps win3x | grep -q "SOFTGPU" && ! CLI apps win3x | grep -q "NUSB36"'
check "CLI apps win10 and win2003 exist" \
  'CLI apps win10 | grep -q "LEGACYUPD" && CLI apps win2003 | grep -q "LEGACYUPD" && CLI path win8 | grep -q "Upgrade path for win8"'
check "CLI apps winxp lists 7-Zip and Notepad++" \
  'CLI apps winxp | grep -q "7ZIPXP" && CLI apps winxp | grep -q "NOTEPAD" && CLI apps winxp | grep -q "SYSINT"'
check "CLI apps --lookup still prints the catalog when AI lookup is absent" \
  'CLI apps dos --lookup | grep -q "HIMEMX"'
check "/apps index is HTML 3.2 and lists every OS" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/apps" > "${T}/apps.html" && grep -q "HTML 3.2" "${T}/apps.html" && grep -q "dos" "${T}/apps.html" && grep -q "win81" "${T}/apps.html" && ! grep -qi "<script" "${T}/apps.html"'
check "/apps/dos shows required and recommended sections with LOCAL CuteMouse" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/dos" > "${T}/appsdos.html" && grep -q "Required Utilities" "${T}/appsdos.html" && grep -q "Recommended Everyday" "${T}/appsdos.html" && grep -q "HIMEMX" "${T}/appsdos.html" && grep -q "\[LOCAL\]" "${T}/appsdos.html" && grep -q "CTMOUSE" "${T}/appsdos.html"'
check "landing page links to /apps" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/" | grep -q "/apps"'
check "CLI apps dos lists modern-hardware memory and sound tools" \
  'CLI apps dos | grep -q "Modern Hardware Compatibility" && CLI apps dos | grep -q "HIMEMX" && CLI apps dos | grep -q "XMGR" && CLI apps dos | grep -q "SBEMU" && CLI apps dos | grep -q "USBDOS"'
check "CLI apps win98 lists PATCHER9X Velocity9x SoftGPU and NUSB" \
  'CLI apps win98 | grep -q "PATCHER9X" && CLI apps win98 | grep -q "VELOCITY" && CLI apps win98 | grep -q "SOFTGPU" && CLI apps win98 | grep -q "NUSB36" && CLI apps win98 | grep -q "modern-hardware"'
check "/apps/win98 shows Modern Hardware Compatibility" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/win98" | grep -q "Modern Hardware Compatibility" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/win98" | grep -q "PATCHER9X" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps" | grep -q "ai-discover"'
check "/paths/dos and /paths/win3x list modern-hardware patches" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/dos" | grep -q "Modern Hardware Compatibility" && curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/dos" | grep -q "SBEMU" && curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/win3x" | grep -q "PATCHER9X"'
check "path win98 CLI includes modern-hardware section" \
  'CLI path win98 | grep -q "Modern Hardware Compatibility" && CLI path win98 | grep -q "PATCHER9X"'
cat > "${T}/mock-ai-lookup" <<'EOF'
#!/bin/bash
# Offline mock for retronas-ai-lookup. Never touches the network.
echo '{"answer":"PATCHER9X 0.9.91 for modern CPUs","results":[{"title":"PATCHER9X v0.9.91","url":"https://example.test/patcher9x-0.9.91.zip","snippet":"VOGONS modern hardware"}]}'
EOF
chmod +x "${T}/mock-ai-lookup"
check "ai-discover prints suggested manifest JSON without downloading" \
  'WIN_UPDATES_AI_LOOKUP="${T}/mock-ai-lookup" CLI ai-discover --os win98 > "${T}/discover.json" && grep -q "Nothing was downloaded\\|nothing was downloaded\\|No files were downloaded" "${T}/discover.json" && grep -q "PATCHER9X" "${T}/discover.json" && grep -q "https://example.test/patcher9x-0.9.91.zip" "${T}/discover.json" && grep -q "modern-hardware" "${T}/discover.json" && [ ! -f "${ROOT}/win98/PATCHER9X.EXE" ]'
check "ai-discover without lookup stays offline and downloads nothing" \
  'WIN_UPDATES_AI_LOOKUP="${T}/missing-ai-lookup" CLI ai-discover --os dos | grep -q "not installed" && [ ! -f "${ROOT}/dos/SBEMU.EXE" ]'
check "ai-discover includes GitHub X sources and experimental watchlist" \
  'WIN_UPDATES_AI_LOOKUP="${T}/mock-ai-lookup" CLI ai-discover --os win98 > "${T}/discover-hw.json" && grep -q "site:github.com" "${T}/discover-hw.json" && grep -q "site:x.com" "${T}/discover-hw.json" && grep -q "glass9x" "${T}/discover-hw.json" && grep -q "modern-hardware" "${T}/discover-hw.json"'
check "CLI watchlist lists Glass9x AuroraCsm Glass XP/7 Marcos Saraiva and ReBIOS entries" \
  'CLI watchlist | grep -q "glass9x" && CLI watchlist | grep -q "AuroraCsm" && CLI watchlist | grep -q "glassxp" && CLI watchlist | grep -q "glass7" && CLI watchlist | grep -q "msdos-aarch64" && CLI watchlist | grep -q "mindows" && CLI watchlist | grep -q "rebios" && CLI watchlist | grep -q "experimental" && CLI watchlist --os win98 | grep -q "Glass9x" && CLI watchlist --os win98 | grep -q "rebios" && CLI watchlist --os winnt4 | grep -q "rebios" && ! CLI watchlist --os win95 | grep -q "rebios" && ! CLI watchlist --os win7 | grep -q "rebios"'
check "GET /watchlist is HTML 3.2 and lists experimental projects without leaked source links" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/watchlist" > "${T}/watch.html" && grep -q "HTML 3.2" "${T}/watch.html" && grep -q "Glass9x" "${T}/watch.html" && grep -q "AuroraCsm" "${T}/watch.html" && grep -q "experimental" "${T}/watch.html" && grep -q "github.com/aurora-silicon/Glass9x" "${T}/watch.html" && grep -q "github.com/mrsaraiva" "${T}/watch.html" && grep -q "ReBIOS" "${T}/watch.html" && grep -q "github.com/ReBIOS-Project/ReBIOS" "${T}/watch.html" && grep -q "github.com/ReBIOS-Project/ReBIOS/releases" "${T}/watch.html" && ! grep -qi "archive.org/details/mindows" "${T}/watch.html" && ! grep -qi "windows 3.1 source" "${T}/watch.html" && "${PYTHON}" -c "import pathlib,sys; pathlib.Path(sys.argv[1]).read_bytes().decode(\"ascii\")" "${T}/watch.html"'
check "GET /watchlist.json and /apps/win98 include the experimental watchlist" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/watchlist.json" | grep -q "glass9x" && curl -s --http1.0 "http://127.0.0.1:${PORT}/watchlist.json" | grep -q "rebios" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/win98" | grep -q "Experimental Watchlist" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/win98" | grep -q "rebios" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps" | grep -q "/watchlist"'

echo "== lean storage: link / cache / LRU / quota"
LINK_PAYLOAD="${T}/online-ie8.bin"
printf 'online-ie8-bytes' > "${LINK_PAYLOAD}"
cat > "${T}/link-sources.json" <<EOF
{"items":[{"os":"win81","id":"WIN81U1","filename":"WIN81U1.EXE","title":"Windows 8.1 Update","url":"file://${LINK_PAYLOAD}","sha256":"","dest":"win81/WIN81U1.EXE"}]}
EOF
check "default storage mode is link" \
  'WIN_UPDATES_STORAGE=link CLI storage | grep -q "storage mode: link"'
check "sync --link-only records an online URL without writing the file" \
  'WIN_UPDATES_STORAGE=link CLI --sources "${T}/link-sources.json" sync --os win81 --link-only | grep -q "OK link" && [ ! -f "${ROOT}/win81/WIN81U1.EXE" ]'
check "rebuild-index publishes the online catalog" \
  'WIN_UPDATES_SOURCES="${T}/link-sources.json" CLI rebuild-index'
check "path win81 shows ONLINE LINK for the uncached update pack" \
  'CLI path win81 | grep -q "\[ONLINE LINK\].*WIN81U1"'
check "HTTP proxy streams the online file without storing it in link mode" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/proxy/WIN81U1" | grep -q "online-ie8-bytes" && curl -s --http1.0 "http://127.0.0.1:${PORT}/win81/WIN81U1.EXE" | grep -q "online-ie8-bytes" && [ ! -f "${ROOT}/win81/WIN81U1.EXE" ]'
check "landing page and /paths show ONLINE LINK" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/" | grep -q "\[ONLINE LINK\]" && curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/win81" | grep -q "\[ONLINE LINK\]"'
APP_PAYLOAD="${T}/online-winamp.bin"
printf 'online-winamp-bytes' > "${APP_PAYLOAD}"
cat > "${T}/apps-sources.json" <<EOF
{"items":[{"os":"win98","id":"WINAMP","filename":"WINAMP.EXE","title":"Winamp 2.95","tier":"recommended","category":"everyday","url":"file://${APP_PAYLOAD}","sha256":"","dest":"win98/WINAMP.EXE"}]}
EOF
check "link mode publishes a recommended app as ONLINE LINK without storing it" \
  'WIN_UPDATES_STORAGE=link CLI --sources "${T}/apps-sources.json" sync --os win98 --link-only | grep -q "OK link" && CLI apps win98 | grep -q "\[ONLINE LINK\].*WINAMP" && curl -s --http1.0 "http://127.0.0.1:${PORT}/apps/win98" | grep -q "\[ONLINE LINK\]" && curl -s --http1.0 "http://127.0.0.1:${PORT}/proxy/win98/WINAMP" | grep -q "online-winamp-bytes" && [ ! -f "${ROOT}/win98/WINAMP.EXE" ]'

CACHE_A="${T}/cache-a.bin"
CACHE_B="${T}/cache-b.bin"
dd if=/dev/zero of="${CACHE_A}" bs=1024 count=8 status=none
dd if=/dev/zero of="${CACHE_B}" bs=1024 count=8 status=none
printf 'A' | dd of="${CACHE_A}" conv=notrunc status=none
printf 'B' | dd of="${CACHE_B}" conv=notrunc status=none
cat > "${T}/cache-sources.json" <<EOF
{"items":[
  {"os":"win7","id":"CACHEA","filename":"CACHEA.BIN","title":"cache a","url":"file://${CACHE_A}","sha256":"","dest":"win7/CACHEA.BIN"},
  {"os":"win7","id":"CACHEB","filename":"CACHEB.BIN","title":"cache b","url":"file://${CACHE_B}","sha256":"","dest":"win7/CACHEB.BIN"}
]}
EOF
if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
  kill "${SERVER_PID}" 2>/dev/null || true
  wait "${SERVER_PID}" 2>/dev/null || true
  SERVER_PID=""
fi
WIN_UPDATES_STORAGE=cache WIN_UPDATES_MAX_CACHE_BYTES=200000 WIN_UPDATES_ADVERTISE=192.0.2.10 \
  "${PYTHON}" "${T}/winupdate_server.py" "${ROOT}" 127.0.0.1 "${PORT}" >"${T}/server-cache.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if curl -s -o /dev/null "http://127.0.0.1:${PORT}/"; then
    break
  fi
  sleep 0.1
done
check "cache mode stores a proxied file on demand" \
  'WIN_UPDATES_STORAGE=cache WIN_UPDATES_MAX_CACHE_BYTES=200000 CLI --sources "${T}/cache-sources.json" rebuild-index && curl -s --http1.0 "http://127.0.0.1:${PORT}/proxy/CACHEA" >/dev/null && [ -f "${ROOT}/win7/CACHEA.BIN" ]'
check "on-demand cache is labeled CACHED on / and /paths" \
  'curl -s --http1.0 "http://127.0.0.1:${PORT}/" | grep -q "\[CACHED\].*CACHEA.BIN" && curl -s --http1.0 "http://127.0.0.1:${PORT}/paths/win7" | grep -q "\[CACHED\]"'
check "proxy CACHEB fills the cache" \
  'WIN_UPDATES_STORAGE=cache WIN_UPDATES_MAX_CACHE_BYTES=200000 curl -s --http1.0 "http://127.0.0.1:${PORT}/proxy/CACHEB" >/dev/null && [ -f "${ROOT}/win7/CACHEB.BIN" ]'
check "LRU prune evicts the oldest unpinned cache file when over quota" \
  'WIN_UPDATES_STORAGE=cache WIN_UPDATES_MAX_CACHE_BYTES=10000 CLI prune --max-mb 0.01 && [ ! -f "${ROOT}/win7/CACHEA.BIN" ] && [ -f "${ROOT}/win7/CACHEB.BIN" ] && [ -f "${ROOT}/winxp/XPSP3.EXE" ]'
check "pin keeps a mirrored file from eviction" \
  'WIN_UPDATES_STORAGE=cache CLI --sources "${T}/cache-sources.json" pin CACHEB && WIN_UPDATES_MAX_CACHE_BYTES=1 CLI prune --max-mb 0.000001 && [ -f "${ROOT}/win7/CACHEB.BIN" ]'
check "evict removes a pinned file on request" \
  'CLI --sources "${T}/cache-sources.json" evict CACHEB && [ ! -f "${ROOT}/win7/CACHEB.BIN" ]'
check "storage reports quota and mode" \
  'CLI storage | grep -q "max_cache_mb" && CLI storage | grep -q "used_bytes"'

echo "== menu / docs"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "legacy_winupdate"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "legacy_winupdate"
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx)
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)]
sub = json.load(open(repo + "/config/menu/legacy_winupdate.json"))["menu"]
assert sub["id"] == "legacy_winupdate"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "legacy_winupdate"
assert os.path.exists(repo + "/ansible/install_legacy_winupdate.yml")
scripts = {i["args"] for i in sub["items"] if i["type"] == "script"}
assert "sync pause" in scripts
assert "path winxp pause" in scripts
assert "apps winxp pause" in scripts
assert "ai-discover --os win98 pause" in scripts
assert "watchlist pause" in scripts
assert "drivers pause" in scripts
assert "slipstream tools-status pause" in scripts
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "script":
        assert i["command"] == "legacy-winupdate"
        assert "." not in i["command"]
print("menu ok")
PY
}
check "install.json 3-digit legacy_winupdate index and submenu" t_menu
check "docs cover WUR, Legacy Update, WSUS Offline, DOS, win3x, paths" \
  'grep -q "Windows Update Restored" "${REPO}/doc/legacy_winupdate.md" && grep -q "Legacy Update" "${REPO}/doc/legacy_winupdate.md" && grep -q "WSUS Offline" "${REPO}/doc/legacy_winupdate.md" && grep -q "win3x" "${REPO}/doc/legacy_winupdate.md" && grep -q "/paths" "${REPO}/doc/legacy_winupdate.md" && grep -q "RNUPDATE.BAT" "${REPO}/doc/legacy_winupdate.md" && grep -q "/apps" "${REPO}/doc/legacy_winupdate.md" && grep -q "Required Utilities" "${REPO}/doc/legacy_winupdate.md" && grep -q "modern-hardware" "${REPO}/doc/legacy_winupdate.md" && grep -q "ai-discover" "${REPO}/doc/legacy_winupdate.md" && grep -q "watchlist" "${REPO}/doc/legacy_winupdate.md" && grep -q "Glass9x" "${REPO}/doc/legacy_winupdate.md" && grep -q "ReBIOS" "${REPO}/doc/legacy_winupdate.md" && grep -q "cpuid_limit" "${REPO}/doc/legacy_winupdate.md" && grep -q "site:github.com\\|GitHub" "${REPO}/doc/legacy_winupdate.md" && grep -q "slipstream" "${REPO}/doc/legacy_winupdate.md" && grep -q "supply your own file" "${REPO}/doc/legacy_winupdate.md" && grep -q "legacyupdate.net" "${REPO}/doc/legacy_winupdate.md"'
check "README documents the module" 'grep -q "Optional: Legacy Windows Update Mirror" "${REPO}/README.md" && grep -q "test-win-updates.sh" "${REPO}/README.md" && grep -q "8115" "${REPO}/README.md" && grep -q "watchlist" "${REPO}/README.md" && grep -q "ReBIOS" "${REPO}/README.md" && grep -q "retronas-win-slipstream" "${REPO}/README.md"'
check "firewalld-zones lists retronas-winupdate" 'grep -q "retronas-winupdate.xml" "${ZONES}"'

echo
echo "WIN-UPDATES TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
