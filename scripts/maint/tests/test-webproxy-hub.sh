#!/bin/bash
#
# Maintainer test for the Web Proxy Hub: template render, YAML/JSON, Ansible
# syntax, HTML 3.2 landing page, PAC/WPAD, RFC1918 bypass, set-default,
# CLI subcommands, firewalld XML, and menu indexes.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-webproxy-hub.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${HERE}/../../../ansible/install_webproxy_hub.yml" ]; then
  REPO="$(cd "${HERE}/../../.." && pwd)"
else
  REPO="$(cd "${HERE}/.." && pwd)"
fi
TPL="${REPO}/ansible/templates/install_webproxy_hub"
PLAY="${REPO}/ansible/install_webproxy_hub.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
PROXY_PIDS=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  for pid in ${PROXY_PIDS}; do
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
  done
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
    webproxy_hub_host="0.0.0.0",
    webproxy_hub_port=8085,
    webproxy_hub_advertise="",
    webproxy_hub_default="auto",
    webproxy_hub_switch=False,
    webproxy_hub_conf="/etc/retronas/webproxy-hub.conf",
    webproxy_hub_default_file="/etc/retronas/webproxy-hub.default",
    webproxy_hub_catalog="",
    webproxy_hub_wpad_port80=False,
    webproxy_hub_wpad_state="/etc/retronas/webproxy-wpad.enabled",
)
ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
env.filters["bool"] = lambda value: str(value).strip().lower() in ("1", "true", "yes", "on") if not isinstance(value, bool) else value
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "webproxy-hub-server.py renders" \
  'render "${TPL}/webproxy-hub-server.py.j2" "${T}/webproxy-hub-server.py"'
check "retronas-webproxy CLI renders" \
  'render "${TPL}/retronas-webproxy.j2" "${T}/retronas-webproxy"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-webproxy.sh.j2" "${T}/retronas-webproxy.sh"'
check "service unit renders" \
  'render "${TPL}/retronas-webproxy-hub.service.j2" "${T}/retronas-webproxy-hub.service"'
check "wpad service unit renders" \
  'render "${TPL}/retronas-wpad.service.j2" "${T}/retronas-wpad.service"'
check "firewalld xml renders" \
  'render "${TPL}/retronas-webproxy-hub.xml.j2" "${T}/retronas-webproxy-hub.xml"'
check "firewalld xml with WPAD port 80 renders" \
  'render "${TPL}/retronas-webproxy-hub.xml.j2" "${T}/retronas-webproxy-hub-wpad.xml" "{\"webproxy_hub_wpad_port80\": true}"'
check "hub config renders" \
  'render "${TPL}/webproxy-hub.conf.j2" "${T}/webproxy-hub.conf"'
check "default file renders" \
  'render "${TPL}/webproxy-hub.default.j2" "${T}/webproxy-hub.default"'
check "documentation renders" \
  'render "${TPL}/webproxy_hub.md.j2" "${T}/webproxy_hub.md"'
check "zones firewalld xml renders" \
  '"${PYTHON}" - "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-webproxy-hub.xml.j2" "${T}/retronas-webproxy-hub-zones.xml" <<'"'"'PY'"'"'
import sys, jinja2
src, dest = sys.argv[1:3]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render())
PY'
check "rendered hub files exist" \
  '[ -s "${T}/webproxy-hub-server.py" ] && [ -s "${T}/retronas-webproxy" ] && [ -s "${T}/webproxy-hub.conf" ]'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/webproxy-hub-server.py" "${T}/retronas-webproxy" "${T}/retronas-webproxy-hub.service" "${T}/webproxy-hub.conf" "${T}/webproxy_hub.md"'

chmod 755 "${T}/webproxy-hub-server.py" "${T}/retronas-webproxy" "${T}/retronas-webproxy.sh"

echo "== syntax"
check "webproxy-hub-server.py compiles" '"${PYTHON}" -m py_compile "${T}/webproxy-hub-server.py"'
check "retronas-webproxy bash -n" 'bash -n "${T}/retronas-webproxy"'
check "menu wrapper bash -n" 'bash -n "${T}/retronas-webproxy.sh"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_firewalld-zones.yml"'
check "default vars file is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "menu JSON parses" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1])); json.load(open(sys.argv[2]))" "${REPO}/config/menu/install.json" "${REPO}/config/menu/webproxy_hub.json"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_webproxy_hub.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi

