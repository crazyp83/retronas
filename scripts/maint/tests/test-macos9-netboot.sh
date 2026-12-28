#!/bin/bash
#
# Maintainer test for Mac OS 9 NetBoot: renders templates, checks BOOTP/BSDP replies,
# dnsmasq drop-in syntax, TFTP transfers (classic and Open Firmware style, including
# the tftpd-hpa "Missing mode" cases), missing-image validation, YAML/ansible, menu JSON
# and shellcheck. No Apple ROM or disk image is required: the test uses stand-in files.
#
#   PYTHON=/path/to/python3 DNSMASQ_BIN=/usr/sbin/dnsmasq ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-macos9-netboot.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_macos9_netboot"
PB="${REPO}/ansible/install_macos9_netboot.yml"
PYTHON="${PYTHON:-python3}"
DNSMASQ_BIN="${DNSMASQ_BIN:-}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
[ -z "${DNSMASQ_BIN}" ] && [ -x /usr/sbin/dnsmasq ] && DNSMASQ_BIN=/usr/sbin/dnsmasq
[ -z "${DNSMASQ_BIN}" ] && [ -x /usr/sbin/dnsmasq-base ] && DNSMASQ_BIN=/usr/sbin/dnsmasq-base

T="$(mktemp -d)"
chmod 755 "${T}"
PIDS=""
HPA_PID=""
stop_test_tftpd() {
  # Kill only the in.tftpd started by this test (port 16970). Do not use
  # pkill -f with that string: the killer's own command line would match.
  local pid cmd
  for pid in $(pgrep -x in.tftpd || true); do
    cmd="$(tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null || true)"
    case "${cmd}" in
      *127.0.0.1:16970*)
        kill "${pid}" 2>/dev/null || sudo -n kill "${pid}" 2>/dev/null || true
        ;;
    esac
  done
  sleep 0.1
  for pid in $(pgrep -x in.tftpd || true); do
    cmd="$(tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null || true)"
    case "${cmd}" in
      *127.0.0.1:16970*)
        sudo -n kill -9 "${pid}" 2>/dev/null || kill -9 "${pid}" 2>/dev/null || true
        ;;
    esac
  done
}
cleanup() {
  for p in ${PIDS}; do
    kill "${p}" 2>/dev/null || true
    wait "${p}" 2>/dev/null || true
  done
  if [ -n "${HPA_PID}" ]; then
    kill "${HPA_PID}" 2>/dev/null || sudo -n kill "${HPA_PID}" 2>/dev/null || true
    stop_test_tftpd
  fi
  if [ -f "${T}/dnsmasq.pid" ]; then
    kill "$(cat "${T}/dnsmasq.pid")" 2>/dev/null || sudo -n kill "$(cat "${T}/dnsmasq.pid")" 2>/dev/null || true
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
RN_PATH="${T}/data/retronas"
NB="${RN_PATH}/apple/netboot"
mkdir -p "${RN_ROOT}/scripts" "${NB}/client" "${T}/etc" "${T}/state"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${NB}" <<'PY'
import sys, jinja2
src, dest, root, rpath, nb = sys.argv[1:6]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    macos9_netboot_dir=nb,
    macos9_server_ip="127.0.0.1",
    macos9_afp_share="MacOS9NB",
    macos9_afp_user="retronas",
    macos9_afp_pass="",
    macos9_machine_name="MacNC",
    macos9_bootp_start="127.0.0.10",
    macos9_bootp_end="127.0.0.20",
    macos9_image_proto="afp",
    macos9_nfs_root="",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for F in macos9-netboot.sh macos9-netboot-bootp.py macos9-netboot-tftp.py macos9-netboot.conf \
         retronas-macos9-bootp.service retronas-macos9-tftp.service drop-README.txt
do
  check "${F} renders" 'render "${TPL}/${F}.j2" "${T}/${F}"'
done
cp "${T}/macos9-netboot.sh" "${RN_ROOT}/scripts/"
cp "${T}/macos9-netboot-bootp.py" "${RN_ROOT}/scripts/"
cp "${T}/macos9-netboot-tftp.py" "${RN_ROOT}/scripts/"
chmod +x "${RN_ROOT}/scripts/"*
# point the helper at the temp tree
CONF="${T}/etc/macos9-netboot.conf"
sed -e "s|^NETBOOT_DIR=.*|NETBOOT_DIR=\"${NB}\"|" \
    -e "s|^TFTP_ROOT=.*|TFTP_ROOT=\"${RN_PATH}\"|" \
    -e "s|^SERVER_IP=.*|SERVER_IP=\"127.0.0.1\"|" \
    "${T}/macos9-netboot.conf" > "${CONF}"

echo "== scripts"
check "macos9-netboot.sh passes bash -n" 'bash -n "${T}/macos9-netboot.sh"'
check "bootp helper compiles" '"${PYTHON}" -m py_compile "${T}/macos9-netboot-bootp.py"'
check "tftp helper compiles" '"${PYTHON}" -m py_compile "${T}/macos9-netboot-tftp.py"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck macos9-netboot.sh" 'shellcheck -S warning "${T}/macos9-netboot.sh"'
  check "shellcheck test script" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "no unrendered jinja in helper" '! grep -q "{{" "${T}/macos9-netboot.sh" "${T}/macos9-netboot.conf"'
check "drop README tells the user to supply files" 'grep -q "Mac OS ROM" "${T}/drop-README.txt" && grep -qi "YOUR OWN" "${T}/drop-README.txt"'
check "units stay off until enabled" 'grep -q "ConditionPathExists=/var/lib/retronas/macos9-netboot/enabled" "${T}/retronas-macos9-bootp.service"'

echo "== missing-image validation"
export MACOS9_NETBOOT_CONF="${CONF}"
export MACOS9_STATE_DIR="${T}/state"
# rewrite helper paths that were rendered to /opt/retronas
# the rendered script looks for ROOT_SCRIPTS from retronas_root, which we set to the temp tree
OUT="$(MACOS9_NETBOOT_CONF="${CONF}" MACOS9_STATE_DIR="${T}/state" bash "${RN_ROOT}/scripts/macos9-netboot.sh" check 2>&1)" || true
check "check fails when images are missing" 'echo "${OUT}" | grep -q "MISSING"'
check "check names Mac OS ROM" 'echo "${OUT}" | grep -q "Mac OS ROM"'
check "check names NetBoot HD.img" 'echo "${OUT}" | grep -q "NetBoot HD.img"'
check "status stays exit 0 for the menu" 'MACOS9_NETBOOT_CONF="${CONF}" MACOS9_STATE_DIR="${T}/state" bash "${RN_ROOT}/scripts/macos9-netboot.sh" status >/dev/null'

echo "== prepare with stand-in files (not Apple ROMs)"
printf 'STANDIN-MAC-OS-ROM-DATA' > "${NB}/Mac OS ROM"
printf 'STANDIN-NETBOOT-HD' > "${NB}/NetBoot HD.img"
printf 'STANDIN-APPS-HD' > "${NB}/Applications HD.img"
MACOS9_NETBOOT_CONF="${CONF}" MACOS9_STATE_DIR="${T}/state" bash "${RN_ROOT}/scripts/macos9-netboot.sh" prepare >/dev/null
check "prepare creates MacROM from Mac OS ROM" '[ -e "${NB}/MacROM" ]'
check "prepare does not invent extra Apple files" '[ ! -e "${NB}/Mac OS ROM.img" ]'
OUT="$(MACOS9_NETBOOT_CONF="${CONF}" MACOS9_STATE_DIR="${T}/state" bash "${RN_ROOT}/scripts/macos9-netboot.sh" check 2>&1)" || true
check "required files now report ok" 'echo "${OUT}" | grep -q "ok      Mac OS ROM" && echo "${OUT}" | grep -q "ok      boot image"'
check "advertise stays disabled after prepare" 'echo "${OUT}" | grep -q "advertise:  disabled"'

echo "== menu argument handling"
# script_runner.sh invokes: bash script <args> <args again>
# so the helper sees "status status pause", "enable enable pause", ...
menu_env() {
  MACOS9_NETBOOT_CONF="${CONF}" MACOS9_STATE_DIR="${T}/state" \
    MACOS9_SKIP_SYSTEMD=1 \
    DNSMASQ_DROPIN_PXE="${T}/dnsmasq.d/retronas-macos9-netboot.conf" \
    DNSMASQ_DROPIN_RETRO="${T}/dnsmasq.d/retro/macos9-netboot.conf" \
    TFTPD_DROPIN="${T}/tftpd-hpa.service.d/retronas-macos9-netboot.conf" \
    "$@"
}
mkdir -p "${T}/dnsmasq.d" "${T}/dnsmasq.d/retro" "${T}/tftpd-hpa.service.d"
OUT="$(printf '\n' | menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "Mac OS 9 NetBoot status"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" prepare prepare pause 2>&1)" || true
check "prepare prepare pause runs prepare" 'echo "${OUT}" | grep -q "Drop folder ready"'
check "prepare prepare pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" enable enable pause 2>&1)" || true
check "enable enable pause runs enable" 'echo "${OUT}" | grep -q "Mac OS 9 NetBoot enabled"'
check "enable enable pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | menu_env bash "${RN_ROOT}/scripts/macos9-netboot.sh" disable disable pause 2>&1)" || true
check "disable disable pause runs disable" 'echo "${OUT}" | grep -q "Mac OS 9 NetBoot disabled"'
check "disable disable pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
# leave advertise off for the later service checks
rm -f "${T}/state/enabled" "${T}/dnsmasq.d/retronas-macos9-netboot.conf" "${T}/dnsmasq.d/retro/macos9-netboot.conf"

