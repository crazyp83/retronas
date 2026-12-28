#!/bin/bash
#
# Maintainer test for the AppleTalk Print Server (Netatalk 4 papd -> CUPS).
# Renders templates, checks the playbook, papd.conf, kernel-probe fallback,
# helper CLI subcommands, and menu JSON. No root, CUPS daemon, or AppleTalk
# kernel module are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-appletalk-print.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_appletalk_print"
PLAY="${REPO}/ansible/install_appletalk_print.yml"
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
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/netatalk4/etc" "${RN_ROOT}/bin/netatalk4/sbin" \
  "${RN_ROOT}/bin/netatalk4/bin" "${RN_PATH}/print/pdf" "${T}/atalk-yes" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, extra = sys.argv[1:6]
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    papd_cupsautoadd=True,
    papd_zone="RetroNAS",
    papd_nbp_type="LaserWriter",
    papd_operator="root",
    papd_ppd="",
    papd_printers=[],
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "appletalk-print.sh renders" 'render "${TPL}/appletalk-print.sh.j2" "${RN_ROOT}/scripts/appletalk-print.sh"'
check "default papd.conf renders" 'render "${TPL}/papd.conf.j2" "${T}/papd.conf"'
check "custom-zone papd.conf renders" 'render "${TPL}/papd.conf.j2" "${T}/papd-zone.conf" "{\"papd_zone\":\"RetroNAS VLAN10\"}"'
check "explicit printer papd.conf renders" 'render "${TPL}/papd.conf.j2" "${T}/papd-explicit.conf" "{\"papd_printers\":[{\"name\":\"RetroNAS PDF\",\"queue\":\"RetroNAS-PDF\",\"zone\":\"RetroNAS\",\"type\":\"LaserWriter\",\"ppd\":\"\"}]}"'
check "cupsautoadd-off papd.conf renders" 'render "${TPL}/papd.conf.j2" "${T}/papd-manual.conf" "{\"papd_cupsautoadd\":false,\"papd_printers\":[{\"name\":\"LabWriter\",\"queue\":\"RetroNAS-PDF\",\"zone\":\"Lab\",\"type\":\"LaserWriter\"}]}"'
check "papd.service renders" 'render "${TPL}/papd.service.j2" "${T}/papd.service"'
check "cups-pdf.conf renders" 'render "${TPL}/cups-pdf.conf.j2" "${T}/cups-pdf.conf"'
mkdir -p "${RN_ROOT}/share/retronas-print"
check "apparmor override renders" 'render "${TPL}/usr.lib.cups.backend.cups-pdf.j2" "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf"'
chmod +x "${RN_ROOT}/scripts/appletalk-print.sh"
HELPER="${RN_ROOT}/scripts/appletalk-print.sh"

echo "== syntax"
check "appletalk-print.sh passes bash -n" 'bash -n "${HELPER}"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "appletalk-print.sh passes shellcheck" 'shellcheck -S warning -e SC1090,SC1091,SC2034 "${HELPER}"'
  check "test script passes shellcheck" 'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi

echo "== papd.conf rendering"
check "default papd.conf starts with cupsautoadd LaserWriter zone" \
  'grep -q "^cupsautoadd:LaserWriter@RetroNAS:op=root:$" "${T}/papd.conf"'
check "custom zone is written on cupsautoadd" \
  'grep -q "^cupsautoadd:LaserWriter@RetroNAS VLAN10:op=root:$" "${T}/papd-zone.conf"'
check "explicit printer maps RetroNAS-PDF" \
  'grep -q "RetroNAS PDF:LaserWriter@RetroNAS:" "${T}/papd-explicit.conf" && grep -q ":pr=RetroNAS-PDF:" "${T}/papd-explicit.conf"'
check "cupsautoadd stays first when explicit printers exist" \
  'python3 -c "import pathlib; t=pathlib.Path(\"${T}/papd-explicit.conf\").read_text().splitlines(); a=[l for l in t if l.strip() and not l.strip().startswith(\"#\")]; assert a[0].startswith(\"cupsautoadd\")"'
check "manual papd.conf omits cupsautoadd" \
  '! grep -q "^cupsautoadd" "${T}/papd-manual.conf" && grep -q "LabWriter:LaserWriter@Lab:" "${T}/papd-manual.conf"'
check "cups-pdf.conf points Out to print/pdf" 'grep -q "^Out ${RN_PATH}/print/pdf$" "${T}/cups-pdf.conf"'
check "apparmor override allows print/pdf writes" \
  'grep -Fq "\"${RN_PATH}/print/pdf/\" rw," "${RN_ROOT}/share/retronas-print/usr.lib.cups.backend.cups-pdf"'