echo "== systemd / firewall / playbook / catalog"
U="${T}/retronas-webproxy-hub.service"
check "ExecStart runs webproxy-hub-server.py" \
  'grep -q "webproxy-hub-server.py --serve" "${U}"'
check "service default port 8085" 'grep -q -- "--port 8085" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewall xml opens 8085/tcp" \
  'grep -q "port=\"8085\"" "${T}/retronas-webproxy-hub.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-webproxy-hub.xml"'
check "default firewall xml does not open port 80" \
  '! grep -q "port=\"80\"" "${T}/retronas-webproxy-hub.xml"'
check "WPAD firewall xml opens 80/tcp" \
  'grep -q "port=\"80\"" "${T}/retronas-webproxy-hub-wpad.xml" && grep -q "port=\"8085\"" "${T}/retronas-webproxy-hub-wpad.xml"'
check "wpad unit binds only the PAC listener on port 80" \
  'grep -q -- "--wpad-only" "${T}/retronas-wpad.service" && grep -q -- "--port 80" "${T}/retronas-wpad.service"'
check "defaults keep WPAD port 80 off" \
  'grep -q "retronas_webproxy_wpad_port80: false" "${REPO}/ansible/retronas_vars.yml.default"'
check "documentation covers WPAD auto-discovery" \
  'grep -q "Zero-Config WPAD Auto-Discovery" "${T}/webproxy_hub.md" && grep -q "UniFi" "${T}/webproxy_hub.md" && grep -q "dhcp-option=252" "${T}/webproxy_hub.md" && grep -q "Pi-hole" "${T}/webproxy_hub.md"'
check "zones firewall xml opens 8085/tcp" \
  'grep -q "port=\"8085\"" "${T}/retronas-webproxy-hub-zones.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-webproxy-hub-zones.xml"'
check "playbook uses firewalld service retronas-webproxy-hub" \
  'grep -q "name: retronas-webproxy-hub" "${PLAY}" && grep -q "service: retronas-webproxy-hub" "${PLAY}"'
check "firewalld-zones lists retronas-webproxy-hub.xml" \
  'grep -q "retronas-webproxy-hub.xml" "${REPO}/ansible/install_firewalld-zones.yml"'
check "defaults mention port 8085" 'grep -q "retronas_webproxy_hub_port: 8085" "${REPO}/ansible/retronas_vars.yml.default"'
check "server catalog matches RetroNAS proxy services and ports" \
  '"${PYTHON}" - "${T}/webproxy-hub-server.py" <<'"'"'PY'"'"'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("hub", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
cat = {e["id"]: e for e in mod.builtin_catalog()}
assert cat["macproxy"]["service"] == "macproxy" and cat["macproxy"]["port"] == 5001
assert cat["waybackproxy"]["service"] == "waybackproxy" and cat["waybackproxy"]["port"] == 8888
assert cat["webone"]["service"] == "webone" and cat["webone"]["port"] == 8080
assert cat["wrp"]["service"] == "wrp" and cat["wrp"]["port"] == 64888
assert cat["frogfind"]["service"] == "nginx" and cat["frogfind"]["port"] == 80
assert cat["macproxy"]["kind"] == "http" and cat["wrp"]["kind"] == "portal"
PY'
check "existing proxy installers still declare the same ports" \
  'grep -q "port: 5001" "${REPO}/ansible/install_macproxy_classic.yml" && grep -q "port: 8888" "${REPO}/ansible/install_waybackproxy.yml" && grep -q "port: 8080" "${REPO}/ansible/install_webone.yml" && grep -q "64888" "${REPO}/ansible/templates/install_wrp/wrp.service.j2"'
check "CLI installs to /opt/retronas/bin/retronas-webproxy" \
  'grep -q "dest: \"{{ retronas_root }}/bin\"" "${PLAY}" && grep -q "retronas-webproxy" "${PLAY}"'
check "documentation covers vintage browsers" \
  'grep -q "Internet Explorer" "${T}/webproxy_hub.md" && grep -q "Netscape" "${T}/webproxy_hub.md" && grep -q "Classilla" "${T}/webproxy_hub.md" && grep -q "iCab" "${T}/webproxy_hub.md" && grep -q "Mac OS 7" "${T}/webproxy_hub.md" && grep -q "Windows 3.1" "${T}/webproxy_hub.md"'
