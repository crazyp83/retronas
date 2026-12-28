#!/bin/bash
#
# Maintainer test for the EmulatorJS module: renders templates with default
# vars, checks Ansible syntax, HTTP endpoints, path-traversal blocking,
# system-to-core mapping, helper pause / duplicated-arg handling, and menu JSON.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_emulatorjs"
PLAY="${REPO}/ansible/install_emulatorjs.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
}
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
    my_name="emulatorjs",
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    emulatorjs_host="0.0.0.0",
    emulatorjs_port=8088,
    emulatorjs_asset_mode="local",
    emulatorjs_cdn="https://cdn.emulatorjs.org/stable/data/",
    emulatorjs_version="4.2.3",
    emulatorjs_assets_dir="/opt/retronas/share/emulatorjs/data",
    emulatorjs_saves_dir="/data/retronas/saves/emulatorjs",
    emulatorjs_roms_dir="/data/retronas/roms",
    emulatorjs_bios_dir="/data/retronas/bios",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
with open(dest, "w") as out:
    out.write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render default vars"
check "emulatorjs-server.py renders" 'render "${TPL}/emulatorjs-server.py.j2" "${T}/emulatorjs-server.py"'
check "emulatorjs.sh renders"        'render "${TPL}/emulatorjs.sh.j2" "${T}/emulatorjs.sh"'
check "service unit renders"         'render "${TPL}/retronas-emulatorjs.service.j2" "${T}/retronas-emulatorjs.service"'
check "firewalld xml renders"        'render "${TPL}/retronas-emulatorjs.xml.j2" "${T}/retronas-emulatorjs.xml"'
check "default vars file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention port 8088" 'grep -q "retronas_emulatorjs_port: 8088" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_emulatorjs_[a-z_]+: \"\{\{ retronas_emulatorjs_" "${PLAY}" && grep -q "emulatorjs_port:" "${PLAY}"'

echo "== syntax"
check "emulatorjs-server.py compiles" '[ -s "${T}/emulatorjs-server.py" ] && "${PYTHON}" -m py_compile "${T}/emulatorjs-server.py"'
check "emulatorjs.sh bash -n"        'bash -n "${T}/emulatorjs.sh"'
check "playbook is valid YAML"       '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_emulatorjs.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi
check "playbook uses ansible.builtin.shell for command -v style checks" \
  '! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "firewalld template is named retronas-emulatorjs" 'grep -q "name: retronas-emulatorjs" "${PLAY}" && [ -f "${TPL}/retronas-emulatorjs.xml.j2" ]'
check "service unit name is retronas-emulatorjs" 'grep -q "retronas-emulatorjs.service" "${PLAY}" && grep -q "^ExecStart=/usr/bin/python3 /opt/retronas/bin/emulatorjs/emulatorjs-server.py " "${T}/retronas-emulatorjs.service"'
check "service default port 8088" 'grep -q -- "--port 8088" "${T}/retronas-emulatorjs.service"'
check "firewall xml opens 8088/tcp" 'grep -q "port=\"8088\"" "${T}/retronas-emulatorjs.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-emulatorjs.xml"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=/data/retronas$" "${T}/retronas-emulatorjs.service"'

echo "== system to core mapping"
map_core() { "${PYTHON}" "${T}/emulatorjs-server.py" --map-system "$1"; }
check "nes -> nes"                 '[ "$(map_core nes)" = "nes" ]'
check "snes -> snes"               '[ "$(map_core snes)" = "snes" ]'
check "gb -> gb"                   '[ "$(map_core gb)" = "gb" ]'
check "gbc -> gb"                  '[ "$(map_core gbc)" = "gb" ]'
check "gba -> gba"                 '[ "$(map_core gba)" = "gba" ]'
check "n64 -> n64"                 '[ "$(map_core n64)" = "n64" ]'
check "nds -> nds"                 '[ "$(map_core nds)" = "nds" ]'
check "genesis -> segaMD"          '[ "$(map_core genesis)" = "segaMD" ]'
check "megadrive -> segaMD"        '[ "$(map_core megadrive)" = "segaMD" ]'
check "sms -> segaMS"              '[ "$(map_core sms)" = "segaMS" ]'
check "gamegear -> segaGG"         '[ "$(map_core gamegear)" = "segaGG" ]'
check "psx -> psx"                 '[ "$(map_core psx)" = "psx" ]'
check "pce -> pce"                 '[ "$(map_core pce)" = "pce" ]'
check "atari2600 -> atari2600"     '[ "$(map_core atari2600)" = "atari2600" ]'
check "nintendo/famicom -> nes"    '[ "$(map_core nintendo/famicom)" = "nes" ]'
check "nintendo/superfamicom -> snes" '[ "$(map_core nintendo/superfamicom)" = "snes" ]'
check "sega/megadrive -> segaMD"   '[ "$(map_core sega/megadrive)" = "segaMD" ]'
check "sony/playstation1 -> psx"   '[ "$(map_core sony/playstation1)" = "psx" ]'
check "nec/pcengine -> pce"        '[ "$(map_core nec/pcengine)" = "pce" ]'
check "atari/2600 -> atari2600"    '[ "$(map_core atari/2600)" = "atari2600" ]'
check "unknown system fails"       '! map_core not-a-system >/dev/null 2>&1'
check "list-systems includes genesis and psx" \
  '"${PYTHON}" "${T}/emulatorjs-server.py" --list-systems | grep -q "^genesis[[:space:]]segaMD" && "${PYTHON}" "${T}/emulatorjs-server.py" --list-systems | grep -q "^psx[[:space:]]psx"'

