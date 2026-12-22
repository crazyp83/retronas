#!/bin/bash
#
# End-to-end test of romimport-dat.sh (ROM Import DAT mode) in a temporary directory.
#
# Needs: ansible (to render the template), python3, curl and the igir binary.
# Nothing outside the temp directory is touched and no real internet is needed:
# the libretro-database layout is served from a local mock mirror.
#
#   IGIR_BIN=/path/to/igir ANSIBLE_BIN=/path/to/ansible scripts/maint/tests/test-romimport-dat.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
IGIR_BIN="${IGIR_BIN:-}"
ANSIBLE_BIN="${ANSIBLE_BIN:-ansible}"
PORT="${TEST_PORT:-$((20000 + RANDOM % 20000))}"
export NO_COLOR=1

[ -x "${IGIR_BIN}" ] || { echo "SKIP: set IGIR_BIN to an igir binary"; exit 0; }

T="$(mktemp -d)"
trap 'kill ${SERVER_PID:-0} 2>/dev/null; rm -rf "${T}"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

mkdir -p "${T}/data/roms/atari/2600" "${T}/data/roms/nintendo/gameboy" "${T}/data/roms/nintendo/switch" "${T}/data/roms/sega/saturn" \
         "${T}/data/romimport/input" "${T}/opt/bin" "${T}/mirror/metadat/no-intro" "${T}/mirror/metadat/redump" "${T}/mirror/metadat/tosec"

echo "== render the template"
"${ANSIBLE_BIN}" localhost -m ansible.builtin.template \
  -a "src=${REPO}/ansible/templates/install_romimport_dat/romimport-dat.sh.j2 dest=${T}/romimport-dat.sh mode=0755" \
  -e retronas_path="${T}/data" -e retronas_root="${T}/opt" -e @"${REPO}/ansible/retronas_romimport_dat.yml" >/dev/null 2>&1
check "template rendered" '[ -s "${T}/romimport-dat.sh" ]'
check "bash -n" 'bash -n "${T}/romimport-dat.sh"'
S="${T}/romimport-dat.sh"
IN="${T}/data/romimport/input"

echo "== synthetic ROMs and DATs"
python3 - "${T}" <<'PY'
import sys, zlib, hashlib, zipfile, os
t = sys.argv[1]
def rom(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(data)
    return data
def entry(name, data):
    return 'game (\n\tname "%s"\n\trom ( name "%s.bin" size %d crc %08X md5 %s sha1 %s )\n)\n' % (
        name, name, len(data), zlib.crc32(data) & 0xffffffff, hashlib.md5(data).hexdigest().upper(), hashlib.sha1(data).hexdigest().upper())
def dat(path, name, games):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'w').write('clrmamepro (\n\tname "%s"\n\tdescription "%s"\n\tversion "test"\n)\n\n' % (name, name) + '\n'.join(entry(n, d) for n, d in games))
inp = t + '/data/romimport/input/'
# atari 2600: three regional releases of one title, one other title, plus junk that is in no DAT
a = [(n, ('A' + n).encode() * 50) for n in ('Pitfall (USA)', 'Pitfall (Europe)', 'Pitfall (Japan)', 'Pitfall (USA) (Rev 1)', 'River Raid (USA)', 'River Raid (USA) (Beta)')]
for n, d in a: rom(inp + n + '.bin', d)
rom(inp + 'unknown-file.bin', b'not in any dat')
dat(t + '/mirror/metadat/no-intro/Atari - 2600.dat', 'Atari - 2600', a)
# game boy, ROM is inside a zip
g = [('Tetris (World)', b'GB-tetris' * 100)]
with zipfile.ZipFile(inp + 'tetris.zip', 'w') as z: z.writestr('whatever.gb', g[0][1])
dat(t + '/mirror/metadat/no-intro/Nintendo - Game Boy.dat', 'Nintendo - Game Boy', g)
# a custom Switch DAT in custom/<system>/ (added to the libretro Switch DAT)
s = [('Custom Switch Game (World)', b'switch-game' * 200)]
rom(inp + 'cs.nsp', s[0][1])
dat(t + '/data/romimport-dat/dats/custom/nintendo/switch/Nintendo - Switch.dat', 'Nintendo - Nintendo Switch', s)
# a top level custom DAT that igir can place by console name (Saturn)
sa = [('Saturn Test (USA)', b'saturn' * 300)]
rom(inp + 'saturn.bin', sa[0][1])
dat(t + '/data/romimport-dat/dats/custom/Sega - Saturn Custom (20250101-000000).dat', 'Sega - Saturn', sa)
PY
( cd "${T}/mirror"; python3 -m http.server "${PORT}" --bind 127.0.0.1 >/dev/null 2>&1 & echo $! > "${T}/server.pid" )
SERVER_PID="$(cat "${T}/server.pid")"
sleep 1
export IGIR_BIN DAT_BASE_URL="http://127.0.0.1:${PORT}"
sums() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 sha256sum); }
BEFORE="$(sums "${IN}")"

