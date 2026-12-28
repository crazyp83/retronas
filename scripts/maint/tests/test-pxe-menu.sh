#!/bin/bash
#
# Test of the PXE boot templates in a temporary directory: renders pxe-rebuild-menu.sh, the pxelinux
# menu and the dnsmasq proxyDHCP config, then runs the menu rebuild against dummy images.
#
# Also tests the optional extras (pxe-fetch-extras.sh: FreeDOS boot floppy, netboot.xyz) against local
# file:// mirrors, nothing is downloaded and nothing outside a temporary directory is touched.
#
# Needs python3 with jinja2 (the ansible virtualenv has it), curl, unzip and sha256sum. Optional:
#   DNSMASQ_BIN        a dnsmasq binary, also checks the proxyDHCP configs with "dnsmasq --test"
#   ANSIBLE_PLAYBOOK   ansible-playbook, also runs --syntax-check on install_pxe.yml
#
#   PYTHON=/path/to/python3 DNSMASQ_BIN=/usr/sbin/dnsmasq ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-pxe-menu.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_pxe"
PYTHON="${PYTHON:-python3}"
DNSMASQ_BIN="${DNSMASQ_BIN:-}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

PXE="${T}/data/pxe"
mkdir -p "${PXE}/images/dos" "${PXE}/images/tools" "${PXE}/pxelinux.cfg"
# Keep host LanDisc installs from leaking into the isolated PXE tree.
export LANDISC_PXE_ENV="${T}/no-landisc-pxe.env"
export LANDISC_COMPOSE="${T}/no-landisc-compose.yml"
export LANDISC_ENABLED=""
export LANDISC_HTTP_PORT=""

render() {
  "${PYTHON}" - "$1" "$2" "$(dirname "${3:-${PXE}}")" "${3:-${PXE}}" <<'PY2'
import sys, jinja2
src, dest, retronas_path, pxe_path = sys.argv[1:5]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
out = env.from_string(open(src).read()).render(
    retronas_path=retronas_path, pxe_path=pxe_path,
    retronas_user="retronas", retronas_group="retronas", pxe_network="192.168.1.0")
open(dest, "w").write(out)
PY2
}

echo "== render"
check "rebuild script renders"  'render "${TPL}/pxe-rebuild-menu.sh.j2" "${T}/rebuild.sh"'
check "boot menu renders"       'render "${TPL}/pxelinux.cfg/default.j2" "${PXE}/pxelinux.cfg/default"'
check "dnsmasq config renders"  'render "${TPL}/retronas-pxe.conf.j2" "${T}/retronas-pxe.conf"'
check "samba share renders"     'render "${TPL}/retronas_pxe.conf.j2" "${T}/retronas_pxe.smb"'
chmod +x "${T}/rebuild.sh"
check "rebuild script passes bash -n" 'bash -n "${T}/rebuild.sh"'

echo "== dnsmasq config"
check "proxy range"        'grep -q "^dhcp-range=192.168.1.0,proxy$" "${T}/retronas-pxe.conf"'
check "DNS port disabled"  'grep -q "^port=0$" "${T}/retronas-pxe.conf"'
check "BIOS boot file"     'grep -q "pxe-service=x86PC,.*,pxe/pxelinux.0$" "${T}/retronas-pxe.conf"'
check "UEFI boot file"     'grep -q "pxe-service=x86-64_EFI,.*,pxe/efi64/syslinux.efi$" "${T}/retronas-pxe.conf"'
check "no DHCP pool"       '! grep -E "^dhcp-range=.*[0-9],[0-9]+\." "${T}/retronas-pxe.conf"'
if [ -n "${DNSMASQ_BIN}" ] && [ -x "${DNSMASQ_BIN}" ]
then
  check "dnsmasq --test accepts the config" '"${DNSMASQ_BIN}" --test -C "${T}/retronas-pxe.conf" 2>&1 | grep -q "syntax check OK"'
else
  echo "  skip - dnsmasq --test (set DNSMASQ_BIN)"
fi

