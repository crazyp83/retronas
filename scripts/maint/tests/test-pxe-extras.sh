#!/bin/bash
#
# Test of the optional PXE extras: PLOP Boot Manager, iPXE (HTTP/TFTP) and floppy image scanning
# through syslinux memdisk. Renders the templates in a temporary directory and runs the helpers
# against local file:// mirrors and dummy boot files. Nothing is downloaded from the internet and
# nothing outside a temporary directory is touched.
#
# Also re-runs scripts/maint/tests/test-pxe-menu.sh so the existing FreeDOS / netboot.xyz / memdisk
# checks still pass.
#
# Needs python3 with jinja2, curl, unzip and sha256sum. Optional:
#   DNSMASQ_BIN        a dnsmasq binary, also checks the iPXE dnsmasq drop-in
#   ANSIBLE_PLAYBOOK   ansible-playbook, also runs --syntax-check on install_pxe.yml
#
#   PYTHON=/path/to/python3 DNSMASQ_BIN=/usr/sbin/dnsmasq ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-pxe-extras.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_pxe"
PYTHON="${PYTHON:-python3}"
DNSMASQ_BIN="${DNSMASQ_BIN:-}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-}"

T="$(mktemp -d)"
HTTP_PID=""
cleanup() {
  [ -n "${HTTP_PID}" ] && kill "${HTTP_PID}" 2>/dev/null || true
  rm -rf "${T}"
}
trap cleanup EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

PXE="${T}/data/pxe"
DNS="${T}/dnsmasq.d"
export LANDISC_PXE_ENV="${T}/no-landisc-pxe.env"
export LANDISC_COMPOSE="${T}/no-landisc-compose.yml"
export LANDISC_ENABLED=""
export LANDISC_HTTP_PORT=""
SCRIPTS="${T}/scripts"
MIRROR="${T}/mirror"
IPXE_LIB="${T}/ipxe-lib"
mkdir -p "${PXE}/images" "${PXE}/floppies" "${PXE}/pxelinux.cfg" "${DNS}" "${SCRIPTS}" \
         "${MIRROR}/plop" "${IPXE_LIB}"

render() {
  "${PYTHON}" - "$1" "$2" "$(dirname "${PXE}")" "${PXE}" <<'PY2'
import sys, jinja2
src, dest, retronas_path, pxe_path = sys.argv[1:5]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
out = env.from_string(open(src).read()).render(
    retronas_path=retronas_path, pxe_path=pxe_path,
    retronas_user="retronas", retronas_group="retronas", retronas_root=retronas_path,
    pxe_network="192.168.1.0", pxe_http_port=8099)
open(dest, "w").write(out)
PY2
}

echo "== render"
check "rebuild script renders"     'render "${TPL}/pxe-rebuild-menu.sh.j2" "${SCRIPTS}/pxe-rebuild-menu.sh"'
check "extras script renders"      'render "${TPL}/pxe-fetch-extras.sh.j2" "${SCRIPTS}/pxe-fetch-extras.sh"'
check "floppy scan script renders" 'render "${TPL}/pxe-scan-floppies.sh.j2" "${SCRIPTS}/pxe-scan-floppies.sh"'
check "HTTP server renders"        'render "${TPL}/pxe-http-server.py.j2" "${SCRIPTS}/pxe-http-server.py"'
check "HTTP unit renders"          'render "${TPL}/retronas-pxe-http.service.j2" "${T}/retronas-pxe-http.service"'
check "boot menu renders"          'render "${TPL}/pxelinux.cfg/default.j2" "${PXE}/pxelinux.cfg/default"'
chmod +x "${SCRIPTS}/"*
check "rebuild script passes bash -n"     'bash -n "${SCRIPTS}/pxe-rebuild-menu.sh"'
check "extras script passes bash -n"      'bash -n "${SCRIPTS}/pxe-fetch-extras.sh"'
check "floppy scan script passes bash -n" 'bash -n "${SCRIPTS}/pxe-scan-floppies.sh"'
check "HTTP server compiles"              '"${PYTHON}" -m py_compile "${SCRIPTS}/pxe-http-server.py"'
check "no unrendered jinja left"          '! grep -q "{{" "${SCRIPTS}/pxe-rebuild-menu.sh" "${SCRIPTS}/pxe-fetch-extras.sh" "${SCRIPTS}/pxe-scan-floppies.sh" "${SCRIPTS}/pxe-http-server.py" "${T}/retronas-pxe-http.service"'
check "HTTP unit serves the PXE folder"   'grep -q "pxe-http-server.py --host 0.0.0.0 --port 8099 --root ${PXE}" "${T}/retronas-pxe-http.service"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck (errors only)" 'shellcheck -S error "${SCRIPTS}/pxe-rebuild-menu.sh" "${SCRIPTS}/pxe-fetch-extras.sh" "${SCRIPTS}/pxe-scan-floppies.sh"'
fi

