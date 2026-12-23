#!/bin/bash
#
# Tests for the WS-Discovery (wsdd2) module: YAML / JSON, ansible syntax, rendered templates, shellcheck,
# the systemd drop-in, firewalld ports, Samba name handling, and a live daemon check when wsdd2 is installed.
# No root is required for the offline checks. The live daemon check binds the WSD / LLMNR ports on this machine.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-wsdd2.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_wsdd2"
PB="${REPO}/ansible/install_wsdd2.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
DAEMON_PID=""
cleanup() {
  if [ -n "${DAEMON_PID}" ]; then
    kill "${DAEMON_PID}" 2>/dev/null || true
    wait "${DAEMON_PID}" 2>/dev/null || true
  fi
  rm -rf --one-file-system "${T}"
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
    wsdd2_hostname="retronas", wsdd2_netbios_name="RETROSMB", wsdd2_workgroup="WORKGROUP",
    wsdd2_interface="",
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
check "wsdd2 menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/wsdd2.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]] + [\"resolved-llmnr.conf\"]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'

echo "== render"
check "drop-in renders" 'render "${TPL}/retronas.conf.j2" "${T}/retronas.conf"'
check "drop-in with interface renders" 'render "${TPL}/retronas.conf.j2" "${T}/retronas-if.conf" "{\"wsdd2_interface\": \"eth0\"}"'
check "status script renders" 'render "${TPL}/wsdd2-status.sh.j2" "${T}/wsdd2-status.sh"'
check "firewalld service renders" 'render "${TPL}/retronas-wsdd2.xml.j2" "${T}/retronas-wsdd2.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-wsdd2.xml.j2" "${T}/retronas-wsdd2-zones.xml"'
check "resolved drop-in renders" 'render "${TPL}/resolved-llmnr.conf.j2" "${T}/resolved-llmnr.conf"'

echo "== templates"
C="${T}/retronas.conf"
check "drop-in passes the Samba workgroup and NetBIOS name" 'grep -q "^ExecStart=/usr/sbin/wsdd2 -H retronas -N RETROSMB -G WORKGROUP$" "${C}"'
check "drop-in can pin an interface" 'grep -q -- "-i eth0$" "${T}/retronas-if.conf"'
check "drop-in clears the package ExecStart first" 'grep -q "^ExecStart=$" "${C}"'
check "status script passes bash -n" 'bash -n "${T}/wsdd2-status.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "status script passes shellcheck" 'shellcheck -S warning "${T}/wsdd2-status.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
  check "test script passes bash -n" 'bash -n "$0"'
else
  skip "shellcheck not installed"
  check "test script passes bash -n" 'bash -n "$0"'
fi
check "status script documents the real wsdd2 ports" 'grep -q "3702" "${T}/wsdd2-status.sh" && grep -q "5355" "${T}/wsdd2-status.sh" && grep -q "5357" "${T}/wsdd2-status.sh"'
check "firewalld XML opens UDP/TCP 3702 and UDP/TCP 5355" '"${PYTHON}" -c "
import sys, xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(sys.argv[1]).getroot().findall(\"port\")]
assert p == [(\"udp\", \"3702\"), (\"tcp\", \"3702\"), (\"udp\", \"5355\"), (\"tcp\", \"5355\")], p
" "${T}/retronas-wsdd2.xml"'
check "zones firewalld XML matches the installer XML" 'cmp -s "${T}/retronas-wsdd2.xml" "${T}/retronas-wsdd2-zones.xml"'
check "firewalld XML does not open TCP 5357" '! grep -q "port=\"5357\"" "${T}/retronas-wsdd2.xml"'
check "firewalld XML does not claim NetBIOS ports" '! grep -Eq "port=\"(137|138|139)\"" "${T}/retronas-wsdd2.xml"'
check "resolved drop-in turns LLMNR off" 'grep -q "^LLMNR=no$" "${T}/resolved-llmnr.conf"'

echo "== systemd"
if [ -f /usr/lib/systemd/system/wsdd2.service ] || [ -f /lib/systemd/system/wsdd2.service ]
then
  UNIT=/usr/lib/systemd/system/wsdd2.service
  [ -f "${UNIT}" ] || UNIT=/lib/systemd/system/wsdd2.service
  check "package unit starts /usr/sbin/wsdd2" 'grep -q "^ExecStart=/usr/sbin/wsdd2$" "${UNIT}"'
  check "package unit is bound to smbd" 'grep -q "^BindsTo=smbd.service$" "${UNIT}"'
  mkdir -p "${T}/unit/wsdd2.service.d"
  cp "${UNIT}" "${T}/unit/wsdd2.service"
  cp "${C}" "${T}/unit/wsdd2.service.d/retronas.conf"
  if command -v systemd-analyze >/dev/null 2>&1
  then
    sed -e 's#^\(Exec[A-Za-z]*=-\{0,1\}\)[^ ].*#\1/bin/true#' "${T}/unit/wsdd2.service" > "${T}/verify-wsdd2.service"
    check "systemd-analyze finds no unknown settings in the package unit" '! systemd-analyze verify "${T}/verify-wsdd2.service" 2>&1 | grep "verify-wsdd2.service:.*\(Unknown\|Failed\|Invalid\)"'
  else
    skip "systemd-analyze not found"
  fi
else
  skip "wsdd2 package unit not installed"
  if command -v systemd-analyze >/dev/null 2>&1
  then
    cat > "${T}/verify-wsdd2.service" <<'EOF'
[Unit]
Description=WSD/LLMNR Discovery/Name Service Daemon
[Service]
ExecStart=/bin/true
[Install]
WantedBy=multi-user.target
EOF
    check "systemd-analyze accepts a stand-in unit" 'systemd-analyze verify "${T}/verify-wsdd2.service" >/dev/null'
  else
    skip "systemd-analyze not found"
  fi
fi

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_wsdd2.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_wsdd2"
assert "wsdd2" in v["packages"] and "samba" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-wsdd2"}
assert any(t["name"] == "retronas.conf" for t in v["templates"])
restart = [t for t in play["tasks"] if t.get("name", "").endswith("Restart wsdd2 so a reinstall picks up the current names")]
assert restart and restart[0]["ansible.builtin.service"]["state"] == "restarted"
assert any("testparm" in str(t) for t in play["tasks"])
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-wsdd2.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "wsdd2"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_wsdd2_workgroup", "retronas_wsdd2_netbios_name", "retronas_wsdd2_hostname", "retronas_wsdd2_interface"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: WS-Discovery (wsdd2) for Windows 10/11" in readme
assert "TCP 3702" in readme and "5357" in readme and "NetBIOS" in readme
assert os.path.exists(repo + "/ansible/templates/install_wsdd2/retronas.conf.j2")
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in menu if i["command"] == "wsdd2"]
assert len(entry) == 1 and entry[0]["index"] == "104" and entry[0]["type"] == "dialog"
index = [i["index"] for i in menu]
assert len(index) == len(set(index))
sub = json.load(open(repo + "/config/menu/wsdd2.json"))["menu"]
assert sub["id"] == "wsdd2" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "wsdd2-status"
        assert os.path.exists(repo + "/ansible/templates/install_wsdd2/wsdd2-status.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "wsdd2"
PY
check "playbook, menus, zones, defaults and README" '"${PYTHON}" "${T}/files.py" "${REPO}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_wsdd2.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_wsdd2.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== live daemon and config (when wsdd2 is installed)"
if [ ! -x /usr/sbin/wsdd2 ]
then
  skip "wsdd2 is not installed"
else
  check "wsdd2 help lists host, NetBIOS and workgroup options" '/usr/sbin/wsdd2 -h 2>&1 | grep -q -- "-H" && /usr/sbin/wsdd2 -h 2>&1 | grep -q -- "-N" && /usr/sbin/wsdd2 -h 2>&1 | grep -q -- "-G"'
  if command -v testparm >/dev/null 2>&1
  then
    check "testparm can read the Samba workgroup" 'testparm -s --parameter-name=workgroup >/dev/null 2>&1'
    check "testparm can read the Samba NetBIOS name" 'testparm -s --parameter-name="netbios name" >/dev/null 2>&1'
  else
    skip "testparm not installed"
  fi

  HELP="$(/usr/sbin/wsdd2 -H retronas -N RETROSMB -G RETRONAS -h 2>&1 || true)"
  check "wsdd2 accepts the RetroNAS names" 'printf "%s\n" "${HELP}" | grep -q "retronas" && printf "%s\n" "${HELP}" | grep -q "RETROSMB" && printf "%s\n" "${HELP}" | grep -q "RETRONAS"'

  if command -v ss >/dev/null 2>&1
  then
    if ss -lntu | grep -Eq ':(3702|5355)\b'
    then
      skip "WSD/LLMNR ports already in use, live bind skipped"
    else
      /usr/sbin/wsdd2 -H retronas -N RETROSMB -G WORKGROUP >/tmp/wsdd2-test.log 2>&1 &
      DAEMON_PID=$!
      sleep 1
      check "live daemon stays up" 'kill -0 "${DAEMON_PID}"'
      check "live daemon listens on UDP 3702" 'ss -lnu | grep -q ":3702"'
      check "live daemon listens on TCP 3702" 'ss -lnt | grep -q ":3702"'
      check "live daemon listens on UDP 5355" 'ss -lnu | grep -q ":5355"'
      check "live daemon listens on TCP 5355" 'ss -lnt | grep -q ":5355"'
      check "live daemon does not listen on TCP 5357" '! ss -lnt | grep -q ":5357"'
      kill "${DAEMON_PID}" 2>/dev/null || true
      wait "${DAEMON_PID}" 2>/dev/null || true
      DAEMON_PID=""
    fi
  else
    skip "ss not installed"
  fi

  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]
  then
    check "systemd knows wsdd2.service" 'systemctl cat wsdd2.service >/dev/null'
    if [ "$(id -u)" -eq 0 ] && systemctl is-active smbd.service >/dev/null 2>&1
    then
      systemctl restart wsdd2.service
      check "wsdd2.service is active after restart" 'systemctl is-active --quiet wsdd2.service'
      systemctl restart wsdd2.service
      check "wsdd2.service survives a second restart" 'systemctl is-active --quiet wsdd2.service'
    else
      skip "systemd live restart needs root and smbd"
    fi
  else
    skip "systemd is not running"
  fi
fi

echo
echo "WSDD2 TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
