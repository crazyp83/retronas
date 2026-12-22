#!/bin/bash
#
# Test of the PXE boot templates in a temporary directory: renders pxe-rebuild-menu.sh, the pxelinux
# menu and the dnsmasq proxyDHCP config, then runs the menu rebuild against dummy images.
#
# Needs python3 with jinja2 (the ansible virtualenv has it). Optionally set DNSMASQ_BIN to a dnsmasq
# binary to also check the proxyDHCP config with "dnsmasq --test".
#
#   PYTHON=/path/to/python3 DNSMASQ_BIN=/usr/sbin/dnsmasq scripts/maint/tests/test-pxe-menu.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_pxe"
PYTHON="${PYTHON:-python3}"
DNSMASQ_BIN="${DNSMASQ_BIN:-}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

PXE="${T}/data/pxe"
mkdir -p "${PXE}/images/dos" "${PXE}/images/tools" "${PXE}/pxelinux.cfg"

render() {
  "${PYTHON}" - "$1" "$2" "$(dirname "${PXE}")" "${PXE}" <<'PY2'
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

echo
echo "passed: ${PASS}  failed: ${FAIL}"
[ "${FAIL}" -eq 0 ]