echo "== systemd unit"
U="${T}/papd.service"
check "unit starts papd with the RetroNAS papd.conf" \
  'grep -q "sbin/papd -f ${RN_ROOT}/bin/netatalk4/etc/papd.conf" "${U}"'
check "unit waits for cups and atalkd" \
  'grep -q "^After=network-online.target cups.service atalkd.service$" "${U}" && grep -q "^Requires=atalkd.service$" "${U}"'
check "unit wants cups" 'grep -q "^Wants=cups.service$" "${U}"'
check "unit wanted by multi-user" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== default vars and playbook"
check "default cupsautoadd is true" 'grep -q "^retronas_papd_cupsautoadd: true" "${REPO}/ansible/retronas_vars.yml.default"'
check "default papd zone is empty" 'grep -q "^retronas_papd_zone: \"\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default NBP type is LaserWriter" 'grep -q "^retronas_papd_nbp_type: \"LaserWriter\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "default printer list is empty" 'grep -q "^retronas_papd_printers: \[\]" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
"${PYTHON}" - "${PLAY}" "${REPO}" <<'PY'
import sys, yaml, os
play = yaml.safe_load(open(sys.argv[1]))[0]
repo = sys.argv[2]
v = play["vars"]
for key, val in v.items():
    if str(key).startswith("retronas_papd_") or str(key).startswith("retronas_appletalk_"):
        raise SystemExit("play vars must use distinct local names, found " + key)
    text = str(val)
    if key.startswith("retronas_") and ("{{ " + key) in text:
        raise SystemExit("self-referential var " + key)
assert "retronas_papd_cupsautoadd" in str(v["papd_cupsautoadd"])
assert "retronas_appletalk_zone" in str(v["appletalk_zone"])
tasks = play["tasks"]
probe = [t for t in tasks if "probe AppleTalk kernel" in t.get("name", "")]
assert probe and "ansible.builtin.shell" in probe[0]
assert probe[0].get("register") == "appletalk_print_atalk_probe"
names = " ".join(t.get("name", "") for t in tasks)
assert "warn when AppleTalk is unavailable" in names
assert "leave papd stopped" in names
assert "start atalkd before papd" in names
assert "enable and start papd after cups and atalkd" in names
assert "Create RetroNAS-PDF virtual printer when missing" in names
assert "Set RetroNAS-PDF as default only when CUPS has no default" in names
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_appletalk_print")}
need = {t["name"] for t in v["templates"]}
assert need <= have, (need, have)
assert "papd.conf" in have
print("playbook checks ok")
PY
check "playbook uses distinct vars, kernel fallback, and CUPS/atalkd ordering" '[ $? -eq 0 ]'
check "playbook has no self-referential retronas_papd vars" \
  '! grep -E "^[[:space:]]*retronas_papd_[a-z_]+:[[:space:]]*\"\{\{[[:space:]]*retronas_papd_" "${PLAY}"'
check "playbook requires Netatalk 4 first" 'grep -q "Install Netatalk 4 first" "${PLAY}"'
check "playbook reuses the Printing AppArmor helper when present" \
  'grep -q "retronas-print-apparmor.sh" "${PLAY}"'
check "playbook keeps an existing CUPS default" 'grep -q "no system default" "${PLAY}"'
check "playbook does not recreate RetroNAS-PDF when it already exists" \
  'grep -q "lpstat -p RetroNAS-PDF" "${PLAY}"'
check "Netatalk 4 build enables CUPS" 'grep -q "with-cups=true" "${REPO}/ansible/templates/install_netatalk4/install_netatalk4.sh.j2"'
check "Netatalk 4 installer installs libcups2-dev" 'grep -q "libcups2-dev" "${REPO}/ansible/install_netatalk4.yml"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check install_appletalk_print.yml" \
    '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_appletalk_print.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== AppleTalk proc path regression (/proc/net/atalk)"
check "playbook probes /proc/net/atalk" 'grep -q "\\[ -d /proc/net/atalk \\]" "${PLAY}"'
check "playbook still accepts /proc/net/appletalk as a fallback name" \
  'grep -q "\\[ -d /proc/net/atalk \\] || \\[ -d /proc/net/appletalk \\]" "${PLAY}"'
check "playbook no longer probes only /proc/net/appletalk" \
  '! grep -q "if \\[ -d /proc/net/appletalk \\]; then" "${PLAY}"'
check "helper default probe path is /proc/net/atalk" \
  'grep -qxF "ATALK_PROC=\"\${ATALK_PROC:-/proc/net/atalk}\"" "${HELPER}"'
check "helper accepts /proc/net/appletalk when ATALK_PROC is unset" \
  'grep -q "ATALK_PROC_EXPLICIT}" "${HELPER}" && grep -q "\[ -d /proc/net/appletalk \]" "${HELPER}"'
check "README documents the /proc/net/atalk probe" 'grep -q "/proc/net/atalk" "${REPO}/README.md"'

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

