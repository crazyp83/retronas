#!/bin/bash
#
# Offline test for RetroNAS dial-in PPP (pi-isp / DreamPi-style).
# Renders templates, checks the playbook and menus, runs PTY modem
# RING/ATA/CONNECT and null-modem state-machine tests, AI lookup
# enabled/disabled mocks, PAP merge, shellcheck, Python syntax, and
# ansible-playbook --syntax-check. No USB modem or root is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-dialin-ppp.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_dialin_ppp"
PLAY="${REPO}/ansible/install_dialin_ppp.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
DAEMON_PID=""
MOCK_PID=""
cleanup() {
  if [ -n "${DAEMON_PID}" ]; then
    kill "${DAEMON_PID}" 2>/dev/null || true
    wait "${DAEMON_PID}" 2>/dev/null || true
  fi
  if [ -n "${MOCK_PID}" ]; then
    kill "${MOCK_PID}" 2>/dev/null || true
    wait "${MOCK_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
}
trap cleanup EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" "${T}/etc/ppp" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    dialin_mode="modem",
    dialin_device="/dev/ttyACM0",
    dialin_baud=57600,
    dialin_local_ip="192.168.152.1",
    dialin_remote_ip="192.168.152.2",
    dialin_netmask="255.255.255.0",
    dialin_mtu=1500,
    dialin_mru=1500,
    dialin_dns="8.8.8.8",
    dialin_dreamcast_dns="",
    dialin_at_init="ATZ;ATE0",
    dialin_pap_user="*",
    dialin_pap_secret="",
    dialin_nat=True,
    dialin_dnsmasq=False,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "daemon renders" 'render "${TPL}/retronas-dialin-isp.py.j2" "${RN_ROOT}/bin/retronas-dialin-isp.py"'
check "retronas-isp renders" 'render "${TPL}/retronas-isp.j2" "${RN_ROOT}/bin/retronas-isp"'
check "menu wrapper renders" 'render "${TPL}/retronas-isp.sh.j2" "${RN_ROOT}/scripts/retronas-isp.sh"'
check "systemd unit renders" 'render "${TPL}/retronas-dialin-isp.service.j2" "${T}/retronas-dialin-isp.service"'
check "config renders" 'render "${TPL}/dialin-isp.conf.j2" "${T}/etc/retronas/dialin-isp.conf"'
check "ppp options render" 'render "${TPL}/options.retronas-isp.j2" "${T}/etc/ppp/options.retronas-isp"'
check "sysctl drop-in renders" 'render "${TPL}/retronas-dialin-isp.conf.j2" "${T}/retronas-dialin-isp.sysctl"'
check "dnsmasq drop-in renders" 'render "${TPL}/retronas-dialin-isp-dnsmasq.conf.j2" "${T}/dnsmasq.conf"'
check "doc template renders" 'render "${TPL}/dialin_ppp.md.j2" "${RN_ROOT}/doc/dialin_ppp.md"'
check "Dreamcast DNS override renders" 'render "${TPL}/options.retronas-isp.j2" "${T}/options-dc" "{\"dialin_dreamcast_dns\": \"192.168.152.1\"}"'
chmod +x "${RN_ROOT}/bin/retronas-dialin-isp.py" "${RN_ROOT}/bin/retronas-isp" "${RN_ROOT}/scripts/retronas-isp.sh"
DAEMON="${RN_ROOT}/bin/retronas-dialin-isp.py"
HELPER="${RN_ROOT}/bin/retronas-isp"

echo "== syntax"
check "daemon passes python syntax" '"${PYTHON}" -m py_compile "${DAEMON}"'
check "retronas-isp passes bash -n" 'bash -n "${HELPER}"'
check "menu wrapper passes bash -n" 'bash -n "${RN_ROOT}/scripts/retronas-isp.sh"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "retronas-isp passes shellcheck" 'shellcheck -S warning -e SC1090,SC1091,SC2034 "${HELPER}"'
  check "menu wrapper passes shellcheck" 'shellcheck -S warning "${RN_ROOT}/scripts/retronas-isp.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "python unit tests" '"${PYTHON}" "${DAEMON}" --self-test'

