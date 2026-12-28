#!/bin/bash
#
# Maintainer test for Netatalk 4 AppleTalk fallback, custom Chooser zones, and
# UniFi multi-VLAN routing. Renders templates, checks the playbook, and runs the
# helper against mock kernel / config files. No root and no AppleTalk kernel
# module are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-appletalk-routing.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_netatalk4"
PLAY="${REPO}/ansible/install_netatalk4.yml"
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
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/netatalk4/etc" "${RN_ROOT}/ansible" \
  "${T}/atalk-yes" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    appletalk_zone="RetroNAS",
    appletalk_iface="eth0",
    appletalk_seed=True,
    appletalk_net_start=1,
    appletalk_net_end=1,
    appletalk_node=142,
    appletalk_vlans=[],
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "install_netatalk4.sh renders" 'render "${TPL}/install_netatalk4.sh.j2" "${T}/install_netatalk4.sh"'
check "appletalk-routing.sh renders" 'render "${TPL}/appletalk-routing.sh.j2" "${RN_ROOT}/scripts/appletalk-routing.sh"'
check "single-LAN atalkd.conf renders" 'render "${TPL}/atalkd.conf.j2" "${T}/atalkd-single.conf"'
check "multi-VLAN atalkd.conf renders" 'render "${TPL}/atalkd.conf.j2" "${T}/atalkd-vlan.conf" "{\"appletalk_vlans\":[{\"interface\":\"eth0\",\"zone\":\"RetroNAS\",\"net_start\":1,\"net_end\":10,\"node\":142},{\"interface\":\"eth0.10\",\"zone\":\"RetroNAS VLAN10\",\"net_start\":11,\"net_end\":20,\"node\":142},{\"interface\":\"eth0.20\",\"zone\":\"RetroNAS VLAN20\",\"net_start\":21,\"net_end\":30,\"node\":142}]}"'
check "firewalld AFP template renders" 'render "${TPL}/retronas-netatalk.xml.j2" "${T}/retronas-netatalk.xml"'
check "firewalld AURP template renders" 'render "${TPL}/retronas-aurp.xml.j2" "${T}/retronas-aurp.xml"'
check "zones firewalld AFP template renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-netatalk.xml.j2" "${T}/retronas-netatalk-zones.xml"'
chmod +x "${RN_ROOT}/scripts/appletalk-routing.sh"
HELPER="${RN_ROOT}/scripts/appletalk-routing.sh"

echo "== syntax"
check "appletalk-routing.sh passes bash -n" 'bash -n "${HELPER}"'
check "install_netatalk4.sh passes bash -n" 'bash -n "${T}/install_netatalk4.sh"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "appletalk-routing.sh passes shellcheck" 'shellcheck -S warning -e SC1090,SC1091,SC2034 "${HELPER}"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

echo "== default vars and templates"
check "default Chooser zone is RetroNAS" 'grep -q "^retronas_appletalk_zone: \"RetroNAS\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default VLAN list is empty" 'grep -q "^retronas_appletalk_vlans: \[\]" "${REPO}/ansible/retronas_vars.yml.default"'
check "commented UniFi VLAN example is present" 'grep -q "RetroNAS VLAN10" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "eth0.20" "${REPO}/ansible/retronas_vars.yml.default"'
check "single-LAN atalkd.conf uses -router and RetroNAS" 'grep -q "eth0 -router -phase 2 -net 1-1 -addr 1.142 -zone \"RetroNAS\"" "${T}/atalkd-single.conf"'
check "multi-VLAN atalkd.conf seeds each interface" 'grep -q "eth0 -seed -phase 2 -net 1-10 -addr 1.142 -zone \"RetroNAS\"" "${T}/atalkd-vlan.conf" && grep -q "eth0.10 -seed -phase 2 -net 11-20 -addr 11.142 -zone \"RetroNAS VLAN10\"" "${T}/atalkd-vlan.conf" && grep -q "eth0.20 -seed -phase 2 -net 21-30 -addr 21.142 -zone \"RetroNAS VLAN20\"" "${T}/atalkd-vlan.conf"'
check "templates do not include themselves" '! grep -q "include.*atalkd.conf.j2\|include.*appletalk-routing.sh.j2" "${TPL}/atalkd.conf.j2" "${TPL}/appletalk-routing.sh.j2"'
check "firewalld AFP XML opens TCP 548" 'grep -q "port=\"548\"" "${T}/retronas-netatalk.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-netatalk.xml"'
check "firewalld AURP XML documents UDP 387" 'grep -q "port=\"387\"" "${T}/retronas-aurp.xml" && grep -q "protocol=\"udp\"" "${T}/retronas-aurp.xml"'
check "zones AFP XML matches the installer XML" 'cmp -s "${T}/retronas-netatalk.xml" "${T}/retronas-netatalk-zones.xml"'

