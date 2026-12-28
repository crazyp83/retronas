#!/bin/bash
#
# Maintainer test for TimeLord / Tardis and MacIP Gateway. Renders templates,
# checks the playbook, menus, and helper against mock kernel / config files.
# No root, AppleTalk kernel module, or live Mac is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-timelord-macip.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_timelord_macip"
PLAY="${REPO}/ansible/install_timelord_macip.yml"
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
PREFIX="${RN_ROOT}/bin/netatalk4"
mkdir -p "${RN_ROOT}/scripts" "${PREFIX}/etc" "${PREFIX}/sbin" "${PREFIX}/bin" \
  "${T}/atalk-yes" "${T}/bin"
# Fake daemons so check() can see the binaries without a real Netatalk build.
for bin in atalkd timelord macipgw; do
  printf '#!/bin/sh\nexit 0\n' > "${PREFIX}/sbin/${bin}"
  chmod +x "${PREFIX}/sbin/${bin}"
done
printf '#!/bin/sh\nexit 0\n' > "${PREFIX}/bin/nbplkup"
chmod +x "${PREFIX}/bin/nbplkup"
: > "${T}/tun-yes"
# TUN probe looks for a character device; tests override TUN_DEV to a regular
# file only when we also stub tun_available via TUN_DEV existing as a char
# device. Use a real /dev/null as a stand-in character device.
TUN_OK="/dev/null"
TUN_MISSING="${T}/no-tun"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    netatalk4_prefix=root + "/bin/netatalk4",
    timelord_enable=True,
    timelord_localtime=True,
    timelord_nbp_name="",
    macip_enable=True,
    macip_network="192.168.151.0",
    macip_netmask="255.255.255.0",
    macip_nameserver="8.8.8.8",
    macip_zone="RetroNAS",
    macip_nat=True,
    macip_iface="eth0",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "timelord-macip.sh renders" 'render "${TPL}/timelord-macip.sh.j2" "${RN_ROOT}/scripts/timelord-macip.sh"'
check "macipgw.conf renders" 'render "${TPL}/macipgw.conf.j2" "${PREFIX}/etc/macipgw.conf"'
check "timelord.service renders" 'render "${TPL}/timelord.service.j2" "${T}/timelord.service"'
check "macipgw.service renders" 'render "${TPL}/macipgw.service.j2" "${T}/macipgw.service"'
check "sysctl drop-in renders" 'render "${TPL}/retronas-macip.conf.j2" "${T}/retronas-macip.conf"'
check "timelord without localtime renders" 'render "${TPL}/timelord.service.j2" "${T}/timelord-gmt.service" "{\"timelord_localtime\": false, \"timelord_nbp_name\": \"retroafp\"}"'
check "sysctl with NAT off renders" 'render "${TPL}/retronas-macip.conf.j2" "${T}/retronas-macip-off.conf" "{\"macip_enable\": true, \"macip_nat\": false}"'
chmod +x "${RN_ROOT}/scripts/timelord-macip.sh"
HELPER="${RN_ROOT}/scripts/timelord-macip.sh"

echo "== syntax"
check "timelord-macip.sh passes bash -n" 'bash -n "${HELPER}"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "timelord-macip.sh passes shellcheck" 'shellcheck -S warning -e SC1090,SC1091,SC2034 "${HELPER}"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