echo "== dnsmasq drop-in"
"${PYTHON}" "${T}/macos9-netboot-bootp.py" --config "${CONF}" --server-ip 127.0.0.1 --print-dnsmasq > "${T}/dnsmasq.conf"
check "drop-in matches Apple MacNC" 'grep -q "dhcp-match=set:macnc,221,Apple MacNC" "${T}/dnsmasq.conf"'
check "drop-in matches BSDP vendor class" 'grep -q "dhcp-vendorclass=set:bsdp,AAPLBSDPC" "${T}/dnsmasq.conf"'
check "drop-in advertises MacROM" 'grep -q "dhcp-boot=tag:macnc,apple/netboot/MacROM" "${T}/dnsmasq.conf"'
check "drop-in sends AFP image option 234" 'grep -q "dhcp-option-force=tag:macnc,234," "${T}/dnsmasq.conf"'
check "drop-in does not set an untagged DHCP pool" '! grep -E "^dhcp-range=([^t]|$)" "${T}/dnsmasq.conf"'
check "drop-in gives MacNC a tagged BOOTP range" 'grep -q "^dhcp-range=tag:macnc," "${T}/dnsmasq.conf"'
check "drop-in enables bootp-dynamic for MacNC only" 'grep -q "^bootp-dynamic=tag:macnc$" "${T}/dnsmasq.conf"'
check "drop-in does not enable dnsmasq TFTP" '! grep -q "enable-tftp" "${T}/dnsmasq.conf"'
check "drop-in does not rewrite PXE port=0" '! grep -q "^port=0" "${T}/dnsmasq.conf"'
check "drop-in does not use the invalid enable-bootp option" '! grep -q "enable-bootp" "${T}/dnsmasq.conf"'
check "drop-in matches BSDP LIST" 'grep -q "^dhcp-match=set:bsdp-list,43,01:01:01$" "${T}/dnsmasq.conf"'
check "drop-in matches BSDP SELECT" 'grep -q "^dhcp-match=set:bsdp-select,43,01:01:02$" "${T}/dnsmasq.conf"'
check "drop-in LIST reply uses BSDP type 1" 'grep -q "dhcp-option-force=tag:bsdp,tag:bsdp-list,43,01:01:01" "${T}/dnsmasq.conf"'
check "drop-in SELECT reply uses BSDP type 2" 'grep -q "dhcp-option-force=tag:bsdp,tag:bsdp-select,43,01:01:02" "${T}/dnsmasq.conf"'
check "drop-in SELECT reply sends the boot file" 'grep -q "^dhcp-boot=tag:bsdp,tag:bsdp-select,apple/netboot/MacROM" "${T}/dnsmasq.conf"'
check "drop-in SELECT reply sends the AFP root path" 'grep -q "dhcp-option-force=tag:bsdp,tag:bsdp-select,17,afp://" "${T}/dnsmasq.conf"'
check "drop-in does not send the BSDP boot file on LIST" '! grep -q "^dhcp-boot=tag:bsdp,apple/netboot/MacROM" "${T}/dnsmasq.conf"'
if [ -n "${DNSMASQ_BIN}" ] && [ -x "${DNSMASQ_BIN}" ]
then
  # dnsmasq --test still wants a usable conf; add port=0 so it does not need DNS privileges
  { echo "port=0"; cat "${T}/dnsmasq.conf"; } > "${T}/dnsmasq-test.conf"
  check "dnsmasq --test accepts the Mac NetBoot drop-in" '"${DNSMASQ_BIN}" --test -C "${T}/dnsmasq-test.conf" 2>&1 | grep -q "syntax check OK"'
  # PXE proxyDHCP config plus the drop-in must still parse, and the proxy line must stay
  {
    echo "port=0"
    echo "dhcp-range=192.168.1.0,proxy"
    echo "pxe-service=x86PC,\"RetroNAS PXE\",pxe/pxelinux.0"
    cat "${T}/dnsmasq.conf"
  } > "${T}/dnsmasq-pxe.conf"
  check "dnsmasq --test accepts PXE proxyDHCP plus the Mac drop-in" \
    '"${DNSMASQ_BIN}" --test -C "${T}/dnsmasq-pxe.conf" 2>&1 | grep -q "syntax check OK"'
  check "combined PXE config still has the proxy range" 'grep -q "^dhcp-range=192.168.1.0,proxy$" "${T}/dnsmasq-pxe.conf"'