check "README documents the module" \
  'grep -q "^## Optional: Web Proxy Hub" "${REPO}/README.md" && grep -q "8085" "${REPO}/README.md" && grep -q "test-webproxy-hub.sh" "${REPO}/README.md"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_webproxy_hub_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== menu"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "webproxy_hub"]
assert len(matches) == 1 and matches[0]["type"] == "dialog" and matches[0]["command"] == "webproxy_hub", matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
idx = [i["index"] for i in items]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
assert len(set(idx)) == len(idx)
sub = json.load(open(repo + "/config/menu/webproxy_hub.json"))["menu"]
assert sub["id"] == "webproxy_hub"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "webproxy_hub"
assert os.path.exists(repo + "/ansible/install_webproxy_hub.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
cmds = {i["args"].split()[0] for i in scripts}
for needed in ("status", "client-info", "pac", "test", "wpad-info", "enable-wpad", "disable-wpad"):
    assert needed in cmds, needed
for i in scripts:
    assert i["command"] == "retronas-webproxy"
    assert i["args"].endswith(" pause")
print("menu ok")
PY
}
check "install.json index 124 and webproxy_hub.json helper commands" t_menu

echo "== live hub, PAC, and CLI"
HUB_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
MAC_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
WEBONE_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
WAY_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
WRP_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"

cat > "${T}/catalog.json" <<EOF
{
  "proxies": [
    {"id": "macproxy", "name": "MacProxy Classic", "kind": "http", "service": "macproxy", "port": ${MAC_PORT}, "aliases": ["macproxy", "macproxy_classic"], "force_installed": true, "force_running": true},
    {"id": "webone", "name": "WebOne", "kind": "http", "service": "webone", "port": ${WEBONE_PORT}, "aliases": ["webone"], "force_installed": true, "force_running": true},
    {"id": "waybackproxy", "name": "Wayback Proxy", "kind": "http", "service": "waybackproxy", "port": ${WAY_PORT}, "aliases": ["waybackproxy", "wayback"], "force_installed": true, "force_running": false},
    {"id": "wrp", "name": "WRP (Web Rendering Proxy)", "kind": "portal", "service": "wrp", "port": ${WRP_PORT}, "aliases": ["wrp"], "force_installed": true, "force_running": true},
    {"id": "frogfind", "name": "FrogFind", "kind": "portal", "service": "nginx", "port": 80, "aliases": ["frogfind"], "force_installed": true, "force_running": false, "host_prefix": "frogfind"}
  ]
}
EOF

cat > "${T}/hub.conf" <<EOF
HOST=127.0.0.1
PORT=${HUB_PORT}
ADVERTISE=192.168.7.10
DEFAULT_PROXY=auto
SWITCH_ENABLED=0
SWITCH_LAN_ONLY=1
EOF
echo "auto" > "${T}/hub.default"

start_listener() {
  local port="$1"
  "${PYTHON}" - "${port}" <<'PY' &
import socket, sys, threading
port = int(sys.argv[1])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen(5)
while True:
    try:
        c, _ = s.accept()
        c.close()
    except OSError:
        break
PY
  PROXY_PIDS="${PROXY_PIDS} $!"
}

start_listener "${MAC_PORT}"
start_listener "${WEBONE_PORT}"
start_listener "${WRP_PORT}"

export WEBPROXY_HUB_SKIP_SYSTEMD=1
export WEBPROXY_HUB_CONF="${T}/hub.conf"
export WEBPROXY_HUB_DEFAULT_FILE="${T}/hub.default"
export WEBPROXY_HUB_CATALOG="${T}/catalog.json"
export WEBPROXY_HUB_ADVERTISE="192.168.7.10"

"${PYTHON}" "${T}/webproxy-hub-server.py" --serve --host 127.0.0.1 --port "${HUB_PORT}" \
  --conf "${T}/hub.conf" --default-file "${T}/hub.default" --catalog "${T}/catalog.json" \
  >"${T}/hub.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${HUB_PORT}/', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