echo "== static menu / playbook"
check "pxe.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/pxe.json"'
"${PYTHON}" - "${REPO}/config/menu/pxe.json" "${REPO}/config/menu/install.json" <<'PY'
import json, sys
pxe = json.load(open(sys.argv[1]))["menu"]["items"]
inst = json.load(open(sys.argv[2]))["menu"]["items"]
idx = [i["index"] for i in pxe]
titles = {i["title"]: i for i in pxe}
want = {
    "Install PLOP Boot Manager": ("pxe-fetch-extras", "plop"),
    "Refresh PLOP Boot Manager": ("pxe-fetch-extras", "plop -f"),
    "Remove PLOP Boot Manager": ("pxe-fetch-extras", "remove-plop"),
    "Install / Update iPXE": ("pxe-fetch-extras", "ipxe"),
    "Remove iPXE": ("pxe-fetch-extras", "remove-ipxe"),
    "Refresh Floppy Images": ("pxe-scan-floppies", ""),
    "Install FreeDOS Boot Image": ("pxe-fetch-extras", "freedos"),
    "Install / Update netboot.xyz": ("pxe-fetch-extras", "netbootxyz"),
}
ok = len(idx) == len(set(idx))
ok = ok and all(titles.get(t, {}).get("command") == c and titles[t].get("args") == a for t, (c, a) in want.items())
# extras stay inside the PXE submenu: install.json still has a single pxe dialog entry
pxe_top = [i for i in inst if i.get("command") == "pxe" or i.get("id") == "pxe"]
ok = ok and len(pxe_top) == 1
sys.exit(0 if ok else 1)
PY
check "pxe.json: extra items, unique indexes, no new install.json index" '[ $? -eq 0 ]'
check "install_pxe.yml creates the floppies folder" 'grep -q "pxe_path }}/floppies" "${REPO}/ansible/install_pxe.yml"'
check "install_pxe.yml installs the floppy scan helper" 'grep -q "name: \"pxe-scan-floppies.sh\"" "${REPO}/ansible/install_pxe.yml"'
check "install_pxe.yml installs the HTTP server" 'grep -q "name: \"pxe-http-server.py\"" "${REPO}/ansible/install_pxe.yml"'
check "install_pxe.yml installs python3" 'grep -qE "^      - python3$" "${REPO}/ansible/install_pxe.yml"'
"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_pxe.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_pxe.yml"'
else
  echo "  skip - YAML check (python yaml module missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_pxe.yml" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_pxe.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
else
  echo "  skip - ansible-playbook --syntax-check (set ANSIBLE_PLAYBOOK)"
fi

XS="${SCRIPTS}/pxe-fetch-extras.sh"
RB="${SCRIPTS}/pxe-rebuild-menu.sh"
SF="${SCRIPTS}/pxe-scan-floppies.sh"
CFG="${PXE}/pxelinux.cfg/images.cfg"
export PXE_DIR="${PXE}" DNSMASQ_D="${DNS}" RN_PXE_NO_RESTART=1 PXE_HTTP_PORT=8099
export IPXE_LIB

echo "== extras helper still knows the original commands"
check "help still lists freedos" '"${XS}" help | grep -q "freedos"'
check "help lists plop"          '"${XS}" help | grep -q "plop"'
check "help lists ipxe"          '"${XS}" help | grep -q "ipxe"'
"${XS}" bogus >/dev/null 2>&1; R=$?
check "unknown command exits 2"  '[ ${R} -eq 2 ]'

# local PLOP-like zip: small binaries plus 1.44 MB floppies with a boot signature
"${PYTHON}" - "${MIRROR}/plop" <<'PY'
import hashlib, os, sys, zipfile
d = sys.argv[1]
def floppy(tag, size=1474560, sig=True):
    b = bytearray(size)
    b[3:11] = tag.encode().ljust(8)
    if sig:
        b[510], b[511] = 0x55, 0xAA
    return bytes(b)
