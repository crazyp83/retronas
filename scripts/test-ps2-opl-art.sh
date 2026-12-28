#!/bin/bash
#
# Offline test for the PS2 OPL Artwork & Config Manager.
# Builds a synthetic ISO9660 image, checks Game ID extraction, OPL naming,
# directory creation, local-mirror fetch, import, audit, AI lookup fallback,
# ShellCheck and ansible syntax.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-ps2-opl-art.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_ps2_opl_art"
PLAY="${REPO}/ansible/install_ps2_opl_art.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
OPL_ROOT="${RN_PATH}/ps2/OpenPS2Loader"
ROM_DVD="${RN_PATH}/roms/sony/playstation2/dvd"
ROM_CD="${RN_PATH}/roms/sony/playstation2/cd"
MIRROR="${T}/mirror"
IMPORT_DIR="${T}/import"
AI_ENV="${T}/ai-lookup.env"
AI_BIN="${T}/retronas-ai-lookup"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/etc" \
  "${OPL_ROOT}/DVD" "${OPL_ROOT}/CD" "${ROM_DVD}" "${ROM_CD}" \
  "${MIRROR}/ART" "${IMPORT_DIR}"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${OPL_ROOT}" "${ROM_DVD}" "${ROM_CD}" <<'PY'
import sys, jinja2
src, dest, root, rpath, opl, dvd, cd = sys.argv[1:8]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    opl_art_root=opl,
    opl_art_rom_dvd=dvd,
    opl_art_rom_cd=cd,
    opl_art_base_url="https://example.invalid/opl-art",
    opl_art_rate_limit="0",
    opl_art_timeout="5",
    opl_art_types="COV,COV2,BG,ICO,LGO,SCR,SCR2",
    opl_art_ai_env="/etc/retronas/ai-lookup.env",
    opl_art_ai_bin=root + "/bin/retronas-ai-lookup",
    opl_art_timer_calendar="daily",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "opl-art renders"                 'render "${TPL}/opl-art.j2" "${RN_ROOT}/bin/opl-art"'
check "opl-art.sh renders"              'render "${TPL}/opl-art.sh.j2" "${RN_ROOT}/scripts/opl-art.sh"'
check "opl-art.conf renders"            'render "${TPL}/opl-art.conf.j2" "${RN_ROOT}/etc/opl-art.conf"'
check "retronas-opl-art.service renders" 'render "${TPL}/retronas-opl-art.service.j2" "${T}/retronas-opl-art.service"'
check "retronas-opl-art.timer renders"  'render "${TPL}/retronas-opl-art.timer.j2" "${T}/retronas-opl-art.timer"'
chmod +x "${RN_ROOT}/bin/opl-art" "${RN_ROOT}/scripts/opl-art.sh"

HELPER="${RN_ROOT}/bin/opl-art"
WRAPPER="${RN_ROOT}/scripts/opl-art.sh"
CONF="${RN_ROOT}/etc/opl-art.conf"

# Point the helper at the temp tree and a local artwork mirror.
cat >> "${CONF}" <<EOF
OPL_ART_ROOT="${OPL_ROOT}"
OPL_ART_ROM_DVD="${ROM_DVD}"
OPL_ART_ROM_CD="${ROM_CD}"
OPL_ART_BASE_URL="${MIRROR}"
OPL_ART_RATE_LIMIT="0"
OPL_ART_USER="$(id -un)"
OPL_ART_GROUP="$(id -gn)"
OPL_ART_AI_ENV="${AI_ENV}"
OPL_ART_AI_BIN="${AI_BIN}"
EOF

opl() {
  OPL_ART_CONF="${CONF}" OPL_ART_ROOT="${OPL_ROOT}" \
    OPL_ART_AI_ENV="${AI_ENV}" OPL_ART_AI_BIN="${AI_BIN}" \
    "${PYTHON}" "${HELPER}" --root "${OPL_ROOT}" --conf "${CONF}" \
    --base-url "${MIRROR}" --rate 0 "$@"
}

echo "== syntax"
check "opl-art compiles"                 '"${PYTHON}" -m py_compile "${HELPER}"'
check "opl-art.sh passes bash -n"        'bash -n "${WRAPPER}"'
check "test script passes bash -n"       'bash -n "$0"'
check "playbook is valid YAML"           '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults file is valid YAML"      '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "no unrendered jinja in helper"    '! grep -q "{{" "${HELPER}" "${WRAPPER}" "${CONF}"'
if command -v shellcheck >/dev/null 2>&1
then
  check "opl-art.sh passes shellcheck"   'shellcheck -S warning "${WRAPPER}"'
  check "test script passes shellcheck"  'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_ps2_opl_art.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_ps2_opl_art.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi

echo "== synthetic ISO9660 and Game ID extraction"
"${PYTHON}" - "${OPL_ROOT}/DVD/disc.iso" "${OPL_ROOT}/CD/filename-only.iso" \
  "${OPL_ROOT}/DVD/SLUS_200.02.Named.iso" "${OPL_ROOT}/ul.cfg" \
  "${OPL_ROOT}/DVD/game.zso" <<'PY'
import os, struct, sys

iso_path, empty_iso, named_iso, ul_path, zso_path = sys.argv[1:6]
SECTOR = 2048

def both32(n):
    return struct.pack("<I", n) + struct.pack(">I", n)

def both16(n):
    return struct.pack("<H", n) + struct.pack(">H", n)

def dir_record(lba, size, name, flags=0):
    if isinstance(name, str):
        name_b = name.encode("ascii")
    else:
        name_b = name
    length = 33 + len(name_b)
    if length % 2:
        length += 1
    rec = bytearray(length)
    rec[0] = length
    rec[2:10] = both32(lba)
    rec[10:18] = both32(size)
    rec[25] = flags
    rec[28:32] = both16(1)
    rec[32] = len(name_b)
    rec[33:33 + len(name_b)] = name_b
    return bytes(rec)

def make_iso(path, cnf_text=None):
    image = bytearray(SECTOR * 20)
    pvd = bytearray(SECTOR)
    pvd[0] = 1
    pvd[1:6] = b"CD001"
    pvd[6] = 1
    pvd[40:72] = b"PS2TEST".ljust(32)
    pvd[80:88] = both32(20)
    pvd[120:124] = both16(1)
    pvd[124:128] = both16(1)
    pvd[128:132] = both16(SECTOR)
    root = dir_record(18, SECTOR, b"\x00", flags=2)
    pvd[156:156 + len(root)] = root
    image[16 * SECTOR:17 * SECTOR] = pvd
    term = bytearray(SECTOR)
    term[0] = 255
    term[1:6] = b"CD001"
    term[6] = 1
    image[17 * SECTOR:18 * SECTOR] = term
    rootdir = bytearray(SECTOR)
    records = [
        dir_record(18, SECTOR, b"\x00", flags=2),
        dir_record(18, SECTOR, b"\x01", flags=2),
    ]
    if cnf_text is not None:
        payload = cnf_text.encode("ascii")
        records.append(dir_record(19, len(payload), "SYSTEM.CNF;1"))
        image[19 * SECTOR:19 * SECTOR + len(payload)] = payload
    offset = 0
    for rec in records:
        rootdir[offset:offset + len(rec)] = rec
        offset += len(rec)
    image[18 * SECTOR:19 * SECTOR] = rootdir
    with open(path, "wb") as handle:
        handle.write(image)

make_iso(iso_path, "BOOT2 = cdrom0:\\SLUS_200.02;1\nVER = 1.00\nVMODE = NTSC\n")
make_iso(empty_iso, None)
make_iso(named_iso, None)
# filename-only CD image has no SYSTEM.CNF and no ID in the name
# named DVD image has the ID in the filename
with open(zso_path, "wb") as handle:
    handle.write(b"ZISO" + b"\x00" * 32)
os.rename(zso_path, os.path.join(os.path.dirname(zso_path), "SLES_123.45.zso"))

rec = bytearray(64)
title = b"USB Extreme Game"
image = b"SCUS_973.99"
rec[0:len(title)] = title
rec[32:32 + len(image)] = image
rec[47] = 1
rec[48] = 0x14
with open(ul_path, "wb") as handle:
    handle.write(rec)
PY

SCAN_JSON="${T}/scan.json"
check "scan --json succeeds" 'opl scan --json > "${SCAN_JSON}"'
check "SYSTEM.CNF Game ID SLUS_200.02 is detected" \
  '"${PYTHON}" -c "import json,sys; rows=json.load(open(sys.argv[1])); assert any(r.get(\"game_id\")==\"SLUS_200.02\" and r.get(\"id_from\")==\"SYSTEM.CNF\" for r in rows)" "${SCAN_JSON}"'
check "filename fallback finds SLUS_200.02 on the named ISO" \
  '"${PYTHON}" -c "import json,sys; rows=json.load(open(sys.argv[1])); assert any(r.get(\"game_id\")==\"SLUS_200.02\" and r.get(\"id_from\")==\"filename\" for r in rows)" "${SCAN_JSON}"'
check "ZSO filename fallback finds SLES_123.45" \
  '"${PYTHON}" -c "import json,sys; rows=json.load(open(sys.argv[1])); assert any(r.get(\"game_id\")==\"SLES_123.45\" for r in rows)" "${SCAN_JSON}"'