echo "== empty images folder"
OUT="$("${T}/rebuild.sh" -d "${PXE}" 2>&1)"
check "empty run reports 0 images"  '[ "${OUT}" = "PXE menu: 0 image(s) listed, 0 skipped (${PXE}/pxelinux.cfg/images.cfg)" ]'
check "images.cfg has no LABEL"     '! grep -q "^LABEL" "${PXE}/pxelinux.cfg/images.cfg"'

echo "== dummy images"
: > "${PXE}/images/freedos.img"
: > "${PXE}/images/win98boot.ima"
: > "${PXE}/images/dos/MSDOS622.IMG"
: > "${PXE}/images/tools/diag.iso"
: > "${PXE}/images/tools/diag-2.ISO"
: > "${PXE}/images/notes.txt"
: > "${PXE}/images/my disk.img"
echo "harddisk" > "${PXE}/images/dos/MSDOS622.IMG.opts"
echo "raw; rm -rf /" > "${PXE}/images/tools/diag-2.ISO.opts"
OUT="$("${T}/rebuild.sh" -d "${PXE}" 2>"${T}/err")"
CFG="${PXE}/pxelinux.cfg/images.cfg"
check "5 images listed"             '[ "${OUT}" = "PXE menu: 5 image(s) listed, 1 skipped (${CFG})" ]'
check "label count is 5"            '[ "$(grep -c "^LABEL " "${CFG}")" -eq 5 ]'
check "labels are unique"           '[ "$(grep "^LABEL " "${CFG}" | sort -u | wc -l)" -eq 5 ]'
check "floppy entry"                'grep -A3 "^LABEL img_freedos$" "${CFG}" | grep -q "INITRD images/freedos.img"'
check ".ima entry"                  'grep -q "INITRD images/win98boot.ima" "${CFG}"'
check "sub folder entry + label"    'grep -q "MENU LABEL dos/MSDOS622" "${CFG}" && grep -q "INITRD images/dos/MSDOS622.IMG" "${CFG}"'
check ".opts is appended"           'grep -A5 "^LABEL img_dos_MSDOS622$" "${CFG}" | grep -q "^  APPEND harddisk$"'
check "iso gets APPEND iso"         'grep -A5 "^LABEL img_tools_diag$" "${CFG}" | grep -q "^  APPEND iso$"'
check ".opts is sanitised"          'grep -q "^  APPEND iso raw rm -rf " "${CFG}" && ! grep -q "[;/]" <(grep "APPEND" "${CFG}")'
check "every entry uses memdisk"    '[ "$(grep -c "KERNEL memdisk" "${CFG}")" -eq 5 ]'
check "txt file ignored"            '! grep -q notes "${CFG}"'
check "name with space skipped"     'grep -q "SKIPPED.*my disk.img" "${T}/err" && ! grep -q "my disk" "${CFG}"'
check "no config tmp files left"    '[ "$(ls "${PXE}/pxelinux.cfg")" = "$(printf "default\nimages.cfg")" ]'

echo "== menu as a whole"
check "default includes images.cfg" 'grep -q "^INCLUDE pxelinux.cfg/images.cfg$" "${PXE}/pxelinux.cfg/default"'
check "default boots local first"   'grep -A4 "^LABEL local$" "${PXE}/pxelinux.cfg/default" | grep -q "LOCALBOOT 0"'
check "default has ONTIMEOUT local" 'grep -q "^ONTIMEOUT local$" "${PXE}/pxelinux.cfg/default"'
"${PYTHON}" - "${PXE}" <<'PY'
import sys, re, os
pxe = sys.argv[1]
text = open(pxe + "/pxelinux.cfg/default").read() + "\n" + open(pxe + "/pxelinux.cfg/images.cfg").read()
labels = re.findall(r"^LABEL (\S+)$", text, re.M)
initrds = re.findall(r"^\s+INITRD (\S+)$", text, re.M)
bad = [i for i in initrds if not os.path.isfile(pxe + "/" + i)]
ok = len(labels) == len(set(labels)) and not bad and "local" in labels
print("labels:", labels)
sys.exit(0 if ok else 1)
PY
check "unique labels, every INITRD exists" '[ $? -eq 0 ]'

