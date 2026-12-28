#!/bin/bash
#
# Offline tests for the CBM Tape Pi & Cassette Audio Tools module.
# Renders helper / converter / web / systemd / firewalld templates, converts
# TAP / T64 / TZX / CAS samples to WAV, lists tapes, and hits the HTTP/1.0
# player. No root, sound card, Commodore, or commercial tape dumps required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-cbm-tape.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_cbm_tape"
PB="${REPO}/ansible/install_cbm_tape.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
HTTP_PID=""
cleanup() {
  if [ -n "${HTTP_PID}" ]; then
    kill "${HTTP_PID}" >/dev/null 2>&1 || true
    wait "${HTTP_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
}
trap cleanup EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
COMMODORE="${RN_PATH}/commodore/tapes"
CASSETTE="${RN_PATH}/cassette"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/cbm_tape" \
  "${COMMODORE}/c64" "${CASSETTE}/zxspectrum" "${CASSETTE}/msx" "${CASSETTE}/wav" \
  "${T}/etc/retronas" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${COMMODORE}" "${CASSETTE}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, commodore, cassette, extra = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    cbm_tape_commodore_path=commodore,
    cbm_tape_cassette_path=cassette,
    cbm_tape_web_enable=True,
    cbm_tape_web_host="0.0.0.0",
    cbm_tape_web_port=8121,
    cbm_tape_alsa_device="default",
    cbm_tape_gpio_enable=False,
    cbm_tape_gpio_read=11,
    cbm_tape_gpio_write=10,
    cbm_tape_gpio_sense=9,
    cbm_tape_gpio_motor=25,
    cbm_tape_motor_asserted="0",
    cbm_tape_gpio_selected="",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper script renders" \
  'render "${TPL}/retronas-cassette.sh.j2" "${T}/retronas-cassette.sh" && chmod +x "${T}/retronas-cassette.sh"'
check "python converter renders" \
  'render "${TPL}/retronas-cassette.py.j2" "${T}/retronas-cassette.py" && chmod +x "${T}/retronas-cassette.py"'
check "web server renders" \
  'render "${TPL}/retronas-cassette-web.py.j2" "${T}/retronas-cassette-web.py" && chmod +x "${T}/retronas-cassette-web.py"'
check "helper config renders" \
  'render "${TPL}/cassette.conf.j2" "${T}/cassette.conf" && grep -q "^CASSETTE_WEB_PORT=\"8121\"$" "${T}/cassette.conf"'
check "GPIO config renders" \
  'render "${TPL}/cbmtapepi.conf.j2" "${T}/cbmtapepi.conf" && grep -q "^CBMTAPEPI_GPIO_MOTOR=\"25\"$" "${T}/cbmtapepi.conf"'
check "web systemd unit renders" \
  'render "${TPL}/retronas-cassette-web.service.j2" "${T}/retronas-cassette-web.service"'
check "GPIO systemd unit renders" \
  'render "${TPL}/retronas-cbmtapepi-gpio.service.j2" "${T}/retronas-cbmtapepi-gpio.service"'
check "HTTP firewalld service renders" \
  'render "${TPL}/retronas-cassette-web.xml.j2" "${T}/retronas-cassette-web.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-cassette-web.xml.j2" "${T}/retronas-cassette-web-zones.xml"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${CASSETTE}/README.txt"'
check "web unit listens on TCP 8121" \
  'grep -q -- "--port 8121" "${T}/retronas-cassette-web.service" && grep -q "retronas-cassette-web.py" "${T}/retronas-cassette-web.service"'
check "firewalld XML opens TCP 8121" \
  'grep -q "port=\"8121\"" "${T}/retronas-cassette-web.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-cassette-web.xml"'
check "zones firewalld XML opens TCP 8121" \
  'grep -q "port=\"8121\"" "${T}/retronas-cassette-web-zones.xml"'
check "firewalld XML does not open a UDP port" \
  '! grep -q "protocol=\"udp\"" "${T}/retronas-cassette-web.xml"'
check "GPIO config stays disabled by default" \
  'grep -q "^CBMTAPEPI_GPIO_ENABLE=\"0\"$" "${T}/cbmtapepi.conf"'

mkdir -p "${RN_ROOT}/bin"
cp "${T}/retronas-cassette.sh" "${RN_ROOT}/bin/retronas-cassette"
cp "${T}/retronas-cassette.py" "${RN_ROOT}/bin/cbm_tape/retronas-cassette.py"
cp "${T}/retronas-cassette-web.py" "${RN_ROOT}/bin/cbm_tape/retronas-cassette-web.py"
chmod +x "${RN_ROOT}/bin/retronas-cassette" "${RN_ROOT}/bin/cbm_tape/"*

echo "== sample images"
"${PYTHON}" - "${COMMODORE}/c64" "${CASSETTE}/zxspectrum" "${CASSETTE}/msx" "${CASSETTE}/wav" <<'PY'
import os, struct, sys, wave
c64, zx, msx, wavdir = sys.argv[1:5]

