#!/bin/bash
#
# Maintainer test for the LanDisc module: YAML / JSON, Ansible syntax, default
# bridge and AFP-enabled template rendering, port-conflict defaults, helper CLI
# (including duplicated menu args), and menu JSON.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-landisc.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_landisc"
PLAY="${REPO}/ansible/install_landisc.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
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
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    landisc_dir="/opt/retronas/bin/landisc",
    landisc_library="/data/retronas/isos",
    landisc_data_dir="/var/lib/landisc",
    landisc_conf_dir="/etc/retronas/landisc",
    landisc_network_mode="bridge",
    landisc_image_mode="ghcr",
    landisc_image="ghcr.io/crazyp-industries/landisc:0.6.0",
    landisc_afp_image="ghcr.io/crazyp-industries/landisc-afp:0.6.0",
    landisc_http_port=8089,
    landisc_telnet_port=2323,
    landisc_smb_enabled=True,
    landisc_smb_port=4455,
    landisc_afp_enabled=False,
    landisc_afp_port=5480,
    landisc_iscsi_enabled=True,
    landisc_iscsi_port=3260,
    landisc_iscsi_advertise="",
    landisc_iscsi_reproduce_read_errors=True,
    landisc_iscsi_read_errors_off=[],
    landisc_netdrive_enabled=False,
    landisc_netdrive_listen=":2002",
    landisc_netdrive_port=2002,
    landisc_apps_catalog_path="",
    landisc_apps_lookup_enabled=False,
    landisc_iscsi_listen=":3260",
    landisc_name="LANDISC",
    landisc_workgroup="WORKGROUP",
    landisc_slots=8,
    landisc_http_listen=":8080",
    landisc_telnet_listen=":2323",
    landisc_health_port=8080,
    landisc_afp_listen_port=548,
    retronas_landisc_http_port=8089,
    retronas_landisc_telnet_port=2323,
    retronas_landisc_smb_enabled=True,
    retronas_landisc_smb_port=4455,
    retronas_landisc_afp_enabled=False,
    retronas_landisc_afp_port=5480,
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
import json
env.filters["to_json"] = json.dumps
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "landisc menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/landisc.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-landisc.xml.j2\")
"'

echo "== render default bridge vars"
check "landisc.yaml renders"              'render "${TPL}/landisc.yaml.j2" "${T}/landisc.yaml"'
check "compose.yml renders"               'render "${TPL}/compose.yml.j2" "${T}/compose.yml"'
check "docker-compose.override.yml renders" 'render "${TPL}/docker-compose.override.yml.j2" "${T}/docker-compose.override.yml"'
check "afp.conf renders"                  'render "${TPL}/afp.conf.j2" "${T}/afp.conf"'
check "pxe.env renders"                   'render "${TPL}/pxe.env.j2" "${T}/pxe.env"'
check "landisc.sh renders"                'render "${TPL}/landisc.sh.j2" "${T}/landisc.sh"'
check "service unit renders"              'render "${TPL}/retronas-landisc.service.j2" "${T}/retronas-landisc.service"'
check "firewalld xml renders"             'render "${TPL}/retronas-landisc.xml.j2" "${T}/retronas-landisc.xml"'
check "zones firewalld xml renders"       'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-landisc.xml.j2" "${T}/retronas-landisc-zones.xml"'
check "default vars mention safe ports" \
  'grep -q "retronas_landisc_http_port: 8089" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_smb_port: 4455" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_afp_port: 5480" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_afp_enabled: false" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_network_mode: \"bridge\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_image_mode: \"ghcr\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_landisc_image_tag: \"0.6.0\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_landisc_[a-z_]+: \"\{\{ retronas_landisc_" "${PLAY}" && grep -q "landisc_http_port:" "${PLAY}"'

