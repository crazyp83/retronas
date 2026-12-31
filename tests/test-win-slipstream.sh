#!/bin/bash
#
# Offline tests for RetroNAS Windows 2000/XP disc slipstream.
# Uses small synthetic ISO trees. No Microsoft files, Wine, or network.
#
#   PYTHON=python3 tests/test-win-slipstream.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../ansible/install_legacy_winupdate.yml" ]; then
  REPO="$(cd "${HERE}/.." && pwd)"
else
  REPO="$(cd "${HERE}/../../.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_legacy_winupdate"
PYTHON="${PYTHON:-python3}"

T="$(mktemp -d)"
cleanup() { rm -rf "${T}"; }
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
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "slipstream.py renders" 'render "${TPL}/slipstream.py.j2" "${T}/slipstream.py"'
check "slipstream compiles" '"${PYTHON}" -m py_compile "${T}/slipstream.py"'
SLIP() { "${PYTHON}" "${T}/slipstream.py" "$@"; }

mkdir -p "${T}/stub"
cat > "${T}/stub/wine" <<'PY'
#!/usr/bin/env python3
import os, re, sys

mode = os.environ.get("SLIP_STUB_WINE_MODE", "ok")
if mode == "fail":
    sys.stderr.write("stub wine failed on purpose\n")
    sys.stderr.write("ProductKey=AAAAA-BBBBB-CCCCC-DDDDD-EEEEE\n")
    sys.stderr.write("see UNATTEND.TXT for setup answers\n")
    sys.exit(7)

tree = None
sp_name = ""
for arg in sys.argv[1:]:
    if arg.lower().startswith("/integrate:"):
        tree = arg.split(":", 1)[1]
    elif not sp_name and not arg.lower().startswith("/integrate:") and not arg.startswith("-"):
        sp_name = os.path.basename(arg)
if mode == "noop" or not tree:
    sys.exit(0)

level = 0
match = re.search(r"SP([0-9])", sp_name, re.I)
if match:
    level = int(match.group(1))
i386 = os.path.join(tree, "I386")
dos = os.path.join(i386, "DOSNET.INF")
if os.path.isfile(dos):
    text = open(dos, "r").read()
    text = re.sub(r"(ServicePack\s*=\s*)[0-9.]+", r"\g<1>%d.0" % level, text, count=1, flags=re.I)
    open(dos, "w").write(text)
if os.path.isfile(os.path.join(tree, "WIN51IP")):
    open(os.path.join(tree, "win51ip.SP%d" % level), "w").write("sp")
if os.path.isfile(os.path.join(tree, "CDROM_IP.5")) or os.path.isfile(os.path.join(tree, "CDROM_IS.5")):
    marker = "CDROM_SP.TST" if level == 1 else "CDROMSP%d.TST" % level
    open(os.path.join(tree, marker), "w").write("")
sys.exit(0)
PY
chmod +x "${T}/stub/wine"
PATH="${T}/stub:${PATH}"

if ! command -v xorriso >/dev/null 2>&1; then
  skip "xorriso not installed"
  echo
  echo "WIN-SLIPSTREAM TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
  [ "${FAIL}" -eq 0 ]
  exit $?
fi

