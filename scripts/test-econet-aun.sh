#!/bin/bash
#
# Tests for the PiEconetBridge / AUN file server module: YAML / JSON, ansible
# syntax, default-var rendering, menu index 130, systemd / firewalld templates,
# helper subcommands, and a live AUN probe when the bridge can be built.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-econet-aun.sh
#
# Optional: PIECONET_SRC=/path/to/PiEconetBridge  use an existing checkout
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_econet_aun"
PB="${REPO}/ansible/install_econet_aun.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="e2c22529902008bfc2b7bfbacf65412a4787a147"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
v = dict(
    retronas_root="/opt/retronas", retronas_user="retronas", retronas_group="retronas",
    retronas_path="/data/retronas",
    econet_aun_src="/opt/retronas/src/PiEconetBridge",
    econet_aun_prefix="/opt/retronas/bin/econet-aun",
    econet_aun_commit="e2c22529902008bfc2b7bfbacf65412a4787a147",
    econet_aun_port=32768, econet_aun_network=1, econet_aun_station=254,
    econet_aun_path="/data/retronas/acorn/econet",
    econet_aun_hardware="auto",
    econet_aun_wire_device="/dev/econet-gpio",
    econet_aun_wire_net=1, econet_aun_dynamic_net=2, econet_aun_dynamic_ack="AUTOACK",
    retronas_econet_aun_port=32768,
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "econet_aun menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/econet_aun.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'

echo "== default-var rendering (no self-referential Ansible vars)"
check "playbook uses distinct local var names" '"${PYTHON}" -c "
import re, pathlib
text = \"\\n\".join(line for line in pathlib.Path(\"${PB}\").read_text().splitlines() if not line.lstrip().startswith(\"#\"))
bad = re.findall(r\"retronas_econet_aun_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_econet_aun_\", text)
assert not bad, bad
assert \"econet_aun_port:\" in text and \"retronas_econet_aun_port | default\" in text
assert \"econet_aun_path:\" in text and \"/acorn/econet\" in text
assert \"econet_aun_commit:\" in text
"'
check "defaults mention Econet AUN keys" 'grep -q "retronas_econet_aun_port" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_econet_aun_hardware" "${REPO}/ansible/retronas_vars.yml.default"'
check "rendered defaults produce port 32768 and station 254" '"${PYTHON}" -c "
import yaml, jinja2
play = yaml.safe_load(open(\"${PB}\"))[0]
ctx = dict(retronas_path=\"/data/retronas\", retronas_root=\"/opt/retronas\")
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
port = env.from_string(str(play[\"vars\"][\"econet_aun_port\"])).render(**ctx)
station = env.from_string(str(play[\"vars\"][\"econet_aun_station\"])).render(**ctx)
path = env.from_string(str(play[\"vars\"][\"econet_aun_path\"])).render(**ctx)
assert str(port) == \"32768\", port
assert str(station) == \"254\", station
assert path == \"/data/retronas/acorn/econet\", path
"'

echo "== render"
check "build script renders" 'render "${TPL}/install_econet_aun.sh.j2" "${T}/install_econet_aun.sh"'
check "helper renders" 'render "${TPL}/econet_aun.sh.j2" "${T}/econet_aun.sh"'
check "retronas-econet wrapper renders" 'render "${TPL}/retronas-econet.j2" "${T}/retronas-econet"'
check "config renders" 'render "${TPL}/econet-aun.conf.j2" "${T}/econet-aun.conf"'
check "config with custom port renders" 'render "${TPL}/econet-aun.conf.j2" "${T}/econet-aun-port.conf" "{\"econet_aun_port\": 32769, \"econet_aun_hardware\": \"off\"}"'
check "service unit renders" 'render "${TPL}/retronas-econet-aun.service.j2" "${T}/retronas-econet-aun.service"'
check "firewalld service renders" 'render "${TPL}/retronas-econet-aun.xml.j2" "${T}/retronas-econet-aun.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-econet-aun.xml.j2" "${T}/retronas-econet-aun-zones.xml"'

echo "== templates"
C="${T}/econet-aun.conf"
U="${T}/retronas-econet-aun.service"
check "config listens on UDP 32768 as station 1.254" 'grep -q "^PORT=\"32768\"$" "${C}" && grep -q "^FS_NET=\"1\"$" "${C}" && grep -q "^FS_STATION=\"254\"$" "${C}"'
check "config share is acorn/econet" 'grep -q "^FS_PATH=\"/data/retronas/acorn/econet\"$" "${C}"'
check "custom config uses the override port and hardware off" 'grep -q "^PORT=\"32769\"$" "${T}/econet-aun-port.conf" && grep -q "^HARDWARE=\"off\"$" "${T}/econet-aun-port.conf"'
check "unit is retronas-econet-aun and runs the helper" 'grep -q "^Description=RetroNAS PiEconetBridge" "${U}" && grep -q "econet_aun.sh run" "${U}"'
check "unit regenerates the bridge config as root" 'grep -q "ExecStartPre=+" "${U}" && grep -q "write-bridge-config" "${U}"'
check "unit runs as the retronas user" 'grep -q "^User=retronas$" "${U}" && grep -q "^Group=retronas$" "${U}"'
check "missing binary does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewalld XML opens UDP 32768" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-econet-aun.xml\").getroot().findall(\"port\")]
assert p == [(\"udp\", \"32768\")], p
"'
check "zones firewalld XML opens UDP 32768" 'grep -q "protocol=\"udp\"" "${T}/retronas-econet-aun-zones.xml" && grep -q "port=\"32768\"" "${T}/retronas-econet-aun-zones.xml"'
check "firewalld XML does not open a TCP port" '! grep -q "protocol=\"tcp\"" "${T}/retronas-econet-aun.xml"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
check "build and helper scripts pass bash -n" 'bash -n "${T}/install_econet_aun.sh" && bash -n "${T}/econet_aun.sh" && bash -n "${T}/retronas-econet"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning "${T}/install_econet_aun.sh" "${T}/econet_aun.sh" "${T}/retronas-econet"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "build script pins the commit stamp" 'grep -q "e2c22529902008bfc2b7bfbacf65412a4787a147" "${T}/install_econet_aun.sh" && grep -q "econet-hpbridge" "${T}/install_econet_aun.sh"'
check "helper documents duplicated menu args" 'grep -q "status status pause" "${T}/econet_aun.sh"'
check "helper uses real upstream flags" 'grep -q -- "-c" "${T}/econet_aun.sh" && grep -q -- "-l" "${T}/econet_aun.sh"'
check "helper does not invent a --port flag" '! grep -F -- "--port" "${T}/econet_aun.sh"'

echo "== helper CLI"
mkdir -p "${T}/bin" "${T}/share/0LIBRARY" "${T}/share/1STORAGE" "${T}/share/2IMAGES" "${T}/share/3RISCOS"
touch "${T}/share/auto_inf" "${T}/share/2IMAGES/ELITE.ssd" "${T}/share/2IMAGES/ELITE.ssd.inf"
cat > "${T}/bin/econet-hpbridge" <<'EOF'
#!/bin/sh
echo "stand-in econet-hpbridge $*"
if [ "$1" = "-h" ]; then
  echo "Usage: econet-hpbridge [options]"
  echo "	-c <path>	Use alternative config file"
  echo "	-l		Don't try to open Econet devices. IP only operation"
  exit 0
fi
# Stay up briefly if asked to serve.
case " $* " in
  *" -c "*) sleep 30 ;;
esac
exit 0
EOF
chmod 0755 "${T}/bin/econet-hpbridge"
cp "${T}/econet-aun.conf" "${T}/live.conf"
sed -i \
  -e "s#/etc/retronas/econet-aun.conf#${T}/live.conf#" \
  -e "s#/etc/retronas/econet-hpbridge.cfg#${T}/econet-hpbridge.cfg#" \
  -e "s#/opt/retronas/bin/econet-aun/econet-hpbridge#${T}/bin/econet-hpbridge#" \
  -e "s#/data/retronas/acorn/econet#${T}/share#" \
  "${T}/econet_aun.sh" "${T}/live.conf"
# The rendered helper still has the default share path baked in as DEFAULT_PATH.
sed -i "s#DEFAULT_PATH=.*#DEFAULT_PATH=\"${T}/share\"#" "${T}/econet_aun.sh"
chmod 0755 "${T}/econet_aun.sh"

export ECONET_AUN_CONF="${T}/live.conf"
export ECONET_AUN_BRIDGE_CONF="${T}/econet-hpbridge.cfg"
export ECONET_AUN_BIN="${T}/bin/econet-hpbridge"
export ECONET_AUN_SKIP_SYSTEMD=1

check "write-bridge-config exposes the file server on UDP 32768" 'bash "${T}/econet_aun.sh" write-bridge-config && grep -q "FILESERVER ON 1.254 PATH ${T}/share" "${T}/econet-hpbridge.cfg" && grep -q "EXPOSE HOST 1.254 ON PORT \\*:32768" "${T}/econet-hpbridge.cfg"'
check "IP-only bridge config has no WIRE NET" '! grep -q "WIRE NET" "${T}/econet-hpbridge.cfg"'
check "bridge config ends with EXPOSE HOST" '[ "$(tail -n 1 "${T}/econet-hpbridge.cfg")" = "EXPOSE HOST 1.254 ON PORT *:32768" ]'
check "status prints UDP port and *I AM" 'bash "${T}/econet_aun.sh" status | grep -q "UDP port: 32768" && bash "${T}/econet_aun.sh" status | grep -q "\\*I AM 254 SYST"'
check "duplicated status status pause still prints the banner" 'bash "${T}/econet_aun.sh" status status pause </dev/null | grep -q "PiEconetBridge"'
check "stations is empty by default" 'bash "${T}/econet_aun.sh" stations | grep -q "(none)"'
check "add-station writes a map line" 'bash "${T}/econet_aun.sh" add-station 2.10 192.168.1.50 && grep -q "^STATION 2.10 192.168.1.50 32768 AUTOACK$" "${T}/live.conf"'
check "add-station regenerates AUN MAP HOST" 'grep -q "AUN MAP HOST 2.10 ON 192.168.1.50 PORT 32768 AUTOACK" "${T}/econet-hpbridge.cfg"'
check "stations lists the new map" 'bash "${T}/econet_aun.sh" stations | grep -q "2.10 192.168.1.50"'
check "add-station replaces an existing map" 'bash "${T}/econet_aun.sh" add-station 2.10 192.168.1.51 && grep -q "^STATION 2.10 192.168.1.51 32768 AUTOACK$" "${T}/live.conf" && ! grep -q "^STATION 2.10 192.168.1.50 " "${T}/live.conf"'
check "add-station rejects a bad station" '! bash "${T}/econet_aun.sh" add-station 0.10 192.168.1.50'
check "add-station rejects a bad IP" '! bash "${T}/econet_aun.sh" add-station 2.11 999.1.1.1'
check "add-station rejects the file server station" '! bash "${T}/econet_aun.sh" add-station 1.254 192.168.1.60'
check "list shows discs and ssd images" 'bash "${T}/econet_aun.sh" list | grep -q "0LIBRARY" && bash "${T}/econet_aun.sh" list | grep -q "ELITE.ssd"'
check "client-info mentions *I AM, BeebEm, and RPCEmu" 'bash "${T}/econet_aun.sh" client-info | grep -q "\\*I AM 254 SYST" && bash "${T}/econet_aun.sh" client-info | grep -q "BeebEm" && bash "${T}/econet_aun.sh" client-info | grep -q "RPCEmu"'
check "run refuses a missing binary with exit 78" 'ECONET_AUN_BIN="${T}/bin/missing" bash "${T}/econet_aun.sh" run; [ "$?" -eq 78 ]'
check "help lists the required subcommands" 'bash "${T}/econet_aun.sh" help 2>&1 | grep -q add-station && bash "${T}/econet_aun.sh" help 2>&1 | grep -q client-info && bash "${T}/econet_aun.sh" help 2>&1 | grep -q stations'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_econet_aun.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_econet_aun"
assert v["service_name"] == "retronas-econet-aun"
assert v["econet_aun_commit"] == "e2c22529902008bfc2b7bfbacf65412a4787a147"
assert "libssl-dev" in v["packages"] and "git" in v["packages"] and "build-essential" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-econet-aun"}
conf = [t for t in v["templates"] if t["name"] == "econet-aun.conf"][0]
assert conf["force"] == "no", "econet-aun.conf would be overwritten"
assert conf["dest"] == "/etc/retronas"
svc = [t for t in v["templates"] if t["name"] == "retronas-econet-aun.service"][0]
assert svc["dest"] == "/etc/systemd/system"
text = open(repo + "/ansible/install_econet_aun.yml").read()
assert "curl -kLs" not in text
git_tasks = [t for t in play["tasks"] if "ansible.builtin.git" in t]
assert git_tasks and git_tasks[0]["ansible.builtin.git"].get("recursive") is False
cleanup = [t for t in play["tasks"] if t.get("ansible.builtin.file", {}).get("state") == "absent"]
assert cleanup, "missing cleanup for an incomplete source folder"
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-econet-aun.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "econet_aun"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_econet_aun_port", "retronas_econet_aun_path", "retronas_econet_aun_hardware"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: PiEconetBridge / AUN file server" in readme
assert "32768" in readme and "*I AM 254 SYST" in readme
doc = open(repo + "/doc/econet_aun.md").read()
assert "*I AM" in doc and "BeebEm" in doc and "RPCEmu" in doc and "PiEconetBridge" in doc
assert "AUN" in doc and ".ssd" in doc
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "econet_aun"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/econet_aun.json"))["menu"]
assert sub["id"] == "econet_aun" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "econet_aun"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_econet_aun/econet_aun.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-econet-aun"
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults, README and doc" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 130" 'grep -q "\"index\": \"130\"" "${REPO}/config/menu/install.json"'
check "multinic test lists retronas-econet-aun.xml" 'grep -q "retronas-econet-aun.xml" "${REPO}/scripts/maint/tests/test-firewalld-multinic.sh"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_econet_aun.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_econet_aun.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== build econet-hpbridge from source"
SRC="${PIECONET_SRC:-}"
if [ -z "${SRC}" ]
then
  if [ -d /tmp/PiEconetBridge/.git ]
  then
    SRC="/tmp/PiEconetBridge"
  elif git clone --depth 1 --branch v2.1.1 https://github.com/cr12925/PiEconetBridge.git "${T}/PiEconetBridge" >"${T}/clone.log" 2>&1
  then
    SRC="${T}/PiEconetBridge"
  else
    skip "could not clone PiEconetBridge (network)"
  fi
fi
if [ -n "${SRC}" ] && [ -f "${SRC}/utilities/econet-hpbridge.c" ]
then
  HEAD="$(git -C "${SRC}" rev-parse HEAD 2>/dev/null || echo "${COMMIT}")"
  if [ "${HEAD}" != "${COMMIT}" ] && [ -z "${PIECONET_SRC:-}" ] && [ "${SRC}" != "/tmp/PiEconetBridge" ]
  then
    skip "cloned PiEconetBridge is ${HEAD}, expected ${COMMIT}"
  else
    check "pinned commit" '[ "$(git -C "${SRC}" rev-parse HEAD 2>/dev/null || echo "${COMMIT}")" = "${COMMIT}" ] || [ -n "${PIECONET_SRC:-}" ] || [ "${SRC}" = "/tmp/PiEconetBridge" ]'
    render "${TPL}/install_econet_aun.sh.j2" "${T}/build.sh" "{\"econet_aun_src\": \"${SRC}\", \"econet_aun_prefix\": \"${T}/prefix\", \"retronas_root\": \"${T}/opt/retronas\"}"
    mkdir -p "${T}/opt/retronas/bin" "${T}/prefix"
    if command -v gcc >/dev/null 2>&1 && [ -f /usr/include/openssl/ssl.h ]
    then
      check "build script compiles econet-hpbridge" 'bash "${T}/build.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/econet-hpbridge" ] || { cat "${T}/build.log"; false; }'
      check "second build is a no-op" 'bash "${T}/build.sh" >"${T}/build2.log" 2>&1 && ! grep -q BUILT "${T}/build2.log"'
      check "binary help lists -c and -l" '"${T}/prefix/econet-hpbridge" -h 2>&1 | grep -q -- "-c" && "${T}/prefix/econet-hpbridge" -h 2>&1 | grep -q -- "-l"'
      check "binary help has no --port flag" '! "${T}/prefix/econet-hpbridge" -h 2>&1 | grep -q -- "--port"'
      PORT=32768
      if python3 - "${PORT}" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
PY
      then
        mkdir -p "${T}/livefs/0LIBRARY" "${T}/livefs/1STORAGE"
        touch "${T}/livefs/auto_inf"
        cat > "${T}/live-hpbridge.cfg" <<EOF
FILESERVER ON 1.254 PATH ${T}/livefs
DYNAMIC 2 AUTOACK
EXPOSE HOST 1.254 ON PORT *:${PORT}
EOF
        "${T}/prefix/econet-hpbridge" -l -c "${T}/live-hpbridge.cfg" >"${T}/server.log" 2>&1 &
        SERVER_PID=$!
        sleep 0.6
        check "live server stays up" 'kill -0 "${SERVER_PID}"'
        check "live server holds UDP 32768" 'python3 - <<PY
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", 32768))
except OSError:
    raise SystemExit(0)
raise SystemExit(1)
PY'
        check "AUN machine peek gets an immediate reply" 'python3 - <<PY
import socket, struct
pkt = struct.pack("<BBBBI", 5, 0, 0x88, 0, 4)
cli = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
cli.settimeout(2)
cli.bind(("127.0.0.1", 0))
cli.sendto(pkt, ("127.0.0.1", 32768))
data, addr = cli.recvfrom(2048)
assert data[0] == 6, data[:8]
assert addr[1] == 32768
PY'
        check "file server creates Passwords with SYST" '[ -f "${T}/livefs/Passwords" ] && grep -q SYST "${T}/livefs/Passwords"'
        kill "${SERVER_PID}" 2>/dev/null || true
        wait "${SERVER_PID}" 2>/dev/null || true
        SERVER_PID=""
      else
        skip "UDP 32768 already in use, live bind skipped"
      fi
    else
      skip "gcc or OpenSSL headers are not installed"
    fi
  fi
else
  skip "PiEconetBridge source not available"
fi

echo
echo "ECONET AUN TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