echo "== dry run"
BEFORE="$(md5sum "${CFG}")"
: > "${PXE}/images/extra.img"
"${T}/rebuild.sh" -n -d "${PXE}" 2>/dev/null | grep -q "images/extra.img"; R=$?
check "-n shows the new image"      '[ ${R} -eq 0 ]'
check "-n writes nothing"           '[ "$(md5sum "${CFG}")" = "${BEFORE}" ]'

echo "== missing folder"
"${T}/rebuild.sh" -d "${T}/nothing" >/dev/null 2>&1; R=$?
check "missing images folder fails" '[ ${R} -eq 1 ]'

echo "== LanDisc iPXE chainload"
check "no LanDisc entry when LanDisc is not installed" '! grep -q landisc "${PXE}/ipxe/menu.ipxe" 2>/dev/null'
mkdir -p "${PXE}/ipxe"
printf 'KPXE' > "${PXE}/ipxe/undionly.kpxe"
printf 'LKRN' > "${PXE}/ipxe/ipxe.lkrn"
"${T}/rebuild.sh" -d "${PXE}" >/dev/null 2>&1
check "iPXE menu has no LanDisc item without LanDisc files" '! grep -q "item landisc" "${PXE}/ipxe/menu.ipxe"'
cat > "${T}/landisc-pxe.env" <<'EOF'
LANDISC_ENABLED=1
LANDISC_HTTP_PORT=8089
EOF
LANDISC_PXE_ENV="${T}/landisc-pxe.env" "${T}/rebuild.sh" -d "${PXE}" >/dev/null 2>&1
check "LanDisc iPXE item appears when pxe.env is present" 'grep -q "item landisc LanDisc network installers" "${PXE}/ipxe/menu.ipxe"'
check "LanDisc chainload uses HTTP boot/landisc.ipxe on 8089" 'grep -q "boot/landisc.ipxe" "${PXE}/ipxe/menu.ipxe" && grep -q ":8089/boot/landisc.ipxe" "${PXE}/ipxe/menu.ipxe"'
LANDISC_PXE_ENV="${T}/landisc-pxe.env" LANDISC_HTTP_PORT=8091 "${T}/rebuild.sh" -d "${PXE}" >/dev/null 2>&1
check "LanDisc chainload honours LANDISC_HTTP_PORT override" 'grep -q ":8091/boot/landisc.ipxe" "${PXE}/ipxe/menu.ipxe"'
rm -f "${T}/landisc-pxe.env"
: > "${T}/landisc-compose.yml"
LANDISC_COMPOSE="${T}/landisc-compose.yml" LANDISC_PXE_ENV="${T}/no-landisc-pxe.env" "${T}/rebuild.sh" -d "${PXE}" >/dev/null 2>&1
check "compose.yml alone also enables the LanDisc chainload" 'grep -q "item landisc" "${PXE}/ipxe/menu.ipxe"'
LANDISC_COMPOSE="${T}/no-landisc-compose.yml" LANDISC_PXE_ENV="${T}/no-landisc-pxe.env" "${T}/rebuild.sh" -d "${PXE}" >/dev/null 2>&1
check "removing LanDisc files drops the chainload" '! grep -q "item landisc" "${PXE}/ipxe/menu.ipxe"'
rm -f "${PXE}/ipxe/undionly.kpxe" "${PXE}/ipxe/ipxe.lkrn" "${PXE}/ipxe/menu.ipxe" "${PXE}/ipxe/autoexec.ipxe"


###############################################################################
# Extras: FreeDOS boot floppy and netboot.xyz
###############################################################################
REPO_ANS="${REPO}/ansible"