http_get() {
  "${PYTHON}" - "$1" "$2" <<'PY'
import sys, urllib.request
url, dest = sys.argv[1:3]
req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/3.0"})
with urllib.request.urlopen(req, timeout=3) as resp:
    body = resp.read()
    headers = "%s %s\n" % (resp.status, resp.getheader("Content-Type"))
open(dest, "wb").write(headers.encode("ascii") + body)
print(resp.status)
print(resp.getheader("Content-Type") or "")
PY
}

http_get "http://127.0.0.1:${HUB_PORT}/" "${T}/landing.out" >/dev/null
check "landing page is HTTP 200" 'grep -q "^200 " "${T}/landing.out"'
check "landing page is HTML 3.2" 'grep -q "HTML 3.2" "${T}/landing.out" && grep -q "<HTML>" "${T}/landing.out"'
check "landing page has no JavaScript" '! grep -qi "<script" "${T}/landing.out" && ! grep -qi "javascript:" "${T}/landing.out"'
check "landing page shows MacProxy host:port" 'grep -q "192.168.7.10:${MAC_PORT}" "${T}/landing.out"'
check "landing page shows UP and DOWN status" 'grep -q ">UP<" "${T}/landing.out" && grep -q ">DOWN<" "${T}/landing.out"'
check "landing page has IE, Netscape, Classilla, and iCab notes" \
  'grep -q "Internet Explorer" "${T}/landing.out" && grep -q "Netscape" "${T}/landing.out" && grep -q "Classilla" "${T}/landing.out" && grep -q "iCab" "${T}/landing.out"'
check "landing page links the running WRP portal" 'grep -q "192.168.7.10:${WRP_PORT}" "${T}/landing.out" && grep -q "WRP" "${T}/landing.out"'
check "landing page mentions Windows and Mac OS setup" \
  'grep -q "Windows 3.1" "${T}/landing.out" && grep -q "Mac OS 7-9" "${T}/landing.out"'
check "landing page links WPAD setup" 'grep -q "/wpad-setup" "${T}/landing.out"'
http_get "http://127.0.0.1:${HUB_PORT}/wpad-setup" "${T}/wpad-setup.out" >/dev/null
check "wpad-setup is HTML 3.2 with the detected IP" \
  'grep -q "HTML 3.2" "${T}/wpad-setup.out" && grep -q "192.168.7.10" "${T}/wpad-setup.out" && ! grep -qi "<script" "${T}/wpad-setup.out"'
check "wpad-setup includes UniFi, pfSense, OpenWrt, Pi-hole, and fallback sections" \
  'grep -q "UniFi" "${T}/wpad-setup.out" && grep -q "pfSense" "${T}/wpad-setup.out" && grep -q "OpenWrt" "${T}/wpad-setup.out" && grep -q "Pi-hole" "${T}/wpad-setup.out" && grep -q "Basic ISP" "${T}/wpad-setup.out" && grep -q "192.168.7.10:${HUB_PORT}/proxy.pac" "${T}/wpad-setup.out"'

"${PYTHON}" - "http://127.0.0.1:${HUB_PORT}/proxy.pac" "${T}/pac.hdr" "${T}/proxy.pac" <<'PY'
import sys, urllib.request
url, hdr, dest = sys.argv[1:4]
with urllib.request.urlopen(url, timeout=3) as resp:
    open(hdr, "w").write((resp.getheader("Content-Type") or "") + "\n")
    open(dest, "wb").write(resp.read())
PY
check "proxy.pac content type is application/x-ns-proxy-autoconfig" \
  'grep -q "application/x-ns-proxy-autoconfig" "${T}/pac.hdr"'
check "proxy.pac defines FindProxyForURL" 'grep -q "function FindProxyForURL" "${T}/proxy.pac"'
check "proxy.pac bypasses RFC1918 addresses" \
  'grep -q "10.0.0.0" "${T}/proxy.pac" && grep -q "172.16.0.0" "${T}/proxy.pac" && grep -q "192.168.0.0" "${T}/proxy.pac" && grep -q "DIRECT" "${T}/proxy.pac"'
check "proxy.pac default is the first running HTTP proxy" \
  'grep -q "PROXY 192.168.7.10:${MAC_PORT}" "${T}/proxy.pac"'

