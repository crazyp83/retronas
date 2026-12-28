#!/bin/bash
#
# Offline tests for Unix Workstation NetBoot (SGI IRIX, Sun SPARC, DEC VAX).
# Renders templates, checks hex-IP math, /etc/ethers and /etc/bootparams
# generation, SGI bootp config, and MOP staging. No root, PROM, or VAX needed.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-workstation-netboot.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_workstation_netboot"
PB="${REPO}/ansible/install_workstation_netboot.yml"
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
WS_ROOT="${RN_PATH}/workstations"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin" \
  "${WS_ROOT}/sgi-irix/boot" "${WS_ROOT}/sgi-irix/inst" \
  "${WS_ROOT}/sun-sparc/tftpboot" "${WS_ROOT}/dec-vax/mop" \
  "${T}/etc/retronas" "${T}/etc/dnsmasq.d" "${T}/tftpboot/mop" \
  "${TFTP_PLACEHOLDER:=${T}/unused}"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${WS_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, wspath, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    workstation_path=wspath,
    workstation_server_ip="192.168.1.1",
    workstation_sun_arch="SUN4M",
    workstation_conf="/etc/retronas/workstation-netboot.conf",
    mopd_bin=root + "/bin/mopd/mopd",
    mopd_src=root + "/src/netbsd-mopd",
    mopd_prefix=root + "/bin/mopd",
    mopd_commit="90674cf227217e85aae00298d0f87e5264ec585c",
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "helper CLI renders" \
  'render "${TPL}/retronas-workstation-netboot.j2" "${T}/retronas-workstation-netboot" && chmod +x "${T}/retronas-workstation-netboot"'
check "menu wrapper renders" \
  'render "${TPL}/workstation-netboot.sh.j2" "${T}/workstation-netboot.sh"'
check "irixboot wrapper renders" \
  'render "${TPL}/irixboot.j2" "${T}/irixboot"'
check "config renders" \
  'render "${TPL}/workstation-netboot.conf.j2" "${T}/workstation-netboot.conf" && grep -q "workstations" "${T}/workstation-netboot.conf"'
check "hosts db renders" \
  'render "${TPL}/workstation-netboot.hosts.j2" "${T}/workstation-netboot.hosts"'
check "sysctl note renders" \
  'render "${TPL}/99-retronas-workstation-netboot.conf.j2" "${T}/sysctl.conf" && grep -q "ip_no_pmtu_disc" "${T}/sysctl.conf" && grep -q "ip_local_port_range" "${T}/sysctl.conf"'
check "firewalld service renders" \
  'render "${TPL}/retronas-workstation-netboot.xml.j2" "${T}/retronas-workstation-netboot.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-workstation-netboot.xml.j2" "${T}/retronas-workstation-netboot-zones.xml"'
check "mopd unit renders" \
  'render "${TPL}/retronas-mopd.service.j2" "${T}/retronas-mopd.service"'
check "bootp unit renders" \
  'render "${TPL}/retronas-irix-bootp.service.j2" "${T}/retronas-irix-bootp.service"'
check "rebuild unit renders" \
  'render "${TPL}/retronas-workstation-netboot.service.j2" "${T}/retronas-workstation-netboot.service"'
check "mopd build script renders" \
  'render "${TPL}/install_workstation_netboot.sh.j2" "${T}/install_workstation_netboot.sh" && grep -q "Makefile.linux" "${T}/install_workstation_netboot.sh" && grep -q "__GLIBC__" "${T}/install_workstation_netboot.sh"'
check "SGI README renders" \
  'render "${TPL}/README-sgi.txt.j2" "${T}/README-sgi.txt"'
check "Sun README renders" \
  'render "${TPL}/README-sun.txt.j2" "${T}/README-sun.txt"'
check "VAX README renders" \
  'render "${TPL}/README-vax.txt.j2" "${T}/README-vax.txt"'
check "rendered files have no leftover jinja" \
  '! grep -q "{{" "${T}/retronas-workstation-netboot" "${T}/workstation-netboot.conf" "${T}/retronas-mopd.service" "${T}/install_workstation_netboot.sh"'

echo "== firewalld ports"
check "firewalld XML opens UDP 67 69 111 635" \
  'grep -q "port=\"67\"" "${T}/retronas-workstation-netboot.xml" && grep -q "port=\"69\"" "${T}/retronas-workstation-netboot.xml" && grep -q "port=\"111\"" "${T}/retronas-workstation-netboot.xml" && grep -q "port=\"635\"" "${T}/retronas-workstation-netboot.xml"'
check "zones firewalld XML opens the same UDP ports" \
  'grep -q "protocol=\"udp\" port=\"67\"" "${T}/retronas-workstation-netboot-zones.xml" && grep -q "port=\"635\"" "${T}/retronas-workstation-netboot-zones.xml"'

