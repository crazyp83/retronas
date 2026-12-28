#!/bin/bash
#
# Offline test of the Munt UDP Network-MIDI bridge: renders templates, checks
# the playbook, menu, firewalld service, helper CLI, Python unit tests for
# packet parsing / SysEx reassembly / mock forwarding, and a loopback dry-run.
# No root, sound card, ALSA sequencer or Roland ROMs needed.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-munt-netmidi.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_munt_netmidi"
PLAY="${REPO}/ansible/install_munt_netmidi.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
DAEMON_PID=""
cleanup() {
  if [ -n "${DAEMON_PID}" ] && kill -0 "${DAEMON_PID}" 2>/dev/null; then
    kill "${DAEMON_PID}" 2>/dev/null || true
    wait "${DAEMON_PID}" 2>/dev/null || true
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
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/etc" "${RN_ROOT}/scripts" "${T}/bin"

render() {
  "${PYTHON}" - "${TPL}/$1.j2" "${T}/$1" "${RN_ROOT}" <<'PY'
import sys, jinja2
src, dest, root = sys.argv[1:]
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    munt_netmidi_listen_port="1999",
    munt_netmidi_listen_bind="0.0.0.0",
    munt_netmidi_sysex_reassembly=True,
    munt_netmidi_firewall_port="1999",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in munt-netmidi-bridge retronas-munt-netmidi retronas-munt-netmidi.sh \
  retronas-munt-netmidi.conf retronas-munt-netmidi.service retronas-munt-netmidi.xml
do
  check "${NAME} renders" 'render "${NAME}"'
done
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/munt-netmidi-bridge" "${T}/retronas-munt-netmidi" "${T}/retronas-munt-netmidi.sh" "${T}/retronas-munt-netmidi.conf" "${T}/retronas-munt-netmidi.service" "${T}/retronas-munt-netmidi.xml"'

install -m 0755 "${T}/munt-netmidi-bridge" "${RN_ROOT}/bin/munt-netmidi-bridge"
install -m 0755 "${T}/retronas-munt-netmidi" "${RN_ROOT}/bin/retronas-munt-netmidi"
install -m 0755 "${T}/retronas-munt-netmidi.sh" "${RN_ROOT}/scripts/retronas-munt-netmidi.sh"
install -m 0644 "${T}/retronas-munt-netmidi.conf" "${RN_ROOT}/etc/retronas-munt-netmidi.conf"

echo "== config and unit"
C="${T}/retronas-munt-netmidi.conf"
check "bash can source the conf"           'bash -n "${C}"'
check "only KEY=value lines"               '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${C}"'
check "defaults to UDP 1999"               'grep -q "^UDP_PORT=\"1999\"$" "${C}" && grep -q "^UDP_BIND=\"0.0.0.0\"$" "${C}"'
check "SysEx reassembly on by default"     'grep -q "^SYSEX_REASSEMBLY=\"yes\"$" "${C}"'
check "ALSA target is the Munt client"     'grep -q "^ALSA_CLIENT=\"MT-32\"$" "${C}" && grep -q "^ALSA_PORT=\"0\"$" "${C}"'

U="${T}/retronas-munt-netmidi.service"
check "unit starts the bridge daemon"      'grep -q "munt-netmidi-bridge --config" "${U}"'
check "unit does not run as root"          'grep -q "^User=retronas$" "${U}"'
check "bad config does not restart loop"   'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "conflicts with the older UDP helper" 'grep -q "^Conflicts=retronas-munt-udp.service$" "${U}"'
check "starts at boot"                     'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== python syntax and unit tests"
check "daemon compiles"                    '"${PYTHON}" -m py_compile "${T}/munt-netmidi-bridge"'
check "helper compiles"                    '"${PYTHON}" -m py_compile "${T}/retronas-munt-netmidi"'
check "helper wrapper passes bash -n"      'bash -n "${T}/retronas-munt-netmidi.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrapper"               'shellcheck -S warning "${T}/retronas-munt-netmidi.sh"'
else
  skip "shellcheck not installed"
fi

UNIT_OUT="${T}/unit.out"
if MUNT_NETMIDI_BRIDGE="${T}/munt-netmidi-bridge" MUNT_NETMIDI_CONF="${C}" \
  "${PYTHON}" "${REPO}/tests/test_munt_netmidi.py" >"${UNIT_OUT}" 2>&1
then
  UNIT_PASS="$("${PYTHON}" -c 'import re,sys; t=open(sys.argv[1]).read(); m=re.search(r"Ran (\d+) tests", t); print(m.group(1) if m else "0")' "${UNIT_OUT}")"
  ok "python unit tests (${UNIT_PASS} cases)"
else
  cat "${UNIT_OUT}"
  fail "python unit tests"
fi

echo "== helper CLI"
helper() {
  MUNT_NETMIDI_CONF="${C}" MUNT_NETMIDI_BRIDGE="${RN_ROOT}/bin/munt-netmidi-bridge" \
    MUNT_NETMIDI_SKIP_SYSTEMD=1 "${PYTHON}" "${RN_ROOT}/bin/retronas-munt-netmidi" "$@"
}
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause runs status"    'echo "${OUT}" | grep -q "UDP Network-MIDI"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press \[Enter\] to continue"'
OUT="$(helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press \[Enter\] to continue"'
OUT="$(helper list-ports 2>&1)" || true
check "list-ports prints a heading"        'echo "${OUT}" | grep -q "ALSA sequencer ports"'
OUT="$(helper client-info 2>&1)" || true
check "client-info looks for mt32d"        'echo "${OUT}" | grep -q "Munt ALSA client"'
OUT="$(helper test-note 2>&1)" || true
check "test-note without systemd still sends" 'echo "${OUT}" | grep -q "Sending a test note"'
OUT="$(bash "${RN_ROOT}/scripts/retronas-munt-netmidi.sh" status 2>&1)" || true
check "menu wrapper reaches the helper"    'echo "${OUT}" | grep -q "UDP Network-MIDI"'

echo "== loopback dry-run"
UDP_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/munt-netmidi-bridge" --dry-run --once --bind 127.0.0.1 --port "${UDP_PORT}" \
  --timeout-ms 3000 --output "${T}/udp-midi.hex" >"${T}/udp-daemon.log" 2>&1 &
DAEMON_PID=$!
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
wait "${DAEMON_PID}"
UDP_RC=$?
DAEMON_PID=""
check "dry-run loopback receives a real UDP MIDI packet" \
  '[ "${UDP_RC}" = "0" ] && grep -q "91 3c 40" "${T}/udp-midi.hex"'

UDP_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/munt-netmidi-bridge" --dry-run --once --bind 127.0.0.1 --port "${UDP_PORT}" \
  --sysex-reassembly yes --timeout-ms 3000 --output "${T}/udp-sysex.hex" >"${T}/udp-sysex.log" 2>&1 &
DAEMON_PID=$!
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
wait "${DAEMON_PID}"
UDP_RC=$?
DAEMON_PID=""
check "SysEx split across UDP packets is reassembled" \
  '[ "${UDP_RC}" = "0" ] && grep -q "f0 41 10 16 12 f7" "${T}/udp-sysex.hex"'

echo "== playbook, menu, firewall, docs"
t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" <<'PY'
import os, sys, yaml
play, tpl = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["my_file"] == "install_munt_netmidi"
for t in v["templates"]:
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
assert os.path.exists(tpl + "/retronas-munt-netmidi.xml.j2")
conf = [t for t in v["templates"] if t["name"] == "retronas-munt-netmidi.conf"][0]
assert conf["force"] == "no", "conf would be overwritten"
assert [r["zone"] for r in v["firewalld_rules"]] == ["retro"], "only the retro zone"
assert v["munt_netmidi_listen_port"] == "{{ retronas_munt_netmidi_port | default(retronas_munt_udp_port | default(1999)) }}"
for key, value in v.items():
    if isinstance(value, str):
        assert "{{ " + key + " " not in value and "{{" + key + " " not in value and "{{ " + key + "|" not in value, (key, value)
assert not any("get_url" in k for t in pb["tasks"] for k in t), "downloads something"
bins = [t["name"] for t in v["templates"] if t["dest"].endswith("/bin")]
assert "munt-netmidi-bridge" in bins and "retronas-munt-netmidi" in bins
PY
}

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i["id"] == "munt_netmidi"]
assert len(entry) == 1 and entry[0]["type"] == "dialog" and entry[0]["command"] == "munt_netmidi", entry
assert entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3, entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/munt_netmidi.json"))["menu"]
assert sub["id"] == "munt_netmidi"
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert os.path.exists(repo + "/ansible/templates/install_munt_netmidi/%s.sh.j2" % i["command"])
    elif i["type"].startswith("service_"):
        assert os.path.exists(repo + "/ansible/templates/install_munt_netmidi/%s.service.j2" % i["command"])
