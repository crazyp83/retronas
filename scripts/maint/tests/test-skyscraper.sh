#!/bin/bash
#
# Maintainer test for the Skyscraper ROM scraper module: renders templates, checks
# platform mapping, config.ini generation, 0600 credential safety, duplicated-arg
# pause handling, menu JSON, default vars and Ansible syntax.
#
# No Qt build and no network scrape are required. A stub Skyscraper binary stands
# in for the real program.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-skyscraper.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_skyscraper"
PLAY="${REPO}/ansible/install_skyscraper.yml"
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
CONF_DIR="${T}/etc/retronas/skyscraper"
ROMS="${RN_PATH}/roms"
CACHE="${RN_PATH}/skyscraper-cache"
HOME_DIR="${RN_PATH}/skyscraper-home"
PREFIX="${RN_ROOT}/bin/skyscraper"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${CONF_DIR}" "${ROMS}/nintendo/snes" \
  "${ROMS}/nintendo/nes" "${ROMS}/sega/megadrive" "${CACHE}" "${HOME_DIR}" "${PREFIX}"
printf 'dummy-snes-rom' > "${ROMS}/nintendo/snes/Test Game.sfc"
printf 'dummy-nes-rom' > "${ROMS}/nintendo/nes/Test Game.nes"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${ROMS}" "${CACHE}" "${HOME_DIR}" \
    "${CONF_DIR}" "${PREFIX}" <<'PY'
import sys, jinja2
src, dest, root, rpath, roms, cache, home, conf, prefix = sys.argv[1:10]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_root=root,
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    skyscraper_roms=roms,
    skyscraper_cache=cache,
    skyscraper_home=home,
    skyscraper_conf_dir=conf,
    skyscraper_config=conf + "/config.ini",
    skyscraper_credentials=conf + "/credentials.ini",
    skyscraper_map=conf + "/platforms.map",
    skyscraper_prefix=prefix,
    skyscraper_frontend="emulationstation",
    skyscraper_source="screenscraper",
    skyscraper_src=root + "/src/skyscraper",
    skyscraper_commit="bcc67fd7ed8343194225d5287550dfdbf56e1390",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "skyscraper.sh renders"          'render "${TPL}/skyscraper.sh.j2" "${RN_ROOT}/scripts/skyscraper.sh"'
check "install_skyscraper.sh renders"  'render "${TPL}/install_skyscraper.sh.j2" "${RN_ROOT}/scripts/install_skyscraper.sh"'
check "skyscraper.conf renders"        'render "${TPL}/skyscraper.conf.j2" "${RN_ROOT}/etc/skyscraper.conf"'
check "platforms.map renders"          'render "${TPL}/platforms.map.j2" "${CONF_DIR}/platforms.map"'
check "config.ini renders"             'render "${TPL}/config.ini.j2" "${CONF_DIR}/config.ini"'
check "credentials.ini renders"        'render "${TPL}/credentials.ini.j2" "${CONF_DIR}/credentials.ini"'
chmod +x "${RN_ROOT}/scripts/skyscraper.sh" "${RN_ROOT}/scripts/install_skyscraper.sh"
chmod 0600 "${CONF_DIR}/credentials.ini"
HELPER="${RN_ROOT}/scripts/skyscraper.sh"

# Point the helper at the temp tree even if the rendered conf is sourced.
export SKYSCRAPER_CONF="${RN_ROOT}/etc/skyscraper.conf"
export SKYSCRAPER_BIN="${PREFIX}/Skyscraper"
export SKYSCRAPER_ROMS="${ROMS}"
export SKYSCRAPER_CACHE="${CACHE}"
export SKYSCRAPER_HOME="${HOME_DIR}"
export SKYSCRAPER_CONFIG="${CONF_DIR}/config.ini"
export SKYSCRAPER_CREDENTIALS="${CONF_DIR}/credentials.ini"
export SKYSCRAPER_MAP="${CONF_DIR}/platforms.map"
export SKYSCRAPER_FRONTEND="emulationstation"
export SKYSCRAPER_SOURCE="screenscraper"