echo "== list / help / bad arguments"
check "-l lists atari/2600"          '"${S}" -l | grep -q "^id: atari/2600, Atari - 2600.dat"'
check "-l lists nintendo/switch"        '"${S}" -l | grep -q "^id: nintendo/switch, Nintendo - Nintendo Switch.dat"'
check "-h works"                      '"${S}" -h | grep -q "1G1R"'
check "bad mode rejected"             '! "${S}" -m bogus -s atari/2600 >/dev/null 2>&1'
check "unknown system rejected"       '! "${S}" -s nope/nothing >/dev/null 2>&1'
check "offline + update rejected"     '! "${S}" -O -u -s atari/2600 >/dev/null 2>&1'

echo "== DAT download + copy import (single system)"
"${S}" -s atari/2600 > "${T}/run1.log" 2>&1; RC=$?
check "exit 0"                        '[ ${RC} -eq 0 ]'
check "DAT cached"                    '[ -s "${T}/data/romimport-dat/dats/libretro/metadat/no-intro/Atari - 2600.dat" ]'
check "TOSEC DAT not fetched by default" '[ ! -e "${T}/data/romimport-dat/dats/libretro/metadat/tosec" ] || [ -z "$(ls "${T}/data/romimport-dat/dats/libretro/metadat/tosec")" ]'
check "6 ROMs copied"                 '[ "$(ls "${T}/data/roms/atari/2600" | wc -l)" -eq 6 ]'
check "unknown file not copied"       '[ ! -e "${T}/data/roms/atari/2600/unknown-file.bin" ]'
check "source files untouched"        '[ "$(sums "${IN}")" = "${BEFORE}" ]'

