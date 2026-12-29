#!/bin/bash
#
# Offline tests for the Dreamcast Broadband Adapter / LAN adapter helper.
# Renders templates, checks drop-ins do not steal UDP 53 or DHCP, runs the
# helper CLI without a Dreamcast, and runs ansible-playbook --syntax-check.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-dreamcast-bba.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_dreamcast_bba"
PLAY="${REPO}/ansible/install_dreamcast_bba.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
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
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" "${RN_ROOT}/etc" \
         "${T}/etc/retronas" "${T}/etc/dnsmasq.d" "${T}/etc/dnsmasq.d/retro" \
         "${T}/etc/unbound/unbound.conf.d" "${T}/share/dreamcast/bba"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    dcbba_path="/data/retronas/dreamcast/bba",
    dcbba_dns_primary="46.101.91.123",
    dcbba_dns_secondary="8.8.8.8",
    dcbba_pso_ip="138.197.20.130",
    dcbba_dcnet_ip="178.156.255.64",
    dcbba_toyracer_ip="209.50.50.129",
    dcbba_listen="10.99.1.1",
    dcbba_http_port=8127,
    dcbba_enable_http=True,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "dreamcast_bba menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/dreamcast_bba.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-dreamcast-bba-http.xml.j2\")
"'
check "install.json has index 170 dreamcast-bba" \
  'grep -q "\"index\": \"170\"" "${REPO}/config/menu/install.json" && grep -q "dreamcast-bba" "${REPO}/config/menu/install.json"'
check "docs cite revival DNS and hardware" \
  'grep -q "46.101.91.123" "${REPO}/doc/dreamcast_bba.md" && grep -q "138.197.20.130" "${REPO}/doc/dreamcast_bba.md" && grep -q "HIT-0400" "${REPO}/doc/dreamcast_bba.md" && grep -q "HIT-0300" "${REPO}/doc/dreamcast_bba.md" && grep -q "PlanetWeb" "${REPO}/doc/dreamcast_bba.md" && grep -q "dcload-ip" "${REPO}/doc/dreamcast_bba.md" && grep -q "retronas-retro" "${REPO}/doc/dreamcast_bba.md"'
check "playbook opens DNS in the retro zone only" \
  '"${PYTHON}" -c "
import yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
rules = v[\"firewalld_rules\"]
assert rules, rules
assert all(r.get(\"zone\") == \"retro\" for r in rules), rules
assert any(r.get(\"service\") == \"dns\" for r in rules), rules
"'
check "zones reapply keeps Dreamcast DNS in retro only" \
  '"${PYTHON}" -c "
import yaml
docs = yaml.safe_load(open(\"${ZONES}\"))
play = [p for p in docs if isinstance(p, dict) and p.get(\"vars\", {}).get(\"firewalld_installed_services\")][0]
svc = [s for s in play[\"vars\"][\"firewalld_installed_services\"] if s[\"name\"] == \"dreamcast_bba\"]
assert svc, \"dreamcast_bba missing from firewalld_installed_services\"
assert all(r[\"zone\"] == \"retro\" for r in svc[0][\"rules\"]), svc
assert any(r[\"service\"] == \"dns\" for r in svc[0][\"rules\"]), svc
"'

echo "== render"
check "helper renders" 'render "${TPL}/retronas-dreamcast-bba.j2" "${RN_ROOT}/bin/retronas-dreamcast-bba"'
check "menu wrapper renders" 'render "${TPL}/dreamcast_bba.sh.j2" "${RN_ROOT}/scripts/dreamcast_bba.sh"'
check "config renders" 'render "${TPL}/dreamcast-bba.conf.j2" "${T}/etc/retronas/dreamcast-bba.conf"'
check "dnsmasq drop-in renders" 'render "${TPL}/retronas-dreamcast-bba-dnsmasq-dropin.conf.j2" "${RN_ROOT}/etc/retronas-dreamcast-bba-dnsmasq-dropin.conf"'
check "dedicated dnsmasq renders" 'render "${TPL}/retronas-dreamcast-bba-dnsmasq.conf.j2" "${T}/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf"'
check "unbound drop-in renders" 'render "${TPL}/retronas-dreamcast-bba-unbound.conf.j2" "${RN_ROOT}/etc/retronas-dreamcast-bba-unbound.conf"'
check "dns unit renders" 'render "${TPL}/retronas-dreamcast-dns.service.j2" "${T}/retronas-dreamcast-dns.service"'
check "http unit renders" 'render "${TPL}/retronas-dreamcast-bba-http.service.j2" "${T}/retronas-dreamcast-bba-http.service"'
check "docs template renders" 'render "${TPL}/dreamcast_bba.md.j2" "${RN_ROOT}/doc/dreamcast_bba.md"'
check "share README renders" 'render "${TPL}/README.txt.j2" "${T}/share/dreamcast/bba/README.txt"'
check "firewalld XML renders" 'render "${TPL}/retronas-dreamcast-bba-http.xml.j2" "${T}/retronas-dreamcast-bba-http.xml"'

chmod 0755 "${RN_ROOT}/bin/retronas-dreamcast-bba" "${RN_ROOT}/scripts/dreamcast_bba.sh"

check "drop-in does not steal port 53 or DHCP" \
  '! grep -E "^(port|listen-address|dhcp-range|interface)=" "${RN_ROOT}/etc/retronas-dreamcast-bba-dnsmasq-dropin.conf" && grep -q "address=/gsproduc.ath.cx/138.197.20.130" "${RN_ROOT}/etc/retronas-dreamcast-bba-dnsmasq-dropin.conf" && grep -q "server=/sega.net/46.101.91.123" "${RN_ROOT}/etc/retronas-dreamcast-bba-dnsmasq-dropin.conf"'
check "dedicated dnsmasq is DNS-only" \
  'grep -q "^port=53" "${T}/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf" && ! grep -q "^dhcp-range=" "${T}/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf" && grep -q "listen-address=10.99.1.1" "${T}/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf"'
check "unbound drop-in has local PSO data" \
  'grep -q "gsproduc.ath.cx" "${RN_ROOT}/etc/retronas-dreamcast-bba-unbound.conf" && grep -q "138.197.20.130" "${RN_ROOT}/etc/retronas-dreamcast-bba-unbound.conf"'
check "HTTP unit uses TCP 8127" 'grep -q "8127" "${T}/retronas-dreamcast-bba-http.service"'
check "DNS unit refuses to start when port 53 is busy" 'grep -q "check-dns" "${T}/retronas-dreamcast-dns.service"'

echo "== helper CLI"
export DCBBA_CONF="${T}/etc/retronas/dreamcast-bba.conf"
export DCBBA_DROPIN_SRC="${RN_ROOT}/etc/retronas-dreamcast-bba-dnsmasq-dropin.conf"
export DCBBA_UNBOUND_SRC="${RN_ROOT}/etc/retronas-dreamcast-bba-unbound.conf"
export DCBBA_DEDICATED_CONF="${T}/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf"
export DNSMASQ_D="${T}/etc/dnsmasq.d"
export DNSMASQ_RETRO_D="${T}/etc/dnsmasq.d/retro"
export UNBOUND_D="${T}/etc/unbound/unbound.conf.d"
export DCBBA_SKIP_SYSTEMD=1
export DCBBA_SKIP_NET=1
export DCBBA_WRITE_DHCP=1

# Point the rendered share at the temp tree after load_conf. The conf file
# still has the default share path; rewrite it for the offline CLI.
sed -i "s|^DCBBA_SHARE=.*|DCBBA_SHARE=\"${T}/share/dreamcast/bba\"|" "${DCBBA_CONF}"

HELPER="${RN_ROOT}/bin/retronas-dreamcast-bba"
check "helper passes bash -n" 'bash -n "${HELPER}" && bash -n "${RN_ROOT}/scripts/dreamcast_bba.sh"'
if command -v shellcheck >/dev/null 2>&1; then
  check "helper passes shellcheck" 'shellcheck -S error "${HELPER}" "${RN_ROOT}/scripts/dreamcast_bba.sh" "${REPO}/scripts/test-dreamcast-bba.sh"'
else
  skip "shellcheck not installed"
fi

check "status is non-interactive" '"${HELPER}" status | grep -q "Dreamcast BBA"'
check "render writes drop-ins" '"${HELPER}" render | grep -q "DEDICATED_DNS="'
check "system drop-in landed" 'test -f "${DNSMASQ_D}/retronas-dreamcast-bba.conf"'
check "retro drop-in landed" 'test -f "${DNSMASQ_RETRO_D}/retronas-dreamcast-bba.conf"'
check "unbound drop-in landed" 'test -f "${UNBOUND_D}/retronas-dreamcast-bba.conf"'
check "rendered drop-in still has no DHCP" '! grep -q "^dhcp-range=" "${DNSMASQ_D}/retronas-dreamcast-bba.conf"'
check "test-servers skips live probes" '"${HELPER}" test-servers | grep -q "SKIP_NET=1"'
check "client-info covers HIT-0300 and POD" '"${HELPER}" client-info | grep -q "HIT-0300" && "${HELPER}" client-info | grep -q "POD SpeedZone"'
check "browser-info covers DreamKey and PlanetWeb" '"${HELPER}" browser-info | grep -q "DreamKey" && "${HELPER}" browser-info | grep -q "PlanetWeb Browser 3.0"'
check "dhcp-reserve prints a Sega OUI line" '"${HELPER}" dhcp-reserve | grep -q "00:D0:F1"'
check "dhcp-reserve writes a reservation" '"${HELPER}" dhcp-reserve 00:D0:F1:12:34:56 10.99.1.98 | grep -q "dhcp-host=00:D0:F1:12:34:56,10.99.1.98,dreamcast-bba" && grep -q "dhcp-host=00:D0:F1:12:34:56,10.99.1.98,dreamcast-bba" "${DNSMASQ_RETRO_D}/retronas-dreamcast-bba-dhcp.conf"'
check "prepare-netboot stages folders" '"${HELPER}" prepare-netboot | grep -q "Staged" && test -d "${T}/share/dreamcast/bba/dcload" && grep -q "dc-tool-ip" "${T}/share/dreamcast/bba/docs/dcload-ip.txt"'
check "menu wrapper repeats the first argument" '"${RN_ROOT}/scripts/dreamcast_bba.sh" status status | grep -q "Dreamcast BBA"'
check "unknown command fails" '! "${HELPER}" not-a-command >/dev/null 2>&1'

echo "== ansible"
if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
  cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
  CLEAN_VARS=1
else
  CLEAN_VARS=0
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1; then
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && ANSIBLE_LOCAL_TEMP="${T}/ansible-local" ANSIBLE_LOG_PATH="${T}/ansible.log" "${ANSIBLE_PLAYBOOK}" --syntax-check install_dreamcast_bba.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not installed"
fi
if [ "${CLEAN_VARS}" -eq 1 ]; then
  rm -f "${REPO}/ansible/retronas_vars.yml"
fi

echo
echo "${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
test "${FAIL}" -eq 0