"${PYTHON}" - "http://127.0.0.1:${HUB_PORT}/wpad.dat" "${T}/wpad.hdr" "${T}/wpad.dat" <<'PY'
import sys, urllib.request
url, hdr, dest = sys.argv[1:4]
with urllib.request.urlopen(url, timeout=3) as resp:
    open(hdr, "w").write((resp.getheader("Content-Type") or "") + "\n")
    open(dest, "wb").write(resp.read())
PY
check "wpad.dat matches proxy.pac" 'cmp -s "${T}/proxy.pac" "${T}/wpad.dat"'
check "wpad.dat uses the PAC content type" 'grep -q "application/x-ns-proxy-autoconfig" "${T}/wpad.hdr"'

# HTTP/1.0 request from a vintage client
"${PYTHON}" - "127.0.0.1" "${HUB_PORT}" "${T}/http10.out" <<'PY'
import socket, sys
host, port, dest = sys.argv[1:4]
s = socket.create_connection((host, int(port)), 3)
s.sendall(b"GET / HTTP/1.0\r\nHost: 192.168.7.10\r\n\r\n")
data = b""
while True:
    chunk = s.recv(4096)
    if not chunk:
        break
    data += chunk
s.close()
open(dest, "wb").write(data)
PY
check "hub answers HTTP/1.0 without chunked encoding" \
  'grep -q "HTTP/1.0 200" "${T}/http10.out" && ! grep -qi "Transfer-Encoding: chunked" "${T}/http10.out" && grep -q "Content-Length:" "${T}/http10.out"'

CLI=("${PYTHON}" "${T}/webproxy-hub-server.py" --cli --conf "${T}/hub.conf" --default-file "${T}/hub.default" --catalog "${T}/catalog.json" --port "${HUB_PORT}")
check "CLI status lists proxies and PAC default" \
  '"${CLI[@]}" status >"${T}/status.out" && grep -q "macproxy" "${T}/status.out" && grep -q "PAC default: macproxy" "${T}/status.out" && grep -q "wrp" "${T}/status.out"'
check "CLI client-info prints PAC URL and manual host:port" \
  '"${CLI[@]}" client-info >"${T}/client.out" && grep -q "/proxy.pac" "${T}/client.out" && grep -q "192.168.7.10:${MAC_PORT}" "${T}/client.out"'
check "CLI pac prints FindProxyForURL" \
  '"${CLI[@]}" pac >"${T}/cli.pac" && grep -q "function FindProxyForURL" "${T}/cli.pac"'
check "CLI set-default webone updates the PAC default" \
  '"${CLI[@]}" set-default webone >"${T}/set.out" && grep -q webone "${T}/hub.default"'
"${CLI[@]}" pac >"${T}/cli-webone.pac"
check "PAC follows set-default webone" 'grep -q "PROXY 192.168.7.10:${WEBONE_PORT}" "${T}/cli-webone.pac"'
"${PYTHON}" - "http://127.0.0.1:${HUB_PORT}/proxy.pac" "${T}/live-webone.pac" <<'PY'
import sys, urllib.request
with urllib.request.urlopen(sys.argv[1], timeout=3) as resp:
    open(sys.argv[2], "wb").write(resp.read())
PY
check "live PAC follows set-default without a restart" \
  'grep -q "PROXY 192.168.7.10:${WEBONE_PORT}" "${T}/live-webone.pac"'
check "CLI test verifies PAC syntax and running ports" \
  '"${CLI[@]}" test >"${T}/test.out" && grep -q "PAC syntax: ok" "${T}/test.out" && grep -q "macproxy port ${MAC_PORT}: open" "${T}/test.out"'
check "CLI rejects a portal as PAC default" \
  '! "${CLI[@]}" set-default wrp >"${T}/set-wrp.out" 2>"${T}/set-wrp.err"'

# /switch is read-only by default
SWITCH_CODE="$("${PYTHON}" - "http://127.0.0.1:${HUB_PORT}/switch?proxy=macproxy" <<'PY'
import sys, urllib.error, urllib.request
try:
    urllib.request.urlopen(sys.argv[1], timeout=3)
    print(200)
except urllib.error.HTTPError as exc:
    print(exc.code)
