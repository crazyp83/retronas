#!/bin/bash
#
# Offline tests for the WFC-pi Nintendo DS / Wii / vWii revival AP:
# YAML / JSON, Ansible syntax, template rendering, helper CLI (VM skip,
# isolation refusals, set-dns, client-info), systemd units, firewalld
# service / zone files, menu JSON, and documentation.
#
# No root, hostapd, or Wi-Fi adapter is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-wfc-pi.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_wfc_pi"
PLAY="${REPO}/ansible/install_wfc_pi.yml"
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_root="/opt/retronas",
    wfc_wifi_iface="",
    wfc_ssid="WFC-pi",
    wfc_channel=6,
    wfc_country="AU",
    wfc_hwmode="g",
    wfc_security="open",
    wfc_wep_key="",
    wfc_ip="10.99.3.1",
    wfc_prefix=24,
    wfc_dhcp_start="10.99.3.50",
    wfc_dhcp_end="10.99.3.150",
    wfc_dns_primary="178.62.43.212",
    wfc_dns_secondary="95.217.77.181",
    wfc_mac_filter="",
    wfc_reserved_ifaces="eth0 wlan0",
    wfc_isolate=True,
)
ctx.update(json.loads(extra))
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "wfc_pi menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/wfc_pi.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-wfc-pi.xml.j2\")
assert os.path.exists(\"${TPL}/retronas-wfc.xml.j2\")
"'
check "defaults use Kaeru / Wiimmfi DNS and an empty iface" \
  'grep -q "retronas_wfc_dns_primary: \"178.62.43.212\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_wfc_dns_secondary: \"95.217.77.181\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_wfc_wifi_iface: \"\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "defaults do not contain a WEP secret" \
  'grep -q "retronas_wfc_wep_key: \"\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook installs hostapd, dnsmasq, and iw" \
  'grep -q -- "- hostapd" "${PLAY}" && grep -q -- "- dnsmasq" "${PLAY}" && grep -q -- "- iw" "${PLAY}"'
check "playbook skips hostapd when no Wi-Fi is present" \
  'grep -q "skip hostapd when no usable Wi-Fi" "${PLAY}" && grep -q "wfc_wifi_present" "${PLAY}"'
check "playbook refuses a reserved LAN interface" \
  'grep -q "refuse a LAN / reserved interface" "${PLAY}" && grep -q "never placed on the main LAN" "${PLAY}"'
check "helper is installed to /opt/retronas/bin/retronas-wfc-pi" \
  'grep -q "retronas-wfc-pi" "${PLAY}" && grep -q "dest: \"{{ retronas_root }}/bin\"" "${PLAY}"'

echo "== render default vars"
check "helper renders"                 'render "${TPL}/retronas-wfc-pi.j2" "${T}/retronas-wfc-pi"'
check "menu wrapper renders"           'render "${TPL}/wfc_pi.sh.j2" "${T}/wfc_pi.sh"'
check "wfc-pi.conf renders"            'render "${TPL}/wfc-pi.conf.j2" "${T}/wfc-pi.conf"'
check "hostapd conf renders"           'render "${TPL}/retronas-wfc.conf.j2" "${T}/retronas-wfc.conf"'
check "dnsmasq conf renders"           'render "${TPL}/wfc-pi-dnsmasq.conf.j2" "${T}/wfc-pi-dnsmasq.conf"'
check "hostapd unit renders"           'render "${TPL}/retronas-wfc-hostapd.service.j2" "${T}/retronas-wfc-hostapd.service"'
check "dnsmasq unit renders"           'render "${TPL}/retronas-wfc-dnsmasq.service.j2" "${T}/retronas-wfc-dnsmasq.service"'
check "firewalld service renders"      'render "${TPL}/retronas-wfc-pi.xml.j2" "${T}/retronas-wfc-pi.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-wfc-pi.xml.j2" "${T}/retronas-wfc-pi-zones.xml"'
check "firewalld zone renders"         'render "${TPL}/retronas-wfc.xml.j2" "${T}/retronas-wfc.xml"'
check "wfc_to_modern policy renders"   'render "${TPL}/wfc_to_modern.xml.j2" "${T}/wfc_to_modern.xml"'
check "wfc_to_retro policy renders"    'render "${TPL}/wfc_to_retro.xml.j2" "${T}/wfc_to_retro.xml"'
check "modern_to_wfc policy renders"   'render "${TPL}/modern_to_wfc.xml.j2" "${T}/modern_to_wfc.xml"'
check "mac accept list renders"        'render "${TPL}/retronas-wfc.accept.j2" "${T}/retronas-wfc.accept"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-wfc-pi" "${T}/wfc-pi.conf" "${T}/retronas-wfc.conf" "${T}/wfc-pi-dnsmasq.conf" "${T}/retronas-wfc-hostapd.service" "${T}/retronas-wfc-dnsmasq.service"'

echo "== rendered configs"
check "hostapd is 2.4 GHz open AP with client isolation" \
  'grep -q "^hw_mode=g$" "${T}/retronas-wfc.conf" && grep -q "^auth_algs=1$" "${T}/retronas-wfc.conf" && grep -q "^ap_isolate=1$" "${T}/retronas-wfc.conf" && grep -q "^ieee80211n=0$" "${T}/retronas-wfc.conf" && ! grep -q "^wpa=" "${T}/retronas-wfc.conf"'
check "dnsmasq binds the AP address and forwards to Kaeru / Wiimmfi" \
  'grep -q "^listen-address=10.99.3.1$" "${T}/wfc-pi-dnsmasq.conf" && grep -q "^server=178.62.43.212$" "${T}/wfc-pi-dnsmasq.conf" && grep -q "^server=95.217.77.181$" "${T}/wfc-pi-dnsmasq.conf" && grep -q "dhcp-range=10.99.3.50,10.99.3.150" "${T}/wfc-pi-dnsmasq.conf"'
check "dnsmasq gives clients the AP as DNS" \
  'grep -q "dhcp-option=option:dns-server,10.99.3.1" "${T}/wfc-pi-dnsmasq.conf"'
check "hostapd unit will not start without a wireless iface" \
  'grep -q "ConditionPathExistsGlob=/sys/class/net/\*/wireless" "${T}/retronas-wfc-hostapd.service" && grep -q "RestartPreventExitStatus=78" "${T}/retronas-wfc-hostapd.service"'
check "dnsmasq unit is dedicated and not the system dnsmasq" \
  'grep -q "wfc-pi-dnsmasq.conf" "${T}/retronas-wfc-dnsmasq.service" && grep -q "retronas-wfc-dnsmasq.pid" "${T}/retronas-wfc-dnsmasq.service"'
check "firewalld service opens DHCP and DNS" \
  'grep -q "port=\"67\"" "${T}/retronas-wfc-pi.xml" && grep -q "port=\"53\"" "${T}/retronas-wfc-pi.xml" && grep -q "port=\"67\"" "${T}/retronas-wfc-pi-zones.xml"'
check "WFC zone masquerades and stays isolated" \
  'grep -q "<masquerade/>" "${T}/retronas-wfc.xml" && grep -q "Never bridge" "${T}/retronas-wfc.xml"'
check "modern cannot initiate onto the WFC AP" \
  'grep -q "target=\"DROP\"" "${T}/modern_to_wfc.xml" && grep -q "retronas-modern" "${T}/modern_to_wfc.xml"'
check "WFC clients cannot reach the retro LAN" \
  'grep -q "target=\"DROP\"" "${T}/wfc_to_retro.xml"'
check "conf warns against bridging" \
  'grep -qi "never bridge" "${T}/wfc-pi.conf"'

echo "== WEP and MAC filter rendering"
render "${TPL}/retronas-wfc.conf.j2" "${T}/wep.conf" '{"wfc_security":"wep","wfc_wep_key":"abcde","wfc_mac_filter":"00:11:22:33:44:55","wfc_wifi_iface":"wlan1"}'
check "WEP hostapd uses shared-key auth" \
  'grep -q "^auth_algs=2$" "${T}/wep.conf" && grep -q "^wep_key0=abcde$" "${T}/wep.conf"'
check "MAC filter writes an accept list" \
  'grep -q "^macaddr_acl=1$" "${T}/wep.conf" && grep -q "retronas-wfc.accept" "${T}/wep.conf"'
render "${TPL}/retronas-wfc.xml.j2" "${T}/retronas-wfc-wlan1.xml" '{"wfc_wifi_iface":"wlan1"}'
check "zone binds the configured WFC iface" 'grep -q "interface name=\"wlan1\"" "${T}/retronas-wfc-wlan1.xml"'

echo "== syntax"
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_wfc_pi.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi
check "helper passes bash -n" 'bash -n "${T}/retronas-wfc-pi" && bash -n "${T}/wfc_pi.sh"'
if command -v shellcheck >/dev/null 2>&1; then
  check "helper passes shellcheck" 'shellcheck -S warning "${T}/retronas-wfc-pi" "${T}/wfc_pi.sh"'
else
  skip "shellcheck not installed"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify hostapd unit" '! systemd-analyze verify "${T}/retronas-wfc-hostapd.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
  check "systemd-analyze verify dnsmasq unit" '! systemd-analyze verify "${T}/retronas-wfc-dnsmasq.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== helper CLI"
chmod 0755 "${T}/retronas-wfc-pi"
HELPER="${T}/retronas-wfc-pi"
SYS="${T}/sys/class/net"
mkdir -p "${SYS}/eth0" "${SYS}/lo" "${T}/bin" "${T}/etc"
# VM: no wireless
write_conf() {
  cat > "${T}/wfc-pi.conf" <<EOF
WFC_IFACE="${1:-}"
WFC_SSID="WFC-pi"
WFC_CHANNEL="6"
WFC_COUNTRY="AU"
WFC_HWMODE="g"
WFC_SECURITY="open"
WFC_WEP_KEY=""
WFC_IP="10.99.3.1"
WFC_PREFIX="24"
WFC_DHCP_START="10.99.3.50"
WFC_DHCP_END="10.99.3.150"
WFC_DNS_PRIMARY="178.62.43.212"
WFC_DNS_SECONDARY="95.217.77.181"
WFC_MAC_FILTER=""
WFC_RESERVED_IFACES="eth0 wlan0"
WFC_ISOLATE="1"
EOF
}
helper() {
  WFC_PI_CONF="${T}/wfc-pi.conf" \
  WFC_HOSTAPD_CONF="${T}/retronas-wfc.conf" \
  WFC_DNSMASQ_CONF="${T}/wfc-pi-dnsmasq.conf" \
  WFC_MAC_ACCEPT="${T}/retronas-wfc.accept" \
  WFC_LEASES="${T}/retronas-wfc.leases" \
  SYS_CLASS_NET="${SYS}" \
  IW_BIN="${T}/bin/iw" \
  WFC_PI_SKIP_SYSTEMD=1 \
  WFC_PI_SKIP_NET=1 \
    bash "${HELPER}" "$@"
}
write_conf ""
OUT="$(helper status 2>&1)"; RC=$?
check "VM status succeeds and reports no physical Wi-Fi" \
  '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "Physical Wi-Fi: none" && echo "${OUT}" | grep -q "Never bridge"'
OUT="$(helper check 2>&1)"; RC=$?
check "VM check exits 78 and does not fail the install story" \
  '[ "${RC}" -eq 78 ] && echo "${OUT}" | grep -q "No physical Wi-Fi"'
OUT="$(helper start 2>&1)"; RC=$?
check "VM start skips hostapd" \
  '[ "${RC}" -eq 78 ] && echo "${OUT}" | grep -q "Not starting hostapd"'
OUT="$(helper list-ifaces 2>&1)"; RC=$?
check "VM list-ifaces reports none" \
  '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "no wireless interfaces"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "menu duplicated args still run status" 'echo "${OUT}" | grep -q "RetroNAS WFC-pi"'

# Fake a dedicated 2.4 GHz dongle plus a reserved LAN radio and a bridge.
mkdir -p "${SYS}/wlan0/wireless" "${SYS}/wlan1/wireless" "${SYS}/wlan2/wireless" "${SYS}/wlan2/master" "${T}/sys/devices/phy0" "${T}/sys/devices/phy1"
ln -s "${T}/sys/devices/phy0" "${SYS}/wlan0/phy80211"
ln -s "${T}/sys/devices/phy1" "${SYS}/wlan1/phy80211"
ln -s "${T}/sys/devices/phy1" "${SYS}/wlan2/phy80211"
cat > "${T}/bin/iw" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "phy" ]; then
  echo "		* 2412 MHz [1] (20.0 dBm)"
  echo "		* 2437 MHz [6] (20.0 dBm)"
  exit 0
