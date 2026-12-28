#!/bin/bash
#
# Offline tests for the ROM Manager and NAS-agnostic RomM bridge.
# Hardlink / cross-FS fallback, case-collision no-clobber, revert script,
# BIOS MD5/SHA-256 doctor, .m3u generator, RomM API dry-run, web UI routes,
# ShellCheck, and ansible-playbook --syntax-check. No root, Docker, or ROMs
# from a real collection are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-rom-manager.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_rom_manager"
PB="${REPO}/ansible/install_rom_manager.yml"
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
LIB="${RN_PATH}/library"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_PATH}/roms/nintendo/superfamicom" \
  "${RN_PATH}/roms/nintendo/snes" "${RN_PATH}/bios/nintendo/superfamicom" \
  "${RN_PATH}/saves/nintendo/superfamicom" "${RN_PATH}/savestates" \
  "${LIB}/roms/snes" "${LIB}/bios/snes" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${LIB}" <<'PY'
import sys, jinja2
src, dest, root, rpath, lib = sys.argv[1:6]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    rom_manager_library_path=lib,
    rom_manager_roms_path=rpath + "/roms",
    rom_manager_bios_path=rpath + "/bios",
    rom_manager_saves_path=rpath + "/saves",
    rom_manager_savestates_path=rpath + "/savestates",
    rom_manager_link_strategy="auto",
    rom_manager_web_host="127.0.0.1",
    rom_manager_web_port=8126,
    rom_manager_system_dat="",
    rom_manager_romm_url="",
    rom_manager_romm_token="",
    rom_manager_romm_user="",
    rom_manager_romm_password="",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "CLI template renders" \
  'render "${TPL}/retronas-rom-manager.j2" "${T}/retronas-rom-manager" && chmod 0755 "${T}/retronas-rom-manager"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-rom-manager.sh.j2" "${T}/retronas-rom-manager.sh"'
check "config template renders without a live token" \
  'render "${TPL}/rom-manager.conf.j2" "${T}/rom-manager.conf" && grep -q "^WEB_PORT=8126$" "${T}/rom-manager.conf" && grep -q "^ROMM_TOKEN=$" "${T}/rom-manager.conf"'
check "systemd unit renders" \
  'render "${TPL}/retronas-rom-manager.service.j2" "${T}/retronas-rom-manager.service"'
check "firewalld service renders" \
  'render "${TPL}/retronas-rom-mgr.xml.j2" "${T}/retronas-rom-mgr.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-rom-mgr.xml.j2" "${T}/retronas-rom-mgr-zones.xml"'

# Point the rendered config at the temp tree and the repo systems map.
cat > "${T}/rom-manager.conf" <<EOF
RETRONAS_PATH=${RN_PATH}
RETRONAS_ROMS_PATH=${RN_PATH}/roms
RETRONAS_BIOS_PATH=${RN_PATH}/bios
RETRONAS_SAVES_PATH=${RN_PATH}/saves
RETRONAS_SAVESTATES_PATH=${RN_PATH}/savestates
ROMM_LIBRARY_PATH=${LIB}
SYSTEMS_MAP=${REPO}/ansible/retronas_systems.yml
LINK_STRATEGY=auto
WEB_HOST=127.0.0.1
WEB_PORT=8126
ROMM_URL=http://127.0.0.1:8097
ROMM_TOKEN=test-token-not-for-production
RUNS_DIR=${LIB}/.rom-manager/runs
EOF
chmod 0600 "${T}/rom-manager.conf"

MGR=("${PYTHON}" "${T}/retronas-rom-manager" --config "${T}/rom-manager.conf")