members = {
    "plpbt-5.0.15/plpbt.bin": b"PLOPMAIN" + b"\0" * 200,
    "plpbt-5.0.15/pcmcia/plpbt.bin": b"PLOPPCMCIA" + b"\0" * 200,
    "plpbt-5.0.15/experimental/usb4ksector/plpbt.bin": b"PLOPUSB4K" + b"\0" * 200,
    "plpbt-5.0.15/plpbt.img": floppy("PLOPIMG1"),
    "plpbt-5.0.15/pcmcia/plpbt.img": floppy("PLOPIMG2"),
}
zpath = d + "/plpbt.zip"
with zipfile.ZipFile(zpath, "w") as z:
    for n, data in members.items():
        z.writestr(n, data)
open(d + "/sha", "w").write(hashlib.sha256(open(zpath, "rb").read()).hexdigest())
for key, name in (
    ("bin", "plpbt-5.0.15/plpbt.bin"),
    ("pcmcia", "plpbt-5.0.15/pcmcia/plpbt.bin"),
    ("usb4k", "plpbt-5.0.15/experimental/usb4ksector/plpbt.bin"),
    ("img", "plpbt-5.0.15/plpbt.img"),
    ("pcmimg", "plpbt-5.0.15/pcmcia/plpbt.img"),
):
    open(d + "/sha-" + key, "w").write(hashlib.sha256(members[name]).hexdigest())
# bad zip: right structure, wrong boot signature on the main floppy
members_bad = dict(members)
members_bad["plpbt-5.0.15/plpbt.img"] = floppy("BADSIG", sig=False)
zbad = d + "/bad.zip"
with zipfile.ZipFile(zbad, "w") as z:
    for n, data in members_bad.items():
        z.writestr(n, data)
open(d + "/sha-bad", "w").write(hashlib.sha256(open(zbad, "rb").read()).hexdigest())
open(d + "/sha-bad-img", "w").write(hashlib.sha256(members_bad["plpbt-5.0.15/plpbt.img"]).hexdigest())
PY

export PLOP_URL="file://${MIRROR}/plop/plpbt.zip"
export PLOP_ZIP_SHA256="$(cat "${MIRROR}/plop/sha")"
export PLOP_BIN_SHA256="$(cat "${MIRROR}/plop/sha-bin")"
export PLOP_PCMCIA_BIN_SHA256="$(cat "${MIRROR}/plop/sha-pcmcia")"
export PLOP_USB4K_SHA256="$(cat "${MIRROR}/plop/sha-usb4k")"
export PLOP_IMG_SHA256="$(cat "${MIRROR}/plop/sha-img")"
export PLOP_PCMCIA_IMG_SHA256="$(cat "${MIRROR}/plop/sha-pcmimg")"

