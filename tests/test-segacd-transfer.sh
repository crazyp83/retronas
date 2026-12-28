#!/bin/bash
#
# Offline test of the Sega CD / Mega-CD Transfer Suite module: renders
# templates, checks the Samba share, BRAM list/backup, CHD/CUE+BIN staging,
# missing-serial handling on a VM-like host, a PTY serial capture, menu JSON,
# playbook YAML, documentation, and ansible --syntax-check.
# No root, Samba daemon, Mega Drive, or serial cable is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-segacd-transfer.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_segacd_transfer"
PB="${REPO}/ansible/install_segacd_transfer.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
WS="${RN_PATH}/sega/segacd-transfer"
DEV="${T}/dev"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/etc" \
  "${WS}" "${T}/etc/samba" "${T}/etc/retronas" "${DEV}/serial/by-id"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${WS}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, wspath, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    segacd_transfer_path=wspath,
    segacd_transfer_guest=True,
    segacd_transfer_serial_device="",
    segacd_transfer_baud=115200,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper CLI renders" \
  'render "${TPL}/retronas-segacd-transfer.j2" "${T}/retronas-segacd-transfer"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-segacd-transfer.sh.j2" "${T}/retronas-segacd-transfer.sh"'
check "config renders" \
  'render "${TPL}/segacd-transfer.conf.j2" "${T}/segacd-transfer.conf"'
check "serial-bridge unit renders" \
  'render "${TPL}/retronas-segacd-serial-bridge.service.j2" "${T}/retronas-segacd-serial-bridge.service"'
check "Samba share template renders" \
  'render "${TPL}/retronas_segacd_transfer.conf.j2" "${T}/retronas_segacd_transfer.conf"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${WS}/README.txt"'
check "guest-disabled share renders" \
  'render "${TPL}/retronas_segacd_transfer.conf.j2" "${T}/share-noguest.conf" "{\"segacd_transfer_guest\": false}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-segacd-transfer" "${T}/retronas-segacd-transfer.sh" "${T}/segacd-transfer.conf" "${T}/retronas-segacd-serial-bridge.service" "${T}/retronas_segacd_transfer.conf" "${WS}/README.txt"'

echo "== Samba share"
S="${T}/retronas_segacd_transfer.conf"
check "share path is the Transfer Suite workspace" 'grep -q "^path = ${WS}$" "${S}"'
check "guest ok = yes by default"          'grep -q "^guest ok = yes$" "${S}"'
check "writeable share for the RetroNAS user" \
  'grep -q "^writeable = yes$" "${S}" && grep -q "^force user = retronas$" "${S}" && grep -q "^write list = retronas$" "${S}"'
check "DOS / Win9x attributes and mangling" \
  'grep -q "^store dos attributes = yes$" "${S}" && grep -q "^mangled names = yes$" "${S}"'
check "guest disabled requires retronas" \
  'grep -q "^guest ok = no$" "${T}/share-noguest.conf" && grep -q "^valid users = retronas$" "${T}/share-noguest.conf"'
check "README says RetroNAS does not download Transfer Suite tools" \
  'grep -qi "does not download" "${WS}/README.txt" && grep -q "saves/bram" "${WS}/README.txt" && grep -q "staging/chd" "${WS}/README.txt"'

echo "== config and unit"
C="${T}/segacd-transfer.conf"
U="${T}/retronas-segacd-serial-bridge.service"
check "config names workspace, share, serial, baud" \
  'grep -q "^TRANSFER_PATH=\"${WS}\"$" "${C}" && grep -q "^SHARE_NAME=\"segacd-transfer\"$" "${C}" && grep -q "^SERIAL_DEVICE=\"\"$" "${C}" && grep -q "^BAUD=\"115200\"$" "${C}"'
check "config documents VM phantom ttyS ports" \
  'grep -qi "ttyS" "${C}" && grep -qi "USB" "${C}"'
check "unit starts the serial-bridge helper" \
  'grep -q "retronas-segacd-transfer serial-bridge --daemon" "${U}"'
check "unit does not run as root" 'grep -q "^User=retronas$" "${U}" && grep -q "SupplementaryGroups=dialout" "${U}"'
check "missing serial does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "unit comments that it stays disabled until a device is configured" \
  'grep -qi "disabled" "${U}" && grep -qi "SERIAL_DEVICE" "${U}"'