echo "== helper syntax"
check "helper scripts pass bash -n" \
  'bash -n "${T}/retronas-workstation-netboot" && bash -n "${T}/workstation-netboot.sh" && bash -n "${T}/irixboot" && bash -n "${T}/install_workstation_netboot.sh" && bash -n "${REPO}/scripts/test-workstation-netboot.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning -e SC1090,SC2034,SC2016 "${T}/retronas-workstation-netboot" "${T}/install_workstation_netboot.sh"'
else
  skip "shellcheck not installed"
fi

# Isolated protocol files for rebuild tests
export WSNB_CONF="${T}/workstation-netboot.conf"
export WSNB_WS_ROOT="${WS_ROOT}"
export WSNB_TFTP_ROOT="${RN_PATH}"
export WSNB_UNIX_TFTPBOOT="${T}/tftpboot"
export WSNB_MOP_DIR="${T}/tftpboot/mop"
export WSNB_SERVER_IP="192.168.1.1"
export WSNB_SUN_ARCH="SUN4M"
export WSNB_HOSTS_DB="${T}/etc/retronas/workstation-netboot.hosts"
export WSNB_BOOTPTAB="${T}/etc/bootptab"
export WSNB_DNSMASQ_DROPIN="${T}/etc/dnsmasq.d/retronas-workstation-netboot.conf"
export WSNB_ETHERS="${T}/etc/ethers"
export WSNB_BOOTPARAMS="${T}/etc/bootparams"
export WSNB_SYS_HOSTS="${T}/etc/hosts"
export WSNB_SUN_NFS_ROOT="${WS_ROOT}/sun-sparc"
export WSNB_IRIX_INST="${WS_ROOT}/sgi-irix/inst"
export WSNB_SKIP_SYSTEMD=1
HELPER="${T}/retronas-workstation-netboot"

printf 'inetboot-image\n' > "${WS_ROOT}/sun-sparc/tftpboot/inetboot"
printf 'sash-image\n' > "${WS_ROOT}/sgi-irix/boot/sash"
printf 'mop-image\n' > "${WS_ROOT}/dec-vax/mop/boot.mop"
: > "${T}/etc/ethers"
: > "${T}/etc/bootparams"
: > "${T}/etc/hosts"
cp "${T}/workstation-netboot.hosts" "${WSNB_HOSTS_DB}"

echo "== hex-IP symlink math"
check "192.168.1.100 encodes as C0A80164" \
  'bash -c "ip_to_hex() { local a b c d; IFS=. read -r a b c d <<< \"\$1\"; printf \"%02X%02X%02X%02X\" \"\$a\" \"\$b\" \"\$c\" \"\$d\"; }; [ \"\$(ip_to_hex 192.168.1.100)\" = C0A80164 ]"'
check "10.99.1.1 encodes as 0A630101" \
  'bash -c "ip_to_hex() { local a b c d; IFS=. read -r a b c d <<< \"\$1\"; printf \"%02X%02X%02X%02X\" \"\$a\" \"\$b\" \"\$c\" \"\$d\"; }; [ \"\$(ip_to_hex 10.99.1.1)\" = 0A630101 ]"'

echo "== add-host / rebuild"
check "add SGI host" \
  'bash "${HELPER}" add-host sgi indy 08:00:69:12:34:56 192.168.1.50 workstations/sgi-irix/boot/sash'
check "add Sun host" \
  'bash "${HELPER}" add-host sun ss20 08:00:20:12:34:56 192.168.1.100 inetboot SUN4M'
check "add VAX host" \
  'bash "${HELPER}" add-host vax vax4000 08:00:2b:12:34:56 192.168.1.52 boot.mop'
check "list-hosts shows all three families" \
  'bash "${HELPER}" list-hosts | grep -q "indy" && bash "${HELPER}" list-hosts | grep -q "ss20" && bash "${HELPER}" list-hosts | grep -q "vax4000"'
check "SGI bootptab has the Indy MAC and boot file" \
  'grep -q "indy:" "${WSNB_BOOTPTAB}" && grep -q "080069123456" "${WSNB_BOOTPTAB}" && grep -q "192.168.1.50" "${WSNB_BOOTPTAB}" && grep -q "workstations/sgi-irix/boot/sash" "${WSNB_BOOTPTAB}"'
check "SGI dnsmasq drop-in has dhcp-host and dhcp-boot" \
  'grep -q "dhcp-host=08:00:69:12:34:56,192.168.1.50,indy" "${WSNB_DNSMASQ_DROPIN}" && grep -q "dhcp-boot=tag:indy" "${WSNB_DNSMASQ_DROPIN}"'
check "/etc/ethers has the Sun MAC and hostname" \
  'grep -q "08:00:20:12:34:56 ss20" "${WSNB_ETHERS}"'