echo "== PLOP Boot Manager"
OUT="$("${XS}" plop 2>&1)"; R=$?
check "plop install succeeds"                 '[ ${R} -eq 0 ]'
check "plpbt.bin installed"                   '[ -s "${PXE}/plop/plpbt.bin" ] && grep -q PLOPMAIN "${PXE}/plop/plpbt.bin"'
check "PCMCIA build installed"                '[ -s "${PXE}/plop/plpbt-pcmcia.bin" ] && grep -q PLOPPCMCIA "${PXE}/plop/plpbt-pcmcia.bin"'
check "USB 4K-sector build installed"         '[ -s "${PXE}/plop/plpbt-usb4k.bin" ] && grep -q PLOPUSB4K "${PXE}/plop/plpbt-usb4k.bin"'
check "PLOP floppy image installed"           '[ "$(stat -c %s "${PXE}/floppies/plop-5.0.15.img")" -eq 1474560 ]'
check "PLOP PCMCIA floppy image installed"    '[ "$(stat -c %s "${PXE}/floppies/plop-5.0.15-pcmcia.img")" -eq 1474560 ]'
check "BIOS menu entry uses LINUX plpbt.bin"  'grep -A3 "^LABEL plop$" "${CFG}" | grep -q "^  LINUX plop/plpbt.bin$"'
check "PCMCIA menu entry"                     'grep -A3 "^LABEL ploppcmcia$" "${CFG}" | grep -q "^  LINUX plop/plpbt-pcmcia.bin$"'
check "USB 4K menu entry"                     'grep -A3 "^LABEL plopusb4k$" "${CFG}" | grep -q "^  LINUX plop/plpbt-usb4k.bin$"'
check "PLOP floppy listed through memdisk"    'grep -A5 "^LABEL flp_plop_5_0_15$" "${CFG}" | grep -q "KERNEL memdisk" && grep -A5 "^LABEL flp_plop_5_0_15$" "${CFG}" | grep -q "INITRD floppies/plop-5.0.15.img" && grep -A5 "^LABEL flp_plop_5_0_15$" "${CFG}" | grep -q "^  APPEND floppy$"'
check "files are world readable (tftp)"       '[ "$(stat -c %a "${PXE}/plop/plpbt.bin")" = "644" ]'
printf 'MINE' > "${PXE}/plop/plpbt.bin"
OUT="$("${XS}" plop 2>&1)"; R=$?
check "second run leaves plpbt.bin alone"     '[ ${R} -eq 0 ] && [ "$(cat "${PXE}/plop/plpbt.bin")" = "MINE" ]'
"${XS}" plop plop >/dev/null 2>&1; R=$?
check "duplicated plop without -f leaves file" '[ ${R} -eq 0 ] && [ "$(cat "${PXE}/plop/plpbt.bin")" = "MINE" ]'
"${XS}" plop -f >/dev/null 2>&1; R=$?
check "-f replaces plpbt.bin"                 '[ ${R} -eq 0 ] && grep -q PLOPMAIN "${PXE}/plop/plpbt.bin"'
printf 'MINE' > "${PXE}/plop/plpbt.bin"
"${XS}" plop plop -f >/dev/null 2>&1; R=$?
check "menu-style plop plop -f force-refresh" '[ ${R} -eq 0 ] && grep -q PLOPMAIN "${PXE}/plop/plpbt.bin"'
printf 'MINE' > "${PXE}/plop/plpbt.bin"
"${XS}" plop plop --force pause >/dev/null 2>&1; R=$?
check "plop plop --force pause force-refresh" '[ ${R} -eq 0 ] && grep -q PLOPMAIN "${PXE}/plop/plpbt.bin"'
cp "${PXE}/plop/plpbt.bin" "${T}/plop.keep"
export PLOP_ZIP_SHA256="$(printf 0%.0s {1..64})"
"${XS}" plop -f >/dev/null 2>"${T}/err"; R=$?
check "wrong PLOP SHA-256 is refused"         '[ ${R} -eq 1 ] && grep -q "SHA-256" "${T}/err" && cmp -s "${PXE}/plop/plpbt.bin" "${T}/plop.keep"'
export PLOP_URL="file://${MIRROR}/plop/bad.zip" PLOP_ZIP_SHA256="$(cat "${MIRROR}/plop/sha-bad")"
export PLOP_IMG_SHA256="$(cat "${MIRROR}/plop/sha-bad-img")"
"${XS}" plop -f >/dev/null 2>"${T}/err"; R=$?
check "floppy without boot signature refused" '[ ${R} -eq 1 ] && grep -q "signature" "${T}/err"'
export PLOP_URL="file://${MIRROR}/plop/missing.zip"
"${XS}" plop -f >/dev/null 2>"${T}/err"; R=$?
check "failed PLOP download is refused"       '[ ${R} -eq 1 ] && grep -q "download failed" "${T}/err"'
export PLOP_URL="file://${MIRROR}/plop/plpbt.zip" PLOP_ZIP_SHA256="$(cat "${MIRROR}/plop/sha")"
export PLOP_IMG_SHA256="$(cat "${MIRROR}/plop/sha-img")"
"${XS}" plop -f >/dev/null 2>&1
echo "keep me" > "${PXE}/plop/my-notes.txt"
"${XS}" remove-plop >/dev/null 2>&1; R=$?
check "remove-plop deletes boot files"        '[ ${R} -eq 0 ] && [ ! -e "${PXE}/plop/plpbt.bin" ] && [ ! -e "${PXE}/floppies/plop-5.0.15.img" ]'
check "remove-plop keeps user files"          '[ -f "${PXE}/plop/my-notes.txt" ]'
check "remove-plop drops menu entries"        '! grep -q "^LABEL plop" "${CFG}" && ! grep -q "floppies/plop-5.0.15.img" "${CFG}"'
rm -f "${PXE}/plop/my-notes.txt"
"${XS}" remove-plop >/dev/null 2>&1
check "remove-plop deletes the empty folder"  '[ ! -d "${PXE}/plop" ]'