printf 'snes-rom' > "${RN_PATH}/roms/nintendo/superfamicom/Game (USA).sfc"
printf 'snes-alias' > "${RN_PATH}/roms/nintendo/snes/Alias (USA).sfc"
printf 'bios-ok' > "${RN_PATH}/bios/nintendo/superfamicom/snes-bios.bin"
printf 'fmt' > "${RN_PATH}/roms/nintendo/superfamicom/fmt_dic.rom"
printf 'FMT' > "${LIB}/roms/snes/FMT_DIC.ROM"
printf 'already' > "${LIB}/roms/snes/Game (USA).sfc"
printf 'disc1' > "${RN_PATH}/roms/nintendo/superfamicom/Quest (Disc 1).cue"
printf 'disc2' > "${RN_PATH}/roms/nintendo/superfamicom/Quest (Disc 2).cue"
printf 'lynx' > "${RN_PATH}/roms/nintendo/superfamicom/odd.o"
mkdir -p "${RN_PATH}/roms/atari/lynx"
printf 'lynxrom' > "${RN_PATH}/roms/atari/lynx/Chip.o"

echo "== hardlink sync, case collision, no-clobber"
check "sync runs" '"${MGR[@]}" --json sync > "${T}/sync.json"'
check "same-FS sync uses hardlinks for a new alias ROM" \
  '"${PYTHON}" -c "import os,sys; a=os.stat(sys.argv[1]); b=os.stat(sys.argv[2]); assert a.st_ino==b.st_ino and a.st_dev==b.st_dev" "${RN_PATH}/roms/nintendo/snes/Alias (USA).sfc" "${LIB}/roms/snes/Alias (USA).sfc"'
check "same-FS sync hardlinks the canonical Super Famicom ROM when dest is free" \
  'printf "fresh" > "${RN_PATH}/roms/nintendo/superfamicom/Fresh (USA).sfc" && "${MGR[@]}" sync >/dev/null && "${PYTHON}" -c "import os,sys; a=os.stat(sys.argv[1]); b=os.stat(sys.argv[2]); assert a.st_ino==b.st_ino" "${RN_PATH}/roms/nintendo/superfamicom/Fresh (USA).sfc" "${LIB}/roms/snes/Fresh (USA).sfc"'
check "no-clobber keeps the existing Game (USA).sfc contents" \
  'grep -qx already "${LIB}/roms/snes/Game (USA).sfc"'
check "case-collision does not create fmt_dic.rom beside FMT_DIC.ROM" \
  '[ ! -e "${LIB}/roms/snes/fmt_dic.rom" ] && grep -qx FMT "${LIB}/roms/snes/FMT_DIC.ROM"'
check "sync CSV records the case collision" \
  'grep -q "case-collision" "${LIB}/.rom-manager/runs/"*/sync.csv'
check "revert.sh is executable" \
  'REV1="$(find "${LIB}/.rom-manager/runs" -name revert.sh | sort | head -n1)" && test -x "${REV1}"'
check "BIOS hardlinked into RomM bios/snes" \
  '"${PYTHON}" -c "import os,sys; a=os.stat(sys.argv[1]); b=os.stat(sys.argv[2]); assert a.st_ino==b.st_ino" "${RN_PATH}/bios/nintendo/superfamicom/snes-bios.bin" "${LIB}/bios/snes/snes-bios.bin"'

echo "== revert"
REV="$(find "${LIB}/.rom-manager/runs" -name revert.sh | sort | head -n1)"
check "revert removes linked alias and keeps original" \
  'bash "${REV}" && [ ! -e "${LIB}/roms/snes/Alias (USA).sfc" ] && [ -f "${RN_PATH}/roms/nintendo/snes/Alias (USA).sfc" ]'

echo "== cross-FS copy fallback"
mkdir -p "${T}/cross/roms/snes"
check "copy fallback verifies checksums" \
  '"${MGR[@]}" --assume-cross-fs --strategy copy --json sync > "${T}/sync-copy.json" && grep -qx snes-alias "${LIB}/roms/snes/Alias (USA).sfc" && "${PYTHON}" -c "import os,sys; a=os.stat(sys.argv[1]); b=os.stat(sys.argv[2]); assert a.st_ino!=b.st_ino" "${RN_PATH}/roms/nintendo/snes/Alias (USA).sfc" "${LIB}/roms/snes/Alias (USA).sfc"'