else
  skip "dnsmasq --test (dnsmasq not found)"
fi

echo "== dnsmasq BSDP LIST and SELECT replies"
if [ -n "${DNSMASQ_BIN}" ] && [ -x "${DNSMASQ_BIN}" ]
then
  {
    echo "port=0"
    echo "interface=lo"
    echo "bind-interfaces"
    echo "dhcp-alternate-port=1067,1068"
    echo "dhcp-range=127.0.0.10,127.0.0.20,255.255.255.0,12h"
    echo "dhcp-authoritative"
    echo "no-ping"
    cat "${T}/dnsmasq.conf"
  } > "${T}/dnsmasq-live.conf"
  DNSMASQ_LIVE_PID=""
  if [ "$(id -u)" -eq 0 ]; then
    "${DNSMASQ_BIN}" -d -C "${T}/dnsmasq-live.conf" --pid-file="${T}/dnsmasq.pid" \
      --dhcp-leasefile="${T}/dnsmasq.leases" --log-facility="${T}/dnsmasq.log" >/dev/null 2>&1 &
    DNSMASQ_LIVE_PID=$!
  elif sudo -n true 2>/dev/null; then
    sudo -n "${DNSMASQ_BIN}" -d -C "${T}/dnsmasq-live.conf" --pid-file="${T}/dnsmasq.pid" \
      --dhcp-leasefile="${T}/dnsmasq.leases" --log-facility="${T}/dnsmasq.log" >/dev/null 2>&1 &
    DNSMASQ_LIVE_PID=$!
  fi
  if [ -z "${DNSMASQ_LIVE_PID}" ]; then
    skip "dnsmasq BSDP live replies (need permission to start dnsmasq)"
  else
    PIDS="${PIDS} ${DNSMASQ_LIVE_PID}"
    sleep 0.4
    "${PYTHON}" - "${T}" <<'PY'