echo "== rendered config and units"
check "config has default pool" 'grep -q "^LOCAL_IP=192.168.152.1$" "${T}/etc/retronas/dialin-isp.conf" && grep -q "^REMOTE_IP=192.168.152.2$" "${T}/etc/retronas/dialin-isp.conf"'
check "config default baud 57600" 'grep -q "^BAUD=57600$" "${T}/etc/retronas/dialin-isp.conf"'
check "ppp options use noauth and PAP-friendly classic settings" 'grep -q "^noauth$" "${T}/etc/ppp/options.retronas-isp" && grep -q "192.168.152.1:192.168.152.2" "${T}/etc/ppp/options.retronas-isp"'
check "ppp options push DNS" 'grep -q "^ms-dns 8.8.8.8$" "${T}/etc/ppp/options.retronas-isp"'
check "Dreamcast DNS override is written to ms-dns" 'grep -q "^ms-dns 192.168.152.1$" "${T}/options-dc"'
check "ppp options set MTU/MRU" 'grep -q "^mtu 1500$" "${T}/etc/ppp/options.retronas-isp" && grep -q "^mru 1500$" "${T}/etc/ppp/options.retronas-isp"'
check "unit starts NAT helper then daemon" 'grep -q "retronas-isp apply-net" "${T}/retronas-dialin-isp.service" && grep -q "retronas-dialin-isp.py --config /etc/retronas/dialin-isp.conf --wait-device" "${T}/retronas-dialin-isp.service"'
check "unit tears NAT down on stop" 'grep -q "retronas-isp teardown-net" "${T}/retronas-dialin-isp.service"'
check "missing hardware does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${T}/retronas-dialin-isp.service"'
check "sysctl enables forwarding when NAT is on" 'grep -q "net.ipv4.ip_forward = 1" "${T}/retronas-dialin-isp.sysctl"'
check "helper documents required subcommands" 'grep -q "status|list-modems|configure|test-loopback|lookup|start|stop|logs" "${HELPER}"'
check "NAT rules are comment-tagged like MacIP" 'grep -q "retronas-dialin-isp" "${HELPER}" && grep -q "MASQUERADE" "${HELPER}"'

echo "== playbook, menus, defaults, docs"
check "playbook installs ppp, python3-serial, iptables, dnsmasq" \
  'grep -q "python3-serial" "${PLAY}" && grep -q -- "- ppp" "${PLAY}" && grep -q "dnsmasq" "${PLAY}" && grep -q "iptables" "${PLAY}"'
check "playbook merges pap-secrets non-destructively" 'grep -q "merge-pap" "${PLAY}" && grep -q "pap-secrets" "${PLAY}"'
check "playbook warns when modem is missing" 'grep -q "does not crash-loop" "${PLAY}" || grep -q "will wait" "${PLAY}"'
check "install.json has index 124 dialin-ppp" \
  'grep -q "\"index\": \"124\"" "${REPO}/config/menu/install.json" && grep -q "dialin-ppp" "${REPO}/config/menu/install.json"'
check "dialog menu exists" 'test -f "${REPO}/config/menu/dialin-ppp.json"'
check "defaults mention dialin pool" 'grep -q "retronas_dialin_local_ip" "${REPO}/ansible/retronas_vars.yml.default"'
check "doc/dialin_ppp.md exists" 'test -f "${REPO}/doc/dialin_ppp.md" && grep -q "line voltage inducer" "${REPO}/doc/dialin_ppp.md"'
check "README documents dial-in PPP" 'grep -q "Dial-in PPP" "${REPO}/README.md" && grep -q "192.168.152.1" "${REPO}/README.md"'

echo "== PAP merge preserves existing entries"
printf '# vendor\nalice * keepme *\n' > "${T}/etc/ppp/pap-secrets"
check "merge-pap keeps alice and adds retronas block" \
  '"${PYTHON}" "${DAEMON}" --config "${T}/etc/retronas/dialin-isp.conf" --merge-pap "${T}/etc/ppp/pap-secrets" >/dev/null && grep -q "alice \* keepme \*" "${T}/etc/ppp/pap-secrets" && grep -q "BEGIN retronas-dialin-isp" "${T}/etc/ppp/pap-secrets"'

echo "== missing device"
check "missing device with --no-wait exits 78" \
  '"${PYTHON}" "${DAEMON}" --config "${T}/etc/retronas/dialin-isp.conf" --device "${T}/no-modem" --once --no-wait --dry-run-pppd >/dev/null 2>"${T}/missing.err"; test $? -eq 78'
check "missing device message is clear" 'grep -qi "not present\|not plugged" "${T}/missing.err"'

