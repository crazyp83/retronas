#!/bin/bash
#
# Offline tests for the Japanese retro disk bridge (PC-98, X68000, FM Towns).
# Renders templates, builds tiny synthetic images with no copyrighted data,
# checks conversion, Shift-JIS names, Gotek export, menu JSON, playbook YAML,
# and ansible --syntax-check. No root, loop mount, or real hardware required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-jp-disk-bridge.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_jp_disk_bridge"
PB="${REPO}/ansible/install_jp_disk_bridge.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
PC98="${RN_PATH}/pc98"
X68K="${RN_PATH}/x68000"
TOWNS="${RN_PATH}/fmtowns"
MOUNT="${RN_PATH}/jp-disk/mount"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${RN_ROOT}/doc" \
  "${PC98}/floppy" "${PC98}/hdd" "${PC98}/files" "${PC98}/gotek" "${PC98}/hfe" \
  "${X68K}/floppy" "${X68K}/hdd" "${TOWNS}/floppy" "${TOWNS}/cd" \
  "${MOUNT}" "${T}/etc/retronas" "${T}/etc/samba"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${PC98}" "${X68K}" "${TOWNS}" "${MOUNT}" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, root, rpath, pc98, x68k, towns, mount, extra = sys.argv[1:10]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    jp_disk_pc98_path=pc98,
    jp_disk_x68k_path=x68k,
    jp_disk_fmtowns_path=towns,
    jp_disk_mount_root=mount,
    jp_disk_guest=True,
    jp_disk_samba_cp932=True,
    jp_disk_ai_lookup=False,
    jp_disk_net_port=9876,
    jp_disk_serial_device="",
    jp_disk_serial_baud=9600,
)
if extra and extra != "{}":
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper CLI renders" \
  'render "${TPL}/retronas-jp-disk.j2" "${T}/retronas-jp-disk"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-jp-disk.sh.j2" "${T}/retronas-jp-disk.sh"'
check "config renders" \
  'render "${TPL}/jp-disk-bridge.conf.j2" "${T}/jp-disk-bridge.conf"'
check "PC-98 Samba share renders" \
  'render "${TPL}/retronas_jp_disk_pc98.conf.j2" "${T}/retronas_jp_disk_pc98.conf"'
check "X68000 Samba share renders" \
  'render "${TPL}/retronas_jp_disk_x68k.conf.j2" "${T}/retronas_jp_disk_x68k.conf"'
check "FM Towns Samba share renders" \
  'render "${TPL}/retronas_jp_disk_fmtowns.conf.j2" "${T}/retronas_jp_disk_fmtowns.conf"'
check "charset snippet renders" \
  'render "${TPL}/retronas_jp_disk_charset.conf.j2" "${T}/retronas_jp_disk_charset.conf"'
check "FF.CFG renders" \
  'render "${TPL}/jp-disk-FF.CFG.j2" "${RN_ROOT}/etc/jp-disk-FF.CFG"'
check "IMG.CFG renders" \
  'render "${TPL}/jp-disk-IMG.CFG.j2" "${RN_ROOT}/etc/jp-disk-IMG.CFG"'
check "README renders" \
  'render "${TPL}/README.txt.j2" "${PC98}/README.txt"'
check "doc template renders" \
  'render "${TPL}/jp_disk_bridge.md.j2" "${RN_ROOT}/doc/jp_disk_bridge.md"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-jp-disk" "${T}/retronas-jp-disk.sh" "${T}/jp-disk-bridge.conf" "${T}/retronas_jp_disk_pc98.conf" "${T}/retronas_jp_disk_charset.conf" "${RN_ROOT}/etc/jp-disk-IMG.CFG" "${PC98}/README.txt"'

chmod 0755 "${T}/retronas-jp-disk" "${T}/retronas-jp-disk.sh"
cp "${T}/jp-disk-bridge.conf" "${T}/etc/retronas/jp-disk-bridge.conf"
CLI=("${PYTHON}" "${T}/retronas-jp-disk")
export JP_DISK_CONF="${T}/etc/retronas/jp-disk-bridge.conf"
export JP_DISK_PATH="${RN_PATH}"
export JP_DISK_PC98_PATH="${PC98}"
export JP_DISK_X68K_PATH="${X68K}"
export JP_DISK_FMTOWNS_PATH="${TOWNS}"
export JP_DISK_MOUNT_ROOT="${MOUNT}"
export JP_DISK_RN_ROOT="${RN_ROOT}"
export JP_DISK_RN_PATH="${RN_PATH}"