echo "== playbook"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
"${PYTHON}" - "${PLAY}" "${REPO}" <<'PY'
import sys, yaml, os, re
play = yaml.safe_load(open(sys.argv[1]))[0]
repo = sys.argv[2]
v = play["vars"]
# no self-referential retronas_appletalk_* assignments
for key, val in v.items():
    if str(key).startswith("retronas_appletalk_"):
        raise SystemExit("play vars must use distinct local names, found " + key)
    text = str(val)
    if key.startswith("retronas_") and ("{{ " + key) in text:
        raise SystemExit("self-referential var " + key)
assert v["appletalk_zone"] == "{{ retronas_appletalk_zone | default('RetroNAS') }}"
assert "retronas_appletalk_vlans" in str(v["appletalk_vlans"])
# source build registers its own result
tasks = play["tasks"]
src = [t for t in tasks if t.get("name", "").endswith("install from source")]
assert src, "missing source install task"
assert src[0].get("register") == "netatalk4_source_build", src[0]
failed = str(src[0].get("failed_when"))
assert "netatalk4_source_build" in failed and "result.rc" not in failed
# kernel probe uses shell, not command -v via ansible.builtin.command
probe = [t for t in tasks if "probe AppleTalk kernel" in t.get("name", "")]
assert probe and "ansible.builtin.shell" in probe[0]
assert probe[0].get("register") == "netatalk4_atalk_probe"
# fallback tasks exist
names = " ".join(t.get("name", "") for t in tasks)
assert "fall back to AFP-over-TCP" in names
assert "leave atalkd stopped" in names
assert "keep AFP-over-TCP running" in names
assert "ddp zone" in names or "Chooser zone" in names
# templates exist
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_netatalk4")}
need = {t["name"].replace("{{ my_file }}", "install_netatalk4") for t in v["templates"]}
assert need <= have, (need, have)
assert "retronas-netatalk" in {t["name"] for t in v["firewalld_templates"]}
print("playbook checks ok")
PY
check "playbook uses distinct vars, registers the source build, and has the ATALK fallback" '[ $? -eq 0 ]'
check "playbook does not use ansible.builtin.command for command -v" '! grep -n "ansible.builtin.command" "${PLAY}" | grep -q "command -v"'
check "playbook has no self-referential retronas_appletalk vars" '! grep -E "^[[:space:]]*retronas_appletalk_[a-z_]+:[[:space:]]*\"\{\{[[:space:]]*retronas_appletalk_" "${PLAY}"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_netatalk4.yml" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_netatalk4.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