check "/etc/bootparams has the Sun NFS root" \
  'grep -q "ss20 root=192.168.1.1:${WS_ROOT}/sun-sparc/ss20/root" "${WSNB_BOOTPARAMS}"'
check "hex-IP symlink C0A80164.SUN4M exists in the TFTP root" \
  '[ -L "${RN_PATH}/C0A80164.SUN4M" ] && [ -L "${RN_PATH}/C0A80164" ]'
check "hex-IP symlink also staged in /tftpboot" \
  '[ -L "${T}/tftpboot/C0A80164.SUN4M" ]'
check "MOP staging writes lowercase MAC.SYS" \
  '[ -L "${T}/tftpboot/mop/08002b123456.SYS" ] || [ -e "${T}/tftpboot/mop/08002b123456.SYS" ]'
check "MOP drop-folder image is staged" \
  '[ -e "${T}/tftpboot/mop/boot.mop" ]'
check "rebuild is idempotent" \
  'bash "${HELPER}" rebuild && grep -q "ss20" "${WSNB_ETHERS}" && [ "$(grep -c "ss20" "${WSNB_BOOTPARAMS}")" -eq 1 ]'
check "remove-host drops the Sun client from ethers" \
  'bash "${HELPER}" remove-host ss20 && ! grep -q " ss20 " "${WSNB_ETHERS}" && ! grep -Eq "^sun ss20 " "${WSNB_HOSTS_DB}"'
check "status prints SGI sysctl note and hex example" \
  'bash "${HELPER}" status | grep -q "ip_no_pmtu_disc" && bash "${HELPER}" status | grep -q "C0A80164.SUN4M"'
check "client-info mentions bootp, boot net, and B ESA0" \
  'bash "${HELPER}" client-info | grep -q "bootp():" && bash "${HELPER}" client-info | grep -q "boot net" && bash "${HELPER}" client-info | grep -q "B ESA0"'
check "duplicated status status pause still prints the banner" \
  'bash "${HELPER}" status status pause </dev/null | grep -q "Workstation NetBoot"'
check "add-host rejects a bad MAC" \
  '! bash "${HELPER}" add-host sgi bad 08:00:69 192.168.1.60 sash'
check "add-host rejects a bad type" \
  '! bash "${HELPER}" add-host amiga a1 08:00:69:00:00:01 192.168.1.61 sash'
check "help lists add-host and rebuild" \
  'bash "${HELPER}" help | grep -q add-host && bash "${HELPER}" help | grep -q rebuild'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
docs = yaml.safe_load(open(repo + "/ansible/install_workstation_netboot.yml"))
play = [p for p in docs if isinstance(p, dict) and "vars" in p][0]
v = play["vars"]
assert v["my_file"] == "install_workstation_netboot"
assert v["mopd_commit"] == "90674cf227217e85aae00298d0f87e5264ec585c"
assert "bootp" in v["packages"] and "rarpd" in v["packages"] and "bootparamd" in v["packages"]
assert "python3" in v["packages"] and "gcc" in v["packages"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-workstation-netboot"}
conf = [t for t in v["templates"] if t["name"] == "workstation-netboot.conf"][0]
assert conf["force"] == "no"
assert conf["dest"] == "/etc/retronas"
cli = [t for t in v["templates"] if t["name"] == "retronas-workstation-netboot"][0]
assert cli["dest"] == "{{ retronas_root }}/bin"
text = open(repo + "/ansible/install_workstation_netboot.yml").read()
assert "install_tftpd-hpa.yml" in text
assert "ip_no_pmtu_disc" in text
assert "/tftpboot/mop" in text
assert "workstations" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-workstation-netboot.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "workstation_netboot"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_workstation_netboot_path", "retronas_workstation_sun_arch"):
    assert key in defaults, key
upd = open(repo + "/scripts/patch/update-retronas_vars.sh").read()
assert "retronas_workstation_netboot_path" in upd
readme = open(repo + "/README.md").read()
assert "Workstation NetBoot" in readme and "bootp():" in readme
doc = open(repo + "/doc/workstation_netboot.md").read()
assert "bootp():" in doc and "boot net" in doc and "B ESA0" in doc
assert "ip_no_pmtu_disc" in doc and "C0A80164.SUN4M" in doc
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "workstation_netboot"]
assert len(entry) == 1 and entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3 and entry[0]["type"] == "dialog"
sub = json.load(open(repo + "/config/menu/workstation_netboot.json"))["menu"]
assert sub["id"] == "workstation_netboot" and sub["items"][0]["command"] == "EXIT_OK"
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "workstation-netboot"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_workstation_netboot/workstation-netboot.sh.j2")
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults, README and doc" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 130" \
  'grep -q "\"index\": \"130\"" "${REPO}/config/menu/install.json" && grep -q "\"command\": \"workstation_netboot\"" "${REPO}/config/menu/install.json"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_workstation_netboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_workstation_netboot.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo
echo "WORKSTATION NETBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