echo "== helper duplicated-arg and pause handling"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/emulatorjs" "${T}/roms" "${T}/bios" "${T}/saves" "${T}/assets"
cp "${T}/emulatorjs-server.py" "${RN_ROOT}/bin/emulatorjs/emulatorjs-server.py"
# Re-render helper against the temp tree so status/check/list-systems work offline.
"${PYTHON}" - "${TPL}/emulatorjs.sh.j2" "${RN_ROOT}/scripts/emulatorjs.sh" "${RN_ROOT}" "${T}" <<'PY'
import sys, jinja2
src, dest, root, tmp = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    emulatorjs_assets_dir=tmp + "/assets",
    emulatorjs_roms_dir=tmp + "/roms",
    emulatorjs_bios_dir=tmp + "/bios",
    emulatorjs_saves_dir=tmp + "/saves",
    emulatorjs_host="127.0.0.1",
    emulatorjs_port=8088,
    emulatorjs_asset_mode="local",
    emulatorjs_cdn="https://cdn.emulatorjs.org/stable/data/",
    emulatorjs_version="4.2.3",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/scripts/emulatorjs.sh" "${RN_ROOT}/bin/emulatorjs/emulatorjs-server.py"
helper() {
  EMULATORJS_SKIP_SYSTEMD=1 \
  EMULATORJS_SERVER_PY="${RN_ROOT}/bin/emulatorjs/emulatorjs-server.py" \
  EMULATORJS_ASSETS_DIR="${T}/assets" \
  EMULATORJS_ROMS_DIR="${T}/roms" \
  EMULATORJS_BIOS_DIR="${T}/bios" \
  EMULATORJS_SAVES_DIR="${T}/saves" \
    bash "${RN_ROOT}/scripts/emulatorjs.sh" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS EmulatorJS"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "RetroNAS EmulatorJS"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper list-systems list-systems 2>&1)" || true
check "list-systems list-systems prints cores" 'echo "${OUT}" | grep -q "segaMD" && echo "${OUT}" | grep -q "atari2600"'
OUT="$(printf '\n' | helper list-systems list-systems pause 2>&1)" || true
check "list-systems pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

echo "== sync-assets from a local archive"
mkdir -p "${T}/pack/data/cores"
printf 'loader-js-standin\n' > "${T}/pack/data/loader.js"
printf 'core-standin\n' > "${T}/pack/data/cores/fceumm-wasm.data"
"${PYTHON}" - "${T}/pack" "${T}/ejs.zip" <<'PY'
import os, sys, zipfile
src, dest = sys.argv[1:3]
with zipfile.ZipFile(dest, "w") as zf:
    for dirpath, _, files in os.walk(src):
        for name in files:
            full = os.path.join(dirpath, name)
            zf.write(full, os.path.relpath(full, src))
PY
OUT="$(EMULATORJS_ARCHIVE="${T}/ejs.zip" helper sync-assets sync-assets 2>&1)" || true
check "sync-assets extracts loader.js" '[ -f "${T}/assets/loader.js" ] && echo "${OUT}" | grep -q "synced"'
OUT="$(printf '\n' | EMULATORJS_ARCHIVE="${T}/ejs.zip" helper sync-assets sync-assets pause 2>&1)" || true
check "sync-assets pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper check check 2>&1)" || true
check "check succeeds after assets and rom folder exist" 'echo "${OUT}" | grep -q "ok       local EmulatorJS assets"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "emulatorjs"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "111", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "emulatorjs", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/emulatorjs.json"))["menu"]
assert sub["id"] == "emulatorjs"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "emulatorjs"
assert os.path.exists(repo + "/ansible/install_emulatorjs.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "check pause", "sync-assets pause", "list-systems pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-emulatorjs", i
PY
}
check "install.json index 111 and emulatorjs.json" t_menu
check "README documents EmulatorJS" 'grep -q "Optional: EmulatorJS" "${REPO}/README.md" && grep -q "test-emulatorjs.sh" "${REPO}/README.md"'

echo "== live HTTP server"
ROMS="${T}/roms"
mkdir -p "${ROMS}/nintendo/nes" "${ROMS}/sega/megadrive" "${ROMS}/sony/playstation1" "${T}/secret"
printf 'NES-ROM-BYTES' > "${ROMS}/nintendo/nes/Test Game.nes"
printf 'MD-ROM-BYTES' > "${ROMS}/sega/megadrive/Test Drive.md"
printf 'PSX-CUE' > "${ROMS}/sony/playstation1/disc.cue"
printf 'TOP-SECRET' > "${T}/secret/passwd"
# Escape attempts: a symlink inside the ROM folder that points outside.
ln -s "${T}/secret/passwd" "${ROMS}/nintendo/nes/escape.nes"
PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/emulatorjs-server.py" \
  --host 127.0.0.1 --port "${PORT}" \
  --roms-dir "${ROMS}" --bios-dir "${T}/bios" --saves-dir "${T}/saves" \
  --assets-dir "${T}/assets" --asset-mode local \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

t_http() {
  "${PYTHON}" - "http://127.0.0.1:${PORT}" <<'PY'
import json, sys, urllib.error, urllib.request

base = sys.argv[1]

def fetch(path, method="GET", data=None, headers=None):
    req = urllib.request.Request(base + path, data=data, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=3) as resp:
            return resp.status, resp.read(), dict(resp.headers)
    except urllib.error.HTTPError as err:
        return err.code, err.read(), dict(err.headers)

status, body, _ = fetch("/health")
health = json.loads(body)
assert status == 200 and health["status"] == "ok", health
assert health["assets_ready"] is True, health

status, body, _ = fetch("/")
assert status == 200 and b"RetroNAS EmulatorJS" in body, body[:200]
assert b"Nintendo Entertainment System" in body

status, body, _ = fetch("/api/systems")
systems = json.loads(body)["systems"]
by_id = {item["id"]: item for item in systems}
assert by_id["nes"]["core"] == "nes" and by_id["nes"]["rom_count"] >= 1, by_id["nes"]
assert by_id["genesis"]["core"] == "segaMD" and by_id["genesis"]["rom_count"] >= 1, by_id["genesis"]
assert by_id["psx"]["core"] == "psx", by_id["psx"]

status, body, _ = fetch("/api/systems/nes")
nes = json.loads(body)
names = [rom["name"] for rom in nes["roms"]]
assert "Test Game.nes" in names, names
assert "escape.nes" not in names, names

status, body, _ = fetch("/api/map")
mapped = {item["id"]: item["core"] for item in json.loads(body)["systems"]}
assert mapped["megadrive" if "megadrive" in mapped else "genesis"] == "segaMD"
assert mapped["sms"] == "segaMS"

status, body, _ = fetch("/system/nes")
assert status == 200 and b"Test Game.nes" in body

status, body, _ = fetch("/roms/nes/Test%20Game.nes")
assert status == 200 and body == b"NES-ROM-BYTES", body

status, body, _ = fetch("/play/nes/Test%20Game.nes")
assert status == 200 and b"EJS_core" in body and b'"nes"' in body, body[:300]
assert b"/data/loader.js" in body
assert b"EJS_onSaveSave" in body and b"EJS_onSaveState" in body

status, body, _ = fetch("/data/loader.js")
assert status == 200 and b"loader-js-standin" in body

# Path traversal must not leak files outside the ROM / asset / save roots.
for path in (
    "/roms/nes/../../secret/passwd",
    "/roms/nes/%2e%2e/%2e%2e/secret/passwd",
    "/roms/nes/escape.nes",
    "/data/../../secret/passwd",
    "/data/%2e%2e/%2e%2e/secret/passwd",
    "/bios/../../secret/passwd",
    "/saves/../secret/passwd",
    "/saves/nes/../../secret/passwd",
):
    status, body, _ = fetch(path)
    assert status in (400, 404), (path, status, body)
    assert b"TOP-SECRET" not in body, path

# Saves: PUT then GET
status, body, _ = fetch("/saves/nes/Test_Game.srm", method="PUT", data=b"SRAMDATA", headers={"Content-Type": "application/octet-stream"})
assert status == 200, (status, body)
status, body, _ = fetch("/saves/nes/Test_Game.srm")
assert status == 200 and body == b"SRAMDATA", body
status, body, _ = fetch("/saves/nes/Test_Game.state", method="PUT", data=b"STATEDATA", headers={"Content-Type": "application/octet-stream"})
assert status == 200, (status, body)
status, body, _ = fetch("/saves/nes/not-a-save.txt", method="PUT", data=b"nope", headers={"Content-Type": "application/octet-stream"})
assert status in (400, 404), status
PY
}
check "HTTP endpoints, mapping, saves, and path traversal blocking" t_http

echo
echo "EMULATORJS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
