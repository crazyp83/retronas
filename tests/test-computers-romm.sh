#!/bin/bash
#
# Offline tests for computer-system RomM import and the RetroNAS flattener.
# Uses tiny synthetic files. No live server, RomM, or network DAT download.
#
#   bash tests/test-computers-romm.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
PYTHON="${PYTHON:-python3}"
FLATTEN="${REPO}/scripts/flatten_romdir.py"
IMPORT="${REPO}/scripts/computers_import.py"
MAP="${REPO}/config/computers-folder-map.yml"
SYSTEMS="${REPO}/ansible/retronas_systems.yml"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

echo "== repo wiring"
check "flatten helper exists" 'test -f "${FLATTEN}"'
check "import helper exists" 'test -f "${IMPORT}"'
check "mapping file exists" 'test -f "${MAP}"'
check "install.json has index 171 computers-romm" \
  'grep -q "\"index\": \"171\"" "${REPO}/config/menu/install.json" && grep -q "computers-romm" "${REPO}/config/menu/install.json"'
check "computers_romm menu is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/computers_romm.json"'
check "docs mark custom platforms" \
  'grep -q "Custom platform" "${REPO}/doc/computers_romm.md" && grep -q "winnt" "${REPO}/doc/computers_romm.md" && grep -q "macosx" "${REPO}/doc/computers_romm.md" && grep -q "network-os" "${REPO}/doc/computers_romm.md"'
check "romm installer no longer downloads the third-party flattener" \
  '! grep -q "minorOffense/romdirflattener" "${REPO}/ansible/install_romm_cifs.yml"'
check "systems map has the new computer entries" \
  '"${PYTHON}" -c "
