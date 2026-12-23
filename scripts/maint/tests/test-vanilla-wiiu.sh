#!/bin/bash
#
# Tests for the Vanilla Wii U GamePad pipe module: renders the templates into a temp directory and
# checks config rendering, missing-interface handling (exit 78), the systemd unit, firewalld service,
# menu JSON, the playbook pin, YAML/ansible syntax and shellcheck.
#
# No root, Wii U or Wi-Fi adapter needed. Optional:
#   VANILLA_FETCH=1   clone the pinned Vanilla commit and confirm HEAD
#   VANILLA_BUILD=1   also build vanilla-pipe (needs cmake, a C compiler, libnl, glib, git, network)
#   PYTHON=... ANSIBLE_PLAYBOOK=...
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-vanilla-wiiu.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_vanilla_wiiu"
PLAY="${REPO}/ansible/install_vanilla_wiiu.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="9f205694e2f940278ae335adb370c8b660aa7195"
REPO_URL="https://github.com/vanilla-wiiu/vanilla"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

render() {
  "${PYTHON}" - "${TPL}/$1.j2" "${T}/$1" "${2:-}" <<'PY'
import sys, jinja2
src, dest, iface = sys.argv[1:]
ctx = dict(
    retronas_root="/opt/retronas",
    vanilla_prefix="/opt/retronas/bin/vanilla-wiiu",
    vanilla_src="/opt/retronas/src/vanilla-wiiu",
    vanilla_commit="9f205694e2f940278ae335adb370c8b660aa7195",
    vanilla_interface=iface,
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in vanilla-pipe.conf vanilla-pipe.sh install_vanilla_wiiu.sh retronas-vanilla-pipe.service retronas-vanilla-pipe.xml
do
  check "${NAME} renders" 'render "${NAME}"'
done
check "conf with a preset interface renders" 'render vanilla-pipe.conf wlan1 && grep -q "^WIRELESS_INTERFACE=\"wlan1\"$" "${T}/vanilla-pipe.conf"'

echo "== config"
render vanilla-pipe.conf
C="${T}/vanilla-pipe.conf"
check "bash can source the default conf"  'bash -n "${C}"'
check "default interface is empty"        'grep -q "^WIRELESS_INTERFACE=\"\"$" "${C}"'
check "conf names the 5 GHz requirement"  'grep -q "5 GHz" "${C}" && grep -q "ALPHA" "${C}"'
check "conf points at vanilla-pipe.sh list" 'grep -q "vanilla-pipe.sh list" "${C}"'

echo "== systemd unit"
U="${T}/retronas-vanilla-pipe.service"
check "starts the helper"                 'grep -q "^ExecStart=/opt/retronas/scripts/vanilla-pipe.sh start$" "${U}"'
check "missing interface does not crash-loop" 'grep -q "^RestartPreventExitStatus=78$" "${U}"'
check "starts at boot"                    'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "documents ALPHA"                   'grep -q "ALPHA" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  sed -e 's#^\(Exec[A-Za-z]*=-\{0,1\}\)[^ ]*#\1/bin/true#' "${U}" > "${T}/verify-vanilla.service"
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/verify-vanilla.service" 2>&1 | grep -iE "unknown (key|section)|bad setting|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
S="${T}/vanilla-pipe.sh"
check "passes bash -n"                    'bash -n "${S}" && bash -n "${T}/install_vanilla_wiiu.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck"                      'shellcheck -S warning "${S}" "${T}/install_vanilla_wiiu.sh"'
else
  skip "shellcheck not installed"
fi
check "build script verifies the pinned commit" 'grep -q "rev-parse HEAD" "${T}/install_vanilla_wiiu.sh" && grep -q "${COMMIT}" "${T}/install_vanilla_wiiu.sh"'
check "build script builds only the pipe" 'grep -q "VANILLA_BUILD_GUI=OFF" "${T}/install_vanilla_wiiu.sh" && grep -q -- "--target vanilla-pipe" "${T}/install_vanilla_wiiu.sh"'

# Fake sysfs + iw so the helper can be exercised without a real radio.
SYS="${T}/sys/class/net"
mkdir -p "${SYS}/eth0" "${SYS}/wlan0/wireless" "${SYS}/wlan1/wireless" "${SYS}/wlan2/wireless"
# phy names: wlan0 -> phy0 (5 GHz), wlan1 -> phy1 (2.4 GHz only), wlan2 -> phy2 (5 GHz)
mkdir -p "${T}/sys/devices/phy0" "${T}/sys/devices/phy1" "${T}/sys/devices/phy2"
ln -s "${T}/sys/devices/phy0" "${SYS}/wlan0/phy80211"
ln -s "${T}/sys/devices/phy1" "${SYS}/wlan1/phy80211"
ln -s "${T}/sys/devices/phy2" "${SYS}/wlan2/phy80211"
mkdir -p "${T}/bin"
cat > "${T}/bin/iw" <<'EOF'
#!/bin/bash
# mock iw: phy0 and phy2 have 5 GHz, phy1 is 2.4 GHz only
[ "${1:-}" = "phy" ] || exit 1
case "${2:-}" in
  phy0|phy2) echo "		* 5180 MHz [36] (20.0 dBm)"; echo "		* 2412 MHz [1] (20.0 dBm)" ;;
  phy1)      echo "		* 2412 MHz [1] (20.0 dBm)" ;;
  *)         exit 1 ;;