cat > "${PREFIX}/Skyscraper" <<'EOF'
#!/bin/bash
echo "Skyscraper 3.21.2-stub"
printf '%s\n' "$@" > "${SKYSCRAPER_STUB_LOG:-/tmp/skyscraper-stub.args}"
exit 0
EOF
chmod +x "${PREFIX}/Skyscraper"
export SKYSCRAPER_STUB_LOG="${T}/stub.args"

echo "== syntax"
check "skyscraper.sh passes bash -n"         'bash -n "${HELPER}"'
check "install_skyscraper.sh passes bash -n" 'bash -n "${RN_ROOT}/scripts/install_skyscraper.sh"'
check "test script passes bash -n"           'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1
then
  check "skyscraper.sh passes shellcheck"         'shellcheck -S warning "${HELPER}"'
  check "install_skyscraper.sh passes shellcheck" 'shellcheck -S warning "${RN_ROOT}/scripts/install_skyscraper.sh"'
  check "test script passes shellcheck"           'shellcheck -S warning "$0"'
else
  skip "shellcheck not installed"
fi
check "no unrendered jinja in helper" '! grep -q "{{" "${HELPER}" "${RN_ROOT}/etc/skyscraper.conf" "${CONF_DIR}/platforms.map"'

echo "== default vars and config rendering"
check "defaults mention skyscraper roms"  'grep -q retronas_skyscraper_roms "${REPO}/ansible/retronas_vars.yml.default"'
check "defaults mention skyscraper cache" 'grep -q retronas_skyscraper_cache "${REPO}/ansible/retronas_vars.yml.default"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "rendered config.ini points at the cache" 'grep -q "cacheFolder=\"${CACHE}\"" "${CONF_DIR}/config.ini"'
check "rendered config.ini mentions the ROM tree" 'grep -q "${ROMS}" "${CONF_DIR}/config.ini"'
check "rendered credentials.ini has empty secrets" 'grep -q "^screenscraper_password=\"\"$" "${CONF_DIR}/credentials.ini"'
check "credentials template is not world readable in the playbook" 'grep -q "mode: \"0600\"" "${PLAY}" && grep -q credentials.ini "${PLAY}"'

echo "== write-config"
OUT="$(bash "${HELPER}" write-config 2>&1)" || true
check "write-config succeeds" 'echo "${OUT}" | grep -q "Wrote ${SKYSCRAPER_CONFIG}"'
check "config.ini keeps the cache folder" 'grep -q "cacheFolder=\"${CACHE}\"" "${CONF_DIR}/config.ini"'
check "config.ini maps snes to nintendo/snes" 'grep -A3 "^\[snes\]$" "${CONF_DIR}/config.ini" | grep -q "${ROMS}/nintendo/snes"'
check "config.ini maps nes to nintendo/nes" 'grep -A3 "^\[nes\]$" "${CONF_DIR}/config.ini" | grep -q "${ROMS}/nintendo/nes"'
check "config.ini maps megadrive to sega/megadrive" 'grep -A3 "^\[megadrive\]$" "${CONF_DIR}/config.ini" | grep -q "${ROMS}/sega/megadrive"'
check "config.ini does not contain credentials" '! grep -qiE "userCreds|screenscraper_password|client_secret" "${CONF_DIR}/config.ini"'

echo "== platform mapping"
OUT="$(bash "${HELPER}" list-platforms 2>&1)" || true
check "list-platforms names snes" 'echo "${OUT}" | grep -q "^snes "'
check "list-platforms maps snes to nintendo/snes" 'echo "${OUT}" | grep -E "^snes[[:space:]]+nintendo/snes"'
check "list-platforms maps nes to nintendo/nes" 'echo "${OUT}" | grep -E "^nes[[:space:]]+nintendo/nes"'
check "list-platforms maps megadrive to sega/megadrive" 'echo "${OUT}" | grep -E "^megadrive[[:space:]]+sega/megadrive"'
check "list-platforms counts the dummy snes rom" 'echo "${OUT}" | grep -E "^snes[[:space:]]+nintendo/snes[[:space:]]+1"'