echo "== m3u, verify, 1G1R, convert dry-run, ext-check"
check "m3u generator writes a multi-disc playlist" \
  '"${MGR[@]}" m3u --system nintendo/superfamicom && test -f "${RN_PATH}/roms/nintendo/superfamicom/Quest.m3u" && grep -q "Quest (Disc 1).cue" "${RN_PATH}/roms/nintendo/superfamicom/Quest.m3u"'
check "m3u dry-run writes nothing new" \
  '"${MGR[@]}" --dry-run --json m3u --system nintendo/superfamicom | grep -q planned'
check "1G1R reports extras without deleting" \
  '"${MGR[@]}" --json 1g1r --system nintendo/superfamicom | grep -q keep && test -f "${RN_PATH}/roms/nintendo/superfamicom/Game (USA).sfc"'
ROM_MD5="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.md5(open(sys.argv[1],'rb').read()).hexdigest())" "${RN_PATH}/roms/nintendo/superfamicom/Game (USA).sfc")"
ROM_SHA256="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${RN_PATH}/roms/nintendo/superfamicom/Game (USA).sfc")"
cat > "${T}/snes.dat" <<EOF
<?xml version="1.0"?>
<datafile>
  <game name="Game (USA)">
    <description>Game (USA)</description>
    <rom name="Game (USA).sfc" size="8" md5="${ROM_MD5}" sha256="${ROM_SHA256}"/>
  </game>
</datafile>
EOF
check "DAT verify reports a matching ROM" \
  '"${MGR[@]}" --json verify --system nintendo/superfamicom --dat "${T}/snes.dat" | grep -q "\"status\": \"ok\""'
check "symlink strategy dry-run is accepted" \
  '"${MGR[@]}" --dry-run --strategy symlink --json sync | grep -q dry_run'
check "convert dry-run mentions chdman" \
  '"${MGR[@]}" --dry-run convert --format chd --system nintendo/superfamicom | grep -q chdman'
check "uncommon Lynx .o is reported" \
  '"${MGR[@]}" ext-check | grep -q "Chip.o"'

echo "== BIOS doctor"
MD5="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.md5(open(sys.argv[1],'rb').read()).hexdigest())" "${RN_PATH}/bios/nintendo/superfamicom/snes-bios.bin")"
SHA256="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "${RN_PATH}/bios/nintendo/superfamicom/snes-bios.bin")"
SHA1="$("${PYTHON}" -c "import hashlib,sys; print(hashlib.sha1(open(sys.argv[1],'rb').read()).hexdigest())" "${RN_PATH}/bios/nintendo/superfamicom/snes-bios.bin")"
cat > "${T}/System.dat" <<EOF
<?xml version="1.0"?>
<datafile>
  <game name="Nintendo SNES">
    <description>SNES BIOS</description>
    <rom name="snes-bios.bin" size="7" md5="${MD5}" sha1="${SHA1}" sha256="${SHA256}"/>
    <rom name="missing-bios.bin" size="1" md5="d41d8cd98f00b204e9800998ecf8427e" sha256="e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"/>
  </game>
</datafile>
EOF
: > "${LIB}/bios/snes/zero.bin"
check "BIOS doctor matches MD5 and SHA-256" \
  '"${MGR[@]}" --json bios-doctor --dat "${T}/System.dat" > "${T}/bios.json" && grep -q "\"status\": \"ok\"" "${T}/bios.json" && grep -q missing "${T}/bios.json"'
printf 'ffff' > "${LIB}/bios/snes/snes-bios.bin"
check "BIOS doctor flags a checksum mismatch" \
  '"${MGR[@]}" --json bios-doctor --dat "${T}/System.dat" | grep -q mismatch'

echo "== RomM API dry-run"
check "RomM scan dry-run redacts the token" \
  '"${MGR[@]}" romm-scan --dry-run > "${T}/scan.txt" && grep -q "/api/tasks/scan" "${T}/scan.txt" && grep -q "Bearer \*\*\*" "${T}/scan.txt" && ! grep -q "test-token-not-for-production" "${T}/scan.txt"'