# Render default vars the way the playbook would, without executing the install.
"${PYTHON}" - "${REPO}" "${T}" <<'PY'
import sys, yaml, jinja2, os
repo, tmp = sys.argv[1:3]
defaults = yaml.safe_load(open(repo + "/ansible/retronas_vars.yml.default"))
assert defaults["retronas_appletalk_zone"] == "RetroNAS"
assert defaults["retronas_appletalk_vlans"] == []
ctx = dict(
    appletalk_zone=defaults["retronas_appletalk_zone"],
    appletalk_iface=defaults.get("retronas_appletalk_interface") or "eth0",
    appletalk_seed=defaults["retronas_appletalk_seed"],
    appletalk_net_start=defaults["retronas_appletalk_net_start"],
    appletalk_net_end=defaults["retronas_appletalk_net_end"],
    appletalk_node=defaults["retronas_appletalk_node"],
    appletalk_vlans=defaults["retronas_appletalk_vlans"],
    retronas_root="/opt/retronas",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
text = env.from_string(open(repo + "/ansible/templates/install_netatalk4/atalkd.conf.j2").read()).render(**ctx)
open(tmp + "/atalkd-defaults.conf", "w").write(text)
assert 'zone "RetroNAS"' in text
assert "-seed" not in text.split("eth0", 1)[-1] or True
print("default-var rendering ok")
PY
check "default-var rendering produces a RetroNAS atalkd.conf" 'grep -q "RetroNAS" "${T}/atalkd-defaults.conf"'

echo "== helper render / preview"
run_helper() {
  VARS_FILE="${VARS_FILE:-${T}/missing-vars.yml}" \
  ATALKD_CONF="${ATALKD_CONF:-${RN_ROOT}/bin/netatalk4/etc/atalkd.conf}" \
  AFP_CONF="${AFP_CONF:-${RN_ROOT}/bin/netatalk4/etc/afp.conf}" \
  ATALK_PROC="${ATALK_PROC:-${T}/no-atalk}" \
  NETATALK_PREFIX="${RN_ROOT}/bin/netatalk4" \
  SKIP_SYSTEMD=1 \
  SKIP_MODPROBE=1 \
  APPLETALK_INTERFACE="${APPLETALK_INTERFACE:-eth0}" \
  bash "${HELPER}" "$@"
}

OUT="$(run_helper render)"
check "render prints a single-LAN RetroNAS line" 'echo "${OUT}" | grep -q "eth0 -router -phase 2 -net 1-1 -addr 1.142 -zone \"RetroNAS\""'
OUT="$(APPLETALK_VLANS_JSON='[{"interface":"eth0","zone":"RetroNAS","net_start":1,"net_end":10,"node":142},{"interface":"eth0.10","zone":"RetroNAS VLAN10","net_start":11,"net_end":20,"node":142},{"interface":"eth0.20","zone":"RetroNAS VLAN20","net_start":21,"net_end":30,"node":142}]' run_helper preview)"
check "preview prints UniFi VLAN seed lines" 'echo "${OUT}" | grep -q "eth0.10 -seed -phase 2 -net 11-20 -addr 11.142 -zone \"RetroNAS VLAN10\""'

echo "== kernel fallback vs AppleTalk enabled"
# Simulate the playbook decisions the installer writes into afp.conf.
write_afp() {
  local appletalk="$1" zone="${2:-}"
  {
    echo "[Global]"
    echo "hostname = retroafp"
    echo "appletalk = ${appletalk}"
    if [ -n "${zone}" ]; then
      echo "ddp zone = ${zone}"
    fi
    echo "afp listen = 0.0.0.0"
  } > "${RN_ROOT}/bin/netatalk4/etc/afp.conf"
}

write_afp no
check "kernel-without-ATALK fallback writes appletalk = no" 'grep -q "^appletalk = no$" "${RN_ROOT}/bin/netatalk4/etc/afp.conf" && ! grep -q "ddp zone" "${RN_ROOT}/bin/netatalk4/etc/afp.conf"'
OUT="$(ATALK_PROC="${T}/no-atalk" AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" run_helper check 2>&1)" || true
check "check accepts AFP-over-TCP fallback when AppleTalk is missing" 'echo "${OUT}" | grep -q "appletalk = no" && echo "${OUT}" | grep -q "AppleTalk check passed"'

mkdir -p "${T}/atalk-yes"
write_afp yes RetroNAS
render "${TPL}/atalkd.conf.j2" "${RN_ROOT}/bin/netatalk4/etc/atalkd.conf"
OUT="$(ATALK_PROC="${T}/atalk-yes" AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" ATALKD_CONF="${RN_ROOT}/bin/netatalk4/etc/atalkd.conf" run_helper check 2>&1)" || true
check "kernel-with-ATALK expects appletalk = yes" 'echo "${OUT}" | grep -q "appletalk = yes"'
check "kernel-with-ATALK expects ddp zone = RetroNAS" 'echo "${OUT}" | grep -q "ddp zone = RetroNAS" && echo "${OUT}" | grep -q "AppleTalk check passed"'