echo "== default bridge rendering"
check "landisc.yaml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/landisc.yaml"'
check "compose.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose.yml"'
check "override is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/docker-compose.override.yml"'
check "bridge compose uses bridge networking" 'grep -q "network_mode: bridge" "${T}/compose.yml" && ! grep -q "network_mode: host" "${T}/compose.yml"'
check "bridge compose publishes HTTP 8089" 'grep -q "\"8089:8080\"" "${T}/compose.yml"'
check "bridge compose publishes Telnet 2323" 'grep -q "\"2323:2323\"" "${T}/compose.yml"'
check "bridge compose publishes SMB 4455" 'grep -q "\"4455:445\"" "${T}/compose.yml"'
check "bridge compose does not publish AFP by default" '! grep -q "5480:548" "${T}/compose.yml" || grep -q "profiles:" "${T}/compose.yml"'
check "AFP sidecar stays behind the afp profile" 'grep -q "profiles: \[\"afp\"\]" "${T}/compose.yml"'
check "default service does not pass --profile afp" '! grep -q -- "--profile afp" "${T}/retronas-landisc.service"'
check "library is mounted read-only" 'grep -q "/data/retronas/isos:/library:ro" "${T}/compose.yml"'
check "cache volume is /var/lib/landisc" 'grep -q "/var/lib/landisc:/var/lib/landisc" "${T}/compose.yml"'
check "healthcheck uses landiscd healthcheck" 'grep -q "landiscd" "${T}/compose.yml" && grep -q "healthcheck" "${T}/compose.yml" && grep -q "127.0.0.1:8080/healthz" "${T}/compose.yml"'
check "landisc.yaml keeps container HTTP on 8080 in bridge mode" 'grep -q "listen: \":8080\"" "${T}/landisc.yaml"'
check "landisc.yaml enables SMB by default" 'grep -q "enabled: true" "${T}/landisc.yaml"'
check "default compose pulls GHCR landisc 0.6.0" 'grep -q "image: ghcr.io/crazyp-industries/landisc:0.6.0" "${T}/compose.yml" && ! grep -q "^    build:" "${T}/compose.yml"'
check "default compose pulls GHCR landisc-afp 0.6.0" 'grep -q "image: ghcr.io/crazyp-industries/landisc-afp:0.6.0" "${T}/compose.yml"'
check "compose loads optional ai-lookup.env" 'grep -q "path: /etc/retronas/ai-lookup.env" "${T}/compose.yml" && grep -q "required: false" "${T}/compose.yml"'
check "override loads optional ai-lookup.env" 'grep -q "path: /etc/retronas/ai-lookup.env" "${T}/docker-compose.override.yml" && grep -q "required: false" "${T}/docker-compose.override.yml"'
check "bridge compose publishes iSCSI 3260" 'grep -q "\"3260:3260\"" "${T}/compose.yml"'
check "landisc.yaml pins the install slot" 'grep -q "install_slot: install" "${T}/landisc.yaml"'
check "landisc.yaml enables iSCSI for PXE sanboot" 'grep -A2 "^iscsi:" "${T}/landisc.yaml" | grep -q "enabled: true"'
check "pxe.env enables LanDisc on HTTP 8089" 'grep -q "^LANDISC_ENABLED=1$" "${T}/pxe.env" && grep -q "^LANDISC_HTTP_PORT=8089$" "${T}/pxe.env"'
check "service unit manages docker compose" 'grep -q "docker compose -f /etc/retronas/landisc/compose.yml" "${T}/retronas-landisc.service" && grep -q "up -d --remove-orphans" "${T}/retronas-landisc.service" && grep -q "^ExecStop=.* down" "${T}/retronas-landisc.service"'
check "GHCR service pulls images and does not --build" 'grep -q "compose.yml pull" "${T}/retronas-landisc.service" && ! grep -q -- "--build" "${T}/retronas-landisc.service"'
check "service loads optional ai-lookup.env" 'grep -q "^EnvironmentFile=-/etc/retronas/ai-lookup.env$" "${T}/retronas-landisc.service"'
check "service Requires docker.service" 'grep -q "Requires=docker.service" "${T}/retronas-landisc.service"'
check "firewall xml opens 8089, 2323, 4455, 3260 and not 445/548/8088/9090" \
  'grep -q "port=\"8089\"" "${T}/retronas-landisc.xml" && grep -q "port=\"2323\"" "${T}/retronas-landisc.xml" && grep -q "port=\"4455\"" "${T}/retronas-landisc.xml" && grep -q "port=\"3260\"" "${T}/retronas-landisc.xml" && ! grep -q "port=\"445\"" "${T}/retronas-landisc.xml" && ! grep -q "port=\"548\"" "${T}/retronas-landisc.xml" && ! grep -q "port=\"8088\"" "${T}/retronas-landisc.xml" && ! grep -q "port=\"9090\"" "${T}/retronas-landisc.xml"'