# Minimal Commodore TAP v0: header + a handful of pulses.
pulses = bytes([0x30, 0x30, 0x42, 0x30, 0x56, 0x42] * 40)
tap = b"C64-TAPE-RAW" + bytes([0, 0, 0, 0]) + struct.pack("<I", len(pulses)) + pulses
open(os.path.join(c64, "demo.tap"), "wb").write(tap)

# Minimal T64 with one PRG.
prg_body = bytes([0x00, 0xC0, 0xA9, 0x01, 0x8D, 0x20, 0xD0, 0x60])  # load $C000
t64 = bytearray(64 + 32 + len(prg_body) - 2)
sig = b"C64S tape file"
t64[0:len(sig)] = sig
struct.pack_into("<H", t64, 0x20, 0x0100)
struct.pack_into("<H", t64, 0x22, 1)
struct.pack_into("<H", t64, 0x24, 1)  # used entries at $24
t64[0x28:0x2C] = b"DEMO"
entry = 64
t64[entry] = 1
t64[entry + 1] = 0x82
struct.pack_into("<H", t64, entry + 2, 0xC000)
struct.pack_into("<H", t64, entry + 4, 0xC000 + len(prg_body) - 2)
struct.pack_into("<I", t64, entry + 8, 96)
t64[entry + 16:entry + 20] = b"DEMO"
t64[96:] = prg_body[2:]
open(os.path.join(c64, "demo.t64"), "wb").write(t64)

# Minimal TZX: header + standard speed data block.
payload = bytes([0x00, 0x03, 0x01, 0x02, 0x03, 0x03])
tzx = b"ZXTape!" + bytes([0x1A, 1, 20, 0x10]) + struct.pack("<HH", 100, len(payload)) + payload
open(os.path.join(zx, "demo.tzx"), "wb").write(tzx)

# Minimal MSX CAS.
cas = bytes([0x1F, 0xA6, 0xDE, 0xBA, 0xCC, 0x13, 0x7D, 0x74]) + b"TESTCASSETTEDATA"
open(os.path.join(msx, "demo.cas"), "wb").write(cas)

# Tiny WAV for list/play conversion passthrough.
path = os.path.join(wavdir, "tone.wav")
with wave.open(path, "wb") as wav:
    wav.setnchannels(1)
    wav.setsampwidth(1)
    wav.setframerate(44100)
    wav.writeframes(bytes([128] * 4410))
print("samples ok")
PY
check "sample TAP T64 TZX CAS WAV written" \
  '[ -f "${COMMODORE}/c64/demo.tap" ] && [ -f "${COMMODORE}/c64/demo.t64" ] && [ -f "${CASSETTE}/zxspectrum/demo.tzx" ] && [ -f "${CASSETTE}/msx/demo.cas" ] && [ -f "${CASSETTE}/wav/tone.wav" ]'

echo "== conversion"
check "TAP converts to WAV" \
  '"${PYTHON}" "${T}/retronas-cassette.py" to-wav "${COMMODORE}/c64/demo.tap" -o "${T}/demo-tap.wav" && "${PYTHON}" -c "import wave; w=wave.open(\"${T}/demo-tap.wav\"); assert w.getnchannels()==1 and w.getnframes()>100"'
check "T64 converts to WAV" \
  '"${PYTHON}" "${T}/retronas-cassette.py" to-wav "${COMMODORE}/c64/demo.t64" -o "${T}/demo-t64.wav" && "${PYTHON}" -c "import wave; w=wave.open(\"${T}/demo-t64.wav\"); assert w.getnframes()>100"'
check "TZX converts to WAV" \
  '"${PYTHON}" "${T}/retronas-cassette.py" to-wav "${CASSETTE}/zxspectrum/demo.tzx" -o "${T}/demo-tzx.wav" && "${PYTHON}" -c "import wave; w=wave.open(\"${T}/demo-tzx.wav\"); assert w.getnframes()>100"'
check "CAS converts to WAV" \
  '"${PYTHON}" "${T}/retronas-cassette.py" to-wav "${CASSETTE}/msx/demo.cas" -o "${T}/demo-cas.wav" && "${PYTHON}" -c "import wave; w=wave.open(\"${T}/demo-cas.wav\"); assert w.getnframes()>100"'
check "WAV passthrough conversion" \
  '"${PYTHON}" "${T}/retronas-cassette.py" to-wav "${CASSETTE}/wav/tone.wav" -o "${T}/tone-out.wav" && "${PYTHON}" -c "import wave; w=wave.open(\"${T}/tone-out.wav\"); assert w.getnframes()==4410"'
check "converted TAP WAV starts with RIFF" \
  'head -c 4 "${T}/demo-tap.wav" | grep -q RIFF'

echo "== helper CLI"
export CASSETTE_CONF="${T}/cassette.conf"
export CBMTAPEPI_CONF="${T}/cbmtapepi.conf"
export CASSETTE_SKIP_SYSTEMD=1
# Point the rendered helper at the temp tree.
sed -i "s|${RN_ROOT}/bin/cbm_tape/retronas-cassette.py|${T}/retronas-cassette.py|" "${T}/retronas-cassette.sh"
run_helper() { bash "${T}/retronas-cassette.sh" "$@"; }

