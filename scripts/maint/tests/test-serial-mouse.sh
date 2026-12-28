#!/bin/bash
#
# Maintainer test for the RetroNAS serial mouse emulator.
# Renders templates, builds the daemon, checks Microsoft / Logitech / wheel / Mouse Systems
# encoding on a PTY pair, missing-hardware exit 78, menu JSON, Ansible syntax, the systemd
# unit and shellcheck. No root, USB mouse or serial adapter needed.
#
# Optional: SERIAL_MOUSE_UPSTREAM=/path/to/USB-Mouse-to-Serial also builds the pinned
# upstream source (needs libevdev-dev).
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-serial-mouse.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_serial_mouse"
PLAY="${REPO}/ansible/install_serial_mouse.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="1eb1688e2a018eed1353d46bbb6ec56df06e1839"

T="$(mktemp -d)"
DAEMON_PID=""
cleanup() {
  if [ -n "${DAEMON_PID}" ]; then
    kill "${DAEMON_PID}" 2>/dev/null || true
    wait "${DAEMON_PID}" 2>/dev/null || true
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
  "${PYTHON}" - "${TPL}/$1.j2" "${T}/$1" "${T}" <<'PY'
import sys, jinja2
src, dest, tmp = sys.argv[1:]
ctx = dict(
    retronas_root="/opt/retronas", retronas_user="retronas", retronas_group="retronas",
    retronas_path="/data/retronas",
    retronas_serial_mouse_device="", retronas_serial_mouse_protocol="microsoft",
    serial_mouse_src=tmp + "/retronas-serial-mouse.c",
    serial_mouse_prefix=tmp + "/prefix",
)
if src.endswith("install_serial_mouse.sh.j2"):
    ctx["serial_mouse_src"] = tmp + "/retronas-serial-mouse.c"
    ctx["serial_mouse_prefix"] = tmp + "/prefix"
if src.endswith("serial-mouse-status.sh.j2"):
    ctx["retronas_root"] = tmp
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in retronas-serial-mouse.c serial-mouse.conf retronas-serial-mouse.service serial-mouse-status.sh install_serial_mouse.sh
do
  check "${NAME} renders" 'render "${NAME}"'
done

echo "== config and unit"
C="${T}/serial-mouse.conf"
U="${T}/retronas-serial-mouse.service"
check "config names the serial device and protocol" 'grep -q "^SERIAL_DEVICE=" "${C}" && grep -q "^PROTOCOL=\"microsoft\"$" "${C}"'
check "config documents hardware" 'grep -qi "USB mouse" "${C}" && grep -qi "null-modem" "${C}"'
check "unit is retronas-serial-mouse and reads the config" 'grep -q "retronas-serial-mouse --config /etc/retronas/serial-mouse.conf" "${U}"'
check "missing hardware does not restart in a loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "service is not root" 'grep -q "^User=retronas$" "${U}" && grep -q "SupplementaryGroups=input dialout" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
check "status and build scripts pass bash -n" 'bash -n "${T}/serial-mouse-status.sh" && bash -n "${T}/install_serial_mouse.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning "${T}/serial-mouse-status.sh" "${T}/install_serial_mouse.sh"'
else
  skip "shellcheck not installed"
fi

echo "== build"
if command -v cc >/dev/null 2>&1
then
  check "daemon compiles without warnings" 'cc -O2 -Wall -Wextra -Werror -o "${T}/retronas-serial-mouse" "${T}/retronas-serial-mouse.c"'
  mkdir -p "${T}/prefix"
  check "build script builds the daemon" 'bash "${T}/install_serial_mouse.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/retronas-serial-mouse" ] || { cat "${T}/build.log"; false; }'
  check "second build is a no-op" 'bash "${T}/install_serial_mouse.sh" >"${T}/build2.log" 2>&1 && ! grep -q BUILT "${T}/build2.log"'
else
  fail "cc is required to build the serial mouse daemon"
fi

BIN="${T}/retronas-serial-mouse"
CONF="${T}/test.conf"
cp "${C}" "${CONF}"

echo "== missing hardware and config"
if [ -x "${BIN}" ]
then
  sed -e 's#^SERIAL_DEVICE=.*#SERIAL_DEVICE="/no/such/serial"#' -e 's#^MOUSE_DEVICE=.*#MOUSE_DEVICE="/no/such/mouse"#' "${CONF}" > "${T}/missing.conf"
  "${BIN}" --config "${T}/missing.conf" --check >"${T}/out" 2>&1
  RC=$?
  check "missing serial or mouse: --check exits 78" '[ "${RC}" = "78" ]'
  check "missing hardware names the device" 'grep -qE "Serial device|Mouse device|No serial|No USB mouse" "${T}/out"'

  "${BIN}" --config "${T}/missing.conf" >"${T}/run.out" 2>&1
  RC=$?
  check "missing hardware: daemon exits 78, no crash loop" '[ "${RC}" = "78" ]'

  printf 'PROTOCOL="not-a-mouse"\nBAUD="1200"\nSCALE="1.0"\n' > "${T}/bad.conf"
  "${BIN}" --config "${T}/bad.conf" --check >"${T}/bad.out" 2>&1
  RC=$?
  check "bad PROTOCOL exits 78" '[ "${RC}" = "78" ] && grep -q "PROTOCOL" "${T}/bad.out"'

  printf 'PROTOCOL="microsoft"\nBAUD="300"\nSCALE="1.0"\n' > "${T}/badbaud.conf"
  "${BIN}" --config "${T}/badbaud.conf" --encode >/dev/null 2>"${T}/baud.out"
  RC=$?
  check "bad BAUD exits 78" '[ "${RC}" = "78" ] && grep -q "BAUD" "${T}/baud.out"'

  SERIAL_MOUSE_BIN="${BIN}" SERIAL_MOUSE_CONF="${T}/missing.conf" bash "${T}/serial-mouse-status.sh" check >"${T}/st.out" 2>&1
  RC=$?
  check "status helper check exits 78 without hardware" '[ "${RC}" = "78" ]'
  SERIAL_MOUSE_BIN="${BIN}" SERIAL_MOUSE_CONF="${CONF}" bash "${T}/serial-mouse-status.sh" list >"${T}/list.out" 2>&1
  check "status helper lists device headings" 'grep -q "USB / evdev mice" "${T}/list.out" && grep -q "Serial ports" "${T}/list.out"'

  echo "== menu pause args"
  pause_out() {
    # $1... are the args as the menu / script_runner would pass them
    printf '\n' | SERIAL_MOUSE_BIN="${BIN}" SERIAL_MOUSE_CONF="${CONF}" bash "${T}/serial-mouse-status.sh" "$@"
  }
  check "status pause waits for Enter" 'pause_out status pause >"${T}/pause1.out" && grep -q "Press Enter to continue" "${T}/pause1.out"'
  check "duplicated status status pause waits for Enter" 'pause_out status status pause >"${T}/pause2.out" && grep -q "Press Enter to continue" "${T}/pause2.out"'
  check "check pause waits for Enter" 'pause_out check pause >"${T}/pause3.out" || true; grep -q "Press Enter to continue" "${T}/pause3.out"'
  check "duplicated check check pause waits for Enter" 'pause_out check check pause >"${T}/pause4.out" || true; grep -q "Press Enter to continue" "${T}/pause4.out"'
  check "status without pause does not wait" 'SERIAL_MOUSE_BIN="${BIN}" SERIAL_MOUSE_CONF="${CONF}" bash "${T}/serial-mouse-status.sh" status >"${T}/nopause.out" && ! grep -q "Press Enter to continue" "${T}/nopause.out"'
else
  fail "daemon binary missing"
fi

echo "== protocol encoding"
if [ -x "${BIN}" ]
then
  enc() { printf '%s\n' "$2" | "${BIN}" --config "${CONF}" --protocol "$1" --encode; }

  check "microsoft move +1,0 is 40 01 00" '[ "$(enc microsoft "move 1 0")" = "40 01 00" ]'
  check "microsoft move -1,0 is 43 3f 00" '[ "$(enc microsoft "move -1 0")" = "43 3f 00" ]'
  check "microsoft move 0,+1 is 40 00 01" '[ "$(enc microsoft "move 0 1")" = "40 00 01" ]'
  check "microsoft move 0,-1 is 4c 00 3f" '[ "$(enc microsoft "move 0 -1")" = "4c 00 3f" ]'
  check "microsoft left button sets bit 5" '[ "$(enc microsoft "packet 0 0 1 0 0 0")" = "60 00 00" ]'
  check "microsoft right button sets bit 4" '[ "$(enc microsoft "packet 0 0 0 1 0 0")" = "50 00 00" ]'
  check "logitech middle press adds 20" '[ "$(enc logitech "packet 0 0 0 0 1 0")" = "40 00 00 20" ]'
  check "wheel packet is 4 bytes with middle bit" '[ "$(enc wheel "packet 0 0 0 0 1 0")" = "40 00 00 10" ]'
  check "mousesystems idle is 87 00 00 00 00" '[ "$(enc mousesystems "move 0 0")" = "87 00 00 00 00" ]'
  check "mousesystems +x and inverted Y" '[ "$(enc mousesystems "move 1 -2")" = "87 01 02 00 00" ]'
  check "mousesystems left button clears bit 2" '[ "$(enc mousesystems "packet 0 0 1 0 0 0")" = "83 00 00 00 00" ]'
else
  fail "daemon binary missing (encoding)"
fi

echo "== PTY pair"
if [ -x "${BIN}" ]
then
  pty_test() {
    "${PYTHON}" - "${BIN}" "${CONF}" "$1" "$2" "$3" <<'PY'
import os, pty, select, subprocess, sys, time
binary, conf, proto, commands, expect_hex = sys.argv[1:]
expect = bytes(int(x, 16) for x in expect_hex.split())
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
# keep slave open so the daemon can open it too
proc = subprocess.Popen(
    [binary, "--config", conf, "--protocol", proto, "--inject", slave_name],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
time.sleep(0.15)
proc.stdin.write(commands)
proc.stdin.write("quit\n")
proc.stdin.close()
deadline = time.time() + 2.0
got = b""
while time.time() < deadline and len(got) < len(expect):
    r, _, _ = select.select([master], [], [], 0.1)
    if r:
        try:
            chunk = os.read(master, 64)
        except OSError:
            break
        if not chunk:
            break
        got += chunk
    if proc.poll() is not None and not r:
        break
proc.wait(timeout=2)
os.close(master)
os.close(slave)
# ident bytes may precede the packet
if expect not in got:
    sys.stderr.write("got %s expected suffix/contains %s stderr %s\n" % (got.hex(), expect.hex(), proc.stderr.read()))
    sys.exit(1)
PY
  }

  check "PTY microsoft ident M then move +1,0" 'pty_test microsoft "move 1 0\n" "4d 40 01 00"'
  check "PTY logitech ident M3" 'pty_test logitech "move 0 0\n" "4d 33"'
  check "PTY wheel ident MZ" 'pty_test wheel "move 0 0\n" "4d 5a"'
  check "PTY mousesystems move +1,-2 (no ident)" 'pty_test mousesystems "move 1 -2\n" "87 01 02 00 00"'
  check "PTY missing serial exits 78" '"${BIN}" --config "${CONF}" --protocol microsoft --inject /no/such/tty </dev/null >/dev/null 2>"${T}/pty.err"; [ $? = 78 ]'

  hold_test() {
    "${PYTHON}" - "${BIN}" "${CONF}" <<'PY'
import os, pty, select, subprocess, sys, time
binary, conf = sys.argv[1:]
master, slave = pty.openpty()
slave_name = os.ttyname(slave)
proc = subprocess.Popen(
    [binary, "--config", conf, "--protocol", "microsoft", "--simulate", slave_name],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
time.sleep(0.1)
# press left, then 25 idle polls with the button still held, then release
proc.stdin.write("left 1\nidle 25\nleft 0\nquit\n")
proc.stdin.close()
deadline = time.time() + 2.0
got = b""
while time.time() < deadline:
    r, _, _ = select.select([master], [], [], 0.1)
    if r:
        try:
            chunk = os.read(master, 256)
        except OSError:
            break
        if not chunk:
            break
        got += chunk
    if proc.poll() is not None and not r:
        break
proc.wait(timeout=2)
os.close(master)
os.close(slave)
# ident 'M' plus one press packet and one release packet; held polls must not flood
if got[:1] != b"M":
    sys.stderr.write("missing ident, got %s\n" % got.hex())
    sys.exit(1)
payload = got[1:]
if len(payload) != 6:
    sys.stderr.write("held button flooded or dropped packets: %d payload bytes %s\n" % (len(payload), payload.hex()))
    sys.exit(1)
if payload[0] & 0x20 == 0 or payload[3] & 0x20 != 0:
    sys.stderr.write("press/release bits wrong: %s\n" % payload.hex())
    sys.exit(1)
PY
  }
  check "held left button does not flood packets on idle polls" hold_test
else
  fail "daemon binary missing (PTY)"
fi

echo "== optional upstream pin"
if [ -n "${SERIAL_MOUSE_UPSTREAM:-}" ]
then
  check "SERIAL_MOUSE_UPSTREAM is the pinned commit" '[ "$(git -C "${SERIAL_MOUSE_UPSTREAM}" rev-parse HEAD)" = "${COMMIT}" ]'
  if pkg-config --exists libevdev 2>/dev/null
  then
    check "upstream USB-Mouse-to-Serial builds" 'make -C "${SERIAL_MOUSE_UPSTREAM}" >/tmp/ums-build.log 2>&1 && [ -x "${SERIAL_MOUSE_UPSTREAM}/usb_mouse_to_serial" ]'
  else
    skip "libevdev-dev not installed (upstream build)"
  fi
else
  skip "SERIAL_MOUSE_UPSTREAM not set"
fi

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i["id"] == "serial_mouse"]
assert len(entry) == 1 and entry[0]["type"] == "dialog" and entry[0]["command"] == "serial_mouse", entry
assert entry[0]["index"] == "109", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/serial_mouse.json"))["menu"]
assert sub["id"] == "serial_mouse"
assert "USB mouse" in sub["description"] and "serial" in sub["description"].lower()
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
scripts = 0
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        scripts += 1
        assert os.path.exists(repo + "/ansible/templates/install_serial_mouse/%s.sh.j2" % i["command"])
    elif i["type"].startswith("service_"):
        assert i["command"] == "retronas-serial-mouse"
        assert os.path.exists(repo + "/ansible/templates/install_serial_mouse/retronas-serial-mouse.service.j2")
assert scripts >= 1, "menu must use the RetroNAS script type"
PY
}

t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" "${COMMIT}" <<'PY'
import os, sys, yaml
play, tpl, commit = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["serial_mouse_upstream_commit"] == commit
assert v["service_name"] == "retronas-serial-mouse"
for t in v["templates"]:
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
conf = [t for t in v["templates"] if t["name"] == "serial-mouse.conf"][0]
assert conf["force"] == "no", "serial-mouse.conf would be overwritten"
assert conf["dest"] == "/etc/retronas"
svc = [t for t in v["templates"] if t["name"] == "retronas-serial-mouse.service"][0]
assert svc["dest"] == "/etc/systemd/system"
PY
}

echo "== playbook, menu, files"
check "playbook: pin, templates, config path" t_playbook
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_serial_mouse.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "YAML loads" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "menu entries" t_menu
check "documented in the README" 'grep -q "^## Optional: Serial Mouse Emulator" "${REPO}/README.md" && grep -q "serial-mouse.conf" "${REPO}/README.md" && grep -q "USB-to-RS232" "${REPO}/README.md"'
check "defaults mention the protocol" 'grep -q "retronas_serial_mouse_protocol" "${REPO}/ansible/retronas_vars.yml.default"'
check "install.json index 109" 'grep -q "\"index\": \"109\"" "${REPO}/config/menu/install.json"'

echo
echo "SERIAL MOUSE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