esac
EOF
chmod +x "${T}/bin/iw"
printf '#!/bin/bash\nprintf "%%s\\n" "$@" > "%s/pipe.args"\n' "${T}" > "${T}/bin/vanilla-pipe"
chmod +x "${T}/bin/vanilla-pipe"

pipe() {
  # pipe CONF_IFACE COMMAND...  sets RC, output in ${T}/out
  local iface="$1"; shift
  printf 'WIRELESS_INTERFACE="%s"\n' "${iface}" > "${T}/test.conf"
  rm -f "${T}/pipe.args"
  PATH="${T}/bin:${PATH}" VANILLA_PIPE_CONF="${T}/test.conf" VANILLA_PIPE_BIN="${T}/bin/vanilla-pipe" \
    SYS_CLASS_NET="${SYS}" IW_BIN="${T}/bin/iw" bash "${S}" "$@" > "${T}/out" 2>&1
  RC=$?
}
said() { grep -qF -- "$1" "${T}/out"; }

echo "== missing / incompatible interface (exit 78)"
pipe "" check
check "empty interface: exit 78"          '[ "${RC}" = "78" ] && said "No wireless interface is configured"'
pipe "" start
check "empty interface start: exit 78, binary not run" '[ "${RC}" = "78" ] && [ ! -e "${T}/pipe.args" ]'
pipe "wlan9" check
check "missing interface: exit 78"        '[ "${RC}" = "78" ] && said "is not present"'
pipe "eth0" check
check "wired interface: exit 78"          '[ "${RC}" = "78" ] && said "not a wireless adapter"'
pipe "wlan1" check
check "2.4 GHz only: exit 78"             '[ "${RC}" = "78" ] && said "no 5 GHz"'
pipe "bad iface" check
check "invalid name: exit 78"             '[ "${RC}" = "78" ] && said "not a valid Linux interface name"'
pipe "" status
check "status without interface mentions ALPHA and 5 GHz" '[ "${RC}" = "78" ] && said "ALPHA" && said "5 GHz" && said "RTL8812BU"'
pipe "" list
check "list shows wireless adapters and 5 GHz" '[ "${RC}" = "0" ] && said "wlan0" && said "wlan1" && said "yes" && said "no" && said "Discussion #151"'

echo "== compatible interface"
pipe "wlan0" check
check "5 GHz interface passes check"      '[ "${RC}" = "0" ] && said "OK: wlan0"'
pipe "wlan2" check
check "second 5 GHz interface passes"     '[ "${RC}" = "0" ]'
# start execs the binary; as non-root the helper must refuse before exec
pipe "wlan0" start
check "start as non-root exits 78 and does not run the pipe" '[ "${RC}" = "78" ] && said "must run as root" && [ ! -e "${T}/pipe.args" ]'

