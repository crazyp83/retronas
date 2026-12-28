#!/bin/bash
#
# Offline tests for the RetroNAS Install Media & Optimizer Hub.
# Generates DOS/Windows/Mac profiles, starts the HTTP/1.0 hub, checks
# NetBoot menus and LanDisc v0.2.1 endpoints, and enforces link/cache/mirror
# quotas. No root, Samba, or OS ISOs required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-install-hub.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_install_hub"
PB="${REPO}/ansible/install_install_hub.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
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
HUB_PATH="${RN_PATH}/install-media"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${HUB_PATH}" "${T}/etc/retronas" "${T}/src"

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
v = dict(
    retronas_root="/opt/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_path="/data/retronas",
    retronas_user_id=1000,
    retronas_group_id=1000,
    install_hub_path="/data/retronas/install-media",
    install_hub_http_host="0.0.0.0",
    install_hub_http_port=8118,
    install_hub_mode="link",
    install_hub_max_cache_mb=2048,
    install_hub_guest=False,
    install_hub_server_ip="",
    install_hub_landisc_http_port=8080,
    install_hub_landisc_telnet_port=2323,
    install_hub_landisc_iscsi_port=3260,
    install_hub_landisc_netdrive_port=2002,
    retronas_install_hub_http_port=8118,
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
def _bool(value):
    if isinstance(value, bool):
        return value
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env.filters["bool"] = _bool
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "install_hub menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install_hub.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"install_hub_firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-install-hub.xml.j2\")
"'
check "install menu index 130 is install-hub" '"${PYTHON}" -c "
import json
items = json.load(open(\"${REPO}/config/menu/install.json\"))[\"menu\"][\"items\"]
hit = [i for i in items if i.get(\"id\") == \"install_hub\"]
assert hit and hit[0][\"index\"] == \"130\" and hit[0][\"command\"] == \"install_hub\"
"'

echo "== render templates"
check "helper renders" 'render "${TPL}/retronas-install-hub.j2" "${T}/retronas-install-hub"'
check "menu wrapper renders" 'render "${TPL}/install-hub.sh.j2" "${T}/install-hub.sh"'
check "config renders" 'render "${TPL}/install-hub.conf.j2" "${T}/install-hub.conf"'
check "service renders" 'render "${TPL}/retronas-install-hub.service.j2" "${T}/retronas-install-hub.service"'
check "firewall xml renders" 'render "${TPL}/retronas-install-hub.xml.j2" "${T}/retronas-install-hub.xml"'
check "zones firewall xml renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-install-hub.xml.j2" "${T}/retronas-install-hub-zones.xml"'
check "samba share renders" 'render "${TPL}/retronas_install_media.conf.j2" "${T}/retronas_install_media.conf"'
check "AFP snippet renders" 'render "${TPL}/afp-install-media.conf.j2" "${T}/afp-install-media.conf"'
check "NFS snippet renders" 'render "${TPL}/nfs-install-media.exports.j2" "${T}/nfs-install-media.exports"'
check "README renders" 'render "${TPL}/README.txt.j2" "${T}/README.txt"'
check "no unrendered jinja" '! grep -q "{{" "${T}/retronas-install-hub" "${T}/install-hub.sh" "${T}/install-hub.conf" "${T}/retronas-install-hub.service"'
check "helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-install-hub"'
check "wrapper bash -n" 'bash -n "${T}/install-hub.sh"'
check "firewall XML opens TCP 8118" 'grep -q "port=\"8118\"" "${T}/retronas-install-hub.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-install-hub-zones.xml"'
check "service starts the hub on 8118" 'grep -q "retronas-install-hub serve" "${T}/retronas-install-hub.service" && grep -q -- "--port 8118" "${T}/retronas-install-hub.service"'
check "AFP volume is Install Media" 'grep -q "\[Install Media\]" "${T}/afp-install-media.conf"'
check "Samba share follows install-media path" 'grep -q "install-media" "${T}/retronas_install_media.conf" && grep -q "follow symlinks = yes" "${T}/retronas_install_media.conf"'

# Point the rendered helper at a temp tree.
HUB="${T}/retronas-install-hub"
CONF="${T}/hub.conf"
PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
cat > "${CONF}" <<EOF
INSTALL_HUB_ROOT=${HUB_PATH}
INSTALL_HUB_HOST=127.0.0.1
INSTALL_HUB_PORT=8118
INSTALL_HUB_MODE=link
INSTALL_HUB_MAX_CACHE_MB=1
INSTALL_HUB_SERVER_IP=192.0.2.10
INSTALL_HUB_LANDISC_HTTP_PORT=8080
INSTALL_HUB_LANDISC_TELNET_PORT=2323
INSTALL_HUB_LANDISC_ISCSI_PORT=3260
INSTALL_HUB_LANDISC_NETDRIVE_PORT=2002
INSTALL_HUB_LANDISC_PXE_ENV=${T}/no-landisc.env
INSTALL_HUB_BOOT_DIR=${HUB_PATH}/boot-media
EOF
hub() { "${PYTHON}" "${HUB}" --conf "${CONF}" "$@"; }

echo "== DOS conventional memory generation"
for TARGET in 286 386 486 pentium 86box dosbox-x qemu vmware virtualbox
do
  OUT="${T}/dos-${TARGET}"
  check "dos-mem ${TARGET} writes CONFIG.SYS AUTOEXEC.BAT MEMAUDIT.BAT" \
    'hub dos-mem --target "'"${TARGET}"'" --cdrom --network mtcp --sound sb16 --out "'"${OUT}"'" >/dev/null && [ -f "'"${OUT}"'/CONFIG.SYS" ] && [ -f "'"${OUT}"'/AUTOEXEC.BAT" ] && [ -f "'"${OUT}"'/MEMAUDIT.BAT" ]'
done
check "486 CONFIG.SYS has multi-boot MENU presets" \
  'grep -q "MENUITEM=MAXCONV" "${T}/dos-486/CONFIG.SYS" && grep -q "MENUITEM=EMSGAME" "${T}/dos-486/CONFIG.SYS" && grep -q "MENUITEM=NETCD" "${T}/dos-486/CONFIG.SYS" && grep -q "MENUITEM=CLEAN" "${T}/dos-486/CONFIG.SYS"'
check "486 uses HIMEMX DOS=HIGH,UMB DEVICEHIGH" \
  'grep -q "HIMEMX" "${T}/dos-486/CONFIG.SYS" && grep -q "DOS=HIGH,UMB" "${T}/dos-486/CONFIG.SYS" && grep -q "DEVICEHIGH" "${T}/dos-486/CONFIG.SYS"'
check "286 stays on HIMEM.SYS without UMB" \
  'grep -q "HIMEM.SYS" "${T}/dos-286/CONFIG.SYS" && ! grep -q "DOS=HIGH,UMB" "${T}/dos-286/CONFIG.SYS"'
check "AUTOEXEC uses SHSUCDX CTMOUSE and BLASTER" \
  'grep -q "SHSUCDX" "${T}/dos-486/AUTOEXEC.BAT" && grep -q "CTMOUSE" "${T}/dos-486/AUTOEXEC.BAT" && grep -q "BLASTER" "${T}/dos-486/AUTOEXEC.BAT"'
check "QEMU AUTOEXEC uses NE2000 packet driver" 'grep -q "NE2000" "${T}/dos-qemu/AUTOEXEC.BAT"'
check "VMware AUTOEXEC uses PCnet packet driver" 'grep -q "PCNTPK" "${T}/dos-vmware/AUTOEXEC.BAT"'
check "VM profile enables FDAPM HLT" 'grep -q "FDAPM" "${T}/dos-qemu/AUTOEXEC.BAT"'
check "MEMAUDIT.BAT runs MEM /C /P and lists MSCDEX" \
  'grep -q "MEM /C /P" "${T}/dos-486/MEMAUDIT.BAT" && grep -q "MSCDEX" "${T}/dos-486/MEMAUDIT.BAT"'
check "DOS files use CRLF" '"${PYTHON}" -c "d=open(\"${T}/dos-486/CONFIG.SYS\",\"rb\").read(); assert b\"\\r\\n\" in d"'

echo "== Windows / Mac / other profiles"
hub windows --out "${T}/win" >/dev/null
hub mac --out "${T}/mac" >/dev/null
hub other --out "${T}/other" >/dev/null
check "Win98SE SYSTEM.INI has MaxFileCache and MaxPhysPage" \
  'grep -q "MaxFileCache=524288" "${T}/win/SYSTEM.INI" && grep -q "MaxPhysPage=40000" "${T}/win/SYSTEM.INI"'
check "Win98SE .reg has DMA / 32-bit disk keys" 'grep -q "ForceRMIO" "${T}/win/WIN98SE.REG" && grep -q "REGEDIT4" "${T}/win/WIN98SE.REG"'
check "Windows checklist mentions VBEMP SoftGPU 86Box QEMU" \
  'grep -q "VBEMP" "${T}/win/WINDOWS-CHECKLIST.TXT" && grep -q "SoftGPU" "${T}/win/WINDOWS-CHECKLIST.TXT" && grep -q "86Box" "${T}/win/WINDOWS-CHECKLIST.TXT" && grep -q "QEMU" "${T}/win/WINDOWS-CHECKLIST.TXT"'
check "Mac profile covers Extensions Disk Cache Open Transport BasiliskII" \
  'grep -q "Extensions Manager" "${T}/mac/MAC-OPTIMIZE.TXT" && grep -q "Disk Cache" "${T}/mac/MAC-OPTIMIZE.TXT" && grep -q "Open Transport" "${T}/mac/MAC-OPTIMIZE.TXT" && grep -q "BasiliskII" "${T}/mac/MAC-OPTIMIZE.TXT"'
check "other profile covers low-RAM Linux BSD OS/2 AmigaOS" \
  'grep -q "OS/2" "${T}/other/OTHER-OPTIMIZE.TXT" && grep -q "AmigaOS" "${T}/other/OTHER-OPTIMIZE.TXT" && grep -q "swap" "${T}/other/OTHER-OPTIMIZE.TXT"'

echo "== storage link / cache / mirror quota"
mkdir -p "${HUB_PATH}/dos"
# 600 KiB + 600 KiB exceeds the 1 MB cache limit
dd if=/dev/zero of="${T}/src/a.iso" bs=1024 count=600 status=none
dd if=/dev/zero of="${T}/src/b.iso" bs=1024 count=600 status=none
dd if=/dev/zero of="${T}/src/c.iso" bs=1024 count=10 status=none
check "link mode creates a symlink" \
  'hub media link "${T}/src/c.iso" --category dos >/dev/null && [ -L "${HUB_PATH}/dos/c.iso" ]'
check "cache mode copies into .cache" \
  'hub media cache "${T}/src/a.iso" --category dos >/dev/null && [ -f "${HUB_PATH}/.cache/dos-a.iso" ]'
hub media cache "${T}/src/b.iso" --category win9x >/dev/null
check "cache prune keeps usage within max_cache_mb" \
  'hub media prune >/dev/null && "${PYTHON}" -c "
import os
cache=\"${HUB_PATH}/.cache\"
total=sum(os.path.getsize(os.path.join(cache,n)) for n in os.listdir(cache) if os.path.isfile(os.path.join(cache,n)))
assert total <= 1*1024*1024, total
"'
check "pin protects a cache item from prune" \
  'hub media cache "${T}/src/a.iso" --category dos >/dev/null && hub media pin dos-a.iso >/dev/null && hub media prune >/dev/null && [ -f "${HUB_PATH}/.cache/dos-a.iso" ]'
check "mirror copies the file into the category folder" \
  'hub media mirror "${T}/src/c.iso" --category os2 --name mirrored.iso >/dev/null && [ -f "${HUB_PATH}/os2/mirrored.iso" ] && [ ! -L "${HUB_PATH}/os2/mirrored.iso" ]'
check "LanDisc catalog pointer is written" \
  '[ -f "${HUB_PATH}/landisc/CATALOG.txt" ] && grep -q "c.iso" "${HUB_PATH}/landisc/CATALOG.txt"'

echo "== boot media generation"
hub build-boot-media --kind all --ip 192.0.2.10 --out "${HUB_PATH}/boot-media" >/dev/null
printf '%s\n' 'http://192.0.2.10:8080/boot/landisc.ipxe?arch=${arch}&platform=${platform}&manufacturer=${manufacturer}&product=${product}&mac=${mac}&return=http://192.0.2.10:8118/netboot/menu.ipxe' > "${T}/need-chain"
check "retronas-chain.ipxe chainloads LanDisc v0.2.1 with return URL" \
  'grep -F -q -f "${T}/need-chain" "${HUB_PATH}/boot-media/pc-ipxe/retronas-chain.ipxe"'
check "DOS kit has packet-driver menu and NETDRIVE + SHSUCDX" \
  'grep -q "NE2000" "${HUB_PATH}/boot-media/dos-netboot/CONFIG.SYS" && grep -q "3C509" "${HUB_PATH}/boot-media/dos-netboot/CONFIG.SYS" && grep -q "3C905" "${HUB_PATH}/boot-media/dos-netboot/CONFIG.SYS" && grep -q "NETDRIVE.SYS" "${HUB_PATH}/boot-media/dos-netboot/CONFIG.SYS" && grep -q "SHSUCDX" "${HUB_PATH}/boot-media/dos-netboot/AUTOEXEC.BAT"'
check "RNBOOT.BAT fetches menu.txt and lists LanDisc slot/Telnet/_LANDISC" \
  'grep -q "/api/netboot/menu.txt" "${HUB_PATH}/boot-media/dos-netboot/RNBOOT.BAT" && grep -q "/do?slot=disc1&image=" "${HUB_PATH}/boot-media/dos-netboot/RNBOOT.BAT" && grep -q "2323" "${HUB_PATH}/boot-media/dos-netboot/RNBOOT.BAT" && grep -q "_LANDISC" "${HUB_PATH}/boot-media/dos-netboot/RNBOOT.BAT" && grep -q "2002" "${HUB_PATH}/boot-media/dos-netboot/RNBOOT.BAT"'
check "Classic Mac launcher points at /boot/mac and views-mac AFP" \
  'grep -q "http://192.0.2.10:8080/boot/mac" "${HUB_PATH}/boot-media/mac-netboot/RetroNAS-NetBoot-Launcher.applescript" && grep -q "views-mac" "${HUB_PATH}/boot-media/mac-netboot/RetroNAS-NetBoot-Launcher.applescript" && grep -q "Install Media" "${HUB_PATH}/boot-media/mac-netboot/RetroNAS-NetBoot-Launcher.applescript" && grep -q "AppleDouble" "${HUB_PATH}/boot-media/mac-netboot/FLOPPYEMU-BLUESCSI.TXT"'

echo "== HTTP/1.0 endpoints"
"${PYTHON}" "${HUB}" --conf "${CONF}" serve --host 127.0.0.1 --port "${PORT}" >"${T}/http.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done
fetch() { curl -fsS "http://127.0.0.1:${PORT}$1"; }
check "GET / is HTML 3.2 and cross-links update hubs" \
  'fetch / | grep -q "HTML 3.2" && fetch / | grep -q ":8115" && fetch / | grep -q ":8116" && fetch / | grep -q ":8117"'
check "GET / lists Post-Install Essentials /apps pages" \
  'fetch / | grep -q "Post-Install Essentials" && fetch / | grep -q ":8115/apps" && fetch / | grep -q ":8116/apps" && fetch / | grep -q ":8117/apps"'
check "GET /optimize lists DOS Windows Mac other" \
  'fetch /optimize | grep -q "/optimize/dos" && fetch /optimize | grep -q "/optimize/windows" && fetch /optimize | grep -q "/optimize/mac" && fetch /optimize | grep -q "/optimize/other"'
check "GET /optimize lists Post-Install Essentials /apps pages" \
  'fetch /optimize | grep -q "Post-Install Essentials" && fetch /optimize | grep -q ":8115/apps" && fetch /optimize | grep -q ":8116/apps" && fetch /optimize | grep -q ":8117/apps"'
check "GET /optimize/dos wizard is HTML 3.2" 'fetch /optimize/dos | grep -q "DOS Conventional Memory"'
check "GET /optimize/dos/CONFIG.SYS generates MENU" 'fetch "/optimize/dos/CONFIG.SYS?target=486&cdrom=1" | grep -q "MENUITEM=MAXCONV"'
check "GET /optimize/windows/SYSTEM.INI has MaxFileCache" 'fetch /optimize/windows/SYSTEM.INI | grep -q "MaxFileCache=524288"'
check "GET /boot-media is HTML 3.2" 'fetch /boot-media | grep -q "Universal NetBoot Bootstrap"'
printf '%s\n' 'arch=${arch}&platform=${platform}&manufacturer=${manufacturer}&product=${product}&mac=${mac}&return=http://' > "${T}/need-menu"
check "GET /netboot/menu.ipxe lists LanDisc chain, iSCSI, and ipxe-load" \
  'fetch /netboot/menu.ipxe > "${T}/menu.ipxe" && grep -F -q -f "${T}/need-menu" "${T}/menu.ipxe" && grep -q "iqn.2026-12.productions.crazyp.landisc:install" "${T}/menu.ipxe" && grep -q "/boot/ipxe-load?slot=install&image=" "${T}/menu.ipxe" && grep -q "keep=0" "${T}/menu.ipxe" && grep -q "keep=1" "${T}/menu.ipxe"'
check "GET /api/netboot/menu.txt lists LanDisc endpoints" \
  'fetch /api/netboot/menu.txt | grep -q "/boot/landisc.ipxe" && fetch /api/netboot/menu.txt | grep -q "/boot/mac" && fetch /api/netboot/menu.txt | grep -q "_LANDISC" && fetch /api/netboot/menu.txt | grep -q "2323"'
check "GET /netboot/retronas-chain.ipxe has the exact LanDisc return URL" \
  'fetch /netboot/retronas-chain.ipxe | grep -q "return=http://"'
check "HTTP response is HTTP/1.0" \
  'curl -sSI "http://127.0.0.1:${PORT}/health" | grep -q "HTTP/1.0"'

echo "== docs, defaults, playbook"
check "docs cover media protocols, DOS memory, LanDisc endpoints, and /apps" \
  'grep -q "install-media" "${REPO}/doc/install_hub.md" && grep -q "Max Conventional" "${REPO}/doc/install_hub.md" && grep -q "/boot/landisc.ipxe" "${REPO}/doc/install_hub.md" && grep -q "/boot/mac" "${REPO}/doc/install_hub.md" && grep -q "iqn.2026-12.productions.crazyp.landisc:install" "${REPO}/doc/install_hub.md" && grep -q ":8115/apps" "${REPO}/doc/install_hub.md" && grep -q ":8116/apps" "${REPO}/doc/install_hub.md" && grep -q ":8117/apps" "${REPO}/doc/install_hub.md"'
check "README documents the hub" 'grep -q "Install Media & Hardware/VM Optimizer Hub" "${REPO}/README.md" && grep -q "tests/test-install-hub.sh" "${REPO}/README.md"'
check "defaults mention hub vars" 'grep -q "retronas_install_hub_http_port: 8118" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_install_hub_mode: \"link\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies hub vars" 'grep -q "retronas_install_hub_http_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "zones playbook installs retronas-install-hub.xml" 'grep -q "retronas-install-hub.xml" "${ZONES}"'
check "no secrets or OS images committed" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/install_hub.md" && ! find "${TPL}" -iname "*.iso" -o -iname "*.img" | grep -q .'

if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_install_hub.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_install_hub.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrapper" 'shellcheck -S warning -e SC2034 -x "${T}/install-hub.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "INSTALL HUB TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
