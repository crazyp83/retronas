#!/bin/bash
#
# Maintainer test for the RetroNAS Printing module (CUPS + LPD + Raw 9100 + Serial/Parallel capture).
# Renders all templates into a temporary directory, checks syntax, validates menu JSON and Ansible
# playbook syntax, and runs retronas-print-capture.py against ephemeral localhost ports + a FIFO
# capture device with a mock `lp` command so no root, CUPS daemon or physical printer is needed.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-printing.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_printing"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
DAEMON_PID=""
trap 'if [ -n "${DAEMON_PID}" ]; then kill "${DAEMON_PID}" 2>/dev/null; wait "${DAEMON_PID}" 2>/dev/null; fi; rm -rf "${T}"' EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
mkdir -p "${RN_ROOT}/scripts" "${RN_PATH}/print/raw" "${RN_PATH}/print/pdf" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" <<'PY2'
import sys, jinja2
src, dest, root, rpath = sys.argv[1:5]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY2
}

echo "== render templates"
check "capture daemon renders"   'render "${TPL}/retronas-print-capture.py.j2" "${RN_ROOT}/scripts/retronas-print-capture.py"'
check "status script renders"    'render "${TPL}/retronas-print-status.sh.j2" "${RN_ROOT}/scripts/retronas-print-status.sh"'
check "config template renders"  'render "${TPL}/retronas-print.conf.j2" "${T}/retronas-print.conf"'
check "systemd unit renders"     'render "${TPL}/retronas-print.service.j2" "${T}/retronas-print.service"'
check "cups-pdf.conf renders"    'render "${TPL}/cups-pdf.conf.j2" "${T}/cups-pdf.conf"'
chmod +x "${RN_ROOT}/scripts/retronas-print-capture.py" "${RN_ROOT}/scripts/retronas-print-status.sh"

echo "== syntax and unit checks"
check "capture daemon py_compile passes" '"${PYTHON}" -m py_compile "${RN_ROOT}/scripts/retronas-print-capture.py"'
check "status script bash -n passes"     'bash -n "${RN_ROOT}/scripts/retronas-print-status.sh"'
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck (errors only) passes" 'shellcheck -S error "${RN_ROOT}/scripts/retronas-print-status.sh"'
else
  skip "shellcheck not installed"
fi

U="${T}/retronas-print.service"
check "unit has CAP_NET_BIND_SERVICE" 'grep -q "^AmbientCapabilities=CAP_NET_BIND_SERVICE$" "${U}"'
check "unit waits for retronas_path"  'grep -q "^RequiresMountsFor=${RN_PATH}$" "${U}"'
check "unit wanted by multi-user"     'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

check "cups-pdf.conf points Out to print/pdf" 'grep -q "^Out ${RN_PATH}/print/pdf$" "${T}/cups-pdf.conf"'

echo "== live capture daemon tests (Raw 9100, LPD 515, FIFO device)"
MOCK_LP_LOG="${T}/lp.log"
cat > "${T}/bin/lp" <<MOCK
#!/bin/bash
echo "lp \$*" >> "${MOCK_LP_LOG}"
exit 0
MOCK
chmod +x "${T}/bin/lp"

# Pick two free ephemeral TCP ports
PORTS="$("${PYTHON}" - <<'PY2'
import socket
s1 = socket.socket(); s1.bind(("127.0.0.1", 0)); p1 = s1.getsockname()[1]
s2 = socket.socket(); s2.bind(("127.0.0.1", 0)); p2 = s2.getsockname()[1]
s1.close(); s2.close()
print(p1, p2)
PY2
)"
RAW_PORT="$(echo "${PORTS}" | awk '{print $1}')"
LPD_PORT="$(echo "${PORTS}" | awk '{print $2}')"
FIFO_DEV="${T}/fake-lpt0"
mkfifo "${FIFO_DEV}"

cat > "${T}/test.conf" <<CONF
BIND_ADDRESS=127.0.0.1
RAW_PORT=${RAW_PORT}
LPD_PORT=${LPD_PORT}
RAW_DIR=${RN_PATH}/print/raw
PDF_DIR=${RN_PATH}/print/pdf
FORWARD_TO_CUPS=1
CUPS_PRINTER=RetroNAS-PDF
LP_BIN=${T}/bin/lp
CAPTURE_DEVICES=${FIFO_DEV}
CAPTURE_IDLE_SECONDS=1
CONF

