#!/bin/bash
#
# Offline tests for the DOS startup menu builder.
# Renders the helper, generates startup files, checks menu choices,
# validation, and FAT images. No live DOS boot is required.
#
#   bash tests/test-dos-startup.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_dos_startup"
PLAY="${REPO}/ansible/install_dos_startup.yml"
PYTHON="${PYTHON:-python3}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" \
         "${T}/etc/retronas" "${T}/share/dos-startup/drivers"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    dos_startup_path="/data/retronas/dos-startup",
    dos_startup_host="0.0.0.0",
    dos_startup_port=8128,
    dos_startup_conf="/etc/retronas/dos-startup.conf",
    dos_startup_bundle="/data/retronas/dos-startup/drivers",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== repo wiring"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "dos_startup menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/dos_startup.json"'
check "install.json has index 172 dos-startup" \
  'grep -q "\"index\": \"172\"" "${REPO}/config/menu/install.json" && grep -q "dos-startup" "${REPO}/config/menu/install.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-dos-startup.xml.j2\")
"'
check "docs mention FreeDOS, MS-DOS, Windows 98, and MEM" \
  'grep -q "FreeDOS" "${REPO}/doc/dos_startup.md" && grep -q "MS-DOS 6.22" "${REPO}/doc/dos_startup.md" && grep -q "Windows 98" "${REPO}/doc/dos_startup.md" && grep -q "MEM" "${REPO}/doc/dos_startup.md" && grep -q "8128" "${REPO}/doc/dos_startup.md"'
check "defaults mention port 8128" \
  'grep -q "retronas_dos_startup_port: 8128" "${REPO}/ansible/retronas_vars.yml.default"'
check "README documents the module" \
  'grep -q "Optional: DOS startup menu builder" "${REPO}/README.md" && grep -q "8128" "${REPO}/README.md" && grep -q "test-dos-startup.sh" "${REPO}/README.md"'
check "licenses file does not copy Phil text" \
  'grep -q "No Phil" "${TPL}/LICENSES.txt.j2" && ! grep -qi "starter pack" "${TPL}/retronas-dos-startup.py.j2"'

echo "== render helper"
render "${TPL}/retronas-dos-startup.py.j2" "${T}/retronas-dos-startup.py"
render "${TPL}/dos-startup.sh.j2" "${T}/dos-startup.sh"
render "${TPL}/retronas-dos-startup.service.j2" "${T}/retronas-dos-startup.service"
render "${TPL}/retronas-dos-startup.xml.j2" "${T}/retronas-dos-startup.xml"
chmod +x "${T}/retronas-dos-startup.py" "${T}/dos-startup.sh"
check "rendered helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-dos-startup.py"'
check "service starts the builder on 8128" \
  'grep -q -- "--port 8128" "${T}/retronas-dos-startup.service"'
check "firewall XML opens TCP 8128" \
  'grep -q "port=\"8128\"" "${T}/retronas-dos-startup.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-dos-startup.xml"'

BIN="${T}/retronas-dos-startup.py"
ROOT="${T}/share/dos-startup"
cli() { "${PYTHON}" "${BIN}" --root "${ROOT}" --bundle "${ROOT}/drivers" "$@"; }

echo "== profiles and menus"
cat > "${T}/486.json" <<'EOF'
{
  "name": "office-486",
  "os": "freedos",
  "cpu": "486",
  "memory_kb": 16384,
  "sound": "sb16",
  "network": "ne2000",
  "mouse": "ps2",
  "cdrom": true
}
EOF
cat > "${T}/286.json" <<'EOF'
{
  "name": "at-286",
  "os": "msdos622",
  "cpu": "286",
  "memory_kb": 2048,
  "sound": "none",
  "network": "none",
  "mouse": "serial",
  "cdrom": false
}
EOF
cat > "${T}/xt.json" <<'EOF'
{
  "name": "xt-8086",
  "os": "msdos622",
  "cpu": "8086",
  "memory_kb": 640,
  "sound": "none",
  "network": "none",
  "mouse": "none",
  "cdrom": false
}
EOF
cat > "${T}/win98.json" <<'EOF'
{
  "name": "win98-box",
  "os": "win98dos",
  "cpu": "pentium",
  "memory_kb": 32768,
  "sound": "sb16",
  "network": "rtl8139",
  "mouse": "ps2",
  "cdrom": true,
  "games": [{"name": "DOOM", "memory": "ems", "mouse": true, "cdrom": false, "sound": true}]
}
EOF

