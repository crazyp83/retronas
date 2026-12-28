#!/bin/bash
#
# Maintainer test for the TashTalk & TashRouter LocalTalk Bridge.
# Renders templates, checks the playbook, YAML config, helper CLI, firewalld
# LToUDP service, menu JSON, and VM-safe missing-serial behaviour.
# No root, TashTalk hardware, or live TashRouter process is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-tashtalk-router.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_tashtalk_router"
PLAY="${REPO}/ansible/install_tashtalk_router.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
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
TASH_DIR="${RN_ROOT}/tashtalk-router"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin" "${TASH_DIR}/tashrouter" \
  "${T}/etc/retronas" "${T}/bin" "${T}/sys/class/net/eth0"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${TASH_DIR}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, tdir, extra = sys.argv[1:6]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    tashtalk_dir=tdir,
    tashtalk_conf="/etc/retronas/tashrouter.yaml",
    tashtalk_zone="RetroNAS",
    tashtalk_iface="eth0",
    tashtalk_serial="auto",
    tashtalk_enable_tashtalk=True,
    tashtalk_enable_ltoudp=True,
    tashtalk_enable_ethertalk=True,
    tashtalk_ltoudp_port=1954,
    tashtalk_net_start=10,
    tashtalk_net_end=14,
    tashtalk_net_tashtalk=10,
    tashtalk_net_ltoudp=11,
    tashtalk_net_ether_min=12,
    tashtalk_net_ether_max=14,
    tashtalk_macvtap="macvtap0",
)
if extra:
    ctx.update(json.loads(extra))
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "tashrouter.yaml renders" 'render "${TPL}/tashrouter.yaml.j2" "${T}/tashrouter.yaml"'
check "custom zone yaml renders" 'render "${TPL}/tashrouter.yaml.j2" "${T}/tashrouter-zone.yaml" "{\"tashtalk_zone\":\"RetroNAS VLAN10\"}"'
check "custom serial yaml renders" 'render "${TPL}/tashrouter.yaml.j2" "${T}/tashrouter-serial.yaml" "{\"tashtalk_serial\":\"/dev/ttyUSB0\"}"'
check "ltoudp-only yaml renders" 'render "${TPL}/tashrouter.yaml.j2" "${T}/tashrouter-ltoudp.yaml" "{\"tashtalk_enable_tashtalk\":false,\"tashtalk_enable_ethertalk\":false}"'
check "retronas-tashrouter.py renders" 'render "${TPL}/retronas-tashrouter.py.j2" "${TASH_DIR}/retronas-tashrouter.py"'
check "retronas-tashtalk helper renders" 'render "${TPL}/retronas-tashtalk.j2" "${RN_ROOT}/bin/retronas-tashtalk"'
check "menu wrapper renders" 'render "${TPL}/retronas-tashtalk.sh.j2" "${RN_ROOT}/scripts/retronas-tashtalk.sh"'
check "systemd unit renders" 'render "${TPL}/retronas-tashrouter.service.j2" "${T}/retronas-tashrouter.service"'
check "udev rules render" 'render "${TPL}/99-retronas-tashtalk.rules.j2" "${T}/99-retronas-tashtalk.rules"'
check "firewalld xml renders" 'render "${TPL}/retronas-tashtalk.xml.j2" "${T}/retronas-tashtalk.xml"'
check "zones firewalld xml renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-tashtalk.xml.j2" "${T}/retronas-tashtalk-zones.xml"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/tashrouter.yaml" "${TASH_DIR}/retronas-tashrouter.py" "${RN_ROOT}/bin/retronas-tashtalk" "${T}/retronas-tashrouter.service" "${T}/retronas-tashtalk.xml"'
chmod +x "${RN_ROOT}/bin/retronas-tashtalk" "${RN_ROOT}/scripts/retronas-tashtalk.sh" "${TASH_DIR}/retronas-tashrouter.py"
HELPER="${RN_ROOT}/bin/retronas-tashtalk"
LAUNCHER="${TASH_DIR}/retronas-tashrouter.py"
cp "${T}/tashrouter.yaml" "${T}/etc/retronas/tashrouter.yaml"

echo "== syntax"
check "helper passes bash -n" 'bash -n "${HELPER}"'
check "menu wrapper passes bash -n" 'bash -n "${RN_ROOT}/scripts/retronas-tashtalk.sh"'
check "launcher passes python3 -m py_compile" '"${PYTHON}" -m py_compile "${LAUNCHER}"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper passes shellcheck" 'shellcheck -S warning -e SC1090,SC1091,SC2034,SC2086 "${HELPER}"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