echo "== floppy images"
# 1.44 MB, 720K, .ima, sub folder, .opts override, space in the name, ignored .iso
"${PYTHON}" - "${PXE}/floppies" <<'PY'
import os, sys
d = sys.argv[1]
os.makedirs(d + "/dos", exist_ok=True)
def floppy(path, size):
    b = bytearray(size)
    b[510], b[511] = 0x55, 0xAA
    open(path, "wb").write(b)
floppy(d + "/freedos.img", 1474560)
floppy(d + "/win98.ima", 1474560)
floppy(d + "/dos/msdos622.img", 737280)
floppy(d + "/custom.img", 1474560)
open(d + "/custom.img.opts", "w").write("raw\n")
floppy(d + "/my disk.img", 1474560)
open(d + "/notes.txt", "w").write("nope")
open(d + "/tools.iso", "wb").write(b"iso")
# niche sizes
floppy(d + "/boot360.img", 368640)
floppy(d + "/dmf.img", 1720320)
floppy(d + "/288m.img", 2949120)
PY
OUT="$("${SF}" -d "${PXE}" 2>"${T}/err")"
check "scan lists 1.44M image"                'echo "${OUT}" | grep -q "freedos.img  1474560 bytes  1.44M"'
check "scan lists .ima image"                 'echo "${OUT}" | grep -q "win98.ima"'
check "scan lists 720K image"                 'echo "${OUT}" | grep -q "dos/msdos622.img  737280 bytes  720K"'
check "scan lists 360K niche size"            'echo "${OUT}" | grep -q "boot360.img  368640 bytes  360K"'
check "scan lists 1.68M DMF niche size"       'echo "${OUT}" | grep -q "dmf.img  1720320 bytes  1.68M DMF"'
check "scan lists 2.88M niche size"           'echo "${OUT}" | grep -q "288m.img  2949120 bytes  2.88M"'
check "scan skips name with space"            'grep -q "SKIPPED.*my disk.img" "${T}/err"'
check "scan ignores txt and iso"              '! echo "${OUT}" | grep -q "notes.txt" && ! echo "${OUT}" | grep -q "tools.iso"'
check "floppy menu entry for freedos.img"     'grep -A5 "^LABEL flp_freedos$" "${CFG}" | grep -q "INITRD floppies/freedos.img"'
check "floppy .ima uses memdisk"              'grep -A5 "^LABEL flp_win98$" "${CFG}" | grep -q "KERNEL memdisk" && grep -q "INITRD floppies/win98.ima" "${CFG}"'
check "sub folder floppy entry"               'grep -q "MENU LABEL floppy/dos/msdos622" "${CFG}" && grep -q "INITRD floppies/dos/msdos622.img" "${CFG}"'
check ".opts overrides floppy APPEND"         'grep -A5 "^LABEL flp_custom$" "${CFG}" | grep -q "^  APPEND raw$"'
check "default floppy APPEND is floppy"       'grep -A5 "^LABEL flp_freedos$" "${CFG}" | grep -q "^  APPEND floppy$"'
check "rebuild reports floppy count"          'echo "${OUT}" | grep -q "floppy image(s) listed"'
BEFORE="$(md5sum "${CFG}")"
: > "${PXE}/floppies/extra.img"
"${SF}" -n -d "${PXE}" >/dev/null 2>&1
check "scan -n writes nothing"                '[ "$(md5sum "${CFG}")" = "${BEFORE}" ]'
"${SF}" -d "${PXE}" >/dev/null 2>&1
check "refresh picks up the new floppy"       'grep -q "INITRD floppies/extra.img" "${CFG}"'
# images folder still works next to floppies
: > "${PXE}/images/hdd.img"
"${RB}" -d "${PXE}" >/dev/null 2>&1
check "images folder still listed"            'grep -q "INITRD images/hdd.img" "${CFG}"'
check "floppy and image labels stay unique"   '[ "$(grep "^LABEL " "${CFG}" | sort | uniq -d | wc -l)" -eq 0 ]'

