#!/bin/bash
#
# Offline test suite for the RetroNAS PLIP (IP over Parallel Port) module.
# Renders templates, exercises the helper CLI with mock parport / ip / iptables
# / modprobe, checks VM-safe missing hardware, DOS Crynwr + mTCP output,
# LapLink documentation, menu JSON, Ansible syntax, the systemd unit, and
# ShellCheck. No root and no physical parallel port are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook tests/test-plip.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_plip"
PLAY="${REPO}/ansible/install_plip.yml"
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
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" \
  "${T}/sys/class/parport" "${T}/sys/class/net" "${T}/proc/parport" \
  "${T}/dev" "${T}/bin" "${T}/state"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" <<'PY'
import sys, jinja2
src, dest, root = sys.argv[1:4]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_path="/data/retronas",
    plip_local_ip="192.168.77.1",
    plip_peer_ip="192.168.77.2",
    plip_prefix=30,
    plip_iface="plip0",
    plip_parport="parport0",
    plip_irq=7,
    plip_ioaddr="0x378",
    plip_packetint="0x60",
    plip_nat=True,
    plip_dns="8.8.8.8",
    plip_mtu=1500,
    plip_wan_iface="",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in retronas-plip retronas-plip.sh retronas-plip.service plip.conf retronas-plip-sysctl.conf plip.md
do
  check "${NAME} renders" 'render "${TPL}/${NAME}.j2" "${T}/${NAME}"'
done
HELPER="${T}/retronas-plip"
chmod 0755 "${HELPER}" "${T}/retronas-plip.sh"
cp "${T}/plip.conf" "${T}/plip.conf.rendered"

echo "== syntax and templates"
check "helper passes bash -n" 'bash -n "${HELPER}"'
check "menu wrapper passes bash -n" 'bash -n "${T}/retronas-plip.sh"'
check "conf is KEY=value" '! grep -vE "^(#.*|[A-Z0-9_]+=\"[^\"]*\"|)$" "${T}/plip.conf"'
check "conf defaults to 192.168.77.1 / 192.168.77.2" 'grep -q "^LOCAL_IP=\"192.168.77.1\"$" "${T}/plip.conf" && grep -q "^PEER_IP=\"192.168.77.2\"$" "${T}/plip.conf"'
check "conf names plip0 and parport0" 'grep -q "^IFACE=\"plip0\"$" "${T}/plip.conf" && grep -q "^PARPORT=\"parport0\"$" "${T}/plip.conf"'
check "conf enables NAT" 'grep -q "^NAT=\"yes\"$" "${T}/plip.conf"'
check "sysctl enables IPv4 forwarding" 'grep -q "^net.ipv4.ip_forward = 1$" "${T}/retronas-plip-sysctl.conf"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper passes shellcheck" 'shellcheck -S warning "${HELPER}"'
  check "menu wrapper passes shellcheck" 'shellcheck -S warning "${T}/retronas-plip.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  cat > "${T}/ansible.cfg" <<EOF
[defaults]
inventory = localhost,
roles_path = ${REPO}/ansible/roles
retry_files_enabled = False
EOF
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_plip.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== systemd unit"
U="${T}/retronas-plip.service"
check "oneshot RemainAfterExit" 'grep -q "^Type=oneshot$" "${U}" && grep -q "^RemainAfterExit=yes$" "${U}"'
check "starts and stops the helper" 'grep -q "^ExecStart=${RN_ROOT}/bin/retronas-plip up$" "${U}" && grep -q "^ExecStop=${RN_ROOT}/bin/retronas-plip down$" "${U}"'
check "does not restart in a loop" 'grep -q "^Restart=no$" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  sed -e 's#^\(Exec[A-Za-z]*=-\{0,1\}\)[^ ]*#\1/bin/true#' "${U}" > "${T}/verify-plip.service"
  check "systemd-analyze finds no unknown settings" '! systemd-analyze verify "${T}/verify-plip.service" 2>&1 | grep "verify-plip.service:.*\(Unknown\|Failed\|Invalid\)"'
else
  skip "systemd-analyze not installed"
fi

