#!/bin/bash
#
# Offline test for the RetroNAS FidoNet / fsxNet module.
# Renders templates, checks YAML / Ansible syntax, menu JSON, systemd /
# firewalld units, the non-interactive setup CLI, 0600 password files,
# and docs. No uplink, modem, or root is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-fidonet.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_fidonet"
PLAY="${REPO}/ansible/install_fidonet.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
cleanup() { rm -rf "${T}"; }
trap cleanup EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
SHARE="${RN_PATH}/fidonet"
CONFDIR="${T}/etc/retronas/fidonet"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" "${SHARE}" "${CONFDIR}"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${SHARE}" "${CONFDIR}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, share, confdir, extra = sys.argv[1:8]
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    fidonet_path=share,
    fidonet_address="2:2/0.0",
    fidonet_domain="fidonet",
    fidonet_sysname="RetroNAS",
    fidonet_sysop="Sysop",
    fidonet_location="LAN",
    fidonet_uplink="",
    fidonet_uplink_host="",
    fidonet_uplink_port=24554,
    fidonet_port=24554,
    fidonet_poll_minutes=30,
    fidonet_retro_zone=False,
    fidonet_dialup_enable=False,
    fidonet_modem_enable=False,
    fidonet_serial_device="/dev/ttyUSB0",
    fidonet_serial_baud=57600,
    fidonet_bbs_link="",
    fidonet_confdir=confdir,
    fidonet_prefix=root + "/husky",
    fidonet_src=root + "/src/husky",
    fidonet_hpt_version="20261127",
    fidonet_hpt_sha256="a493014d8d206c45f4f91e4058a585329b89933cd9be0e1b6a362c808948150e",
    fidonet_hpt_tarball="https://github.com/huskyproject/hpt/releases/download/v1.9-20261127/husky-all-1.9-source-20261127.zip",
    retronas_fidonet_port=24554,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper renders" 'render "${TPL}/retronas-fidonet.j2" "${RN_ROOT}/bin/retronas-fidonet"'
check "menu wrapper renders" 'render "${TPL}/retronas-fidonet.sh.j2" "${T}/retronas-fidonet.sh"'
check "install script renders" 'render "${TPL}/install_fidonet.sh.j2" "${T}/install_fidonet.sh"'
check "config renders" 'render "${TPL}/fidonet.conf.j2" "${CONFDIR}/fidonet.conf"'
check "binkd unit renders" 'render "${TPL}/retronas-binkd.service.j2" "${T}/retronas-binkd.service"'
check "poll service renders" 'render "${TPL}/retronas-fidonet-poll.service.j2" "${T}/retronas-fidonet-poll.service"'
check "poll timer renders" 'render "${TPL}/retronas-fidonet-poll.timer.j2" "${T}/retronas-fidonet-poll.timer"'
check "ifcico unit renders" 'render "${TPL}/retronas-ifcico.service.j2" "${T}/retronas-ifcico.service"'
check "firewalld xml renders" 'render "${TPL}/retronas-fidonet.xml.j2" "${T}/retronas-fidonet.xml"'
check "zones firewalld xml renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-fidonet.xml.j2" "${T}/zones-fidonet.xml"'
check "share README renders" 'render "${TPL}/README.txt.j2" "${SHARE}/README.txt"'
check "doc template renders" 'render "${TPL}/fidonet.md.j2" "${RN_ROOT}/doc/fidonet.md"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${RN_ROOT}/bin/retronas-fidonet" "${T}/retronas-fidonet.sh" "${T}/install_fidonet.sh" "${CONFDIR}/fidonet.conf" "${T}/retronas-binkd.service" "${T}/retronas-fidonet.xml" "${SHARE}/README.txt"'
check "default vars mention 24554 and share" \
  'grep -q "retronas_fidonet_port: 24554" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "fidonet" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars do not store a session password" \
  '! grep -qi "retronas_fidonet_password" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook pins husky 20261127 and sha256" \
  'grep -q "20261127" "${PLAY}" && grep -q "a493014d8d206c45f4f91e4058a585329b89933cd9be0e1b6a362c808948150e" "${PLAY}"'
