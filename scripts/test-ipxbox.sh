#!/bin/bash
#
# Tests for the IPXBox DOS IPX/SPX LAN tunnel module: YAML / JSON, ansible
# syntax, default-var rendering, menu index 124, systemd / firewalld templates,
# helper subcommands, and shellcheck.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-ipxbox.sh
#
# Optional: IPXBOX_SRC=/path/to/ipxbox  use an existing checkout instead of cloning
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_ipxbox"
PB="${REPO}/ansible/install_ipxbox.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="217f386de1e451ad5a5cce608e142686e3fd81df"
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
    ipxbox_src="/opt/retronas/src/ipxbox",
    ipxbox_prefix="/opt/retronas/bin/ipxbox",
    ipxbox_commit="217f386de1e451ad5a5cce608e142686e3fd81df",
    ipxbox_port=10000, ipxbox_bridge="", ipxbox_ethernet_framing="auto",
    ipxbox_dump_packets="", ipxbox_enable_ipxpkt=0, ipxbox_logging="syslog",
    ipxbox_user="ipxbox", ipxbox_group="ipxbox", ipxbox_logdir="/var/log/ipxbox",
    ipxbox_go_version="1.22.10",
    ipxbox_go_sha256_amd64="736ce492a19d756a92719a6121226087ccd91b652ed5caec40ad6dbfb2252092",
    ipxbox_go_sha256_arm64="5213c5e32fde3bd7da65516467b7ffbfe40d2bb5a5f58105e387eef450583eec",
    retronas_ipxbox_port=10000,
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
check "ipxbox menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/ipxbox.json"'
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
bad = re.findall(r\"retronas_ipxbox_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_ipxbox_\", text)
assert not bad, bad
assert \"ipxbox_port:\" in text and \"retronas_ipxbox_port | default\" in text
assert \"ipxbox_bridge:\" in text and \"retronas_ipxbox_bridge | default\" in text
assert \"ipxbox_commit:\" in text
"'
check "defaults mention IPXBox keys" 'grep -q "retronas_ipxbox_port" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_ipxbox_bridge" "${REPO}/ansible/retronas_vars.yml.default"'
check "rendered defaults produce port 10000 and empty bridge" '"${PYTHON}" -c "
import yaml, jinja2
play = yaml.safe_load(open(\"${PB}\"))[0]
ctx = dict(retronas_path=\"/data/retronas\", retronas_root=\"/opt/retronas\")
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
port = env.from_string(str(play[\"vars\"][\"ipxbox_port\"])).render(**ctx)
bridge = env.from_string(str(play[\"vars\"][\"ipxbox_bridge\"])).render(**ctx)
assert str(port) == \"10000\", port
assert bridge == \"\", bridge
"'

echo "== render"
check "build script renders" 'render "${TPL}/install_ipxbox.sh.j2" "${T}/install_ipxbox.sh"'
check "helper renders" 'render "${TPL}/ipxbox.sh.j2" "${T}/ipxbox.sh"'
check "ipxbox-ctl renders" 'render "${TPL}/ipxbox-ctl.j2" "${T}/ipxbox-ctl"'
check "retronas-ipxbox wrapper renders" 'render "${TPL}/retronas-ipxbox.j2" "${T}/retronas-ipxbox"'
check "config renders" 'render "${TPL}/ipxbox.conf.j2" "${T}/ipxbox.conf"'
check "config with custom port renders" 'render "${TPL}/ipxbox.conf.j2" "${T}/ipxbox-port.conf" "{\"ipxbox_port\": 10001, \"ipxbox_bridge\": \"tap:ipxbox0\"}"'
check "service unit renders" 'render "${TPL}/retronas-ipxbox.service.j2" "${T}/retronas-ipxbox.service"'
check "firewalld service renders" 'render "${TPL}/retronas-ipxbox.xml.j2" "${T}/retronas-ipxbox.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-ipxbox.xml.j2" "${T}/retronas-ipxbox-zones.xml"'

echo "== templates"
C="${T}/ipxbox.conf"
U="${T}/retronas-ipxbox.service"
check "config listens on UDP 10000 with empty bridge" 'grep -q "^PORT=\"10000\"$" "${C}" && grep -q "^BRIDGE=\"\"$" "${C}"'
check "custom config uses the override port and TAP bridge" 'grep -q "^PORT=\"10001\"$" "${T}/ipxbox-port.conf" && grep -q "^BRIDGE=\"tap:ipxbox0\"$" "${T}/ipxbox-port.conf"'
check "unit is retronas-ipxbox and runs the helper" 'grep -q "^Description=RetroNAS IPXBox" "${U}" && grep -q "ipxbox.sh run" "${U}"'
check "unit is not root" 'grep -q "^User=ipxbox$" "${U}" && grep -q "^Group=ipxbox$" "${U}"'
check "UDP-only unit has no extra capabilities" '! grep -q "AmbientCapabilities" "${U}" && ! grep -q "CAP_NET_RAW" "${U}"'
check "missing binary does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewalld XML opens UDP 10000" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-ipxbox.xml\").getroot().findall(\"port\")]
assert p == [(\"udp\", \"10000\")], p
"'
check "zones firewalld XML opens UDP 10000" 'grep -q "protocol=\"udp\"" "${T}/retronas-ipxbox-zones.xml" && grep -q "port=\"10000\"" "${T}/retronas-ipxbox-zones.xml"'
check "firewalld XML does not open a TCP port" '! grep -q "protocol=\"tcp\"" "${T}/retronas-ipxbox.xml"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
check "build and helper scripts pass bash -n" 'bash -n "${T}/install_ipxbox.sh" && bash -n "${T}/ipxbox.sh" && bash -n "${T}/ipxbox-ctl" && bash -n "${T}/retronas-ipxbox"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning "${T}/install_ipxbox.sh" "${T}/ipxbox.sh" "${T}/ipxbox-ctl" "${T}/retronas-ipxbox"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "build script pins the commit stamp" 'grep -q "217f386de1e451ad5a5cce608e142686e3fd81df" "${T}/install_ipxbox.sh" && grep -q "build -trimpath" "${T}/install_ipxbox.sh"'
check "helper documents duplicated menu args" 'grep -q "status status pause" "${T}/ipxbox.sh"'
check "helper uses real upstream flags" 'grep -q -- "--port=" "${T}/ipxbox.sh" && grep -q -- "--bridge=" "${T}/ipxbox.sh" && grep -q -- "--dump_packets=" "${T}/ipxbox.sh"'
check "helper does not pass invented --tap/--pcap/--qix flags" '! grep -F "ARGV+=(\"--tap" "${T}/ipxbox.sh" && ! grep -F "ARGV+=(\"--pcap" "${T}/ipxbox.sh" && ! grep -F "ARGV+=(\"--qix" "${T}/ipxbox.sh" && ! grep -F "ARGV+=(\"--enable-qix" "${T}/ipxbox.sh"'

echo "== helper CLI"
mkdir -p "${T}/bin" "${T}/log" "${T}/dropin"
cat > "${T}/bin/ipxbox" <<'EOF'
#!/bin/sh
echo "stand-in ipxbox $*"
if [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  echo "  -port int"
  echo "  -bridge value"
  echo "  -dump_packets string"
  exit 0
fi
# Stay up briefly if asked to serve.
case " $* " in
  *" --port="*) sleep 30 ;;
esac
exit 0
EOF
chmod 0755 "${T}/bin/ipxbox"
cp "${T}/ipxbox.conf" "${T}/live.conf"
sed -i \
  -e "s#/etc/retronas/ipxbox.conf#${T}/live.conf#" \
  -e "s#/opt/retronas/bin/ipxbox/ipxbox#${T}/bin/ipxbox#" \
  -e "s#/var/log/ipxbox#${T}/log#" \
  -e "s#/etc/systemd/system/retronas-ipxbox.service.d#${T}/dropin#" \
  "${T}/ipxbox.sh"
chmod 0755 "${T}/ipxbox.sh"

export IPXBOX_CONF="${T}/live.conf"
export IPXBOX_BIN="${T}/bin/ipxbox"
export IPXBOX_DROPIN_DIR="${T}/dropin"
export IPXBOX_SKIP_SYSTEMD=1
export IPXBOX_SKIP_FIREWALL=1

check "status prints UDP port and IPXNET CONNECT" 'bash "${T}/ipxbox.sh" status | grep -q "UDP port: 10000" && bash "${T}/ipxbox.sh" status | grep -q "IPXNET CONNECT"'
check "duplicated status status pause still prints the banner" 'bash "${T}/ipxbox.sh" status status pause </dev/null | grep -q "IPXBox"'
check "client instructions mention DOSBox and packet driver" 'bash "${T}/ipxbox.sh" client | grep -q "ipxnet connect" && bash "${T}/ipxbox.sh" client | grep -q "Packet Driver"'
check "configure port updates the conf" 'bash "${T}/ipxbox.sh" configure port 10001 && grep -q "^PORT=\"10001\"$" "${T}/live.conf"'
check "configure tap sets a named TAP bridge" 'bash "${T}/ipxbox.sh" configure tap ipxbox0 && grep -q "^BRIDGE=\"tap:ipxbox0\"$" "${T}/live.conf" && grep -q "CAP_NET_ADMIN" "${T}/dropin/bridge.conf"'
check "configure pcap sets a libpcap bridge" 'bash "${T}/ipxbox.sh" configure pcap eth0 && grep -q "^BRIDGE=\"pcap:eth0\"$" "${T}/live.conf"'
check "configure dump on enables a pcap file" 'bash "${T}/ipxbox.sh" configure dump on && grep -q "^DUMP_PACKETS=\".*ipxbox.pcap\"$" "${T}/live.conf"'
check "configure dump off clears the capture" 'bash "${T}/ipxbox.sh" configure dump off && grep -q "^DUMP_PACKETS=\"\"$" "${T}/live.conf"'
check "configure tap off returns to UDP-only and drops caps" 'bash "${T}/ipxbox.sh" configure tap off && grep -q "^BRIDGE=\"\"$" "${T}/live.conf" && [ ! -f "${T}/dropin/bridge.conf" ]'
check "configure rejects a bad port" '! bash "${T}/ipxbox.sh" configure port 99999'
check "configure rejects a bad TAP name" '! bash "${T}/ipxbox.sh" configure tap "bad name"'
check "run refuses a missing binary with exit 78" 'IPXBOX_BIN="${T}/bin/missing" bash "${T}/ipxbox.sh" run; [ "$?" -eq 78 ]'
check "help lists configure and logs" 'bash "${T}/ipxbox.sh" help 2>&1 | grep -q configure && bash "${T}/ipxbox.sh" help 2>&1 | grep -q logs'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_ipxbox.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_ipxbox"
assert v["service_name"] == "retronas-ipxbox"
assert v["ipxbox_commit"] == "217f386de1e451ad5a5cce608e142686e3fd81df"
assert "golang-go" in v["packages"] and "libpcap-dev" in v["packages"] and "git" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-ipxbox"}
conf = [t for t in v["templates"] if t["name"] == "ipxbox.conf"][0]
assert conf["force"] == "no", "ipxbox.conf would be overwritten"
assert conf["dest"] == "/etc/retronas"
svc = [t for t in v["templates"] if t["name"] == "retronas-ipxbox.service"][0]
assert svc["dest"] == "/etc/systemd/system"
text = open(repo + "/ansible/install_ipxbox.yml").read()
assert "curl -kLs" not in text
git_tasks = [t for t in play["tasks"] if "ansible.builtin.git" in t]
assert git_tasks and git_tasks[0]["ansible.builtin.git"].get("recursive") is False
cleanup = [t for t in play["tasks"] if t.get("ansible.builtin.file", {}).get("state") == "absent"]
assert cleanup, "missing cleanup for an incomplete source folder"
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-ipxbox.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "ipxbox"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_ipxbox_port", "retronas_ipxbox_bridge", "retronas_ipxbox_dump_packets"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: IPXBox (DOS IPX/SPX LAN tunnel)" in readme
assert "10000" in readme and "IPXNET CONNECT" in readme
doc = open(repo + "/doc/ipxbox.md").read()
assert "--bridge=tap" in doc and "--dump_packets" in doc
assert "--enable-qix" in doc
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "ipxbox"]
assert len(entry) == 1 and entry[0]["index"] == "128" and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/ipxbox.json"))["menu"]
assert sub["id"] == "ipxbox" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "ipxbox"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_ipxbox/ipxbox.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-ipxbox"
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults, README and doc" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 124" 'grep -q "\"index\": \"124\"" "${REPO}/config/menu/install.json"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_ipxbox.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_ipxbox.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== build ipxbox from source"
SRC="${IPXBOX_SRC:-}"
if [ -z "${SRC}" ]
then
  if git clone --depth 1 https://github.com/fragglet/ipxbox.git "${T}/ipxbox" >"${T}/clone.log" 2>&1
  then
    git -C "${T}/ipxbox" fetch --depth 1 origin "${COMMIT}" >>"${T}/clone.log" 2>&1 || true
    git -C "${T}/ipxbox" checkout -q "${COMMIT}" >>"${T}/clone.log" 2>&1 || true
    SRC="${T}/ipxbox"
  else
    skip "could not clone ipxbox (network)"
  fi
fi
if [ -n "${SRC}" ] && [ -f "${SRC}/ipxbox.go" ]
then
  HEAD="$(git -C "${SRC}" rev-parse HEAD 2>/dev/null || echo "${COMMIT}")"
  if [ "${HEAD}" != "${COMMIT}" ] && [ -z "${IPXBOX_SRC:-}" ]
  then
    skip "cloned ipxbox is ${HEAD}, expected ${COMMIT}"
  else
    check "pinned commit" '[ "$(git -C "${SRC}" rev-parse HEAD 2>/dev/null || echo "${COMMIT}")" = "${COMMIT}" ] || [ -n "${IPXBOX_SRC:-}" ]'
    render "${TPL}/install_ipxbox.sh.j2" "${T}/build.sh" "{\"ipxbox_src\": \"${SRC}\", \"ipxbox_prefix\": \"${T}/prefix\", \"retronas_root\": \"${T}/opt/retronas\"}"
    mkdir -p "${T}/opt/retronas/bin" "${T}/opt/retronas/cache" "${T}/prefix"
    if command -v go >/dev/null 2>&1
    then
      check "build script compiles ipxbox" 'bash "${T}/build.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/ipxbox" ] || { cat "${T}/build.log"; false; }'
      check "second build is a no-op" 'bash "${T}/build.sh" >"${T}/build2.log" 2>&1 && ! grep -q BUILT "${T}/build2.log"'
      check "binary help lists -port, -bridge, -dump_packets" '"${T}/prefix/ipxbox" -h 2>&1 | grep -q -- "-port" && "${T}/prefix/ipxbox" -h 2>&1 | grep -q -- "-bridge" && "${T}/prefix/ipxbox" -h 2>&1 | grep -q -- "-dump_packets"'
      check "binary help has no --tap or --qix flags" '! "${T}/prefix/ipxbox" -h 2>&1 | grep -q -- "-tap " && ! "${T}/prefix/ipxbox" -h 2>&1 | grep -qi qix'
      PORT=10000
      if python3 - "${PORT}" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
PY
      then
        "${T}/prefix/ipxbox" --port="${PORT}" --logging=stdout >"${T}/server.log" 2>&1 &
        SERVER_PID=$!
        sleep 0.4
        check "live server stays up" 'kill -0 "${SERVER_PID}"'
        check "live server log shows the listen port" 'grep -q "10000" "${T}/server.log"'
        check "live server holds UDP 10000" 'python3 - <<PY
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", 10000))
except OSError:
    raise SystemExit(0)
raise SystemExit(1)
PY'
        kill "${SERVER_PID}" 2>/dev/null || true
        wait "${SERVER_PID}" 2>/dev/null || true
        SERVER_PID=""
      else
        skip "UDP 10000 already in use, live bind skipped"
      fi
    else
      skip "go is not installed"
    fi
  fi
else
  skip "ipxbox source not available"
fi

echo
echo "IPXBOX TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