check "playbook leaves papd disabled on fallback" \
  'grep -A8 "leave papd stopped" "${PLAY}" | grep -q "enabled: false"'
check "playbook starts atalkd only when AppleTalk is available" \
  'grep -A6 "start atalkd before papd" "${PLAY}" | grep -q "appletalk_print_ok"'

echo "== helper CLI"
# Fake papd/atalkd so check can run without a real Netatalk install.
printf '#!/bin/sh\nexit 0\n' > "${RN_ROOT}/bin/netatalk4/sbin/papd"
printf '#!/bin/sh\nexit 0\n' > "${RN_ROOT}/bin/netatalk4/sbin/atalkd"
chmod +x "${RN_ROOT}/bin/netatalk4/sbin/papd" "${RN_ROOT}/bin/netatalk4/sbin/atalkd"
# Pretend papd is linked against CUPS by wrapping ldd.
cat > "${T}/bin/ldd" <<'MOCK'
#!/bin/bash
echo "	libcups.so.2 => /usr/lib/libcups.so.2"
MOCK
chmod +x "${T}/bin/ldd"

run_helper() {
  PATH="${T}/bin:${PATH}" \
  VARS_FILE="${VARS_FILE:-${T}/missing-vars.yml}" \
  PAPD_CONF="${PAPD_CONF:-${RN_ROOT}/bin/netatalk4/etc/papd.conf}" \
  ATALK_PROC="${ATALK_PROC:-${T}/no-atalk}" \
  NETATALK_PREFIX="${RN_ROOT}/bin/netatalk4" \
  PAPD_BIN="${RN_ROOT}/bin/netatalk4/sbin/papd" \
  ATALKD_BIN="${RN_ROOT}/bin/netatalk4/sbin/atalkd" \
  SKIP_SYSTEMD=1 \
  SKIP_MODPROBE=1 \
  bash "${HELPER}" "$@"
}

OUT="$(run_helper preview)"
check "preview prints cupsautoadd LaserWriter RetroNAS" \
  'echo "${OUT}" | grep -q "cupsautoadd:LaserWriter@RetroNAS:op=root:"'
OUT="$(PAPD_ZONE="Lab Zone" run_helper preview)"
check "preview honours a custom PAPD_ZONE" \
  'echo "${OUT}" | grep -q "cupsautoadd:LaserWriter@Lab Zone:op=root:"'
OUT="$(PAPD_PRINTERS_JSON='[{"name":"RetroNAS PDF","queue":"RetroNAS-PDF","zone":"RetroNAS","type":"LaserWriter"}]' run_helper preview)"
check "preview prints an explicit queue mapping" \
  'echo "${OUT}" | grep -q "RetroNAS PDF:LaserWriter@RetroNAS:" && echo "${OUT}" | grep -q ":pr=RetroNAS-PDF:"'

render "${TPL}/papd.conf.j2" "${RN_ROOT}/bin/netatalk4/etc/papd.conf"
OUT="$(ATALK_PROC="${T}/no-atalk" run_helper status 2>&1)" || true
check "status reports AppleTalk missing" 'echo "${OUT}" | grep -q "appletalk: NOT available"'
check "status prints papd.conf" 'echo "${OUT}" | grep -q "cupsautoadd:LaserWriter@RetroNAS"'

OUT="$(ATALK_PROC="${T}/no-atalk" run_helper check 2>&1)" || true
check "check accepts the kernel fallback and still validates papd.conf" \
  'echo "${OUT}" | grep -q "kernel AppleTalk is not available" && echo "${OUT}" | grep -q "cupsautoadd is the first papd.conf entry"'

OUT="$(ATALK_PROC="${T}/atalk-yes" run_helper check 2>&1)" || true
check "check with AppleTalk present still validates cupsautoadd and zone" \
  'echo "${OUT}" | grep -q "kernel AppleTalk is available" && echo "${OUT}" | grep -q "zone RetroNAS"'

# Broken config: cupsautoadd is not first.
cat > "${T}/papd-bad.conf" <<'EOF'
RetroNAS-PDF:LaserWriter@RetroNAS:pr=RetroNAS-PDF:op=root:
cupsautoadd:LaserWriter@RetroNAS:op=root:
EOF
OUT="$(PAPD_CONF="${T}/papd-bad.conf" ATALK_PROC="${T}/atalk-yes" run_helper check 2>&1)" || true
check "check fails when cupsautoadd is not first" 'echo "${OUT}" | grep -q "cupsautoadd must be the first"'

OUT="$(run_helper list 2>&1)" || true
check "list shows papd.conf Chooser printers" 'echo "${OUT}" | grep -q "cupsautoadd:LaserWriter@RetroNAS"'
check "list mentions NBP LaserWriter registrations" 'echo "${OUT}" | grep -q "NBP LaserWriter"'