PY
)"
check "switch is gated when SWITCH_ENABLED is off" '[ "${SWITCH_CODE}" = "403" ]'
http_get "http://127.0.0.1:${HUB_PORT}/switch" "${T}/switch.out" >/dev/null
check "switch page is readable and lists HTTP proxies" \
  'grep -q "Default PAC proxy" "${T}/switch.out" && grep -q "macproxy" "${T}/switch.out"'

# enable switching and change default through the form
kill "${SERVER_PID}" 2>/dev/null || true
wait "${SERVER_PID}" 2>/dev/null || true
SERVER_PID=""
sed -i 's/^SWITCH_ENABLED=.*/SWITCH_ENABLED=1/' "${T}/hub.conf"
"${PYTHON}" "${T}/webproxy-hub-server.py" --serve --host 127.0.0.1 --port "${HUB_PORT}" \
  --conf "${T}/hub.conf" --default-file "${T}/hub.default" --catalog "${T}/catalog.json" \
  >"${T}/hub2.log" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${HUB_PORT}/switch', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
http_get "http://127.0.0.1:${HUB_PORT}/switch?proxy=macproxy" "${T}/switch-set.out" >/dev/null
check "LAN switch can change the default proxy" \
  'grep -q "macproxy" "${T}/hub.default" && grep -q "Default proxy is now macproxy" "${T}/switch-set.out"'
"${PYTHON}" - "http://127.0.0.1:${HUB_PORT}/proxy.pac" "${T}/proxy-mac2.pac" <<'PY'
import sys, urllib.request
with urllib.request.urlopen(sys.argv[1], timeout=3) as resp:
    open(sys.argv[2], "wb").write(resp.read())
PY
check "live PAC updates after a switch" 'grep -q "PROXY 192.168.7.10:${MAC_PORT}" "${T}/proxy-mac2.pac"'

# wrapper CLI used by the menu
sed -i "s|/opt/retronas/bin/webproxy_hub/webproxy-hub-server.py|${T}/webproxy-hub-server.py|" "${T}/retronas-webproxy"
WEBPROXY_HUB_SERVER="${T}/webproxy-hub-server.py" \
WEBPROXY_HUB_CONF="${T}/hub.conf" \
WEBPROXY_HUB_DEFAULT_FILE="${T}/hub.default" \
WEBPROXY_HUB_CATALOG="${T}/catalog.json" \
  bash "${T}/retronas-webproxy" status status >"${T}/wrap.out"
check "menu wrapper accepts duplicated status args" 'grep -q "macproxy" "${T}/wrap.out"'

echo "== WPAD port 80 option, MIME type, and conflict-safe handling"
WPAD_PORT="$("${PYTHON}" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"${PYTHON}" "${T}/webproxy-hub-server.py" --serve --wpad-only --host 127.0.0.1 --port "${WPAD_PORT}" \
  --conf "${T}/hub.conf" --default-file "${T}/hub.default" --catalog "${T}/catalog.json" \
  >"${T}/wpad.log" 2>&1 &
WPAD_PID=$!
PROXY_PIDS="${PROXY_PIDS} ${WPAD_PID}"
for _ in $(seq 1 50); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${WPAD_PORT}/wpad.dat', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
"${PYTHON}" - "http://127.0.0.1:${WPAD_PORT}/wpad.dat" "${T}/wpad80.hdr" "${T}/wpad80.dat" <<'PY'
import sys, urllib.request
url, hdr, dest = sys.argv[1:4]
with urllib.request.urlopen(url, timeout=3) as resp:
    open(hdr, "w").write((resp.getheader("Content-Type") or "") + "\n")
    open(dest, "wb").write(resp.read())
PY
check "port-80 style WPAD listener serves wpad.dat as application/x-ns-proxy-autoconfig" \
  'grep -q "application/x-ns-proxy-autoconfig" "${T}/wpad80.hdr" && grep -q "function FindProxyForURL" "${T}/wpad80.dat"'
WPAD_ROOT_CODE="$("${PYTHON}" - "http://127.0.0.1:${WPAD_PORT}/" <<'PY'
import sys, urllib.error, urllib.request
try:
    urllib.request.urlopen(sys.argv[1], timeout=3)
    print(200)
except urllib.error.HTTPError as exc:
    print(exc.code)
PY
)"
check "WPAD-only listener does not serve the hub landing page" '[ "${WPAD_ROOT_CODE}" = "404" ]'