check "starts at boot only after enable" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== helper syntax"
chmod 755 "${T}/retronas-segacd-transfer" "${T}/retronas-segacd-transfer.sh"
install -m 0755 "${T}/retronas-segacd-transfer" "${RN_ROOT}/bin/retronas-segacd-transfer"
install -m 0755 "${T}/retronas-segacd-transfer.sh" "${RN_ROOT}/scripts/retronas-segacd-transfer.sh"
install -m 0644 "${C}" "${T}/etc/retronas/segacd-transfer.conf"
check "helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-segacd-transfer"'
check "wrapper passes bash -n" 'bash -n "${T}/retronas-segacd-transfer.sh"'
check "conf is KEY=value" '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${C}"'

# Empty fake /dev so a host serial adapter cannot leak into the tests.
# A regular file named ttyS0 stands in for the phantom UART a VM often shows.
# Auto-detect must ignore it unless SERIAL_DEVICE is set.
printf '' > "${DEV}/ttyS0"

HELPER_ENV=(
  SEGACD_TRANSFER_CONF="${T}/etc/retronas/segacd-transfer.conf"
  SEGACD_TRANSFER_PATH="${WS}"
  SEGACD_TRANSFER_SKIP_SYSTEMD=1
  SEGACD_TRANSFER_DEV_ROOT="${DEV}"
  SEGACD_TRANSFER_SERIAL_DEVICE=""
)

helper() {
  env "${HELPER_ENV[@]}" "${PYTHON}" "${RN_ROOT}/bin/retronas-segacd-transfer" "$@"
}

echo "== layout + CLI"
helper backup-bram --init >/dev/null
check "status reports workspace and share" \
  'helper status >"${T}/status.out" && grep -q "Sega CD" "${T}/status.out" && grep -q "segacd-transfer" "${T}/status.out" && grep -q "${WS}" "${T}/status.out"'
check "status reports no serial device on a VM-like host" \
  'grep -q "none attached" "${T}/status.out" && grep -qi "No serial device is attached" "${T}/status.out"'
check "status ignores phantom ttyS0" \
  '! grep -q "ttyS0" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'helper status status >"${T}/status2.out" && grep -q "Workspace:" "${T}/status2.out"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" \
  'echo "${OUT}" | grep -q "Press \\[Enter\\] to continue"'
check "unknown command exits 1" \
  'helper nope >/dev/null 2>&1; [ $? -eq 1 ]'

echo "== BRAM"
check "backup-bram --init writes blank 8KB and 128KB images" \
  'test -f "${WS}/saves/bram/internal-blank.brm" && test -f "${WS}/saves/ramcart/cart-blank.crm" && [ "$(stat -c %s "${WS}/saves/bram/internal-blank.brm")" = "8192" ] && [ "$(stat -c %s "${WS}/saves/ramcart/cart-blank.crm")" = "131072" ]'
"${PYTHON}" - "${RN_ROOT}/bin/retronas-segacd-transfer" "${WS}/saves/bram/internal-blank.brm" <<'PY'
import importlib.machinery, importlib.util, sys
path, image = sys.argv[1:3]
loader = importlib.machinery.SourceFileLoader("segacd_transfer", path)
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
info = mod.inspect_bram(image)
assert info["formatted"] is True, info
assert info["size"] == 8192
assert info["file_count"] == 0
assert info["free_blocks"] == 125
blank = mod.format_bram(8192)
assert blank[-32:-21] == b"SEGA_CD_ROM"
assert blank[-16:] == b"RAM_CARTRIDGE___"
print("bram format ok")
PY
check "blank BRAM has SEGA_CD_ROM footer and 125 free blocks" '[ $? -eq 0 ]'

# Formatted image with one directory entry named SONICCD
"${PYTHON}" - "${RN_ROOT}/bin/retronas-segacd-transfer" "${WS}/incoming/sonic.brm" <<'PY'
import importlib.machinery, importlib.util, sys
path, dest = sys.argv[1:3]
loader = importlib.machinery.SourceFileLoader("segacd_transfer", path)
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
data = bytearray(mod.format_bram(8192))
top = 8192 - 64
# one file, directory entry immediately before the footer
data[top - 0x20:top - 0x20 + 7] = b"SONICCD"
# file count = 1, written four times
for i in range(4):
    data[top + 0x18 + i * 2] = 0
    data[top + 0x19 + i * 2] = 1
open(dest, "wb").write(data)
print("wrote sonic.brm")
PY
check "list-saves shows blank images" \
  'helper list-saves >"${T}/saves.out" && grep -q "internal-blank.brm" "${T}/saves.out" && grep -q "formatted" "${T}/saves.out"'
