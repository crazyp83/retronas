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
MOCK_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  if [ -n "${MOCK_PID}" ]; then
    kill "${MOCK_PID}" 2>/dev/null || true
    wait "${MOCK_PID}" 2>/dev/null || true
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
check "install menu has a 3-digit install-hub index" '"${PYTHON}" -c "
import json
items = json.load(open(\"${REPO}/config/menu/install.json\"))[\"menu\"][\"items\"]
hit = [i for i in items if i.get(\"id\") == \"install_hub\"]
assert hit and hit[0][\"index\"].isdigit() and len(hit[0][\"index\"]) == 3 and hit[0][\"command\"] == \"install_hub\"
idx = [i[\"index\"] for i in items]
assert len(set(idx)) == len(idx)
assert all(i.isdigit() and len(i) == 3 for i in idx)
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
check "each DOS boot choice loads at most one mouse driver" \
  '"${PYTHON}" - "${T}" <<'"'"'PY'"'"'
import os, re, sys
root = sys.argv[1]
mouse_re = re.compile(r"(?i)(?:^|[\s\\/=])(?:CTMOUSE|MOUSE)\.(?:SYS|EXE|COM)\b")
targets = ("286", "386", "486", "pentium", "86box", "dosbox-x", "qemu", "vmware", "virtualbox")
want_mouse = {"MAXCONV": 1, "EMSGAME": 1, "NETCD": 1, "CLEAN": 0}

def sections(text, header_re):
    current = None
    out = {None: []}
    for raw in text.replace("\r\n", "\n").split("\n"):
        line = raw.strip()
        m = header_re.match(line)
        if m:
            current = m.group(1).upper()
            out.setdefault(current, [])
            continue
        out.setdefault(current, []).append(line)
    return out

def mouse_loads(lines):
    hits = []
    for line in lines:
        if not line or line.upper().startswith("REM") or line.upper().startswith("ECHO"):
            continue
        if mouse_re.search(line):
            hits.append(line)
    return hits

errors = []
for target in targets:
    cfg_path = os.path.join(root, "dos-" + target, "CONFIG.SYS")
    auto_path = os.path.join(root, "dos-" + target, "AUTOEXEC.BAT")
    cfg = open(cfg_path, "r", encoding="ascii", errors="replace").read()
    auto = open(auto_path, "r", encoding="ascii", errors="replace").read()
    if re.search(r"(?i)CTMOUSE\.SYS", cfg + auto):
        errors.append("%s still references CTMOUSE.SYS" % target)
    cfg_sec = sections(cfg, re.compile(r"^\[([^\]]+)\]$"))
    auto_sec = sections(auto, re.compile(r"^:([A-Za-z0-9_]+)$"))
    common = mouse_loads(cfg_sec.get("COMMON", []) + cfg_sec.get(None, []))
    auto_common = []
    collecting = True
    for line in auto.replace("\r\n", "\n").split("\n"):
        if re.match(r"^:[A-Za-z0-9_]+$", line.strip()):
            collecting = False
            break
        if collecting:
            auto_common.append(line.strip())
    common += mouse_loads(auto_common)
    for choice, expect in want_mouse.items():
        hits = common + mouse_loads(cfg_sec.get(choice, [])) + mouse_loads(auto_sec.get(choice, []))
        if len(hits) != expect:
            errors.append("%s %s loaded %d mouse driver(s): %s" % (target, choice, len(hits), hits))
        elif expect == 1:
            joined = " ".join(hits).upper()
            if "CTMOUSE.EXE" not in joined:
                errors.append("%s %s mouse is not CTMOUSE.EXE: %s" % (target, choice, hits))
            umb = target != "286"
            if umb and not hits[0].upper().startswith("LH "):
                errors.append("%s %s CTMOUSE.EXE is not loaded high: %s" % (target, choice, hits[0]))
            if (not umb) and hits[0].upper().startswith("LH "):
                errors.append("%s %s used LH without UMB: %s" % (target, choice, hits[0]))
if errors:
    raise SystemExit("\n".join(errors))
PY'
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
  'fetch / | grep -q "HTML 3.2" && fetch / | grep -q ":8115" && fetch / | grep -q ":8116" && fetch / | grep -q ":8117" && fetch / | grep -q "/mac-netboot" && fetch / | grep -q "/os-finder" && fetch / | grep -q "/netboot-matrix" && fetch / | grep -q "/catalog.json"'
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

echo "== Mac NetBoot matrix"
hub mac-netboot --out "${T}/macnb" --ip 192.0.2.10 >/dev/null
hub mac-netboot --json --ip 192.0.2.10 > "${T}/mac-catalog.json"
check "mac-netboot JSON catalog covers NetBoot 1.0 BSDP G5 Intel Old World" \
  '"${PYTHON}" -c "
import json
d=json.load(open(\"${T}/mac-catalog.json\"))
ids=[e[\"id\"] for e in d[\"eras\"]]
assert ids==[\"netboot1\",\"os9-newworld\",\"unsupported-g4\",\"g5\",\"intel\",\"oldworld\"], ids
g4=next(e for e in d[\"eras\"] if e[\"id\"]==\"unsupported-g4\")
assert \"PowerMac3,6\" in g4[\"identifiers\"]
assert \"PowerMac10,1\" in g4[\"identifiers\"]
assert \"PowerBook5,8\" in g4[\"unsupported_note\"]
"'
check "unsupported G4 NBImageInfo.plist enables PowerMac3,6 and PowerMac10,1" \
  'grep -q "EnabledSystemIdentifiers" "${T}/macnb/Mac OS 9.2.2 Unsupported G4s.nbi/NBImageInfo.plist" && grep -q "PowerMac3,6" "${T}/macnb/Mac OS 9.2.2 Unsupported G4s.nbi/NBImageInfo.plist" && grep -q "PowerMac10,1" "${T}/macnb/Mac OS 9.2.2 Unsupported G4s.nbi/NBImageInfo.plist"'
check "Open Firmware cpu-version spoof script is generated" \
  'grep -q "dev /cpus/PowerPC,G4@0" "${T}/macnb/of-cpu-version-spoof.txt" && grep -q "80010201 encode-int" "${T}/macnb/of-cpu-version-spoof.txt" && grep -q "cpu-version" "${T}/macnb/of-cpu-version-spoof.txt" && grep -q "boot enet:0,tbxi" "${T}/macnb/of-cpu-version-spoof.txt"'
check "Old World recipe includes OS9Forever and ofwboot.xcf" \
  'grep -q "boot enet:,ofwboot.xcf" "${T}/macnb/oldworld-ofwboot.txt" && grep -q "OS9Forever" "${T}/macnb/oldworld-ofwboot.txt" && grep -q "OS9 Helper" "${T}/macnb/oldworld-ofwboot.txt"'
check "dnsmasq snippets cover MacNC and BSDP" \
  'grep -q "Apple MacNC" "${T}/macnb/dnsmasq-macnc.conf" && grep -q "AAPLBSDPC/ppc" "${T}/macnb/dnsmasq-bsdp.conf" && grep -q "AAPLBSDPC/i386" "${T}/macnb/dnsmasq-bsdp.conf"'
check "GET /mac-netboot is HTML 3.2 and lists unsupported G4 identifiers" \
  'fetch /mac-netboot | grep -q "HTML 3.2" && fetch /mac-netboot | grep -q "PowerMac3,6" && fetch /mac-netboot | grep -q "PowerMac10,1" && fetch /mac-netboot | grep -q "boot enet:0,tbxi"'
check "GET /mac-netboot/catalog.json includes unsupported G4 era" \
  'fetch /mac-netboot/catalog.json | grep -q "unsupported-g4" && fetch /mac-netboot/catalog.json | grep -q "PowerMac3,6"'

echo "== OS Media Finder"
hub find-os --json > "${T}/os-catalog.json"
check "OS media catalog lists FreeDOS NetBSD Haiku Apple System 7 and guided Win98" \
  '"${PYTHON}" -c "
import json
d=json.load(open(\"${T}/os-catalog.json\"))
ids={i[\"id\"] for i in d[\"items\"]}
need={\"freedos-13-livecd\",\"freedos-14-livecd\",\"freedos-14-bonuscd\",\"freedos-14-floppy\",\"netbsd-101-i386\",\"netbsd-101-macppc\",\"netbsd-101-sparc\",\"netbsd-101-vax\",\"netbsd-101-mac68k\",\"openbsd-78-i386\",\"freebsd-145-amd64-bootonly\",\"debian-jessie-i386-netinst\",\"debian-wheezy-i386-netinst\",\"debian-squeeze-i386-netinst\",\"debian-woody-i386-cd1\",\"slackware-150-dvd\",\"alpine-321-x86\",\"tinycore-150\",\"puppy-fossapup64-95\",\"antix-261-386-core\",\"haiku-r1beta5-x86\",\"haiku-r1beta5-x86_64\",\"riscos-pi-530\",\"aros-nightly\",\"apple-system-701\",\"apple-system-753\",\"apple-system-755\",\"win98se\",\"macos9-unsupported-g4\",\"os9forever\",\"arcaos\",\"amigaos-32\"}
missing=sorted(need-ids)
assert not missing, missing
assert all(i.get(\"kind\") in (\"fetch\",\"guided\") for i in d[\"items\"])
"'
check "find-os win98 returns archival pointers" \
  'hub find-os win98 | grep -q "win98se" && hub find-os win98 | grep -q "winworldpc.com" && hub find-os win98 | grep -q "archive.org"'
check "find-os unsupported G4 mentions Mac_OS_9.2.2_Unsupported_G4s" \
  'hub find-os "unsupported g4" | grep -q "Mac_OS_9.2.2_Unsupported_G4s.iso" && hub find-os os9forever | grep -q "OS9Forever"'
cat > "${T}/retronas-ai-lookup" <<'EOF'
#!/bin/sh
printf '%s\n' '{"ok": true, "answer": "Windows 98 Second Edition OEM Win98SE.iso SHA-256 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}'
EOF
chmod +x "${T}/retronas-ai-lookup"
check "find-os --ai uses mocked retronas-ai-lookup" \
  'INSTALL_HUB_AI_BIN="${T}/retronas-ai-lookup" hub find-os win98 --ai | grep -q "Win98SE.iso" && INSTALL_HUB_AI_BIN="${T}/retronas-ai-lookup" hub find-os win98 --ai --json | grep -q "0123456789abcdef"'
check "fetch --dry-run prints official FreeDOS URL and hash" \
  'hub fetch freedos-14-livecd --dry-run | grep -q "https://download.freedos.org/1.4/FD14-LiveCD.zip" && hub fetch freedos-14-livecd --dry-run | grep -q "2020ff6bb681967fd6eff8f51ad2e5cd5ab4421165948cef4246e4f7fcaf6339"'

# Mocked local HTTP fetch + import verification.
MOCK_DIR="${T}/mock-os"
mkdir -p "${MOCK_DIR}"
printf 'retronas-os-finder-test\n' > "${MOCK_DIR}/tiny.iso"
MOCK_SHA="$("${PYTHON}" -c "import hashlib; print(hashlib.sha256(open(\"${MOCK_DIR}/tiny.iso\",\"rb\").read()).hexdigest())")"
"${PYTHON}" - "${MOCK_DIR}/tiny.zip" "${MOCK_DIR}/tiny.iso" <<'PY'
import sys, zipfile
zpath, src = sys.argv[1:3]
with zipfile.ZipFile(zpath, "w") as archive:
    archive.write(src, "tiny.iso")
PY
MOCK_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" -m http.server "${MOCK_PORT}" --bind 127.0.0.1 --directory "${MOCK_DIR}" >"${T}/mock-http.log" 2>&1 &
MOCK_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${MOCK_PORT}/tiny.iso" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done
cat > "${T}/os-catalog-override.json" <<EOF
{"items":[{"id":"test-tiny","name":"Test Tiny ISO","family":"dos","category":"dos","kind":"fetch","filename":"tiny.iso","url":"http://127.0.0.1:${MOCK_PORT}/tiny.iso","sha256":"${MOCK_SHA}","sources":["http://127.0.0.1:${MOCK_PORT}/"]}]}
EOF
check "fetch downloads mocked local HTTP image and registers it in dos/" \
  'INSTALL_HUB_OS_CATALOG="${T}/os-catalog-override.json" hub fetch test-tiny >/dev/null && [ -e "${HUB_PATH}/dos/tiny.iso" ]'
check "import verifies SHA-256 and auto-sorts into install-media category" \
  'hub import "${MOCK_DIR}/tiny.iso" --os win98se --sha256 "${MOCK_SHA}" --name win98-test.iso >/dev/null && [ -e "${HUB_PATH}/win9x/win98-test.iso" ]'
check "import rejects a bad SHA-256" \
  '! hub import "${MOCK_DIR}/tiny.iso" --os dos --sha256 0000000000000000000000000000000000000000000000000000000000000000 --name bad.iso >/dev/null 2>&1'
check "import unpacks zip and registers the ISO" \
  'hub import "${MOCK_DIR}/tiny.zip" --os linux-bsd >/dev/null && [ -e "${HUB_PATH}/linux-bsd/tiny.iso" ]'
check "import updates LanDisc catalog" \
  'grep -q "win9x/win98-test.iso" "${HUB_PATH}/landisc/CATALOG.txt"'
kill "${MOCK_PID}" 2>/dev/null || true
wait "${MOCK_PID}" 2>/dev/null || true
check "GET /os-finder is HTML 3.2 and lists FreeDOS and WinWorldPC" \
  'fetch /os-finder | grep -q "HTML 3.2" && fetch /os-finder | grep -q "FreeDOS 1.4 LiveCD" && fetch "/os-finder?q=win98" | grep -q "winworldpc.com"'
check "GET /os-finder/catalog.json includes fetch and guided entries" \
  'fetch /os-finder/catalog.json | grep -q "freedos-14-livecd" && fetch /os-finder/catalog.json | grep -q "macos9-unsupported-g4"'
check "GET /os-finder/fetch dry-run returns JSON" \
  'fetch "/os-finder/fetch?id=freedos-14-livecd&dry_run=1" | grep -q "FD14-LiveCD.zip"'
check "GET /os-finder lists DOS95 as an external guided entry" \
  'fetch /os-finder | grep -q "DOS95" && fetch /os-finder | grep -q "getdos95.com" && hub find-os dos95 | grep -q "getdos95.com"'

echo "== All-System NetBoot Matrix"
hub netboot-matrix --out "${T}/nbmatrix" --ip 192.0.2.10 >/dev/null
hub netboot-matrix --json --ip 192.0.2.10 > "${T}/nbmatrix.json"
check "netboot-matrix JSON covers x86 UNIX home and console families" \
  '"${PYTHON}" -c "
import json
d=json.load(open(\"${T}/nbmatrix.json\"))
ids={s[\"id\"] for s in d[\"systems\"]}
need={\"pre-pxe\",\"bios-pxe\",\"uefi-ipxe\",\"netbootxyz\",\"sgi-irix\",\"sun-sparc\",\"dec-vax\",\"next\",\"hp-parisc\",\"ibm-rs6000\",\"pdp11\",\"c64\",\"amiga\",\"acorn\",\"coco\",\"msx\",\"apple2\",\"atari\",\"ps2\",\"gamecube\",\"wii\",\"xbox\",\"dreamcast\",\"ps3\",\"mister\",\"arcade\"}
missing=sorted(need-ids)
assert not missing, missing
assert d[\"netbootxyz\"][\"chain\"]==\"chain --autofree https://boot.netboot.xyz/menu.ipxe\"
"'
check "netboot-matrix writes iPXE chain and UNIX/console scaffolds" \
  'grep -q "chain --autofree https://boot.netboot.xyz/menu.ipxe" "${T}/nbmatrix/netbootxyz-chain.ipxe" && grep -q "bootp():" "${T}/nbmatrix/bootptab-sgi.txt" && grep -q "tu58fs" "${T}/nbmatrix/pdp11-tu58fs.txt" && grep -q "Stellar NetISO" "${T}/nbmatrix/console-loaders.txt" && grep -q "Meatloaf" "${T}/nbmatrix/home-computers.txt"'
check "netboot-matrix x86 and sgi filters work" \
  'hub netboot-matrix x86 | grep -q "netbootxyz" && hub netboot-matrix sgi | grep -q "sgi-irix" && hub netboot-matrix ps2 | grep -q "OPL"'
check "GET /netboot-matrix is HTML 3.2 and lists netboot.xyz plus SGI" \
  'fetch /netboot-matrix | grep -q "HTML 3.2" && fetch /netboot-matrix | grep -q "netboot.xyz" && fetch /netboot-matrix | grep -q "SGI IRIX" && fetch /netboot-matrix | grep -q "Dreamcast"'
check "GET /netboot-matrix/catalog.json includes netboot.xyz chain" \
  'fetch /netboot-matrix/catalog.json | grep -q "chain --autofree https://boot.netboot.xyz/menu.ipxe" && fetch /netboot-matrix/catalog.json | grep -q "tu58fs"'
check "GET /netboot/netbootxyz.ipxe chainloads public and local menus" \
  'fetch /netboot/netbootxyz.ipxe | grep -q "chain --autofree https://boot.netboot.xyz/menu.ipxe" && fetch /netboot/netbootxyz-local.ipxe | grep -q "/netboot/menu.ipxe"'

echo "== RetroBoot catalog and G5 VM recipe"
hub vm --profile g5 --out "${T}/g5vm" >/dev/null
check "G5 VM recipe mentions cat7 qemu openbios and Radeon 9800" \
  'grep -q "cat7/qemu" "${T}/g5vm/G5-QEMU.TXT" && grep -q "cat7/openbios" "${T}/g5vm/G5-QEMU.TXT" && grep -q "ati-radeon9800" "${T}/g5vm/G5-QEMU.TXT" && grep -q "qemu-system-ppc64" "${T}/g5vm/G5-QEMU.TXT"'
check "GET /optimize/vm lists 86Box QEMU and G5 recipe" \
  'fetch /optimize/vm | grep -q "HTML 3.2" && fetch /optimize/vm | grep -q "86Box" && fetch /optimize/vm | grep -q "QEMU" && fetch /optimize/vm/G5-QEMU.TXT | grep -q "ati-radeon9800"'
hub catalog --json --ip 127.0.0.1 > "${T}/image-catalog.json"
check "CLI catalog lists hosted dos image with RetroBoot fields" \
  '"${PYTHON}" -c "
import json, hashlib, os
d=json.load(open(\"${T}/image-catalog.json\"))
assert d[\"schemaVersion\"]==1
assert isinstance(d[\"machines\"], list) and d[\"machines\"]
img=next(i for i in d[\"images\"] if i[\"name\"]==\"c.iso\")
assert img[\"os\"]==\"dos\" and img[\"arch\"]==\"x86\"
assert img[\"size\"]>0 and img[\"downloadURL\"].endswith(\"/media/dos/c.iso\")
assert len(img[\"sha256\"])==64
mach=next(m for m in d[\"machines\"] if m[\"name\"]==\"c.iso\")
assert mach[\"archiveURL\"]==img[\"downloadURL\"] and mach[\"sha256\"]==img[\"sha256\"]
"'
check "GET /catalog.json is RetroBoot-compatible and lists hosted images" \
  'fetch /catalog.json > "${T}/http-catalog.json" && "${PYTHON}" -c "
import json
d=json.load(open(\"${T}/http-catalog.json\"))
assert d[\"schemaVersion\"]==1 and d[\"retroboot\"] is True
assert any(i[\"name\"]==\"c.iso\" and i.get(\"downloadURL\") for i in d[\"images\"])
assert any(\"archiveURL\" in m and \"sha256\" in m and \"machineFamily\" in m for m in d[\"machines\"])
"'

echo "== docs, defaults, playbook"
check "docs cover media protocols, DOS memory, LanDisc endpoints, /apps, Mac NetBoot, OS finder, matrix, and catalog" \
  'grep -q "install-media" "${REPO}/doc/install_hub.md" && grep -q "Max Conventional" "${REPO}/doc/install_hub.md" && grep -q "/boot/landisc.ipxe" "${REPO}/doc/install_hub.md" && grep -q "/boot/mac" "${REPO}/doc/install_hub.md" && grep -q "iqn.2026-12.productions.crazyp.landisc:install" "${REPO}/doc/install_hub.md" && grep -q ":8115/apps" "${REPO}/doc/install_hub.md" && grep -q ":8116/apps" "${REPO}/doc/install_hub.md" && grep -q ":8117/apps" "${REPO}/doc/install_hub.md" && grep -q "/mac-netboot" "${REPO}/doc/install_hub.md" && grep -q "PowerMac3,6" "${REPO}/doc/install_hub.md" && grep -q "/os-finder" "${REPO}/doc/install_hub.md" && grep -q "find-os" "${REPO}/doc/install_hub.md" && grep -q "/netboot-matrix" "${REPO}/doc/install_hub.md" && grep -q "/catalog.json" "${REPO}/doc/install_hub.md" && grep -q "DOS95" "${REPO}/doc/install_hub.md" && grep -q "ati-radeon9800" "${REPO}/doc/install_hub.md"'
check "README documents the hub" 'grep -q "Install Media & Hardware/VM Optimizer Hub" "${REPO}/README.md" && grep -q "tests/test-install-hub.sh" "${REPO}/README.md" && grep -q "/os-finder" "${REPO}/README.md" && grep -q "/mac-netboot" "${REPO}/README.md" && grep -q "/netboot-matrix" "${REPO}/README.md" && grep -q "/catalog.json" "${REPO}/README.md"'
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