WPAD_ROOT="${T}/wpad-root"
mkdir -p "${WPAD_ROOT}/etc/retronas" "${WPAD_ROOT}/etc/nginx/sites-enabled" \
  "${WPAD_ROOT}/etc/lighttpd/conf-available" "${WPAD_ROOT}/etc/lighttpd/conf-enabled"
export WEBPROXY_WPAD_ROOT="${WPAD_ROOT}"
export WEBPROXY_WPAD_SKIP_SYSTEMD=1
export WEBPROXY_WPAD_SKIP_FIREWALL=1
export WEBPROXY_HUB_WPAD_STATE="${WPAD_ROOT}/etc/retronas/webproxy-wpad.enabled"

check "CLI wpad-info prints router setup with the detected IP" \
  '"${CLI[@]}" wpad-info >"${T}/wpad-info.out" && grep -q "192.168.7.10" "${T}/wpad-info.out" && grep -q "UniFi" "${T}/wpad-info.out" && grep -q "address=/wpad/192.168.7.10" "${T}/wpad-info.out" && grep -q "dhcp-option=252" "${T}/wpad-info.out" && grep -q "192.168.7.10:${HUB_PORT}/proxy.pac" "${T}/wpad-info.out"'

WEBPROXY_WPAD_FORCE_OWNER=free "${CLI[@]}" enable-wpad >"${T}/enable-free.out"
check "enable-wpad on a free port 80 records dedicated mode" \
  'grep -q "dedicated" "${WPAD_ROOT}/etc/retronas/webproxy-wpad.mode" && grep -q "^1$" "${WEBPROXY_HUB_WPAD_STATE}" && [ ! -e "${WPAD_ROOT}/etc/nginx/sites-enabled/00-retronas-wpad.conf" ]'

WEBPROXY_WPAD_FORCE_OWNER=nginx "${CLI[@]}" enable-wpad >"${T}/enable-nginx.out"
check "enable-wpad with nginx writes a snippet and leaves other sites alone" \
  'grep -q "server_name wpad" "${WPAD_ROOT}/etc/nginx/sites-enabled/00-retronas-wpad.conf" && grep -q "application/x-ns-proxy-autoconfig" "${WPAD_ROOT}/etc/nginx/sites-enabled/00-retronas-wpad.conf" && grep -q "nginx" "${WPAD_ROOT}/etc/retronas/webproxy-wpad.mode"'
echo "keep-me" > "${WPAD_ROOT}/etc/nginx/sites-enabled/10-retronas.conf"
WEBPROXY_WPAD_FORCE_OWNER=nginx "${CLI[@]}" enable-wpad >"${T}/enable-nginx2.out"
check "nginx enable-wpad does not clobber an existing site file" \
  'grep -q "keep-me" "${WPAD_ROOT}/etc/nginx/sites-enabled/10-retronas.conf"'

WEBPROXY_WPAD_FORCE_OWNER=other "${CLI[@]}" enable-wpad >"${T}/enable-other.out" 2>"${T}/enable-other.err" || true
check "enable-wpad refuses an unknown port-80 owner" \
  'grep -q "Refusing to bind port 80" "${T}/enable-other.err" && grep -q "keep-me" "${WPAD_ROOT}/etc/nginx/sites-enabled/10-retronas.conf"'

"${CLI[@]}" disable-wpad >"${T}/disable.out"
check "disable-wpad removes RetroNAS snippets and clears the enable flag" \
  '[ ! -e "${WPAD_ROOT}/etc/nginx/sites-enabled/00-retronas-wpad.conf" ] && grep -q "^0$" "${WEBPROXY_HUB_WPAD_STATE}" && grep -q "keep-me" "${WPAD_ROOT}/etc/nginx/sites-enabled/10-retronas.conf"'

WEBPROXY_WPAD_FORCE_OWNER=lighttpd "${CLI[@]}" enable-wpad >"${T}/enable-light.out"
check "enable-wpad with lighttpd installs a proxy snippet" \
  'grep -q "mod_proxy" "${WPAD_ROOT}/etc/lighttpd/conf-available/98-retronas-wpad.conf" && [ -L "${WPAD_ROOT}/etc/lighttpd/conf-enabled/98-retronas-wpad.conf" ]'

if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck CLI" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-webproxy"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "WEBPROXY HUB TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