echo "== menu JSON, playbook, docs"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i.get("id") == "plip"]
assert len(entry) == 1, entry
assert entry[0]["index"].isdigit() and len(entry[0]["index"]) == 3, entry
assert entry[0]["type"] == "dialog" and entry[0]["command"] == "plip", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
sub = json.load(open(repo + "/config/menu/plip.json"))["menu"]
assert sub["id"] == "plip"
index = [i["index"] for i in sub["items"]]
assert index == sorted(set(index)), index
needed = {"status pause", "check-hw pause", "up pause", "down pause", "dos-config pause"}
args = {i["args"] for i in sub["items"] if i["type"] == "script"}
assert needed <= args, args
for i in sub["items"]:
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "retronas-plip"
        assert os.path.exists(repo + "/ansible/templates/install_plip/retronas-plip.sh.j2")
        assert os.path.exists(repo + "/ansible/templates/install_plip/retronas-plip.j2")
    elif i["type"].startswith("service_"):
        assert i["command"] == "retronas-plip"
        assert os.path.exists(repo + "/ansible/templates/install_plip/retronas-plip.service.j2")
PY
}
t_playbook() {
  "${PYTHON}" - "${PLAY}" "${TPL}" <<'PY'
import os, sys, yaml
play, tpl = sys.argv[1:]
pb = yaml.safe_load(open(play))[0]
v = pb["vars"]
assert v["my_file"] == "install_plip"
assert v["service_name"] == "retronas-plip"
for key, val in v.items():
    if str(key).startswith("retronas_plip_"):
        raise SystemExit("play vars must use distinct local names, found " + key)
    text = str(val)
    if key.startswith("retronas_") and ("{{ " + key) in text:
        raise SystemExit("self-referential var " + key)
assert "retronas_plip_local_ip" in str(v["plip_local_ip"])
assert "retronas_plip_peer_ip" in str(v["plip_peer_ip"])
for t in v["templates"]:
    assert os.path.exists("%s/%s.j2" % (tpl, t["name"])), t
conf = [t for t in v["templates"] if t["name"] == "plip.conf"][0]
assert conf.get("force") == "no", "conf would be overwritten"
helper = [t for t in v["templates"] if t["name"] == "retronas-plip"][0]
assert helper["dest"].endswith("/bin"), helper
text = open(play).read()
assert "failed_when: false" in text
assert "parport0" in text
assert "plip_hw_ok" in text
assert "enabled: false" in text
assert "No physical parallel port" in text
assert "parport_pc" in text
tasks = " ".join(t.get("name", "") for t in pb["tasks"])
assert "probe parallel port hardware" in tasks
assert "warn when no physical parallel port is present" in tasks
assert "leave the PLIP service disabled until hardware is present" in tasks
PY
}
check "menu entries, index 130, script actions" t_menu
check "playbook templates, conf force=no, VM-safe tasks" t_playbook
check "defaults mention PLIP addresses" 'grep -q "retronas_plip_local_ip" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "192.168.77.1" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars copies PLIP keys" 'grep -q "retronas_plip_local_ip" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "README documents the module" 'grep -q "^## Optional: PLIP" "${REPO}/README.md" && grep -q "parport0" "${REPO}/README.md"'
check "doc/plip.md exists" '[ -f "${REPO}/doc/plip.md" ]'
check "docs cover LapLink pinout" 'grep -q "LapLink" "${REPO}/doc/plip.md" && grep -q "D0" "${REPO}/doc/plip.md" && grep -q "ERROR" "${REPO}/doc/plip.md" && grep -q "DB-25" "${REPO}/doc/plip.md"'
check "docs cover Crynwr PLIP.COM and mTCP" 'grep -q "PLIP.COM" "${REPO}/doc/plip.md" && grep -q "MTCP.CFG" "${REPO}/doc/plip.md" && grep -q "PACKETINT" "${REPO}/doc/plip.md"'
check "docs cover Linux PLIP client" 'grep -q "modprobe plip" "${REPO}/doc/plip.md" && grep -q "192.168.77.2/30" "${REPO}/doc/plip.md"'
check "docs warn that a printer cable will not work" 'grep -qi "printer cable" "${REPO}/doc/plip.md"'
check "helper loads parport_pc and plip" 'grep -q "parport_pc" "${HELPER}" && grep -q "modprobe.*plip\|\"\${MODPROBE_BIN}\" plip" "${HELPER}"'
check "helper applies MASQUERADE NAT" 'grep -q "MASQUERADE" "${HELPER}" && grep -q "ip_forward" "${HELPER}"'