check "backup-bram copies incoming dump into saves/bram and archive" \
  'helper backup-bram >"${T}/backup.out" && grep -q "sonic.brm" "${T}/backup.out" && test -f "${WS}/saves/bram/sonic.brm"'
check "list-saves reports the SONICCD directory name" \
  'helper list-saves >"${T}/saves2.out" && grep -q "SONICCD" "${T}/saves2.out"'
check "archive folder received a timestamped copy" \
  'find "${WS}/saves/archive" -name "sonic.brm" | grep -q sonic.brm'

echo "== stage-iso"
mkdir -p "${T}/media"
printf 'CHDDATA' > "${T}/media/lunar.chd"
printf 'ISO DATA' > "${T}/media/snatcher.iso"
printf 'TRACK1' > "${T}/media/game.bin"
cat > "${T}/media/game.cue" <<'EOF'
FILE "game.bin" BINARY
  TRACK 01 MODE1/2352
    INDEX 01 00:00:00
EOF
check "stage-iso copies a CHD" \
  'helper stage-iso "${T}/media/lunar.chd" >"${T}/stage.out" && test -f "${WS}/staging/chd/lunar.chd"'
check "stage-iso copies ISO" \
  'helper stage-iso "${T}/media/snatcher.iso" >/dev/null && test -f "${WS}/staging/iso/snatcher.iso"'
check "stage-iso copies CUE and companion BIN" \
  'helper stage-iso "${T}/media/game.cue" >"${T}/cue.out" && test -f "${WS}/staging/cue/game.cue" && test -f "${WS}/staging/bin/game.bin"'
check "stage-iso without args lists staged files" \
  'helper stage-iso >"${T}/staged.out" && grep -q "lunar.chd" "${T}/staged.out" && grep -q "game.cue" "${T}/staged.out"'
printf 'notes' > "${T}/media/notes.txt"
check "stage-iso rejects unknown types" \
  'helper stage-iso "${T}/media/notes.txt" >/dev/null 2>&1; [ $? -eq 1 ]'

echo "== serial missing and PTY capture"
check "serial-check exits 78 when no adapter is attached" \
  'helper serial-check >"${T}/nocheck.out" 2>&1; [ $? -eq 78 ] && grep -qi "No serial device is attached" "${T}/nocheck.out"'
check "serial-bridge exits 78 and explains the VM case" \
  'helper serial-bridge >"${T}/nobridge.out" 2>&1; [ $? -eq 78 ] && grep -qi "VM" "${T}/nobridge.out"'
check "client-info documents cable, BRAM, and share" \
  'helper client-info >"${T}/client.out" && grep -q "player-2\\|player 2" "${T}/client.out" && grep -q "115200" "${T}/client.out" && grep -q "segacd-transfer" "${T}/client.out" && grep -q "8 KB" "${T}/client.out" && grep -qi "none attached" "${T}/client.out"'