echo "== rendered config and units"
check "macipgw.conf has default subnet" 'grep -q "^network = 192.168.151.0$" "${PREFIX}/etc/macipgw.conf"'
check "macipgw.conf has default netmask" 'grep -q "^netmask = 255.255.255.0$" "${PREFIX}/etc/macipgw.conf"'
check "macipgw.conf has default DNS" 'grep -q "^nameserver = 8.8.8.8$" "${PREFIX}/etc/macipgw.conf"'
check "macipgw.conf has RetroNAS zone" 'grep -q "^zone = RetroNAS$" "${PREFIX}/etc/macipgw.conf"'
check "timelord unit starts after atalkd" 'grep -q "^After=network-online.target atalkd.service$" "${T}/timelord.service" && grep -q "^Requires=atalkd.service$" "${T}/timelord.service"'
check "macipgw unit starts after atalkd" 'grep -q "^After=network-online.target atalkd.service$" "${T}/macipgw.service" && grep -q "^Requires=atalkd.service$" "${T}/macipgw.service"'
check "timelord unit serves local time by default" 'grep -q "sbin/timelord -l$" "${T}/timelord.service"'
check "timelord unit can register a custom NBP name" 'grep -q "sbin/timelord -n retroafp$" "${T}/timelord-gmt.service"'
check "macipgw unit reads the RetroNAS config" 'grep -q "macipgw -f ${PREFIX}/etc/macipgw.conf" "${T}/macipgw.service"'
check "macipgw unit applies NAT before start" 'grep -q "timelord-macip.sh apply-net" "${T}/macipgw.service"'
check "sysctl enables forwarding when NAT is on" 'grep -q "^net.ipv4.ip_forward = 1$" "${T}/retronas-macip.conf"'
check "sysctl leaves forwarding off when NAT is off" 'grep -q "^net.ipv4.ip_forward = 0$" "${T}/retronas-macip-off.conf"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "timelord.service has no systemd-analyze syntax errors" '! systemd-analyze verify "${T}/timelord.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
  check "macipgw.service has no systemd-analyze syntax errors" '! systemd-analyze verify "${T}/macipgw.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== default vars"
check "TimeLord is enabled by default" 'grep -q "^retronas_timelord_enable: true$" "${REPO}/ansible/retronas_vars.yml.default"'
check "MacIP is enabled by default" 'grep -q "^retronas_macip_enable: true$" "${REPO}/ansible/retronas_vars.yml.default"'
check "default MacIP network is 192.168.151.0" 'grep -q "^retronas_macip_network: \"192.168.151.0\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default MacIP DNS is 8.8.8.8" 'grep -q "^retronas_macip_nameserver: \"8.8.8.8\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default MacIP zone is empty so AppleTalk zone is used" 'grep -q "^retronas_macip_zone: \"\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars copies the new keys" 'grep -q "retronas_timelord_enable" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_macip_network" "${REPO}/scripts/patch/update-retronas_vars.sh"'

echo "== playbook"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
"${PYTHON}" - "${PLAY}" "${REPO}" <<'PY'
import sys, yaml, os
play = yaml.safe_load(open(sys.argv[1]))[0]
repo = sys.argv[2]
v = play["vars"]
for key, val in v.items():
    if str(key).startswith("retronas_timelord_") or str(key).startswith("retronas_macip_"):
        raise SystemExit("play vars must use distinct local names, found " + key)
    text = str(val)
    if key.startswith("retronas_") and ("{{ " + key) in text:
        raise SystemExit("self-referential var " + key)