import socket, sys, os
out = sys.argv[1]
MAGIC = b"\x63\x82\x53\x63"

def opt(code, payload):
    return bytes([code, len(payload)]) + payload

def pkt(options, xid, ci=b"\x00\x00\x00\x00"):
    p = bytearray(236)
    p[0] = 1
    p[1] = 1
    p[2] = 6
    p[4:8] = xid
    p[10:12] = b"\x80\x00"
    p[12:16] = ci
    p[28:34] = b"\x00\x05\x02\xaa\xbb\xcc"
    raw = bytes(p) + MAGIC + options + b"\xff"
    if len(raw) < 300:
        raw += b"\x00" * (300 - len(raw))
    return raw

def find_opt(data, code):
    i = 240
    while i < len(data):
        c = data[i]
        if c == 255:
            break
        if c == 0:
            i += 1
            continue
        ln = data[i + 1]
        if c == code:
            return data[i + 2:i + 2 + ln]
        i += 2 + ln
    return b""

def xfer(options, xid, ci=b"\x00\x00\x00\x00"):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    s.settimeout(2)
    s.bind(("0.0.0.0", 1068))
    s.sendto(pkt(options, xid, ci), ("127.0.0.1", 1067))
    data, _ = s.recvfrom(2048)
    s.close()
    return data