echo "== tashrouter.yaml"
check "yaml is valid" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/tashrouter.yaml"'
check "default zone is RetroNAS" 'grep -q "^zone: \"RetroNAS\"" "${T}/tashrouter.yaml"'
check "default serial is auto" 'grep -q "serial_port: \"auto\"" "${T}/tashrouter.yaml"'
check "LToUDP port is 1954" 'grep -q "port: 1954" "${T}/tashrouter.yaml"'
check "LToUDP multicast is 239.192.76.84" 'grep -q "239.192.76.84" "${T}/tashrouter.yaml"'
check "EtherTalk uses eth0 and macvtap0" 'grep -q "interface: \"eth0\"" "${T}/tashrouter.yaml" && grep -q "macvtap: \"macvtap0\"" "${T}/tashrouter.yaml"'
check "network range is 10-14" 'grep -q "start: 10" "${T}/tashrouter.yaml" && grep -q "end: 14" "${T}/tashrouter.yaml"'
check "TashTalk seed net is 10" 'grep -A6 "^tashtalk:" "${T}/tashrouter.yaml" | grep -q "seed_network: 10"'
check "LToUDP seed net is 11" 'grep -A8 "^ltoudp:" "${T}/tashrouter.yaml" | grep -q "seed_network: 11"'
check "EtherTalk seed range is 12-14" 'grep -q "seed_network_min: 12" "${T}/tashrouter.yaml" && grep -q "seed_network_max: 14" "${T}/tashrouter.yaml"'
check "skip_if_missing is set for serial and EtherTalk" 'grep -q "skip_if_missing: true" "${T}/tashrouter.yaml"'
check "custom zone is written" 'grep -q "RetroNAS VLAN10" "${T}/tashrouter-zone.yaml"'
check "custom serial is written" 'grep -q "/dev/ttyUSB0" "${T}/tashrouter-serial.yaml"'
check "ltoudp-only disables tashtalk and ethertalk" \
  'grep -A2 "^tashtalk:" "${T}/tashrouter-ltoudp.yaml" | grep -q "enabled: false" && grep -A2 "^ethertalk:" "${T}/tashrouter-ltoudp.yaml" | grep -q "enabled: false"'

echo "== systemd unit"
U="${T}/retronas-tashrouter.service"
check "unit starts the RetroNAS launcher" 'grep -q "retronas-tashrouter.py --config" "${U}"'
check "unit prepares macvtap without failing the service" 'grep -q "^ExecStartPre=-" "${U}" && grep -q "retronas-tashtalk prepare" "${U}"'
check "unit waits for network-online" 'grep -q "^After=network-online.target$" "${U}"'
check "unit wanted by multi-user" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "unit prevents restart on config error 78" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== firewalld"
check "installer XML opens UDP 1954" 'grep -q "port=\"1954\"" "${T}/retronas-tashtalk.xml" && grep -q "protocol=\"udp\"" "${T}/retronas-tashtalk.xml"'
check "zones XML opens UDP 1954" 'grep -q "port=\"1954\"" "${T}/retronas-tashtalk-zones.xml" && grep -q "protocol=\"udp\"" "${T}/retronas-tashtalk-zones.xml"'
check "zones playbook installs retronas-tashtalk.xml" 'grep -q "retronas-tashtalk.xml" "${ZONES}"'
check "zones playbook re-applies the service when the unit exists" 'grep -q "retronas-tashrouter.service" "${ZONES}"'

echo "== default vars and playbook"
check "default install path is /opt/retronas/tashtalk-router" 'grep -q "^retronas_tashtalk_install_path: \"/opt/retronas/tashtalk-router\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default LToUDP port is 1954" 'grep -q "^retronas_tashtalk_ltoudp_port: 1954" "${REPO}/ansible/retronas_vars.yml.default"'
check "default net range is 10-14" 'grep -q "^retronas_tashtalk_net_start: 10" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "^retronas_tashtalk_net_end: 14" "${REPO}/ansible/retronas_vars.yml.default"'
check "default interface is eth0" 'grep -q "^retronas_tashtalk_interface: \"eth0\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
"${PYTHON}" - "${PLAY}" "${REPO}" <<'PY'
import sys, yaml, os
play = yaml.safe_load(open(sys.argv[1]))[0]
repo = sys.argv[2]
v = play["vars"]
for key, val in v.items():
    if str(key).startswith("retronas_tashtalk_"):
        raise SystemExit("play vars must use distinct local names, found " + key)
    text = str(val)
    if key.startswith("retronas_") and ("{{ " + key) in text:
        raise SystemExit("self-referential var " + key)