assert "retronas_timelord_enable" in str(v["timelord_enable"])
assert "retronas_macip_enable" in str(v["macip_enable"])
assert "retronas_macip_network" in str(v["macip_network"])
tasks = play["tasks"]
names = " ".join(t.get("name", "") for t in tasks)
assert "probe AppleTalk kernel" in names
assert "probe TUN device" in names
assert "warn when AppleTalk is unavailable" in names
assert "leave TimeLord stopped" in names
assert "leave MacIP Gateway stopped" in names
assert "start atalkd before TimeLord and MacIP" in names
probe = [t for t in tasks if "probe AppleTalk kernel" in t.get("name", "")][0]
assert "ansible.builtin.shell" in probe
assert probe.get("failed_when") is False
tun = [t for t in tasks if "probe TUN device" in t.get("name", "")][0]
assert "ansible.builtin.shell" in tun
# atalkd is started before timelord / macipgw
order = [t.get("name", "") for t in tasks]
assert order.index(next(n for n in order if "start atalkd before" in n)) < order.index(next(n for n in order if n.endswith("start TimeLord")))
assert order.index(next(n for n in order if "start atalkd before" in n)) < order.index(next(n for n in order if "start MacIP Gateway" in n))
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_timelord_macip")}
need = {t["name"] for t in v["templates"]}
assert need <= have, (need, have)
print("playbook checks ok")
PY
check "playbook uses distinct vars, probes AppleTalk/TUN, and starts atalkd first" '[ $? -eq 0 ]'
check "playbook does not use ansible.builtin.command for command -v" '! grep -n "ansible.builtin.command" "${PLAY}" | grep -q "command -v"'
check "playbook has no self-referential retronas_timelord vars" '! grep -E "^[[:space:]]*retronas_timelord_[a-z_]+:[[:space:]]*\"\{\{[[:space:]]*retronas_timelord_" "${PLAY}"'
check "playbook has no self-referential retronas_macip vars" '! grep -E "^[[:space:]]*retronas_macip_[a-z_]+:[[:space:]]*\"\{\{[[:space:]]*retronas_macip_" "${PLAY}"'
check "playbook probes /proc/net/atalk" 'grep -q "\\[ -d /proc/net/atalk \\]" "${PLAY}"'
check "playbook still accepts /proc/net/appletalk as a fallback name" 'grep -q "\\[ -d /proc/net/atalk \\] || \\[ -d /proc/net/appletalk \\]" "${PLAY}"'
check "playbook probes /dev/net/tun" 'grep -q "/dev/net/tun" "${PLAY}"'
check "playbook looks for Netatalk 4 prefix binaries" 'grep -q "netatalk4_prefix" "${PLAY}" && grep -q "timelord" "${PLAY}" && grep -q "macipgw" "${PLAY}"'
check "playbook rebuilds Netatalk 4 when daemons are missing" 'grep -q "install_netatalk4.yml" "${PLAY}"'
check "playbook warns instead of failing when AppleTalk is missing" 'grep -A8 "warn when AppleTalk is unavailable" "${PLAY}" | grep -q "debug"'
check "playbook leaves TimeLord stopped when AppleTalk is missing" 'grep -A8 "leave TimeLord stopped" "${PLAY}" | grep -q "enabled: false"'
check "playbook leaves MacIP stopped when TUN or AppleTalk is missing" 'grep -A10 "leave MacIP Gateway stopped" "${PLAY}" | grep -q "enabled: false"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_timelord_macip.yml" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_timelord_macip.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

"${PYTHON}" - "${PLAY}" > "${T}/probe-atalk.sh" <<'PY'
import sys, yaml
play = yaml.safe_load(open(sys.argv[1]))[0]
probe = [t for t in play["tasks"] if "probe AppleTalk kernel" in t.get("name", "")][0]
print(probe["ansible.builtin.shell"])
PY
"${PYTHON}" - "${PLAY}" > "${T}/probe-tun.sh" <<'PY'
import sys, yaml
play = yaml.safe_load(open(sys.argv[1]))[0]
probe = [t for t in play["tasks"] if "probe TUN device" in t.get("name", "")][0]
print(probe["ansible.builtin.shell"])
PY
check "playbook AppleTalk probe snippet passes bash -n" 'bash -n "${T}/probe-atalk.sh"'
check "playbook TUN probe snippet passes bash -n" 'bash -n "${T}/probe-tun.sh"'
if [ -d /proc/net/atalk ] || [ -d /proc/net/appletalk ]; then
  check "playbook AppleTalk probe reports yes when the proc dir exists" '[ "$(bash "${T}/probe-atalk.sh")" = yes ]'
else
  check "playbook AppleTalk probe reports no when no AppleTalk proc dir exists" '[ "$(bash "${T}/probe-atalk.sh")" = no ]'
fi
if [ -c /dev/net/tun ]; then
  check "playbook TUN probe reports yes when /dev/net/tun exists" '[ "$(bash "${T}/probe-tun.sh")" = yes ]'
else
  check "playbook TUN probe reports no when /dev/net/tun is missing" '[ "$(bash "${T}/probe-tun.sh")" = no ]'
fi