# PTY pair: helper reads the slave, the test process writes a raw dump.
rm -f "${T}/pty.slave"
"${PYTHON}" - "${T}" "${RN_ROOT}/bin/retronas-segacd-transfer" "${WS}" "${C}" "${DEV}" <<'PY' >"${T}/pty.out" 2>"${T}/pty.err" &
import os, pty, sys, time, subprocess, select
tmp, helper, workspace, conf, dev = sys.argv[1:6]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
open(os.path.join(tmp, "pty.slave"), "w").write(slave_name)
env = os.environ.copy()
env.update({
    "SEGACD_TRANSFER_CONF": conf,
    "SEGACD_TRANSFER_PATH": workspace,
    "SEGACD_TRANSFER_SKIP_SYSTEMD": "1",
    "SEGACD_TRANSFER_DEV_ROOT": dev,
    "SEGACD_TRANSFER_SERIAL_DEVICE": slave_name,
    "SEGACD_TRANSFER_ALLOW_REGULAR": "1",
})
# shorten idle so the test finishes quickly
text = open(conf).read().replace('IDLE_SECONDS="3"', 'IDLE_SECONDS="1"')
open(conf, "w").write(text)
proc = subprocess.Popen([sys.executable, helper, "serial-bridge", "--once"],
                        env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
# wait until the helper is listening
deadline = time.time() + 5
buf = b""
while time.time() < deadline:
    if proc.poll() is not None:
        break
    ready, _, _ = select.select([proc.stdout], [], [], 0.1)
    if ready:
        chunk = os.read(proc.stdout.fileno(), 4096)
        buf += chunk
        if b"Waiting for a dump" in buf:
            break
os.write(master, b"BRAMDUMP-FROM-PTY")
out, _ = proc.communicate(timeout=8)
sys.stdout.write(buf.decode("utf-8", "replace"))
sys.stdout.write(out.decode("utf-8", "replace"))
sys.exit(proc.returncode)
PY
PTY_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20
do
  [ -f "${T}/pty.slave" ] && break
  sleep 0.1
done
wait "${PTY_PID}"
PTY_RC=$?
check "PTY serial-bridge captures a raw dump" \
  '[ "${PTY_RC}" = "0" ] && grep -q "Received raw dump" "${T}/pty.out" && grep -Rql "BRAMDUMP-FROM-PTY" "${WS}/incoming"'

# Restore idle for later helper calls
render "${TPL}/segacd-transfer.conf.j2" "${T}/etc/retronas/segacd-transfer.conf"

echo "== menu wrapper"
check "menu wrapper reaches the helper" \
  'env "${HELPER_ENV[@]}" bash "${RN_ROOT}/scripts/retronas-segacd-transfer.sh" status >"${T}/wrap.out" && grep -q "Sega CD" "${T}/wrap.out"'

echo "== playbook, menu, files"
check "segacd_transfer.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/segacd_transfer.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/segacd_transfer.json"))["menu"]
assert menu["id"] == "segacd_transfer"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "segacd_transfer"
assert titles["Status"]["command"] == "retronas-segacd-transfer"
assert titles["Status"]["args"].startswith("status")
assert titles["List Saves"]["args"].startswith("list-saves")
assert titles["Backup BRAM"]["args"].startswith("backup-bram")
assert titles["Serial Bridge"]["args"].startswith("serial-bridge")
assert titles["Stage ISO"]["args"].startswith("stage-iso")
assert titles["Client Info"]["args"].startswith("client-info")
assert titles["Start Serial Bridge"]["command"] == "retronas-segacd-serial-bridge"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "segacd_transfer"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_segacd_transfer.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_segacd_transfer")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert "retronas_segacd_transfer.conf" in have
assert play["vars"]["module_name"] == "segacd_transfer"
paths = [p["name"] for p in play["vars"]["paths"]]
for name in ("sega", "segacd-transfer", "saves", "bram", "ramcart", "staging", "chd", "cue", "bin", "iso", "clients", "incoming"):
    assert name in paths, name
assert play["vars"]["segacd_transfer_path"] == "{{ retronas_segacd_transfer_path | default(retronas_path + '/sega/segacd-transfer') }}"
print("menu+playbook ok")
PY
check "menu JSON, install index 124, templates, folders" '[ $? -eq 0 ]'
check "docs cover Transfer Suite cable, BRAM, and share layout" \
  'grep -q "Sega CD Transfer" "${REPO}/doc/segacd_transfer.md" && grep -q "player 2" "${REPO}/doc/segacd_transfer.md" && grep -q "BRAM" "${REPO}/doc/segacd_transfer.md" && grep -q "segacd-transfer" "${REPO}/doc/segacd_transfer.md" && grep -q "115200" "${REPO}/doc/segacd_transfer.md" && grep -qi "disabled" "${REPO}/doc/segacd_transfer.md"'
check "README points at the new module" \
  'grep -q "segacd-transfer" "${REPO}/README.md" && grep -q "doc/segacd_transfer.md" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_segacd_transfer_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_segacd_transfer_guest" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_segacd_transfer_serial_device" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_segacd_transfer_path" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_segacd_transfer_baud" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the share include, leaves the unit disabled, and reloads smbd only when running" \
  'grep -q "retronas_segacd_transfer.conf" "${PB}" && grep -q "systemctl is-active smbd" "${PB}" && grep -q "enabled: false" "${PB}" && grep -q "dialout" "${PB}"'
check "playbook creates the sega/segacd-transfer workspace" \
  'grep -q "segacd-transfer" "${PB}" && grep -q "ramcart" "${PB}" && grep -q "staging" "${PB}"'
check "CLI lives in /opt/retronas/bin" \
  'grep -q "retronas_root }}/bin" "${PB}" && grep -q "retronas-segacd-transfer" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/segacd_transfer.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_segacd_transfer.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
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
  check "ansible-playbook --syntax-check install_segacd_transfer.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_segacd_transfer.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrapper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-segacd-transfer.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "SEGACD TRANSFER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