check "ul.cfg yields SCUS_973.99" \
  '"${PYTHON}" -c "import json,sys; rows=json.load(open(sys.argv[1])); assert any(r.get(\"game_id\")==\"SCUS_973.99\" and r.get(\"kind\")==\"ul.cfg\" for r in rows)" "${SCAN_JSON}"'
check "scan reports missing COV for SLUS_200.02" \
  '"${PYTHON}" -c "import json,sys; rows=json.load(open(sys.argv[1])); row=[r for r in rows if r.get(\"game_id\")==\"SLUS_200.02\"][0]; assert \"COV\" in row[\"missing\"]" "${SCAN_JSON}"'

echo "== OPL directories, naming, import, fetch"
check "clean creates ART CFG CHT VMC THM" \
  'opl clean --fix-perms >/dev/null && [ -d "${OPL_ROOT}/ART" ] && [ -d "${OPL_ROOT}/CFG" ] && [ -d "${OPL_ROOT}/CHT" ] && [ -d "${OPL_ROOT}/VMC" ] && [ -d "${OPL_ROOT}/THM" ]'

"${PYTHON}" - "${IMPORT_DIR}/cover.png" "${MIRROR}/ART/SLUS_200.02_COV.jpg" \
  "${MIRROR}/ART/SLES_123.45_BG.png" "${MIRROR}/PS2/SCUS_973.99/SCUS_973.99_ICO.png" <<'PY'
from PIL import Image
import os, sys
cover, mirror_cov, mirror_bg, mirror_ico = sys.argv[1:5]
os.makedirs(os.path.dirname(mirror_ico), exist_ok=True)
Image.new("RGB", (300, 400), (200, 20, 20)).save(cover)
Image.new("RGB", (140, 200), (20, 200, 20)).save(mirror_cov, quality=90)
Image.new("RGB", (800, 600), (20, 20, 200)).save(mirror_bg)
Image.new("RGBA", (64, 64), (255, 255, 0, 128)).save(mirror_ico)
PY

check "import resizes a local cover to SLUS_200.02_COV.jpg" \
  'opl import "${IMPORT_DIR}/cover.png" --game-id SLUS_200.02 --type COV >/dev/null && [ -f "${OPL_ROOT}/ART/SLUS_200.02_COV.jpg" ]'
check "imported cover is 140x200" \
  '"${PYTHON}" -c "from PIL import Image; im=Image.open(\"${OPL_ROOT}/ART/SLUS_200.02_COV.jpg\"); assert im.size==(140,200)"'

check "fetch --dry-run does not write SLES_123.45_BG.jpg" \
  'opl fetch --dry-run --game-id SLES_123.45 --types BG | grep -q "would fetch" && [ ! -f "${OPL_ROOT}/ART/SLES_123.45_BG.jpg" ]'
check "fetch from the local mirror writes SLES_123.45_BG.jpg" \
  'opl fetch --game-id SLES_123.45 --types BG >/dev/null && [ -f "${OPL_ROOT}/ART/SLES_123.45_BG.jpg" ]'
check "fetched background is 640x480" \
  '"${PYTHON}" -c "from PIL import Image; im=Image.open(\"${OPL_ROOT}/ART/SLES_123.45_BG.jpg\"); assert im.size==(640,480)"'
check "fetch finds GitHub-style PS2/<GAMEID>/ layout for ICO" \
  'opl fetch --game-id SCUS_973.99 --types ICO >/dev/null && [ -f "${OPL_ROOT}/ART/SCUS_973.99_ICO.png" ]'
check "fetch skips existing artwork" \
  'opl fetch --game-id SLUS_200.02 --types COV | grep -q "skipped="'

echo "== audit and clean"
printf 'orphan' > "${OPL_ROOT}/ART/orphan.txt"
printf 'old' > "${OPL_ROOT}/ART/SLUS_999.99_COV.jpg"
AUDIT_OUT="${T}/audit.out"
check "audit reports missing THM after it is removed" \
  'rmdir "${OPL_ROOT}/THM" && opl audit > "${AUDIT_OUT}" && grep -q "dir miss .*THM" "${AUDIT_OUT}"'
check "audit reports orphan artwork" \
  'grep -q "orphan .*orphan.txt" "${AUDIT_OUT}" && grep -q "orphan .*SLUS_999.99_COV.jpg" "${AUDIT_OUT}"'