echo "== helper"
run_helper() {
  VARS_FILE="${VARS_FILE:-${T}/missing-vars.yml}" \
  ATALK_PROC="${ATALK_PROC:-${T}/no-atalk}" \
  TUN_DEV="${TUN_DEV:-${TUN_OK}}" \
  NETATALK_PREFIX="${PREFIX}" \
  MACIPGW_CONF="${PREFIX}/etc/macipgw.conf" \
  SKIP_SYSTEMD=1 \
  SKIP_MODPROBE=1 \
  SKIP_NAT=1 \
  MACIP_INTERFACE="${MACIP_INTERFACE:-eth0}" \
  bash "${HELPER}" "$@"
}

OUT="$(ATALK_PROC="${T}/no-atalk" TUN_DEV="${TUN_MISSING}" run_helper status 2>&1)" || true
check "status reports missing AppleTalk without failing hard" 'echo "${OUT}" | grep -q "appletalk: NOT available"'
check "status reports missing TUN" 'echo "${OUT}" | grep -q "tun: NOT available"'
check "status prints the default MacIP subnet" 'echo "${OUT}" | grep -q "192.168.151.0/24"'

OUT="$(ATALK_PROC="${T}/atalk-yes" TUN_DEV="${TUN_OK}" run_helper status 2>&1)" || true
check "status reports AppleTalk when the mock proc dir exists" 'echo "${OUT}" | grep -q "appletalk: available"'
check "status reports TUN when the mock device exists" 'echo "${OUT}" | grep -q "tun: available"'
check "status finds the fake timelord and macipgw binaries" 'echo "${OUT}" | grep -q "timelord: ${PREFIX}/sbin/timelord" && echo "${OUT}" | grep -q "macipgw: ${PREFIX}/sbin/macipgw"'

OUT="$(ATALK_PROC="${T}/atalk-yes" TUN_DEV="${TUN_OK}" run_helper check 2>&1)" || true
check "check passes with mock AppleTalk, TUN, and binaries" 'echo "${OUT}" | grep -q "TimeLord / MacIP check passed"'

OUT="$(MACIP_NETWORK=not-an-ip run_helper check 2>&1)" || true
check "check fails on an invalid MacIP network" 'echo "${OUT}" | grep -q "TimeLord / MacIP check failed"'

OUT="$(run_helper preview 2>&1)" || true
check "preview prints macipgw.conf" 'echo "${OUT}" | grep -q "network = 192.168.151.0" && echo "${OUT}" | grep -q "nameserver = 8.8.8.8"'
check "preview prints systemd order" 'echo "${OUT}" | grep -q "atalkd.service -> timelord.service" && echo "${OUT}" | grep -q "atalkd.service -> macipgw.service"'
check "preview prints NAT rules" 'echo "${OUT}" | grep -q "MASQUERADE" && echo "${OUT}" | grep -q "ip_forward"'

OUT="$(run_helper guide 2>&1)" || true
check "guide covers Tardis / TimeLord" 'echo "${OUT}" | grep -qi "Tardis" && echo "${OUT}" | grep -q "TimeLord" && echo "${OUT}" | grep -q "1904"'
check "guide covers MacTCP and Open Transport MacIP" 'echo "${OUT}" | grep -q "MacTCP" && echo "${OUT}" | grep -q "Open Transport" && echo "${OUT}" | grep -q "MacIP"'
check "guide mentions the configured zone and DNS" 'echo "${OUT}" | grep -q "RetroNAS" && echo "${OUT}" | grep -q "8.8.8.8"'

OUT="$(MACIP_NETWORK=192.168.152.0 MACIP_NAMESERVER=1.1.1.1 MACIP_ZONE=ClassicMacs run_helper preview 2>&1)" || true
# preview prefers the on-disk macipgw.conf when it exists
check "preview still shows the installed macipgw.conf when present" 'echo "${OUT}" | grep -q "192.168.151.0"'
rm -f "${PREFIX}/etc/macipgw.conf"
OUT="$(MACIP_NETWORK=192.168.152.0 MACIP_NAMESERVER=1.1.1.1 MACIP_ZONE=ClassicMacs run_helper preview 2>&1)" || true
check "preview uses override subnet, DNS, and zone when no conf file exists" 'echo "${OUT}" | grep -q "192.168.152.0" && echo "${OUT}" | grep -q "1.1.1.1" && echo "${OUT}" | grep -q "ClassicMacs"'
render "${TPL}/macipgw.conf.j2" "${PREFIX}/etc/macipgw.conf"