OUT="$(run_helper restart 2>&1)" || true
check "restart is safe when systemd is skipped" 'echo "${OUT}" | grep -q "systemd skipped"'
OUT="$(run_helper reload 2>&1)" || true
check "reload is safe when systemd is skipped" 'echo "${OUT}" | grep -q "systemd skipped"'
OUT="$(run_helper guide 2>&1)" || true
check "guide documents LaserWriter 8, PPD, and custom zone" \
  'echo "${OUT}" | grep -q "LaserWriter 8" && echo "${OUT}" | grep -q "PPD" && echo "${OUT}" | grep -qi "zone"'

echo "== menu argument handling"
OUT="$(printf '\n' | ATALK_PROC="${T}/no-atalk" run_helper status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "AppleTalk kernel"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(ATALK_PROC="${T}/no-atalk" run_helper status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper preview preview pause 2>&1)" || true
check "preview preview pause prints papd.conf" 'echo "${OUT}" | grep -q "cupsautoadd"'
check "preview preview pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper list list pause 2>&1)" || true
check "list list pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | run_helper guide guide pause 2>&1)" || true
check "guide guide pause documents Chooser setup" 'echo "${OUT}" | grep -q "Chooser"'

run_helper_default_proc() {
  env -u ATALK_PROC \
    PATH="${T}/bin:${PATH}" \
    VARS_FILE="${T}/missing-vars.yml" \
    PAPD_CONF="${RN_ROOT}/bin/netatalk4/etc/papd.conf" \
    NETATALK_PREFIX="${RN_ROOT}/bin/netatalk4" \
    PAPD_BIN="${RN_ROOT}/bin/netatalk4/sbin/papd" \
    ATALKD_BIN="${RN_ROOT}/bin/netatalk4/sbin/atalkd" \
    SKIP_SYSTEMD=1 SKIP_MODPROBE=1 \
    bash "${HELPER}" "$@"
}
OUT="$(run_helper_default_proc status 2>&1)" || true
if [ -d /proc/net/atalk ]; then
  check "helper with ATALK_PROC unset sees kernel AppleTalk at /proc/net/atalk" \
    'echo "${OUT}" | grep -q "appletalk: available (/proc/net/atalk)"'
elif [ -d /proc/net/appletalk ]; then
  check "helper with ATALK_PROC unset falls back to /proc/net/appletalk" \
    'echo "${OUT}" | grep -q "appletalk: available (/proc/net/appletalk)"'
else
  check "helper with ATALK_PROC unset runs cleanly without AppleTalk" \
    'echo "${OUT}" | grep -q "appletalk: NOT available"'
fi

echo "== menu, README, install.json"
check "appletalk_print.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/appletalk_print.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/appletalk_print.json"))["menu"]
assert menu["id"] == "appletalk_print"
scripts = {i["title"]: i for i in menu["items"] if i["type"] == "script"}
assert scripts["Print Status"]["command"] == "appletalk-print"
assert scripts["Print Status"]["args"] == "status pause"
assert scripts["Print Check"]["args"] == "check pause"
assert scripts["List Printers"]["args"] == "list pause"
assert scripts["Preview papd.conf"]["args"] == "preview pause"
assert scripts["Restart papd"]["args"] == "restart pause"
assert scripts["Reload papd"]["args"] == "reload pause"
assert scripts["Chooser Guide"]["args"] == "guide pause"
services = {i["title"]: i for i in menu["items"] if i["type"].startswith("service_")}
assert services["Start"]["command"] == "papd"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in install]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], idx
# entries added after this module extend the menu, so only require that 114 is still the last or later
assert int(idx[-1]) >= 114, idx
e = [i for i in install if i.get("id") == "appletalk_print"]
assert len(e) == 1 and e[0]["index"] == "114" and e[0]["type"] == "dialog"
assert e[0]["command"] == "appletalk_print"
print("menu ok")
PY
check "AppleTalk Print submenu items and install.json indexes stay sequential from 001" '[ $? -eq 0 ]'
check "README documents Chooser LaserWriter 8, PPD selection, and custom zone" \
  'grep -q "LaserWriter 8" "${REPO}/README.md" && grep -q "retronas_papd_zone" "${REPO}/README.md" && grep -q "cupsautoadd" "${REPO}/README.md" && grep -q "Generic" "${REPO}/README.md"'
check "helper is listed in the playbook templates" 'grep -q "appletalk-print.sh" "${PLAY}"'
check "install command matches the playbook name" \
  'grep -q "\"command\": \"appletalk_print\"" "${REPO}/config/menu/appletalk_print.json" && [ -f "${REPO}/ansible/install_appletalk_print.yml" ]'

echo
echo "APPLETALK PRINT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
