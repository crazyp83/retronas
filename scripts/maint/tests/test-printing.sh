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
check "apparmor helper renders"  'render "${TPL}/retronas-print-apparmor.sh.j2" "${RN_ROOT}/scripts/retronas-print-apparmor.sh"'
check "config template renders"  'render "${TPL}/retronas-print.conf.j2" "${T}/retronas-print.conf"'
check "systemd unit renders"     'render "${TPL}/retronas-print.service.j2" "${T}/retronas-print.service"'
check "cups-pdf.conf renders"    'render "${TPL}/cups-pdf.conf.j2" "${T}/cups-pdf.conf"'
mkdir -p "${RN_ROOT}/share/retronas-print"
check "apparmor override renders" 'render "${TPL}/usr.lib.cups.backend.cups-pdf.j2" "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf"'
chmod +x "${RN_ROOT}/scripts/retronas-print-capture.py" "${RN_ROOT}/scripts/retronas-print-status.sh" "${RN_ROOT}/scripts/retronas-print-apparmor.sh"

echo "== syntax and unit checks"
check "capture daemon py_compile passes" '"${PYTHON}" -m py_compile "${RN_ROOT}/scripts/retronas-print-capture.py"'
check "status script bash -n passes"     'bash -n "${RN_ROOT}/scripts/retronas-print-status.sh"'
check "apparmor helper bash -n passes"   'bash -n "${RN_ROOT}/scripts/retronas-print-apparmor.sh"'
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck (errors only) passes" 'shellcheck -S error "${RN_ROOT}/scripts/retronas-print-status.sh" "${RN_ROOT}/scripts/retronas-print-apparmor.sh"'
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
check "apparmor override allows print/pdf writes" \
  'grep -Fq "\"${RN_PATH}/print/pdf/\" rw," "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" && grep -Fq "\"${RN_PATH}/print/pdf/**\" rw," "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf"'
check "playbook installs the Debian 13 cups-pdf local override" \
  'grep -q "retronas-print-apparmor.sh" "${REPO}/ansible/install_printing.yml" && grep -q "usr.lib.cups.backend.cups-pdf" "${REPO}/ansible/install_printing.yml"'