echo "== AI lookup"
check "lookup without env fails gracefully" \
  'out="$("${PYTHON}" "${DAEMON}" --ai-env "${T}/missing-ai.env" --lookup dreamcast 2>&1)"; echo "${out}" | grep -qi "not enabled" && echo "${out}" | grep -qi "dreamcast"'
printf 'RETRONAS_AI_LOOKUP_ENABLED=0\n' > "${T}/ai-off.env"
check "lookup disabled env fails gracefully" \
  'out="$("${PYTHON}" "${DAEMON}" --ai-env "${T}/ai-off.env" --lookup usrobotics 2>&1)"; echo "${out}" | grep -qi "disabled"'
printf 'RETRONAS_AI_LOOKUP_ENABLED=1\n' > "${T}/ai-nourl.env"
check "lookup enabled without URLs fails gracefully" \
  'out="$("${PYTHON}" "${DAEMON}" --ai-env "${T}/ai-nourl.env" --lookup saturn 2>&1)"; echo "${out}" | grep -qi "neither RETRONAS_SEARXNG_URL nor RETRONAS_LLM_URL"'

# Local mock SearXNG + OpenAI-compatible LLM
"${PYTHON}" - "${T}" <<'PY' &
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlparse, parse_qs

tmp = sys.argv[1]