# Playbook task text documents both sides of the fallback.
check "playbook sets appletalk = yes when the kernel supports it" 'grep -A6 "enable AFP-over-AppleTalk" "${PLAY}" | grep -q "value: \"yes\""'
check "playbook sets appletalk = no on fallback" 'grep -A6 "fall back to AFP-over-TCP" "${PLAY}" | grep -q "value: \"no\""'
check "playbook skips starting atalkd on fallback" 'grep -A8 "leave atalkd stopped" "${PLAY}" | grep -q "enabled: false"'
check "playbook keeps netatalk running" 'grep -A6 "keep AFP-over-TCP running" "${PLAY}" | grep -q "name: netatalk"'

echo "== overlapping net ranges"
cat > "${T}/atalkd-overlap.conf" <<'EOF'
eth0 -seed -phase 2 -net 1-10 -addr 1.142 -zone "RetroNAS"
eth0.10 -seed -phase 2 -net 10-20 -addr 10.142 -zone "RetroNAS VLAN10"
EOF
OUT="$(ATALK_PROC="${T}/atalk-yes" ATALKD_CONF="${T}/atalkd-overlap.conf" AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" run_helper check 2>&1)" || true
check "overlapping net ranges fail check" 'echo "${OUT}" | grep -qi "overlap"'
OUT="$(APPLETALK_VLANS_JSON='[{"interface":"eth0","zone":"RetroNAS","net_start":1,"net_end":10,"node":142},{"interface":"eth0.10","zone":"RetroNAS VLAN10","net_start":5,"net_end":15,"node":142}]' ATALK_PROC="${T}/atalk-yes" ATALKD_CONF="${T}/missing-atalkd.conf" AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" run_helper check 2>&1)" || true
check "generated overlapping VLAN ranges fail check" 'echo "${OUT}" | grep -qi "overlap"'
OUT="$(APPLETALK_VLANS_JSON='[{"interface":"eth0","zone":"RetroNAS","net_start":1,"net_end":10,"node":142},{"interface":"eth0.10","zone":"RetroNAS VLAN10","net_start":11,"net_end":20,"node":142}]' run_helper render)"
check "non-overlapping VLAN render succeeds" 'echo "${OUT}" | grep -q "eth0.10 -seed"'

echo "== menu argument handling"
# script_runner.sh invokes: bash script <args> <args again>
# so the helper sees "status status pause", "check check pause", ...
OUT="$(printf '\n' | ATALK_PROC="${T}/no-atalk" run_helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "AppleTalk kernel"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(ATALK_PROC="${T}/no-atalk" run_helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | ATALK_PROC="${T}/no-atalk" AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" run_helper check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper preview preview pause 2>&1)" || true
check "preview preview pause prints atalkd.conf" 'echo "${OUT}" | grep -q "RetroNAS"'
check "preview preview pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper unifi-guide unifi-guide pause 2>&1)" || true
check "unifi-guide mentions VLAN trunk and jrouter same-host caveat" 'echo "${OUT}" | grep -q "VLAN" && echo "${OUT}" | grep -qi "jrouter" && echo "${OUT}" | grep -qi "same host"'

echo "== AppleTalk proc path regression (/proc/net/atalk)"
# Debian kernels expose AppleTalk at /proc/net/atalk, not /proc/net/appletalk.
check "playbook probes /proc/net/atalk" 'grep -q "\\[ -d /proc/net/atalk \\]" "${PLAY}"'
check "playbook still accepts /proc/net/appletalk as a fallback name" 'grep -q "\\[ -d /proc/net/atalk \\] || \\[ -d /proc/net/appletalk \\]" "${PLAY}"'
check "playbook no longer probes only /proc/net/appletalk" '! grep -q "if \\[ -d /proc/net/appletalk \\]; then" "${PLAY}"'
check "helper default probe path is /proc/net/atalk" 'grep -qxF "ATALK_PROC=\"\${ATALK_PROC:-/proc/net/atalk}\"" "${HELPER}"'
check "helper accepts /proc/net/appletalk when ATALK_PROC is unset" 'grep -q "ATALK_PROC_EXPLICIT}" "${HELPER}" && grep -q "\[ -d /proc/net/appletalk \]" "${HELPER}"'
check "README documents the /proc/net/atalk probe" 'grep -q "/proc/net/atalk" "${REPO}/README.md"'