echo "== credentials 0600 safety"
SECRET_USER="skyuser-do-not-print"
SECRET_PASS="skypass-do-not-print"
SECRET_TGDB="tgdb-key-do-not-print"
SECRET_IGDB="igdb-secret-do-not-print"
printf '%s\n%s\n' "${SECRET_USER}" "${SECRET_PASS}" | bash "${HELPER}" set-credentials screenscraper >/dev/null
printf '%s\n' "${SECRET_TGDB}" | bash "${HELPER}" set-credentials thegamesdb >/dev/null
printf 'igdb-id\n%s\n' "${SECRET_IGDB}" | bash "${HELPER}" set-credentials igdb >/dev/null
MODE="$(stat -c '%a' "${CONF_DIR}/credentials.ini")"
check "credentials file is mode 600" '[ "${MODE}" = "600" ]'
check "credentials file stores the screenscraper user" 'grep -q "screenscraper_user=\"${SECRET_USER}\"" "${CONF_DIR}/credentials.ini"'
OUT="$(bash "${HELPER}" status 2>&1)" || true
check "status reports screenscraper configured" 'echo "${OUT}" | grep -q "screenscraper: configured"'
check "status reports thegamesdb configured" 'echo "${OUT}" | grep -q "thegamesdb: configured"'
check "status reports igdb configured" 'echo "${OUT}" | grep -q "igdb: configured"'
check "status does not print the screenscraper password" '! echo "${OUT}" | grep -q "${SECRET_PASS}"'
check "status does not print the screenscraper user" '! echo "${OUT}" | grep -q "${SECRET_USER}"'
check "status does not print the TheGamesDB key" '! echo "${OUT}" | grep -q "${SECRET_TGDB}"'
check "status does not print the IGDB secret" '! echo "${OUT}" | grep -q "${SECRET_IGDB}"'
OUT="$(bash "${HELPER}" check 2>&1)" || true
check "check succeeds with binary, cache, config and 0600 credentials" 'echo "${OUT}" | grep -q "CHECK: ok"'
check "check does not print secrets" '! echo "${OUT}" | grep -q "${SECRET_PASS}\|${SECRET_TGDB}\|${SECRET_IGDB}"'
chmod 0644 "${CONF_DIR}/credentials.ini"
# helper enforces 0600 on start
bash "${HELPER}" status >/dev/null
MODE="$(stat -c '%a' "${CONF_DIR}/credentials.ini")"
check "helper restores credentials mode 0600" '[ "${MODE}" = "600" ]'

echo "== scrape and generate dry-run"
rm -f "${SKYSCRAPER_STUB_LOG}"
OUT="$(bash "${HELPER}" scrape snes screenscraper --dry-run 2>&1)" || true
check "scrape dry-run names the platform" 'echo "${OUT}" | grep -q "DRY-RUN scrape snes from screenscraper"'
check "scrape dry-run uses the RetroNAS snes folder" 'echo "${OUT}" | grep -q "${ROMS}/nintendo/snes"'
check "scrape dry-run redacts credentials" 'echo "${OUT}" | grep -q -- "-u \*\*\*" && ! echo "${OUT}" | grep -q "${SECRET_PASS}"'
check "scrape dry-run does not invoke the scraper" '[ ! -f "${SKYSCRAPER_STUB_LOG}" ]'
OUT="$(bash "${HELPER}" generate snes emulationstation --dry-run 2>&1)" || true
check "generate dry-run names gamelist.xml" 'echo "${OUT}" | grep -q "gamelist.xml"'
check "generate dry-run names the artwork folder" 'echo "${OUT}" | grep -q "${ROMS}/nintendo/snes/media"'
OUT="$(bash "${HELPER}" scrape snes screenscraper 2>&1)" || true
check "scrape runs the stub binary" 'grep -q -- "-p" "${SKYSCRAPER_STUB_LOG}" && grep -q "snes" "${SKYSCRAPER_STUB_LOG}"'
check "scrape stub log is not required to hide args from the stub itself" 'grep -q -- "-s" "${SKYSCRAPER_STUB_LOG}"'

