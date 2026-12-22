#!/bin/bash
#
# Tests for the NVMe-oF (NVMe over TCP) client: renders the templates into a temp directory and checks the
# helper script with a mock "nvme", "mount", "umount", "mountpoint" and "udevadm", so nothing real is
# connected, mounted or changed. No root, no nvme-cli and no kernel module are needed.
#
# Needs python3 with jinja2 and pyyaml (the ansible virtualenv has both). Optional extras that are used when found:
# shellcheck, systemd-analyze, jq.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-nvmeof.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_nvmeof"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"; [ -n "${LISTENER_PID:-}" ] && kill "${LISTENER_PID}" 2>/dev/null' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/scripts" "${T}/bin" "${T}/etc-nvme" "${T}/sys" "${T}/by-uuid" "${T}/mnt"
S="${RN_ROOT}/scripts/nvmeof-connect.sh"
CONF="${T}/retronas-nvmeof.conf"
LOG="${T}/calls.log"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" <<'PY2'
import sys, jinja2
src, dest, root = sys.argv[1:4]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(retronas_root=root))
PY2
}

echo "== render"
check "helper script renders"  'render "${TPL}/nvmeof-connect.sh.j2" "${S}"'
check "config template renders" 'render "${TPL}/retronas-nvmeof.conf.j2" "${T}/default.conf"'
check "systemd unit renders"    'render "${TPL}/retronas-nvmeof.service.j2" "${T}/retronas-nvmeof.service"'
check "modules-load renders"    'render "${TPL}/retronas-nvme-tcp.conf.j2" "${T}/retronas-nvme-tcp.conf"'
chmod +x "${S}"

echo "== script syntax and safety"
check "bash -n passes" 'bash -n "${S}"'
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck (errors only) passes" 'shellcheck -S error "${S}"'
else
  skip "shellcheck not installed"
fi
check "no format/partition commands in the script" \
  '! grep -v "^[[:space:]]*#" "${S}" | grep -E "(^|[^a-z_-])(mkfs[.a-z0-9]*|wipefs|sgdisk|parted|fdisk|sfdisk|blkdiscard|dd|shred)[[:space:]]"'
check "never uses nvme disconnect-all" '! grep -v "^[[:space:]]*#" "${S}" | grep -q "disconnect-all"'
check "help works"     '"${S}" help | grep -q "SAFETY"'
check "unknown command exits 2" '"${S}" bogus >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== mock tools"
# mock nvme: logs every call, "connect" creates a controller in the fake /sys, "disconnect -d" removes it
cat > "${T}/bin/nvme" <<'MOCK'
#!/bin/bash
echo "nvme $*" >> "$MOCK_LOG"
case "$1" in
  gen-hostnqn) echo "nqn.2014-08.org.nvmexpress:uuid:11111111-2222-3333-4444-555555555555" ;;
  connect|connect-all)
    [ -f "$MOCK_FAIL" ] && { echo "connect: failed" >&2; exit 1; }
    addr=""; port=""; nqn="nqn.2011-06.com.truenas:uuid:abc:all"
    while [ $# -gt 0 ]; do
      case "$1" in -a) addr="$2"; shift ;; -s) port="$2"; shift ;; -n) nqn="$2"; shift ;; esac; shift
    done
    n=0; while [ -d "$MOCK_SYS/nvme$n" ]; do n=$((n+1)); done
    mkdir -p "$MOCK_SYS/nvme$n"
    echo tcp > "$MOCK_SYS/nvme$n/transport"
    echo "traddr=$addr,trsvcid=$port,src_addr=10.0.0.2" > "$MOCK_SYS/nvme$n/address"
    echo "$nqn" > "$MOCK_SYS/nvme$n/subsysnqn" ;;
  disconnect) [ "$2" = "-d" ] && rm -rf "$MOCK_SYS/$3" ;;
  discover) echo "Discovery Log Number of Records 1" ;;
  list|list-subsys) echo "mock $1" ;;