check "clean --orphans removes orphan artwork and recreates THM" \
  'opl clean --orphans --fix-perms >/dev/null && [ ! -f "${OPL_ROOT}/ART/orphan.txt" ] && [ ! -f "${OPL_ROOT}/ART/SLUS_999.99_COV.jpg" ] && [ -d "${OPL_ROOT}/THM" ]'
check "status prints the OPL root and game count" \
  'opl status | grep -q "root:" && opl status | grep -q "games:"'

echo "== AI lookup disabled and mocked"
rm -f "${AI_ENV}"
check "lookup degrades when ai-lookup.env is absent" \
  'opl lookup SLUS_200.02 | grep -q "AI lookup skipped"'
cat > "${AI_ENV}" <<'EOF'
RETRONAS_AI_LOOKUP_ENABLED=0
RETRONAS_SEARXNG_URL=http://127.0.0.1:9
RETRONAS_LLM_URL=http://127.0.0.1:9
RETRONAS_LLM_API_KEY=secret-should-not-print
RETRONAS_LLM_MODEL=test-model
EOF
check "lookup degrades when AI lookup is disabled" \
  'out="$(opl lookup SLUS_200.02 2>&1)"; printf "%s" "${out}" | grep -q "AI lookup skipped" && ! printf "%s" "${out}" | grep -q "secret-should-not-print"'
check "scan --ai-lookup stays quiet when disabled" \
  'opl scan --ai-lookup | grep -q "AI lookup skipped"'

cat > "${AI_BIN}" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "query" ]; then
  echo "MOCK AI: $2"
  exit 0
fi
echo "unexpected args: $*" >&2
exit 1
EOF
chmod +x "${AI_BIN}"
cat > "${AI_ENV}" <<'EOF'
RETRONAS_AI_LOOKUP_ENABLED=1
RETRONAS_SEARXNG_URL=
RETRONAS_LLM_URL=
RETRONAS_LLM_API_KEY=secret-should-not-print
RETRONAS_LLM_MODEL=test-model
EOF
check "mocked retronas-ai-lookup is used when enabled" \
  'opl lookup SLUS_200.02 | grep -q "MOCK AI:"'
check "mocked lookup does not print the API key" \
  '! opl lookup SLUS_200.02 | grep -q "secret-should-not-print"'
check "status reports AI lookup enabled with the mock helper present" \
  'opl status | grep -q "AI lookup:enabled"'

echo "== menu, playbook, docs"
check "defaults mention opl art root" 'grep -q retronas_opl_art_root "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook installs the helper under bin/opl-art" 'grep -q "bin/opl-art" "${PLAY}" || grep -q "name: \"opl-art\"" "${PLAY}"'
check "timer is disabled by default" 'grep -q "retronas_opl_art_timer_enabled" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "opl_art_timer_enabled" "${PLAY}"'
check "docs exist" '[ -f "${REPO}/doc/ps2_opl_art.md" ] && grep -q "SYSTEM.CNF" "${REPO}/doc/ps2_opl_art.md"'
check "README documents the module" 'grep -q "^## Optional: PS2 OPL Artwork" "${REPO}/README.md"'
check "wrapper status works" \
  'OPL_ART_CONF="${CONF}" OPL_ART_BIN="${HELPER}" bash "${WRAPPER}" status | grep -q "opl-art"'

cat > "${T}/menu.py" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = lambda n: json.load(open("%s/config/menu/%s.json" % (repo, n)))["menu"]
items = menu("install")["items"]
ix = [i["index"] for i in items]
assert len(ix) == len(set(ix)), "duplicate install index"
entry = [i for i in items if i["id"] == "ps2_opl_art"]
assert len(entry) == 1 and entry[0]["index"] == "125" and entry[0]["type"] == "dialog"
assert entry[0]["command"] == "ps2_opl_art"
assert os.path.exists(repo + "/ansible/install_ps2_opl_art.yml")
sub = menu("ps2_opl_art")
assert sub["id"] == "ps2_opl_art"
six = [i["index"] for i in sub["items"]]
assert six == sorted(set(six)), six
assert sub["items"][0]["command"] == "EXIT_OK"
keys = {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}
known = {"status", "scan", "fetch", "audit", "clean"}
for i in sub["items"]:
    assert set(i) == keys, i
    if i["type"] == "install":
        assert i["command"] == "ps2_opl_art"
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "opl-art", i
        assert "." not in i["command"]
        assert i["args"].split()[0] in known, i
        assert i["args"].endswith(" pause"), i
        assert os.path.exists(repo + "/ansible/templates/install_ps2_opl_art/opl-art.sh.j2")
print("menu ok")
PY
check "menu JSON: install index 125, script commands, unique indexes" '"${PYTHON}" "${T}/menu.py" "${REPO}"'

echo
echo "PS2 OPL ART TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