# mock tools
cat > "${T}/bin/modprobe" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/modprobe.log"
exit 0
EOF
cat > "${T}/bin/ip" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/ip.log"
if [ "\${1:-}" = "link" ] && [ "\${2:-}" = "show" ]; then
  [ -d "${T}/sys/class/net/\${3:-}" ] && exit 0
  exit 1
fi
if [ "\${1:-}" = "-4" ]; then
  echo "    inet 192.168.77.1 peer 192.168.77.2/30 scope global plip0"
  exit 0
fi
exit 0
EOF
cat > "${T}/bin/iptables" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/iptables.log"
op=""
norm=""
for a in "\$@"; do
  case "\${a}" in
    -C|-D|-A|-I)
      op="\${a}"
      ;;
    *)
      if [ -n "\${norm}" ]; then
        norm="\${norm} \${a}"
      else
        norm="\${a}"
      fi
      ;;
  esac
done
touch "${T}/iptables.rules"
case "\${op}" in
  -C)
    grep -Fx -- "\${norm}" "${T}/iptables.rules" >/dev/null 2>&1
    exit \$?
    ;;
  -D)
    grep -Fxv -- "\${norm}" "${T}/iptables.rules" > "${T}/iptables.rules.tmp" || true
    mv "${T}/iptables.rules.tmp" "${T}/iptables.rules"
    exit 0
    ;;
  -A|-I)
    printf '%s\n' "\${norm}" >> "${T}/iptables.rules"
    exit 0
    ;;
esac
exit 0
EOF
cat > "${T}/bin/sysctl" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/sysctl.log"
exit 0
EOF
cat > "${T}/bin/systemctl" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "${T}/systemctl.log"
case "\${1:-}" in
  is-enabled) echo disabled; exit 1 ;;
  is-active) echo inactive; exit 1 ;;
esac
exit 0
EOF
chmod 0755 "${T}/bin/"*
: > "${T}/iptables.rules"

run_helper() {
  PLIP_CONF="${PLIP_CONF:-${T}/plip.conf}" \
  PLIP_PARPORT_CLASS="${PARPORT_CLASS}" \
  PLIP_PARPORT_PROC="${T}/proc/parport" \
  PLIP_PARPORT_DEV_ROOT="${T}/dev" \
  PLIP_NET_CLASS="${NET_CLASS}" \
  PLIP_MODPROBE="${T}/bin/modprobe" \
  PLIP_IP="${T}/bin/ip" \
  PLIP_IPTABLES="${T}/bin/iptables" \
  PLIP_SYSCTL="${T}/bin/sysctl" \
  PLIP_SYSTEMCTL="${T}/bin/systemctl" \
  bash "${HELPER}" "$@"
}

echo "== missing parallel port (VM-safe)"
PARPORT_CLASS="${T}/no-such-parport"
NET_CLASS="${T}/sys/class/net"
: > "${T}/modprobe.log"
run_helper check-hw >"${T}/nohw.out" 2>&1
RC=$?
check "check-hw exits 1 when parport0 is missing" '[ "${RC}" = "1" ]'
check "check-hw names the missing port and VM" 'grep -q "parport0" "${T}/nohw.out" && grep -qi "virtual machine\|VM" "${T}/nohw.out"'
check "up without hardware exits 0 and does not crash" 'run_helper up >"${T}/upnohw.out" && grep -q "was not brought up" "${T}/upnohw.out"'
check "status without hardware does not crash" 'run_helper status >"${T}/statnohw.out" && grep -q "not present" "${T}/statnohw.out"'
check "down without hardware exits 0" 'run_helper down >"${T}/downnohw.out"'
check "modprobe was attempted even without hardware" 'grep -q "parport_pc" "${T}/modprobe.log" && grep -q "^plip$" "${T}/modprobe.log"'