check "save 486 profile" 'cli save "${T}/486.json"'
check "486 menu has EMS, XMS, network, cache, safe, and a useful default" \
  'cli menu office-486 > "${T}/menu486.txt" && grep -q "EMS, mouse and CD-ROM" "${T}/menu486.txt" && grep -q "XMS, mouse and CD-ROM" "${T}/menu486.txt" && grep -q "Network" "${T}/menu486.txt" && ! grep -E "^[0-9]+ Sound setup" "${T}/menu486.txt" && grep -q "Disk cache" "${T}/menu486.txt" && grep -q "Safe mode" "${T}/menu486.txt" && grep -q "default: EMSMC" "${T}/menu486.txt" && grep -q "left out to stay within 9" "${T}/menu486.txt"'
check "286 menu omits EMS software choices" \
  'cli save "${T}/286.json" && cli menu at-286 | grep -q "omit: EMS" && ! cli menu at-286 | grep -q "EMS, mouse"'
check "8086 menu omits XMS and EMS" \
  'cli save "${T}/xt.json" && cli menu xt-8086 | grep -q "omit: EMS" && cli menu xt-8086 | grep -q "omit: XMS" && ! cli menu xt-8086 | grep -E "^[0-9]+ .*XMS"'
check "win98 profile saves a game choice" \
  'cli save "${T}/win98.json" && cli menu win98-box | grep -q "Game DOOM"'

echo "== generated files"
check "generate FreeDOS folder" 'cli generate office-486 --out "${T}/out-fd"'
check "FreeDOS writes FDCONFIG.SYS and FDAUTO.BAT" \
  'test -f "${T}/out-fd/FDCONFIG.SYS" && test -f "${T}/out-fd/FDAUTO.BAT" && test -f "${T}/out-fd/INSTALL.BAT" && test -f "${T}/out-fd/RESTORE.BAT" && test -f "${T}/out-fd/MEMSAVE.BAT"'
check "FreeDOS menu syntax" \
  'grep -q "MENUDEFAULT=1,15" "${T}/out-fd/FDCONFIG.SYS" && grep -q "MENU 1 - EMS, mouse and CD-ROM" "${T}/out-fd/FDCONFIG.SYS" && grep -q "HIMEMX" "${T}/out-fd/FDCONFIG.SYS" && grep -q "JEMM386" "${T}/out-fd/FDCONFIG.SYS" && ! test -f "${T}/out-fd/FDEMS.SYS" && test "$(grep -c "MENU .* - " "${T}/out-fd/FDCONFIG.SYS")" -le 9'
check "mouse driver is loaded once per choice" \
  '"${PYTHON}" -c "