listed = xfer(opt(53, b"\x01") + opt(60, b"AAPLBSDPC/ppc") + opt(43, opt(1, b"\x01") + opt(2, b"\x01\x01")), b"\x11\x11\x11\x11")
open(os.path.join(out, "dnsmasq-bsdp-list.bin"), "wb").write(listed)
yi = listed[16:20]
selected = xfer(
    opt(53, b"\x03") + opt(54, b"\x7f\x00\x00\x01") + opt(50, yi) + opt(60, b"AAPLBSDPC/ppc")
    + opt(43, opt(1, b"\x02") + opt(2, b"\x01\x01") + opt(8, b"\x01\x00\x00\x01")),
    b"\x22\x22\x22\x22",
)
open(os.path.join(out, "dnsmasq-bsdp-select.bin"), "wb").write(selected)
open(os.path.join(out, "dnsmasq-bsdp-list.opt43"), "wb").write(find_opt(listed, 43))
open(os.path.join(out, "dnsmasq-bsdp-select.opt43"), "wb").write(find_opt(selected, 43))
PY
    check "dnsmasq BSDP LIST reply is type 1" '"${PYTHON}" -c "d=open(\"${T}/dnsmasq-bsdp-list.opt43\",\"rb\").read(); raise SystemExit(0 if d[:3]==b\"\\x01\\x01\\x01\" else 1)"'
    check "dnsmasq BSDP SELECT reply is type 2" '"${PYTHON}" -c "d=open(\"${T}/dnsmasq-bsdp-select.opt43\",\"rb\").read(); raise SystemExit(0 if d[:3]==b\"\\x01\\x01\\x02\" else 1)"'
    check "dnsmasq BSDP SELECT reply advertises MacROM" '"${PYTHON}" -c "d=open(\"${T}/dnsmasq-bsdp-select.bin\",\"rb\").read(); raise SystemExit(0 if b\"apple/netboot/MacROM\" in d[108:236] else 1)"'
    # stop the test dnsmasq; it may be running as root
    if [ -f "${T}/dnsmasq.pid" ]; then
      kill "$(cat "${T}/dnsmasq.pid")" 2>/dev/null || sudo -n kill "$(cat "${T}/dnsmasq.pid")" 2>/dev/null || true
    fi
    kill "${DNSMASQ_LIVE_PID}" 2>/dev/null || sudo -n kill "${DNSMASQ_LIVE_PID}" 2>/dev/null || true
  fi
else
  skip "dnsmasq BSDP live replies (dnsmasq not found)"
fi

echo "== BOOTP / BSDP replies"
BOOTP_PORT=16767
"${PYTHON}" "${T}/macos9-netboot-bootp.py" --config "${CONF}" --server-ip 127.0.0.1 --bind 127.0.0.1 --port "${BOOTP_PORT}" \
  >"${T}/bootp.log" 2>&1 &
PIDS="${PIDS} $!"
sleep 0.3
"${PYTHON}" - "${BOOTP_PORT}" "${T}/bootp-macnc.bin" "${T}/bootp-bsdp.bin" "${T}/bootp-other.bin" <<'PY'
import socket, struct, sys
port = int(sys.argv[1])
MAGIC = b"\x63\x82\x53\x63"

def bootp(options):
    # Fixed BOOTP header is 236 bytes; magic cookie is at offset 236.
    pkt = bytearray(236)
    pkt[0] = 1
    pkt[1] = 1
    pkt[2] = 6
    pkt[4:8] = b"\x12\x34\x56\x78"
    pkt[28:34] = b"\x00\x05\x02\xaa\xbb\xcc"
    pkt[10:12] = b"\x80\x00"
    raw = bytes(pkt) + MAGIC + options + b"\xff"
    if len(raw) < 300:
        raw += b"\x00" * (300 - len(raw))
    return raw