make_tree() {
  local dest="$1" kind="$2" sp="$3" label="$4"
  mkdir -p "${dest}/I386" "${dest}/BOOTIMG"
  printf 'marker' > "${dest}/WIN51"
  printf 'hyphen-keep' > "${dest}/CYCLAD-Z.IN_"
  printf '\0\0\0\0' > "${dest}/BOOTIMG/BOOT.BIN"
  # pad boot image to 2048 bytes
  dd if=/dev/zero of="${dest}/BOOTIMG/BOOT.BIN" bs=2048 count=1 status=none
  cat > "${dest}/I386/DOSNET.INF" <<EOF
[Version]
ServicePack = ${sp}.0
[Files]
d1,ntoskrnl.exe
EOF
  cat > "${dest}/I386/TXTSETUP.SIF" <<'EOF'
[SourceDisksFiles]
ntoskrnl.exe = 1,,,,,,,4,0,0
[HardwareIdsDatabase]
PCI\VEN_8086 = "pciide"
[SCSI.Load]
pciide = pciide.sys,4
[SCSI]
pciide = "IDE CD-ROM"
EOF
  case "${kind}" in
    winxp)
      printf 'p' > "${dest}/WIN51IP"
      ;;
    win2000)
      rm -f "${dest}/WIN51"
      printf '5' > "${dest}/CDROM_IP.5"
      ;;
    win2003)
      printf 's' > "${dest}/WIN51IS"
      ;;
    x64)
      printf 'p' > "${dest}/WIN51IP"
      mkdir -p "${dest}/AMD64"
      printf 'x' > "${dest}/AMD64/NTOSKRNL.EXE"
      ;;
  esac
  if [ "${sp}" != "0" ] && [ "${kind}" = "winxp" ]; then
    printf 'sp' > "${dest}/win51ip.SP${sp}"
  fi
}

make_iso() {
  local tree="$1" iso="$2" label="$3"
  xorriso -as mkisofs -iso-level 2 -N -d --norock -relaxed-filenames \
    -V "${label}" -b BOOTIMG/BOOT.BIN -no-emul-boot -boot-load-size 4 \
    -o "${iso}" "${tree}" >/dev/null 2>"${T}/xorriso.err"
}

echo "== synthetic discs"
make_tree "${T}/xp-rtm" winxp 0 WXPVOL_EN
make_iso "${T}/xp-rtm" "${T}/xp-rtm.iso" WXPVOL_EN
make_tree "${T}/xp-sp3" winxp 3 WXPVOL_EN
make_iso "${T}/xp-sp3" "${T}/xp-sp3.iso" WXPVOL_EN
make_tree "${T}/w2k" win2000 0 W2PFPP_EN
make_iso "${T}/w2k" "${T}/w2k.iso" W2PFPP_EN
make_tree "${T}/x64" x64 0 WXPX64_EN
make_iso "${T}/x64" "${T}/x64.iso" WXPX64_EN
make_tree "${T}/xp-de" winxp 0 WXPVOL_DE
make_iso "${T}/xp-de" "${T}/xp-de.iso" WXPVOL_DE

ORIG_SHA="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${T}/xp-rtm.iso")"

echo "== disc detection and refusals"
check "identify XP RTM professional English" \
  'SLIP identify "${T}/xp-rtm.iso" | grep -q "OS: winxp" && SLIP identify "${T}/xp-rtm.iso" | grep -q "Edition: professional" && SLIP identify "${T}/xp-rtm.iso" | grep -q "Language: en" && SLIP identify "${T}/xp-rtm.iso" | grep -q "Service pack: 0" && SLIP identify "${T}/xp-rtm.iso" | grep -q "Architecture: x86"'
check "identify Windows 2000" \
  'SLIP identify "${T}/w2k.iso" | grep -q "OS: win2000" && SLIP identify "${T}/w2k.iso" | grep -q "Supported: yes"'
check "refuse x64 with a plain reason" \
  'SLIP identify "${T}/x64.iso" >"${T}/x64.out" 2>"${T}/x64.err"; grep -q "Architecture: x64" "${T}/x64.out" && grep -q "64-bit" "${T}/x64.out"'
check "refuse already at that service pack" \
  'printf dummy > "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" && ! SLIP build "${T}/xp-sp3.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --out "${T}/out-sp3.iso" --dry-run >"${T}/already.out" 2>"${T}/already.err" && grep -q "already at service pack" "${T}/already.err"'
check "refuse language mismatch" \
  'printf dummy > "${T}/WindowsXP-KB936929-SP3-x86-DEU.exe" && ! SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-DEU.exe" --out "${T}/out-lang.iso" --dry-run >"${T}/lang.out" 2>"${T}/lang.err" && grep -qi "language" "${T}/lang.err"'