"${PYTHON}" "${RN_ROOT}/scripts/retronas-print-capture.py" --config "${T}/test.conf" > "${T}/daemon.log" 2>&1 &
DAEMON_PID=$!

# Wait until both TCP ports are accepting connections
check "daemon starts and binds Raw + LPD ports" '"${PYTHON}" - "${RAW_PORT}" "${LPD_PORT}" <<PY2
import socket, sys, time
ports = [int(sys.argv[1]), int(sys.argv[2])]
deadline = time.time() + 5.0
while time.time() < deadline:
    ok_all = True
    for p in ports:
        try:
            s = socket.create_connection(("127.0.0.1", p), timeout=0.5)
            s.close()
        except OSError:
            ok_all = False
            break
    if ok_all:
        sys.exit(0)
    time.sleep(0.1)
sys.exit(1)
PY2'

# 1. Raw JetDirect job
check "Raw TCP job is accepted" '"${PYTHON}" - "${RAW_PORT}" <<PY2
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5)
s.sendall(b"HELLO FROM RETRO RAW 9100\r\n\x0c")
s.close()
PY2'

# 2. LPD RFC 1179 queue status + job submission
check "LPD queue status responds" '"${PYTHON}" - "${LPD_PORT}" <<PY2
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5)
s.sendall(b"\x03raw\n")
resp = s.recv(1024)
s.close()
assert b"RetroNAS LPD queue" in resp, f"unexpected: {resp!r}"
PY2'

check "LPD RFC 1179 print job is accepted" '"${PYTHON}" - "${LPD_PORT}" <<PY2
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5)
s.sendall(b"\x02raw\n")
assert s.recv(1) == b"\x00"
ctrl = b"Hretro-pc\nPdos\nJdos-test\n"
s.sendall(f"\x02{len(ctrl)} cfA001retro-pc\n".encode())
assert s.recv(1) == b"\x00"
s.sendall(ctrl + b"\x00")
assert s.recv(1) == b"\x00"
data = b"HELLO FROM DOS LPR RFC1179\r\n"
s.sendall(f"\x03{len(data)} dfA001retro-pc\n".encode())
assert s.recv(1) == b"\x00"
s.sendall(data + b"\x00")
assert s.recv(1) == b"\x00"
s.close()
PY2'

# 3. Simulated parallel/serial device capture via FIFO
check "FIFO device capture accepts bytes" 'printf "HELLO FROM LPT0\r\n" > "${FIFO_DEV}"'

sleep 1.5
check "Raw job saved to print/raw"   'grep -rq "HELLO FROM RETRO RAW 9100" "${RN_PATH}/print/raw"'
check "LPD job saved to print/raw"   'grep -rq "HELLO FROM DOS LPR RFC1179" "${RN_PATH}/print/raw"'
check "FIFO job saved to print/raw"  'grep -rq "HELLO FROM LPT0" "${RN_PATH}/print/raw"'
check "jobs forwarded to CUPS lp"    '[ -f "${MOCK_LP_LOG}" ] && [ "$(grep -c "RetroNAS-PDF" "${MOCK_LP_LOG}")" -ge 3 ]'

kill "${DAEMON_PID}" 2>/dev/null
wait "${DAEMON_PID}" 2>/dev/null
DAEMON_PID=""

echo "== menu JSON and Ansible syntax"
check "config/menu/printing.json is valid JSON" '"${PYTHON}" -c "import json; d=json.load(open(\"${REPO}/config/menu/printing.json\")); assert d[\"menu\"][\"id\"]==\"printing\""'
check "config/menu/install.json is valid JSON and includes printing" '"${PYTHON}" -c "import json; d=json.load(open(\"${REPO}/config/menu/install.json\")); assert any(i.get(\"id\")==\"printing\" for i in d[\"menu\"][\"items\"])"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  check "install_printing.yml passes ansible-playbook --syntax-check" \
    '"${ANSIBLE_PLAYBOOK}" --syntax-check "${REPO}/ansible/install_printing.yml" >/dev/null 2>&1'
else
  skip "ansible-playbook not installed"
fi

echo ""
echo "Summary: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