echo "== iPXE"
# dummy Debian-like package files
printf 'KPXE-UNDI' > "${IPXE_LIB}/undionly.kpxe"
printf 'KKPXE-UNDI' > "${IPXE_LIB}/undionly.kkpxe"
printf 'IPXE-PXE' > "${IPXE_LIB}/ipxe.pxe"
printf 'IPXE-LKRN' > "${IPXE_LIB}/ipxe.lkrn"
printf 'MZ-EFI' > "${IPXE_LIB}/ipxe.efi"
printf 'MZ-SNP' > "${IPXE_LIB}/snponly.efi"
OUT="$("${XS}" ipxe 2>&1)"; R=$?
IPXECONF="${DNS}/retronas-pxe.ipxe.conf"
check "ipxe install succeeds"                 '[ ${R} -eq 0 ]'
check "BIOS loaders copied"                   '[ -s "${PXE}/ipxe/undionly.kpxe" ] && [ -s "${PXE}/ipxe/ipxe.lkrn" ] && [ -s "${PXE}/ipxe/ipxe.pxe" ] && [ -s "${PXE}/ipxe/undionly.kkpxe" ]'
check "UEFI loaders copied"                   '[ "$(head -c 2 "${PXE}/ipxe/ipxe.efi")" = "MZ" ] && [ "$(head -c 2 "${PXE}/ipxe/snponly.efi")" = "MZ" ]'
check "autoexec.ipxe written"                 'grep -q "^#!ipxe$" "${PXE}/ipxe/autoexec.ipxe" && grep -q "menu.ipxe" "${PXE}/ipxe/autoexec.ipxe"'
check "menu.ipxe written"                     'grep -q "^#!ipxe$" "${PXE}/ipxe/menu.ipxe" && grep -q "RetroNAS iPXE Boot Menu" "${PXE}/ipxe/menu.ipxe"'
check "menu.ipxe offers HTTP and TFTP"        'grep -q "set http http://" "${PXE}/ipxe/menu.ipxe" && grep -q "set tftp tftp://" "${PXE}/ipxe/menu.ipxe"'
"${PYTHON}" - "${PXE}/ipxe/menu.ipxe" <<'PY'
import sys
text = open(sys.argv[1]).read().splitlines()
set_at = next((i for i, l in enumerate(text) if l.strip() == "set menu ${tftp}/ipxe/menu.ipxe"), None)
chain_at = [i for i, l in enumerate(text) if "chain ${menu}" in l]
ok = set_at is not None and chain_at and all(set_at < i for i in chain_at)
sys.exit(0 if ok else 1)
PY
check "menu.ipxe defines menu before chain \${menu}" '[ $? -eq 0 ]'
check "menu.ipxe lists a floppy over HTTP"    'grep -q "initrd \${http}/floppies/freedos.img" "${PXE}/ipxe/menu.ipxe"'
check "menu.ipxe has no LanDisc item by default" '! grep -q "item landisc" "${PXE}/ipxe/menu.ipxe"'
cat > "${T}/landisc-pxe.env" <<'EOF'
LANDISC_ENABLED=1
LANDISC_HTTP_PORT=8089
EOF
LANDISC_PXE_ENV="${T}/landisc-pxe.env" "${RB}" -d "${PXE}" >/dev/null 2>&1
check "LanDisc chainload appears in the iPXE menu" 'grep -q "item landisc LanDisc network installers" "${PXE}/ipxe/menu.ipxe" && grep -q ":8089/boot/landisc.ipxe" "${PXE}/ipxe/menu.ipxe"'
LANDISC_PXE_ENV="${T}/no-landisc-pxe.env" "${RB}" -d "${PXE}" >/dev/null 2>&1
check "LanDisc chainload disappears when LanDisc is gone" '! grep -q "item landisc" "${PXE}/ipxe/menu.ipxe"'
check "menu.ipxe falls back to TFTP"          'grep -q "initrd \${tftp}/floppies/freedos.img" "${PXE}/ipxe/menu.ipxe"'
check "BIOS lkrn menu entry"                  'grep -A4 "^LABEL ipxe$" "${CFG}" | grep -q "KERNEL ipxe/ipxe.lkrn" && grep -A4 "^LABEL ipxe$" "${CFG}" | grep -q "INITRD ipxe/autoexec.ipxe"'
check "UNDI chainload entry"                  'grep -A3 "^LABEL ipxeundionly$" "${CFG}" | grep -q "^  PXE ipxe/undionly.kpxe$"'
check "keep-PXE chainload entry"              'grep -A3 "^LABEL ipxekkpxe$" "${CFG}" | grep -q "^  PXE ipxe/undionly.kkpxe$"'
check "native driver chainload entry"         'grep -A3 "^LABEL ipxepxe$" "${CFG}" | grep -q "^  PXE ipxe/ipxe.pxe$"'
check "dnsmasq iPXE drop-in written"          '[ -f "${IPXECONF}" ]'
check "drop-in tags iPXE user class"          'grep -q "^dhcp-userclass=set:ipxe,iPXE$" "${IPXECONF}"'
check "drop-in BIOS iPXE menu"                'grep -q "pxe-service=tag:ipxe,x86PC,.*,pxe/ipxe/menu.ipxe$" "${IPXECONF}"'
check "drop-in UEFI ipxe.efi"                 'grep -q "pxe-service=x86-64_EFI,\"RetroNAS iPXE (UEFI x64)\",pxe/ipxe/ipxe.efi$" "${IPXECONF}"'
check "drop-in UEFI snponly.efi"              'grep -q "snponly.efi" "${IPXECONF}"'
check "drop-in boot files sit below TFTP root" '[ -f "$(dirname "${PXE}")/pxe/ipxe/menu.ipxe" ] && [ -f "$(dirname "${PXE}")/pxe/ipxe/ipxe.efi" ]'
if [ -n "${DNSMASQ_BIN}" ] && [ -x "${DNSMASQ_BIN}" ]
then
  render "${TPL}/retronas-pxe.conf.j2" "${T}/retronas-pxe.conf"
  cat "${T}/retronas-pxe.conf" "${IPXECONF}" > "${T}/combined.conf"
  check "dnsmasq --test accepts config + iPXE drop-in" '"${DNSMASQ_BIN}" --test -C "${T}/combined.conf" 2>&1 | grep -q "syntax check OK"'