echo "== firewalld"
check "opens GamePad and client UDP ports" '"${PYTHON}" -c "
import sys, xml.etree.ElementTree as e
ports = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(sys.argv[1]).getroot().findall(\"port\")]
want = [(\"udp\", p) for p in (\"50110\", \"50120\", \"50121\", \"50122\", \"50123\", \"51000\", \"51100\")]
assert ports == want, ports
" "${T}/retronas-vanilla-pipe.xml"'

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i["id"] == "vanilla_wiiu"]
assert len(entry) == 1 and entry[0]["type"] == "dialog" and entry[0]["command"] == "vanilla_wiiu", entry
assert entry[0]["index"] == "104", entry
assert "ALPHA" in entry[0]["description"] and "5 GHz" in entry[0]["description"]
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/vanilla_wiiu.json"))["menu"]
assert sub["id"] == "vanilla_wiiu"
assert "ALPHA" in sub["description"] and "5 GHz" in sub["description"]
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
scripts = 0
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        scripts += 1
        assert i["command"] == "vanilla-pipe"
        assert os.path.exists(repo + "/ansible/templates/install_vanilla_wiiu/vanilla-pipe.sh.j2")
    elif i["type"].startswith("service_"):
        assert i["command"] == "retronas-vanilla-pipe"
        assert os.path.exists(repo + "/ansible/templates/install_vanilla_wiiu/retronas-vanilla-pipe.service.j2")
assert scripts >= 2, "need script menu entries for status and list"
PY
}

t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" "${COMMIT}" "${REPO_URL}" <<'PY'
import os, sys, yaml
play, tpl, commit, repo = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["vanilla_commit"] == commit
assert v["vanilla_repo"] == repo
assert v["vanilla_conf"] == "/etc/retronas/vanilla-pipe.conf"
assert v["service_name"] == "retronas-vanilla-pipe"
for t in v["templates"]:
    name = t["name"].replace("{{ service_name }}", "retronas-vanilla-pipe")
    assert os.path.exists("%s/%s.j2" % (tpl, name)), t
assert os.path.exists(tpl + "/retronas-vanilla-pipe.xml.j2")
assert os.path.exists(tpl + "/retronas-vanilla-pipe.service.j2")
conf = [t for t in v["templates"] if t["name"] == "vanilla-pipe.conf"][0]
assert conf["force"] == "no", "vanilla-pipe.conf would be overwritten"
assert conf["dest"] == "/etc/retronas"
zones = sorted(r["zone"] for r in v["firewalld_rules"])
assert zones == ["modern", "retro"], zones
git = [t["ansible.builtin.git"] for t in pb["tasks"] if "ansible.builtin.git" in t]
assert len(git) == 1 and git[0]["version"] == "{{ vanilla_commit }}", git
pkgs = set(v["packages"])
for need in ("cmake", "git", "libnl-genl-3-dev", "libnl-route-3-dev", "libglib2.0-dev", "iw", "rfkill"):
    assert need in pkgs, need
text = open(play).read()
assert "ALPHA" in text and "5 GHz" in text and "Discussion #151" in text
assert "exit 78" in text or "exits 78" in text
PY
}

echo "== playbook, menu, YAML, files"
check "playbook YAML loads"               '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults YAML still loads"         '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "menu JSON loads"                   '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1])); json.load(open(sys.argv[2]))" "${REPO}/config/menu/install.json" "${REPO}/config/menu/vanilla_wiiu.json"'
check "playbook: pin, templates, zones, conf path" t_playbook
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_vanilla_wiiu.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "menu entries"                      t_menu
check "defaults mention the interface"    'grep -q "retronas_vanilla_wiiu_interface" "${REPO}/ansible/retronas_vars.yml.default"'
check "documented in the README"          'grep -q "^## Optional: Wii U GamePad pipe" "${REPO}/README.md" && grep -q "ALPHA" "${REPO}/README.md" && grep -q "5 GHz" "${REPO}/README.md" && grep -q "Discussion #151" "${REPO}/README.md" && grep -q "/etc/retronas/vanilla-pipe.conf" "${REPO}/README.md"'

echo "== pinned source fetch"
if [ "${VANILLA_FETCH:-1}" = "1" ]
then
  if git clone --quiet --filter=blob:none --no-checkout "${REPO_URL}" "${T}/vanilla-src" 2>"${T}/clone.err" \
     && git -C "${T}/vanilla-src" checkout --quiet "${COMMIT}" 2>>"${T}/clone.err"
  then
    check "pinned commit is fetchable"    '[ "$(git -C "${T}/vanilla-src" rev-parse HEAD)" = "${COMMIT}" ]'
    check "pinned tree has vanilla-pipe"  '[ -f "${T}/vanilla-src/pipe/linux/main.c" ] && grep -q "vanilla-pipe" "${T}/vanilla-src/pipe/linux/main.c"'
  else
    fail "pinned source fetch ($(tr '\n' ' ' < "${T}/clone.err"))"
  fi
else
  skip "VANILLA_FETCH=0"
fi

echo "== vanilla-pipe build (optional, VANILLA_BUILD=1)"
if [ "${VANILLA_BUILD:-0}" = "1" ]
then
  if [ ! -d "${T}/vanilla-src" ]
  then
    fail "VANILLA_BUILD needs the pinned source fetch"
  else
    check "build dependencies present" 'command -v cmake >/dev/null && command -v cc >/dev/null && command -v git >/dev/null && pkg-config --exists libnl-3.0 libnl-genl-3.0 libnl-route-3.0 gio-2.0'
    sed -e "s#/opt/retronas/src/vanilla-wiiu#${T}/vanilla-src#" \
        -e "s#/opt/retronas/bin/vanilla-wiiu#${T}/prefix#" \
        "${T}/install_vanilla_wiiu.sh" > "${T}/build.sh"
    chmod +x "${T}/build.sh"
    check "build script produces vanilla-pipe" 'bash "${T}/build.sh" >"${T}/build.log" 2>&1 && [ -x "${T}/prefix/vanilla-pipe" ] || { tail -40 "${T}/build.log"; false; }'
    check "vanilla-pipe is an executable" '[ -x "${T}/prefix/vanilla-pipe" ] && file "${T}/prefix/vanilla-pipe" | grep -q "ELF"'
  fi
else
  skip "VANILLA_BUILD not set (source build)"
fi

echo
echo "VANILLA WII U TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