check "playbook installs binkd and builds hpt" \
  'grep -q -- "- binkd" "${PLAY}" && grep -q "install_fidonet.sh" "${PLAY}"'
check "playbook opens modern zone and treats retro as optional" \
  'grep -q "zone: modern, service: retronas-fidonet" "${PLAY}" && grep -q "fidonet_retro_zone" "${PLAY}"'
check "playbook is VM-safe about a missing serial device" \
  'grep -q "Serial device is optional on a VM" "${PLAY}"'

echo "== syntax"
chmod 755 "${RN_ROOT}/bin/retronas-fidonet" "${T}/retronas-fidonet.sh" "${T}/install_fidonet.sh"
check "helper compiles" '"${PYTHON}" -m py_compile "${RN_ROOT}/bin/retronas-fidonet"'
check "menu wrapper bash -n" 'bash -n "${T}/retronas-fidonet.sh"'
check "install script bash -n" 'bash -n "${T}/install_fidonet.sh"'
check "playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "firewalld-zones playbook is valid YAML" \
  '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  if (cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_fidonet.yml >/dev/null 2>"${T}/syntax.err"); then
    ok "ansible-playbook --syntax-check install_fidonet.yml"
  elif grep -qiE "couldn't resolve|collection.*not found|ansible.posix" "${T}/syntax.err"; then
    skip "ansible collections unavailable for install_fidonet.yml syntax-check"
  else
    cat "${T}/syntax.err"
    fail "ansible-playbook --syntax-check install_fidonet.yml"
  fi
  if (cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err"); then
    ok "ansible-playbook --syntax-check install_firewalld-zones.yml"
  elif grep -qiE "couldn't resolve|collection.*not found|ansible.posix" "${T}/syntax-zones.err"; then
    skip "ansible collections unavailable for install_firewalld-zones.yml syntax-check"
  else
    cat "${T}/syntax-zones.err"
    fail "ansible-playbook --syntax-check install_firewalld-zones.yml"
  fi
else
  skip "ansible-playbook not found"
fi
if command -v shellcheck >/dev/null 2>&1; then
  check "menu wrapper passes shellcheck" 'shellcheck -S warning "${T}/retronas-fidonet.sh"'
  check "install script passes shellcheck" 'shellcheck -S warning "${T}/install_fidonet.sh"'
else
  skip "shellcheck not installed"
fi

echo "== unit, firewall, menu"
check "binkd unit starts with our config" \
  'grep -q "binkd.cfg" "${T}/retronas-binkd.service" && grep -q "^User=retronas$" "${T}/retronas-binkd.service"'
check "poll timer is persistent" \
  'grep -q "OnUnitActiveSec=30min" "${T}/retronas-fidonet-poll.timer" && grep -q "Persistent=true" "${T}/retronas-fidonet-poll.timer"'
check "firewall xml opens 24554/tcp" \
  'grep -q "port=\"24554\"" "${T}/retronas-fidonet.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-fidonet.xml"'
check "zones firewall xml opens 24554/tcp" 'grep -q "port=\"24554\"" "${T}/zones-fidonet.xml"'
check "firewalld-zones lists retronas-fidonet.xml" 'grep -q "retronas-fidonet.xml" "${ZONES}"'
check "firewalld-zones reopens modern BinkP and optional retro marker" \
  'grep -q "retronas-binkd.service" "${ZONES}" && grep -q "retro-zone.enabled" "${ZONES}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify binkd unit" \
    '! systemd-analyze verify "${T}/retronas-binkd.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "fidonet"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "168", matches[0]
assert any(i["id"] == "jp_disk_bridge" and i["index"] == "166" for i in items)
assert any(i["id"] == "retronas_api" and i["index"] == "167" for i in items)
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "fidonet", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/fidonet.json"))["menu"]
assert sub["id"] == "fidonet"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "fidonet"
assert os.path.exists(repo + "/ansible/install_fidonet.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "poll pause", "toss pause", "onboard pause", "client-info pause", "list-serial pause", "bbs-link pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "script":
        assert i["command"] == "retronas-fidonet"
        assert "." not in i["command"]
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-binkd", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-fidonet.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "fidonet"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"modern"}
readme = open(repo + "/README.md").read()
assert "Optional: FidoNet" in readme
assert "tests/test-fidonet.sh" in readme
doc = open(repo + "/doc/fidonet.md").read()
assert "binkd" in doc and "hpt" in doc and "fsxNet" in doc
assert "https://fsxnet.nz/" in doc and "https://www.fidonet.org/joinfido.html" in doc
assert "GoldED+" in doc and "dialin-ppp" in doc
PY
}
check "install.json index 168 and fidonet.json" t_menu

echo "== CLI wizard"
PASSFILE="${T}/session.pass"
printf '%s\n' 'unit-test-session' > "${PASSFILE}"
chmod 0600 "${PASSFILE}"
run_cli() {
  FIDONET_RN_ROOT="${RN_ROOT}" \
  FIDONET_SHARE="${SHARE}" \
  FIDONET_CONFDIR="${CONFDIR}" \
  FIDONET_SKIP_SYSTEMD=1 \
  FIDONET_HPT="${T}/missing-hpt" \
  FIDONET_BINKD="${T}/missing-binkd" \
  "${PYTHON}" "${RN_ROOT}/bin/retronas-fidonet" "$@"
}
check "setup writes node config" \
  'run_cli setup --address 21:1/123.4 --uplink 21:1/100 --uplink-host net1.fsxnet.nz --uplink-port 24554 --domain fsxnet --sysop "Test Sysop" --password-file "${PASSFILE}" --dialup --bbs-link generic'
check "password file is mode 0600" \
  '[ "$(stat -c %a "${CONFDIR}/session.password")" = "600" ]'
check "binkd.cfg is mode 0600" \
  '[ "$(stat -c %a "${CONFDIR}/binkd.cfg")" = "600" ]'
check "hpt config is mode 0600" \
  '[ "$(stat -c %a "${CONFDIR}/config")" = "600" ]'
check "binkd.cfg has address, uplink, and BinkP port" \
  'grep -q "address 21:1/123.4@fsxnet" "${CONFDIR}/binkd.cfg" && grep -q "node 21:1/100@fsxnet" "${CONFDIR}/binkd.cfg" && grep -q "iport 24554" "${CONFDIR}/binkd.cfg"'
check "binkd.cfg contains the session password" \
  'grep -q "unit-test-session" "${CONFDIR}/binkd.cfg"'
check "fidonet.conf does not contain the session password" \
  '! grep -q "unit-test-session" "${CONFDIR}/fidonet.conf"'
check "hpt config uses JAM areas" \
  'grep -q "\-b jam" "${CONFDIR}/config" && grep -q "echoarea RETRONAS" "${CONFDIR}/config"'
check "GoldED snippet is on the share" \
  'grep -q "GoldED" "${SHARE}/golded/golded.cfg" && grep -q "21:1/123.4" "${SHARE}/golded/golded.cfg"'
check "status hides the password" \
  'OUT="$(run_cli status)" && echo "${OUT}" | grep -q "21:1/123.4@fsxnet" && ! echo "${OUT}" | grep -q "unit-test-session"'
check "check-config accepts the rendered files" 'run_cli check-config'
check "onboard cites fsxNet and FidoNet sources" \
  'OUT="$(run_cli onboard)" && echo "${OUT}" | grep -q "https://fsxnet.nz/" && echo "${OUT}" | grep -q "fidonet.org"'
check "client-info mentions GoldED+ and dial-up" \
  'OUT="$(run_cli client-info)" && echo "${OUT}" | grep -q "GoldED+" && echo "${OUT}" | grep -q "dialin-ppp"'
check "list-serial runs without hardware" \
  'OUT="$(run_cli list-serial)" && echo "${OUT}" | grep -Eq "present|none attached"'
check "bbs-link writes drop notes" \
  'run_cli bbs-link --enable mysticbbs && grep -q "JAM" "${SHARE}/bbs-drop/README.txt"'
check "toss succeeds when hpt is not installed" 'run_cli toss'
check "invalid address is rejected" \
  '! run_cli setup --address not-an-address --password-file "${PASSFILE}"'
check "repo does not contain the test password" \
  '! grep -R "unit-test-session" "${REPO}/ansible" "${REPO}/config" "${REPO}/doc" "${REPO}/README.md"'

echo
echo "FIDONET TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