echo "== extras: static checks"
check "pxe.json is valid JSON"            '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/pxe.json"'
"${PYTHON}" - "${REPO}/config/menu/pxe.json" <<'PY'
import json, sys
items = json.load(open(sys.argv[1]))["menu"]["items"]
idx = [i["index"] for i in items]
extras = {i["title"]: i for i in items if i.get("command") == "pxe-fetch-extras"}
want = {
    "Install FreeDOS Boot Image": "freedos",
    "Refresh FreeDOS Boot Image": "freedos -f",
    "Install / Update netboot.xyz": "netbootxyz",
    "Remove netboot.xyz": "remove-netbootxyz",
}
ok = len(idx) == len(set(idx)) and all(extras.get(t, {}).get("args") == a and extras[t]["type"] == "script" for t, a in want.items())
sys.exit(0 if ok else 1)
PY
check "pxe.json: extras menu items, unique indexes" '[ $? -eq 0 ]'
check "install_pxe.yml installs the extras script" 'grep -q "name: \"pxe-fetch-extras.sh\"" "${REPO_ANS}/install_pxe.yml"'
check "install_pxe.yml installs curl and unzip"    'grep -qE "^      - curl$" "${REPO_ANS}/install_pxe.yml" && grep -qE "^      - unzip$" "${REPO_ANS}/install_pxe.yml"'
"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_pxe.yml is valid YAML"   '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO_ANS}/install_pxe.yml"'
else
  echo "  skip - YAML check (python yaml module missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_pxe.yml" '(cd "${REPO_ANS}" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_pxe.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
else
  echo "  skip - ansible-playbook --syntax-check (set ANSIBLE_PLAYBOOK)"
fi

echo "== extras: helper script"
X="${T}/x"
XPXE="${X}/data/pxe"
DNS="${X}/dnsmasq.d"
MIRROR="${X}/mirror"
mkdir -p "${XPXE}/images" "${XPXE}/pxelinux.cfg" "${DNS}" "${MIRROR}/fd" "${MIRROR}/nbx" "${X}/scripts"
check "extras script renders"   'render "${TPL}/pxe-fetch-extras.sh.j2" "${X}/scripts/pxe-fetch-extras.sh" "${XPXE}"'
check "rebuild script renders (extras tree)" 'render "${TPL}/pxe-rebuild-menu.sh.j2" "${X}/scripts/pxe-rebuild-menu.sh" "${XPXE}"'
chmod +x "${X}/scripts/"*.sh
check "extras script passes bash -n"   'bash -n "${X}/scripts/pxe-fetch-extras.sh"'
check "no unrendered jinja left"       '! grep -q "{{" "${X}/scripts/pxe-fetch-extras.sh" "${X}/scripts/pxe-rebuild-menu.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck (errors only)"     'shellcheck -S error "${X}/scripts/pxe-fetch-extras.sh" "${X}/scripts/pxe-rebuild-menu.sh"'
fi
XS="${X}/scripts/pxe-fetch-extras.sh"
export PXE_DIR="${XPXE}" DNSMASQ_D="${DNS}" RN_PXE_NO_RESTART=1
export LANDISC_PXE_ENV="${X}/no-landisc-pxe.env"
export LANDISC_COMPOSE="${X}/no-landisc-compose.yml"
export LANDISC_ENABLED=""
export LANDISC_HTTP_PORT=""
XCFG="${XPXE}/pxelinux.cfg/images.cfg"
"${XS}" bogus >/dev/null 2>&1; R=$?
check "unknown command exits 2"        '[ ${R} -eq 2 ]'
check "help works"                     '"${XS}" help | grep -q "freedos"'

# local mirrors: a FreeDOS-like zip (1.44 MB floppy with boot signature) and a netboot.xyz-like folder
"${PYTHON}" - "${MIRROR}" <<'PY'
import hashlib, os, sys, zipfile
m = sys.argv[1]
def floppy(tag, size=1474560, sig=True):
    b = bytearray(size)
    b[3:11] = tag.encode().ljust(8)
    if sig:
        b[510], b[511] = 0x55, 0xAA
    return bytes(b)
def mkzip(path, member, data):
    with zipfile.ZipFile(path, "w") as z:
        z.writestr(member, data)
    return hashlib.sha256(open(path, "rb").read()).hexdigest()