check "unsafe path with .. is refused" \
  '! SLIP identify "${T}/../xp-rtm.iso" >"${T}/dot.out" 2>"${T}/dot.err" && grep -qi "must not contain" "${T}/dot.err"'
check "unsafe path with shell characters is refused" \
  '! SLIP identify "${T}/xp-rtm.iso;id" >"${T}/meta.out" 2>"${T}/meta.err" && grep -qi "shell characters" "${T}/meta.err"'

echo "== unattend is detected and not printed"
mkdir -p "${T}/unattend-tree"
make_tree "${T}/unattend-tree" winxp 0 WXPVOL_EN
cat > "${T}/unattend-tree/WINNT.SIF" <<'EOF'
[UserData]
ProductKey=AAAAA-BBBBB-CCCCC-DDDDD-EEEEE
[Unattended]
UnattendMode=GuiAttended
EOF
make_iso "${T}/unattend-tree" "${T}/unattend.iso" WXPVOL_EN
check "identify reports an answer file without printing contents or a key" \
  'SLIP identify "${T}/unattend.iso" >"${T}/un.out" && grep -q "Answer file (WINNT.SIF or root UNATTEND): yes" "${T}/un.out" && grep -q "Unattend contents are not shown" "${T}/un.out" && ! grep -q "AAAAA-BBBBB" "${T}/un.out" && ! grep -q "ProductKey" "${T}/un.out" && ! grep -q "GuiAttended" "${T}/un.out"'
mkdir -p "${T}/template-tree"
make_tree "${T}/template-tree" winxp 0 WXPVOL_EN
printf 'stock template\n' > "${T}/template-tree/I386/UNATTEND.TXT"
make_iso "${T}/template-tree" "${T}/template.iso" WXPVOL_EN
check "identify names the stock unattend template and does not print it" \
  'SLIP identify "${T}/template.iso" >"${T}/tpl.out" && grep -q "Stock unattend template (I386/UNATTEND.TXT): yes" "${T}/tpl.out" && grep -q "stock disc often includes" "${T}/tpl.out" && ! grep -q "stock template" "${T}/tpl.out"'

echo "== driver insertion into sample SIF/INF"
mkdir -p "${T}/oem"
cat > "${T}/oem/txtsetup.oem" <<'EOF'
[Disks]
d1 = "AHCI", ahci.sys, \

[Defaults]
scsi = ahcix86

[SCSI]
ahcix86 = "Synthetic AHCI"

[Files.scsi.ahcix86]
driver = d1, ahcix86.sys, ahcix86
inf = d1, ahcix86.inf
inf = d1, txtsetup.oem

[HardwareIds.scsi.ahcix86]
id = "PCI\VEN_8086&DEV_2922", "ahcix86"
EOF
printf 'sys' > "${T}/oem/ahcix86.sys"
printf 'inf' > "${T}/oem/ahcix86.inf"
cp -a "${T}/xp-rtm" "${T}/insert-tree"
check "insert-driver updates TXTSETUP.SIF and DOSNET.INF" \
  'SLIP insert-driver "${T}/insert-tree" "${T}/oem" --service ahcix86 --description "Synthetic AHCI" && grep -q "ahcix86" "${T}/insert-tree/I386/TXTSETUP.SIF" && grep -q "PCI\\\\VEN_8086&DEV_2922" "${T}/insert-tree/I386/TXTSETUP.SIF" && grep -q "d1,ahcix86.sys" "${T}/insert-tree/I386/DOSNET.INF" && [ -f "${T}/insert-tree/I386/AHCIX86.SYS" ]'

echo "== dry run, low space, original unchanged, ISO names"
printf 'sp-bytes' > "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe"
check "dry run says what will happen and writes no ISO" \
  'SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --driver "${T}/oem" --out "${T}/dry.iso" --dry-run >"${T}/dry.out" && grep -q "DRY RUN" "${T}/dry.out" && grep -q "Original image stays unchanged" "${T}/dry.out" && grep -q "Will integrate service pack" "${T}/dry.out" && grep -q "Synthetic AHCI" "${T}/dry.out" && [ ! -f "${T}/dry.iso" ]'