echo "== syntax"
check "helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-jp-disk"'
check "wrapper bash -n" 'bash -n "${T}/retronas-jp-disk.sh"'
check "test script bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrapper" 'shellcheck -S error "${T}/retronas-jp-disk.sh"'
  check "shellcheck test script" 'shellcheck -S error -e SC2045 "$0"'
else
  skip "shellcheck not installed"
fi

echo "== samba / charset templates"
check "PC-98 share path" 'grep -q "^path = ${PC98}$" "${T}/retronas_jp_disk_pc98.conf"'
check "charset snippet uses CP932" 'grep -q "dos charset = CP932" "${T}/retronas_jp_disk_charset.conf"'
check "IMG.CFG has Japanese 2HD geometry" \
  'grep -q "\[::1261568\]" "${RN_ROOT}/etc/jp-disk-IMG.CFG" && grep -q "bps = 1024" "${RN_ROOT}/etc/jp-disk-IMG.CFG" && grep -q "rpm = 360" "${RN_ROOT}/etc/jp-disk-IMG.CFG"'
check "AI lookup default is off" 'grep -q "AI_LOOKUP=\"0\"" "${T}/jp-disk-bridge.conf"'

echo "== synthetic images"
if ! command -v mkfs.fat >/dev/null 2>&1 || ! command -v mcopy >/dev/null 2>&1
then
  fail "mtools and dosfstools are required for the image tests"
  echo
  echo "JP DISK BRIDGE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
  exit 1
fi

HDM="${PC98}/floppy/blank.hdm"
check "create blank PC-98 floppy" \
  '"${CLI[@]}" create pc98 --out "${HDM}" --label RETRONAS && [ -f "${HDM}" ] && [ "$(stat -c%s "${HDM}")" = "1261568" ]'

# Shift-JIS filename: テスト.TXT stored as CP932 on the FAT image.
SJIS_NAME="$("${PYTHON}" - <<'PY'
print("テスト.TXT".encode("cp932").decode("latin-1"))
PY
)"
printf 'hello-pc98\n' > "${T}/HELLO.TXT"
check "copy a file onto the FAT image" \
  'MTOOLS_SKIP_CHECK=1 mcopy -i "${HDM}" "${T}/HELLO.TXT" ::HELLO.TXT'
check "write a Shift-JIS directory entry" \
  '"${PYTHON}" - "${HDM}" <<'"'"'PY'"'"'
import sys
path = sys.argv[1]
data = bytearray(open(path, "rb").read())
# Root directory for this geometry: reserved 1, 2 FATs * 2 sectors, 1024-byte sectors.
root = (1 + 2 * 2) * 1024
name = "テスト".encode("cp932")
entry = bytearray(32)
entry[0:len(name)] = name
entry[8:11] = b"TXT"
entry[11] = 0x20
# reuse HELLO.TXT cluster/size from the existing entry if present
hello = None
for i in range(0, 192 * 32, 32):
    e = data[root + i:root + i + 32]
    if e[0:8] == b"HELLO   ":
        hello = e
        break
if hello is None:
    raise SystemExit("HELLO.TXT entry missing")
entry[26:32] = hello[26:32]
# place after the HELLO entry
placed = False
for i in range(0, 192 * 32, 32):
    e = data[root + i:root + i + 32]
    if e[0] in (0x00, 0xE5) and hello is not None:
        data[root + i:root + i + 32] = entry
        placed = True
        break
if not placed:
    raise SystemExit("no free directory slot")
open(path, "wb").write(data)
print("wrote sjis entry")
PY'

check "inspect HDM sees FAT and Shift-JIS name" \
  '"${CLI[@]}" inspect "${HDM}" > "${T}/inspect.txt" && grep -q "Format:    hdm" "${T}/inspect.txt" && grep -q "HELLO.TXT" "${T}/inspect.txt" && grep -q "テスト.TXT" "${T}/inspect.txt"'

check "inspect JSON" \
  '"${CLI[@]}" inspect "${HDM}" --json > "${T}/inspect.json" && "${PYTHON}" -c "import json; d=json.load(open(\"${T}/inspect.json\")); assert d[\"format\"]==\"hdm\"; assert d[\"geometry\"][\"bps\"]==1024; names=[f[\"name\"] for f in d[\"fat\"][\"files\"]]; assert \"HELLO.TXT\" in names"'

echo "== conversion round trips"
check "HDM to FDI" \
  '"${CLI[@]}" convert "${HDM}" --to fdi --out "${T}/disk.fdi" && [ "$(stat -c%s "${T}/disk.fdi")" = "1265664" ]'