open(m + "/fd/sha", "w").write(mkzip(m + "/fd/fd.zip", "144m/x86BOOT.img", floppy("FDOSv1")))
open(m + "/fd/sha2", "w").write(mkzip(m + "/fd/fd2.zip", "144m/x86BOOT.img", floppy("FDOSv2")))
open(m + "/fd/sha-small", "w").write(mkzip(m + "/fd/small.zip", "144m/x86BOOT.img", floppy("S", size=720*1024)))
open(m + "/fd/sha-nosig", "w").write(mkzip(m + "/fd/nosig.zip", "144m/x86BOOT.img", floppy("N", sig=False)))
def nbx(ver, d, bad=False):
    os.makedirs(d, exist_ok=True)
    kpxe = b"KPXE-" + ver.encode() + b"\0" * 4096
    efi = b"MZ" + b"EFI-" + ver.encode() + b"\0" * 4096
    open(d + "/netboot.xyz.kpxe", "wb").write(kpxe)
    open(d + "/netboot.xyz.efi", "wb").write(efi)
    open(d + "/netboot.xyz.lkrn", "wb").write(b"unused")
    sums = open(d + "/netboot.xyz-sha256-checksums.txt", "w")
    sums.write("# netboot.xyz bootloaders generated (test)\n\n")
    for n, data in (("netboot.xyz.efi", efi), ("netboot.xyz.kpxe", kpxe), ("netboot.xyz-legacy.kpxe", b"other")):
        h = hashlib.sha256(data).hexdigest()
        if bad and n == "netboot.xyz.kpxe":
            h = "0" * 64
        sums.write("%s *%s\n" % (h, n))
    sums.close()
nbx("v1", m + "/nbx")
nbx("v2", m + "/nbx2")
nbx("v3", m + "/nbxbad", bad=True)
# not an EFI program: right checksum, wrong content
nbx("v4", m + "/nbxnomz")
efi = b"ELF-not-efi" + b"\0" * 100
open(m + "/nbxnomz/netboot.xyz.efi", "wb").write(efi)
txt = open(m + "/nbxnomz/netboot.xyz-sha256-checksums.txt").read().splitlines()
out = []
for l in txt:
    out.append(hashlib.sha256(efi).hexdigest() + " *netboot.xyz.efi" if l.endswith("*netboot.xyz.efi") else l)
open(m + "/nbxnomz/netboot.xyz-sha256-checksums.txt", "w").write("\n".join(out) + "\n")
PY

echo "== extras: FreeDOS"
export FREEDOS_URL="file://${MIRROR}/fd/fd.zip" FREEDOS_ZIP_SHA256="$(cat "${MIRROR}/fd/sha")"
IMGF="${XPXE}/images/freedos-1.4-boot.img"
OUT="$("${XS}" freedos 2>&1)"; R=$?
check "freedos install succeeds"          '[ ${R} -eq 0 ]'
check "freedos image installed, 1.44 MB"  '[ "$(stat -c %s "${IMGF}")" -eq 1474560 ]'
check "freedos image is the zip member"   'head -c 11 "${IMGF}" | tail -c 8 | grep -q FDOSv1'
check ".opts written with floppy"         '[ "$(cat "${IMGF}.opts")" = "floppy" ]'
check "freedos menu entry generated"      'grep -A5 "^LABEL img_freedos_1_4_boot$" "${XCFG}" | grep -q "INITRD images/freedos-1.4-boot.img"'
check "freedos entry uses memdisk+floppy" 'grep -A5 "^LABEL img_freedos_1_4_boot$" "${XCFG}" | grep -q "KERNEL memdisk" && grep -A5 "^LABEL img_freedos_1_4_boot$" "${XCFG}" | grep -q "^  APPEND floppy$"'
check "freedos run reports a menu rebuild" 'echo "${OUT}" | grep -q "^PXE menu: 1 image(s) listed"'
check "no temp files left in images"      '[ "$(ls "${XPXE}/images" | wc -l)" -eq 2 ]'
# the user customised the image and the options: a second run must not touch them
printf 'MINE' > "${IMGF}"
echo "harddisk" > "${IMGF}.opts"
OUT="$("${XS}" freedos 2>&1)"; R=$?
check "second run leaves the image alone" '[ ${R} -eq 0 ] && [ "$(cat "${IMGF}")" = "MINE" ] && echo "${OUT}" | grep -q "already there"'
export FREEDOS_URL="file://${MIRROR}/fd/fd2.zip" FREEDOS_ZIP_SHA256="$(cat "${MIRROR}/fd/sha2")"
"${XS}" freedos >/dev/null 2>&1
check "run without -f ignores a new download" '[ "$(cat "${IMGF}")" = "MINE" ]'
"${XS}" freedos -f >/dev/null 2>&1; R=$?
check "-f replaces the image"             '[ ${R} -eq 0 ] && head -c 11 "${IMGF}" | tail -c 8 | grep -q FDOSv2'
check "-f keeps the user's .opts file"    '[ "$(cat "${IMGF}.opts")" = "harddisk" ]'
check "freedos user .opts shows in menu"  'grep -A5 "^LABEL img_freedos_1_4_boot$" "${XCFG}" | grep -q "^  APPEND harddisk$"'
# failures install nothing
cp "${IMGF}" "${X}/img.keep"
export FREEDOS_URL="file://${MIRROR}/fd/fd.zip" FREEDOS_ZIP_SHA256="$(printf 0%.0s {1..64})"
"${XS}" freedos -f >/dev/null 2>"${X}/err"; R=$?
check "wrong SHA-256 is refused"          '[ ${R} -eq 1 ] && grep -q "SHA-256" "${X}/err" && cmp -s "${IMGF}" "${X}/img.keep"'
export FREEDOS_URL="file://${MIRROR}/fd/small.zip" FREEDOS_ZIP_SHA256="$(cat "${MIRROR}/fd/sha-small")"
"${XS}" freedos -f >/dev/null 2>"${X}/err"; R=$?
check "wrong image size is refused"       '[ ${R} -eq 1 ] && grep -q "wrong size" "${X}/err" && cmp -s "${IMGF}" "${X}/img.keep"'
export FREEDOS_URL="file://${MIRROR}/fd/nosig.zip" FREEDOS_ZIP_SHA256="$(cat "${MIRROR}/fd/sha-nosig")"
"${XS}" freedos -f >/dev/null 2>"${X}/err"; R=$?
check "image without boot signature is refused" '[ ${R} -eq 1 ] && grep -q "signature" "${X}/err" && cmp -s "${IMGF}" "${X}/img.keep"'
export FREEDOS_URL="file://${MIRROR}/fd/missing.zip"
"${XS}" freedos -f >/dev/null 2>"${X}/err"; R=$?
check "failed download is refused"        '[ ${R} -eq 1 ] && grep -q "download failed" "${X}/err" && cmp -s "${IMGF}" "${X}/img.keep"'
unset FREEDOS_URL FREEDOS_ZIP_SHA256
rm -f "${IMGF}" "${IMGF}.opts"
"${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" >/dev/null 2>&1
check "freedos entry gone when image removed" '! grep -q freedos "${XCFG}"'