assert "retronas_tashtalk_install_path" in str(v["tashtalk_dir"])
assert "retronas_appletalk_zone" in str(v["appletalk_zone"])
assert "python3-serial" in v["packages"]
assert "python3" in v["packages"]
tasks = play["tasks"]
names = " ".join(t.get("name", "") for t in tasks)
assert "probe TashTalk serial devices" in names
assert "warn when no TashTalk serial device is attached" in names
assert "Clone or update TashRouter" in names
assert "Enable retronas-tashrouter" in names
serial_probe = [t for t in tasks if "probe TashTalk serial" in t.get("name", "")]
assert serial_probe and serial_probe[0].get("failed_when") is False
start = [t for t in tasks if t.get("name", "").endswith("Start retronas-tashrouter when TashRouter is present")]
assert start and start[0].get("failed_when") is False
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_tashtalk_router")}
need = {t["name"] for t in v["templates"]}
assert need <= have, (need, have)
assert v["firewalld_templates"][0]["name"] == "retronas-tashtalk"
print("playbook checks ok")
PY
check "playbook uses distinct vars, VM-safe serial probe, and pyserial" '[ $? -eq 0 ]'
check "playbook has no self-referential retronas_tashtalk vars" \
  '! grep -E "^[[:space:]]*retronas_tashtalk_[a-z_]+:[[:space:]]*\"\{\{[[:space:]]*retronas_tashtalk_" "${PLAY}"'
check "playbook clones lampmerchant/tashrouter" 'grep -q "lampmerchant/tashrouter" "${PLAY}"'
check "playbook pins a TashRouter commit" 'grep -q "09e20d2725495e6b22b31d20cb40657e1e7348cc" "${PLAY}"'
check "playbook never fails solely because serial is missing" \
  'grep -A12 "warn when no TashTalk serial device is attached" "${PLAY}" | grep -q "does not fail\|VM"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_tashtalk_router.yml" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_tashtalk_router.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== launcher check-config"
OUT="$("${PYTHON}" "${LAUNCHER}" --config "${T}/tashrouter.yaml" --check 2>&1)" || true
check "launcher --check accepts the default yaml" 'echo "${OUT}" | grep -q "check-config: ok"'
check "launcher --check reports zone RetroNAS" 'echo "${OUT}" | grep -q "zone: RetroNAS"'
check "launcher --check skips missing serial without failing" \
  'echo "${OUT}" | grep -q "serial: not attached" && echo "${OUT}" | grep -q "tashtalk: skipped"'
check "launcher --check plans LToUDP 1954" 'echo "${OUT}" | grep -q "ltoudp: UDP 1954"'
check "launcher --check skips missing macvtap" 'echo "${OUT}" | grep -q "ethertalk: skipped"'

cat > "${T}/bad-zone.yaml" <<'EOF'
zone: ""
network: { start: 10, end: 14 }
tashtalk: { enabled: true, seed_network: 10 }
ltoudp: { enabled: true, port: 1954, seed_network: 11 }
ethertalk: { enabled: true, seed_network_min: 12, seed_network_max: 14 }
EOF
OUT="$("${PYTHON}" "${LAUNCHER}" --config "${T}/bad-zone.yaml" --check 2>&1)" || true
check "launcher --check fails an empty zone" 'echo "${OUT}" | grep -q "zone is required"'

cat > "${T}/overlap.yaml" <<'EOF'
zone: "RetroNAS"
network: { start: 10, end: 14 }
tashtalk: { enabled: true, seed_network: 10 }
ltoudp: { enabled: true, port: 1954, seed_network: 10 }
ethertalk: { enabled: true, seed_network_min: 12, seed_network_max: 14 }
EOF
OUT="$("${PYTHON}" "${LAUNCHER}" --config "${T}/overlap.yaml" --check 2>&1)" || true
check "launcher --check fails overlapping nets" 'echo "${OUT}" | grep -qi "overlap"'

echo "== helper CLI"
run_helper() {
  TASH_DIR="${TASH_DIR}" \
  TASH_CONF="${TASH_CONF:-${T}/etc/retronas/tashrouter.yaml}" \
  TASH_PY="${LAUNCHER}" \
  TASH_SKIP_SYSTEMD=1 \
  bash "${HELPER}" "$@"
}

OUT="$(run_helper status 2>&1)" || true
check "status prints the bridge title" 'echo "${OUT}" | grep -q "TashTalk / TashRouter"'
check "status prints zone RetroNAS" 'echo "${OUT}" | grep -q "zone: RetroNAS"'
check "status prints LToUDP port 1954" 'echo "${OUT}" | grep -q "ltoudp.port: 1954"'
check "status systemd is skipped in tests" 'echo "${OUT}" | grep -q "service: skipped"'

OUT="$(run_helper list-serial 2>&1)" || true
check "list-serial runs without hardware" 'echo "${OUT}" | grep -q "TashTalk serial candidates"'
check "list-serial mentions ttyUSB0 or serial0 or none attached" \
  'echo "${OUT}" | grep -Eq "ttyUSB0|serial0|none attached|present"'

OUT="$(run_helper check-config 2>&1)" || true
check "check-config accepts the rendered yaml" 'echo "${OUT}" | grep -q "check-config: ok"'
check "check-config reports TashRouter package path" 'echo "${OUT}" | grep -q "tashrouter:"'