echo "== exit codes from Skyscraper propagate"
cat > "${PREFIX}/Skyscraper" <<'EOF'
#!/bin/bash
echo "Skyscraper 3.21.2-stub"
printf '%s\n' "$@" > "${SKYSCRAPER_STUB_LOG:-/tmp/skyscraper-stub.args}"
exit "${SKYSCRAPER_STUB_RC:-0}"
EOF
chmod +x "${PREFIX}/Skyscraper"
SKYSCRAPER_STUB_RC=3 bash "${HELPER}" generate snes emulationstation >/dev/null 2>&1; RC=$?
check "generate returns the Skyscraper exit code (3)" '[ "${RC}" -eq 3 ]'
SKYSCRAPER_STUB_RC=4 bash "${HELPER}" scrape snes screenscraper >/dev/null 2>&1; RC=$?
check "scrape returns the Skyscraper exit code (4)" '[ "${RC}" -eq 4 ]'
printf '\n' | SKYSCRAPER_STUB_RC=5 bash "${HELPER}" generate generate snes emulationstation pause >/dev/null 2>&1; RC=$?
check "generate ... pause still returns the Skyscraper exit code (5)" '[ "${RC}" -eq 5 ]'
SKYSCRAPER_STUB_RC=0 bash "${HELPER}" generate snes emulationstation >/dev/null 2>&1; RC=$?
check "generate returns 0 when Skyscraper succeeds" '[ "${RC}" -eq 0 ]'
bash "${HELPER}" generate no-such-platform >/dev/null 2>&1; RC=$?
check "generate with an unknown platform returns non-zero" '[ "${RC}" -ne 0 ]'
bash "${HELPER}" bogus-command >/dev/null 2>&1; RC=$?
check "unknown subcommand returns non-zero" '[ "${RC}" -ne 0 ]'

echo "== bundled Qt resources and data files"
BUILD="${RN_ROOT}/scripts/install_skyscraper.sh"
check "build runs qmake with BUNDLE_QRC=1" '[ "$(grep -c "BUNDLE_QRC=1" "${BUILD}")" -ge 2 ]'
check "build stamp changes so old builds without resources are rebuilt" 'grep -q "BUILD_RECIPE=" "${BUILD}" && grep -q "BUILD_RECIPE}" "${BUILD}"'
check "playbook looks for the bundled-resource build stamp" 'grep -q "skyscraper_commit }}-qrc1" "${PLAY}"'
check "build installs peas.json and platforms_idmap.csv next to the binary" 'grep -q "peas.json platforms_idmap.csv" "${BUILD}" && grep -q "DATADIR=" "${BUILD}"'

echo "== config.ini ownership"
check "playbook sets config.ini owner and group to the RetroNAS user" \
  'grep -A5 "config.ini readable by the RetroNAS user" "${PLAY}" | grep -q "owner: \"{{ retronas_user }}\"" && grep -A5 "config.ini readable by the RetroNAS user" "${PLAY}" | grep -q "group: \"{{ retronas_group }}\""'
check "ownership task runs after write-config" \
  'python3 -c "import sys; s=open(sys.argv[1]).read(); sys.exit(0 if s.index(\"Write config.ini platform folders\") < s.index(\"config.ini readable by the RetroNAS user\") else 1)" "${PLAY}"'
check "write-config hands config.ini to the RetroNAS user when run as root" 'grep -q "chown \"\${SKYSCRAPER_USER}:\${SKYSCRAPER_GROUP}\" \"\${SKYSCRAPER_CONFIG}\"" "${HELPER}"'
bash "${HELPER}" write-config >/dev/null 2>&1
MODE="$(stat -c '%a' "${CONF_DIR}/config.ini")"
check "write-config leaves config.ini mode 640" '[ "${MODE}" = "640" ]'
if [ "$(id -u)" -eq 0 ] && id retronas >/dev/null 2>&1; then
  chown root:root "${CONF_DIR}/config.ini"
  bash "${HELPER}" write-config >/dev/null 2>&1
  OWN="$(stat -c '%U:%G' "${CONF_DIR}/config.ini")"
  check "write-config as root gives config.ini to retronas:retronas" '[ "${OWN}" = "retronas:retronas" ]'
  check "retronas can read config.ini after write-config" 'sudo -u retronas test -r "${CONF_DIR}/config.ini" || runuser -u retronas -- test -r "${CONF_DIR}/config.ini"'
else
  skip "not root or no retronas user (ownership live check)"
fi