echo "== offline reuse of the cache"
kill "${SERVER_PID}"; sleep 1
rm -rf "${T}/data/roms/atari/2600"/*
"${S}" -s atari/2600 > "${T}/run2.log" 2>&1; RC=$?
check "works with the server down"    '[ ${RC} -eq 0 ] && [ "$(ls "${T}/data/roms/atari/2600" | wc -l)" -eq 6 ]'
"${S}" -O -s atari/2600 > "${T}/run2b.log" 2>&1
check "-O makes no network attempt"   '! grep -qi "could not" "${T}/run2b.log"'
"${S}" -u -s atari/2600 > "${T}/run3.log" 2>&1
check "-u with server down keeps cache" 'grep -q "using the cached copy" "${T}/run3.log"'
"${S}" -O -s nintendo/gameboy > "${T}/run3b.log" 2>&1
check "-O with no cached DAT warns"   'grep -q "not cached and offline" "${T}/run3b.log"'
( cd "${T}/mirror"; python3 -m http.server "${PORT}" --bind 127.0.0.1 >/dev/null 2>&1 & echo $! > "${T}/server.pid" )
SERVER_PID="$(cat "${T}/server.pid")"; sleep 1

echo "== 1G1R, test, dry run, verify"
rm -rf "${T}/data/roms/atari/2600"/*
"${S}" -s atari/2600 -1 > "${T}/run4.log" 2>&1
check "1G1R writes one pick for each title (2)" '[ "$(ls "${T}/data/roms/atari/2600" | wc -l)" -eq 2 ]'
check "1G1R prefers USA newest revision" '[ -e "${T}/data/roms/atari/2600/Pitfall (USA) (Rev 1).bin" ] && [ -e "${T}/data/roms/atari/2600/River Raid (USA).bin" ]'
check "1G1R drops betas"              '[ ! -e "${T}/data/roms/atari/2600/River Raid (USA) (Beta).bin" ]'
rm -rf "${T}/data/roms/atari/2600"/*
"${S}" -s atari/2600 -t > "${T}/run5.log" 2>&1; RC=$?
check "-t exits 0 and writes nothing" '[ ${RC} -eq 0 ] && [ -z "$(ls "${T}/data/roms/atari/2600")" ] && grep -q "6/6 games" "${T}/run5.log"'
"${S}" -s atari/2600 -n > "${T}/run6.log" 2>&1; RC=$?
check "-n writes a CSV report, no ROMs" '[ ${RC} -eq 0 ] && ls "${T}/data/romimport-dat/reports"/atari_2600_*.csv >/dev/null 2>&1 && [ -z "$(ls "${T}/data/roms/atari/2600")" ]'
check "report lists found games"      'grep -q "Pitfall (USA),FOUND" "${T}"/data/romimport-dat/reports/atari_2600_*.csv'
"${S}" -s atari/2600 -V > "${T}/run7.log" 2>&1; RC=$?
check "-V verifies written files"     '[ ${RC} -eq 0 ] && [ "$(ls "${T}/data/roms/atari/2600" | wc -l)" -eq 6 ]'

echo "== hardlink mode and zip input"
rm -rf "${T}/data/roms/atari/2600"/*
"${S}" -s atari/2600 -m link > "${T}/run8.log" 2>&1
check "link mode makes hardlinks"     '[ "$(stat -c %i "${T}/data/roms/atari/2600/River Raid (USA).bin")" = "$(stat -c %i "${IN}/River Raid (USA).bin")" ]'
"${S}" -s nintendo/gameboy > "${T}/run9.log" 2>&1
check "ROM extracted from a zip"      '[ -e "${T}/data/roms/nintendo/gameboy/Tetris (World).bin" ]'
check "source files still untouched"  '[ "$(sums "${IN}")" = "${BEFORE}" ]'

echo "== custom DATs"
"${S}" -s nintendo/switch > "${T}/run10.log" 2>&1
check "custom/<system>/ DAT works alongside the libretro DAT" '[ -e "${T}/data/roms/nintendo/switch/Custom Switch Game (World).bin" ]'
# a dated top level DAT replaces the libretro DAT of the same name
python3 - "${T}" <<'PY'
import sys, zlib, hashlib
t = sys.argv[1]
d = b'custom-2600-only' * 40
open(t + '/data/romimport/input/custom2600.bin', 'wb').write(d)
open(t + '/data/romimport-dat/dats/custom/Atari - 2600 (20250101-000000).dat', 'w').write(
  'clrmamepro (\n\tname "Atari - 2600"\n)\ngame (\n\tname "Custom Only (World)"\n\trom ( name "Custom Only (World).bin" size %d crc %08X md5 %s sha1 %s )\n)\n' % (
  len(d), zlib.crc32(d) & 0xffffffff, hashlib.md5(d).hexdigest().upper(), hashlib.sha1(d).hexdigest().upper()))
PY
rm -rf "${T}/data/roms/atari/2600"/*
"${S}" -s atari/2600 > "${T}/run11.log" 2>&1
check "dated custom DAT replaces the libretro one" '[ -e "${T}/data/roms/atari/2600/Custom Only (World).bin" ] && [ "$(ls "${T}/data/roms/atari/2600" | wc -l)" -eq 1 ]'
rm -rf "${T}/data/roms/atari/2600"/* "${T}/data/roms/nintendo/gameboy"/*
"${S}" > "${T}/run12.log" 2>&1; RC=$?
check "full run exits 0"              '[ ${RC} -eq 0 ]'
check "full run: mapped systems done" '[ -e "${T}/data/roms/nintendo/gameboy/Tetris (World).bin" ] && [ -e "${T}/data/roms/nintendo/switch/Custom Switch Game (World).bin" ]'
check "full run: unclaimed custom DAT placed by igir console name" '[ -e "${T}/data/roms/sega/saturn/Saturn Test (USA).bin" ]'
check "full run: every source file still present and unchanged" '[ -z "$(comm -23 <(echo "${BEFORE}" | sort) <(sums "${IN}" | sort))" ]'

echo "== Hasheous lookup (-H), opt-in and online, against a local mock of the Hasheous API"
HPORT=$((PORT + 1))
HLOG="${T}/hasheous-requests.log"
: > "${HLOG}"
# files that no local DAT matches
python3 - "${T}" <<'PY'
import sys, zlib, hashlib, zipfile, json, os
t = sys.argv[1]
inp = t + '/data/romimport/input/'
def md5(d): return hashlib.md5(d).hexdigest()
files = {
  'homebrew.nes': b'homebrew-nes-rom' * 64,
  'rare.bin': b'nobody-knows-this' * 32,
  'ratelimited.bin': b'rate-limited-once' * 32,
  'boom.bin': b'server-error' * 32,
}
for n, d in files.items(): open(inp + n, 'wb').write(d)
hack = b'translation-hack' * 128
with zipfile.ZipFile(inp + 'hack.zip', 'w') as z: z.writestr('hack.sfc', hack)
with zipfile.ZipFile(inp + 'multi.zip', 'w') as z:
    z.writestr('a.bin', b'aaa'); z.writestr('b.bin', b'bbb')
open(inp + 'empty.bin', 'wb').close()
open(inp + 'notes.txt', 'w').write('not a rom')
open(inp + '.hidden.bin', 'wb').write(b'hidden')
cfg = {
  'found': {
    md5(files['homebrew.nes']): {'title': 'Homebrew Quest', 'name': 'Homebrew Quest (World) (Homebrew).nes',
        'sources': {'NoIntros': 'Nintendo - Nintendo Entertainment System', 'RetroAchievements': 'NES/Famicom'}},
    md5(hack): {'title': 'Translated Hack', 'name': 'Translated Hack (T-En).sfc',
        'sources': {'TOSEC': 'Nintendo Super Nintendo Entertainment System'}},
    md5(files['ratelimited.bin']): {'title': '=Formula Title', 'name': 'x.bin', 'sources': {'Redump': 'Unmapped - Platform'}},
  },
  'error': [md5(files['boom.bin'])],
  'ratelimit': [md5(files['ratelimited.bin'])],
}
json.dump(cfg, open(t + '/hasheous-mock.json', 'w'))
open(t + '/hack.sha1', 'w').write(hashlib.sha1(hack).hexdigest())
PY
HACK_SHA1="$(cat "${T}/hack.sha1")"
python3 "${REPO}/scripts/maint/tests/mock-hasheous.py" "${HPORT}" "${T}/hasheous-mock.json" "${HLOG}" &
HSERVER_PID=$!
trap 'kill ${SERVER_PID:-0} ${HSERVER_PID:-0} 2>/dev/null; rm -rf "${T}"' EXIT
sleep 1
BEFORE2="$(sums "${IN}")"
uniq_md5() { python3 -c 'import json,sys; print(len({json.loads(l)["body"]["md5"] for l in open(sys.argv[1])}))' "$1"; }
export HASHEOUS_API_URL="http://127.0.0.1:${HPORT}" HASHEOUS_DELAY=0 HASHEOUS_RETRY_WAIT=0
export HASHEOUS_HELPER="${T}/romimport-dat-hasheous.py"
"${ANSIBLE_BIN}" localhost -m ansible.builtin.template \
  -a "src=${REPO}/ansible/templates/install_romimport_dat/romimport-dat-hasheous.py.j2 dest=${HASHEOUS_HELPER} mode=0755" \
  -e retronas_path="${T}/data" -e retronas_root="${T}/opt" -e @"${REPO}/ansible/retronas_romimport_dat.yml" >/dev/null 2>&1
check "helper template rendered"      '[ -s "${HASHEOUS_HELPER}" ]'
check "helper compiles"               'python3 -m py_compile "${HASHEOUS_HELPER}"'
check "helper has no unrendered Jinja" '! grep -q "{{\|{%" "${HASHEOUS_HELPER}"'
check "-h documents -H"               '"${S}" -h | grep -q "Hasheous lookup"'

# opt-in: nothing in the normal modes touches the Hasheous API
"${S}" -s atari/2600 -t > "${T}/h0.log" 2>&1
"${S}" -O -s atari/2600 -n > "${T}/h0b.log" 2>&1
check "normal modes never call Hasheous" '[ ! -s "${HLOG}" ]'
check "-H with -O rejected"           '! "${S}" -H -O >/dev/null 2>&1'
check "-A without -H rejected"        '! "${S}" -A >/dev/null 2>&1'
check "-H with -s rejected"           '! "${S}" -H -s atari/2600 >/dev/null 2>&1'

"${S}" -H > "${T}/h1.log" 2>&1; RC=$?
HCSV="${T}/data/romimport-dat/reports/hasheous-lookup.csv"
check "-H exits 0"                    '[ ${RC} -eq 0 ]'
check "CSV report written"            '[ -s "${HCSV}" ]'
check "only the 6 unmatched files are looked up" '[ "$(uniq_md5 "${HLOG}")" -eq 6 ]'
check "request goes to /api/v1/Lookup/ByHash" 'head -1 "${HLOG}" | grep -q "/api/v1/Lookup/ByHash"'
check "request has md5, sha1, crc and nothing else" 'python3 - "${HLOG}" <<PY
import json, sys
for line in open(sys.argv[1]):
    b = json.loads(line)["body"]
    assert sorted(b) == ["crc", "md5", "sha1"], b
    assert len(b["md5"]) == 32 and len(b["sha1"]) == 40 and len(b["crc"]) == 8, b
PY'
check "no file names are sent"        '! grep -q "homebrew\|hack\|rare.bin" "${HLOG}"'
check "user agent identifies RetroNAS" 'grep -q "RetroNAS-romimport-dat" "${HLOG}"'
check "files matched by a local DAT are marked local-dat" '[ "$(grep -c ",local-dat," "${HCSV}")" -ge 9 ]'
check "single-file zip is hashed inside" 'grep -q "${HACK_SHA1}" "${HCSV}"'
check "found: title, platform, source"  'python3 - "${HCSV}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
h = rows["homebrew.nes"]
assert h["status"] == "found" and h["title"] == "Homebrew Quest", h
assert h["platform"] == "Nintendo - Nintendo Entertainment System", h
assert h["dat_sources"] == "No-Intro|RetroAchievements", h
assert h["matched_rom_name"].endswith("(Homebrew).nes"), h
assert h["hasheous_id"] == "4242" and h["link"].startswith("https://www.igdb.com/"), h
PY'
check "found: suggested RetroNAS folder" 'python3 - "${HCSV}" "${T}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
h = rows["homebrew.nes"]
assert h["retronas_system"] == "nintendo/famicom", h
assert h["target_folder"] == sys.argv[2] + "/data/roms/nintendo/famicom", h
z = rows["hack.zip"]
assert z["archive_member"] == "hack.sfc" and z["retronas_system"] == "nintendo/superfamicom" and z["dat_sources"] == "TOSEC", z
PY'
check "unknown files: not-found"      'python3 - "${HCSV}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
assert rows["rare.bin"]["status"] == "not-found" and rows["unknown-file.bin"]["status"] == "not-found"
PY'
check "429 is retried and answered, unmapped platform, formula text defused" 'python3 - "${HCSV}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
r = rows["ratelimited.bin"]
assert r["status"] == "found" and r["retronas_system"] == "", r
assert r["title"] == "'"'"'=Formula Title", r["title"]
PY'
check "HTTP 500 is an error row, not a crash" 'python3 - "${HCSV}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
assert rows["boom.bin"]["status"] == "error" and "500" in rows["boom.bin"]["note"]
PY'
check "multi-file zip and empty file skipped, text and hidden files ignored" 'python3 - "${HCSV}" <<PY
import csv, sys
rows = {r["file"]: r for r in csv.DictReader(open(sys.argv[1]))}
assert rows["multi.zip"]["status"] == "skipped" and rows["empty.bin"]["status"] == "skipped"
assert "notes.txt" not in rows and ".hidden.bin" not in rows
PY'
check "summary printed"               'grep -q "Hasheous summary" "${T}/h1.log" && grep -q "found " "${T}/h1.log"'
check "source files untouched by -H"  '[ "$(sums "${IN}")" = "${BEFORE2}" ]'
check "nothing written to roms/ by -H" '[ -z "$(find "${T}/data/roms/nintendo/famicom" "${T}/data/roms/nintendo/superfamicom" -type f 2>/dev/null)" ]'

: > "${HLOG}"
"${S}" -H -A > "${T}/h2.log" 2>&1
check "-A also looks up locally matched files" '[ "$(uniq_md5 "${HLOG}")" -gt 12 ]'

: > "${HLOG}"
START=$(date +%s.%N)
HASHEOUS_DELAY=0.4 "${S}" -H > "${T}/h3.log" 2>&1
END=$(date +%s.%N)
check "HASHEOUS_DELAY spaces the requests out" 'python3 -c "import sys; sys.exit(0 if ${END} - ${START} >= 0.4 * 5 else 1)"'
: > "${HLOG}"
HASHEOUS_MAX_LOOKUPS=2 "${S}" -H > "${T}/h4.log" 2>&1
check "HASHEOUS_MAX_LOOKUPS caps the lookups" '[ "$(uniq_md5 "${HLOG}")" -eq 2 ] && grep -q "not-looked-up" "${HCSV}"'

kill "${HSERVER_PID}" 2>/dev/null; sleep 1
"${S}" -H > "${T}/h5.log" 2>&1; RC=$?
check "Hasheous down: clean message, exit 1, no traceback" '[ ${RC} -eq 1 ] && grep -q "not answering" "${T}/h5.log" && ! grep -q Traceback "${T}/h5.log"'
check "Hasheous down: report still written" 'grep -q ",error," "${HCSV}"'
check "source files untouched after failures" '[ "$(sums "${IN}")" = "${BEFORE2}" ]'
HASHEOUS_API_URL="ftp://nope" "${S}" -H > "${T}/h6.log" 2>&1
check "bad HASHEOUS_API_URL rejected" 'grep -q "must start with http" "${T}/h6.log"'
unset HASHEOUS_API_URL HASHEOUS_DELAY HASHEOUS_RETRY_WAIT HASHEOUS_HELPER

echo "== menu helpers"
check "menu JSON valid"               'python3 -m json.tool "${REPO}/config/menu/romimport-dat.json" >/dev/null && python3 -m json.tool "${REPO}/config/menu/romimport.json" >/dev/null'
check "menu has the opt-in Hasheous item" 'python3 - "${REPO}/config/menu/romimport-dat.json" <<PY
import json, sys
items = json.load(open(sys.argv[1]))["menu"]["items"]
h = [i for i in items if i["id"] == "romimport-dat-hasheous"]
assert len(h) == 1 and h[0]["args"] == "hasheous" and h[0]["command"] == "romimport-dat-menu" and h[0]["title"].startswith("Identify Unmatched")
assert len({i["index"] for i in items}) == len(items)
PY'
check "menu wrapper valid"            'bash -n "${REPO}/scripts/static/romimport-dat-menu.sh" && grep -q "hasheous)" "${REPO}/scripts/static/romimport-dat-menu.sh"'

echo
echo "passed: ${PASS}  failed: ${FAIL}"
[ "${FAIL}" -eq 0 ]