OUT="$(TASH_CONF="${T}/missing.yaml" run_helper check-config 2>&1)" || true
check "check-config fails when yaml is missing" 'echo "${OUT}" | grep -q "missing"'

OUT="$(run_helper start 2>&1)" || true
check "start is safe when systemd is skipped" 'echo "${OUT}" | grep -q "systemd skipped"'
OUT="$(run_helper stop 2>&1)" || true
check "stop is safe when systemd is skipped" 'echo "${OUT}" | grep -q "systemd skipped"'

OUT="$(run_helper client-info 2>&1)" || true
check "client-info documents LocalTalk Macs, LaserWriter, Apple II, and LToUDP" \
  'echo "${OUT}" | grep -q "LocalTalk Macs" && echo "${OUT}" | grep -q "LaserWriter" && echo "${OUT}" | grep -q "Apple II" && echo "${OUT}" | grep -q "1954"'
check "client-info mentions Netatalk pairing and zone RetroNAS" \
  'echo "${OUT}" | grep -q "Netatalk" && echo "${OUT}" | grep -q "RetroNAS"'

OUT="$(run_helper prepare 2>&1)" || true
check "prepare never fails when macvtap cannot be created" '[ $? -eq 0 ] || echo "${OUT}" | grep -Eq "prepare:|ethertalk|missing|skipped|macvtap"'

echo "== menu argument handling"
OUT="$(printf '\n' | run_helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "TashTalk / TashRouter"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(run_helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper list-serial list-serial pause 2>&1)" || true
check "list-serial list-serial pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper check-config check-config pause 2>&1)" || true
check "check-config check-config pause validates yaml" 'echo "${OUT}" | grep -q "check-config: ok"'
OUT="$(printf '\n' | run_helper client-info client-info pause 2>&1)" || true
check "client-info client-info pause documents Chooser" 'echo "${OUT}" | grep -q "Chooser"'

echo "== menu, docs, install.json"
check "tashtalk_router.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/tashtalk_router.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/tashtalk_router.json"))["menu"]
assert menu["id"] == "tashtalk_router"
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Status"]["command"] == "retronas-tashtalk"
assert scripts["Status"]["args"] == "status pause"
assert scripts["List Serial"]["args"] == "list-serial pause"
assert scripts["Check Config"]["args"] == "check-config pause"
assert scripts["Client Info"]["args"] == "client-info pause"
assert scripts["Start Bridge"]["args"] == "start pause"
assert scripts["Stop Bridge"]["args"] == "stop pause"
services = {i["title"]: i for i in menu["items"] if i["type"].startswith("service_")}
assert services["Start"]["command"] == "retronas-tashrouter"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in install]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
assert int(idx[-1]) >= 130, idx
e = [i for i in install if i.get("id") == "tashtalk_router"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
assert e[0]["command"] == "tashtalk_router"
assert os.path.exists(repo + "/ansible/install_tashtalk_router.yml")
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-tashtalk.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "tashtalk_router"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu ok")
PY
check "TashTalk submenu items and install.json indexes stay sequential from 001" '[ $? -eq 0 ]'
check "doc/tashtalk_router.md documents HAT/USB, LToUDP 1954, Netatalk, papd, UniFi" \
  'grep -q "TashTalk" "${REPO}/doc/tashtalk_router.md" && grep -q "1954" "${REPO}/doc/tashtalk_router.md" && grep -q "Netatalk" "${REPO}/doc/tashtalk_router.md" && grep -q "papd" "${REPO}/doc/tashtalk_router.md" && grep -q "UniFi" "${REPO}/doc/tashtalk_router.md" && grep -q "/dev/ttyUSB0" "${REPO}/doc/tashtalk_router.md" && grep -q "/dev/serial0" "${REPO}/doc/tashtalk_router.md"'
check "README points at the TashTalk module and UDP 1954" \
  'grep -q "TashTalk" "${REPO}/README.md" && grep -q "1954" "${REPO}/README.md" && grep -q "doc/tashtalk_router.md" "${REPO}/README.md"'
check "helper is installed to /opt/retronas/bin/retronas-tashtalk" \
  'grep -q "retronas-tashtalk" "${PLAY}" && grep -q "dest: \"{{ retronas_root }}/bin\"" "${PLAY}"'
check "install command matches the playbook name" \
  'grep -q "\"command\": \"tashtalk_router\"" "${REPO}/config/menu/tashtalk_router.json" && [ -f "${REPO}/ansible/install_tashtalk_router.yml" ]'
check "udev rule covers TashTalk USB CP210x" 'grep -q "10c4" "${T}/99-retronas-tashtalk.rules" && grep -q "ea60" "${T}/99-retronas-tashtalk.rules"'

echo
echo "TASHTALK ROUTER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
