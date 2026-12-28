#!/bin/bash
#
# Tests for multi-NIC / VLAN firewalld zoned networking:
#   - ansible syntax of the playbooks and roles that were touched
#   - YAML / JSON validity (menu, vars defaults, templates)
#   - backward compatibility: the legacy single NIC variables render the same zone files as before
#   - multi-NIC / VLAN lists, the optional retronas-mgmt zone and exclusive ssh/cockpit
#   - firewalld-zones-config.sh: interface list parsing, lockout safety guard, retronas_vars.yml round trip
#
# Needs ansible-playbook (jinja2 and PyYAML come with it). Nothing outside a temp directory is touched, firewalld,
# ip and ansible-playbook are faked for the helper script tests.
#
#   PATH=/workspace/rnvenv/bin:$PATH scripts/maint/tests/test-firewalld-multinic.sh
#   ANSIBLE_PLAYBOOK=/workspace/rnvenv/bin/ansible-playbook scripts/maint/tests/test-firewalld-multinic.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-$(command -v ansible-playbook || true)}"
[ -x "${ANSIBLE_PLAYBOOK}" ] || { echo "SKIP: ansible-playbook not found, set ANSIBLE_PLAYBOOK"; exit 0; }
PYTHON="${PYTHON:-$(dirname "${ANSIBLE_PLAYBOOK}")/python}"
[ -x "${PYTHON}" ] || PYTHON=python3
export NO_COLOR=1 ANSIBLE_NOCOLOR=1 ANSIBLE_FORCE_COLOR=0

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }
# jcheck "description" file.json 'python expression using d'
jcheck() {
  if "${PYTHON}" -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$2" "$3" 2>/dev/null
  then ok "$1"; else fail "$1 ($3)"; fi
}

# a throw away ansible config, the repo one points at /opt/retronas
cat > "${T}/ansible.cfg" <<EOF
[defaults]
roles_path = ${REPO}/ansible/roles
inventory = ${T}/hosts
deprecation_warnings = False
EOF
echo "localhost ansible_connection=local" > "${T}/hosts"
export ANSIBLE_CONFIG="${T}/ansible.cfg"

echo "== syntax and file validity"
for PB in install_firewalld-zones.yml install_network-presets-zoned.yml install_openssh.yml install_firewalld.yml
do
  check "ansible syntax-check ${PB}" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check "${PB}" >"${T}/syn.out" 2>&1) || { cat "${T}/syn.out"; false; }'
done
check "yaml: vars default, playbook and roles parse" '"${PYTHON}" - <<PYEOF
import yaml, glob, sys
files = ["${REPO}/ansible/retronas_vars.yml.default", "${REPO}/ansible/install_firewalld-zones.yml"] + glob.glob("${REPO}/ansible/roles/retronas.role.firewalld.*/*/*.y*ml")
for f in files:
    yaml.safe_load(open(f))