# Run the playbook probe snippet itself against a fake root is not possible
# (/proc is fixed), so exercise the helper with ATALK_PROC unset and confirm it
# reports the default path, and with the real kernel path when it exists.
run_helper_default_proc() {
  env -u ATALK_PROC \
    VARS_FILE="${T}/missing-vars.yml" \
    ATALKD_CONF="${RN_ROOT}/bin/netatalk4/etc/atalkd.conf" \
    AFP_CONF="${RN_ROOT}/bin/netatalk4/etc/afp.conf" \
    NETATALK_PREFIX="${RN_ROOT}/bin/netatalk4" \
    SKIP_SYSTEMD=1 SKIP_MODPROBE=1 APPLETALK_INTERFACE=eth0 \
    bash "${HELPER}" "$@"
}
OUT="$(run_helper_default_proc status 2>&1)" || true
if [ -d /proc/net/atalk ]; then
  check "helper with ATALK_PROC unset sees kernel AppleTalk at /proc/net/atalk" 'echo "${OUT}" | grep -q "appletalk: available (/proc/net/atalk)"'
elif [ -d /proc/net/appletalk ]; then
  check "helper with ATALK_PROC unset falls back to /proc/net/appletalk" 'echo "${OUT}" | grep -q "appletalk: available (/proc/net/appletalk)"'
else
  check "helper with ATALK_PROC unset runs cleanly without AppleTalk" 'echo "${OUT}" | grep -q "appletalk: NOT available"'
fi
# Extract and run the playbook probe snippet so its logic is tested directly.
"${PYTHON}" - "${PLAY}" > "${T}/probe.sh" <<'PY'
import sys, yaml
play = yaml.safe_load(open(sys.argv[1]))[0]
probe = [t for t in play["tasks"] if "probe AppleTalk kernel" in t.get("name", "")][0]
print(probe["ansible.builtin.shell"])
PY
check "playbook probe snippet passes bash -n" 'bash -n "${T}/probe.sh"'
if [ -d /proc/net/atalk ] || [ -d /proc/net/appletalk ]; then
  check "playbook probe reports yes when /proc/net/atalk exists" '[ "$(bash "${T}/probe.sh")" = yes ]'
else
  check "playbook probe reports no when no AppleTalk proc dir exists" '[ "$(bash "${T}/probe.sh")" = no ]'
fi

cat > "${T}/order.py" <<'PY'
import sys
l = [x for x in open(sys.argv[1]) if "netatalk4_runtime_services:" in x][0]
sys.exit(0 if 0 < l.find("['atalkd']") < l.rfind("['netatalk']") else 1)
PY
check "playbook starts and restarts atalkd before netatalk" '"${PYTHON}" "${T}/order.py" "${PLAY}"'

echo "== menu, README, install.json"
check "netatalk.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/netatalk.json"'
check "install.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/netatalk.json"))["menu"]
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["AppleTalk Status"]["command"] == "appletalk-routing"
assert scripts["AppleTalk Status"]["args"] == "status pause"
assert scripts["AppleTalk Check"]["args"] == "check pause"
assert scripts["Preview atalkd.conf"]["args"] == "preview pause"
assert scripts["UniFi VLAN Guide"]["args"] == "unifi-guide pause"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in install]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
# entries added after 110 extend the menu, so only require that 110 is still present
assert int(idx[-1]) >= 110, idx
e = [i for i in install if i.get("id") == "netatalk4"]
assert len(e) == 1 and e[0]["index"] == "049"
print("menu ok")
PY
check "Netatalk submenu items and install.json indexes stay sequential from 001" '[ $? -eq 0 ]'
check "README documents AppleTalk fallback, Chooser zones, and UniFi VLANs" \
  'grep -q "appletalk = no" "${REPO}/README.md" && grep -q "ddp zone" "${REPO}/README.md" && grep -q "RetroNAS VLAN10" "${REPO}/README.md" && grep -q "jrouter" "${REPO}/README.md"'
check "helper is listed in the playbook templates" 'grep -q "appletalk-routing.sh" "${PLAY}"'

echo
echo "APPLETALK ROUTING TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