def send(payload):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(2)
    s.bind(("127.0.0.1", 0))
    s.sendto(payload, ("127.0.0.1", port))
    data, _ = s.recvfrom(2048)
    s.close()
    return data

def opt(code, payload):
    return bytes([code, len(payload)]) + payload

macnc = send(bootp(opt(221, b"Apple MacNC") + opt(57, b"\x02\x40")))
open(sys.argv[2], "wb").write(macnc)
bsdp_opts = opt(60, b"AAPLBSDPC/ppc") + opt(43, opt(1, b"\x01"))
bsdp = send(bootp(bsdp_opts))
open(sys.argv[3], "wb").write(bsdp)
bsdp_select_opts = opt(60, b"AAPLBSDPC/ppc") + opt(43, opt(1, b"\x02") + opt(8, b"\x01\x00\x00\x01"))
bsdp_select = send(bootp(bsdp_select_opts))
open(sys.argv[3] + ".select", "wb").write(bsdp_select)
# ordinary DHCP discover must be ignored (no reply)
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(0.4)
s.bind(("127.0.0.1", 0))
s.sendto(bootp(opt(53, b"\x01")), ("127.0.0.1", port))
try:
    other = s.recvfrom(2048)[0]
except socket.timeout:
    other = b""
s.close()
open(sys.argv[4], "wb").write(other)
PY
check "MacNC BOOTP reply is a BOOTREPLY" '"${PYTHON}" -c "import sys; d=open(sys.argv[1],\"rb\").read(); sys.exit(0 if d and d[0]==2 else 1)" "${T}/bootp-macnc.bin"'
check "MacNC reply magic cookie is at offset 236" '"${PYTHON}" -c "import sys; d=open(sys.argv[1],\"rb\").read(); sys.exit(0 if len(d)>=300 and d[236:240]==b\"\\x63\\x82\\x53\\x63\" else 1)" "${T}/bootp-macnc.bin"'
check "MacNC reply advertises apple/netboot/MacROM" '"${PYTHON}" -c "import sys; d=open(sys.argv[1],\"rb\").read(); sys.exit(0 if b\"apple/netboot/MacROM\" in d[108:236] else 1)" "${T}/bootp-macnc.bin"'
check "MacNC reply contains AFP image option 234" '"${PYTHON}" -c "
import sys
d=open(sys.argv[1],\"rb\").read()
# walk options after magic at 236
i=236
assert d[i:i+4]==b\"\\x63\\x82\\x53\\x63\"
i=240
codes=[]
while i < len(d):
    c=d[i]
    if c==255: break
    if c==0:
        i+=1; continue
    codes.append(c)
    i += 2+d[i+1]
# required order starts with 1,234,235,237,238
sys.exit(0 if codes[:5]==[1,234,235,237,238] else 1)
" "${T}/bootp-macnc.bin"'
check "BSDP reply carries AAPLBSDPC and option 43" '"${PYTHON}" -c "
import sys
d=open(sys.argv[1],\"rb\").read()
sys.exit(0 if b\"AAPLBSDPC\" in d and b\"Mac OS 9\" in d else 1)
" "${T}/bootp-bsdp.bin"'
check "BSDP LIST reply uses message type 1" '"${PYTHON}" -c "
import sys
d=open(sys.argv[1],\"rb\").read()
sys.exit(0 if b\"\\x01\\x01\\x01\" in d else 1)
" "${T}/bootp-bsdp.bin"'
check "BSDP SELECT reply uses message type 2 and the boot file" '"${PYTHON}" -c "
import sys
d=open(sys.argv[1],\"rb\").read()
sys.exit(0 if b\"\\x01\\x01\\x02\" in d and b\"apple/netboot/MacROM\" in d[108:236] and b\"afp://\" in d else 1)
" "${T}/bootp-bsdp.bin.select"'
check "ordinary DHCP discover is ignored" '[ ! -s "${T}/bootp-other.bin" ]'

echo "== TFTP: Open Firmware helper"
TFTP_PORT=16969
"${PYTHON}" "${T}/macos9-netboot-tftp.py" --root "${RN_PATH}" --default-name apple/netboot/MacROM \
  --bind 127.0.0.1 --port "${TFTP_PORT}" >"${T}/tftp.log" 2>&1 &
PIDS="${PIDS} $!"
sleep 0.3
"${PYTHON}" - "${TFTP_PORT}" "${T}" <<'PY'
import socket, sys, os
port = int(sys.argv[1])
out = sys.argv[2]

def rrq(payload, timeout=2.0):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    s.bind(("127.0.0.1", 0))
    s.sendto(payload, ("127.0.0.1", port))
    data, addr = s.recvfrom(2048)
    # finish a DATA transfer
    if data[:2] == b"\x00\x03":
        s.sendto(b"\x00\x04" + data[2:4], addr)
        body = data[4:]
        while len(data) == 516:
            data, addr = s.recvfrom(2048)
            if data[:2] != b"\x00\x03":
                break
            body += data[4:]
            s.sendto(b"\x00\x04" + data[2:4], addr)
            if len(data) < 516:
                break
        s.close()
        return ("DATA", body)
    if data[:2] == b"\x00\x05":
        s.close()
        return ("ERR", data[4:].split(b"\x00",1)[0])
    if data[:2] == b"\x00\x06":
        s.close()
        return ("OACK", data[2:])
    s.close()
    return ("UNK", data)

def save(name, result):
    kind, val = result
    open(os.path.join(out, name), "wb").write(kind.encode() + b"\n" + (val if isinstance(val, bytes) else val.encode()))

save("tftp-classic", rrq(b"\x00\x01apple/netboot/MacROM\x00octet\x00"))
save("tftp-space", rrq(b"\x00\x01apple/netboot/Mac OS ROM\x00octet\x00"))
save("tftp-nomode", rrq(b"\x00\x01apple/netboot/MacROM\x00"))
save("tftp-empty", rrq(b"\x00\x01\x00octet\x00"))
save("tftp-ofopts", rrq(b"\x00\x01apple/netboot/MacROM\x00octet\x00blksize\x00512\x00tsize\x000\x00"))
save("tftp-missing", rrq(b"\x00\x01apple/netboot/no-such-file\x00octet\x00"))
PY
check "helper serves classic RRQ MacROM" 'grep -q "^DATA" "${T}/tftp-classic" && grep -q "STANDIN-MAC-OS-ROM-DATA" "${T}/tftp-classic"'
check "helper serves Mac OS ROM with spaces" 'grep -q "^DATA" "${T}/tftp-space" && grep -q "STANDIN-MAC-OS-ROM-DATA" "${T}/tftp-space"'
check "helper accepts missing mode (Open Firmware quirk)" 'grep -q "^DATA" "${T}/tftp-nomode"'
check "helper maps empty filename to MacROM" 'grep -q "^DATA" "${T}/tftp-empty" && grep -q "STANDIN-MAC-OS-ROM-DATA" "${T}/tftp-empty"'
check "helper answers OF option RRQ with DATA, not OACK" 'grep -q "^DATA" "${T}/tftp-ofopts"'
check "helper reports missing file" 'grep -q "^ERR" "${T}/tftp-missing"'

echo "== TFTP: tftpd-hpa Missing mode root cause"
if [ -x /usr/sbin/in.tftpd ]
then
  HPA_PORT=16970
  # in.tftpd drops privileges / chroots; as a normal user it binds but never answers.
  # RetroNAS runs it as root. Use sudo when the test is not already root.
  if [ "$(id -u)" -eq 0 ]; then
    /usr/sbin/in.tftpd --foreground --secure --address 127.0.0.1:${HPA_PORT} "${RN_PATH}" >"${T}/hpa.log" 2>&1 &
    HPA_PID=$!
  elif sudo -n true 2>/dev/null; then
    # The test user opens the log; sudo only starts in.tftpd.
    # shellcheck disable=SC2024
    sudo -n /usr/sbin/in.tftpd --foreground --secure --address 127.0.0.1:${HPA_PORT} "${RN_PATH}" >"${T}/hpa.log" 2>&1 &
    HPA_PID=$!
  else
    HPA_PID=""
  fi
  if [ -z "${HPA_PID}" ]; then
    skip "tftpd-hpa live checks (need root to run in.tftpd)"
  else
  sleep 0.4
  "${PYTHON}" - "${HPA_PORT}" "${T}" <<'PY'
import socket, sys, os
port = int(sys.argv[1]); out = sys.argv[2]

def rrq(payload):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(2)
    s.bind(("127.0.0.1", 0))
    s.sendto(payload, ("127.0.0.1", port))
    data, addr = s.recvfrom(2048)
    s.close()
    return data

def save(name, data):
    open(os.path.join(out, name), "wb").write(data)

save("hpa-classic", rrq(b"\x00\x01apple/netboot/MacROM\x00octet\x00"))
save("hpa-space", rrq(b"\x00\x01apple/netboot/Mac OS ROM\x00octet\x00"))
save("hpa-nomode", rrq(b"\x00\x01apple/netboot/MacROM\x00"))
save("hpa-empty", rrq(b"\x00\x01\x00octet\x00"))
save("hpa-opts", rrq(b"\x00\x01apple/netboot/MacROM\x00octet\x00blksize\x00512\x00tsize\x000\x00"))
PY
  check "tftpd-hpa serves classic MacROM RRQ" '"${PYTHON}" -c "d=open(\"${T}/hpa-classic\",\"rb\").read(); raise SystemExit(0 if d[:2]==b\"\\x00\\x03\" and b\"STANDIN\" in d else 1)"'
  check "tftpd-hpa serves Mac OS ROM with spaces" '"${PYTHON}" -c "d=open(\"${T}/hpa-space\",\"rb\").read(); raise SystemExit(0 if d[:2]==b\"\\x00\\x03\" else 1)"'
  check "tftpd-hpa NAKs missing mode" '"${PYTHON}" -c "d=open(\"${T}/hpa-nomode\",\"rb\").read(); raise SystemExit(0 if d[:2]==b\"\\x00\\x05\" and b\"Missing mode\" in d else 1)"'
  check "tftpd-hpa NAKs empty filename as Missing mode" '"${PYTHON}" -c "d=open(\"${T}/hpa-empty\",\"rb\").read(); raise SystemExit(0 if d[:2]==b\"\\x00\\x05\" and b\"Missing mode\" in d else 1)"'
  check "tftpd-hpa OACK on blksize/tsize (OF may reject this)" '"${PYTHON}" -c "d=open(\"${T}/hpa-opts\",\"rb\").read(); raise SystemExit(0 if d[:2]==b\"\\x00\\x06\" else 1)"'
  fi
else
  skip "in.tftpd not installed"
fi

echo "== playbook, menu, files"
check "macos9_netboot.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/macos9_netboot.json"'
check "install.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/macos9_netboot.json"))["menu"]
assert menu["id"] == "macos9_netboot"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Check"]["command"] == "macos9-netboot" and scripts["Check"]["args"].startswith("status")
assert scripts["Enable"]["args"].startswith("enable")
assert scripts["Disable"]["args"].startswith("disable")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
e = [i for i in install if i.get("command") == "macos9_netboot"]
assert len(e) == 1 and e[0]["index"] == "104" and e[0]["type"] == "dialog"
# templates listed in the playbook exist
import yaml
play = [p for p in yaml.safe_load(open(repo + "/ansible/install_macos9_netboot.yml")) if isinstance(p, dict) and "vars" in p][0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_macos9_netboot")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert "drop-README.txt" in have
# no Apple binaries in the tree
for root, dirs, files in os.walk(repo):
    if ".git" in root.split(os.sep):
        continue
    for fn in files:
        if fn in ("Mac OS ROM", "NetBoot HD.img", "Applications HD.img"):
            raise SystemExit("copyrighted Apple file present: " + fn)
print("menu+playbook ok")
PY
check "menu JSON, install index 104, templates, no Apple images in git" '[ $? -eq 0 ]'
check "README documents Missing mode root cause" 'grep -q "Missing mode" "${REPO}/README.md" && grep -q "empty filename" "${REPO}/README.md"'
check "defaults mention macos9" 'grep -q "retronas_macos9_afp_share" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook imports tftpd-hpa and stays off by default" 'grep -q "install_tftpd-hpa.yml" "${PB}" && grep -q "disabled" "${PB}"'
"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_macos9_netboot.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
else
  skip "YAML check (python yaml missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  # syntax-check include_vars retronas_vars.yml; provide a stub next to the playbook if missing
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_macos9_netboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_macos9_netboot.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "MACOS9 NETBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