class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return
    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path.endswith("/search"):
            body = json.dumps({"results": [{"title": "Conexant USB modem", "content": "Use ATZ ATE0 and 115200 baud for PPP."}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()
    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        _ = self.rfile.read(length)
        body = json.dumps({"choices": [{"message": {"content": "Recommended: ATZ;ATE0, baud 115200, DNS from PPP, Dreamcast line voltage inducer."}}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

httpd = HTTPServer(("127.0.0.1", 0), H)
open(tmp + "/mock.port", "w").write(str(httpd.server_address[1]))
httpd.serve_forever()
PY
MOCK_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -f "${T}/mock.port" ] && break
  sleep 0.1
done
PORT="$(cat "${T}/mock.port")"
cat > "${T}/ai-on.env" <<EOF
RETRONAS_AI_LOOKUP_ENABLED=1
RETRONAS_SEARXNG_URL=http://127.0.0.1:${PORT}
RETRONAS_LLM_URL=http://127.0.0.1:${PORT}/v1
RETRONAS_LLM_MODEL=mock
EOF
check "lookup with mock SearXNG and LLM returns recommendations" \
  'out="$("${PYTHON}" "${DAEMON}" --ai-env "${T}/ai-on.env" --lookup "Dreamcast Conexant" 2>&1)"; echo "${out}" | grep -q "115200" && echo "${out}" | grep -qi "ATZ"'
check "helper lookup subcommand uses the same env" \
  'AI_ENV="${T}/ai-off.env" DAEMON="${DAEMON}" CONF_FILE="${T}/etc/retronas/dialin-isp.conf" SKIP_SYSTEMD=1 "${HELPER}" lookup dreamcast >/dev/null 2>&1; test $? -eq 2'

echo "== PTY modem RING / ATA / CONNECT"
"${PYTHON}" - "${DAEMON}" "${T}" "${PYTHON}" <<'PY'
import os, pty, select, subprocess, sys, time

daemon, tmp, python = sys.argv[1:4]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
os.close(slave)

conf = os.path.join(tmp, "modem.conf")
with open(conf, "w") as fh:
    fh.write("MODE=modem\nDEVICE=%s\nBAUD=57600\nAT_INIT=ATZ;ATE0\nWAIT_DEVICE=0\nANSWER_ON_OFFHOOK=0\n" % slave_name)

proc = subprocess.Popen(
    [python, daemon, "--config", conf, "--mode", "modem", "--device", slave_name,
     "--once", "--no-wait", "--dry-run-pppd", "--connect-timeout", "5"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)

buf = b""
deadline = time.time() + 10
saw_ata = False
init_ok = 0
sent_ring = False
while time.time() < deadline and proc.poll() is None:
    ready, _, _ = select.select([master], [], [], 0.1)
    if not ready:
        continue
    try:
        chunk = os.read(master, 256)
    except OSError:
        # Master returns EIO until the daemon opens the slave PTY.
        time.sleep(0.05)
        continue
    if not chunk:
        continue
    buf += chunk
    while b"\r" in buf or b"\n" in buf:
        if b"\r" in buf:
            line, buf = buf.split(b"\r", 1)
        else:
            line, buf = buf.split(b"\n", 1)
        cmd = line.decode("ascii", "replace").strip().upper()
        if not cmd:
            continue
        if cmd.startswith("ATA"):
            saw_ata = True
            os.write(master, b"\r\nCONNECT 57600\r\n")
        elif cmd.startswith("AT"):
            os.write(master, b"\r\nOK\r\n")
            init_ok += 1
            if init_ok >= 2 and not sent_ring:
                # Give the daemon time to finish AT init before RING.
                time.sleep(0.6)
                os.write(master, b"\r\nRING\r\n")
                sent_ring = True

try:
    out, err = proc.communicate(timeout=4)
except Exception:
    proc.kill()
    out, err = proc.communicate()
os.close(master)
open(os.path.join(tmp, "modem.out"), "w").write(out or "")
open(os.path.join(tmp, "modem.err"), "w").write(err or "")
open(os.path.join(tmp, "modem.rc"), "w").write(str(proc.returncode))
open(os.path.join(tmp, "modem.ata"), "w").write("1" if saw_ata else "0")
if proc.returncode != 0 or "HANDOFF" not in (out or ""):
    sys.stderr.write("modem debug rc=%s ata=%s\nstdout:\n%s\nstderr:\n%s\n" % (proc.returncode, saw_ata, out, err))
PY
check "modem daemon saw ATA from RING" 'grep -q "^1$" "${T}/modem.ata"'
check "modem RING/ATA/CONNECT hands off to pppd" 'grep -q "HANDOFF" "${T}/modem.out" && grep -q "^0$" "${T}/modem.rc"'
check "modem log mentions RING and CONNECT" 'grep -qi "RING" "${T}/modem.err" && grep -qi "CONNECT" "${T}/modem.err"'

echo "== PTY null-modem state machine"
"${PYTHON}" - "${DAEMON}" "${T}" "${PYTHON}" <<'PY'
import os, pty, subprocess, sys, time

daemon, tmp, python = sys.argv[1:4]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
os.close(slave)

conf = os.path.join(tmp, "null.conf")
with open(conf, "w") as fh:
    fh.write("MODE=null-modem\nDEVICE=%s\nBAUD=115200\nWAIT_DEVICE=0\n" % slave_name)

proc = subprocess.Popen(
    [python, daemon, "--config", conf, "--mode", "null-modem", "--device", slave_name,
     "--once", "--no-wait", "--dry-run-pppd", "--null-timeout", "4"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
time.sleep(0.3)
os.write(master, b"\x7e\xff\x7d\x23CLIENT")
try:
    out, err = proc.communicate(timeout=5)
except Exception:
    proc.kill()
    out, err = proc.communicate()
os.close(master)
open(os.path.join(tmp, "null.out"), "w").write(out)
open(os.path.join(tmp, "null.err"), "w").write(err)
open(os.path.join(tmp, "null.rc"), "w").write(str(proc.returncode))
PY
check "null-modem PPP peer hands off" 'grep -q "HANDOFF" "${T}/null.out" && grep -q "^0$" "${T}/null.rc"'
check "null-modem log mentions peer" 'grep -qi "null-modem" "${T}/null.err"'

echo "== helper CLI"
check "helper status runs without systemd" \
  'SKIP_SYSTEMD=1 SKIP_NAT=1 CONF_FILE="${T}/etc/retronas/dialin-isp.conf" DAEMON="${DAEMON}" "${HELPER}" status | grep -q "Dial-in PPP"'
check "helper configure shows pool" \
  'SKIP_SYSTEMD=1 CONF_FILE="${T}/etc/retronas/dialin-isp.conf" DAEMON="${DAEMON}" "${HELPER}" configure | grep -q "192.168.152.1"'
check "helper test-loopback succeeds on a PTY" \
  'DAEMON="${DAEMON}" CONF_FILE="${T}/etc/retronas/dialin-isp.conf" SKIP_SYSTEMD=1 "${HELPER}" test-loopback | grep -q "null-modem handoff ok"'
check "helper apply-net can be skipped" \
  'SKIP_NAT=1 CONF_FILE="${T}/etc/retronas/dialin-isp.conf" "${HELPER}" apply-net | grep -q "NAT skipped"'

echo "== ansible"
"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_dialin_ppp.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
else
  skip "YAML check (python yaml missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_dialin_ppp.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_dialin_ppp.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "passed=${PASS} failed=${FAIL} skipped=${SKIP}"
if [ "${FAIL}" -ne 0 ]; then
  exit 1
fi
exit 0