fi
if [ "${1:-}" = "dev" ] && [ "${3:-}" = "station" ]; then
  echo "Station 00:09:bf:11:22:33 (on wlan1)"
  exit 0
fi
exit 1
EOF
chmod 755 "${T}/bin/iw"

write_conf "wlan1"
OUT="$(helper check 2>&1)"; RC=$?
check "dedicated 2.4 GHz dongle passes check" '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "OK: wlan1"'
OUT="$(helper start 2>&1)"; RC=$?
check "start with SKIP_SYSTEMD renders configs" \
  '[ "${RC}" -eq 0 ] && grep -q "^interface=wlan1$" "${T}/retronas-wfc.conf" && grep -q "^interface=wlan1$" "${T}/wfc-pi-dnsmasq.conf"'
OUT="$(helper list-ifaces 2>&1)"; RC=$?
check "list-ifaces shows the dongle, reserved LAN radio, and bridge" \
  '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "wlan1" && echo "${OUT}" | grep -q "RESERVED" && echo "${OUT}" | grep -q "YES"'

write_conf "wlan0"
OUT="$(helper check 2>&1)"; RC=$?
check "reserved LAN Wi-Fi iface is refused" \
  '[ "${RC}" -eq 78 ] && echo "${OUT}" | grep -q "LAN / retro / management"'
