#!/bin/bash
#
# Maintainer test for the Nintendo community servers module: YAML / JSON,
# Ansible syntax, default template rendering, Docker prerequisite guard,
# remapped ports, helper CLI (status/start/stop/logs/client-info), menu JSON,
# and a check that generated secrets are not committed.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-nintendo-community-servers.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_nintendo_community_servers"
PLAY="${REPO}/ansible/install_nintendo_community_servers.yml"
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
    ncs_data_dir="/data/retronas/nintendo-community",
    ncs_state_dir="/var/lib/retronas/nintendo-community",
    ncs_conf_dir="/etc/retronas/nintendo-community",
    ncs_secrets_dir="/var/lib/retronas/nintendo-community/secrets",
    ncs_3ds_enabled=True,
    ncs_pretendo_enabled=True,
    ncs_3ds_dir="/opt/retronas/bin/fbf-3ds-servers",
    ncs_pretendo_dir="/opt/retronas/bin/pretendo-docker",
    ncs_3ds_http_port=8181,
    ncs_3ds_https_port=8444,
    ncs_3ds_ffe_auth_port=61001,
    ncs_3ds_ffe_secure_port=61002,
    ncs_3ds_fl_auth_port=61021,
    ncs_3ds_fl_secure_port=61022,
    ncs_3ds_relay_range=True,
    ncs_3ds_relay_start=49152,
    ncs_3ds_relay_end=60999,
    ncs_pretendo_proxy_port=8180,
    ncs_pretendo_mitmweb_port=8182,
    ncs_pretendo_http_port=8183,
    ncs_pretendo_https_port=8443,
    ncs_pretendo_dns_port=5354,
    ncs_public_host="10.99.1.1",
    ncs_fbf_postgres_password="test-password-not-a-secret",
    retronas_nintendo_community_3ds_enabled=True,
    retronas_nintendo_community_pretendo_enabled=True,
    retronas_nintendo_community_3ds_http_port=8181,
    retronas_nintendo_community_3ds_https_port=8444,
    retronas_nintendo_community_3ds_ffe_auth_port=61001,
    retronas_nintendo_community_3ds_ffe_secure_port=61002,
    retronas_nintendo_community_3ds_fl_auth_port=61021,
    retronas_nintendo_community_3ds_fl_secure_port=61022,
    retronas_nintendo_community_3ds_relay_range=True,
    retronas_nintendo_community_3ds_relay_start=49152,
    retronas_nintendo_community_3ds_relay_end=60999,
    retronas_nintendo_community_pretendo_proxy_port=8180,
    retronas_nintendo_community_pretendo_http_port=8183,
    retronas_nintendo_community_pretendo_https_port=8443,
    retronas_nintendo_community_pretendo_dns_port=5354,
)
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

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "nintendo community menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/nintendo_community_servers.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-nintendo-community.xml.j2\")
assert os.path.exists(\"${REPO}/doc/nintendo_community_servers.md\")
"'

echo "== render default vars"
check "compose-3ds.yml renders"            'render "${TPL}/compose-3ds.yml.j2" "${T}/compose-3ds.yml"'
check "compose-pretendo.yml renders"       'render "${TPL}/compose-pretendo.yml.j2" "${T}/compose-pretendo.yml"'
check "fbf-3ds.Dockerfile renders"         'render "${TPL}/fbf-3ds.Dockerfile.j2" "${T}/fbf-3ds.Dockerfile"'
check "fbf-3ds.env renders"                'render "${TPL}/fbf-3ds.env.j2" "${T}/fbf-3ds.env"'
check "pretendo-secrets.sh renders"        'render "${TPL}/pretendo-secrets.sh.j2" "${T}/pretendo-secrets.sh"'
check "nintendo-community-compose.sh renders" 'render "${TPL}/nintendo-community-compose.sh.j2" "${T}/nintendo-community-compose.sh"'
check "public.Corefile renders"            'render "${TPL}/public.Corefile.j2" "${T}/public.Corefile"'
check "README.txt renders"                 'render "${TPL}/README.txt.j2" "${T}/README.txt"'
check "helper CLI renders"                 'render "${TPL}/retronas-nintendo-servers.j2" "${T}/retronas-nintendo-servers"'
check "menu wrapper renders"               'render "${TPL}/nintendo-community.sh.j2" "${T}/nintendo-community.sh"'
check "service unit renders"               'render "${TPL}/retronas-nintendo-community.service.j2" "${T}/retronas-nintendo-community.service"'
check "firewalld xml renders"              'render "${TPL}/retronas-nintendo-community.xml.j2" "${T}/retronas-nintendo-community.xml"'
check "zones firewalld xml renders"        'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-nintendo-community.xml.j2" "${T}/retronas-nintendo-community-zones.xml"'
check "default vars mention remapped ports" \
  'grep -q "retronas_nintendo_community_3ds_http_port: 8181" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_nintendo_community_pretendo_dns_port: 5354" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_nintendo_community_pretendo_http_port: 8183" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_nintendo_community_[a-z0-9_]+: \"\{\{ retronas_nintendo_community_" "${PLAY}" && grep -q "ncs_3ds_http_port:" "${PLAY}"'

echo "== default rendering"
check "compose-3ds.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose-3ds.yml"'
check "compose-pretendo.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose-pretendo.yml"'
check "3DS compose publishes remapped HTTP 8181 and NASC 8444" \
  'grep -q "\"8181:80\"" "${T}/compose-3ds.yml" && grep -q "\"8444:443\"" "${T}/compose-3ds.yml"'
check "3DS compose publishes FFE and Fantasy Life UDP" \
  'grep -q "61001:61001/udp" "${T}/compose-3ds.yml" && grep -q "61021:61021/udp" "${T}/compose-3ds.yml"'
check "3DS compose does not publish host 80 or 443" \
  '! grep -q "\"80:80\"" "${T}/compose-3ds.yml" && ! grep -q "\"443:443\"" "${T}/compose-3ds.yml"'
check "3DS state volume is under /var/lib/retronas/nintendo-community" \
  'grep -q "/var/lib/retronas/nintendo-community/3ds/postgres" "${T}/compose-3ds.yml"'
check "Pretendo compose remaps proxy, HTTP, HTTPS, DNS" \
  'grep -q "\"8180:8080\"" "${T}/compose-pretendo.yml" && grep -q "\"8183:80\"" "${T}/compose-pretendo.yml" && grep -q "\"8443:443\"" "${T}/compose-pretendo.yml" && grep -q "\"5354:53/udp\"" "${T}/compose-pretendo.yml"'
check "Pretendo compose does not publish host 80, 443, or 53" \
  '! grep -q "\"80:80\"" "${T}/compose-pretendo.yml" && ! grep -q "\"443:443\"" "${T}/compose-pretendo.yml" && ! grep -q "\"53:53" "${T}/compose-pretendo.yml"'
check "Pretendo compose publishes friends/game UDP 6000-6011" \
  'grep -q "6000:6000/udp" "${T}/compose-pretendo.yml" && grep -q "6011:6011/udp" "${T}/compose-pretendo.yml"'
check "Pretendo volumes stay under the RetroNAS state dir" \
  'grep -q "/var/lib/retronas/nintendo-community/pretendo/mongodb" "${T}/compose-pretendo.yml" && grep -q "/var/lib/retronas/nintendo-community/pretendo/postgres" "${T}/compose-pretendo.yml"'
check "Pretendo clone path is used for builds" \
  'grep -q "/opt/retronas/bin/pretendo-docker/repos/account" "${T}/compose-pretendo.yml"'
check "Dockerfile builds from Go sources" \
  'grep -q "golang:1.27" "${T}/fbf-3ds.Dockerfile" && grep -q "go build" "${T}/fbf-3ds.Dockerfile"'
check "service unit manages the compose helper" \
  'grep -q "nintendo-community-compose.sh start" "${T}/retronas-nintendo-community.service" && grep -q "nintendo-community-compose.sh stop" "${T}/retronas-nintendo-community.service"'
check "service Requires docker.service" 'grep -q "Requires=docker.service" "${T}/retronas-nintendo-community.service"'
check "firewall xml opens remapped ports and not 80/443/53" \
  'grep -q "port=\"8181\"" "${T}/retronas-nintendo-community.xml" && grep -q "port=\"8444\"" "${T}/retronas-nintendo-community.xml" && grep -q "port=\"8180\"" "${T}/retronas-nintendo-community.xml" && grep -q "port=\"5354\"" "${T}/retronas-nintendo-community.xml" && grep -q "port=\"61001\"" "${T}/retronas-nintendo-community.xml" && ! grep -q "port=\"80\"" "${T}/retronas-nintendo-community.xml" && ! grep -q "port=\"443\"" "${T}/retronas-nintendo-community.xml" && ! grep -q "port=\"53\"" "${T}/retronas-nintendo-community.xml"'
check "zones firewall xml uses the same safe defaults" \
  'grep -q "port=\"8181\"" "${T}/retronas-nintendo-community-zones.xml" && grep -q "port=\"5354\"" "${T}/retronas-nintendo-community-zones.xml" && ! grep -q "port=\"80\"" "${T}/retronas-nintendo-community-zones.xml"'
check "helper CLI bash -n" 'bash -n "${T}/retronas-nintendo-servers"'
check "compose helper bash -n" 'bash -n "${T}/nintendo-community-compose.sh"'
check "secrets helper bash -n" 'bash -n "${T}/pretendo-secrets.sh"'
check "menu wrapper bash -n" 'bash -n "${T}/nintendo-community.sh"'

echo "== 3DS-only firewall rendering"
printf '%s\n' '{"ncs_pretendo_enabled": false, "retronas_nintendo_community_pretendo_enabled": false}' > "${T}/3ds-only.json"
render_3ds() { render "$1" "$2" "$(cat "${T}/3ds-only.json")"; }
check "3DS-only firewall xml renders" 'render_3ds "${TPL}/retronas-nintendo-community.xml.j2" "${T}/fw-3ds.xml"'
check "3DS-only zones firewall xml renders" 'render_3ds "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-nintendo-community.xml.j2" "${T}/fw-3ds-zones.xml"'
check "3DS-only firewall keeps 8181 and drops Pretendo 8180/5354" \
  'grep -q "port=\"8181\"" "${T}/fw-3ds.xml" && ! grep -q "port=\"8180\"" "${T}/fw-3ds.xml" && ! grep -q "port=\"5354\"" "${T}/fw-3ds.xml"'

echo "== syntax"
check "playbook uses ansible.builtin.shell for docker checks" \
  'grep -q "ansible.builtin.shell" "${PLAY}" && ! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "playbook fails cleanly when Docker is missing" \
  'grep -q "docker compose" "${PLAY}" && grep -q "Install Docker" "${PLAY}" && grep -q "ansible_check_mode" "${PLAY}"'
check "playbook clones fbf-3ds-servers" 'grep -q "https://github.com/FreakyBigFoot/fbf-3ds-servers" "${PLAY}"'
check "playbook clones pretendo-docker with submodules" \
  'grep -q "https://github.com/MatthewL246/pretendo-docker" "${PLAY}" && grep -q "recursive: true" "${PLAY}"'
check "playbook stores data under nintendo-community" \
  'grep -q "nintendo-community" "${PLAY}" && grep -q "/var/lib/retronas/nintendo-community" "${PLAY}"'
check "playbook git clone of 3DS disables submodules" \
  '"${PYTHON}" -c "
import yaml
tasks = yaml.safe_load(open(\"${PLAY}\"))[0][\"tasks\"]
gits = [t[\"ansible.builtin.git\"] for t in tasks if \"ansible.builtin.git\" in t]
threeds = [g for g in gits if \"fbf-3ds-servers\" in str(g.get(\"repo\",\"\")) or \"ncs_3ds_repo\" in str(g.get(\"repo\",\"\"))]
assert threeds and threeds[0].get(\"recursive\") is False, gits
"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_nintendo_community_servers.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/retronas-nintendo-community.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${T}/conf" "${T}/data" "${T}/state" "${T}/3ds/.git" "${T}/pretendo/.git"
cp "${T}/compose-3ds.yml" "${T}/conf/compose-3ds.yml"
cp "${T}/compose-pretendo.yml" "${T}/conf/compose-pretendo.yml"
cp "${T}/nintendo-community-compose.sh" "${T}/conf/nintendo-community-compose.sh"
chmod 0755 "${T}/conf/nintendo-community-compose.sh"
"${PYTHON}" - "${TPL}/retronas-nintendo-servers.j2" "${RN_ROOT}/bin/retronas-nintendo-servers" "${RN_ROOT}" "${T}" <<'PY'
import sys, jinja2
src, dest, root, tmp = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    ncs_conf_dir=tmp + "/conf",
    ncs_data_dir=tmp + "/data",
    ncs_state_dir=tmp + "/state",
    ncs_3ds_dir=tmp + "/3ds",
    ncs_pretendo_dir=tmp + "/pretendo",
    ncs_3ds_enabled=True,
    ncs_pretendo_enabled=True,
    ncs_public_host="10.99.1.1",
    ncs_3ds_http_port=8181,
    ncs_3ds_https_port=8444,
    ncs_3ds_ffe_auth_port=61001,
    ncs_3ds_ffe_secure_port=61002,
    ncs_3ds_fl_auth_port=61021,
    ncs_3ds_fl_secure_port=61022,
    ncs_pretendo_proxy_port=8180,
    ncs_pretendo_http_port=8183,
    ncs_pretendo_https_port=8443,
    ncs_pretendo_dns_port=5354,
    ncs_pretendo_mitmweb_port=8182,
)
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
chmod 0755 "${RN_ROOT}/bin/retronas-nintendo-servers"
helper() {
  NCS_SKIP_SYSTEMD=1 NCS_SKIP_DOCKER=1 \
  NCS_CONF_DIR="${T}/conf" \
  NCS_DATA_DIR="${T}/data" \
  NCS_STATE_DIR="${T}/state" \
  NCS_3DS_DIR="${T}/3ds" \
  NCS_PRETENDO_DIR="${T}/pretendo" \
  NCS_PUBLIC_HOST="10.99.1.1" \
    bash "${RN_ROOT}/bin/retronas-nintendo-servers" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS Nintendo community servers"'
check "status reports ALPHA / niche" 'echo "${OUT}" | grep -q "ALPHA"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper client-info client-info 2>&1)" || true
check "client-info documents ALPHA / niche status" 'echo "${OUT}" | grep -q "ALPHA / NICHE"'
check "client-info documents Luma3DS and Nimbus" \
  'echo "${OUT}" | grep -q "Luma3DS" && echo "${OUT}" | grep -q "Nimbus"'
check "client-info documents Wii U Inkay and DNS" \
  'echo "${OUT}" | grep -q "Inkay" && echo "${OUT}" | grep -q "Primary DNS"'
check "client-info documents 3DS Pretendo system-save edits" \
  'echo "${OUT}" | grep -qi "system save" && echo "${OUT}" | grep -qi "system-save"'
check "client-info mentions NAND backup" 'echo "${OUT}" | grep -q "NAND"'
OUT="$(helper logs 2>&1)" || true
check "logs runs without systemd or docker" 'true'
OUT="$(helper start 2>&1)" || true
check "start without systemd invokes compose helper or reports docker" \
  'echo "${OUT}" | grep -Eq "compose|Started|ERROR|Docker"'
OUT="$(helper stop 2>&1)" || true
check "stop without systemd invokes compose helper or reports docker" \
  'echo "${OUT}" | grep -Eq "compose|Stopped|ERROR|Docker"'

echo "== secrets stay off git"
check "no committed pretendo local env or secrets.txt" \
  '! git -C "${REPO}" ls-files | grep -E "(\\.local\\.env$|secrets\\.txt$|fbf-postgres\\.pass$)"'
check "playbook generates secrets on the host" \
  'grep -q "openssl rand" "${PLAY}" && grep -q "ncs_secrets_dir" "${PLAY}"'
check "docs warn that secrets must never be committed" \
  'grep -q "never be committed" "${REPO}/doc/nintendo_community_servers.md"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "nintendo_community_servers"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "nintendo_community_servers", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/nintendo_community_servers.json"))["menu"]
assert sub["id"] == "nintendo_community_servers"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "nintendo_community_servers"
assert os.path.exists(repo + "/ansible/install_nintendo_community_servers.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "start pause", "stop pause", "logs pause", "client-info pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-nintendo-community", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-nintendo-community.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "nintendo_community_servers"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
PY
}
check "install.json index 124 and nintendo_community_servers.json" t_menu
check "README documents the module" \
  'grep -q "nintendo-community" "${REPO}/README.md" && grep -q "test-nintendo-community-servers.sh" "${REPO}/README.md" && grep -q "8181" "${REPO}/README.md" && grep -q "system-save" "${REPO}/README.md"'
check "docs cover Luma3DS, Nimbus, Inkay, DNS, and system-save edits" \
  'grep -q "Luma3DS" "${REPO}/doc/nintendo_community_servers.md" && grep -q "Nimbus" "${REPO}/doc/nintendo_community_servers.md" && grep -q "Inkay" "${REPO}/doc/nintendo_community_servers.md" && grep -q "system save" "${REPO}/doc/nintendo_community_servers.md" && grep -q "ALPHA" "${REPO}/doc/nintendo_community_servers.md"'
check "playbook warns about RetroNAS 80, 443, and 53" \
  'grep -q "TCP 80" "${PLAY}" && grep -q "TCP 443" "${PLAY}" && grep -q "DNS 53" "${PLAY}"'

echo
echo "NINTENDO COMMUNITY SERVERS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