d = yaml.safe_load(open("${REPO}/ansible/retronas_vars.yml.default"))
assert d["retronas_net_retro_interfaces"] == [] and d["retronas_net_modern_interfaces"] == [] and d["retronas_net_mgmt_interfaces"] == []
assert d["retronas_net_mgmt_exclusive"] is False
# legacy variables are untouched
assert d["retronas_net_retro_interface"] == "eth0" and d["retronas_net_modern_interface"] == "wlan0"
PYEOF'
check "json: every menu file parses" '"${PYTHON}" -c "
import json, glob
[json.load(open(f)) for f in glob.glob(\"${REPO}/config/menu/*.json\")]"'
check "menu entries point at an existing, executable script" '"${PYTHON}" - <<PYEOF
import json, os
m = json.load(open("${REPO}/config/menu/network-setup.json"))["menu"]["items"]
zi = [i for i in m if i["command"] == "firewalld-zones-config"]
assert len(zi) == 2 and sorted(i["args"] for i in zi) == ["list", "menu"]
assert all(i["type"] == "script-static" for i in zi)
assert len({i["index"] for i in m}) == len(m)
assert os.access("${REPO}/scripts/static/firewalld-zones-config.sh", os.X_OK)
PYEOF'
check "helper script passes bash -n" 'bash -n "${REPO}/scripts/static/firewalld-zones-config.sh"'
check "update-retronas_vars.sh passes bash -n and adds the new keys" 'bash -n "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "update_config_literal \"retronas_net_mgmt_interfaces\"" "${REPO}/scripts/patch/update-retronas_vars.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper script passes shellcheck" 'shellcheck -S warning "${REPO}/scripts/static/firewalld-zones-config.sh"'
else
  echo "  skip - shellcheck not installed"
fi
check "zones playbook only installs the mgmt zone and policy when the zone is enabled" '"${PYTHON}" - <<PYEOF
import yaml
play = [p for p in yaml.safe_load(open("${REPO}/ansible/install_firewalld-zones.yml")) if "vars" in p][0]["vars"]
base = [t["name"] for t in play["firewalld_templates_base"]]
mgmt = [t["name"] for t in play["firewalld_templates_mgmt"]]
assert "retronas-mgmt.xml" not in base and "retro_to_mgmt.xml" not in base
assert sorted(mgmt) == ["retro_to_mgmt.xml", "retronas-mgmt.xml"]
assert "zl_mgmt_enabled" in play["templates"]
import os
for t in play["firewalld_templates_base"] + play["firewalld_templates_mgmt"]:
    assert os.path.isfile("${REPO}/ansible/templates/install_firewalld-zones/%s/%s.j2" % (t["sub"], t["name"])), t
PYEOF'

#
# zone layout: render the real role + templates for a vars file
#
cat > "${T}/layout.yml" <<'EOF'
- hosts: localhost
  connection: local
  gather_facts: false
  vars_files:
    - "{{ vars_file }}"
  vars:
    my_name: "layout-test"
    # what the installers pass to retronas.role.firewalld.port
    firewalld_rules:
      - { zone: "retro",  service: "ssh" }
      - { zone: "modern", service: "ssh" }
      - { zone: "retro",  service: "cockpit" }
      - { zone: "modern", service: "cockpit" }
      - { zone: "retro",  service: "samba" }
      - { zone: "modern", service: "retronas-samba-modern" }
  tasks:
    - ansible.builtin.import_role:
        name: retronas.role.firewalld.zone-layout
    - ansible.builtin.include_role:
        name: retronas.role.firewalld.port
        tasks_from: effective.yaml
    - ansible.builtin.file:
        path: "{{ outdir }}"
        state: directory
    - ansible.builtin.template:
        src: "{{ repo }}/ansible/templates/install_firewalld-zones/{{ item }}.j2"
        dest: "{{ outdir }}/{{ item | basename }}"
      loop:
        - zones/retronas-retro.xml
        - zones/retronas-modern.xml
        - policies/retro_to_modern.xml
    - ansible.builtin.template:
        src: "{{ repo }}/ansible/templates/install_firewalld-zones/{{ item }}.j2"
        dest: "{{ outdir }}/{{ item | basename }}"
      loop:
        - zones/retronas-mgmt.xml
        - policies/retro_to_mgmt.xml
      when: zl_mgmt_enabled | bool
    - ansible.builtin.copy:
        dest: "{{ outdir }}/result.json"
        content: "{{ {'retro': zl_retro_interfaces, 'modern': zl_modern_interfaces, 'mgmt': zl_mgmt_interfaces, 'mgmt_enabled': zl_mgmt_enabled, 'mgmt_exclusive': zl_mgmt_exclusive, 'multinic': zl_multinic, 'zone_interfaces': firewalld_zone_interfaces, 'rules': firewalld_rules_effective} | to_json }}"
EOF

# run_layout name 'yaml lines of vars'
run_layout() {
  local NAME="$1" VARS="$2"
  mkdir -p "${T}/${NAME}"
  printf '%s\n' "retronas_net_retro_interface: \"eth0\"" "retronas_net_modern_interface: \"wlan0\"" "${VARS}" > "${T}/${NAME}/vars.yml"
  "${ANSIBLE_PLAYBOOK}" "${T}/layout.yml" -e "vars_file=${T}/${NAME}/vars.yml" -e "outdir=${T}/${NAME}/out" -e "repo=${REPO}" > "${T}/${NAME}/ansible.log" 2>&1
}

echo "== backward compatible: legacy single NIC variables only"
run_layout legacy ""
check "legacy: playbook runs" '[ -s "${T}/legacy/out/result.json" ]'
jcheck "legacy: retro=eth0 modern=wlan0, no mgmt, not multi-NIC" "${T}/legacy/out/result.json" 'd["retro"]==["eth0"] and d["modern"]==["wlan0"] and d["mgmt"]==[] and d["mgmt_enabled"] is False and d["multinic"] is False'
jcheck "legacy: zone to interface list is the old two entries" "${T}/legacy/out/result.json" 'sorted((z["zone"],z["interface"]) for z in d["zone_interfaces"])==[("retronas-modern","wlan0"),("retronas-retro","eth0")]'
jcheck "legacy: rules pass through unchanged" "${T}/legacy/out/result.json" 'd["rules"]==[{"zone":"retro","service":"ssh"},{"zone":"modern","service":"ssh"},{"zone":"retro","service":"cockpit"},{"zone":"modern","service":"cockpit"},{"zone":"retro","service":"samba"},{"zone":"modern","service":"retronas-samba-modern"}]'
cat > "${T}/golden-retro.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<zone target="%%REJECT%%">
  <short>Retro</short>
  <description>retro device zone</description>
  <service name="dhcp"/>
  <service name="dns"/>
  <service name="ntp"/>
  <service name="mdns"/>
  <protocol value="icmp"/>
  <interface name="eth0"/>
</zone>
EOF
cat > "${T}/golden-modern.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<zone target="%%REJECT%%">
  <short>Modern</short>
  <description>Connection out to your main Modern network</description>
  <service name="cockpit"/>
  <service name="retronas-samba-modern"/>
  <service name="ssh"/>
  <masquerade/>
  <interface name="wlan0"/>
</zone>
EOF
check "legacy: retronas-retro.xml is identical to the pre multi-NIC file" 'cmp -s "${T}/legacy/out/retronas-retro.xml" "${T}/golden-retro.xml"'
check "legacy: retronas-modern.xml is identical to the pre multi-NIC file" 'cmp -s "${T}/legacy/out/retronas-modern.xml" "${T}/golden-modern.xml"'
check "legacy: no mgmt zone or policy rendered" '[ ! -e "${T}/legacy/out/retronas-mgmt.xml" ] && [ ! -e "${T}/legacy/out/retro_to_mgmt.xml" ]'
check "legacy: retro to modern DROP policy is unchanged" 'grep -q "<policy target=\"DROP\">" "${T}/legacy/out/retro_to_modern.xml" && grep -q "ingress-zone name=\"retronas-retro\"" "${T}/legacy/out/retro_to_modern.xml" && grep -q "egress-zone name=\"retronas-modern\"" "${T}/legacy/out/retro_to_modern.xml"'
run_layout legacy-empty $'retronas_net_retro_interfaces: []\nretronas_net_modern_interfaces: []\nretronas_net_mgmt_interfaces: []\nretronas_net_mgmt_exclusive: false'
check "legacy: empty lists from the new defaults give the same zone files" 'cmp -s "${T}/legacy-empty/out/retronas-retro.xml" "${T}/golden-retro.xml" && cmp -s "${T}/legacy-empty/out/retronas-modern.xml" "${T}/golden-modern.xml"'
run_layout legacy-str $'retronas_net_retro_interfaces: "[]"\nretronas_net_modern_interfaces: ""\nretronas_net_mgmt_interfaces: "[]"\nretronas_net_mgmt_exclusive: "false"'
jcheck "legacy: a quoted \"[]\" or empty string counts as empty" "${T}/legacy-str/out/result.json" 'd["retro"]==["eth0"] and d["mgmt"]==[] and d["multinic"] is False'

echo "== multi-NIC / VLAN lists, no management zone"
run_layout multi $'retronas_net_retro_interfaces: ["ens19", "ens19.20"]\nretronas_net_modern_interfaces: "ens18, ens21"\nretronas_net_mgmt_interfaces: []'
jcheck "multi: lists and comma strings are parsed, legacy variables are ignored" "${T}/multi/out/result.json" 'd["retro"]==["ens19","ens19.20"] and d["modern"]==["ens18","ens21"] and d["mgmt"]==[] and d["multinic"] is True and d["mgmt_enabled"] is False'
jcheck "multi: one zone to interface entry per interface" "${T}/multi/out/result.json" 'sorted((z["zone"],z["interface"]) for z in d["zone_interfaces"])==[("retronas-modern","ens18"),("retronas-modern","ens21"),("retronas-retro","ens19"),("retronas-retro","ens19.20")]'
check "multi: retro zone lists both interfaces incl. the VLAN" 'grep -q "<interface name=\"ens19\"/>" "${T}/multi/out/retronas-retro.xml" && grep -q "<interface name=\"ens19.20\"/>" "${T}/multi/out/retronas-retro.xml" && ! grep -q "eth0" "${T}/multi/out/retronas-retro.xml"'
check "multi: modern zone lists both interfaces, keeps masquerade, ssh and cockpit" 'grep -q "ens18" "${T}/multi/out/retronas-modern.xml" && grep -q "ens21" "${T}/multi/out/retronas-modern.xml" && grep -q "<masquerade/>" "${T}/multi/out/retronas-modern.xml" && grep -q "name=\"ssh\"" "${T}/multi/out/retronas-modern.xml" && grep -q "name=\"cockpit\"" "${T}/multi/out/retronas-modern.xml"'
jcheck "multi: ssh/cockpit rules untouched without a management zone" "${T}/multi/out/result.json" 'len(d["rules"])==6 and all("state" not in r and r["zone"]!="mgmt" for r in d["rules"])'

echo "== optional retronas-mgmt zone"
run_layout mgmt $'retronas_net_retro_interfaces: ["ens19"]\nretronas_net_modern_interfaces: ["ens18"]\nretronas_net_mgmt_interfaces: ["ens20", "ens20.30"]\nretronas_net_mgmt_exclusive: false'
jcheck "mgmt: zone enabled, not exclusive" "${T}/mgmt/out/result.json" 'd["mgmt"]==["ens20","ens20.30"] and d["mgmt_enabled"] is True and d["mgmt_exclusive"] is False'
jcheck "mgmt: management interfaces are bound to retronas-mgmt" "${T}/mgmt/out/result.json" '[z["interface"] for z in d["zone_interfaces"] if z["zone"]=="retronas-mgmt"]==["ens20","ens20.30"]'
check "mgmt: zone file allows only ssh and cockpit, has both interfaces, no masquerade" '[ "$(grep -c "<service " "${T}/mgmt/out/retronas-mgmt.xml")" = 2 ] && grep -q "name=\"ssh\"" "${T}/mgmt/out/retronas-mgmt.xml" && grep -q "name=\"cockpit\"" "${T}/mgmt/out/retronas-mgmt.xml" && grep -q "ens20.30" "${T}/mgmt/out/retronas-mgmt.xml" && ! grep -q masquerade "${T}/mgmt/out/retronas-mgmt.xml"'
check "mgmt: retro cannot reach mgmt (DROP policy retronas-retro -> retronas-mgmt)" 'grep -q "<policy target=\"DROP\">" "${T}/mgmt/out/retro_to_mgmt.xml" && grep -q "ingress-zone name=\"retronas-retro\"" "${T}/mgmt/out/retro_to_mgmt.xml" && grep -q "egress-zone name=\"retronas-mgmt\"" "${T}/mgmt/out/retro_to_mgmt.xml"'
check "mgmt: retro to modern DROP policy is still there" '[ -s "${T}/mgmt/out/retro_to_modern.xml" ]'
jcheck "mgmt: ssh and cockpit are added to the mgmt zone, retro/modern keep theirs" "${T}/mgmt/out/result.json" '{(r["zone"],r["service"]) for r in d["rules"] if r["zone"]=="mgmt"}=={("mgmt","ssh"),("mgmt","cockpit")} and not any(r.get("state")=="disabled" for r in d["rules"])'
check "mgmt: modern zone file still has ssh and cockpit (not exclusive)" 'grep -q "name=\"ssh\"" "${T}/mgmt/out/retronas-modern.xml" && grep -q "name=\"cockpit\"" "${T}/mgmt/out/retronas-modern.xml"'

echo "== exclusive management (ssh + cockpit only on retronas-mgmt)"
run_layout excl $'retronas_net_retro_interfaces: ["ens19"]\nretronas_net_modern_interfaces: ["ens18"]\nretronas_net_mgmt_interfaces: ["ens20"]\nretronas_net_mgmt_exclusive: true'
jcheck "exclusive: flagged" "${T}/excl/out/result.json" 'd["mgmt_exclusive"] is True'
jcheck "exclusive: ssh/cockpit are disabled in retro and modern" "${T}/excl/out/result.json" '{(r["zone"],r["service"]) for r in d["rules"] if r.get("state")=="disabled"}=={("retro","ssh"),("modern","ssh"),("retro","cockpit"),("modern","cockpit")}'
jcheck "exclusive: ssh/cockpit are enabled in mgmt" "${T}/excl/out/result.json" '{(r["zone"],r["service"]) for r in d["rules"] if r["zone"]=="mgmt" and r.get("state","enabled")=="enabled"}=={("mgmt","ssh"),("mgmt","cockpit")}'
jcheck "exclusive: other service rules (samba) are untouched" "${T}/excl/out/result.json" '{"zone":"retro","service":"samba"} in d["rules"] and {"zone":"modern","service":"retronas-samba-modern"} in d["rules"]'
check "exclusive: a fresh modern zone file has no ssh or cockpit" '! grep -q "name=\"ssh\"" "${T}/excl/out/retronas-modern.xml" && ! grep -q "name=\"cockpit\"" "${T}/excl/out/retronas-modern.xml" && grep -q "retronas-samba-modern" "${T}/excl/out/retronas-modern.xml" && grep -q "<masquerade/>" "${T}/excl/out/retronas-modern.xml"'

echo "== invalid layouts are refused"
run_layout bad-excl $'retronas_net_mgmt_exclusive: true'
check "exclusive without a management interface fails (it would close ssh everywhere)" '! [ -e "${T}/bad-excl/out/result.json" ] && grep -q "Invalid firewalld zone interfaces" "${T}/bad-excl/ansible.log"'
run_layout bad-dup $'retronas_net_retro_interfaces: ["ens19"]\nretronas_net_mgmt_interfaces: ["ens19"]'
check "an interface in two zones fails" '! [ -e "${T}/bad-dup/out/result.json" ] && grep -q "Invalid firewalld zone interfaces" "${T}/bad-dup/ansible.log"'
run_layout bad-dup2 $'retronas_net_retro_interfaces: ["wlan0"]'
check "an interface listed in retro that is also the legacy modern NIC fails" '! [ -e "${T}/bad-dup2/out/result.json" ] && grep -q "Invalid firewalld zone interfaces" "${T}/bad-dup2/ansible.log"'
run_layout bad-name $'retronas_net_retro_interfaces: ["averyveryverylongname0"]'
check "an over long interface name fails" '! [ -e "${T}/bad-name/out/result.json" ] && grep -q "Invalid firewalld zone interfaces" "${T}/bad-name/ansible.log"'
run_layout bad-name2 $'retronas_net_mgmt_interfaces: "-rf"'
check "a name starting with a dash fails" '! [ -e "${T}/bad-name2/out/result.json" ] && grep -q "Invalid firewalld zone interfaces" "${T}/bad-name2/ansible.log"'

echo "== zones playbook template list (real play vars)"
"${PYTHON}" - "${REPO}" "${T}/playvars.yml" <<'PYEOF'
import sys, yaml
play = [p for p in yaml.safe_load(open(sys.argv[1] + "/ansible/install_firewalld-zones.yml")) if "vars" in p][0]["vars"]
keep = {k: play[k] for k in ("my_service", "templates", "firewalld_templates_base", "firewalld_templates_mgmt")}
yaml.safe_dump(keep, open(sys.argv[2], "w"))
PYEOF
cat > "${T}/tpl.yml" <<'EOF'
- hosts: localhost
  connection: local
  gather_facts: false
  vars_files:
    - "{{ vars_file }}"
    - "{{ playvars }}"
  vars:
    my_name: "tpl-test"
  tasks:
    - ansible.builtin.import_role:
        name: retronas.role.firewalld.zone-layout
    - ansible.builtin.copy:
        dest: "{{ outfile }}"
        content: "{{ templates | map(attribute='name') | list | to_json }}"
EOF
printf '%s\n' 'retronas_net_retro_interface: "eth0"' 'retronas_net_modern_interface: "wlan0"' > "${T}/tpl-legacy.yml"
printf '%s\n' 'retronas_net_retro_interface: "eth0"' 'retronas_net_modern_interface: "wlan0"' 'retronas_net_mgmt_interfaces: ["ens20"]' > "${T}/tpl-mgmt.yml"
"${ANSIBLE_PLAYBOOK}" "${T}/tpl.yml" -e "vars_file=${T}/tpl-legacy.yml" -e "playvars=${T}/playvars.yml" -e "outfile=${T}/tpl-legacy.json" >/dev/null 2>&1
"${ANSIBLE_PLAYBOOK}" "${T}/tpl.yml" -e "vars_file=${T}/tpl-mgmt.yml" -e "playvars=${T}/playvars.yml" -e "outfile=${T}/tpl-mgmt.json" >/dev/null 2>&1
jcheck "legacy: the original templates plus wsdd2, AFP, AURP, netmount, 3ds-ciaserver, vita-pkgj, switch-nut, ps3-pkg, landisc and ipxbox are installed, no mgmt zone or policy" "${T}/tpl-legacy.json" 'sorted(d)==sorted(["retro_to_modern.xml","retronas-samba-modern.xml","retronas-ps3netsrv.xml","retronas-wsdd2.xml","retronas-netatalk.xml","retronas-aurp.xml","retronas-netmount.xml","retronas-3ds-ciaserver.xml","retronas-vita-pkgj.xml","retronas-switch-nut.xml","retronas-ps3-pkg.xml","retronas-landisc.xml","retronas-ipxbox.xml","retronas-gamecube-swiss-http.xml","retronas-resfork.xml","retronas-retro-irc.xml","retronas-aol-p3ol.xml","retronas-web-exploits.xml","retronas-retro-usenet.xml","retronas-webproxy-hub.xml","retronas-wfc-pi.xml","retronas-xbox-stellar-netiso.xml","retronas-nintendo-community.xml","retronas-retrobridgebbs.xml","retronas-browservice.xml","retronas-tashtalk.xml","retronas-legacy-os-updates.xml","retronas-install-hub.xml","retronas-mac-updates.xml","retronas-winupdate.xml","retronas-meatloaf.xml","retronas-c64-netboot.xml","retronas-cassette-web.xml","retronas-msx-net.xml","retronas-drivewire.xml","retronas-econet-aun.xml","retronas-workstation-netboot.xml","retronas-arcade-netboot.xml","retronas-next-pdp11.xml","retronas-amiga-fizz.xml","retronas-rom-mgr.xml","retronas-romm-sa.xml","retronas-modern.xml","retronas-retro.xml"])'
jcheck "mgmt: the mgmt zone and the retro to mgmt policy are added" "${T}/tpl-mgmt.json" 'sorted(d)==sorted(["retro_to_modern.xml","retronas-samba-modern.xml","retronas-ps3netsrv.xml","retronas-wsdd2.xml","retronas-netatalk.xml","retronas-aurp.xml","retronas-netmount.xml","retronas-3ds-ciaserver.xml","retronas-vita-pkgj.xml","retronas-switch-nut.xml","retronas-ps3-pkg.xml","retronas-landisc.xml","retronas-ipxbox.xml","retronas-gamecube-swiss-http.xml","retronas-resfork.xml","retronas-retro-irc.xml","retronas-aol-p3ol.xml","retronas-web-exploits.xml","retronas-retro-usenet.xml","retronas-webproxy-hub.xml","retronas-wfc-pi.xml","retronas-xbox-stellar-netiso.xml","retronas-nintendo-community.xml","retronas-retrobridgebbs.xml","retronas-browservice.xml","retronas-tashtalk.xml","retronas-legacy-os-updates.xml","retronas-install-hub.xml","retronas-mac-updates.xml","retronas-winupdate.xml","retronas-meatloaf.xml","retronas-c64-netboot.xml","retronas-cassette-web.xml","retronas-msx-net.xml","retronas-drivewire.xml","retronas-econet-aun.xml","retronas-workstation-netboot.xml","retronas-arcade-netboot.xml","retronas-next-pdp11.xml","retronas-amiga-fizz.xml","retronas-rom-mgr.xml","retronas-romm-sa.xml","retronas-modern.xml","retronas-retro.xml","retro_to_mgmt.xml","retronas-mgmt.xml"])'

#
# zone-interfaces role against a fake firewall-cmd: binding, pruning and the ssh guard
#
echo "== zone-interfaces role (fake firewall-cmd): binding, pruning, ssh check"
mkdir -p "${T}/fw"
cat > "${T}/fw/firewall-cmd" <<'EOF'
#!/bin/bash
S="$FAKE_FW_DIR"
PERM=0; ZONE=""; ARGS=()
for a in "$@"; do
  case "$a" in
    --permanent) PERM=1 ;;
    --zone=*) ZONE="${a#--zone=}" ;;
    *) ARGS+=("$a") ;;
  esac