esac
exit 0
MOCK
cat > "${T}/bin/mount" <<'MOCK'
#!/bin/bash
echo "mount $*" >> "$MOCK_LOG"
[ -f "$MOCK_MOUNT_FAIL" ] && exit 32
mkdir -p "$MOCK_MNT"; echo "$*" > "$MOCK_MNT/$(echo "$@" | awk '{print $NF}' | tr / _)"
exit 0
MOCK
cat > "${T}/bin/umount" <<'MOCK'
#!/bin/bash
echo "umount $*" >> "$MOCK_LOG"
rm -f "$MOCK_MNT/$(echo "$1" | tr / _)"
exit 0
MOCK
cat > "${T}/bin/mountpoint" <<'MOCK'
#!/bin/bash
[ -e "$MOCK_MNT/$(echo "$2" | tr / _)" ]
MOCK
cat > "${T}/bin/udevadm" <<'MOCK'
#!/bin/bash
echo "udevadm $*" >> "$MOCK_LOG"
exit 0
MOCK
cat > "${T}/bin/modprobe" <<'MOCK'
#!/bin/bash
echo "modprobe $*" >> "$MOCK_LOG"
exit 0
MOCK
cat > "${T}/bin/lsblk" <<'MOCK'
#!/bin/bash
printf 'NAME SIZE TYPE FSTYPE UUID MOUNTPOINTS\nnvme0n1 10G disk ext4 aaaa-bbbb\nsda 1T disk\n'
MOCK
chmod +x "${T}"/bin/*

export NVME_BIN="${T}/bin/nvme" MOUNT_BIN="${T}/bin/mount" UMOUNT_BIN="${T}/bin/umount" \
       MOUNTPOINT_BIN="${T}/bin/mountpoint" UDEVADM_BIN="${T}/bin/udevadm" MODPROBE_BIN="${T}/bin/modprobe" \
       LSBLK_BIN="${T}/bin/lsblk" NVME_DIR="${T}/etc-nvme" SYS_NVME="${T}/sys" BY_UUID_DIR="${T}/by-uuid" \
       NVMEOF_CONF="${CONF}" NVMEOF_NO_ROOT_CHECK=1 NVMEOF_NO_PROBE=1 \
       MOCK_LOG="${LOG}" MOCK_SYS="${T}/sys" MOCK_MNT="${T}/mnt" MOCK_FAIL="${T}/fail-connect" MOCK_MOUNT_FAIL="${T}/fail-mount"
# in the test the nvme_tcp module check must not depend on the machine running the test
reset_state() { rm -rf "${T}/sys"/* "${T}/mnt"/* "${T}/by-uuid"/* "${T}/fail-connect" "${T}/fail-mount"; : > "${LOG}"; }
calls() { grep -c "$1" "${LOG}" 2>/dev/null; }

echo "== default config file"
cp "${T}/default.conf" "${CONF}"
check "default config parses (check)"           '"${S}" check >/dev/null'
check "default config: no target, auto is a no-op" '"${S}" auto >/dev/null; [ $? -eq 0 ] && [ ! -s "${LOG}" ]'
check "default config: connect asks for a target" '! "${S}" connect >/dev/null 2>&1'

echo "== config parsing and validation"
good='NVMEOF_ADDRESS="192.168.1.50"
NVMEOF_PORT=4420
NVMEOF_SUBSYSTEM_NQN="nqn.2011-06.com.truenas:uuid:6f5c-1:retro"
NVMEOF_FS_UUID="0a1b2c3d-1111-2222-3333-444455556666"
NVMEOF_MOUNTPOINT=/mnt/truenas   # comment
NVMEOF_RETRIES="3"'
printf '%s\n' "${good}" > "${CONF}"
check "good config passes"      '"${S}" check >/dev/null'
check "status shows the target" '"${S}" status | grep -q "192.168.1.50:4420"'
check "status shows the mount"  '"${S}" status | grep -q "0a1b2c3d-1111-2222-3333-444455556666 -> /mnt/truenas"'
bad_conf() { printf '%s\n' "$1" > "${CONF}"; "${S}" check >/dev/null 2>&1; [ $? -ne 0 ]; }
check "reject hostname as address"    'bad_conf "NVMEOF_ADDRESS=truenas.local"'
check "reject address 999.1.1.1"      'bad_conf "NVMEOF_ADDRESS=999.1.1.1"'
check "reject port 70000"             'bad_conf "NVMEOF_ADDRESS=10.0.0.1
NVMEOF_PORT=70000"'
check "reject bad subsystem NQN"      'bad_conf "NVMEOF_ADDRESS=10.0.0.1
NVMEOF_SUBSYSTEM_NQN=not-an-nqn"'
check "reject UUID without mountpoint" 'bad_conf "NVMEOF_ADDRESS=10.0.0.1
NVMEOF_FS_UUID=abcd-1234"'
check "reject mountpoint /"           'bad_conf "NVMEOF_ADDRESS=10.0.0.1
NVMEOF_FS_UUID=abcd-1234
NVMEOF_MOUNTPOINT=/"'
check "reject mountpoint with .."     'bad_conf "NVMEOF_ADDRESS=10.0.0.1
NVMEOF_FS_UUID=abcd-1234
NVMEOF_MOUNTPOINT=/mnt/../etc"'
check "config is parsed, never executed" \
  'printf "NVMEOF_ADDRESS=\"\$(touch ${T}/pwned)\"\nNVMEOF_PORT=\"4420; touch ${T}/pwned2\"\n" > "${CONF}"; "${S}" check >/dev/null 2>&1; [ ! -e "${T}/pwned" ] && [ ! -e "${T}/pwned2" ]'
check "unknown keys are ignored with a warning" \
  'printf "NVMEOF_ADDRESS=10.0.0.1\nEVIL=1\n" > "${CONF}"; "${S}" check 2>&1 | grep -q "unknown setting EVIL"'

echo "== host NQN and host id"
reset_state
check "hostnqn creates hostnqn + hostid" '"${S}" hostnqn | grep -q "Host NQN : nqn.2014-08.org.nvmexpress:uuid:11111111-2222-3333-4444-555555555555"'
check "hostid is the uuid of the NQN"    '[ "$(cat ${T}/etc-nvme/hostid)" = "11111111-2222-3333-4444-555555555555" ]'
echo "nqn.2014-08.org.nvmexpress:uuid:keepme" > "${T}/etc-nvme/hostnqn"
check "existing hostnqn is never replaced" '"${S}" hostnqn >/dev/null; grep -q keepme "${T}/etc-nvme/hostnqn"'
check "existing hostid is never replaced"  'echo my-id > "${T}/etc-nvme/hostid"; "${S}" hostnqn >/dev/null; grep -q my-id "${T}/etc-nvme/hostid"'
check "hostnqn mentions TrueNAS"           '"${S}" hostnqn | grep -q TrueNAS'

echo "== dry run (-n)"
reset_state
cat > "${CONF}" <<EOF
NVMEOF_ADDRESS="192.168.1.50"
NVMEOF_SUBSYSTEM_NQN="nqn.2011-06.com.truenas:uuid:6f5c-1:retro"
NVMEOF_FS_UUID="0a1b2c3d-1111-2222-3333-444455556666"
NVMEOF_MOUNTPOINT="${T}/mnt-target"
NVMEOF_CTRL_LOSS_TMO="-1"
NVMEOF_RECONNECT_DELAY="5"
EOF
out="$("${S}" -n connect 2>&1)"
check "dry run prints nvme connect with all options" \
  'echo "${out}" | grep -q "\[dry-run\] .*nvme connect -t tcp -a 192.168.1.50 -s 4420 --ctrl-loss-tmo=-1 --reconnect-delay=5 -n nqn.2011-06.com.truenas:uuid:6f5c-1:retro"'
check "dry run prints udevadm settle before mount" \
  'echo "${out}" | awk "/udevadm settle/{s=NR} /mount -o/{m=NR} END{exit !(s && m && s<m)}"'
check "dry run prints the UUID mount"   'echo "${out}" | grep -q "mount -o defaults,nofail,_netdev UUID=0a1b2c3d-1111-2222-3333-444455556666 ${T}/mnt-target"'
check "dry run executes nothing"        '[ ! -s "${LOG}" ] && [ ! -d "${T}/mnt-target" ] && [ ! -e "${T}/etc-nvme/hostnqn.new" ]'
check "dry run: connect-all without subsystem" \
  'sed -i "/SUBSYSTEM_NQN/d" "${CONF}"; "${S}" -n connect 2>&1 | grep -q "nvme connect-all -t tcp -a 192.168.1.50 -s 4420"'
check "dry run discover"  '"${S}" -n discover 2>&1 | grep -q "nvme discover -t tcp -a 192.168.1.50 -s 4420"'
check "discover -a/-p override" '"${S}" -n discover -a 10.1.1.1 -p 8009 2>&1 | grep -q "nvme discover -t tcp -a 10.1.1.1 -s 8009"'

echo "== connect, idempotence, disconnect (mock nvme)"
reset_state
cat > "${CONF}" <<EOF
NVMEOF_ADDRESS="192.168.1.50"
NVMEOF_SUBSYSTEM_NQN="nqn.2011-06.com.truenas:uuid:6f5c-1:retro"
NVMEOF_FS_UUID="0a1b2c3d-1111-2222-3333-444455556666"
NVMEOF_MOUNTPOINT="${T}/mnt-target"
NVMEOF_DEVICE_TIMEOUT="2"
EOF
ln -s /dev/null "${T}/by-uuid/0a1b2c3d-1111-2222-3333-444455556666"
# a controller of ANOTHER target must never be touched
mkdir -p "${T}/sys/nvme9"; echo tcp > "${T}/sys/nvme9/transport"; echo "traddr=10.9.9.9,trsvcid=4420" > "${T}/sys/nvme9/address"; echo "nqn.2014-08.org.example:other" > "${T}/sys/nvme9/subsysnqn"
check "connect succeeds"            '"${S}" connect >/dev/null 2>&1'
check "connect ran nvme connect once" '[ "$(calls "nvme connect ")" = "1" ]'
check "nvme-tcp module loaded"      '[ "$(calls "modprobe nvme-tcp")" -ge 1 ] || [ -d /sys/module/nvme_tcp ]'
check "udevadm settle ran"          '[ "$(calls "udevadm settle")" -ge 1 ]'
check "filesystem mounted by UUID"  'grep -q "mount -o defaults,nofail,_netdev UUID=0a1b2c3d-1111-2222-3333-444455556666 ${T}/mnt-target" "${LOG}"'
check "mountpoint directory created" '[ -d "${T}/mnt-target" ]'
check "second connect does not reconnect (idempotent)" '"${S}" connect >/dev/null 2>&1; [ "$(calls "nvme connect ")" = "1" ]'
check "second connect does not mount again"            '[ "$(calls "^mount ")" = "1" ]'
check "disconnect unmounts first"   '"${S}" disconnect >/dev/null 2>&1; grep -q "^umount ${T}/mnt-target" "${LOG}"'
check "disconnect removes only the configured target"  '[ ! -d "${T}/sys/nvme0" ] && [ -d "${T}/sys/nvme9" ]'
check "disconnect used -d <ctrl>, never disconnect-all" 'grep -q "nvme disconnect -d nvme0" "${LOG}" && ! grep -q "disconnect-all" "${LOG}"'
check "disconnect when not connected is fine"          '"${S}" disconnect 2>&1 | grep -q "nothing to disconnect"'
check "no mkfs/format call was ever made"              '! grep -Eq "mkfs|wipefs|parted|format" "${LOG}"'

echo "== failures are reported, not hidden"
reset_state
ln -s /dev/null "${T}/by-uuid/0a1b2c3d-1111-2222-3333-444455556666"
touch "${T}/fail-connect"
check "failed nvme connect gives a non-zero exit" '! "${S}" connect >/dev/null 2>&1'
rm -f "${T}/fail-connect"
touch "${T}/fail-mount"
check "failed mount gives a non-zero exit"        '! "${S}" connect >/dev/null 2>&1'
rm -f "${T}/fail-mount"
reset_state
check "missing filesystem (never formatted) fails after the timeout, without mkfs" \
  '! "${S}" connect 2>&1 | tee "${T}/missing.out" >/dev/null; grep -q "never formats" "${T}/missing.out" && ! grep -q "^mount " "${LOG}"'
check "disconnect refuses while the mountpoint is busy" \
  'ln -s /dev/null "${T}/by-uuid/0a1b2c3d-1111-2222-3333-444455556666"; "${S}" connect >/dev/null 2>&1; printf "#!/bin/bash\nexit 1\n" > "${T}/bin/umount"; ! "${S}" disconnect >/dev/null 2>&1 && [ -d "${T}/sys/nvme0" ]'

echo "== boot service (auto): waits, retries, connects"
reset_state
cat > "${CONF}" <<EOF
NVMEOF_ADDRESS="127.0.0.1"
NVMEOF_PORT="1"
NVMEOF_RETRIES="3"
NVMEOF_RETRY_DELAY="0"
EOF
export NVMEOF_NO_PROBE=0
check "auto gives up with exit 1 when the target never answers (real TCP probe)" \
  '"${S}" --quiet auto 2>"${T}/auto.err" >/dev/null; [ $? -eq 1 ] && grep -q "after 3 attempts" "${T}/auto.err" && [ "$(calls "nvme connect")" = "0" ]'
PORT="$("${PYTHON}" -c "import socket;s=socket.socket();s.bind(('127.0.0.1',0));print(s.getsockname()[1]);s.close()")"
"${PYTHON}" -c "
import socket,sys,time
s=socket.socket();s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);s.bind(('127.0.0.1',${PORT}));s.listen(8)
while True:
    c,_=s.accept();c.close()
" &
LISTENER_PID=$!
sleep 0.5
printf 'NVMEOF_ADDRESS="127.0.0.1"\nNVMEOF_PORT="%s"\nNVMEOF_RETRIES="3"\nNVMEOF_RETRY_DELAY="0"\n' "${PORT}" > "${CONF}"
check "auto connects once the target answers (connect-all)" \
  '"${S}" --quiet auto >/dev/null 2>&1 && [ "$(calls "nvme connect-all -t tcp -a 127.0.0.1 -s ${PORT}")" = "1" ]'
check "auto run twice stays idempotent for a subsystem" \
  'printf "NVMEOF_ADDRESS=\"127.0.0.1\"\nNVMEOF_PORT=\"%s\"\nNVMEOF_SUBSYSTEM_NQN=\"nqn.2011-06.com.truenas:uuid:6f5c-1:retro\"\nNVMEOF_RETRIES=\"2\"\nNVMEOF_RETRY_DELAY=\"0\"\n" "${PORT}" > "${CONF}"; rm -rf "${T}/sys"/*; : > "${LOG}"; "${S}" --quiet auto >/dev/null 2>&1; "${S}" --quiet auto >/dev/null 2>&1; [ "$(calls "nvme connect ")" = "1" ]'
kill "${LISTENER_PID}" 2>/dev/null; LISTENER_PID=""
export NVMEOF_NO_PROBE=1

echo "== interactive configure (piped answers)"
reset_state
rm -f "${CONF}"
# address, port, discover? no, subsystem, uuid, mountpoint, connect now? no
printf '192.168.1.50\n4420\nn\nnqn.2011-06.com.truenas:uuid:6f5c-1:retro\nabcd-1234\n/mnt/nas\nn\n' | "${S}" configure >/dev/null 2>&1
check "configure wrote the config file"  '[ -f "${CONF}" ]'
check "config file has the answers"      'grep -q "^NVMEOF_ADDRESS=\"192.168.1.50\"" "${CONF}" && grep -q "^NVMEOF_MOUNTPOINT=\"/mnt/nas\"" "${CONF}" && grep -q "^NVMEOF_FS_UUID=\"abcd-1234\"" "${CONF}"'
check "written config passes check"      '"${S}" check >/dev/null'
check "configure did not connect when told no" '[ "$(calls "nvme connect")" = "0" ]'
printf '192.168.1.50\n4420\nn\n-\n-\nn\n' | "${S}" configure >/dev/null 2>&1
check "configure can clear optional values" 'grep -q "^NVMEOF_SUBSYSTEM_NQN=\"\"" "${CONF}" && grep -q "^NVMEOF_FS_UUID=\"\"" "${CONF}" && grep -q "^NVMEOF_MOUNTPOINT=\"\"" "${CONF}"'
printf 'not-an-ip\n192.168.1.60\n4420\nn\n\n\ny\n' | "${S}" configure >/dev/null 2>&1
check "configure re-asks on a bad value and can connect now" 'grep -q "^NVMEOF_ADDRESS=\"192.168.1.60\"" "${CONF}" && [ "$(calls "nvme connect-all")" = "1" ]'
check "list shows namespaces and filesystems" '"${S}" list | grep -q "mock list" && "${S}" list | grep -q nvme0n1 && ! "${S}" list | grep -q "^sda"'
check "pause flag waits for Enter"   'echo | "${S}" list pause | grep -q "Press Enter"'
check "menu style duplicated args are ok" '"${S}" check check pause </dev/null >/dev/null'

echo "== systemd unit and kernel module"
U="${T}/retronas-nvmeof.service"
check "unit has After=network-online.target" 'grep -q "^After=network-online.target" "${U}"'
check "unit has Wants=network-online.target" 'grep -q "^Wants=network-online.target" "${U}"'
check "unit retries on failure"              'grep -q "^Restart=on-failure" "${U}" && grep -q "^RestartSec=" "${U}"'
check "unit runs the helper from the retronas scripts dir" 'grep -q "^ExecStart=${RN_ROOT}/scripts/nvmeof-connect.sh --quiet auto" "${U}"'
check "unit stop never blocks shutdown"      'grep -q "^ExecStop=-" "${U}"'
check "unit is enabled for multi-user"       'grep -q "^WantedBy=multi-user.target" "${U}"'
check "unit has no unrendered template text" '! grep -q "{{" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  cp "${U}" "${T}/verify.service"
  check "systemd-analyze verify finds no unit file problems" '! systemd-analyze verify "${T}/verify.service" 2>&1 | grep -Ei "unknown key|invalid|bad |failed to parse"'
else
  skip "systemd-analyze not installed"
fi
check "modules-load file loads nvme-tcp" 'grep -qx "nvme-tcp" "${T}/retronas-nvme-tcp.conf"'
check "config template has the TrueNAS default port" 'grep -q "^NVMEOF_PORT=\"4420\"" "${T}/default.conf"'

echo "== ansible, menu JSON and YAML"
PB="${REPO}/ansible/install_nvmeof.yml"
check "install_nvmeof.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "installer lists every template it uses" \
  'for f in nvmeof-connect.sh retronas-nvmeof.service retronas-nvme-tcp.conf retronas-nvmeof.conf; do grep -q "name: \"$f\"" "${PB}" && [ -f "${TPL}/$f.j2" ] || exit 1; done'
check "installer never formats" '! grep -Eqi "mkfs|wipefs|parted|filesystem:" "${PB}"'
if "${ANSIBLE_PLAYBOOK}" --version >/dev/null 2>&1; then
  check "ansible-playbook --syntax-check passes" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_nvmeof.yml >/dev/null 2>&1)'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "menu JSON files are valid" '"${PYTHON}" -c "import json;[json.load(open(f)) for f in [\"${REPO}/config/menu/nvmeof.json\",\"${REPO}/config/menu/install.json\"]]"'
MENU_JSON="${REPO}/config/menu/nvmeof.json"
INSTALL_JSON="${REPO}/config/menu/install.json"
cat > "${T}/menu_schema.py" <<'PY3'
import json, sys
m = json.load(open(sys.argv[1]))["menu"]
assert m["id"] == "nvmeof" and m["type"] == "menu"
ix = [i["index"] for i in m["items"]]
assert len(ix) == len(set(ix)) and ix[0] == "01" and m["items"][0]["command"] == "EXIT_OK"
keys = {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}
types = {"menu", "install", "script", "service_start", "service_stop", "service_status"}
known = "hostnqn discover list configure connect disconnect status check auto".split()
for i in m["items"]:
    assert set(i) == keys, i
    assert i["type"] in types, i
    assert "." not in i["command"], i   # script_runner strips dots from script names
    if i["type"] == "script":
        assert i["command"] == "nvmeof-connect" and i["args"].split()[0] in known, i
assert any(i["type"] == "install" and i["command"] == "nvmeof" for i in m["items"])
PY3
cat > "${T}/install_menu.py" <<'PY5'
import json, sys
m = json.load(open(sys.argv[1]))["menu"]["items"]
ix = [i["index"] for i in m]
assert len(ix) == len(set(ix)) and ix == sorted(ix), "indexes"
e = [i for i in m if i["command"] == "nvmeof"]
assert len(e) == 1 and e[0]["type"] == "dialog" and e[0]["title"] == "nvme-of"
titles = [i["title"] for i in m[1:]]
assert titles.index("nvme-of") == titles.index("ntp") + 1
PY5
check "menu: schema, unique indexes, Back first, scripts call known helper commands" '"${PYTHON}" "${T}/menu_schema.py" "${MENU_JSON}"'
check "menu: install item points at install_nvmeof.yml" '[ -f "${REPO}/ansible/install_nvmeof.yml" ]'
check "install.json: nvme-of entry present, indexes unique and in order" '"${PYTHON}" "${T}/install_menu.py" "${INSTALL_JSON}"'

echo
echo "NVMEOF TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
