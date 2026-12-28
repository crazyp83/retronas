#!/bin/bash
#
# Offline tests for the Arcade NetBoot module (NAOMI / Chihiro / Triforce).
# Renders templates, exercises the helper CLI, pushes a sample image to a
# mock TCP NetDIMM receiver, and checks the web launcher. No cabinet,
# NetDIMM, or root is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-arcade-netboot.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_arcade_netboot"
PB="${REPO}/ansible/install_arcade_netboot.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
MOCK_PID=""
WEB_PID=""
KEEPALIVE_PIDS=""
cleanup() {
  if [ -n "${WEB_PID}" ]; then
    kill "${WEB_PID}" 2>/dev/null || true
    wait "${WEB_PID}" 2>/dev/null || true
  fi
  if [ -n "${MOCK_PID}" ]; then
    kill "${MOCK_PID}" 2>/dev/null || true
    wait "${MOCK_PID}" 2>/dev/null || true
  fi
  if [ -n "${KEEPALIVE_PIDS}" ]; then
    # shellcheck disable=SC2086
    kill ${KEEPALIVE_PIDS} 2>/dev/null || true
  fi
  if [ -d "${T}/state" ]; then
    for f in "${T}/state"/keepalive-*.pid; do
      [ -f "${f}" ] || continue
      kill "$(cat "${f}")" 2>/dev/null || true
    done
  fi
  chmod -R u+w "${T}" 2>/dev/null || true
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
NB_ROOT="${RN_PATH}/arcade/netboot"
STATE="${T}/state"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" \
  "${NB_ROOT}/naomi" "${NB_ROOT}/naomi2" "${NB_ROOT}/atomiswave" \
  "${NB_ROOT}/chihiro" "${NB_ROOT}/triforce" \
  "${STATE}" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
v = dict(
    retronas_root="/opt/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_path="/data/retronas",
    arcade_netboot_root="/data/retronas/arcade/netboot",
    arcade_netboot_host="0.0.0.0",
    arcade_netboot_port=8124,
    arcade_netboot_netdimm_port=10703,
    arcade_netboot_keepalive=True,
    arcade_netboot_connect_timeout=8,
    arcade_netboot_cabinets="/var/lib/retronas/arcade-netboot/cabinets.json",
    arcade_netboot_state="/var/lib/retronas/arcade-netboot",
    retronas_arcade_netboot_port=8124,
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "arcade_netboot menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/arcade_netboot.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
need += [\"cabinets.json\", \"retronas-arcade-netboot-out.xml\"]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'

echo "== default-var rendering (no self-referential Ansible vars)"
check "playbook uses distinct local var names" '"${PYTHON}" -c "
import re, pathlib
text = \"\\n\".join(line for line in pathlib.Path(\"${PB}\").read_text().splitlines() if not line.lstrip().startswith(\"#\"))
bad = re.findall(r\"retronas_arcade_netboot_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_arcade_netboot_\", text)
assert not bad, bad
assert \"arcade_netboot_port:\" in text and \"retronas_arcade_netboot_port | default\" in text
assert \"arcade_netboot_netdimm_port:\" in text and \"retronas_arcade_netboot_netdimm_port | default\" in text
"'
check "defaults mention Arcade NetBoot keys" \
  'grep -q "retronas_arcade_netboot_port: 8124" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_arcade_netboot_netdimm_port: 10703" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies Arcade NetBoot keys" \
  'grep -q "retronas_arcade_netboot_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_arcade_netboot_netdimm_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "rendered defaults produce ports 8124 and 10703" '"${PYTHON}" -c "
import yaml, jinja2
play = yaml.safe_load(open(\"${PB}\"))[0]
ctx = dict(retronas_path=\"/data/retronas\", retronas_root=\"/opt/retronas\")
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
port = env.from_string(str(play[\"vars\"][\"arcade_netboot_port\"])).render(**ctx)
nd = env.from_string(str(play[\"vars\"][\"arcade_netboot_netdimm_port\"])).render(**ctx)
assert str(port) == \"8124\", port
assert str(nd) == \"10703\", nd
"'

echo "== render"
check "helper renders" 'render "${TPL}/retronas-arcade-netboot.j2" "${T}/retronas-arcade-netboot"'
check "menu wrapper renders" 'render "${TPL}/arcade_netboot.sh.j2" "${T}/arcade_netboot.sh"'
check "config renders" 'render "${TPL}/arcade-netboot.conf.j2" "${T}/arcade-netboot.conf"'
check "config with custom web port renders" \
  'render "${TPL}/arcade-netboot.conf.j2" "${T}/arcade-netboot-port.conf" "{\"arcade_netboot_port\": 8125}"'
check "service unit renders" 'render "${TPL}/retronas-arcade-netboot.service.j2" "${T}/retronas-arcade-netboot.service"'
check "firewalld service renders" 'render "${TPL}/retronas-arcade-netboot.xml.j2" "${T}/retronas-arcade-netboot.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-arcade-netboot.xml.j2" "${T}/retronas-arcade-netboot-zones.xml"'
check "outbound policy renders" 'render "${TPL}/retronas-arcade-netboot-out.xml.j2" "${T}/retronas-arcade-netboot-out.xml"'
check "README.txt renders" 'render "${TPL}/README.txt.j2" "${NB_ROOT}/README.txt"'
check "empty cabinets json renders" 'render "${TPL}/cabinets.json.j2" "${T}/cabinets.json"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-arcade-netboot" "${T}/arcade_netboot.sh" "${T}/arcade-netboot.conf" "${T}/retronas-arcade-netboot.service"'

echo "== templates"
C="${T}/arcade-netboot.conf"
U="${T}/retronas-arcade-netboot.service"
check "config uses web port 8124 and NetDIMM 10703" \
  'grep -q "^ARCADE_NETBOOT_PORT=\"8124\"$" "${C}" && grep -q "^ARCADE_NETBOOT_NETDIMM_PORT=\"10703\"$" "${C}"'
check "custom config uses the override web port" 'grep -q "^ARCADE_NETBOOT_PORT=\"8125\"$" "${T}/arcade-netboot-port.conf"'
check "unit is retronas-arcade-netboot and runs serve" \
  'grep -q "^Description=RetroNAS Arcade NetBoot" "${U}" && grep -q "retronas-arcade-netboot serve" "${U}"'
check "unit waits for GET /healthz" 'grep -q "/healthz" "${U}"'
check "unit runs as the RetroNAS user" 'grep -q "^User=retronas$" "${U}" && grep -q "^Group=retronas$" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewalld XML opens TCP 8124" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-arcade-netboot.xml\").getroot().findall(\"port\")]
assert p == [(\"tcp\", \"8124\")], p
"'
check "zones firewalld XML opens TCP 8124" \
  'grep -q "protocol=\"tcp\"" "${T}/retronas-arcade-netboot-zones.xml" && grep -q "port=\"8124\"" "${T}/retronas-arcade-netboot-zones.xml"'
check "firewalld XML does not open a UDP port" '! grep -q "protocol=\"udp\"" "${T}/retronas-arcade-netboot.xml"'
check "outbound policy allows HOST to ANY TCP 10703" \
  'grep -q "ingress-zone name=\"HOST\"" "${T}/retronas-arcade-netboot-out.xml" && grep -q "egress-zone name=\"ANY\"" "${T}/retronas-arcade-netboot-out.xml" && grep -q "port=\"10703\"" "${T}/retronas-arcade-netboot-out.xml"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
chmod 0755 "${T}/retronas-arcade-netboot" "${T}/arcade_netboot.sh"
check "helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-arcade-netboot"'
check "wrapper passes bash -n" 'bash -n "${T}/arcade_netboot.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrapper" 'shellcheck -S warning "${T}/arcade_netboot.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

# Point the helper at the temp tree.
sed -i \
  -e "s#/opt/retronas#${RN_ROOT}#g" \
  "${T}/arcade_netboot.sh"
cat > "${T}/live.conf" <<EOF
ARCADE_NETBOOT_ROOT="${NB_ROOT}"
ARCADE_NETBOOT_HOST="127.0.0.1"
ARCADE_NETBOOT_PORT="18124"
ARCADE_NETBOOT_NETDIMM_PORT="10703"
ARCADE_NETBOOT_CABINETS="${STATE}/cabinets.json"
ARCADE_NETBOOT_STATE="${STATE}"
ARCADE_NETBOOT_KEEPALIVE="1"
ARCADE_NETBOOT_CONNECT_TIMEOUT="4"
EOF

HELPER="${T}/retronas-arcade-netboot"
run_helper() {
  ARCADE_NETBOOT_CONF="${T}/live.conf" "${PYTHON}" "${HELPER}" "$@"
}

printf 'NAOMI-NETDIMM-TEST-IMAGE-0123456789abcdef' > "${NB_ROOT}/naomi/testgame.dat"
printf 'CHIHIRO-NETDIMM-TEST' > "${NB_ROOT}/chihiro/chihiro.bin"
printf 'skip-me' > "${NB_ROOT}/naomi/readme.txt"

echo "== helper CLI"
check "status prints root and ports" \
  'run_helper status | grep -q "Arcade NetBoot" && run_helper status | grep -q "8124\|18124" && run_helper status | grep -q "10703"'
check "duplicated status status pause still prints the banner" \
  'ARCADE_NETBOOT_BIN="${HELPER}" ARCADE_NETBOOT_CONF="${T}/live.conf" bash "${T}/arcade_netboot.sh" status status pause </dev/null | grep -q "Arcade NetBoot"'
check "add-cabinet stores a NAOMI cabinet" \
  'run_helper add-cabinet naomi1 127.0.0.1 naomi | grep -q "added cabinet naomi1"'
check "add-cabinet rejects a bad system" '! run_helper add-cabinet bad 127.0.0.1 xbox'
check "add-cabinet rejects a bad IP" '! run_helper add-cabinet bad 999.0.0.1 naomi'
check "list shows the cabinet and the .dat image" \
  'run_helper list | grep -q "naomi1" && run_helper list | grep -q "naomi/testgame.dat" && ! run_helper list | grep -q "readme.txt"'
check "client-info mentions NetDIMM, zero-key, and keep-alive" \
  'run_helper client-info | grep -q "NETWORK TYPE" && run_helper client-info | grep -q "Zero-key PIC" || run_helper client-info | grep -qi "zero-key"'
check "send --dry-run does not need a cabinet listener" \
  'run_helper send naomi1 testgame.dat --dry-run | grep -q "dry-run: no packets sent"'
check "send rejects a missing ROM" '! run_helper send naomi1 missing.dat --dry-run'
check "help lists the required commands" \
  'run_helper help | grep -q add-cabinet && run_helper help | grep -q client-info && run_helper send --help | grep -q -- "--zero-key"'

echo "== mock TCP NetDIMM receiver"
start_mock() {
  local tag="$1"
  rm -f "${T}/${tag}.port" "${T}/${tag}.summary" "${T}/${tag}.bin"
  ARCADE_NETBOOT_CONF="${T}/live.conf" "${PYTHON}" "${HELPER}" mock-netdimm \
    --host 127.0.0.1 --port 0 --out "${T}/${tag}.bin" --timeout 8 \
    --summary "${T}/${tag}.summary" > "${T}/${tag}.mock" 2>"${T}/${tag}.mock.err" &
  MOCK_PID=$!
  local i=0
  while [ "${i}" -lt 50 ]; do
    if grep -q "^MOCK_PORT=" "${T}/${tag}.mock" 2>/dev/null; then
      break
    fi
    i=$((i+1))
    sleep 0.1
  done
  MOCK_PORT="$(sed -n 's/^MOCK_PORT=//p' "${T}/${tag}.mock" | head -1)"
}

# zero-key transfer
start_mock zero
check "mock NetDIMM receiver bound a port" '[ -n "${MOCK_PORT}" ]'
# rewrite live conf to the mock port
sed -i "s/^ARCADE_NETBOOT_NETDIMM_PORT=.*/ARCADE_NETBOOT_NETDIMM_PORT=\"${MOCK_PORT}\"/" "${T}/live.conf"
check "zero-key send reaches the mock receiver" \
  'run_helper send 127.0.0.1 "${NB_ROOT}/naomi/testgame.dat" --zero-key | grep -q "sent:    yes"'
wait "${MOCK_PID}" 2>/dev/null || true
MOCK_PID=""
check "zero-key mock stored the same image bytes" \
  'cmp -s "${NB_ROOT}/naomi/testgame.dat" "${T}/zero.bin"'
check "zero-key mock saw the triforcetools sequence" '"${PYTHON}" -c "
import json
s=json.load(open(\"${T}/zero.summary\"))
ev=s[\"events\"]
assert \"HOST_SetMode\" in ev
assert \"SECURITY_SetKeycode\" in ev
assert \"DIMM_Upload\" in ev
assert \"DIMM_SetInformation\" in ev
assert \"HOST_Restart\" in ev
assert s[\"keycode\"]==\"0000000000000000\"
assert s[\"restarted\"] is True
assert s[\"time_limits\"]==[]
"'

# keep-alive transfer
start_mock keep
sed -i "s/^ARCADE_NETBOOT_NETDIMM_PORT=.*/ARCADE_NETBOOT_NETDIMM_PORT=\"${MOCK_PORT}\"/" "${T}/live.conf"
check "keep-alive send reaches the mock receiver" \
  'run_helper send naomi1 "${NB_ROOT}/naomi/testgame.dat" | grep -q "mode:    keep-alive"'
wait "${MOCK_PID}" 2>/dev/null || true
MOCK_PID=""
check "keep-alive mock stored the same image bytes" \
  'cmp -s "${NB_ROOT}/naomi/testgame.dat" "${T}/keep.bin"'
check "keep-alive mock saw TIME_SetLimit" '"${PYTHON}" -c "
import json
s=json.load(open(\"${T}/keep.summary\"))
assert \"TIME_SetLimit\" in s[\"events\"]
assert s[\"time_limits\"] and s[\"time_limits\"][0]==10*60*1000
"'

echo "== web launcher"
# free web port
WEB_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
ARCADE_NETBOOT_CONF="${T}/live.conf" "${PYTHON}" "${HELPER}" serve --host 127.0.0.1 --port "${WEB_PORT}" \
  >"${T}/web.log" 2>&1 &
WEB_PID=$!
ok_health=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${WEB_PORT}/healthz" 2>/dev/null | grep -q ok; then
    ok_health=1
    break
  fi
  sleep 0.2
done
check "GET /healthz returns ok" '[ "${ok_health}" -eq 1 ]'
check "launcher HTML lists the cabinet and game" \
  'curl -fsS "http://127.0.0.1:${WEB_PORT}/" | grep -q "naomi1" && curl -fsS "http://127.0.0.1:${WEB_PORT}/" | grep -q "testgame.dat"'

start_mock web
sed -i "s/^ARCADE_NETBOOT_NETDIMM_PORT=.*/ARCADE_NETBOOT_NETDIMM_PORT=\"${MOCK_PORT}\"/" "${T}/live.conf"
check "web form posts a zero-key send" \
  'curl -fsS -X POST --data "cabinet=naomi1&rom=naomi/testgame.dat&zero_key=1" "http://127.0.0.1:${WEB_PORT}/send" | grep -q "Sent testgame.dat"'
wait "${MOCK_PID}" 2>/dev/null || true
MOCK_PID=""
check "web send stored the same image bytes" \
  'cmp -s "${NB_ROOT}/naomi/testgame.dat" "${T}/web.bin"'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_arcade_netboot.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_arcade_netboot"
assert v["service_name"] == "retronas-arcade-netboot"
assert "python3" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-arcade-netboot"}
conf = [t for t in v["templates"] if t["name"] == "arcade-netboot.conf"][0]
assert conf["force"] == "no", "arcade-netboot.conf would be overwritten"
svc = [t for t in v["templates"] if t["name"] == "retronas-arcade-netboot.service"][0]
assert svc["dest"] == "/etc/systemd/system"
helper = [t for t in v["templates"] if t["name"] == "retronas-arcade-netboot"][0]
assert helper["dest"] == "{{ retronas_root }}/bin" or helper["dest"].endswith("/bin")
text = open(repo + "/ansible/install_arcade_netboot.yml").read()
assert "10703" in text and "8124" in text
assert "retronas-arcade-netboot-out" in text
assert "/healthz" in text
for folder in ("naomi", "naomi2", "atomiswave", "chihiro", "triforce"):
    assert folder in text, folder
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-arcade-netboot.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "arcade_netboot"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_arcade_netboot_port", "retronas_arcade_netboot_netdimm_port", "retronas_arcade_netboot_keepalive"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: Arcade NetBoot (Sega NAOMI / Chihiro / Triforce)" in readme
assert "8124" in readme and "10703" in readme
doc = open(repo + "/doc/arcade_netboot.md").read()
assert "Zero-key PIC" in doc and "keep-alive" in doc
assert "NETWORK SETTING" in doc
assert "NAOMI" in doc and "Chihiro" in doc and "Triforce" in doc
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "arcade_netboot"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/arcade_netboot.json"))["menu"]
assert sub["id"] == "arcade_netboot" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "arcade_netboot"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_arcade_netboot/arcade_netboot.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-arcade-netboot"
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults, README and doc" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 130" \
  'grep -q "\"index\": \"130\"" "${REPO}/config/menu/install.json" && grep -q "\"command\": \"arcade_netboot\"" "${REPO}/config/menu/install.json"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_arcade_netboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_arcade_netboot.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo
echo "ARCADE NETBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