check "status reports folders and port 8121" \
  'run_helper status >"${T}/status.out" && grep -q "commodore tapes:" "${T}/status.out" && grep -q "8121" "${T}/status.out" && grep -q "alsa device:" "${T}/status.out"'
check "list shows TAP TZX CAS WAV" \
  'run_helper list >"${T}/list.out" && grep -q "demo.tap" "${T}/list.out" && grep -q "demo.tzx" "${T}/list.out" && grep -q "demo.cas" "${T}/list.out" && grep -q "tone.wav" "${T}/list.out"'
check "helper to-wav converts TAP" \
  'run_helper to-wav "${COMMODORE}/c64/demo.tap" >"${T}/towav.out" && grep -q "demo.wav" "${T}/towav.out" && [ -f "${COMMODORE}/c64/demo.wav" ]'
check "web-info prints TCP 8121" \
  'run_helper web-info >"${T}/webinfo.out" && grep -q ":8121/" "${T}/webinfo.out" && grep -q "/play?file=" "${T}/webinfo.out"'
check "duplicated menu args still run status" \
  'run_helper status status pause </dev/null >"${T}/status2.out" && grep -q "cassette:" "${T}/status2.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'
check "to-wav without a file exits 2" \
  'run_helper to-wav >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== HTTP/1.0 player"
HTTP_PORT=18121
"${PYTHON}" "${T}/retronas-cassette-web.py" --host 127.0.0.1 --port "${HTTP_PORT}" \
  --helper "${T}/retronas-cassette.sh" --device default \
  --root "${COMMODORE}" --root "${CASSETTE}" \
  >"${T}/http.log" 2>&1 &
HTTP_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done
check "HTTP health endpoint" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "RetroNAS cassette"'
check "HTTP index lists demo.tap" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/" | grep -q "demo.tap"'
check "HTTP list includes TZX" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/list" | grep -q "demo.tzx"'
check "HTTP web-info mentions cassette" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/web-info" | grep -q "cassette"'
check "HTTP rejects path traversal" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HTTP_PORT}/play?file=../../etc/passwd"); [ "${code}" = "404" ]'
check "HTTP play of a missing tape is 404" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HTTP_PORT}/play?file=no-such.tap"); [ "${code}" = "404" ]'
check "HTTP uses HTTP/1.0" \
  'curl -sI "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "HTTP/1.0"'
kill "${HTTP_PID}" >/dev/null 2>&1 || true
wait "${HTTP_PID}" 2>/dev/null || true
HTTP_PID=""

echo "== playbook, menu, files"
check "cbm_tape.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/cbm_tape.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/cbm_tape.json"))["menu"]
assert menu["id"] == "cbm_tape"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "cbm_tape"
assert titles["Status"]["command"] == "cbm_tape"
assert titles["Status"]["args"].startswith("status")
assert titles["List Tapes"]["args"].startswith("list")
assert titles["Web Info"]["args"].startswith("web-info")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "cbm_tape"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_cbm_tape.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_cbm_tape")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "cbm_tape"
text = open(repo + "/ansible/install_cbm_tape.yml").read()
assert "commodore/tapes" in text
assert "retronas-cassette" in text
assert "retronas-cassette-web" in text
assert "sox" in text and "alsa-utils" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-cassette-web.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "cbm_tape"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu+playbook ok")
PY
check "menu JSON, install index 130, templates, tape paths" '[ $? -eq 0 ]'
check "docs describe Datasette wiring, conversion, and the helper" \
  'grep -q "CBM Tape Pi" "${REPO}/doc/cbm_tape.md" && grep -q "Datasette" "${REPO}/doc/cbm_tape.md" && grep -q ".tzx" "${REPO}/doc/cbm_tape.md" && grep -q "retronas-cassette" "${REPO}/doc/cbm_tape.md" && grep -q "8121" "${REPO}/doc/cbm_tape.md" && grep -q "3.5 mm" "${REPO}/doc/cbm_tape.md"'
check "README documents the cassette module" \
  'grep -q "CBM Tape Pi" "${REPO}/README.md" && grep -q "retronas-cassette" "${REPO}/README.md" && grep -q "8121" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_cbm_tape_web_port: 8121" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_cbm_tape_commodore_path" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_cbm_tape_web_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_cbm_tape_gpio_motor" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the helper, web unit, and folders" \
  'grep -q "retronas-cassette" "${PB}" && grep -q "retronas-cassette-web" "${PB}" && grep -q "commodore/tapes" "${PB}" && grep -q "alsa-utils" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/cbm_tape.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_cbm_tape.yml is valid YAML" \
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
  check "ansible-playbook --syntax-check install_cbm_tape.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_cbm_tape.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/zones.err") || { cat "${T}/zones.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-cassette.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

check "helper script passes bash -n" 'bash -n "${T}/retronas-cassette.sh"'
check "python converter compiles" '"${PYTHON}" -m py_compile "${T}/retronas-cassette.py"'
check "web server compiles" '"${PYTHON}" -m py_compile "${T}/retronas-cassette-web.py"'

echo
echo "CBM TAPE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