write_conf "wlan2"
OUT="$(helper check 2>&1)"; RC=$?
check "bridged iface is refused" \
  '[ "${RC}" -eq 78 ] && echo "${OUT}" | grep -qi "bridged"'
write_conf "eth0"
OUT="$(helper check 2>&1)"; RC=$?
check "wired iface is refused" \
  '[ "${RC}" -eq 78 ] && echo "${OUT}" | grep -q "not a wireless"'

write_conf "wlan1"
OUT="$(helper set-dns 95.217.77.181 178.62.43.212 2>&1)"; RC=$?
check "set-dns writes Wiimmfi primary and re-renders dnsmasq" \
  '[ "${RC}" -eq 0 ] && grep -q "WFC_DNS_PRIMARY=\"95.217.77.181\"" "${T}/wfc-pi.conf" && grep -q "^server=95.217.77.181$" "${T}/wfc-pi-dnsmasq.conf"'
OUT="$(helper set-dns not-an-ip 2>&1)"; RC=$?
check "set-dns rejects a non-IPv4 address" '[ "${RC}" -ne 0 ]'
printf '1234567890 00:09:bf:11:22:33 10.99.3.50 nintendo-ds *\n' > "${T}/retronas-wfc.leases"
OUT="$(helper client-info 2>&1)"; RC=$?
check "client-info shows the lease and station" \
  '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "nintendo-ds" && echo "${OUT}" | grep -q "00:09:bf:11:22:33"'