check "FDI inspect" \
  '"${CLI[@]}" inspect "${T}/disk.fdi" | grep -q "Format:    fdi"'
check "FDI back to HDM matches payload" \
  '"${CLI[@]}" convert "${T}/disk.fdi" --to hdm --out "${T}/from-fdi.hdm" && cmp -s "${HDM}" "${T}/from-fdi.hdm"'
check "HDM to D88" \
  '"${CLI[@]}" convert "${HDM}" --to d88 --out "${T}/disk.d88" && "${CLI[@]}" inspect "${T}/disk.d88" | grep -q "Format:    d88"'
check "D88 back to raw payload" \
  '"${CLI[@]}" convert "${T}/disk.d88" --to hdm --out "${T}/from-d88.hdm" && cmp -s "${HDM}" "${T}/from-d88.hdm"'
check "HDM to NFD r0" \
  '"${CLI[@]}" convert "${HDM}" --to nfd --out "${T}/disk.nfd" && grep -q "T98FDDIMAGE.R0" "${T}/disk.nfd"'
check "NFD back to raw payload" \
  '"${CLI[@]}" convert "${T}/disk.nfd" --to hdm --out "${T}/from-nfd.hdm" && cmp -s "${HDM}" "${T}/from-nfd.hdm"'

XDF="${X68K}/floppy/blank.xdf"
cp "${HDM}" "${XDF}"
check "XDF to DIM" \
  '"${CLI[@]}" convert "${XDF}" --to dim --out "${T}/disk.dim" && [ "$(stat -c%s "${T}/disk.dim")" = "1261824" ]'
check "DIM back to XDF" \
  '"${CLI[@]}" convert "${T}/disk.dim" --to xdf --out "${T}/from-dim.xdf" && cmp -s "${XDF}" "${T}/from-dim.xdf"'

# Tiny synthetic HDD payload, not a full commercial image.
"${PYTHON}" - <<PY
import os, struct
path = "${PC98}/hdd/tiny.hdi"
payload = bytearray(512 * 8 * 4 * 20)
# minimal FAT-like boot signature area is not required for header conversion
header = struct.pack("<IIIIIIII", 0, 1, 4096, len(payload), 512, 8, 4, 20)
header += b"\x00" * (4096 - 32)
open(path, "wb").write(header + payload)
nhd = bytearray(512)
nhd[0:15] = b"T98HDDIMAGE.R0"
struct.pack_into("<I", nhd, 0x110, 512)
struct.pack_into("<I", nhd, 0x114, 20)
struct.pack_into("<H", nhd, 0x118, 4)
struct.pack_into("<H", nhd, 0x11A, 8)
struct.pack_into("<H", nhd, 0x11C, 8)
struct.pack_into("<H", nhd, 0x11E, 512)
open("${PC98}/hdd/tiny.nhd", "wb").write(bytes(nhd) + payload)
print("hdd fixtures", len(payload))
PY
check "inspect HDI" '"${CLI[@]}" inspect "${PC98}/hdd/tiny.hdi" | grep -q "Format:    hdi"'
check "HDI to NHD" \
  '"${CLI[@]}" convert "${PC98}/hdd/tiny.hdi" --to nhd --out "${T}/tiny.nhd" && grep -q "T98HDDIMAGE.R0" "${T}/tiny.nhd"'
check "inspect NHD" '"${CLI[@]}" inspect "${PC98}/hdd/tiny.nhd" | grep -q "Format:    nhd"'

# Tiny FM Towns MODE1/2352 CD with CD001 in the first user sector after the system area is not required.
"${PYTHON}" - <<PY
cue = "${TOWNS}/cd/tiny.cue"
binp = "${TOWNS}/cd/tiny.bin"
open(cue, "w").write('FILE "tiny.bin" BINARY\n  TRACK 01 MODE1/2352\n    INDEX 01 00:00:00\n')
sector = bytearray(2352)
sector[0:12] = b"\x00" + b"\xff" * 10 + b"\x00"
sector[15] = 1
sector[16:21] = b"CD001"
open(binp, "wb").write(bytes(sector) * 4)
print("cd fixtures")
PY
check "inspect CUE" '"${CLI[@]}" inspect "${TOWNS}/cd/tiny.cue" | grep -q "Format:    cue"'
check "CUE/BIN to ISO" \
  '"${CLI[@]}" convert "${TOWNS}/cd/tiny.cue" --to iso --out "${T}/tiny.iso" && [ "$(stat -c%s "${T}/tiny.iso")" = "8192" ] && grep -q CD001 "${T}/tiny.iso"'

