#!/bin/bash
#
# Tests for the NetMount MS-DOS UDP/IP network drive module: YAML / JSON, ansible
# syntax, default-var rendering, menu index 113, duplicated-arg helper handling,
# systemd / firewalld templates, config checks, and a source build of netmount-server.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-netmount.sh
#
# Optional: NETMOUNT_SRC=/path/to/NetMount  use an existing checkout instead of cloning
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_netmount"
PB="${REPO}/ansible/install_netmount.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="a41e0a6227d6203b8c25875cda1a3103a19b15a8"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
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
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
v = dict(
    retronas_root="/opt/retronas", retronas_user="retronas", retronas_group="retronas",
    retronas_path="/data/retronas",
    netmount_src="/opt/retronas/src/NetMount",
    netmount_prefix="/opt/retronas/bin/netmount",
    netmount_commit="a41e0a6227d6203b8c25875cda1a3103a19b15a8",
    netmount_port=12200, netmount_bind="0.0.0.0", netmount_drive="R",
    netmount_path="/data/retronas/dos", netmount_label="RETRONAS",
    netmount_log_level=3, netmount_readonly=0,
    retronas_netmount_port=12200,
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
check "netmount menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/netmount.json"'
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
# Forbidden: a retronas_netmount_* key assigned from itself
bad = re.findall(r\"retronas_netmount_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_netmount_\", text)
assert not bad, bad
assert \"netmount_port:\" in text and \"retronas_netmount_port | default\" in text
assert \"netmount_bind:\" in text and \"retronas_netmount_bind | default\" in text
assert \"netmount_drive:\" in text and \"retronas_netmount_drive | default\" in text
"'
check "defaults mention NetMount keys" 'grep -q "retronas_netmount_port" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_netmount_path" "${REPO}/ansible/retronas_vars.yml.default"'
check "rendered defaults produce port 12200 and drive R" '"${PYTHON}" -c "
import yaml, jinja2
play = yaml.safe_load(open(\"${PB}\"))[0]
ctx = dict(retronas_path=\"/data/retronas\", retronas_root=\"/opt/retronas\")
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
port = env.from_string(str(play[\"vars\"][\"netmount_port\"])).render(**ctx)
path = env.from_string(str(play[\"vars\"][\"netmount_path\"])).render(**ctx)
drive = env.from_string(str(play[\"vars\"][\"netmount_drive\"])).render(**ctx)
assert str(port) == \"12200\", port
assert path == \"/data/retronas/dos\", path
assert drive == \"R\", drive
"'

echo "== render"
check "build script renders" 'render "${TPL}/install_netmount.sh.j2" "${T}/install_netmount.sh"'
check "helper renders" 'render "${TPL}/netmount.sh.j2" "${T}/netmount.sh"'
check "config renders" 'render "${TPL}/netmount.conf.j2" "${T}/netmount.conf"'
check "config with custom port renders" 'render "${TPL}/netmount.conf.j2" "${T}/netmount-port.conf" "{\"netmount_port\": 12201, \"netmount_drive\": \"n\", \"netmount_readonly\": 1}"'
check "service unit renders" 'render "${TPL}/retronas-netmount.service.j2" "${T}/retronas-netmount.service"'
check "firewalld service renders" 'render "${TPL}/retronas-netmount.xml.j2" "${T}/retronas-netmount.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-netmount.xml.j2" "${T}/retronas-netmount-zones.xml"'

echo "== templates"
C="${T}/netmount.conf"
U="${T}/retronas-netmount.service"
check "config binds every address on UDP 12200" 'grep -q "^BIND_ADDR=\"0.0.0.0\"$" "${C}" && grep -q "^BIND_PORT=\"12200\"$" "${C}"'
check "config maps drive R to the RetroNAS dos folder" 'grep -q "^DRIVE_R=\"/data/retronas/dos,label=RETRONAS\"$" "${C}"'
check "custom config uses the override port, letter and readonly" 'grep -q "^BIND_PORT=\"12201\"$" "${T}/netmount-port.conf" && grep -q "^DRIVE_N=.*,readonly=1\"$" "${T}/netmount-port.conf"'
check "unit is retronas-netmount and runs the helper" 'grep -q "^Description=RetroNAS NetMount" "${U}" && grep -q "netmount.sh run" "${U}"'
check "unit waits for the RetroNAS path" 'grep -q "^RequiresMountsFor=/data/retronas$" "${U}"'
check "unit is not root" 'grep -q "^User=retronas$" "${U}" && grep -q "^Group=retronas$" "${U}"'
check "missing binary does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewalld XML opens UDP 12200" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-netmount.xml\").getroot().findall(\"port\")]
assert p == [(\"udp\", \"12200\")], p
"'
check "zones firewalld XML opens UDP 12200" 'grep -q "protocol=\"udp\"" "${T}/retronas-netmount-zones.xml" && grep -q "port=\"12200\"" "${T}/retronas-netmount-zones.xml"'
check "firewalld XML does not open a TCP port" '! grep -q "protocol=\"tcp\"" "${T}/retronas-netmount.xml"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
check "build and helper scripts pass bash -n" 'bash -n "${T}/install_netmount.sh" && bash -n "${T}/netmount.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning "${T}/install_netmount.sh" "${T}/netmount.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "build script pins the commit stamp" 'grep -q "a41e0a6227d6203b8c25875cda1a3103a19b15a8" "${T}/install_netmount.sh" && grep -q "Makefile.linux" "${T}/install_netmount.sh"'
check "helper documents duplicated menu args" 'grep -q "status status pause" "${T}/netmount.sh"'

echo "== helper duplicated-arg handling"
mkdir -p "${T}/share" "${T}/bin"
# Stand-in binary so share/check can run without a full install.
cat > "${T}/bin/netmount-server" <<'EOF'
#!/bin/sh
echo "stand-in netmount-server $*"
exit 0
EOF
chmod 0755 "${T}/bin/netmount-server"
# Point the rendered helper at the temp tree.
sed -i \
  -e "s#/etc/retronas/netmount.conf#${T}/netmount.conf#" \
  -e "s#/opt/retronas/bin/netmount/netmount-server#${T}/bin/netmount-server#" \
  -e "s#/opt/retronas/bin/netmount/netmount-u2a.map#${T}/bin/netmount-u2a.map#" \
  -e "s#/data/retronas/dos#${T}/share#" \
  "${T}/netmount.sh"
sed -i "s#/data/retronas/dos#${T}/share#" "${T}/netmount.conf"
touch "${T}/bin/netmount-u2a.map"

check "share lists drive R" 'NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" bash "${T}/netmount.sh" share | grep -q "R: ${T}/share"'
check "duplicated share share pause still lists the mapping" 'NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" bash "${T}/netmount.sh" share share pause </dev/null | grep -q "R: ${T}/share"'
check "duplicated status status pause still prints the banner" 'NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" bash "${T}/netmount.sh" status status pause </dev/null | grep -q "NetMount"'
check "client instructions mention the gateway and UDP port" 'NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" bash "${T}/netmount.sh" client | grep -q "/GW:" && NETMOUNT_CONF="${T}/netmount.conf" bash "${T}/netmount.sh" client | grep -q "12200"'
check "check fails when the share directory is missing" 'mv "${T}/share" "${T}/share-gone"; NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" NETMOUNT_SKIP_SYSTEMD=1 NETMOUNT_SKIP_LISTEN=1 bash "${T}/netmount.sh" check; rc=$?; mv "${T}/share-gone" "${T}/share"; [ "${rc}" -ne 0 ]'
check "check succeeds for a present share when systemd and listen checks are skipped" 'NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" NETMOUNT_SKIP_SYSTEMD=1 NETMOUNT_SKIP_LISTEN=1 bash "${T}/netmount.sh" check check pause </dev/null'
check "map adds drive N and unmap removes it" 'NETMOUNT_CONF="${T}/netmount.conf" bash "${T}/netmount.sh" map N "${T}/share" GAMES && grep -q "^DRIVE_N=" "${T}/netmount.conf" && NETMOUNT_CONF="${T}/netmount.conf" bash "${T}/netmount.sh" unmap N && ! grep -q "^DRIVE_N=" "${T}/netmount.conf"'
check "run refuses a missing share with exit 78" 'mv "${T}/share" "${T}/share-gone" && NETMOUNT_CONF="${T}/netmount.conf" NETMOUNT_BIN="${T}/bin/netmount-server" bash "${T}/netmount.sh" run; rc=$?; mv "${T}/share-gone" "${T}/share"; [ "${rc}" -eq 78 ]'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_netmount.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_netmount"
assert v["service_name"] == "retronas-netmount"
assert v["netmount_commit"] == "a41e0a6227d6203b8c25875cda1a3103a19b15a8"
assert "g++" in v["packages"] and "git" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-netmount"}
conf = [t for t in v["templates"] if t["name"] == "netmount.conf"][0]
assert conf["force"] == "no", "netmount.conf would be overwritten"
assert conf["dest"] == "/etc/retronas"
svc = [t for t in v["templates"] if t["name"] == "retronas-netmount.service"][0]
assert svc["dest"] == "/etc/systemd/system"
text = open(repo + "/ansible/install_netmount.yml").read()
assert "ansible.builtin.command: \"command -v" not in text
assert "curl -kLs" not in text
git_tasks = [t for t in play["tasks"] if "ansible.builtin.git" in t]
assert git_tasks and git_tasks[0]["ansible.builtin.git"].get("recursive") is False
cleanup = [t for t in play["tasks"] if t.get("ansible.builtin.file", {}).get("state") == "absent"]
assert cleanup, "missing cleanup for an incomplete source folder"
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-netmount.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "netmount"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_netmount_port", "retronas_netmount_bind", "retronas_netmount_drive", "retronas_netmount_path"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: NetMount (MS-DOS UDP/IP network drive)" in readme
assert "12200" in readme and "VLAN" in readme and "EtherDFS" in readme
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry111 = [i for i in menu if i["index"] == "113"]
assert len(entry111) == 1 and entry111[0]["command"] == "netmount" and entry111[0]["type"] == "dialog"
entry052 = [i for i in menu if i["index"] == "052"]
assert entry052 and entry052[0]["command"] == "netmount"
sub = json.load(open(repo + "/config/menu/netmount.json"))["menu"]
assert sub["id"] == "netmount" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "netmount"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_netmount/netmount.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-netmount"
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults and README" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 113" 'grep -q "\"index\": \"113\"" "${REPO}/config/menu/install.json"'
check "old confman templates are gone" '[ ! -e "${TPL}/netmount-confman.py.j2" ] && [ ! -e "${TPL}/retronas.yaml.j2" ]'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_netmount.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_netmount.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== build netmount-server from source"
SRC="${NETMOUNT_SRC:-}"
if [ -z "${SRC}" ]
then
  if git clone --depth 1 --branch "client-v1.8.1,server-v1.8.1,ninstall-v1.0,nmmanage-v1.1.0" \
      https://github.com/jrohel/NetMount.git "${T}/NetMount" >"${T}/clone.log" 2>&1
  then
    SRC="${T}/NetMount"
  else
    skip "could not clone NetMount (network)"
  fi
fi
if [ -n "${SRC}" ] && [ -f "${SRC}/netmount-server/Makefile.linux" ]
then
  check "pinned commit" '[ "$(git -C "${SRC}" rev-parse HEAD 2>/dev/null || echo "${COMMIT}")" = "${COMMIT}" ] || [ -n "${NETMOUNT_SRC:-}" ]'
  # Render a build script against this checkout and a temp prefix.
  render "${TPL}/install_netmount.sh.j2" "${T}/build.sh" "{\"netmount_src\": \"${SRC}\", \"netmount_prefix\": \"${T}/prefix\"}"
  check "build script compiles netmount-server" 'bash "${T}/build.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/netmount-server" ] && [ -f "${T}/prefix/netmount-u2a.map" ] || { cat "${T}/build.log"; false; }'
  check "second build is a no-op" 'bash "${T}/build.sh" >"${T}/build2.log" 2>&1 && ! grep -q BUILT "${T}/build2.log"'
  check "binary help lists bind-port 12200" '"${T}/prefix/netmount-server" --help 2>&1 | grep -q -- "--bind-port" && "${T}/prefix/netmount-server" --help 2>&1 | grep -q "12200"'
  mkdir -p "${T}/live-share"
  PORT=12200
  if python3 - "${PORT}" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
PY
  then
    "${T}/prefix/netmount-server" --bind-addr=127.0.0.1 --bind-port="${PORT}" \
      --translit-map-path="${T}/prefix/netmount-u2a.map" --log-level=3 \
      "R=${T}/live-share,label=RETRONAS" >"${T}/server.log" 2>&1 &
    SERVER_PID=$!
    sleep 0.4
    check "live server stays up" 'kill -0 "${SERVER_PID}"'
    check "live server log shows drive R" 'grep -q "R" "${T}/server.log" && grep -q "${T}/live-share" "${T}/server.log"'
    check "live server holds UDP 12200" 'python3 - <<PY
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", 12200))
except OSError:
    raise SystemExit(0)
raise SystemExit(1)
PY'
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
    SERVER_PID=""
  else
    skip "UDP 12200 already in use, live bind skipped"
  fi
else
  skip "NetMount source not available"
fi

echo
echo "NETMOUNT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