echo "== mock parport0 present"
PARPORT_CLASS="${T}/sys/class/parport"
mkdir -p "${PARPORT_CLASS}/parport0" "${NET_CLASS}/plip0"
: > "${T}/modprobe.log"
: > "${T}/ip.log"
: > "${T}/iptables.log"
: > "${T}/iptables.rules"
: > "${T}/sysctl.log"
check "check-hw exits 0 when parport0 exists" 'run_helper check-hw >"${T}/hw.out" && grep -q "parport0 is present" "${T}/hw.out"'
check "up assigns the point-to-point address" 'run_helper up >"${T}/up.out" && grep -q "addr add 192.168.77.1/30 peer 192.168.77.2 dev plip0" "${T}/ip.log" && grep -q "link set plip0 up" "${T}/ip.log"'
check "up enables IPv4 forwarding" 'grep -q "net.ipv4.ip_forward=1" "${T}/sysctl.log"'
check "up adds MASQUERADE for the PLIP /30" 'grep -q "POSTROUTING" "${T}/iptables.log" && grep -q "192.168.77.0/30" "${T}/iptables.log" && grep -q "MASQUERADE" "${T}/iptables.log"'
check "up accepts FORWARD on plip0" 'grep -q "FORWARD" "${T}/iptables.log" && grep -q "plip0" "${T}/iptables.log"'
check "status reports hardware and interface" 'run_helper status >"${T}/stat.out" && grep -q "parport0 present" "${T}/stat.out" && grep -q "192.168.77.1" "${T}/stat.out"'
check "down removes NAT and takes plip0 down" 'run_helper down >"${T}/down.out" && grep -q "link set plip0 down" "${T}/ip.log"'

echo "== DOS and Linux client output"
check "dos-config prints PLIP.COM with IRQ and I/O" 'run_helper dos-config >"${T}/dos.out" && grep -q "PLIP.COM 0x60 7 0x378" "${T}/dos.out"'
check "dos-config prints MTCP.CFG peer settings" 'grep -q "PACKETINT 0x60" "${T}/dos.out" && grep -q "IPADDR 192.168.77.2" "${T}/dos.out" && grep -q "GATEWAY 192.168.77.1" "${T}/dos.out" && grep -q "NETMASK 255.255.255.252" "${T}/dos.out" && grep -q "NAMESERVER 8.8.8.8" "${T}/dos.out"'
check "linux-config prints peer plip0 commands" 'run_helper linux-config >"${T}/linux.out" && grep -q "192.168.77.2/30 peer 192.168.77.1" "${T}/linux.out" && grep -q "modprobe plip" "${T}/linux.out"'

echo "== configurable addresses and validation"
sed -e 's/^LOCAL_IP=.*/LOCAL_IP="10.77.0.1"/' -e 's/^PEER_IP=.*/PEER_IP="10.77.0.2"/' "${T}/plip.conf.rendered" > "${T}/plip.conf"
check "custom IPs appear in dos-config" 'run_helper dos-config >"${T}/dos2.out" && grep -q "IPADDR 10.77.0.2" "${T}/dos2.out" && grep -q "GATEWAY 10.77.0.1" "${T}/dos2.out"'
sed -e 's/^LOCAL_IP=.*/LOCAL_IP="not-an-ip"/' "${T}/plip.conf.rendered" > "${T}/plip.conf"
run_helper status >"${T}/badip.out" 2>&1
RC=$?
check "invalid LOCAL_IP is rejected" '[ "${RC}" != "0" ] && grep -q "LOCAL_IP" "${T}/badip.out"'
cp "${T}/plip.conf.rendered" "${T}/plip.conf"
sed -e 's/^PREFIX=.*/PREFIX="24"/' "${T}/plip.conf" > "${T}/badprefix.conf"
PLIP_CONF="${T}/badprefix.conf" run_helper status >"${T}/badprefix.out" 2>&1
RC=$?
check "PREFIX other than 30/31/32 is rejected" '[ "${RC}" != "0" ] && grep -q "PREFIX" "${T}/badprefix.out"'

echo "== menu-style duplicate args and pause stripping"
check "script_runner duplicate command word is accepted" 'run_helper status status >"${T}/dup.out" && grep -q "RetroNAS PLIP" "${T}/dup.out"'
check "pause is stripped from args" 'printf "\n" | run_helper dos-config pause >"${T}/pause.out" && grep -q "PLIP.COM" "${T}/pause.out" && grep -q "Press Enter to continue" "${T}/pause.out"'
check "status without pause does not wait" 'run_helper status >"${T}/nopause.out" && ! grep -q "Press Enter to continue" "${T}/nopause.out"'
check "unknown command exits 1" '! run_helper not-a-command >"${T}/badcmd.out" 2>&1'

echo "== NAT disabled"
sed -e 's/^NAT=.*/NAT="no"/' "${T}/plip.conf.rendered" > "${T}/plip.conf"
: > "${T}/iptables.log"
: > "${T}/sysctl.log"
check "up with NAT=no does not add MASQUERADE" 'run_helper up >"${T}/upnonat.out" && ! grep -q "MASQUERADE" "${T}/iptables.log"'

echo
echo "PLIP TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