check "zones firewall xml uses the same safe defaults" \
  'grep -q "port=\"8089\"" "${T}/retronas-landisc-zones.xml" && grep -q "port=\"4455\"" "${T}/retronas-landisc-zones.xml" && ! grep -q "port=\"5480\"" "${T}/retronas-landisc-zones.xml"'
check "landisc.sh bash -n" 'bash -n "${T}/landisc.sh"'

echo "== AFP-enabled rendering"
printf '%s\n' '{"landisc_afp_enabled": true, "retronas_landisc_afp_enabled": true}' > "${T}/afp.json"
render_afp() { render "$1" "$2" "$(cat "${T}/afp.json")"; }
check "AFP compose.yml renders" 'render_afp "${TPL}/compose.yml.j2" "${T}/compose-afp.yml"'
check "AFP override renders" 'render_afp "${TPL}/docker-compose.override.yml.j2" "${T}/override-afp.yml"'
check "AFP service renders" 'render_afp "${TPL}/retronas-landisc.service.j2" "${T}/retronas-landisc-afp.service"'
check "AFP firewall xml renders" 'render_afp "${TPL}/retronas-landisc.xml.j2" "${T}/retronas-landisc-afp.xml"'
check "AFP zones firewall xml renders" 'render_afp "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-landisc.xml.j2" "${T}/retronas-landisc-afp-zones.xml"'
check "AFP compose publishes 5480:548" 'grep -q "\"5480:548\"" "${T}/compose-afp.yml"'
check "AFP service passes --profile afp" 'grep -q -- "--profile afp" "${T}/retronas-landisc-afp.service"'
check "AFP firewall xml opens 5480" 'grep -q "port=\"5480\"" "${T}/retronas-landisc-afp.xml" && grep -q "port=\"5480\"" "${T}/retronas-landisc-afp-zones.xml"'
check "AFP compose and override stay valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1])); yaml.safe_load(open(sys.argv[2]))" "${T}/compose-afp.yml" "${T}/override-afp.yml"'

echo "== host-mode listen ports"
printf '%s\n' '{"landisc_network_mode": "host", "landisc_http_listen": ":8089", "landisc_telnet_listen": ":2323", "landisc_health_port": 8089, "landisc_afp_listen_port": 5480, "landisc_afp_enabled": true}' > "${T}/host.json"
render_host() { render "$1" "$2" "$(cat "${T}/host.json")"; }
check "host compose.yml renders" 'render_host "${TPL}/compose.yml.j2" "${T}/compose-host.yml"'
check "host landisc.yaml renders" 'render_host "${TPL}/landisc.yaml.j2" "${T}/landisc-host.yaml"'
check "host afp.conf renders" 'render_host "${TPL}/afp.conf.j2" "${T}/afp-host.conf"'
check "host compose uses host networking and no published ports" \
  'grep -q "network_mode: host" "${T}/compose-host.yml" && ! grep -q "8089:8080" "${T}/compose-host.yml"'
check "host landisc.yaml listens on the configured HTTP port" 'grep -q "listen: \":8089\"" "${T}/landisc-host.yaml"'
check "host healthcheck uses the configured HTTP port" 'grep -q "127.0.0.1:8089/healthz" "${T}/compose-host.yml"'
check "host afp.conf binds the remapped AFP port" 'grep -q "afp port = 5480" "${T}/afp-host.conf"'

echo "== syntax"
check "playbook uses ansible.builtin.shell for docker checks" \
  'grep -q "ansible.builtin.shell" "${PLAY}" && ! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "playbook fails cleanly when Docker is missing" \
  'grep -q "docker compose" "${PLAY}" && grep -q "Install Docker" "${PLAY}" && grep -q "ansible_check_mode" "${PLAY}"'