echo "== extras: netboot.xyz absent"
NBXCONF="${DNS}/retronas-pxe.netbootxyz.conf"
OUT="$("${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" 2>&1)"
check "no netboot.xyz entry without files"   '! grep -qi "netboot" "${XCFG}"'
check "no netboot.xyz dnsmasq drop-in"       '[ ! -e "${NBXCONF}" ]'
check "no netboot.xyz output without files"  '! echo "${OUT}" | grep -qi netboot'
check "no separator in an empty menu"        '! grep -q "MENU SEPARATOR" "${XCFG}"'

echo "== extras: netboot.xyz install"
export NBX_BASE_URL="file://${MIRROR}/nbx"
OUT="$("${XS}" netbootxyz 2>&1)"; R=$?
NBXD="${XPXE}/netboot.xyz"
check "netbootxyz install succeeds"          '[ ${R} -eq 0 ]'
check "BIOS file installed"                  '[ -s "${NBXD}/netboot.xyz.kpxe" ] && grep -q "KPXE-v1" "${NBXD}/netboot.xyz.kpxe"'
check "UEFI file installed"                  '[ -s "${NBXD}/netboot.xyz.efi" ] && [ "$(head -c 2 "${NBXD}/netboot.xyz.efi")" = "MZ" ]'
check "files are world readable (tftp)"      '[ "$(stat -c %a "${NBXD}/netboot.xyz.kpxe")" = "644" ] && [ "$(stat -c %a "${NBXD}/netboot.xyz.efi")" = "644" ]'
check "other netboot.xyz files not fetched"  '[ "$(ls "${NBXD}" | wc -l)" -eq 2 ]'
check "BIOS menu entry (PXE keyword)"        'grep -A3 "^LABEL netbootxyz$" "${XCFG}" | grep -q "^  PXE netboot.xyz/netboot.xyz.kpxe$"'
check "BIOS menu entry has a label"          'grep -A3 "^LABEL netbootxyz$" "${XCFG}" | grep -q "^  MENU LABEL netboot.xyz"'
check "BIOS entry is listed after a separator" 'grep -q "^MENU SEPARATOR$" "${XCFG}"'
check "BIOS entry file exists below pxe dir" '[ -f "${XPXE}/$(grep "^  PXE " "${XCFG}" | cut -d" " -f4)" ]'
check "UEFI dnsmasq drop-in written"         '[ -f "${NBXCONF}" ]'
check "UEFI x64 pxe-service line"            'grep -q "^pxe-service=x86-64_EFI,\"netboot.xyz (UEFI x64)\",pxe/netboot.xyz/netboot.xyz.efi$" "${NBXCONF}"'
check "UEFI BC_EFI pxe-service line"         'grep -q "^pxe-service=BC_EFI,\"netboot.xyz (UEFI x64)\",pxe/netboot.xyz/netboot.xyz.efi$" "${NBXCONF}"'
check "UEFI boot file is below the TFTP root" '[ -f "$(dirname "${XPXE}")/pxe/netboot.xyz/netboot.xyz.efi" ]'
check "output mentions both entries"         'echo "${OUT}" | grep -q "BIOS entry added" && echo "${OUT}" | grep -q "UEFI x64 offered"'
check "no bogus BIOS entry without files in menu" '[ "$(grep -c "^LABEL netbootxyz$" "${XCFG}")" -eq 1 ]'
if [ -n "${DNSMASQ_BIN}" ] && [ -x "${DNSMASQ_BIN}" ]
then
  cat "${T}/retronas-pxe.conf" "${NBXCONF}" > "${X}/combined.conf"
  check "dnsmasq --test accepts config + netboot.xyz drop-in" '"${DNSMASQ_BIN}" --test -C "${X}/combined.conf" 2>&1 | grep -q "syntax check OK"'
fi
"${PYTHON}" - "${XPXE}" <<'PY'
import re, sys
cfg = open(sys.argv[1] + "/pxelinux.cfg/images.cfg").read()
labels = re.findall(r"^LABEL (\S+)$", cfg, re.M)
ok = len(labels) == len(set(labels))
for block in re.split(r"\n(?=LABEL )", cfg):
    if block.startswith("LABEL netbootxyz"):
        keys = [l.split()[0] for l in block.splitlines()[1:] if l.strip()]
        ok = ok and keys == ["MENU", "PXE"]
sys.exit(0 if ok else 1)
PY
check "netboot.xyz entry has only MENU LABEL + PXE lines" '[ $? -eq 0 ]'

echo "== extras: netboot.xyz update, bad downloads, dry run"
export NBX_BASE_URL="file://${MIRROR}/nbx2"
"${XS}" netbootxyz >/dev/null 2>&1; R=$?
check "update replaces both files"           '[ ${R} -eq 0 ] && grep -q "KPXE-v2" "${NBXD}/netboot.xyz.kpxe" && grep -q "EFI-v2" "${NBXD}/netboot.xyz.efi"'
check "update leaves a single entry"         '[ "$(grep -c "^LABEL netbootxyz$" "${XCFG}")" -eq 1 ] && [ "$(grep -c "^pxe-service=x86-64_EFI" "${NBXCONF}")" -eq 1 ]'
export NBX_BASE_URL="file://${MIRROR}/nbxbad"
"${XS}" netbootxyz >/dev/null 2>"${X}/err"; R=$?
check "checksum mismatch is refused, old files kept" '[ ${R} -eq 1 ] && grep -q "SHA-256" "${X}/err" && grep -q "KPXE-v2" "${NBXD}/netboot.xyz.kpxe" && grep -q "EFI-v2" "${NBXD}/netboot.xyz.efi"'
export NBX_BASE_URL="file://${MIRROR}/nbxnomz"
"${XS}" netbootxyz >/dev/null 2>"${X}/err"; R=$?
check "non-EFI file is refused, old files kept" '[ ${R} -eq 1 ] && grep -q "not an EFI program" "${X}/err" && grep -q "EFI-v2" "${NBXD}/netboot.xyz.efi"'
export NBX_BASE_URL="file://${MIRROR}/does-not-exist"
"${XS}" netbootxyz >/dev/null 2>"${X}/err"; R=$?
check "failed download is refused"           '[ ${R} -eq 1 ] && grep -q "download failed" "${X}/err"'
check "no .new files left behind"            '! ls "${NBXD}" | grep -q "\.new$"'
unset NBX_BASE_URL
DBEFORE="$(md5sum "${XCFG}" "${NBXCONF}")"
rm -f "${NBXD}/netboot.xyz.efi"
OUT="$("${X}/scripts/pxe-rebuild-menu.sh" -n -d "${XPXE}" 2>&1)"
check "-n shows the entry, would remove drop-in" 'echo "${OUT}" | grep -q "^LABEL netbootxyz$" && echo "${OUT}" | grep -q "would be removed"'
check "-n leaves entry and drop-in alone"    '[ "$(md5sum "${XCFG}" "${NBXCONF}")" = "${DBEFORE}" ]'

echo "== extras: netboot.xyz single files and removal"
OUT="$("${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" 2>&1)"
check "BIOS file only: BIOS entry stays"     'grep -q "^LABEL netbootxyz$" "${XCFG}"'
check "BIOS file only: UEFI drop-in removed" '[ ! -e "${NBXCONF}" ] && echo "${OUT}" | grep -q "removed"'
rm -f "${NBXD}/netboot.xyz.kpxe"
: > "${NBXD}/netboot.xyz.efi"
"${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" >/dev/null 2>&1
check "empty UEFI file is ignored"           '[ ! -e "${NBXCONF}" ] && ! grep -q netboot "${XCFG}"'
printf 'MZ-test' > "${NBXD}/netboot.xyz.efi"
OUT="$("${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" 2>&1)"
check "UEFI file only: drop-in, no BIOS entry" '[ -f "${NBXCONF}" ] && ! grep -q "^LABEL netbootxyz$" "${XCFG}"'
check "no entries, no separator"             '! grep -q "MENU SEPARATOR" "${XCFG}"'
export NBX_BASE_URL="file://${MIRROR}/nbx"
"${XS}" netbootxyz >/dev/null 2>&1
check "reinstall brings both back"           'grep -q "^LABEL netbootxyz$" "${XCFG}" && [ -f "${NBXCONF}" ]'
echo "keep me" > "${NBXD}/my-notes.txt"
"${XS}" remove-netbootxyz >/dev/null 2>&1; R=$?
check "remove deletes the files"             '[ ${R} -eq 0 ] && [ ! -e "${NBXD}/netboot.xyz.kpxe" ] && [ ! -e "${NBXD}/netboot.xyz.efi" ]'
check "remove keeps the user's own files"    '[ -f "${NBXD}/my-notes.txt" ]'
check "remove deletes menu entry + drop-in"  '! grep -q netboot "${XCFG}" && [ ! -e "${NBXCONF}" ]'
rm -f "${NBXD}/my-notes.txt"
"${XS}" netbootxyz >/dev/null 2>&1; "${XS}" remove-netbootxyz >/dev/null 2>&1
check "remove deletes the empty folder"      '[ ! -d "${NBXD}" ]'
OUT="$("${XS}" status)"
check "status lists everything as missing"   '[ "$(echo "${OUT}" | grep -c "^missing:")" -eq 3 ]'
unset NBX_BASE_URL PXE_DIR DNSMASQ_D RN_PXE_NO_RESTART LANDISC_PXE_ENV LANDISC_COMPOSE LANDISC_ENABLED LANDISC_HTTP_PORT

echo "== extras: install order and missing pieces"
"${X}/scripts/pxe-rebuild-menu.sh" -d "${XPXE}" >/dev/null 2>&1
rm -rf "${XPXE}/images"
PXE_DIR="${XPXE}" "${XS}" netbootxyz >/dev/null 2>"${X}/err"; R=$?
check "extras refuse to run before PXE is installed" '[ ${R} -eq 1 ] && grep -q "install PXE boot first" "${X}/err"'

echo
echo "passed: ${PASS}  failed: ${FAIL}"
[ "${FAIL}" -eq 0 ]