check "low space is refused before work starts" \
  'SLIPSTREAM_FAKE_FREE_BYTES=1024 SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --out "${T}/low.iso" --dry-run >"${T}/low.out" 2>"${T}/low.err"; grep -q "Not enough free space" "${T}/low.err" && [ ! -f "${T}/low.iso" ]'
check "build keeps original unchanged and preserves ISO names" \
  'SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --driver "${T}/oem" --out "${T}/xp-out.iso" >"${T}/build.out" && [ -f "${T}/xp-out.iso" ] && grep -q "RESULT" "${T}/build.out" && grep -q "Wine service pack step has not yet been run" "${T}/build.out"'
AFTER_SHA="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${T}/xp-rtm.iso")"
check "original ISO SHA-256 is unchanged" '[ "${ORIG_SHA}" = "${AFTER_SHA}" ]'
check "rebuilt ISO keeps volume label, hyphen name, and WIN51" \
  'isoinfo -d -i "${T}/xp-out.iso" | grep -q "Volume id: WXPVOL_EN" && isoinfo -f -i "${T}/xp-out.iso" | grep -q "CYCLAD-Z.IN_" && isoinfo -f -i "${T}/xp-out.iso" | grep -q "/WIN51" && ! isoinfo -f -i "${T}/xp-out.iso" | grep -q "WIN51.;1" && isoinfo -f -i "${T}/xp-out.iso" | grep -qi "AHCIX86.SYS"'
check "output path cannot overwrite the original" \
  '! SLIP build "${T}/xp-rtm.iso" --out "${T}/xp-rtm.iso" >"${T}/same.out" 2>"${T}/same.err" && grep -qi "never overwritten" "${T}/same.err"'
check "dry run also refuses to overwrite the original" \
  '! SLIP build "${T}/xp-rtm.iso" --out "${T}/xp-rtm.iso" --dry-run >"${T}/same-dry.out" 2>"${T}/same-dry.err" && grep -qi "never overwritten" "${T}/same-dry.err" && [ ! -f "${T}/same-dry.iso" ]'

echo "== service pack identity, markers, and wine result"
make_tree "${T}/w2k-sp4" win2000 0 W2SFPP_EN
rm -f "${T}/w2k-sp4/CDROM_IP.5"
printf '5' > "${T}/w2k-sp4/CDROM_IS.5"
printf '5' > "${T}/w2k-sp4/CDROM_NT.5"
printf '' > "${T}/w2k-sp4/CDROMSP4.TST"
make_iso "${T}/w2k-sp4" "${T}/w2k-sp4.iso" W2SFPP_EN
check "Windows 2000 Server SP4 is read from CDROMSP4.TST" \
  'SLIP identify "${T}/w2k-sp4.iso" | grep -q "OS: win2000" && SLIP identify "${T}/w2k-sp4.iso" | grep -q "Edition: server" && SLIP identify "${T}/w2k-sp4.iso" | grep -q "Service pack: 4"'
printf dummy > "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe"
printf dummy > "${T}/WindowsServer2003-KB914961-SP2-x86-ENU.exe"
printf dummy > "${T}/Windows2000-KB891861-x86-ENU.exe"
printf dummy > "${T}/mystery-update.exe"
printf dummy > "${T}/W2KSP4_EN.EXE"
check "refuse an XP service pack on a Windows 2000 disc" \
  '! SLIP build "${T}/w2k.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --out "${T}/bad-os.iso" --dry-run >"${T}/bad-os.out" 2>"${T}/bad-os.err" && grep -q "Windows XP" "${T}/bad-os.err" && grep -q "Windows 2000" "${T}/bad-os.err"'
check "refuse a 2003 service pack on an XP disc" \
  '! SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsServer2003-KB914961-SP2-x86-ENU.exe" --out "${T}/bad-2003.iso" --dry-run >"${T}/bad-2003.out" 2>"${T}/bad-2003.err" && grep -q "Windows Server 2003" "${T}/bad-2003.err" && grep -q "Windows XP" "${T}/bad-2003.err"'