check "playbook clones CraZyP-industries/landisc" 'grep -q "https://github.com/CraZyP-industries/landisc" "${PLAY}"'
check "playbook defaults to GHCR image mode" 'grep -q "retronas_landisc_image_mode | default('\''ghcr'\'')" "${PLAY}" && grep -q "ghcr.io/crazyp-industries/landisc:" "${PLAY}"'
check "playbook defaults git version to v0.6.0" 'grep -q "default('\''v0.6.0'\'')" "${PLAY}"'
check "playbook writes pxe.env for the iPXE menu" 'grep -q "name: \"pxe.env\"" "${PLAY}"'
check "playbook rebuilds the PXE menu when the helper exists" 'grep -q "pxe-rebuild-menu.sh" "${PLAY}"'
check "playbook git clone disables submodules" \
  '"${PYTHON}" -c "
import yaml
tasks = yaml.safe_load(open(\"${PLAY}\"))[0][\"tasks\"]
git = [t for t in tasks if \"ansible.builtin.git\" in t][0][\"ansible.builtin.git\"]
assert git.get(\"recursive\") is False, git
"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_landisc.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/retronas-landisc.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/scripts" "${T}/landisc/.git" "${T}/isos" "${T}/cache" "${T}/conf"
cp "${T}/compose.yml" "${T}/conf/compose.yml"
cp "${T}/landisc.yaml" "${T}/conf/landisc.yaml"
"${PYTHON}" - "${TPL}/landisc.sh.j2" "${RN_ROOT}/scripts/landisc.sh" "${RN_ROOT}" "${T}" <<'PY'
import sys, jinja2
src, dest, root, tmp = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    landisc_dir=tmp + "/landisc",
    landisc_conf_dir=tmp + "/conf",
    landisc_library=tmp + "/isos",
    landisc_data_dir=tmp + "/cache",
    landisc_http_port=18089,
    landisc_telnet_port=2323,
    landisc_smb_port=4455,
    landisc_afp_port=5480,
    landisc_iscsi_enabled=True,
    landisc_iscsi_port=3260,
    landisc_iscsi_advertise="",
    landisc_iscsi_reproduce_read_errors=True,
    landisc_iscsi_read_errors_off=[],
    landisc_netdrive_enabled=False,
    landisc_netdrive_listen=":2002",
    landisc_netdrive_port=2002,
    landisc_apps_catalog_path="",
    landisc_apps_lookup_enabled=False,
    landisc_smb_enabled=True,
    landisc_afp_enabled=False,
    landisc_network_mode="bridge",
    landisc_image_mode="ghcr",
    landisc_image="ghcr.io/crazyp-industries/landisc:0.6.0",
    landisc_afp_image="ghcr.io/crazyp-industries/landisc-afp:0.6.0",
    landisc_name="LANDISC",
)
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
import json
env.filters["to_json"] = json.dumps
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/scripts/landisc.sh"
helper() {
  LANDISC_SKIP_SYSTEMD=1 LANDISC_SKIP_DOCKER=1 \
  LANDISC_DIR="${T}/landisc" \
  LANDISC_CONF_DIR="${T}/conf" \
  LANDISC_LIBRARY="${T}/isos" \
  LANDISC_DATA_DIR="${T}/cache" \
  LANDISC_COMPOSE="${T}/conf/compose.yml" \
  LANDISC_HTTP_PORT=18089 \
  LANDISC_AI_LOOKUP_ENV="${T}/no-ai-lookup.env" \
    bash "${RN_ROOT}/scripts/landisc.sh" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS LanDisc"'
check "status prints GHCR image mode" 'echo "${OUT}" | grep -q "Image mode:" && echo "${OUT}" | grep -q "ghcr.io/crazyp-industries/landisc:0.6.0"'
check "status prints iPXE and Mac boot URLs" 'echo "${OUT}" | grep -q "/boot/landisc.ipxe" && echo "${OUT}" | grep -q "/boot/ipxe-load" && echo "${OUT}" | grep -q "/boot/mac"'
check "status prints co-located view paths" 'echo "${OUT}" | grep -q "views/{disc1..disc4,install,_LANDISC}" && echo "${OUT}" | grep -q "views-mac"'
check "status reports missing optional ai-lookup.env" 'echo "${OUT}" | grep -q "ai-lookup.env"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper guide guide 2>&1)" || true
check "guide prints DOS COMMAND.TXT and LANDISC.BAT" 'echo "${OUT}" | grep -q "COMMAND.TXT" && echo "${OUT}" | grep -q "LANDISC.BAT"'
check "guide prints Windows, Classic Mac, and macOS notes" \
  'echo "${OUT}" | grep -q "Windows 9x" && echo "${OUT}" | grep -q "Windows 10" && echo "${OUT}" | grep -q "Classic Mac OS" && echo "${OUT}" | grep -q "macOS"'
check "guide documents port collisions" \
  'echo "${OUT}" | grep -q "445" && echo "${OUT}" | grep -q "548" && echo "${OUT}" | grep -q "8088" && echo "${OUT}" | grep -q "9090"'
check "guide documents PXE, Mac NetBoot, views, and AI lookup" \
  'echo "${OUT}" | grep -q "/boot/landisc.ipxe" && echo "${OUT}" | grep -q "/boot/mac" && echo "${OUT}" | grep -q "views-mac" && echo "${OUT}" | grep -q "ai-lookup.env"'
OUT="$(helper slots slots 2>&1)" || true
check "slots prints endpoint URLs when the API is down" 'echo "${OUT}" | grep -q "/api/v1/slots"'
OUT="$(printf '\n' | helper check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

PORT=18089
"${PYTHON}" - "${PORT}" <<'PY' &
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
port = int(sys.argv[1])
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/v1/slots":
            body = json.dumps({"slots":[{"name":"disc1","image":"dos/doom2.iso"}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path.startswith("/boot/landisc.ipxe"):
            body = b"#!ipxe\nmenu LanDisc\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path.startswith("/boot/mac"):
            body = b"<html>LanDisc Mac installers</html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def log_message(self, fmt, *args):
        pass
HTTPServer(("127.0.0.1", port), H).serve_forever()
PY
SERVER_PID=$!
for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/api/v1/slots', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
OUT="$(helper slots 2>&1)" || true
check "slots queries the live /api/v1/slots API" 'echo "${OUT}" | grep -q "doom2.iso"'
mkdir -p "${T}/cache/views" "${T}/cache/views-mac"
OUT="$(helper check 2>&1)" || true
check "check reports boot endpoints when HTTP answers" 'echo "${OUT}" | grep -q "GET /boot/landisc.ipxe" && echo "${OUT}" | grep -q "GET /boot/mac"'
check "check treats missing ai-lookup.env as optional" 'echo "${OUT}" | grep -q "ai-lookup.env absent"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "landisc"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "122", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "landisc", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/landisc.json"))["menu"]
assert sub["id"] == "landisc"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "landisc"
assert os.path.exists(repo + "/ansible/install_landisc.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "check pause", "slots pause", "logs pause", "update pause", "guide pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-landisc", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-landisc.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "landisc"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
PY
}
check "install.json index 122 and landisc.json" t_menu
check "README documents LanDisc" 'grep -q "Optional: LanDisc" "${REPO}/README.md" && grep -q "test-landisc.sh" "${REPO}/README.md" && grep -q "4455" "${REPO}/README.md" && grep -q "8089" "${REPO}/README.md"'
check "README documents GHCR 0.6.0, PXE boot URLs, and ai-lookup.env" \
  'grep -q "ghcr.io/crazyp-industries/landisc:0.6.0" "${REPO}/README.md" && grep -q "/boot/landisc.ipxe" "${REPO}/README.md" && grep -q "/boot/mac" "${REPO}/README.md" && grep -q "ai-lookup.env" "${REPO}/README.md" && grep -q "views-mac" "${REPO}/README.md"'

echo "== v0.6.0 configuration, NetDrive, and migration"
t_new_config() (
  "${PYTHON}" - "${REPO}" "${T}" <<'PY'
import json, subprocess, sys
from pathlib import Path
import xml.etree.ElementTree as ET
import jinja2, yaml

repo, tmp = map(Path, sys.argv[1:3])
play = yaml.safe_load((repo / "ansible/install_landisc.yml").read_text())[0]
tpl = repo / "ansible/templates/install_landisc"

def abool(v):
    if isinstance(v, bool):
        return v
    return str(v).strip().lower() in ("1", "true", "yes", "on")

env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = abool
env.filters["to_json"] = json.dumps

def resolve(overrides):
    c = dict(retronas_path="/data/retronas", retronas_user="retronas",
             retronas_group="retronas", retronas_root="/opt/retronas")
    c.update(overrides)
    pending = {k: v for k, v in play["vars"].items() if isinstance(v, str)}
    while pending:
        progress = False
        errors = {}
        for k, v in list(pending.items()):
            try:
                if v.startswith("{{") and v.endswith("}}"):
                    value = env.compile_expression(v[2:-2])(**c)
                else:
                    value = v
            except jinja2.UndefinedError as e:
                errors[k] = str(e)
                continue
            c[k] = value
            del pending[k]
            progress = True
        if not progress:
            raise AssertionError(errors)
    return c

custom = {
    "retronas_landisc_iscsi_advertise": "example.test:3260",
    "retronas_landisc_iscsi_reproduce_read_errors": False,
    "retronas_landisc_iscsi_read_errors_off": ["game: one.cue", "other #2.mds"],
    "retronas_landisc_netdrive_enabled": True,
    "retronas_landisc_netdrive_listen": ":22002",
    "retronas_landisc_apps_catalog_path": "/library/catalog.yaml",
    "retronas_landisc_apps_lookup_enabled": True,
}
cases = [
    ("default", {}, False, "2002"),
    ("enabled", {"retronas_landisc_netdrive_enabled": True}, True, "2002"),
    ("custom", custom, True, "22002"),
]
for name, overrides, enabled, port in cases:
  for mode in ("bridge", "host"):
    values = dict(overrides, retronas_landisc_network_mode=mode)
    c = resolve(values)
    assert c["landisc_version"] == "v0.6.0"
    assert c["landisc_image"] == "ghcr.io/crazyp-industries/landisc:0.6.0"
    assert c["landisc_afp_image"] == "ghcr.io/crazyp-industries/landisc-afp:0.6.0"
    rendered = {}
    for n in ("landisc.yaml", "compose.yml", "docker-compose.override.yml", "retronas-landisc.xml", "landisc.sh"):
        rendered[n] = env.from_string((tpl / (n + ".j2")).read_text()).render(**c)
    cfg = yaml.safe_load(rendered["landisc.yaml"])
    assert cfg["netdrive"] == {"enabled": enabled, "listen": ":" + port}, cfg["netdrive"]
    if name == "custom":
        assert cfg["iscsi"]["advertise"] == custom["retronas_landisc_iscsi_advertise"]
        assert cfg["iscsi"]["reproduce_read_errors"] is False
        assert cfg["iscsi"]["read_errors_off"] == custom["retronas_landisc_iscsi_read_errors_off"]
        assert cfg["apps"] == {"catalog_path": "/library/catalog.yaml", "lookup": {"enabled": True}}
    else:
        assert cfg["iscsi"]["advertise"] == ""
        assert cfg["iscsi"]["reproduce_read_errors"] is True
        assert cfg["iscsi"]["read_errors_off"] == []
        assert cfg["apps"] == {"catalog_path": "", "lookup": {"enabled": False}}
    assert cfg["library"]["path"] == "/library"

    for n in ("compose.yml", "docker-compose.override.yml"):
        compose = yaml.safe_load(rendered[n])
        service = compose["services"]["landisc"]
        if mode == "host":
            assert service["network_mode"] == "host" and "ports" not in service
        else:
            expected = ["8089:8080", "2323:2323", "4455:445", "4455:139", "3260:3260"]
            if enabled:
                expected.append(port + ":" + port + "/udp")
            assert service["ports"] == expected, service["ports"]
        assert compose["services"]["landisc-afp"]["profiles"] == ["afp"]

    zone = env.from_string((repo / "ansible/templates/install_firewalld-zones/services/retronas-landisc.xml.j2").read_text()).render(**overrides)
    for xml in (rendered["retronas-landisc.xml"], zone):
        ports = {(e.attrib["protocol"], e.attrib["port"]) for e in ET.fromstring(xml).findall("port")}
        expected = {("tcp", "8089"), ("tcp", "2323"), ("tcp", "4455"), ("tcp", "3260")}
        if enabled:
            expected.add(("udp", port))
        assert ports == expected, ports

    helper = tmp / (name + "-" + mode + "-landisc.sh")
    helper.write_text(rendered["landisc.sh"])
    out = subprocess.check_output(["bash", str(helper), "guide"], text=True)
    lines = [line.split() for line in out.splitlines() if line.startswith("  NetDrive ")]
    assert lines == [["NetDrive", port + "/udp" if enabled else "disabled"]], lines
    for doc in ("docs/windows-nt-driver.md", "docs/windows-9x-driver.md",
                "docs/windows-3x-driver.md", "drivers/classic-mac/landisccd/README.md",
                "docs/windows-iscsi.md", "docs/safediscshim.md",
                "docs/clients.md#modern-macos", "docs/disc-rip.md"):
        assert doc in out, doc
        assert doc in (repo / "README.md").read_text(), doc
PY
)
check "v0.6.0 defaults and custom settings render in bridge and host modes" t_new_config

t_migration() (
  "${PYTHON}" - "${REPO}" "${T}" <<'PY'
import os, subprocess, sys
from pathlib import Path
import yaml
repo, tmp = map(Path, sys.argv[1:3])
update = (repo / "scripts/patch/update-retronas_vars.sh").read_text()
marker = "# LanDisc is pinned to v0.6.0."
section = marker + update.split(marker, 1)[1]
cfg = tmp / "migration.yml"

def run(text):
    cfg.write_text(text)
    env = dict(os.environ, ANCFG=str(cfg))
    subprocess.run(["bash", "-c", section], env=env, check=True)
    return cfg.read_text()

old = (
    'retronas_landisc_version: "v0.2.0"          # git tag used when image_mode is source\n'
    'retronas_landisc_image_tag: "0.2.0"\n'
    'retronas_landisc_image: "ghcr.io/crazyp-industries/landisc:0.2.0"\n'
    'retronas_landisc_afp_image: "ghcr.io/crazyp-industries/landisc-afp:0.2.0"\n'
)
new = run(old)
assert new == old.replace("0.2.0", "0.6.0"), new
yaml.safe_load(new)
assert run(new) == new
custom = (
    'retronas_landisc_version: "v0.5.0"\n'
    'retronas_landisc_image_tag: "0.5.0"\n'
    'retronas_landisc_image: "example.test/landisc:custom"\n'
    'retronas_landisc_afp_image: "example.test/landisc-afp:custom"\n'
    'retronas_resfork_version: "0.2.0"\n'
)
assert run(custom) == custom
assert run("other: true\n") == "other: true\n"
PY
)
check "migration updates old default LanDisc pins and preserves custom pins" t_migration

echo "== source image mode"
printf '%s\n' '{"landisc_image_mode": "source", "landisc_image": "retronas-landisc:local", "landisc_afp_image": "retronas-landisc-afp:local"}' > "${T}/source.json"
render_source() { render "$1" "$2" "$(cat "${T}/source.json")"; }
check "source compose.yml renders" 'render_source "${TPL}/compose.yml.j2" "${T}/compose-source.yml"'
check "source service renders" 'render_source "${TPL}/retronas-landisc.service.j2" "${T}/retronas-landisc-source.service"'
check "source compose builds local images" 'grep -q "image: retronas-landisc:local" "${T}/compose-source.yml" && grep -q "build: /opt/retronas/bin/landisc" "${T}/compose-source.yml"'
check "source AFP compose builds the sidecar" 'grep -q "dockerfile: docker/netatalk/Dockerfile" "${T}/compose-source.yml"'
check "source service still builds" 'grep -q -- "--build" "${T}/retronas-landisc-source.service" && ! grep -q "compose.yml .*pull" "${T}/retronas-landisc-source.service"'
check "source compose stays valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose-source.yml"'
check "playbook warns about Samba, Netatalk, EmulatorJS, and Cockpit ports" \
  'grep -q "8088" "${PLAY}" && grep -q "9090" "${PLAY}" && grep -q "445" "${PLAY}" && grep -q "548" "${PLAY}"'

echo
echo "LANDISC TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