OUT="$(run_helper apply-net 2>&1)" || true
check "apply-net is a no-op when SKIP_NAT=1" 'echo "${OUT}" | grep -q "NAT skipped"'

echo "== menu argument handling"
OUT="$(printf '\n' | ATALK_PROC="${T}/no-atalk" run_helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "AppleTalk kernel"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(ATALK_PROC="${T}/no-atalk" run_helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | ATALK_PROC="${T}/atalk-yes" TUN_DEV="${TUN_OK}" run_helper check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper preview preview pause 2>&1)" || true
check "preview preview pause prints macipgw.conf" 'echo "${OUT}" | grep -q "192.168.151.0"'
check "preview preview pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper guide guide pause 2>&1)" || true
check "guide guide pause prints Classic Mac instructions" 'echo "${OUT}" | grep -q "Open Transport"'
check "guide guide pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

echo "== helper proc path"
check "helper default probe path is /proc/net/atalk" 'grep -qxF "ATALK_PROC=\"\${ATALK_PROC:-/proc/net/atalk}\"" "${HELPER}"'
check "helper accepts /proc/net/appletalk when ATALK_PROC is unset" 'grep -q "ATALK_PROC_EXPLICIT" "${HELPER}" && grep -q "\[ -d /proc/net/appletalk \]" "${HELPER}"'
check "helper default TUN path is /dev/net/tun" 'grep -qxF "TUN_DEV=\"\${TUN_DEV:-/dev/net/tun}\"" "${HELPER}"'

echo "== menu, README, install.json"
check "timelord-macip.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/timelord-macip.json"'
check "install.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, sys, os
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/timelord-macip.json"))["menu"]
assert menu["id"] == "timelord-macip"
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Status"]["command"] == "timelord-macip"
assert scripts["Status"]["args"] == "status pause"
assert scripts["Check"]["args"] == "check pause"
assert scripts["Preview"]["args"] == "preview pause"
assert scripts["Classic Mac Guide"]["args"] == "guide pause"
inst = [i for i in menu["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "timelord_macip"
assert os.path.exists(repo + "/ansible/install_timelord_macip.yml")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in install]
assert len(set(idx)) == len(idx), "duplicate index"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
# entries added after this module extend the menu, so only require that 115 is still the last or later
assert int(idx[-1]) >= 115, idx
ejs = [i for i in install if i.get("id") == "emulatorjs"]
assert len(ejs) == 1 and ejs[0]["index"] == "111"
e = [i for i in install if i.get("id") == "timelord-macip"]
assert len(e) == 1 and e[0]["index"] == "115" and e[0]["type"] == "dialog"
assert e[0]["command"] == "timelord-macip"
print("menu ok")
PY
check "TimeLord / MacIP submenu and install.json indexes stay sequential from 001" '[ $? -eq 0 ]'
check "README documents TimeLord, MacIP, AppleTalk fallback, and the test script" \
  'grep -q "TimeLord" "${REPO}/README.md" && grep -q "MacIP Gateway" "${REPO}/README.md" && grep -q "192.168.151.0" "${REPO}/README.md" && grep -q "test-timelord-macip.sh" "${REPO}/README.md" && grep -q "/proc/net/atalk" "${REPO}/README.md"'
check "helper is listed in the playbook templates" 'grep -q "timelord-macip.sh" "${PLAY}"'
check "no secrets in the module files" '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PLAY}" "${TPL}" "${REPO}/config/menu/timelord-macip.json"'
check "independent enable flags are documented" 'grep -q "retronas_timelord_enable" "${REPO}/README.md" && grep -q "retronas_macip_enable" "${REPO}/README.md"'

echo
echo "TIMELORD / MACIP TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
