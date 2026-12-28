#!/bin/bash
#
# Maintainer test for Apple II / IIGS NetBoot (a2boot + AFP). Renders templates,
# checks the helper, AppleTalk fallback, boot-file validation, AFP volume merge,
# systemd ordering, YAML/ansible, menu JSON, and shellcheck. No Apple ROM,
# GS/OS, or boot-block files are required: the test uses stand-in files.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-apple2-netboot.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_apple2_netboot"
PB="${REPO}/ansible/install_apple2_netboot.yml"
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
APPLE2="${RN_PATH}/apple2"
PREFIX="${RN_ROOT}/bin/netatalk4"
mkdir -p "${RN_ROOT}/scripts" "${PREFIX}/etc" "${PREFIX}/sbin" \
  "${T}/etc" "${T}/atalk-yes" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${APPLE2}" "${PREFIX}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, apple2, prefix, extra = sys.argv[1:8]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    apple2_dir=apple2,
    apple2_netatalk_prefix=prefix,
    apple2_a2boot_confdir=prefix + "/etc/a2boot",
    apple2_afp_volume="A2FILES",
    apple2_afp_boot_volume="A2BOOT",
    apple2_nbp_name="",
)
if extra:
    ctx.update(json.loads(extra))
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for F in apple2-netboot.sh install_apple2_netboot.sh apple2-netboot.conf \
         a2boot.service afp-apple2.conf drop-README.txt
do
  check "${F} renders" 'render "${TPL}/${F}.j2" "${T}/${F}"'
done
check "a2boot.service renders with NBP name" \
  'render "${TPL}/a2boot.service.j2" "${T}/a2boot-nbp.service" "{\"apple2_nbp_name\":\"RETROA2\"}"'
cp "${T}/apple2-netboot.sh" "${RN_ROOT}/scripts/"
cp "${T}/install_apple2_netboot.sh" "${RN_ROOT}/scripts/"
chmod +x "${RN_ROOT}/scripts/"*

CONF="${T}/etc/apple2-netboot.conf"
sed -e "s|^APPLE2_DIR=.*|APPLE2_DIR=\"${APPLE2}\"|" \
    -e "s|^A2BOOT_CONFDIR=.*|A2BOOT_CONFDIR=\"${PREFIX}/etc/a2boot\"|" \
    -e "s|^NETATALK_PREFIX=.*|NETATALK_PREFIX=\"${PREFIX}\"|" \
    "${T}/apple2-netboot.conf" > "${CONF}"

# stand-in Netatalk binaries (not Apple files)
printf '#!/bin/sh\necho a2boot-standin\n' > "${PREFIX}/sbin/a2boot"
printf '#!/bin/sh\necho netatalk-standin\n' > "${PREFIX}/sbin/netatalk"
chmod +x "${PREFIX}/sbin/a2boot" "${PREFIX}/sbin/netatalk"
cat > "${PREFIX}/etc/afp.conf" <<'EOF'
[Global]
uam list = uams_guest.so uams_dhx.so uams_dhx2.so
hostname = retroafp
appletalk = yes

[retronas]
path = /data/retronas
rwlist = retronas
EOF

echo "== scripts"
check "apple2-netboot.sh passes bash -n" 'bash -n "${T}/apple2-netboot.sh"'
check "install_apple2_netboot.sh passes bash -n" 'bash -n "${T}/install_apple2_netboot.sh"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck apple2-netboot.sh" 'shellcheck -S warning -e SC1090,SC1091,SC2034 "${T}/apple2-netboot.sh"'
  check "shellcheck install_apple2_netboot.sh" 'shellcheck -S warning "${T}/install_apple2_netboot.sh"'
  check "shellcheck test script" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "no unrendered jinja in helper" '! grep -q "{{" "${T}/apple2-netboot.sh" "${T}/apple2-netboot.conf"'
check "drop README tells the user to supply files" \
  'grep -q "YOUR OWN" "${T}/drop-README.txt" && grep -q "ProDOS16 Image" "${T}/drop-README.txt" && grep -q "does not include" "${T}/drop-README.txt"'
check "systemd unit starts after atalkd and netatalk" \
  'grep -q "After=network.target atalkd.service netatalk.service" "${T}/a2boot.service"'
check "systemd unit wants atalkd and netatalk" \
  'grep -q "Wants=atalkd.service netatalk.service" "${T}/a2boot.service"'
check "NBP name is passed to a2boot when set" 'grep -q -- "-n RETROA2" "${T}/a2boot-nbp.service"'
check "AFP snippet enables prodos and toupper" \
  'grep -q "prodos = yes" "${T}/afp-apple2.conf" && grep -q "casefold = toupper" "${T}/afp-apple2.conf"'
check "AFP snippet keeps A2BOOT last" \
  'python3 -c "t=open(\"${T}/afp-apple2.conf\").read(); raise SystemExit(0 if t.rfind(\"[A2BOOT]\")>t.rfind(\"[A2FILES]\") else 1)"'