check "refuse a service pack whose Windows version cannot be identified" \
  '! SLIP build "${T}/xp-rtm.iso" --sp "${T}/mystery-update.exe" --out "${T}/bad-id.iso" --dry-run >"${T}/bad-id.out" 2>"${T}/bad-id.err" && grep -qi "Could not tell which Windows version" "${T}/bad-id.err"'
check "refuse the Windows 2000 Update Rollup as a service pack" \
  '! SLIP build "${T}/w2k.iso" --sp "${T}/Windows2000-KB891861-x86-ENU.exe" --out "${T}/bad-urp.iso" --dry-run >"${T}/bad-urp.out" 2>"${T}/bad-urp.err" && grep -qi "not a service pack" "${T}/bad-urp.err"'
check "refuse SP4 again when the 2000 disc marker already says SP4" \
  '! SLIP build "${T}/w2k-sp4.iso" --sp "${T}/W2KSP4_EN.EXE" --out "${T}/already-2k.iso" --dry-run >"${T}/already-2k.out" 2>"${T}/already-2k.err" && grep -q "already at service pack 4" "${T}/already-2k.err"'
check "build fails if Wine returns success but the service pack level did not change" \
  '! SLIP_STUB_WINE_MODE=noop SLIP build "${T}/xp-rtm.iso" --sp "${T}/WindowsXP-KB936929-SP3-x86-ENU.exe" --out "${T}/noop.iso" >"${T}/noop.out" 2>"${T}/noop.err" && grep -q "still at service pack" "${T}/noop.err" && [ ! -f "${T}/noop.iso" ]'

echo "== driver name, description, and known zip hash"
mkdir -p "${T}/floppy_i386"
cat > "${T}/floppy_i386/txtsetup.oem" <<'EOF'
[Defaults]
scsi = AHCINT
[scsi]
AHCINT = "AHCINT SATA AHCI Storage Controller (ages2001)", AHCINT
[Files.scsi.AHCINT]
driver = d1, ahcint.sys, AHCINT
[HardwareIds.scsi.AHCINT]
id = "PCI\CC_010601", "AHCINT"
EOF
printf 'sys' > "${T}/floppy_i386/ahcint.sys"
printf 'wrong-zip' > "${T}/AHCINT-v1.8.zip"
check "plan shows the driver name rather than floppy_i386" \
  'SLIP build "${T}/xp-rtm.iso" --driver "${T}/floppy_i386" --out "${T}/name.iso" --dry-run >"${T}/name.out" && grep -q "AHCINT SATA AHCI Storage Controller (ages2001)" "${T}/name.out" && ! grep -q "floppy_i386" "${T}/name.out"'
check "insert-driver keeps the quoted driver description" \
  'cp -a "${T}/xp-rtm" "${T}/ahci-tree" && SLIP insert-driver "${T}/ahci-tree" "${T}/floppy_i386" && grep -q "ahcint = \"AHCINT SATA AHCI Storage Controller (ages2001)\"" "${T}/ahci-tree/I386/TXTSETUP.SIF" && ! grep -q "ages2001), AHCINT" "${T}/ahci-tree/I386/TXTSETUP.SIF"'
check "known driver zip hash mismatch warns and does not block" \
  'SLIP build "${T}/xp-rtm.iso" --driver "${T}/floppy_i386" --out "${T}/hash.iso" --dry-run >"${T}/hash.out" 2>"${T}/hash.err" && grep -q "does not match the recorded SHA-256" "${T}/hash.err" && grep -q "DRY RUN" "${T}/hash.out"'

echo "== tools status"
check "tools-status reports host architecture" \
  'SLIP tools-status | grep -q "host architecture"'
check "enable-tools dry-run does not install packages" \
  'SLIP enable-tools --dry-run | grep -q "Dry run"'

echo
echo "WIN-SLIPSTREAM TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