OUT="$(helper stop 2>&1)"; RC=$?
check "stop succeeds offline" '[ "${RC}" -eq 0 ] && echo "${OUT}" | grep -q "Stopped WFC-pi"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "wfc_pi"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "wfc_pi", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/wfc_pi.json"))["menu"]
assert sub["id"] == "wfc_pi"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "wfc_pi"
assert os.path.exists(repo + "/ansible/install_wfc_pi.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "list-ifaces pause", "client-info pause", "start pause", "stop pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-wfc-pi.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "wfc_pi"]
assert len(z) == 1
PY
}
check "install.json index 124 and wfc_pi.json" t_menu
check "docs cover dongle, DNS, and isolation" \
  'grep -q "USB Wi-Fi dongle" "${REPO}/doc/wfc_pi.md" && grep -q "178.62.43.212" "${REPO}/doc/wfc_pi.md" && grep -qi "never bridge" "${REPO}/doc/wfc_pi.md" && grep -q "Auto-obtain DNS" "${REPO}/doc/wfc_pi.md"'
check "README documents WFC-pi" \
  'grep -q "Optional: WFC-pi" "${REPO}/README.md" && grep -q "test-wfc-pi.sh" "${REPO}/README.md" && grep -q "retronas_wfc_dns_primary" "${REPO}/README.md"'
check "update-retronas_vars.sh adds the WFC keys" \
  'grep -q "retronas_wfc_wifi_iface" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_wfc_dns_primary" "${REPO}/scripts/patch/update-retronas_vars.sh"'

echo
echo "WFC-PI TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