helper() {
  APPLE2_NETBOOT_CONF="${CONF}" \
  APPLE2_SKIP_SYSTEMD=1 \
  APPLE2_SKIP_MODPROBE=1 \
  AFP_CONF="${PREFIX}/etc/afp.conf" \
  AFP_SNIPPET="${PREFIX}/etc/afp-apple2.conf" \
  NETATALK_PREFIX="${PREFIX}" \
  ATALK_PROC="${ATALK_PROC:-${T}/missing-atalk}" \
  bash "${RN_ROOT}/scripts/apple2-netboot.sh" "$@"
}

echo "== init-dirs and missing boot files"
OUT="$(ATALK_PROC="${T}/missing-atalk" helper init-dirs 2>&1)" || true
check "init-dirs creates apple2 layout" \
  '[ -d "${APPLE2}/a2boot" ] && [ -d "${APPLE2}/A2FILES" ] && [ -d "${APPLE2}/A2BOOT/SYSTEM" ] && [ -d "${APPLE2}/A2BOOT/USERS" ]'
check "init-dirs does not invent Apple boot files" \
  '[ ! -e "${APPLE2}/a2boot/ProDOS16 Image" ] && [ ! -e "${APPLE2}/a2boot/ProDOS16 Boot Blocks" ]'
check "init-dirs links netatalk a2boot confdir at the drop folder" \
  '[ -L "${PREFIX}/etc/a2boot" ] && [ "$(readlink "${PREFIX}/etc/a2boot")" = "${APPLE2}/a2boot" ]'
check "init-dirs writes a README" '[ -f "${APPLE2}/README.txt" ]'

OUT="$(ATALK_PROC="${T}/missing-atalk" helper check 2>&1)" || true
check "check fails when boot files are missing" 'echo "${OUT}" | grep -q "MISSING"'
check "check names ProDOS16 Image" 'echo "${OUT}" | grep -q "ProDOS16 Image"'
check "check names IIe boot blocks" 'echo "${OUT}" | grep -q "Apple :2f:2fe Boot Blocks"'
check "check warns when AppleTalk is unavailable" 'echo "${OUT}" | grep -qi "AppleTalk is unavailable"'
check "status stays exit 0 for the menu" 'ATALK_PROC="${T}/missing-atalk" helper status >/dev/null'

echo "== AFP apply"
ATALK_PROC="${T}/atalk-yes" helper apply >/dev/null
check "apply merges Apple II volumes into afp.conf" \
  'grep -q "BEGIN RetroNAS Apple II NetBoot" "${PREFIX}/etc/afp.conf" && grep -q "path = ${APPLE2}/A2BOOT" "${PREFIX}/etc/afp.conf"'
check "apply keeps A2BOOT as the last volume" \
  'python3 -c "