from pathlib import Path
cfg = Path(\"${T}/out-fd/FDCONFIG.SYS\").read_text(errors=\"replace\")
auto = Path(\"${T}/out-fd/FDAUTO.BAT\").read_text(errors=\"replace\")
assert \"CTMOUSE.SYS\" not in cfg and \"CTMOUSE.SYS\" not in auto
# Each AUTOEXEC label that loads the mouse does so once.
blocks = auto.split(\":\")
for block in blocks:
    assert block.upper().count(\"CTMOUSE.EXE\") <= 1, block
"'
check "DOS files use CRLF" \
  '"${PYTHON}" -c "d=open(\"${T}/out-fd/FDCONFIG.SYS\",\"rb\").read(); assert b\"\\r\\n\" in d"'
check "TEMP directory uses a simple existence check" \
  'grep -q "IF NOT EXIST C:\\\\TEMP\\\\NUL MD C:\\\\TEMP" "${T}/out-fd/FDAUTO.BAT" && ! grep -q "IF EXIST C:\\\\ IF NOT EXIST" "${T}/out-fd/FDAUTO.BAT"'
check "generate MS-DOS 6.22 files" \
  'cli generate at-286 --out "${T}/out-ms" && grep -q "MENUITEM=" "${T}/out-ms/CONFIG.SYS" && grep -q "HIMEM.SYS" "${T}/out-ms/CONFIG.SYS" && ! grep -q "EMM386" "${T}/out-ms/CONFIG.SYS" && ! grep -q "DOS=HIGH,UMB" "${T}/out-ms/CONFIG.SYS"'
check "generate Windows 98 DOS mode files" \
  'cli generate win98-box --out "${T}/out-98" && grep -q "WINDOWS\\\\HIMEM.SYS" "${T}/out-98/CONFIG.SYS" && grep -q "C:\\\\RNDOS" "${T}/out-98/INSTALL.BAT" && grep -q "DOSSTART.BAT" "${T}/out-98/AUTOEXEC.BAT"'
check "installer keeps the first originals and warns before replacing files" \
  'grep -q "RNBOOT\\\\ORIG" "${T}/out-fd/INSTALL.BAT" && grep -q "SAVED.TXT" "${T}/out-fd/INSTALL.BAT" && grep -q "WARNING" "${T}/out-fd/INSTALL.BAT" && grep -q "SCSI" "${T}/out-fd/INSTALL.BAT" && grep -q "GOTO FAIL" "${T}/out-fd/INSTALL.BAT" && grep -q "FDCONFIG.SYS" "${T}/out-fd/INSTALL.BAT" && grep -q "RESTORE O" "${T}/out-fd/RESTORE.BAT" && grep -q "ORIG" "${T}/out-fd/RESTORE.BAT" && grep -q "LAST" "${T}/out-fd/RESTORE.BAT"'
check "BLASTER is set on normal choices and not in safe mode" \
  '"${PYTHON}" -c "
from pathlib import Path
auto = Path(\"${T}/out-fd/FDAUTO.BAT\").read_text(errors=\"replace\").replace(\"\\r\\n\", \"\\n\")
def block(label):
    start = auto.index(\"\\n:\" + label + \"\\n\") + 1
    end = auto.find(\"\\n:\", start + 1)
    return auto[start:end]
safe = block(\"SAFE\")
ems = block(\"EMSMC\")
assert \"Safe mode\" in safe and \"SET BLASTER\" not in safe
assert \"SET BLASTER=A220 I5 D1 H5 P330 T6\" in ems
"'
check "second generate without --force is refused" \
  '! cli generate office-486 --out "${T}/out-fd"'
check "fullest menus stay within 9 choices on every level" \
  '"${PYTHON}" -c "
import importlib.util
spec = importlib.util.spec_from_file_location(\"builder\", \"${BIN}\")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
base = {\"cpu\":\"486\",\"memory_kb\":16384,\"sound\":\"sb16\",\"network\":\"ne2000\",\"mouse\":\"ps2\",\"cdrom\":True,\"games\":[{\"name\":\"DOOM\",\"memory\":\"ems\",\"mouse\":True,\"cdrom\":False,\"sound\":True}]}
for os_name in (\"freedos\", \"msdos622\", \"win98dos\"):
    profile = mod.normalize_profile(dict(base, name=\"full-\" + os_name[:4], os=os_name))
    choices = mod.build_choices(profile)
    menu = mod.build_menu(choices)
    assert len(menu) <= 9, (os_name, len(menu))
    for entry in menu:
        if entry[\"kind\"] == \"submenu\":
            assert len(entry[\"items\"]) <= 9, entry[\"title\"]
    files = mod.generate_files(profile)[2]
    if os_name == \"freedos\":
        text = files[\"FDCONFIG.SYS\"]
        items = [line for line in text.splitlines() if line.startswith(\"MENU \") and \" - \" in line]
        assert len(items) <= 9, items
        assert \"MENUDEFAULT=1,15\" in text
        assert not any(name.startswith(\"FD\") and name.endswith(\".SYS\") and name != \"FDCONFIG.SYS\" for name in files)
    else:
        text = files[\"CONFIG.SYS\"]
        block = None
        counts = {}
        for line in text.splitlines():
            if line.startswith(\"[\") and line.endswith(\"]\"):
                block = line
                counts[block] = 0
            elif block and (line.startswith(\"MENUITEM=\") or line.startswith(\"SUBMENU=\")):
                counts[block] += 1
        assert counts.get(\"[MENU]\", 0) <= 9, counts
        for block, count in counts.items():
            if block.endswith(\"MENU]\"):
                assert count <= 9, (block, count)
        assert \"GOTO %CONFIG%\" in files[\"AUTOEXEC.BAT\"]
"'
check "FreeDOS 286 profile does not load HIMEMX, JEMM386, or UDVD2" \
  'printf "%s\n" "{\"name\":\"fd286\",\"os\":\"freedos\",\"cpu\":\"286\",\"memory_kb\":4096,\"sound\":\"none\",\"network\":\"none\",\"mouse\":\"none\",\"cdrom\":true}" > "${T}/fd286.json" && cli save "${T}/fd286.json" && cli generate fd286 --out "${T}/out-fd286" && ! grep -E "HIMEMX|JEMM386|UDVD2" "${T}/out-fd286/FDCONFIG.SYS" && cli menu fd286 | grep -q "HIMEMX needs a 386"'
check "MS-DOS and Windows 98 defaults stay inside their own menu" \
  '"${PYTHON}" -c "
import importlib.util
spec = importlib.util.spec_from_file_location(\"builder\", \"${BIN}\")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

def parse_menus(text):
    blocks = {}
    current = None
    for line in text.splitlines():
        if line.startswith(\"[\") and line.endswith(\"]\"):
            current = line[1:-1]
            blocks.setdefault(current, {\"items\": [], \"kind\": {}, \"default\": None})
            continue
        if current is None:
            continue
        if line.startswith(\"SUBMENU=\"):
            name = line.split(\"=\", 1)[1].split(\",\", 1)[0]
            blocks[current][\"items\"].append(name)
            blocks[current][\"kind\"][name] = \"submenu\"
        elif line.startswith(\"MENUITEM=\"):
            name = line.split(\"=\", 1)[1].split(\",\", 1)[0]
            blocks[current][\"items\"].append(name)
            blocks[current][\"kind\"][name] = \"item\"
        elif line.startswith(\"MENUDEFAULT=\"):
            blocks[current][\"default\"] = line.split(\"=\", 1)[1].split(\",\", 1)[0]
    return blocks

def check_menu(text, preferred):
    blocks = parse_menus(text)
    menus = {name: block for name, block in blocks.items() if block[\"items\"] or block[\"default\"]}
    assert \"MENU\" in menus
    for name, block in menus.items():
        assert block[\"default\"] in block[\"items\"], (name, block[\"default\"], block[\"items\"])
        assert len(block[\"items\"]) <= 9, (name, len(block[\"items\"]))
        for item, kind in block[\"kind\"].items():
            assert item in blocks, item
    here = \"MENU\"
    seen = set()
    while True:
        block = menus[here]
        nxt = block[\"default\"]
        assert nxt in block[\"items\"]
        if block[\"kind\"][nxt] == \"item\":
            assert nxt == preferred, (nxt, preferred)
            break
        assert nxt not in seen
        seen.add(nxt)
        here = nxt

profiles = [
    {\"name\":\"ms-full\",\"os\":\"msdos622\",\"cpu\":\"486\",\"memory_kb\":16384,\"sound\":\"sb16\",\"network\":\"ne2000\",\"mouse\":\"ps2\",\"cdrom\":True,\"games\":[{\"name\":\"DOOM\",\"memory\":\"ems\",\"mouse\":True,\"cdrom\":False,\"sound\":True}]},
    {\"name\":\"w98-full\",\"os\":\"win98dos\",\"cpu\":\"pentium\",\"memory_kb\":32768,\"sound\":\"sb16\",\"network\":\"rtl8139\",\"mouse\":\"ps2\",\"cdrom\":True,\"games\":[{\"name\":\"DOOM\",\"memory\":\"ems\",\"mouse\":True,\"cdrom\":False,\"sound\":True}]},
    {\"name\":\"ms-286\",\"os\":\"msdos622\",\"cpu\":\"286\",\"memory_kb\":2048,\"sound\":\"none\",\"network\":\"none\",\"mouse\":\"serial\",\"cdrom\":False},
    {\"name\":\"ms-xt\",\"os\":\"msdos622\",\"cpu\":\"8086\",\"memory_kb\":640,\"sound\":\"none\",\"network\":\"none\",\"mouse\":\"none\",\"cdrom\":False},
    {\"name\":\"ms-later\",\"os\":\"msdos622\",\"cpu\":\"486\",\"memory_kb\":16384,\"sound\":\"sb16\",\"network\":\"ne2000\",\"mouse\":\"ps2\",\"cdrom\":True,\"menu_choices\":[\"EMSM\",\"EMSN\",\"XMSMC\",\"XMSM\",\"NET\"]},
    {\"name\":\"w98-direct\",\"os\":\"win98dos\",\"cpu\":\"486\",\"memory_kb\":16384,\"sound\":\"sb16\",\"network\":\"ne2000\",\"mouse\":\"ps2\",\"cdrom\":True,\"menu_choices\":[\"NET\",\"SAFE\",\"MAXMEM\"]},
]
for raw in profiles:
    profile = mod.normalize_profile(raw)
    choices = mod.build_choices(profile)
    preferred = mod.preferred_choice_id(choices)
    text = mod.generate_files(profile)[2][\"CONFIG.SYS\"]
    check_menu(text, preferred)
    if raw[\"name\"] == \"ms-full\":
        assert \"MENUDEFAULT=EMSMENU,15\" in text
        assert \"[EMSMENU]\" in text
    if raw[\"name\"] == \"ms-later\":
        top = text.split(\"[XMSMENU]\", 1)[0]
        sub = text.split(\"[XMSMENU]\", 1)[1].split(\"\\n[\", 1)[0]
        assert \"MENUDEFAULT=XMSMENU,15\" in top
        assert \"MENUDEFAULT=XMSMC,15\" in sub
        assert \"MENUDEFAULT=EMSMC,15\" not in text
"'
check "MS-DOS 286 profile still loads HIMEM.SYS" \
  'grep -q "HIMEM.SYS" "${T}/out-ms/CONFIG.SYS"'
check "generated startup files do not probe A: or rewrite the boot menu" \
  '"${PYTHON}" -c "
from pathlib import Path
roots = [Path(\"${T}/out-fd\"), Path(\"${T}/out-ms\"), Path(\"${T}/out-98\")]
for root in roots:
    for path in root.iterdir():
        text = path.read_text(errors=\"replace\")
        assert \"A:\\\\\" not in text and \"A:/\" not in text, path.name
        if path.name not in (\"CONFIG.SYS\", \"AUTOEXEC.BAT\", \"FDCONFIG.SYS\", \"FDAUTO.BAT\", \"MEMSAVE.BAT\"):
            continue
        upper = text.upper().replace(\" \", \"\")
        assert \"COPY\" not in upper or (\"FDCONFIG.SYS\" not in upper and \"CONFIG.SYS\" not in upper), path.name
"'
check "basic memory does not offer UDVD2 without XMS" \
  'cli generate office-486 --out "${T}/out-fd-basic" --force && grep -q "Basic memory, mouse" "${T}/out-fd-basic/FDCONFIG.SYS" && ! grep -q "Basic memory, mouse and CD-ROM" "${T}/out-fd-basic/FDCONFIG.SYS"'
check "a chosen FreeDOS menu can include a choice left out by default" \
  'printf "%s\n" "{\"name\":\"picked\",\"os\":\"freedos\",\"cpu\":\"486\",\"memory_kb\":16384,\"sound\":\"sb16\",\"network\":\"ne2000\",\"mouse\":\"ps2\",\"cdrom\":true,\"menu_choices\":[\"EMSN\",\"XMSMC\",\"SAFE\"]}" > "${T}/picked.json" && cli generate "${T}/picked.json" --out "${T}/out-picked" && grep -q "EMS, neither mouse nor CD-ROM" "${T}/out-picked/FDCONFIG.SYS" && ! grep -q "Most free memory" "${T}/out-picked/FDCONFIG.SYS" && grep -q "MENUDEFAULT=2,15" "${T}/out-picked/FDCONFIG.SYS"'

echo "== validation"
printf '%s\n' '{"name":"../etc","os":"freedos","cpu":"486","memory_kb":4096}' > "${T}/bad-name.json"
printf '%s\n' '{"name":"badpc","os":"freedos","cpu":"486","memory_kb":4096,"sound":"sb16","blaster":"A220 I5 D1 H5 P330 T6 & DEL C:"}' > "${T}/bad-blast.json"
printf '%s\n' '{"name":"badpc2","os":"freedos","cpu":"486","memory_kb":4096,"himem_path":"C:\\FDOS\\..\\WINDOWS\\HIMEM.SYS"}' > "${T}/bad-path.json"
check "reject path traversal profile name" '! cli save "${T}/bad-name.json"'
check "reject injected blaster line" '! cli generate "${T}/bad-blast.json" --out "${T}/bad"'
check "reject DOS path with parent segments" '! cli generate "${T}/bad-path.json" --out "${T}/bad2"'

echo "== images"
check "floppy image is 1.44MB and contains CONFIG files" \
  'cli floppy office-486 --out "${T}/fd.img" && test "$(stat -c%s "${T}/fd.img")" = "1474560" && mdir -i "${T}/fd.img" ::FDCONFIG.SYS >/dev/null && mdir -i "${T}/fd.img" ::INSTALL.BAT >/dev/null'
check "disk image contains startup files" \
  'cli disk office-486 --out "${T}/fd.dsk" && mdir -i "${T}/fd.dsk" ::FDCONFIG.SYS >/dev/null && mdir -i "${T}/fd.dsk" ::FDAUTO.BAT >/dev/null'
check "floppy is refused if the image already exists" \
  '! cli floppy office-486 --out "${T}/fd.img"'

echo "== MEM report"
cat > "${T}/MEMRPT.TXT" <<'EOF'
Modules using memory below 1 MB:

  Name           Total       Conventional   Upper Memory
  --------  ----------------   ----------------   ----------------
  MSDOS       16,813   (16K)     16,813   (16K)          0    (0K)
  CTMOUSE      3,200    (3K)      3,200    (3K)          0    (0K)
  Free       612,400  (598K)    612,400  (598K)          0    (0K)

Memory Summary:
  Largest executable program size       612,384   (598K)
EOF
check "MEM suggest quotes measured figures only" \
  'cli mem-suggest office-486 "${T}/MEMRPT.TXT" > "${T}/mem.out" && grep -q "612384" "${T}/mem.out" && grep -q "612400" "${T}/mem.out" && grep -q "unmeasured figures claimed: none" "${T}/mem.out" && ! grep -q "615KB" "${T}/mem.out"'
printf '%s\n' 'not a mem report' > "${T}/empty-mem.txt"
check "MEM parser rejects a report with no figures" \
  '! cli mem-suggest office-486 "${T}/empty-mem.txt"'

echo "== web validation"
PORT=18128
DOS_STARTUP_ROOT="${ROOT}" "${PYTHON}" "${BIN}" --root "${ROOT}" serve --host 127.0.0.1 --port "${PORT}" >"${T}/web.log" 2>&1 &
WEB_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -sf "http://127.0.0.1:${PORT}/" >/dev/null; then
    break
  fi
  sleep 0.2
done
check "web home page loads" \
  'curl -sf "http://127.0.0.1:${PORT}/" | grep -q "DOS startup builder"'
check "web schema is JSON" \
  'curl -sf "http://127.0.0.1:${PORT}/schema.json" | grep -q "win98dos"'
check "web rejects a traversal profile name" \
  'curl -s -o "${T}/trav.html" -w "%{http_code}" -X POST --data "name=../x&os=freedos&cpu=486&memory_kb=4096" "http://127.0.0.1:${PORT}/save" | grep -q 400'
check "web profile page lists each choice once" \
  'curl -sf "http://127.0.0.1:${PORT}/profile?name=office-486" > "${T}/prof.html" && grep -q "EMS, mouse and CD-ROM" "${T}/prof.html" && ! grep -q "1. 1. EMS" "${T}/prof.html" && grep -q "left out to stay within 9" "${T}/prof.html" && grep -q "Default choice: EMS, mouse and CD-ROM" "${T}/prof.html"'
check "web page uses friendly labels and a phone viewport" \
  'curl -sf "http://127.0.0.1:${PORT}/" > "${T}/home.html" && grep -q "MS-DOS 6.22" "${T}/home.html" && grep -q "Memory (MB)" "${T}/home.html" && grep -q "viewport" "${T}/home.html" && grep -q "SCSI" "${T}/home.html"'
check "web generate asks before replacing an existing folder" \
  'curl -sf -X POST --data "name=office-486" "http://127.0.0.1:${PORT}/generate" >/dev/null; curl -s -X POST --data "name=office-486" "http://127.0.0.1:${PORT}/generate" | grep -q "Replace existing files"'
check "generated driver notes do not point at Phil's Computer Lab" \
  '! grep -qi "philscomputerlab" "${T}/out-fd/DRIVERS.TXT"'
kill "${WEB_PID}" 2>/dev/null || true
wait "${WEB_PID}" 2>/dev/null || true

echo
echo "Passed: ${PASS}  Failed: ${FAIL}  Skipped: ${SKIP}"
if [ "${FAIL}" -ne 0 ]; then
  exit 1
fi
exit 0