echo "== extract / list / gotek / identify / charset"
check "extract files with UTF-8 names" \
  '"${CLI[@]}" extract "${HDM}" "${PC98}/files" && [ -f "${PC98}/files/HELLO.TXT" ] && grep -q hello-pc98 "${PC98}/files/HELLO.TXT" && [ -f "${PC98}/files/テスト.TXT" ]'
check "list finds the PC-98 image" \
  '"${CLI[@]}" list pc98 | grep -q "blank.hdm"'
check "status runs" '"${CLI[@]}" status | grep -q "pc98"'
check "tools lists built-in parsers" '"${CLI[@]}" tools | grep -q "Built-in Python parsers"'
check "client-info mentions all three platforms" \
  '"${CLI[@]}" client-info | grep -q "PC-98" && "${CLI[@]}" client-info | grep -q "X68000" && "${CLI[@]}" client-info | grep -q "FM Towns"'
check "identify without AI stays offline" \
  '"${CLI[@]}" identify "${HDM}" --json > "${T}/id.json" && "${PYTHON}" -c "import json; d=json.load(open(\"${T}/id.json\")); assert d[\"lookup_used\"] is False; assert d[\"format\"]==\"hdm\""'
check "gotek export writes raw img and IMG.CFG" \
  '"${CLI[@]}" gotek-export pc98 && [ -f "${PC98}/gotek/blank.img" ] && [ -f "${PC98}/gotek/IMG.CFG" ] && [ "$(stat -c%s "${PC98}/gotek/blank.img")" = "1261568" ]'
check "charset helper accepts Shift-JIS text" \
  '"${CLI[@]}" charset --from cp932 --to utf-8 テスト | grep -q テスト'
check "menu pause argument is accepted" \
  '"${CLI[@]}" status status pause < /dev/null | grep -q "Japanese retro disk bridge"'

# Optional AI mock: identify --ai must call the helper only when asked.
cat > "${T}/retronas-ai-lookup" <<'EOF'
#!/bin/bash
echo '{"ok": true, "answer": "Synthetic PC-98 test disk", "model": "mock"}'
EOF
chmod 0755 "${T}/retronas-ai-lookup"
check "identify --ai uses mocked retronas-ai-lookup" \
  'JP_DISK_AI_BIN="${T}/retronas-ai-lookup" "${CLI[@]}" identify "${HDM}" --ai --json > "${T}/id-ai.json" && "${PYTHON}" -c "import json; d=json.load(open(\"${T}/id-ai.json\")); assert d[\"lookup_used\"] is True; assert \"Synthetic PC-98\" in d[\"ai\"][\"answer\"]"'

if command -v gw >/dev/null 2>&1 || command -v hxcfe >/dev/null 2>&1
then
  check "hfe export" \
    '"${CLI[@]}" hfe-export "${HDM}" --out "${T}/disk.hfe" && [ -s "${T}/disk.hfe" ]'
else
  skip "hfe export (hxcfe / greaseweazle not installed)"
  check "hfe export reports missing tools" \
    '! "${CLI[@]}" hfe-export "${HDM}" --out "${T}/disk.hfe" 2>"${T}/hfe.err" && grep -q "hxcfe" "${T}/hfe.err"'
fi

echo "== menu / playbook / docs"
check "module menu JSON is valid" \
  '"${PYTHON}" -c "import json; d=json.load(open(\"${REPO}/config/menu/jp_disk_bridge.json\")); assert d[\"menu\"][\"id\"]==\"jp_disk_bridge\"; assert d[\"menu\"][\"items\"][1][\"command\"]==\"jp_disk_bridge\""'
check "install.json lists jp-disk-bridge" \
  'grep -q "\"id\": \"jp_disk_bridge\"" "${REPO}/config/menu/install.json"'
check "playbook references helper templates" \
  'grep -q "retronas-jp-disk" "${PB}" && grep -q "install_jp_disk_bridge" "${PB}"'
check "docs mention niche formats and CP932" \
  'grep -q "CP932" "${REPO}/doc/jp_disk_bridge.md" && grep -q ".nfd" "${REPO}/doc/jp_disk_bridge.md" && grep -q ".hds" "${REPO}/doc/jp_disk_bridge.md"'
check "README documents the module" \
  'grep -q "jp-disk-bridge" "${REPO}/README.md" && grep -q "tests/test-jp-disk-bridge.sh" "${REPO}/README.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_jp_disk_bridge.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
else
  skip "YAML check (python yaml missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_jp_disk_bridge.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_jp_disk_bridge.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "JP DISK BRIDGE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