t=open(\"${PREFIX}/etc/afp.conf\").read()
raise SystemExit(0 if t.rfind(\"[A2BOOT]\")>t.rfind(\"[A2FILES]\")>t.rfind(\"[retronas]\") else 1)
"'
check "apply adds IIGS UAMs without dropping existing ones" \
  'grep -q "uams_guest.so" "${PREFIX}/etc/afp.conf" && grep -q "uams_clrtxt.so" "${PREFIX}/etc/afp.conf" && grep -q "uams_randnum.so" "${PREFIX}/etc/afp.conf"'
# re-apply must stay idempotent
ATALK_PROC="${T}/atalk-yes" helper apply >/dev/null
check "second apply does not duplicate the Apple II block" \
  '[ "$(grep -c "BEGIN RetroNAS Apple II NetBoot" "${PREFIX}/etc/afp.conf")" = "1" ]'

echo "== stand-in boot files (not Apple ROMs)"
printf 'STANDIN-P16-BLOCKS' > "${APPLE2}/a2boot/ProDOS16 Boot Blocks"
printf 'STANDIN-P16-IMAGE' > "${APPLE2}/a2boot/ProDOS16 Image"
printf 'STANDIN-IIE-BLOCKS' > "${APPLE2}/a2boot/Apple IIe Boot Blocks"
ATALK_PROC="${T}/atalk-yes" helper init-dirs >/dev/null
check "init-dirs aliases Apple IIe Boot Blocks to the a2boot filename" \
  '[ -f "${APPLE2}/a2boot/Apple :2f:2fe Boot Blocks" ]'
OUT="$(ATALK_PROC="${T}/atalk-yes" helper check 2>&1)" || true
check "required boot files now report ok" \
  'echo "${OUT}" | grep -q "ok      ProDOS16 Image" && echo "${OUT}" | grep -q "ok      ProDOS16 Boot Blocks"'
check "check reports AFP volumes" 'echo "${OUT}" | grep -q "ok      A2BOOT"'
check "check still notes missing GS/OS START" 'echo "${OUT}" | grep -q "START.GS.OS"'

echo "== preview and guide"
OUT="$(helper preview 2>&1)" || true
check "preview prints drop folder and AFP snippet" \
  'echo "${OUT}" | grep -q "Boot drop folder" && echo "${OUT}" | grep -q "prodos = yes" && echo "${OUT}" | grep -q "A2BOOT"'
OUT="$(helper guide 2>&1)" || true
check "guide covers IIGS Control Panel slots" \
  'echo "${OUT}" | grep -q "Control Panel" && echo "${OUT}" | grep -q "Slots" && echo "${OUT}" | grep -q "AppleTalk" && echo "${OUT}" | grep -q "Startup Slot"'
check "guide covers Workstation Card" 'echo "${OUT}" | grep -q "Workstation Card"'
check "guide says RetroNAS does not include Apple files" 'echo "${OUT}" | grep -qi "does not include"'

echo "== menu argument handling"
# script_runner.sh invokes: bash script <args> <args again>
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "Apple II NetBoot status"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper init-dirs init-dirs pause 2>&1)" || true
check "init-dirs init-dirs pause runs init-dirs" 'echo "${OUT}" | grep -q "Apple II folders ready"'
check "init-dirs init-dirs pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper preview preview pause 2>&1)" || true
check "preview preview pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper guide guide pause 2>&1)" || true
check "guide guide pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

echo "== AppleTalk fallback and missing a2boot"
rm -f "${PREFIX}/sbin/a2boot"
OUT="$(ATALK_PROC="${T}/missing-atalk" helper check 2>&1)" || true
check "check fails when a2boot binary is missing" 'echo "${OUT}" | grep -q "MISSING a2boot"'
check "missing AppleTalk leaves a2boot described as stopped" \
  'echo "${OUT}" | grep -q "a2boot is stopped"'
# restore stand-in binary
printf '#!/bin/sh\necho a2boot-standin\n' > "${PREFIX}/sbin/a2boot"
chmod +x "${PREFIX}/sbin/a2boot"

echo "== playbook, menu, files"
check "apple2_netboot.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/apple2_netboot.json"'
check "install.json is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/apple2_netboot.json"))["menu"]
assert menu["id"] == "apple2_netboot"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Check"]["command"] == "apple2-netboot" and scripts["Check"]["args"].startswith("status")
assert scripts["Init folders"]["args"].startswith("init-dirs")
assert scripts["Preview"]["args"].startswith("preview")
assert scripts["IIGS Guide"]["args"].startswith("guide")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "apple2_netboot"]
assert len(e) == 1 and e[0]["index"] == "111" and e[0]["type"] == "dialog"
import yaml
play = [p for p in yaml.safe_load(open(repo + "/ansible/install_apple2_netboot.yml")) if isinstance(p, dict) and "vars" in p][0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_apple2_netboot")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert "drop-README.txt" in have
text = open(repo + "/ansible/install_apple2_netboot.yml").read()
assert "/proc/net/atalk" in text and "/proc/net/appletalk" in text
assert "failed_when: false" in text
assert "a2boot" in text and "atalkd" in text and "netatalk" in text
# systemd start order in the playbook loop
assert text.find("- atalkd") < text.find("- netatalk") < text.find("- a2boot")
# no Apple binaries in the tree
banned = {
    "ProDOS16 Image", "ProDOS16 Boot Blocks", "Apple :2f:2fe Boot Blocks",
    "GS.OS", "START.GS.OS", "ProDOS",
}
for root, dirs, files in os.walk(repo):
    if ".git" in root.split(os.sep):
        continue
    for fn in files:
        if fn in banned:
            raise SystemExit("copyrighted Apple file present: " + fn)
print("menu+playbook ok")
PY
check "menu JSON, install index 111, templates, no Apple boot files in git" '[ $? -eq 0 ]'
check "README documents Apple II NetBoot and a2boot" \
  'grep -q "Apple II / IIGS NetBoot" "${REPO}/README.md" && grep -q "a2boot" "${REPO}/README.md" && grep -q "Startup Slot" "${REPO}/README.md"'
check "defaults mention apple2" 'grep -q "retronas_apple2_afp_boot_volume" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook probes AppleTalk and leaves a2boot stopped without it" \
  'grep -q "/proc/net/atalk" "${PB}" && grep -q "leave a2boot stopped" "${PB}"'
check "playbook checks Netatalk 4 a2boot build options" \
  'grep -q "with-appletalk" "${PB}" && grep -q "netatalk4" "${PB}"'
check "ensure script rebuilds Netatalk with appletalk when a2boot is missing" \
  'grep -q "with-appletalk=true" "${T}/install_apple2_netboot.sh"'
"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_apple2_netboot.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
else
  skip "YAML check (python yaml missing)"
fi
if [ -n "${ANSIBLE_PLAYBOOK}" ] && command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_apple2_netboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_apple2_netboot.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "APPLE2 NETBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