done
EXT=run; [ $PERM -eq 1 ] && EXT=perm
A="${ARGS[0]:-}"
case "$A" in
  --get-zone-of-interface=*)
    I="${A#*=}"
    for F in "$S"/*."$EXT"; do
      [ -f "$F" ] && grep -qx "$I" "$F" && { basename "$F" ".$EXT"; exit 0; }
    done
    echo "no zone"; exit 0 ;;
  --query-service=*)
    [ -f "$S/$ZONE.svc" ] && grep -qx "${A#*=}" "$S/$ZONE.svc"; exit $? ;;
  --change-interface=*)
    I="${A#*=}"
    for F in "$S"/*."$EXT"; do [ -f "$F" ] && sed -i "/^$I\$/d" "$F"; done
    echo "$I" >> "$S/$ZONE.$EXT"
    echo "change perm=$PERM $ZONE $I" >> "$S/log" ;;
  --remove-interface=*)
    I="${A#*=}"
    sed -i "/^$I\$/d" "$S/$ZONE.$EXT"
    echo "remove perm=$PERM $ZONE $I" >> "$S/log" ;;
  --list-interfaces)
    [ -f "$S/$ZONE.svc" ] || exit 101
    [ -f "$S/$ZONE.$EXT" ] && paste -sd' ' "$S/$ZONE.$EXT"
    exit 0 ;;
  --get-active-zones) exit 0 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "${T}/fw/firewall-cmd"
cat > "${T}/zi.yml" <<'EOF'
- hosts: localhost
  connection: local
  gather_facts: false
  vars_files:
    - "{{ vars_file }}"
  vars:
    my_name: "zi-test"
  tasks:
    - ansible.builtin.import_role:
        name: retronas.role.firewalld.zone-layout
    - ansible.builtin.import_role:
        name: retronas.role.firewalld.zone-interfaces
      vars:
        zi_firewall_cmd_bin: "{{ fw_dir }}/firewall-cmd"
        zi_nmcli_bin: /nonexistent/nmcli
        zi_prune: "{{ zl_multinic | bool }}"
EOF
# zi_state "zone=if1 if2" ...: a fresh fake firewalld where the three zones exist; mgmt allows ssh, the other zones only when SSH_ALL=1
zi_state() {
  rm -rf "${T}/fw/state"; mkdir -p "${T}/fw/state"
  local Z E
  for Z in retronas-retro retronas-modern retronas-mgmt
  do
    printf 'cockpit\n' > "${T}/fw/state/${Z}.svc"
    if [ "${SSH_ALL:-1}" = 1 ] || [ "${Z}" = retronas-mgmt ]; then echo ssh >> "${T}/fw/state/${Z}.svc"; fi
  done
  for E in "$@"
  do
    echo "${E#*=}" | tr ' ' '\n' | sed '/^$/d' | tee -a "${T}/fw/state/${E%%=*}.perm" >> "${T}/fw/state/${E%%=*}.run"
  done
}
run_zi() {
  local NAME="$1" VARS="$2"; shift 2
  mkdir -p "${T}/${NAME}"
  printf '%s\n' "retronas_net_retro_interface: \"eth0\"" "retronas_net_modern_interface: \"wlan0\"" "${VARS}" > "${T}/${NAME}/vars.yml"
  FAKE_FW_DIR="${T}/fw/state" "${ANSIBLE_PLAYBOOK}" "${T}/zi.yml" -e "vars_file=${T}/${NAME}/vars.yml" -e "fw_dir=${T}/fw" "$@" > "${T}/${NAME}/ansible.log" 2>&1
}
zi_ifaces() { sort "${T}/fw/state/$1.$2" 2>/dev/null | paste -sd' ' -; }
MULTI_VARS=$'retronas_net_retro_interfaces: ["ens19", "ens19.20"]\nretronas_net_modern_interfaces: ["ens18"]\nretronas_net_mgmt_interfaces: ["ens20"]'

zi_state "retronas-retro=eth0 oldnic" "retronas-modern=wlan0" "retronas-mgmt=ens21"
run_zi zi-legacy ""
check "legacy layout: eth0/wlan0 are bound, nothing is pruned (oldnic and ens21 stay)" '[ "$(zi_ifaces retronas-retro perm)" = "eth0 oldnic" ] && [ "$(zi_ifaces retronas-modern perm)" = "wlan0" ] && [ "$(zi_ifaces retronas-mgmt perm)" = "ens21" ] && ! grep -q "^remove" "${T}/fw/state/log" 2>/dev/null'
zi_state "retronas-retro=eth0 oldnic" "retronas-modern=wlan0" "retronas-mgmt=ens21"
run_zi zi-multi "${MULTI_VARS}"
check "multi-NIC: every listed interface is bound to its zone (permanent)" '[ "$(zi_ifaces retronas-retro perm)" = "ens19 ens19.20" ] && [ "$(zi_ifaces retronas-modern perm)" = "ens18" ] && [ "$(zi_ifaces retronas-mgmt perm)" = "ens20" ]'
check "multi-NIC: interfaces that are no longer configured are gone from the zones (permanent and runtime)" '[ "$(zi_ifaces retronas-retro perm)" = "ens19 ens19.20" ] && [ "$(zi_ifaces retronas-mgmt perm)" = "ens20" ] && grep -q "^remove perm=1 retronas-retro oldnic" "${T}/fw/state/log" && grep -q "^remove perm=0 retronas-retro oldnic" "${T}/fw/state/log" && grep -q "^remove perm=1 retronas-mgmt ens21" "${T}/fw/state/log"'
check "multi-NIC: pruning never removes a configured interface" '! grep -E "^remove .* (ens19|ens19.20|ens18|ens20)$" "${T}/fw/state/log"'
cp "${T}/fw/state/log" "${T}/fw/log.before"
run_zi zi-multi2 "${MULTI_VARS}"
check "multi-NIC: running it again changes nothing (idempotent)" 'cmp -s "${T}/fw/log.before" "${T}/fw/state/log"'
zi_state "retronas-retro=eth0 oldnic" "retronas-modern=wlan0"
run_zi zi-forced "" -e zi_prune=true
check "-e zi_prune=true prunes on the legacy layout too (used by the helper script on reset)" 'grep -q "^remove perm=1 retronas-retro oldnic" "${T}/fw/state/log"'
SSH_ALL=0 zi_state "retronas-retro=eth0" "retronas-modern=wlan0"
run_zi zi-excl $'retronas_net_retro_interfaces: ["ens19"]\nretronas_net_modern_interfaces: ["ens18"]\nretronas_net_mgmt_interfaces: ["ens20"]\nretronas_net_mgmt_exclusive: true'
check "exclusive: retro/modern do not need ssh, only the mgmt zone does" '[ "$(zi_ifaces retronas-mgmt perm)" = "ens20" ] && [ "$(zi_ifaces retronas-retro perm)" = "ens19" ]'
SSH_ALL=0 zi_state "retronas-retro=eth0" "retronas-modern=wlan0"
run_zi zi-nossh $'retronas_net_retro_interfaces: ["ens19"]\nretronas_net_modern_interfaces: ["ens18"]\nretronas_net_mgmt_interfaces: ["ens20"]\nretronas_net_mgmt_exclusive: false'
check "not exclusive: a zone without ssh stops the play before interfaces are moved (existing lockout guard)" 'grep -q "failed=1" "${T}/zi-nossh/ansible.log" && [ "$(zi_ifaces retronas-retro perm)" = "eth0" ]'

#
# helper script
#
echo "== firewalld-zones-config.sh"
H="${REPO}/scripts/static/firewalld-zones-config.sh"
mkdir -p "${T}/fakebin" "${T}/fakeip"
cat > "${T}/fakebin/ip" <<'EOF'
#!/bin/bash
case "$*" in
  "-o link show") cat "$FAKE_IP_DIR/link" ;;
  "-o addr show") cat "$FAKE_IP_DIR/addr" ;;
  *) exit 1 ;;
esac
EOF
cat > "${T}/fakebin/ss" <<'EOF'
#!/bin/bash
cat "$FAKE_IP_DIR/ss" 2>/dev/null
EOF
cat > "${T}/fakebin/ansible-playbook" <<'EOF'
#!/bin/bash
echo "$(basename "$PWD") $*" >> "$FAKE_ANSIBLE_LOG"
exit "$FAKE_ANSIBLE_RC"
EOF
chmod +x "${T}/fakebin/"*
mkdir -p "${T}/ansible-dir"
touch "${T}/ansible-dir/retronas_dependencies.yml"
L='<BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel'
cat > "${T}/fakeip/link" <<EOF
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN mode DEFAULT group default qlen 1000\    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00
2: ens18: ${L} state UP mode DEFAULT group default qlen 1000\    link/ether bc:24:11:00:00:18 brd ff:ff:ff:ff:ff:ff
3: ens19: ${L} state UP mode DEFAULT group default qlen 1000\    link/ether bc:24:11:00:00:19 brd ff:ff:ff:ff:ff:ff
4: ens20: ${L} state UP mode DEFAULT group default qlen 1000\    link/ether bc:24:11:00:00:20 brd ff:ff:ff:ff:ff:ff
5: ens19.20@ens19: ${L} state UP mode DEFAULT group default qlen 1000\    link/ether bc:24:11:00:00:19 brd ff:ff:ff:ff:ff:ff
6: ens21: ${L} state DOWN mode DEFAULT group default qlen 1000\    link/ether bc:24:11:00:00:21 brd ff:ff:ff:ff:ff:ff
7: veth1a2b3c@if8: ${L} state UP mode DEFAULT group default\    link/ether 02:00:00:00:00:07 brd ff:ff:ff:ff:ff:ff
EOF
cat > "${T}/fakeip/addr" <<EOF
1: lo    inet 127.0.0.1/8 scope host lo\       valid_lft forever preferred_lft forever
2: ens18    inet 192.168.1.50/24 brd 192.168.1.255 scope global ens18\       valid_lft forever preferred_lft forever
2: ens18    inet6 fe80::be24:11ff:fe00:18/64 scope link \       valid_lft forever preferred_lft forever
3: ens19    inet 10.99.1.1/23 brd 10.99.1.255 scope global ens19\       valid_lft forever preferred_lft forever
4: ens20    inet 192.168.50.5/24 brd 192.168.50.255 scope global ens20\       valid_lft forever preferred_lft forever
5: ens19.20    inet 10.99.20.1/24 brd 10.99.20.255 scope global ens19.20\       valid_lft forever preferred_lft forever
EOF

reset_vars() { cp "${REPO}/ansible/retronas_vars.yml.default" "${T}/vars.yml"; : > "${T}/ansible.log"; }
hsh() {
  # run the helper with fakes, no ssh session unless SSH_CONNECTION is given
  RN_CONFIG=/nonexistent RN_ANCFG="${T}/vars.yml" RN_ANDIR="${T}/ansible-dir" RN_ANSIBLE_PLAYBOOK="${T}/fakebin/ansible-playbook" \
  FAKE_IP_DIR="${T}/fakeip" FAKE_ANSIBLE_LOG="${T}/ansible.log" FAKE_ANSIBLE_RC="${FAKE_RC:-0}" PATH="${T}/fakebin:$PATH" "$H" "$@"
}
varline() { grep "^$1:" "${T}/vars.yml"; }
sum() { cksum < "${T}/vars.yml"; }

reset_vars
OUT="$(hsh list 2>&1)"
check "list: shows the physical NICs with their IPs" 'echo "${OUT}" | grep -E "^ens18 +UP +nic " | grep -q "192.168.1.50/24"'
check "list: shows the VLAN interface as vlan with its IP" 'echo "${OUT}" | grep -E "^ens19.20 +UP +vlan " | grep -q "10.99.20.1/24"'
check "list: does not show lo or veth, shows a DOWN NIC" '! echo "${OUT}" | grep -qE "^(lo|veth)" && echo "${OUT}" | grep -qE "^ens21 +DOWN"'
check "list: has a header with the zone column" 'echo "${OUT}" | head -1 | grep -q ZONE'
OUT="$(hsh show 2>&1)"
check "show: classic layout on a fresh vars file" 'echo "${OUT}" | grep -q "retronas-retro:  eth0" && echo "${OUT}" | grep -q "retronas-modern: wlan0" && echo "${OUT}" | grep -q "not enabled" && echo "${OUT}" | grep -q "Layout: classic"'

echo "== helper: write, round trip, apply"
reset_vars
BEFORE_OTHER="$(grep -v -E '^retronas_net_(retro|modern)_interface(s)?:|^retronas_net_mgmt_' "${T}/vars.yml" | cksum)"
check "set: multi-NIC layout is accepted (VLAN + comma separated)" 'hsh set --retro "ens19, ens19.20" --modern ens18 --mgmt ens20 > "${T}/out.txt" 2>&1'
check "set: lists written as yaml flow lists" '[ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\", \"ens19.20\"]" ] && [ "$(varline retronas_net_modern_interfaces)" = "retronas_net_modern_interfaces: [\"ens18\"]" ] && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: [\"ens20\"]" ] && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: false" ]'
check "set: the first interface becomes the primary legacy interface (dnsmasq/dhcpcd/NM)" '[ "$(varline retronas_net_retro_interface)" = "retronas_net_retro_interface: \"ens19\"" ] && [ "$(varline retronas_net_modern_interface)" = "retronas_net_modern_interface: \"ens18\"" ]'
check "set: no other line of retronas_vars.yml was touched" '[ "$(grep -v -E "^retronas_net_(retro|modern)_interface(s)?:|^retronas_net_mgmt_" "${T}/vars.yml" | cksum)" = "${BEFORE_OTHER}" ]'
check "set: no key is duplicated" '[ "$(grep -c "^retronas_net_mgmt_interfaces:" "${T}/vars.yml")" = 1 ] && [ "$(grep -c "^retronas_net_retro_interfaces:" "${T}/vars.yml")" = 1 ]'
check "set: without --apply nothing was applied" '[ ! -s "${T}/ansible.log" ] && grep -q "Not applied yet" "${T}/out.txt"'
OUT="$(hsh show 2>&1)"
check "round trip: show reads the lists back" 'echo "${OUT}" | grep -q "retronas-retro:  ens19 ens19.20" && echo "${OUT}" | grep -q "retronas-modern: ens18" && echo "${OUT}" | grep -q "retronas-mgmt:   ens20" && echo "${OUT}" | grep -q "Layout: multi-NIC"'
OUT="$(hsh list 2>&1)"
check "round trip: list shows the zone of each interface" 'echo "${OUT}" | grep -E "^ens19.20 " | grep -q retronas-retro && echo "${OUT}" | grep -E "^ens20 " | grep -q retronas-mgmt && echo "${OUT}" | grep -E "^ens18 " | grep -q retronas-modern && echo "${OUT}" | grep -E "^ens21 " | grep -q "(none)"'
# the file the helper wrote is what the ansible role reads
mkdir -p "${T}/rt"; cp "${T}/vars.yml" "${T}/rt/vars.yml"
"${ANSIBLE_PLAYBOOK}" "${T}/layout.yml" -e "vars_file=${T}/rt/vars.yml" -e "outdir=${T}/rt/out" -e "repo=${REPO}" > "${T}/rt/ansible.log" 2>&1
jcheck "round trip: ansible reads the helper's retronas_vars.yml back to the same layout" "${T}/rt/out/result.json" 'd["retro"]==["ens19","ens19.20"] and d["modern"]==["ens18"] and d["mgmt"]==["ens20"] and d["mgmt_exclusive"] is False'
S1="$(sum)"
hsh set --retro "ens19 ens19.20" --modern ens18 --mgmt ens20 >/dev/null 2>&1
check "round trip: setting the same layout again is idempotent" '[ "$(sum)" = "${S1}" ]'
check "check: validates without writing" 'hsh check --retro ens19 --modern ens18 --mgmt ens21 --exclusive >/dev/null 2>&1; [ "$(sum)" = "${S1}" ]'
check "set: omitted zones keep their value" 'hsh set --mgmt ens21 >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: [\"ens21\"]" ] && [ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\", \"ens19.20\"]" ]'
check "set --mgmt \"\" clears the management zone (and exclusive)" 'hsh set --mgmt "" >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: []" ] && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: false" ]'
reset_vars
check "set --apply: runs the dependencies and then the zones playbook with pruning" 'hsh set --retro ens19 --modern ens18 --apply >/dev/null 2>&1 && grep -q "^ansible-dir retronas_dependencies.yml" "${T}/ansible.log" && grep -q "^ansible-dir install_firewalld-zones.yml -e zi_prune=true" "${T}/ansible.log"'
reset_vars
check "set --apply: a failing playbook is reported (non zero)" '! FAKE_RC=2 hsh set --retro ens19 --modern ens18 --apply >/dev/null 2>&1'
reset_vars
check "set: a vars file without the new keys gets them appended on a new line" 'grep -v -E "^retronas_net_(retro|modern|mgmt)_interfaces:|^retronas_net_mgmt_exclusive:" "${REPO}/ansible/retronas_vars.yml.default" | head -c -1 > "${T}/vars.yml" && hsh set --retro ens19 --modern ens18 >/dev/null 2>&1 && [ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\"]" ] && "${PYTHON}" -c "import yaml;yaml.safe_load(open(\"${T}/vars.yml\"))"'
reset_vars
hsh set --retro "ens19 ens19.20" --modern ens18 --mgmt ens20 >/dev/null 2>&1
check "reset: back to the classic layout" 'hsh reset >/dev/null 2>&1 && [ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: []" ] && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: []" ] && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: false" ]'
check "reset --apply: re-applies with pruning" 'hsh reset --apply >/dev/null 2>&1 && grep -q "install_firewalld-zones.yml -e zi_prune=true" "${T}/ansible.log"'

echo "== helper: input validation"
reset_vars; S0="$(sum)"
check "an interface in two zones is refused" '! hsh set --retro ens19 --modern ens19 >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
check "an invalid interface name is refused" '! hsh set --retro "ens19 bad/name" >/dev/null 2>&1 && ! hsh set --mgmt "averyveryverylongname0" >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
check "a leading dash name is refused" '! hsh set --retro "ens19 -rf" >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
check "duplicate names in one list are collapsed" 'hsh set --retro "ens19 ens19, ens19.20" >/dev/null 2>&1 && [ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\", \"ens19.20\"]" ]'
reset_vars; S0="$(sum)"
check "an unknown option is refused" '! hsh set --bogus >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
OUT="$(hsh check --retro ens99 2>&1)"
check "a NIC that does not exist (yet) only warns" 'echo "${OUT}" | grep -q "WARNING: ens99 does not exist" && echo "${OUT}" | grep -q "Check OK"'

echo "== helper: lockout safety guard"
reset_vars; S0="$(sum)"
check "exclusive ssh without a management interface is refused" '! hsh set --exclusive >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
check "exclusive ssh without a management interface cannot be forced" '! hsh set --exclusive --allow-lockout >/dev/null 2>&1 && [ "$(sum)" = "${S0}" ]'
# a session over ens18 (192.168.1.50)
export SSH_CONNECTION="192.168.1.10 51515 192.168.1.50 22"
OUT="$(hsh set --retro ens19 --modern ens18 --mgmt ens20 --exclusive 2>&1)"; RC=$?
check "exclusive: refused when your ssh session (ens18) is not a management interface" '[ ${RC} -eq 3 ] && echo "${OUT}" | grep -q "LOCKOUT RISK: your ssh session comes in on ens18" && [ "$(sum)" = "${S0}" ]'
check "exclusive: the same layout is allowed with --allow-lockout (console access)" 'hsh set --retro ens19 --modern ens18 --mgmt ens20 --exclusive --allow-lockout >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: true" ]'
reset_vars; S0="$(sum)"
check "exclusive: allowed when the ssh interface is the management interface" 'hsh set --retro ens19 --modern ens20 --mgmt ens18 --exclusive >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: true" ] && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: [\"ens18\"]" ]'
reset_vars; S0="$(sum)"
OUT="$(hsh set --retro ens19 --modern ens20 --mgmt "ens18 ens21" --exclusive 2>&1)"; RC=$?
check "exclusive: a second, down management NIC is fine when the ssh interface is a management one" '[ ${RC} -eq 0 ] && echo "${OUT}" | grep -q "WARNING: management interface ens21 has no IP"'
reset_vars; S0="$(sum)"
unset SSH_CONNECTION
OUT="$(hsh set --retro ens19 --modern ens18 --mgmt ens21 --exclusive 2>&1)"; RC=$?
check "exclusive: refused when no management interface has an IP (ens21 is down)" '[ ${RC} -eq 3 ] && echo "${OUT}" | grep -q "no management interface exists with an IP" && [ "$(sum)" = "${S0}" ]'
reset_vars
check "exclusive: allowed on the console when the management NIC has an IP" 'hsh set --retro ens19 --modern ens18 --mgmt ens20 --exclusive >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: true" ]'
check "exclusive can be turned off again with --no-exclusive" 'hsh set --no-exclusive >/dev/null 2>&1 && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: false" ]'
reset_vars
export SSH_CONNECTION="192.168.1.10 51515 192.168.1.50 22"
OUT="$(hsh set --retro ens19 --modern ens20 --mgmt ens21 2>&1)"; RC=$?
check "not exclusive: ssh stays open on retro/modern so a different management NIC is allowed, with a warning" '[ ${RC} -eq 0 ] && echo "${OUT}" | grep -q "WARNING: your ssh session interface ens18 is not in any RetroNAS zone"'
unset SSH_CONNECTION
# sudo drops SSH_CONNECTION, the established sessions are used instead
printf '0 0 192.168.1.50:22 192.168.1.10:51515\n' > "${T}/fakeip/ss"
reset_vars; S0="$(sum)"
OUT="$(hsh set --retro ens19 --modern ens21 --mgmt ens20 --exclusive 2>&1)"; RC=$?
check "established ssh sessions are used when SSH_CONNECTION is missing (sudo): refused when not on a management NIC" '[ ${RC} -eq 3 ] && echo "${OUT}" | grep -q "your ssh session comes in on ens18" && [ "$(sum)" = "${S0}" ]'
rm -f "${T}/fakeip/ss"

echo "== helper: interactive menu"
reset_vars
printf 'ens19, ens19.20\nens18\nens20\nn\ny\nn\n' | hsh menu > "${T}/menu.txt" 2>&1
check "menu: answers are saved after confirming, not applied when answering n" '[ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\", \"ens19.20\"]" ] && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: [\"ens20\"]" ] && [ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: false" ] && [ ! -s "${T}/ansible.log" ]'
check "menu: lists the live interfaces first" 'grep -q "^ens19.20 .*vlan" "${T}/menu.txt"'
printf '\n\nnone\ny\nn\n' | hsh menu > "${T}/menu2.txt" 2>&1
check "menu: Enter keeps the current lists, none clears the management zone" '[ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: [\"ens19\", \"ens19.20\"]" ] && [ "$(varline retronas_net_mgmt_interfaces)" = "retronas_net_mgmt_interfaces: []" ]'
reset_vars; S0="$(sum)"
printf 'ens19\nens18\nens20\nn\nn\n' | hsh menu > "${T}/menu3.txt" 2>&1
check "menu: declining the confirmation changes nothing" '[ "$(sum)" = "${S0}" ]'
export SSH_CONNECTION="192.168.1.10 51515 192.168.1.50 22"
printf 'ens19\nens20\nens21\ny\nWRONG\n' | hsh menu > "${T}/menu4.txt" 2>&1
check "menu: exclusive lockout needs LOCKOUT typed, anything else cancels and changes nothing" 'grep -q "LOCKOUT RISK" "${T}/menu4.txt" && grep -q "Cancelled" "${T}/menu4.txt" && [ "$(sum)" = "${S0}" ]'
printf 'ens19\nens21\nens20\ny\nLOCKOUT\ny\nn\n' | hsh menu > "${T}/menu5.txt" 2>&1
check "menu: typing LOCKOUT lets a console user continue" '[ "$(varline retronas_net_mgmt_exclusive)" = "retronas_net_mgmt_exclusive: true" ]'
unset SSH_CONNECTION
reset_vars
printf 'ens19\nens19\nnone\n' | hsh menu > "${T}/menu6.txt" 2>&1
check "menu: errors (duplicate interface) cannot be overridden" 'grep -q "listed more than once" "${T}/menu6.txt" && [ "$(varline retronas_net_retro_interfaces)" = "retronas_net_retro_interfaces: []" ]'

echo
echo "FIREWALLD MULTI-NIC TEST RESULT: ${PASS} passed, ${FAIL} failed"
[ "${FAIL}" -eq 0 ]