else
  echo "  skip - dnsmasq --test (set DNSMASQ_BIN)"
fi
# non-EFI file refused
printf 'MZ-EFI' > "${IPXE_LIB}/ipxe.efi"
printf 'NOT-EFI' > "${IPXE_LIB}/snponly.efi"
# snponly is optional-continue on missing, but if present must be MZ. Current installer continues? 
# do_ipxe dies if present and not MZ. Reinstall should fail and keep old snponly.
cp "${PXE}/ipxe/snponly.efi" "${T}/snp.keep"
"${XS}" ipxe >/dev/null 2>"${T}/err"; R=$?
check "non-EFI snponly is refused"            '[ ${R} -eq 1 ] && grep -q "not an EFI program" "${T}/err" && cmp -s "${PXE}/ipxe/snponly.efi" "${T}/snp.keep"'
printf 'MZ-SNP' > "${IPXE_LIB}/snponly.efi"
"${XS}" ipxe >/dev/null 2>&1
# missing required loader
rm -f "${IPXE_LIB}/undionly.kpxe"
"${XS}" ipxe >/dev/null 2>"${T}/err"; R=$?
check "missing undionly.kpxe is refused"      '[ ${R} -eq 1 ] && grep -q "undionly.kpxe" "${T}/err"'
printf 'KPXE-UNDI' > "${IPXE_LIB}/undionly.kpxe"

echo "== HTTP server"
PORT=18099
"${PYTHON}" "${SCRIPTS}/pxe-http-server.py" --host 127.0.0.1 --port "${PORT}" --root "${PXE}" >"${T}/http.log" 2>&1 &
HTTP_PID=$!
for i in 1 2 3 4 5 6 7 8 9 10
do
  curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1 && break
  sleep 0.1
done
check "HTTP health endpoint"                  'curl -fsS "http://127.0.0.1:'"${PORT}"'/health" | grep -q "RetroNAS PXE HTTP"'
check "HTTP serves iPXE menu"                 'curl -fsS "http://127.0.0.1:'"${PORT}"'/ipxe/menu.ipxe" | grep -q "RetroNAS iPXE Boot Menu"'
check "HTTP serves a floppy image"            'curl -fsS -o "${T}/dl.img" "http://127.0.0.1:'"${PORT}"'/floppies/freedos.img" && [ "$(stat -c %s "${T}/dl.img")" -eq 1474560 ]'
check "HTTP Range request"                    'curl -fsS -D "${T}/range.hdr" -o "${T}/range.bin" -H "Range: bytes=0-1" "http://127.0.0.1:'"${PORT}"'/floppies/freedos.img" && grep -q "206" "${T}/range.hdr" && [ "$(stat -c %s "${T}/range.bin")" -eq 2 ]'
check "HTTP rejects parent path"              '! curl -fsS "http://127.0.0.1:'"${PORT}"'/../pxe-http-server.py" >/dev/null 2>&1'
check "HTTP hides directory listings"         '! curl -fsS "http://127.0.0.1:'"${PORT}"'/floppies/" >/dev/null 2>&1'
kill "${HTTP_PID}" 2>/dev/null || true
HTTP_PID=""