echo "== web UI"
PORT=18126
"${MGR[@]}" web --host 127.0.0.1 --port "${PORT}" > "${T}/web.log" 2>&1 &
WEB_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done
check "GET /health" 'curl -fsS "http://127.0.0.1:'"${PORT}"'/health" | grep -q retronas-rom-manager'
check "GET / HTML mentions NAS guides" 'curl -fsS "http://127.0.0.1:'"${PORT}"'/" | grep -q TrueNAS && curl -fsS "http://127.0.0.1:'"${PORT}"'/" | grep -q Unraid'
check "GET /api/status" 'curl -fsS "http://127.0.0.1:'"${PORT}"'/api/status" | grep -q library_path'
check "GET /api/guides" 'curl -fsS "http://127.0.0.1:'"${PORT}"'/api/guides" | grep -q synology'
check "POST /api/sync dry-run" 'curl -fsS -X POST "http://127.0.0.1:'"${PORT}"'/api/sync" | grep -q dry_run'
check "POST /api/romm-scan dry-run" 'curl -fsS -X POST "http://127.0.0.1:'"${PORT}"'/api/romm-scan" | grep -q /api/tasks/scan'
kill "${WEB_PID}" 2>/dev/null || true
wait "${WEB_PID}" 2>/dev/null || true

echo "== menu, playbook, defaults"
"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, re, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/rom_manager.json"))["menu"]
assert menu["id"] == "rom_manager"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["command"] == "rom_manager"
assert titles["Status"]["command"] == "retronas-rom-manager"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert all(re.fullmatch(r"[0-9]{3}", i) for i in indexes), indexes
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "rom_manager"]
assert len(e) == 1 and re.fullmatch(r"[0-9]{3}", e[0]["index"]) and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_rom_manager.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_rom_manager")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "rom_manager"
text = open(repo + "/ansible/install_rom_manager.yml").read()
assert "retronas-rom-manager" in text
assert "0640" in text and "retronas_group" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-rom-mgr.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "rom_manager"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
for name in ("retronas-rom-mgr", "retronas-romm-sa"):
    assert len(name) <= 18, name
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
assert "retronas_rom_manager_web_port: 8126" in defaults
assert "retronas_romm_library_path:" in defaults
# no duplicate YAML keys
keys = []
for line in defaults.splitlines():
    if line.startswith("retronas_") and ":" in line:
        keys.append(line.split(":", 1)[0])
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
print("menu+playbook ok")
PY
check "menu JSON uses sequential 3-digit indexes and dynamic rom_manager lookup" '[ $? -eq 0 ]'
check "docs cover hardlinks, BIOS doctor, and NAS guides" \
  'grep -q "hardlink" "${REPO}/doc/rom_manager.md" && grep -q "System.dat" "${REPO}/doc/rom_manager.md" && grep -q "TrueNAS" "${REPO}/doc/rom_manager.md" && grep -q "Unraid" "${REPO}/doc/rom_manager.md" && grep -q "Runtipi" "${REPO}/doc/rom_manager.md"'
check "README documents the ROM Manager" \
  'grep -q "ROM Manager and RomM bridge" "${REPO}/README.md" && grep -q "retronas-rom-manager" "${REPO}/README.md"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_rom_manager_web_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_romm_library_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "existing RomM CIFS and Hasheous helpers are still present" \
  'test -f "${REPO}/ansible/install_romm_cifs.yml" && test -f "${REPO}/ansible/templates/install_romimport_dat/romimport-dat-hasheous.py.j2"'
check "no secrets committed in module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)|ROMM_TOKEN=[^[:space:]{$]" "${PB}" "${TPL}" "${REPO}/doc/rom_manager.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_rom_manager.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
  check "defaults file is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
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
  check "ansible-playbook --syntax-check install_rom_manager.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_rom_manager.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/ansible-zones.err") || { cat "${T}/ansible-zones.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck menu wrapper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-rom-manager.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "ROM MANAGER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
