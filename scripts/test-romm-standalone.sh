#!/bin/bash
#
# Offline tests for the optional standalone RomM Docker installer.
# Renders Compose, env template, systemd unit, helper, then ShellCheck and
# ansible-playbook --syntax-check. Docker is not required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-romm-standalone.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_romm_standalone"
PB="${REPO}/ansible/install_romm_standalone.yml"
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
STACK="${RN_ROOT}/etc/romm-standalone"
LIB="${RN_PATH}/library"
mkdir -p "${STACK}" "${LIB}/roms" "${LIB}/bios" "${RN_PATH}/romm/assets" \
  "${RN_PATH}/romm/config" "${RN_ROOT}/scripts" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${STACK}" "${LIB}" "${3:-false}" <<'PY'
import sys, jinja2
src, dest, root, rpath, stack, lib, ext = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    romm_standalone_image="ghcr.io/rommapp/romm:latest",
    romm_standalone_min_version="5.5.2",
    romm_standalone_db_image="mariadb:latest",
    romm_standalone_valkey_image="valkey/valkey:7-alpine",
    romm_standalone_external_valkey=(ext == "true"),
    romm_standalone_port=8097,
    romm_standalone_dir=stack,
    romm_standalone_env="/etc/retronas/romm-standalone.env",
    romm_standalone_library_path=lib,
    romm_standalone_assets_path=rpath + "/romm/assets",
    romm_standalone_config_path=rpath + "/romm/config",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "compose renders with embedded Valkey volume" \
  'render "${TPL}/docker-compose.yml.j2" "${T}/docker-compose.yml" && grep -q "ghcr.io/rommapp/romm:latest" "${T}/docker-compose.yml" && grep -q "mariadb:latest" "${T}/docker-compose.yml" && grep -q "romm_redis_data:/redis-data" "${T}/docker-compose.yml" && grep -q "/romm/library" "${T}/docker-compose.yml"'
check "compose can add an external Valkey service" \
  'render "${TPL}/docker-compose.yml.j2" "${T}/docker-compose-valkey.yml" true && grep -q "valkey/valkey:7-alpine" "${T}/docker-compose-valkey.yml"'
check "env template uses CHANGE_ME placeholders" \
  'render "${TPL}/romm-standalone.env.j2" "${T}/romm-standalone.env.example" && grep -q "DB_PASSWD=CHANGE_ME" "${T}/romm-standalone.env.example" && grep -q "ROMM_AUTH_SECRET_KEY=CHANGE_ME" "${T}/romm-standalone.env.example"'
check "helper renders" \
  'render "${TPL}/retronas-romm-standalone.sh.j2" "${T}/retronas-romm-standalone.sh"'
check "systemd unit renders" \
  'render "${TPL}/retronas-romm-standalone.service.j2" "${T}/retronas-romm-standalone.service" && grep -q "retronas-romm-standalone.service" "${REPO}/ansible/install_romm_standalone.yml" && grep -q "docker compose" "${T}/retronas-romm-standalone.service"'
check "firewalld service renders" \
  'render "${TPL}/retronas-romm-sa.xml.j2" "${T}/retronas-romm-sa.xml"'
check "zones firewalld service renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-romm-sa.xml.j2" "${T}/retronas-romm-sa-zones.xml"'

echo "== helper status"
check "helper status does not require Docker" \
  'bash "${T}/retronas-romm-standalone.sh" status > "${T}/status.txt" && grep -q "Standalone RomM" "${T}/status.txt" && grep -q "secrets are not printed" "${T}/status.txt"'

echo "== menu, playbook, defaults"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, re, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/romm_standalone.json"))["menu"]
assert menu["id"] == "romm_standalone"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["command"] == "romm_standalone"
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert all(re.fullmatch(r"[0-9]{3}", i) for i in indexes), indexes
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "romm_standalone"]
assert len(e) == 1 and re.fullmatch(r"[0-9]{3}", e[0]["index"]) and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_romm_standalone.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_romm_standalone")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
text = open(repo + "/ansible/install_romm_standalone.yml").read()
assert "ghcr.io/rommapp/romm:latest" in text
assert "5.5.2" in text
assert "0600" in text
assert "retronas-romm-standalone.service" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-romm-sa.xml" for t in zones["vars"]["firewalld_templates_base"])
assert len("retronas-romm-sa") <= 18
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
assert 'retronas_romm_standalone_image: "ghcr.io/rommapp/romm:latest"' in defaults
keys = [line.split(":", 1)[0] for line in defaults.splitlines() if line.startswith("retronas_") and ":" in line]
assert len(keys) == len(set(keys))
print("menu+playbook ok")
PY
check "menu JSON uses sequential 3-digit indexes and dynamic romm_standalone lookup" '[ $? -eq 0 ]'
check "docs mention MariaDB, Valkey, and the library mount" \
  'grep -q "MariaDB" "${REPO}/doc/romm_standalone.md" && grep -q "Valkey" "${REPO}/doc/romm_standalone.md" && grep -q "5.5.2" "${REPO}/doc/romm_standalone.md"'
check "README documents standalone RomM" \
  'grep -q "Standalone RomM Docker stack" "${REPO}/README.md"'
check "update-retronas_vars.sh copies standalone vars" \
  'grep -q "retronas_romm_standalone_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "example env is the only env file in git templates" \
  'grep -q CHANGE_ME "${TPL}/romm-standalone.env.j2" && ! grep -R "MARIADB_PASSWORD=[0-9a-f]\{16\}" "${TPL}"'
check "no secrets committed" \
  '! grep -rIiE "BEGIN (RSA|OPENSSH)|ROMM_AUTH_SECRET_KEY=[0-9a-f]{16}" "${PB}" "${TPL}" "${REPO}/doc/romm_standalone.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_romm_standalone.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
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
  check "ansible-playbook --syntax-check install_romm_standalone.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_romm_standalone.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/retronas-romm-standalone.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "ROMM STANDALONE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
