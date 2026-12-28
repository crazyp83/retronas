#!/bin/bash
#
# Maintainer test for the Browservice module: YAML / JSON, Ansible syntax,
# default template rendering, Docker prerequisite checks, helper CLI
# (status / start / stop / logs / client-info, duplicated menu args),
# firewalld service XML, PAC notes, and the September 2026 unmaintained notice.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-browservice.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../../ansible/install_browservice.yml" ]; then
  REPO="$(cd "${HERE}/../.." && pwd)"
else
  REPO="$(cd "${HERE}/../../.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_browservice"
PLAY="${REPO}/ansible/install_browservice.yml"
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    browservice_image="ghcr.io/alex-286/browservice:0.9.14.0",
    browservice_port=8088,
    browservice_bind="0.0.0.0",
    browservice_conf_dir="/etc/retronas/browservice",
    browservice_data_dir="/var/lib/retronas/browservice",
    browservice_shm_size="2gb",
    browservice_mem_limit="4g",
    browservice_window_limit=4,
    browservice_container_port=8080,
    retronas_browservice_port=8088,
)
ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "browservice menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/browservice.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-browservice.xml.j2\")
assert os.path.exists(\"${REPO}/doc/browservice.md\")
"'

echo "== render default vars"
check "compose.yml renders"               'render "${TPL}/compose.yml.j2" "${T}/compose.yml"'
check "proxy.pac renders"                 'render "${TPL}/proxy.pac.j2" "${T}/proxy.pac"'
check "retronas-browservice CLI renders"  'render "${TPL}/retronas-browservice.j2" "${T}/retronas-browservice"'
check "browservice.sh wrapper renders"    'render "${TPL}/browservice.sh.j2" "${T}/browservice.sh"'
check "service unit renders"              'render "${TPL}/retronas-browservice.service.j2" "${T}/retronas-browservice.service"'
check "firewalld xml renders"             'render "${TPL}/retronas-browservice.xml.j2" "${T}/retronas-browservice.xml"'
check "zones firewalld xml renders"       'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-browservice.xml.j2" "${T}/retronas-browservice-zones.xml"'
check "default vars mention port 8088" \
  'grep -q "retronas_browservice_port: 8088" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "ghcr.io/alex-286/browservice:0.9.14.0" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_browservice_[a-z_]+: \"\{\{ retronas_browservice_" "${PLAY}" && grep -q "browservice_port:" "${PLAY}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/compose.yml" "${T}/proxy.pac" "${T}/retronas-browservice" "${T}/browservice.sh" "${T}/retronas-browservice.service" "${T}/retronas-browservice.xml"'

echo "== default rendering"
check "compose.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose.yml"'
check "compose publishes host 8088 to container 8080" 'grep -q "0.0.0.0:8088:8080" "${T}/compose.yml"'
check "compose uses the pinned fork image" 'grep -q "ghcr.io/alex-286/browservice:0.9.14.0" "${T}/compose.yml"'
check "compose sets shm_size 2gb and mem_limit 4g" 'grep -q "shm_size: \"2gb\"" "${T}/compose.yml" && grep -q "mem_limit: \"4g\"" "${T}/compose.yml"'
check "compose persists bookmarks under /var/lib/retronas/browservice" 'grep -q "/var/lib/retronas/browservice:/home/browservice/.browservice" "${T}/compose.yml"'
check "compose hardens the container" \
  'grep -q "read_only: true" "${T}/compose.yml" && grep -q "no-new-privileges:true" "${T}/compose.yml" && grep -q "cap_drop:" "${T}/compose.yml" && grep -q -- "- ALL" "${T}/compose.yml"'
check "compose window-limit default is 4" 'grep -q -- "--window-limit=4" "${T}/compose.yml"'
check "compose healthcheck uses bash /dev/tcp" 'grep -q "/dev/tcp/127.0.0.1/8080" "${T}/compose.yml"'
check "compose does not use host networking" '! grep -q "network_mode: host" "${T}/compose.yml"'
check "service unit manages docker compose" \
  'grep -q "docker compose -f /etc/retronas/browservice/compose.yml" "${T}/retronas-browservice.service" && grep -q "up -d --remove-orphans" "${T}/retronas-browservice.service" && grep -q "^ExecStop=.* down" "${T}/retronas-browservice.service"'
check "service Requires docker.service" 'grep -q "Requires=docker.service" "${T}/retronas-browservice.service"'
check "firewall xml opens TCP 8088" \
  'grep -q "port=\"8088\"" "${T}/retronas-browservice.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-browservice.xml"'
check "zones firewall xml opens TCP 8088" \
  'grep -q "port=\"8088\"" "${T}/retronas-browservice-zones.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-browservice-zones.xml"'
check "PAC returns DIRECT and warns it is not an HTTP proxy" \
  'grep -q "return \"DIRECT\"" "${T}/proxy.pac" && grep -q "not an HTTP CONNECT proxy" "${T}/proxy.pac" && ! grep -Eq "^[[:space:]]*return[[:space:]]+\"PROXY" "${T}/proxy.pac"'
check "CLI bash -n" 'bash -n "${T}/retronas-browservice"'
check "wrapper bash -n" 'bash -n "${T}/browservice.sh"'
check "wrapper execs the bin helper" 'grep -q "/opt/retronas/bin/retronas-browservice" "${T}/browservice.sh"'

echo "== custom port rendering"
printf '%s\n' '{"browservice_port": 8098, "retronas_browservice_port": 8098, "browservice_bind": "192.168.1.10"}' > "${T}/port.json"
render_port() { render "$1" "$2" "$(cat "${T}/port.json")"; }
check "custom compose renders" 'render_port "${TPL}/compose.yml.j2" "${T}/compose-port.yml"'
check "custom firewall xml renders" 'render_port "${TPL}/retronas-browservice.xml.j2" "${T}/retronas-browservice-port.xml"'
check "custom zones firewall xml renders" 'render_port "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-browservice.xml.j2" "${T}/retronas-browservice-port-zones.xml"'
check "custom compose publishes 8098" 'grep -q "192.168.1.10:8098:8080" "${T}/compose-port.yml" && ! grep -q "8088:8080" "${T}/compose-port.yml"'
check "custom firewall xml opens 8098" 'grep -q "port=\"8098\"" "${T}/retronas-browservice-port.xml" && grep -q "port=\"8098\"" "${T}/retronas-browservice-port-zones.xml"'

echo "== syntax and docs"
check "playbook uses ansible.builtin.shell for docker checks" \
  'grep -q "ansible.builtin.shell" "${PLAY}" && ! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "playbook fails cleanly when Docker is missing" \
  'grep -q "docker compose" "${PLAY}" && grep -q "Install Docker" "${PLAY}" && grep -q "ansible_check_mode" "${PLAY}"'
check "playbook documents the September 2026 unmaintained notice" \
  'grep -q "2026-09-11" "${PLAY}" && grep -q "unmaintained" "${PLAY}" && grep -q "as-is" "${PLAY}"'
check "docs include unmaintained notice, RAM tips, and vintage setup" \
  'grep -q "2026-09-11" "${REPO}/doc/browservice.md" && grep -q "unmaintained" "${REPO}/doc/browservice.md" && grep -q "as-is" "${REPO}/doc/browservice.md" && grep -q "shm_size" "${REPO}/doc/browservice.md" && grep -q "Internet Explorer" "${REPO}/doc/browservice.md" && grep -q "Netscape" "${REPO}/doc/browservice.md" && grep -q "Classilla" "${REPO}/doc/browservice.md" && grep -q "PAC" "${REPO}/doc/browservice.md"'
check "CLI template includes unmaintained notice and client-info" \
  'grep -q "2026-09-11" "${TPL}/retronas-browservice.j2" && grep -q "client-info" "${TPL}/retronas-browservice.j2" && grep -q "Internet Explorer 3" "${TPL}/retronas-browservice.j2"'
check "README documents Browservice" \
  'grep -q "Optional: Browservice" "${REPO}/README.md" && grep -q "test-browservice.sh" "${REPO}/README.md" && grep -q "unmaintained" "${REPO}/README.md" && grep -q "8088" "${REPO}/README.md"'
check "doc/browservice.md is tracked despite the wiki doc ignore" \
  'git -C "${REPO}" check-ignore -q doc/wiki-page && ! git -C "${REPO}" check-ignore -q doc/browservice.md && ! git -C "${REPO}" check-ignore -q doc/ipxbox.md'
check "playbook warns about EmulatorJS 8088 and proxy ports" \
  'grep -q "8088" "${PLAY}" && grep -q "8080" "${PLAY}" && grep -q "9090" "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_browservice.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/retronas-browservice.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi
if command -v shellcheck >/dev/null 2>&1; then
  check "CLI passes shellcheck" 'shellcheck -S warning "${T}/retronas-browservice"'
else
  skip "shellcheck not installed"
fi

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${T}/conf" "${T}/data"
cp "${T}/compose.yml" "${T}/conf/compose.yml"
cp "${T}/proxy.pac" "${T}/conf/proxy.pac"
"${PYTHON}" - "${TPL}/retronas-browservice.j2" "${RN_ROOT}/bin/retronas-browservice" "${RN_ROOT}" "${T}" <<'PY'
import sys, jinja2
src, dest, root, tmp = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    browservice_conf_dir=tmp + "/conf",
    browservice_data_dir=tmp + "/data",
    browservice_port=18088,
    browservice_bind="0.0.0.0",
    browservice_image="ghcr.io/alex-286/browservice:0.9.14.0",
    browservice_window_limit=4,
    browservice_mem_limit="4g",
    browservice_shm_size="2gb",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/bin/retronas-browservice"
helper() {
  BROWSESERVICE_SKIP_SYSTEMD=1 BROWSESERVICE_SKIP_DOCKER=1 \
  BROWSESERVICE_CONF_DIR="${T}/conf" \
  BROWSESERVICE_DATA_DIR="${T}/data" \
  BROWSESERVICE_COMPOSE="${T}/conf/compose.yml" \
  BROWSESERVICE_PAC="${T}/conf/proxy.pac" \
  BROWSESERVICE_PORT=18088 \
    bash "${RN_ROOT}/bin/retronas-browservice" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS Browservice"'
check "status prints the unmaintained notice" 'echo "${OUT}" | grep -q "2026-09-11" && echo "${OUT}" | grep -q "as-is"'
check "status prints the open URL" 'echo "${OUT}" | grep -q "18088"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper start 2>&1)" || true
check "start works with systemd skipped" 'echo "${OUT}" | grep -q "would start retronas-browservice.service"'
OUT="$(helper stop 2>&1)" || true
check "stop works with systemd skipped" 'echo "${OUT}" | grep -q "would stop retronas-browservice.service"'
OUT="$(helper logs 2>&1)" || true
check "logs works with docker skipped" 'echo "${OUT}" | grep -q "Docker logs skipped"'
OUT="$(helper client-info client-info 2>&1)" || true
check "client-info covers IE 3-6" \
  'echo "${OUT}" | grep -q "Internet Explorer 3" && echo "${OUT}" | grep -q "Internet Explorer 4 / 5 / 6"'
check "client-info covers Netscape 4" 'echo "${OUT}" | grep -q "Netscape Navigator 4"'
check "client-info covers Classilla" 'echo "${OUT}" | grep -q "Classilla"'
check "client-info explains PAC is not PROXY host:port" \
  'echo "${OUT}" | grep -q "PAC" && echo "${OUT}" | grep -q "cannot be named as PROXY" && echo "${OUT}" | grep -q "DIRECT"'
check "client-info prints the unmaintained notice" 'echo "${OUT}" | grep -q "2026-09-11"'
check "client-info includes the rendered PAC" 'echo "${OUT}" | grep -q "FindProxyForURL"'
OUT="$(helper bogus 2>&1)" && RC=0 || RC=$?
check "unknown command fails" '[ "${RC}" -ne 0 ] && echo "${OUT}" | grep -q "unknown command"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "browservice"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "browservice", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/browservice.json"))["menu"]
assert sub["id"] == "browservice"
assert "unmaintained" in sub["description"].lower() or "September 2026" in sub["description"]
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "browservice"
assert os.path.exists(repo + "/ansible/install_browservice.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "client-info pause", "logs pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-browservice", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-browservice.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "browservice"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
assert z[0]["rules"][0]["service"] == "retronas-browservice"
PY
}
check "install.json index 130 and browservice.json" t_menu
check "install.json still has landisc 122 and beigeboot 123" \
  '"${PYTHON}" -c "
import json
items = json.load(open(\"${REPO}/config/menu/install.json\"))[\"menu\"][\"items\"]
by_id = {i[\"id\"]: i for i in items}
assert by_id[\"landisc\"][\"index\"] == \"122\"
assert by_id[\"beigeboot\"][\"index\"] == \"123\"
"'

echo
echo "BROWSESERVICE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