echo "== duplicated-arg pause handling"
# script_runner.sh invokes: bash script <args> <args again>
# so the helper sees "status status pause", "list-platforms list-platforms pause", ...
OUT="$(printf '\n' | bash "${HELPER}" status status pause 2>&1)" || true
check "status status pause runs status" 'echo "${OUT}" | grep -q "Skyscraper status"'
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(bash "${HELPER}" status status 2>&1)" || true
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | bash "${HELPER}" check check pause 2>&1)" || true
check "check check pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | bash "${HELPER}" list-platforms list-platforms pause 2>&1)" || true
check "list-platforms list-platforms pause runs mapping" 'echo "${OUT}" | grep -q "nintendo/snes"'
check "list-platforms list-platforms pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | bash "${HELPER}" scrape scrape snes screenscraper --dry-run pause 2>&1)" || true
check "scrape scrape ... pause runs scrape" 'echo "${OUT}" | grep -q "DRY-RUN scrape snes"'
check "scrape scrape ... pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | bash "${HELPER}" generate generate snes emulationstation --dry-run pause 2>&1)" || true
check "generate generate ... pause runs generate" 'echo "${OUT}" | grep -q "DRY-RUN generate snes"'
check "generate generate ... pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | bash "${HELPER}" write-config write-config pause 2>&1)" || true
check "write-config write-config pause runs write-config" 'echo "${OUT}" | grep -q "Wrote "'
check "write-config write-config pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

echo "== playbook, menu, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "installer lists every template it uses" \
  'for f in install_skyscraper.sh skyscraper.sh skyscraper.conf platforms.map config.ini credentials.ini; do grep -q "name: \"$f\"" "${PLAY}" && [ -f "${TPL}/$f.j2" ] || exit 1; done'
check "playbook pins Gemba/skyscraper to a commit" 'grep -q "https://github.com/Gemba/skyscraper" "${PLAY}" && grep -qE "skyscraper_commit: \"[0-9a-f]{40}\"" "${PLAY}"'
check "playbook uses distinct local var names" '! grep -E "^[[:space:]]+retronas_path:" "${PLAY}" && grep -q "skyscraper_roms:" "${PLAY}"'
check "installer does not pass the shell builtin command -v to ansible.builtin.command" \
  '! grep -Eq "ansible\.builtin\.command:[[:space:]]*\"?command -v" "${PLAY}" && grep -Eq "ansible\.builtin\.shell:[[:space:]]*\"?command -v" "${PLAY}"'
check "playbook prefers Qt6 and can fall back to Qt5" 'grep -q "qt6-base-dev" "${PLAY}" && grep -q "qtbase5-dev" "${PLAY}"'
check "README documents Skyscraper" 'grep -q "^## Optional: Skyscraper" "${REPO}/README.md" && grep -q "skyscraper-cache" "${REPO}/README.md" && grep -q "0600" "${REPO}/README.md"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_skyscraper.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_skyscraper.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

cat > "${T}/menu.py" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = lambda n: json.load(open("%s/config/menu/%s.json" % (repo, n)))["menu"]
items = menu("install")["items"]
ix = [i["index"] for i in items]
assert len(ix) == len(set(ix)), "duplicate install index"
assert ix == ["%03d" % n for n in range(1, len(ix) + 1)], "indexes are not 001..NNN"
entry = [i for i in items if i["id"] == "skyscraper"]
assert len(entry) == 1 and entry[0]["index"] == "112" and entry[0]["type"] == "dialog"
assert entry[0]["command"] == "skyscraper"
assert os.path.exists(repo + "/ansible/install_skyscraper.yml")
sub = menu("skyscraper")
assert sub["id"] == "skyscraper"
six = [i["index"] for i in sub["items"]]
assert six == sorted(set(six)), six
assert sub["items"][0]["command"] == "EXIT_OK"
keys = {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}
known = {"status", "check", "list-platforms", "scrape", "generate", "set-credentials", "write-config"}
for i in sub["items"]:
    assert set(i) == keys, i
    if i["type"] == "install":
        assert i["command"] == "skyscraper"
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        assert i["command"] == "skyscraper", i
        assert "." not in i["command"]
        assert i["args"].split()[0] in known, i
        assert i["args"].endswith(" pause"), i
        assert os.path.exists(repo + "/ansible/templates/install_skyscraper/skyscraper.sh.j2")
print("menu ok")
PY
check "menu JSON: install index 112, script commands, unique indexes" '"${PYTHON}" "${T}/menu.py" "${REPO}"'

echo
echo "SKYSCRAPER TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