echo "== AppArmor override install and idempotency"
AA="${T}/apparmor"
mkdir -p "${AA}/local" "${AA}/bin"
# Debian 13 cupsd profile ends with the cups-pdf stanza and the local include.
cat > "${AA}/usr.sbin.cupsd" <<'PROF'
/usr/lib/cups/backend/cups-pdf {
  /var/spool/cups-pdf/** rw,
  #include if exists <local/usr.lib.cups.backend.cups-pdf>
}
PROF
cat > "${AA}/bin/apparmor_parser" <<MOCK
#!/bin/bash
echo "apparmor_parser \$*" >> "${AA}/parser.log"
exit 0
MOCK
chmod +x "${AA}/bin/apparmor_parser"

run_aa() {
  RETRONAS_APPARMOR_PROFILE="${AA}/usr.sbin.cupsd" \
  RETRONAS_APPARMOR_LOCAL_DIR="${AA}/local" \
  RETRONAS_APPARMOR_OVERRIDE="${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" \
  RETRONAS_APPARMOR_PARSER="${AA}/bin/apparmor_parser" \
  RETRONAS_APPARMOR_FORCE_ACTIVE="${1:-0}" \
  "${RN_ROOT}/scripts/retronas-print-apparmor.sh"
}

check "missing cupsd profile is skipped" \
  'RETRONAS_APPARMOR_PROFILE="${AA}/missing" RETRONAS_APPARMOR_LOCAL_DIR="${AA}/local" RETRONAS_APPARMOR_OVERRIDE="${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" "${RN_ROOT}/scripts/retronas-print-apparmor.sh" | grep -q "skipping override" && [ ! -e "${AA}/local/usr.lib.cups.backend.cups-pdf" ]'

check "override is installed when the Debian 13 profile is present" \
  'run_aa 0 | grep -q "updated ${AA}/local/usr.lib.cups.backend.cups-pdf" && cmp -s "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" "${AA}/local/usr.lib.cups.backend.cups-pdf"'

check "second install is idempotent" \
  'run_aa 0 | grep -q "unchanged ${AA}/local/usr.lib.cups.backend.cups-pdf" && [ "$(grep -c "local/usr.lib.cups.backend.cups-pdf" "${AA}/usr.sbin.cupsd")" -eq 1 ]'

check "inactive AppArmor skips profile reload" \
  '[ ! -f "${AA}/parser.log" ]'

check "active AppArmor reloads the cupsd profile after an update" \
  'printf "# changed\n" >> "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" && run_aa 1 | grep -q "reloaded AppArmor profile" && grep -q "apparmor_parser -r -T -W ${AA}/usr.sbin.cupsd" "${AA}/parser.log"'

cat > "${AA}/bin/apparmor_parser" <<'MOCK'
#!/bin/bash
echo "apparmor_parser failed" >&2
exit 1
MOCK
chmod +x "${AA}/bin/apparmor_parser"
check "failed AppArmor reload exits non-zero" \
  'run_aa 1 >/dev/null 2>&1; [ $? -ne 0 ]'

# Older profiles without the cups-pdf local include get the include once.
cat > "${AA}/usr.sbin.cupsd.old" <<'PROF'
/usr/lib/cups/backend/cups-pdf {
  /var/spool/cups-pdf/** rw,
}
PROF
check "missing cups-pdf local include is added once" \
  'RETRONAS_APPARMOR_PROFILE="${AA}/usr.sbin.cupsd.old" RETRONAS_APPARMOR_LOCAL_DIR="${AA}/local" RETRONAS_APPARMOR_OVERRIDE="${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" RETRONAS_APPARMOR_FORCE_ACTIVE=0 "${RN_ROOT}/scripts/retronas-print-apparmor.sh" >/dev/null && grep -q "include if exists <local/usr.lib.cups.backend.cups-pdf>" "${AA}/usr.sbin.cupsd.old" && RETRONAS_APPARMOR_PROFILE="${AA}/usr.sbin.cupsd.old" RETRONAS_APPARMOR_LOCAL_DIR="${AA}/local" RETRONAS_APPARMOR_OVERRIDE="${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf" RETRONAS_APPARMOR_FORCE_ACTIVE=0 "${RN_ROOT}/scripts/retronas-print-apparmor.sh" >/dev/null && [ "$(grep -c "local/usr.lib.cups.backend.cups-pdf" "${AA}/usr.sbin.cupsd.old")" -eq 1 ]'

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
RAW_IDLE_SECONDS=3
LPD_TIMEOUT=2
MAX_JOB_BYTES=1048576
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

check "LPD job is kept when the client leaves the connection open" '"${PYTHON}" - "${LPD_PORT}" "${RN_PATH}/print/raw" <<PY2
import socket, sys, time, os
port, raw_dir = int(sys.argv[1]), sys.argv[2]
before = set(os.listdir(raw_dir))
s = socket.create_connection(("127.0.0.1", port), timeout=5)
s.sendall(b"\x02raw\n")
assert s.recv(1) == b"\x00"
ctrl = b"Hretro-pc\nJhold-open\n"
s.sendall(f"\x02{len(ctrl)} cfA002retro-pc\n".encode())
assert s.recv(1) == b"\x00"
s.sendall(ctrl + b"\x00")
assert s.recv(1) == b"\x00"
data = b"LPD JOB HELD OPEN\n"
s.sendall(f"\x03{len(data)} dfA002retro-pc\n".encode())
assert s.recv(1) == b"\x00"
s.sendall(data + b"\x00")
assert s.recv(1) == b"\x00"
time.sleep(3)
s.close()
deadline = time.time() + 3
found = False
while time.time() < deadline:
    for name in set(os.listdir(raw_dir)) - before:
        if b"LPD JOB HELD OPEN" in open(os.path.join(raw_dir, name), "rb").read():
            found = True
            break
    if found:
        break
    time.sleep(0.2)
assert found
PY2'

check "LPD zero-count data file is saved" '"${PYTHON}" - "${LPD_PORT}" "${RN_PATH}/print/raw" <<PY2
import socket, sys, time, os
port, raw_dir = int(sys.argv[1]), sys.argv[2]
before = set(os.listdir(raw_dir))
s = socket.create_connection(("127.0.0.1", port), timeout=5)
s.sendall(b"\x02raw\n")
assert s.recv(1) == b"\x00"
ctrl = b"Jzero-count\n"
s.sendall(f"\x02{len(ctrl)} cfA003retro-pc\n".encode())
assert s.recv(1) == b"\x00"
s.sendall(ctrl + b"\x00")
assert s.recv(1) == b"\x00"
s.sendall(b"\x030 dfA003retro-pc\n")
assert s.recv(1) == b"\x00"
s.sendall(b"ZERO COUNT LPD DATA\n")
s.shutdown(socket.SHUT_WR)
# server acks after seeing EOF
ack = s.recv(1)
s.close()
deadline = time.time() + 3
found = False
while time.time() < deadline:
    for name in set(os.listdir(raw_dir)) - before:
        if b"ZERO COUNT LPD DATA" in open(os.path.join(raw_dir, name), "rb").read():
            found = True
            break
    if found:
        break
    time.sleep(0.2)
assert found, "zero-count LPD job was not saved"
PY2'

check "oversized raw job is rejected" '"${PYTHON}" - "${RAW_PORT}" "${RN_PATH}/print/raw" <<PY2
import socket, sys, os, time
port, raw_dir = int(sys.argv[1]), sys.argv[2]
before = set(os.listdir(raw_dir))
s = socket.create_connection(("127.0.0.1", port), timeout=5)
s.sendall(b"X" * 1048600)
s.close()
time.sleep(0.5)
after = set(os.listdir(raw_dir)) - before
for name in after:
    data = open(os.path.join(raw_dir, name), "rb").read()
    assert b"XXXX" not in data[:20] or len(data) < 1048576
assert not any(len(open(os.path.join(raw_dir, n), "rb").read()) >= 1048576 for n in after)
PY2'

check "second daemon exits if Raw port is already taken" '
  cat > "${T}/busy.conf" <<EOF
BIND_ADDRESS=127.0.0.1
RAW_PORT=${RAW_PORT}
LPD_PORT=0
RAW_DIR=${RN_PATH}/print/raw
PDF_DIR=${RN_PATH}/print/pdf
FORWARD_TO_CUPS=0
CAPTURE_DEVICES=
EOF
  "${PYTHON}" "${RN_ROOT}/scripts/retronas-print-capture.py" --config "${T}/busy.conf" >"${T}/busy.log" 2>&1
  rc=$?
  [ "$rc" -ne 0 ] && grep -q "Failed to bind print listener" "${T}/busy.log"
'

kill "${DAEMON_PID}" 2>/dev/null
wait "${DAEMON_PID}" 2>/dev/null
DAEMON_PID=""

echo "== menu JSON and Ansible syntax"
check "config/menu/printing.json is valid JSON" '"${PYTHON}" -c "import json; d=json.load(open(\"${REPO}/config/menu/printing.json\")); assert d[\"menu\"][\"id\"]==\"printing\""'
check "config/menu/install.json opens printing as a dialog submenu" '"${PYTHON}" -c "import json; d=json.load(open(\"${REPO}/config/menu/install.json\")); item=next(i for i in d[\"menu\"][\"items\"] if i.get(\"id\")==\"printing\"); assert item[\"type\"]==\"dialog\" and item[\"command\"]==\"printing\""'
check "printing status menu waits for Enter" 'grep -q "\"args\": \"pause\"" "${REPO}/config/menu/printing.json" && grep -q "Press Enter to continue" "${RN_ROOT}/scripts/retronas-print-status.sh"'
check "playbook restarts retronas-print and keeps an existing CUPS default" 'grep -q "state: restarted" "${REPO}/ansible/install_printing.yml" && grep -q "no system default" "${REPO}/ansible/install_printing.yml"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  check "install_printing.yml passes ansible-playbook --syntax-check" \
    '"${ANSIBLE_PLAYBOOK}" --syntax-check "${REPO}/ansible/install_printing.yml" >/dev/null 2>&1'
else
  skip "ansible-playbook not installed"
fi

echo ""
echo "Summary: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