munt = [i for i in items if i["id"] == "munt"]
assert len(munt) == 1 and munt[0]["index"] == "103"
PY
}

check "playbook: templates, zone, no downloads" t_playbook
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_munt_netmidi.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "menu entries"                      t_menu
check "firewalld service opens UDP 1999" \
  '"${PYTHON}" -c "import sys, xml.etree.ElementTree as e; p = e.parse(sys.argv[1]).getroot().findall(\"port\"); assert [(i.get(\"protocol\"), i.get(\"port\")) for i in p] == [(\"udp\", \"1999\")]" "${T}/retronas-munt-netmidi.xml"'
check "documented for DOSBox-X, SoftMPU and mt32-pi" \
  'grep -q "DOSBox-X" "${REPO}/doc/munt_netmidi.md" && grep -q "SoftMPU" "${REPO}/doc/munt_netmidi.md" && grep -q "mt32-pi" "${REPO}/doc/munt_netmidi.md" && grep -q "udpmidi" "${REPO}/doc/munt_netmidi.md"'
check "README points at the new module" \
  'grep -q "munt-netmidi" "${REPO}/README.md" && grep -q "doc/munt_netmidi.md" "${REPO}/README.md"'
check "default Ansible vars document the port" \
  'grep -q "retronas_munt_netmidi_port: 1999" "${REPO}/ansible/retronas_vars.yml.default"'
check "existing Munt installer yields port 1999 when this bridge is present" \
  'grep -q "retronas-munt-netmidi.service" "${REPO}/ansible/install_munt.yml"'
check "no secrets in the module files" \
  '! grep -RIE "BEGIN (RSA |OPENSSH )?PRIVATE KEY|password=.+" "${PLAY}" "${TPL}" "${REPO}/doc/munt_netmidi.md"'

echo
echo "MUNT NETMIDI TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