import pathlib
text = pathlib.Path(\"${SYSTEMS}\").read_text()
for needle in [
    \"src: microsoft/windows/windowsnt\",
    \"romm: winnt\",
    \"src: apple/macosx\",
    \"romm: macosx\",
    \"src: platform/network-os\",
    \"romm: network-os\",
    \"pretty_name: Apple Macintosh IIcx\",
]:
    assert needle in text, needle
"'
check "Mac model folders now map to the native mac slug" \
  '"${PYTHON}" -c "
import pathlib, re
text = pathlib.Path(\"${SYSTEMS}\").read_text()
for pretty in [
    \"Apple Macintosh IIcx\",
    \"Apple Macintosh LC\",
    \"Apple Macintosh SE 30\",
    \"Apple Macintosh Quadra 800\",
]:
    block = text.split(\"pretty_name: \" + pretty)[0].rsplit(\"- src:\", 1)[-1]
    assert \"romm: mac\" in block, pretty
"'

echo "== flattener"
SRC="${T}/roms/microsoft/windows"
DEST="${T}/flat/win"
mkdir -p "${SRC}/windows3x" "${SRC}/GameA" "${SRC}/GameB" "${DEST}"
printf 'WINROOT' > "${SRC}/setup.iso"
printf 'W3X' > "${SRC}/windows3x/DISK1.IMG"
printf 'DOS-A' > "${SRC}/GameA/DISK1.IMG"
printf 'DOS-A2' > "${SRC}/GameA/DISK2.IMG"
printf 'DOS-B' > "${SRC}/GameB/DISK1.IMG"
printf 'IMA' > "${SRC}/boot.IMA"
printf 'VFD' > "${SRC}/rescue.VFD"
printf 'WOZ' > "${SRC}/track.woz"
printf 'DMG' > "${SRC}/mac.DMG"

"${PYTHON}" "${FLATTEN}" --systems-map "${SYSTEMS}" --dryrun "${SRC}" "${DEST}" > "${T}/dryrun.out"
check "dry-run writes nothing" 'test -z "$(find "${DEST}" -type f -print)"'
check "dry-run mentions uppercase IMG" 'grep -q "DISK1.IMG" "${T}/dryrun.out"'

"${PYTHON}" "${FLATTEN}" --systems-map "${SYSTEMS}" "${SRC}" "${DEST}" > "${T}/flatten.out"
check "uppercase extension is linked" 'test -f "${DEST}/boot.IMA" || test -f "${DEST}/GameA/DISK1.IMG"'
check "new computer format .IMA is accepted" 'find "${DEST}" -iname "boot.IMA" | grep -q .'
check "new computer format .VFD is accepted" 'find "${DEST}" -iname "rescue.VFD" | grep -q .'
check "new computer format .woz is accepted" 'find "${DEST}" -iname "track.woz" | grep -q .'
check "new computer format .DMG is accepted" 'find "${DEST}" -iname "mac.DMG" | grep -q .'
check "parent flatten skips child windows3x files" \
  '! find "${DEST}" -name "DISK1.IMG" | grep -q windows3x && ! grep -q "windows3x" "${T}/flatten.out"'
check "child windows3x file is not linked into win" \
  '"${PYTHON}" -c "
import pathlib
src = pathlib.Path(\"${SRC}/windows3x/DISK1.IMG\")
dest = pathlib.Path(\"${DEST}\")
for p in dest.rglob(\"*\"):
    if p.is_file() and p.stat().st_ino == src.stat().st_ino:
        raise SystemExit(1)
"'
check "multi-disk set stays in a game folder" \
  'test -f "${DEST}/GameA/DISK1.IMG" && test -f "${DEST}/GameA/DISK2.IMG"'
check "colliding DISK1.IMG from GameB is kept" \
  'test -f "${DEST}/GameB/DISK1.IMG"'
check "colliding files are distinct hardlinks" \
  '"${PYTHON}" -c "
from pathlib import Path
a = Path(\"${DEST}/GameA/DISK1.IMG\")
b = Path(\"${DEST}/GameB/DISK1.IMG\")
assert a.is_file() and b.is_file()
assert a.read_bytes() == b\"DOS-A\"
assert b.read_bytes() == b\"DOS-B\"
"'

BEFORE="$(find "${DEST}" -type f | wc -l)"
"${PYTHON}" "${FLATTEN}" --systems-map "${SYSTEMS}" "${SRC}" "${DEST}" > "${T}/flatten2.out"
AFTER="$(find "${DEST}" -type f | wc -l)"
check "flattener is idempotent" 'test "${BEFORE}" -eq "${AFTER}"'

# Child system flatten still works on its own.
DEST3X="${T}/flat/win3x"
mkdir -p "${DEST3X}"
"${PYTHON}" "${FLATTEN}" --systems-map "${SYSTEMS}" "${SRC}/windows3x" "${DEST3X}" >/dev/null
check "child system flatten links uppercase DISK1.IMG" 'test -f "${DEST3X}/DISK1.IMG"'

# Cross-filesystem hardlink refusal.
if [ -d /dev/shm ] && [ "$(stat -c %d "${T}")" != "$(stat -c %d /dev/shm)" ]
then
  XSRC="${T}/xsrc"
  XDEST="/dev/shm/retronas-flatten-$$"
  mkdir -p "${XSRC}" "${XDEST}"
  printf 'XDEV' > "${XSRC}/only.img"
  if "${PYTHON}" "${FLATTEN}" "${XSRC}" "${XDEST}" > "${T}/xdev.out" 2> "${T}/xdev.err"
  then
    fail "cross-filesystem flatten should fail"
  else
    ok "cross-filesystem flatten fails without copying"
  fi
  check "cross-filesystem error says it is not copying" \
    'grep -qi "not copying" "${T}/xdev.err" || grep -qi "not copying" "${T}/xdev.out"'
  check "cross-filesystem dest has no copied file" 'test ! -f "${XDEST}/only.img"'
  rm -rf "${XDEST}"
else
  skip "cross-filesystem flatten (need a second filesystem)"
fi

echo "== computers import"
RN="${T}/data"
mkdir -p "${RN}/Computers/MS-DOS/Doom" "${RN}/Computers/Windows 3.1" \
         "${RN}/Computers/Classic Mac OS" "${RN}/roms/microsoft/dos" \
         "${RN}/roms/microsoft/windows/windows3x" "${RN}/roms/apple/macintosh"
printf 'DOOM1' > "${RN}/Computers/MS-DOS/Doom/DISK1.IMG"
printf 'DOOM2' > "${RN}/Computers/MS-DOS/Doom/DISK2.IMG"
printf 'W31' > "${RN}/Computers/Windows 3.1/setup.IMA"
printf 'MAC' > "${RN}/Computers/Classic Mac OS/system.dmg"
CSV="${T}/import.csv"

"${PYTHON}" "${IMPORT}" --retronas-path "${RN}" --source "${RN}/Computers" \
  --map "${MAP}" --roms "${RN}/roms" --csv "${CSV}" > "${T}/import-dry.out"
check "import defaults to dry-run" 'grep -q "DRY-RUN" "${T}/import-dry.out"'
check "dry-run does not create dest files" \
  'test ! -f "${RN}/roms/microsoft/dos/Doom/DISK1.IMG"'
check "dry-run writes a CSV log" 'test -f "${CSV}" && grep -q "would hardlink" "${CSV}"'

"${PYTHON}" "${IMPORT}" --apply --retronas-path "${RN}" --source "${RN}/Computers" \
  --map "${MAP}" --roms "${RN}/roms" --csv "${T}/import-apply.csv" > "${T}/import-apply.out"
check "apply hardlinks DOS disks and keeps the set together" \
  'test -f "${RN}/roms/microsoft/dos/Doom/DISK1.IMG" && test -f "${RN}/roms/microsoft/dos/Doom/DISK2.IMG"'
check "apply hardlinks Windows 3.1 IMA" \
  'test -f "${RN}/roms/microsoft/windows/windows3x/setup.IMA"'
check "apply hardlinks Classic Mac dmg" \
  'test -f "${RN}/roms/apple/macintosh/system.dmg"'
check "source files remain after import" \
  'test -f "${RN}/Computers/MS-DOS/Doom/DISK1.IMG"'
check "imported files are hardlinks" \
  '"${PYTHON}" -c "
from pathlib import Path
src = Path(\"${RN}/Computers/MS-DOS/Doom/DISK1.IMG\")
dst = Path(\"${RN}/roms/microsoft/dos/Doom/DISK1.IMG\")
assert src.stat().st_ino == dst.stat().st_ino
"'

"${PYTHON}" "${IMPORT}" --apply --retronas-path "${RN}" --source "${RN}/Computers" \
  --map "${MAP}" --roms "${RN}/roms" --csv "${T}/import-apply2.csv" >/dev/null
check "import apply is idempotent" \
  'grep -q "already linked" "${T}/import-apply2.csv"'

echo
echo "Passed: ${PASS}  Failed: ${FAIL}  Skipped: ${SKIP}"
test "${FAIL}" -eq 0