echo "== coexistence with FreeDOS and netboot.xyz files"
# drop stand-in extras next to the new ones and rebuild
mkdir -p "${PXE}/netboot.xyz"
printf 'KPXE' > "${PXE}/netboot.xyz/netboot.xyz.kpxe"
printf 'MZ-NBX' > "${PXE}/netboot.xyz/netboot.xyz.efi"
printf 'FREEDOS' > "${PXE}/images/freedos-1.4-boot.img"
echo floppy > "${PXE}/images/freedos-1.4-boot.img.opts"
"${XS}" plop >/dev/null 2>&1
"${RB}" -d "${PXE}" >/dev/null 2>&1
check "FreeDOS memdisk entry still generated" 'grep -q "INITRD images/freedos-1.4-boot.img" "${CFG}"'
check "netboot.xyz BIOS entry still generated" 'grep -A3 "^LABEL netbootxyz$" "${CFG}" | grep -q "^  PXE netboot.xyz/netboot.xyz.kpxe$"'
check "PLOP entry coexists"                   'grep -q "^LABEL plop$" "${CFG}"'
check "iPXE entry coexists"                   'grep -q "^LABEL ipxe$" "${CFG}"'
check "floppy entries coexist"                'grep -q "^LABEL flp_freedos$" "${CFG}"'
check "netboot.xyz UEFI drop-in still written" '[ -f "${DNS}/retronas-pxe.netbootxyz.conf" ]'
check "iPXE drop-in still written"            '[ -f "${IPXECONF}" ]'
check "status still reports original missing/installed lines" '"${XS}" status | grep -q "^installed: images/freedos-1.4-boot.img$"'
check "status reports PLOP extra"             '"${XS}" status | grep -q "^extra installed: plop/plpbt.bin$"'
check "status reports iPXE extra"             '"${XS}" status | grep -q "^extra installed: ipxe/undionly.kpxe$"'

echo "== remove iPXE leaves the rest"
"${XS}" remove-ipxe >/dev/null 2>&1; R=$?
check "remove-ipxe succeeds"                  '[ ${R} -eq 0 ] && [ ! -e "${PXE}/ipxe/undionly.kpxe" ]'
check "remove-ipxe drops BIOS entries"        '! grep -q "^LABEL ipxe" "${CFG}"'
check "remove-ipxe drops dnsmasq drop-in"     '[ ! -e "${IPXECONF}" ]'
check "remove-ipxe leaves PLOP and floppies"  'grep -q "^LABEL plop$" "${CFG}" && grep -q "^LABEL flp_freedos$" "${CFG}"'
check "remove-ipxe leaves netboot.xyz"        'grep -q "^LABEL netbootxyz$" "${CFG}"'

echo "== dry run with extras"
DBEFORE="$(md5sum "${CFG}")"
OUT="$("${RB}" -n -d "${PXE}" 2>&1)"
check "-n shows PLOP label"                   'echo "${OUT}" | grep -q "^LABEL plop$"'
check "-n writes nothing"                     '[ "$(md5sum "${CFG}")" = "${DBEFORE}" ]'

echo "== existing PXE tests still pass"
# the helpers honour PXE_DIR / DNSMASQ_D from the environment, clear them so the
# original PXE tests run against their own temporary tree
unset PXE_DIR DNSMASQ_D RN_PXE_NO_RESTART PXE_HTTP_PORT IPXE_LIB \
      PLOP_URL PLOP_ZIP_SHA256 PLOP_BIN_SHA256 PLOP_PCMCIA_BIN_SHA256 \
      PLOP_USB4K_SHA256 PLOP_IMG_SHA256 PLOP_PCMCIA_IMG_SHA256
MENU_OUT="$("${HERE}/test-pxe-menu.sh" 2>&1)"; R=$?
echo "${MENU_OUT}" | tail -n 3
if [ ${R} -ne 0 ]
then
  echo "${MENU_OUT}"
fi
check "test-pxe-menu.sh passes"               '[ ${R} -eq 0 ]'

echo
echo "passed: ${PASS}  failed: ${FAIL}"
[ "${FAIL}" -eq 0 ]
