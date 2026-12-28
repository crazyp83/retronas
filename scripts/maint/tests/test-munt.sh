#!/bin/bash
#
# Test of the Munt (MT-32) module: renders the templates in a temporary directory with sample values and checks the
# settings, systemd units, ROM detection, the messages for missing ROMs / sound, the menu JSON and the playbook.
# No root, sound card or Roland ROMs needed: the ROMs are stand-ins, their checksums are only known to the test copy.
#
# Optional, builds the real mt32d with the module's build script (needs cmake, a C++ compiler and libasound2-dev, CXX=g++ if the default compiler
# has no C++ library):
#   MUNT_SRC=/path/to/munt scripts/maint/tests/test-munt.sh
#
#   PYTHON=/path/to/python ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-munt.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_munt"
PLAY="${REPO}/ansible/install_munt.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="f5b968c4faf180c7e687346a4e0ad426eee5f2af"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

render() {
  "${PYTHON}" - "${TPL}/$1.j2" "${T}/$1" "${T}" "${COMMIT}" "${MUNT_SRC:-/nonexistent}" <<'PY'
import sys, jinja2
src, dest, tmp, commit, munt_src = sys.argv[1:]
ctx = dict(
    retronas_path="/data/retronas", retronas_user="retronas", retronas_group="retronas", retronas_root="/opt/retronas",
    munt_rom_dir="/data/retronas/bios/mt32", munt_conf="/opt/retronas/etc/munt.conf", munt_udp_port="1999",
    munt_prefix="/opt/retronas/bin/munt", munt_commit=commit, munt_src=munt_src, munt_midi_src=tmp + "/munt-midi.c",
    munt_udp_src=tmp + "/retronas-munt-udp.c", munt_udp_listen_port="1999", munt_udp_listen_bind="0.0.0.0",
    munt_udp_sysex_reassembly=True, munt_udp_firewall_port="1999",
    )
if src.endswith("install_munt.sh.j2"):
    ctx["munt_prefix"] = tmp + "/prefix"
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in munt.conf munt.sh munt-udp.sh munt-midi.c retronas-munt-udp.c munt.service munt-midi.service \
  retronas-munt-udp.service retronas-munt-udp.conf install_munt.sh retronas-munt.xml retronas-munt-udp.xml
do
  check "${NAME} renders" 'render "${NAME}"'
done

echo "== munt.conf"
C="${T}/munt.conf"
check "bash can source it"                'bash -n "${C}"'
check "only KEY=\"value\" lines (also read by systemd)" '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${C}"'
check "ROMs come from the bios folder"    'grep -q "^ROM_DIR=\"/data/retronas/bios/mt32\"$" "${C}"'
check "serial off by default, UDP moved to the bridge conf" 'grep -q "^SERIAL_DEVICE=\"\"$" "${C}" && grep -q "retronas-munt-udp" "${C}"'
check "UDP bridge conf defaults to port 1999" 'grep -q "^UDP_PORT=\"1999\"$" "${T}/retronas-munt-udp.conf" && grep -q "^SYSEX_REASSEMBLY=\"yes\"$" "${T}/retronas-munt-udp.conf"'
check "UDP bridge conf is KEY=value"      'bash -n "${T}/retronas-munt-udp.conf" && ! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${T}/retronas-munt-udp.conf"'

echo "== systemd units"
U="${T}/munt.service"; M="${T}/munt-midi.service"; UDP_UNIT="${T}/retronas-munt-udp.service"
check "munt starts the checks, then mt32d" 'grep -q "^ExecStart=/opt/retronas/scripts/munt.sh start$" "${U}" && grep -q "^ExecStartPost=/opt/retronas/scripts/munt.sh wait \$MAINPID$" "${U}"'
check "missing ROMs do not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}" && grep -q "^RestartPreventExitStatus=78$" "${M}" && grep -q "^RestartPreventExitStatus=78$" "${UDP_UNIT}"'
check "neither service runs as root"      'grep -q "^User=retronas$" "${U}" && grep -q "^User=retronas$" "${M}" && grep -q "^User=retronas$" "${UDP_UNIT}"'
check "the MIDI inputs follow the synth"  'grep -q "^BindsTo=munt.service$" "${M}" && grep -q "^WantedBy=munt.service$" "${M}"'
check "the UDP bridge follows the synth"  'grep -q "^BindsTo=munt.service$" "${UDP_UNIT}" && grep -q "^WantedBy=munt.service$" "${UDP_UNIT}" && grep -q "retronas-munt-udp$" "${UDP_UNIT}"'
check "starts at boot"                    'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" "${M}" "${UDP_UNIT}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== munt.sh, ROMs"
S="${T}/munt.sh"
check "passes bash -n"                    'bash -n "${S}" && bash -n "${T}/install_munt.sh" && bash -n "${T}/munt-udp.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck"                      'shellcheck -S warning "${S}" "${T}/install_munt.sh" "${T}/munt-udp.sh"'
else
  skip "shellcheck not installed"
fi

# stand-in ROMs: files of the right size, their checksums replace the real ones in the test copy of munt.sh
R="${T}/roms"; mkdir -p "${R}" "${T}/dumps" "${T}/run" "${T}/bin"
stand_in() { head -c "$2" /dev/zero | tr '\0' "$3" > "${T}/dumps/$1"; sha1sum < "${T}/dumps/$1" | cut -d' ' -f1; }
sed -i \
  -e "s/b083518fffb7f66b03c23b7eb4f868e62dc5a987/$(stand_in 'mt32 control' 65536 a)/" \
  -e "s/f6b1eebc4b2d200ec6d3d21d51325d5b48c60252/$(stand_in 'mt32 pcm' 524288 b)/" \
  -e "s/a439fbb390da38cada95a7cbb1d6ca199cd66ef8/$(stand_in 'cm32l control' 65536 c)/" \
  -e "s/289cc298ad532b702461bfc738009d9ebe8025ea/$(stand_in 'cm32l pcm' 1048576 d)/" "${S}"

cat > "${T}/bin/aplay" <<EOF
#!/bin/bash
# stand-in aplay: "aplay -l" lists a card unless ${T}/no-sound exists; playback fails if ${T}/no-sound or ${T}/busy-sound exists
if [ "\${1:-}" = "-l" ]
then
  [ -e "${T}/no-sound" ] && { echo "aplay: device_list:274: no soundcards found..." >&2; exit 1; }
  echo "**** List of PLAYBACK Hardware Devices ****"
  echo "card 0: Dummy [Dummy], device 0: Dummy [Dummy]"
  exit 0
fi
[ -e "${T}/busy-sound" ] && { echo "aplay: main:850: audio open error: Device or resource busy" >&2; exit 1; }
[ ! -e "${T}/no-sound" ]
EOF
printf '#!/bin/bash\nprintf "%%s\\n" "$@" > "%s/mt32d.args"\n' "${T}" > "${T}/bin/mt32d"
chmod +x "${T}/bin/aplay" "${T}/bin/mt32d"
touch "${T}/seq"

munt() {
  # munt MODEL COMMAND...  sets RC, output in ${T}/out
  local model="$1"; shift
  sed -e "s#^ROM_DIR=.*#ROM_DIR=\"${R}\"#" -e "s#^MODEL=.*#MODEL=\"${model}\"#" "${C}" > "${T}/test.conf"
  rm -f "${T}/mt32d.args"
  PATH="${T}/bin:${PATH}" MUNT_CONF="${T}/test.conf" MUNT_BIN="${T}/bin/mt32d" SEQ_DEV="${SEQ:-${T}/seq}" \
    SEQ_CLIENTS="${T}/clients" RUNTIME_DIRECTORY="${T}/run" bash "${S}" "$@" > "${T}/out" 2>&1
  RC=$?
}
put() { rm -rf "${R:?}"/*; local f; for f in "$@"; do cp "${T}/dumps/${f}" "${R}/my ${f}.bin"; done; }
said() { grep -qF -- "$1" "${T}/out"; }
not_started() { [ "${RC}" = "78" ] && [ ! -e "${T}/mt32d.args" ]; }

put; munt auto start
check "no ROMs: exit 78, mt32d not started"       'not_started'
check "no ROMs: names the folder and the reason"  'said "No usable Roland ROMs" && said "${R}" && said "copyrighted by Roland"'
munt auto roms
check "no ROMs: \"roms\" returns an error"        '[ "${RC}" != "0" ]'
put "mt32 control"; munt auto start
check "control ROM without PCM ROM is not enough" 'not_started && said "Found MT-32 control"'
put "mt32 control" "cm32l pcm"; munt auto start
check "ROMs of two models are not mixed"          'not_started'
put; head -c 65536 /dev/zero > "${R}/MT32_CONTROL.ROM"; head -c 524288 /dev/zero > "${R}/MT32_PCM.ROM"; munt auto start
check "right name but wrong content is refused"   'not_started'
put "mt32 control" "mt32 pcm"; munt auto start
check "MT-32 ROMs with any file name start mt32d" '[ "${RC}" = "0" ] && [ -e "${T}/mt32d.args" ] && said "Using the mt32 ROMs"'
check "ROMs are linked under the names of mt32d"  'cmp -s "${T}/run/roms/MT32_CONTROL.ROM" "${T}/dumps/mt32 control" && cmp -s "${T}/run/roms/MT32_PCM.ROM" "${T}/dumps/mt32 pcm"'
munt cm32l start
check "MODEL=cm32l does not use MT-32 ROMs"       'not_started'
put "mt32 control" "mt32 pcm" "cm32l control" "cm32l pcm"; munt auto start
check "auto prefers the CM-32L"                   '[ "${RC}" = "0" ] && [ -L "${T}/run/roms/CM32L_PCM.ROM" ] && [ ! -e "${T}/run/roms/MT32_PCM.ROM" ]'
munt mt32 start
check "MODEL=mt32 uses the MT-32"                 '[ "${RC}" = "0" ] && [ -L "${T}/run/roms/MT32_PCM.ROM" ] && [ ! -e "${T}/run/roms/CM32L_PCM.ROM" ]'
munt nonsense start
check "wrong MODEL is explained"                  'not_started && said "must be auto, mt32 or cm32l"'
touch "${T}/no-sound"; munt auto start; rm -f "${T}/no-sound"
check "no sound card: exit 78 and a clear message" 'not_started && said "Cannot play sound"'
touch "${T}/busy-sound"; munt auto start; rm -f "${T}/busy-sound"
check "busy sound card: exit 1 so systemd retries, mt32d not started" '[ "${RC}" = "1" ] && [ ! -e "${T}/mt32d.args" ] && said "Retrying"'
SEQ="${T}/none" munt auto start
check "no ALSA sequencer: exit 78 and a clear message" 'not_started && said "cloud kernels"'
sleep 30 & SLEEPER=$!
echo 'Client 128 : "MT-32" [User Legacy]' > "${T}/clients"; munt auto wait "${SLEEPER}"
check "wait succeeds when the MIDI port is there" '[ "${RC}" = "0" ]'
kill "${SLEEPER}"; wait "${SLEEPER}" 2>/dev/null; munt auto wait "${SLEEPER}"
check "wait fails when mt32d is gone"             '[ "${RC}" != "0" ]'

echo "== munt-midi"
if command -v cc >/dev/null 2>&1 && [ -f /usr/include/alsa/asoundlib.h ]
then
  check "compiles without warnings"               'cc -O2 -Wall -Wextra -Werror -o "${T}/munt-midi" "${T}/munt-midi.c" -lasound'
  check "UDP bridge compiles without warnings"    'cc -O2 -Wall -Wextra -Werror -o "${T}/retronas-munt-udp" "${T}/retronas-munt-udp.c" -lasound'
else
  skip "cc or libasound2-dev not installed (munt-midi)"
fi

echo "== mt32d build (optional, MUNT_SRC)"
if [ -n "${MUNT_SRC:-}" ]
then
  check "MUNT_SRC is the pinned commit"           '[ "$(git -C "${MUNT_SRC}" rev-parse HEAD)" = "${COMMIT}" ]'
  check "build script builds both programs"       'bash "${T}/install_munt.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/mt32d" ] && [ -x "${T}/prefix/munt-midi" ] && [ -x "${T}/prefix/retronas-munt-udp" ] || { tail -20 "${T}/build.log"; false; }'
  check "libmt32emu is linked statically"         'ldd "${T}/prefix/mt32d" > "${T}/ldd" && ! grep -q mt32emu "${T}/ldd"'
  check "second run builds nothing"               'bash "${T}/install_munt.sh" > "${T}/build2.log" 2>&1 && ! grep -q BUILT "${T}/build2.log"'
else
  skip "MUNT_SRC not set (source build)"
fi

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i["id"] == "munt"]
assert len(entry) == 1 and entry[0]["type"] == "dialog" and entry[0]["command"] == "munt", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/munt.json"))["menu"]
assert sub["id"] == "munt"
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert os.path.exists(repo + "/ansible/templates/install_munt/%s.sh.j2" % i["command"])
    elif i["type"].startswith("service_"):
        assert os.path.exists(repo + "/ansible/templates/install_munt/%s.service.j2" % i["command"])
PY
}

t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" "${COMMIT}" <<'PY'
import os, sys, yaml
play, tpl, commit = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["munt_commit"] == commit
for t in v["templates"] :
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
assert os.path.exists(tpl + "/retronas-munt.xml.j2")
assert os.path.exists(tpl + "/retronas-munt-udp.xml.j2")
conf = [t for t in v["templates"] if t["name"] == "munt.conf"][0]
assert conf["force"] == "no", "munt.conf would be overwritten"
udp_conf = [t for t in v["templates"] if t["name"] == "retronas-munt-udp.conf"][0]
assert udp_conf["force"] == "no", "retronas-munt-udp.conf would be overwritten"
assert [r["zone"] for r in v["firewalld_rules"]] == ["retro", "retro"], "only the retro zone"
assert v["munt_udp_listen_port"] == "{{ retronas_munt_udp_port | default(1999) }}"
# playbook vars must not refer to themselves
for key, value in v.items():
    if isinstance(value, str):
        assert "{{ " + key + " " not in value and "{{" + key + " " not in value and "{{ " + key + "|" not in value, (key, value)
git = [t["ansible.builtin.git"] for t in pb["tasks"] if "ansible.builtin.git" in t]
assert len(git) == 1 and git[0]["version"] == "{{ munt_commit }}", git
assert not any("get_url" in k for t in pb["tasks"] for k in t), "downloads something"
PY
}

echo "== playbook, menu, firewall, files"
check "playbook: pin, templates, zone, no downloads" t_playbook
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_munt.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "menu entries"                      t_menu
check "firewalld service opens the UDP port" '"${PYTHON}" -c "import sys, xml.etree.ElementTree as e; p = e.parse(sys.argv[1]).getroot().findall(\"port\"); assert [(i.get(\"protocol\"), i.get(\"port\")) for i in p] == [(\"udp\", \"1999\")]" "${T}/retronas-munt.xml"'
check "UDP firewalld service opens port 1999" '"${PYTHON}" -c "import sys, xml.etree.ElementTree as e; p = e.parse(sys.argv[1]).getroot().findall(\"port\"); assert [(i.get(\"protocol\"), i.get(\"port\")) for i in p] == [(\"udp\", \"1999\")]" "${T}/retronas-munt-udp.xml"'
check "no ROM files in the repository"    '[ -z "$(git -C "${REPO}" ls-files | grep -iE "(mt32|cm32l)[^/]*[.](rom|bin)$")" ]'
check "documented in the README"          'grep -q "^## Optional: Munt" "${REPO}/README.md" && grep -q "bios/mt32" "${REPO}/README.md" && grep -q "retronas-munt-udp" "${REPO}/README.md" && grep -q "DOSBox-X" "${REPO}/README.md" && grep -q "MiSTer MidiLink" "${REPO}/README.md"'
check "install menu still has a single munt entry" '"${PYTHON}" -c "import json; items=json.load(open(\"${REPO}/config/menu/install.json\"))[\"menu\"][\"items\"]; munt=[i for i in items if i[\"id\"]==\"munt\"]; assert len(munt)==1 and munt[0][\"index\"]==\"103\""'
check "default Ansible vars document the UDP port" 'grep -q "retronas_munt_udp_port: 1999" "${REPO}/ansible/retronas_vars.yml.default"'

t_default_vars() {
  "${PYTHON}" - "${REPO}" "${TPL}" "${T}/udp-from-defaults.conf" <<'PY'
import re, sys, jinja2
repo, tpl, dest = sys.argv[1:]
text = open(repo + "/ansible/retronas_vars.yml.default").read()
def default_of(name, fallback):
    match = re.search(r"^#?%s:\s*(.+)$" % re.escape(name), text, re.M)
    if not match:
        return fallback
    raw = match.group(1).split("#", 1)[0].strip().strip("\"'")
    if raw in ("true", "True"):
        return True
    if raw in ("false", "False"):
        return False
    return raw
ctx = dict(
    retronas_root="/opt/retronas",
    munt_udp_listen_port=default_of("retronas_munt_udp_port", "1999"),
    munt_udp_listen_bind=default_of("retronas_munt_udp_bind", "0.0.0.0"),
    munt_udp_sysex_reassembly=default_of("retronas_munt_udp_sysex_reassembly", True),
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(tpl + "/retronas-munt-udp.conf.j2").read()).render(**ctx))
body = open(dest).read()
assert 'UDP_PORT="1999"' in body and 'UDP_BIND="0.0.0.0"' in body and 'SYSEX_REASSEMBLY="yes"' in body, body
PY
}

echo "== default Ansible var rendering"
check "UDP conf renders from retronas_vars.yml.default" t_default_vars

echo "== UDP Network-MIDI bridge"
UDP_BIN="${T}/retronas-munt-udp"
if [ -x "${UDP_BIN}" ]
then
  UDP_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
  "${UDP_BIN}" --dry-run --once --bind 127.0.0.1 --port "${UDP_PORT}" --timeout-ms 3000 --output "${T}/udp-midi.hex" >"${T}/udp-daemon.log" 2>&1 &
  UDP_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10
  do
    grep -q "Listening for MIDI on UDP" "${T}/udp-daemon.log" && break
    sleep 0.1
  done
  "${PYTHON}" - "${UDP_PORT}" <<'PY'
import socket, sys
port = int(sys.argv[1])
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.sendto(bytes([0x91, 0x3C, 0x40]), ("127.0.0.1", port))
sock.close()
PY
  wait "${UDP_PID}"
  UDP_RC=$?
  check "dry-run loopback receives a real UDP MIDI packet" '[ "${UDP_RC}" = "0" ] && grep -q "91 3c 40" "${T}/udp-midi.hex"'

  UDP_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
  "${UDP_BIN}" --dry-run --once --bind 127.0.0.1 --port "${UDP_PORT}" --sysex-reassembly yes --timeout-ms 3000 --output "${T}/udp-sysex.hex" >"${T}/udp-sysex.log" 2>&1 &
  UDP_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10
  do
    grep -q "Listening for MIDI on UDP" "${T}/udp-sysex.log" && break
    sleep 0.1
  done
  "${PYTHON}" - "${UDP_PORT}" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.sendto(bytes([0xF0, 0x41, 0x10]), ("127.0.0.1", port))
time.sleep(0.05)
sock.sendto(bytes([0x16, 0x12, 0xF7]), ("127.0.0.1", port))
sock.close()
PY
  wait "${UDP_PID}"
  UDP_RC=$?
  check "SysEx split across UDP packets is reassembled" '[ "${UDP_RC}" = "0" ] && grep -q "f0 41 10 16 12 f7" "${T}/udp-sysex.hex"'
else
  skip "UDP bridge binary was not built"
fi

echo "== munt-udp helper, duplicated menu args"
UH="${T}/munt-udp.sh"
udp_helper() {
  MUNT_UDP_CONF="${T}/retronas-munt-udp.conf" MUNT_UDP_BIN="${UDP_BIN}" MUNT_UDP_SKIP_SYSTEMD=1 \
    bash "${UH}" "$@"
}
OUT="$(printf '\n' | udp_helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "UDP Network-MIDI"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press \[Enter\] to continue"'
OUT="$(udp_helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press \[Enter\] to continue"'
OUT="$(printf '\n' | udp_helper enable enable pause 2>&1)" || true
check "enable enable pause runs enable" 'echo "${OUT}" | grep -q "UDP Network-MIDI enabled"'
OUT="$(printf '\n' | udp_helper disable disable pause 2>&1)" || true
check "disable disable pause leaves USB/serial alone" 'echo "${OUT}" | grep -q "USB and serial MIDI keep running"'
OUT="$(printf '\n' | bash "${S}" status status pause 2>&1)" || true
check "munt.sh status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press \[Enter\] to continue"'

echo
echo "MUNT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
