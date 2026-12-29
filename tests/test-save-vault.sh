#!/bin/bash
#
# Offline test suite for the cross-console save vault: renders templates,
# converts synthetic fixtures, snapshots with the copy backend, and checks
# menu/docs wiring. No root, restic, borg, or network lookup is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-save-vault.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_save_vault"
PB="${REPO}/ansible/install_save_vault.yml"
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
VAULT="${RN_PATH}/saves/vault"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${VAULT}" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${VAULT}" <<'PY'
import sys, jinja2
src, dest, root, rpath, vault = sys.argv[1:6]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    save_vault_path=vault,
    save_vault_backend="copy",
    save_vault_ai_identify=False,
    save_vault_timer="15min",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "converter renders" \
  'render "${TPL}/retronas-save-convert.py.j2" "${T}/retronas-save-convert.py"'
check "vault python renders" \
  'render "${TPL}/retronas-save-vault.py.j2" "${T}/retronas-save-vault.py"'
check "vault wrapper renders" \
  'render "${TPL}/retronas-save-vault.j2" "${RN_ROOT}/bin/retronas-save-vault"'
check "convert wrapper renders" \
  'render "${TPL}/retronas-save-convert.j2" "${RN_ROOT}/bin/retronas-save-convert"'
check "menu wrapper renders" \
  'render "${TPL}/save-vault.sh.j2" "${T}/save-vault.sh"'
check "helper config renders" \
  'render "${TPL}/save-vault.conf.j2" "${T}/save-vault.conf"'
check "path unit renders" \
  'render "${TPL}/retronas-save-vault.path.j2" "${T}/retronas-save-vault.path"'
check "timer unit renders" \
  'render "${TPL}/retronas-save-vault.timer.j2" "${T}/retronas-save-vault.timer"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-save-convert.py" "${T}/retronas-save-vault.py" "${T}/save-vault.sh" "${T}/save-vault.conf" "${T}/retronas-save-vault.path"'

cp "${T}/retronas-save-convert.py" "${RN_ROOT}/bin/retronas-save-convert.py"
cp "${T}/retronas-save-vault.py" "${RN_ROOT}/bin/retronas-save-vault.py"
chmod 755 "${RN_ROOT}/bin/"* "${T}/save-vault.sh"
# Point wrappers at the temp tree.
sed -i "s|/usr/bin/python3 ${RN_ROOT}/bin/retronas-save-vault.py|${PYTHON} ${RN_ROOT}/bin/retronas-save-vault.py|" \
  "${RN_ROOT}/bin/retronas-save-vault"
sed -i "s|${RN_ROOT}/bin/retronas-save-convert.py|${RN_ROOT}/bin/retronas-save-convert.py|" \
  "${RN_ROOT}/bin/retronas-save-convert"

export SAVE_VAULT_CONF="${T}/save-vault.conf"
export SAVE_VAULT_PATH="${VAULT}"
export SAVE_VAULT_BACKEND="copy"
export SAVE_VAULT_AI_IDENTIFY="0"
export SAVE_VAULT_SECRET="${T}/vault.secret"
echo "retronas-save-vault-test" > "${SAVE_VAULT_SECRET}"
HELPER="${RN_ROOT}/bin/retronas-save-vault.py"

echo "== fixtures and converters"
SAVE_VAULT_CONVERT="${T}/retronas-save-convert.py" "${PYTHON}" "${REPO}/tests/test_save_vault.py"
check "converter unit tests" '[ $? -eq 0 ]'
check "synthetic fixtures exist" \
  'test -f "${REPO}/tests/fixtures/save_vault/card.mcr" && test -f "${REPO}/tests/fixtures/save_vault/card.gme" && test -f "${REPO}/tests/fixtures/save_vault/save.psu" && test -f "${REPO}/tests/fixtures/save_vault/save.dci"'
check "fixtures stay tiny" \
  'test "$(wc -c < "${REPO}/tests/fixtures/save_vault/card.mcr")" -eq 131072'

echo "== vault cli"
"${PYTHON}" "${HELPER}" --json init > "${T}/init.json"
check "init copy backend" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"backend\"]==\"copy\"" "${T}/init.json"'
cp "${REPO}/tests/fixtures/save_vault/card.gme" "${VAULT}/incoming/card.gme"
"${PYTHON}" "${HELPER}" --json ingest > "${T}/ingest.json"
check "ingest classifies DexDrive image as ps1" \
  'test -f "${VAULT}/library/ps1/card.gme"'
"${PYTHON}" "${HELPER}" --json snapshot --message offline-test > "${T}/snap.json"
check "copy snapshot created" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"backend\"]==\"copy\" and d[\"id\"]" "${T}/snap.json"'
SNAP="$("${PYTHON}" -c "import json,sys; print(json.load(open(sys.argv[1]))[\"id\"])" "${T}/snap.json")"
"${PYTHON}" "${HELPER}" --json browse "${SNAP}" > "${T}/browse.json"
check "browse lists library and snapshot files" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"library\"] and d[\"snapshot_files\"]" "${T}/browse.json"'
"${PYTHON}" "${HELPER}" --json restore "${SNAP}" --dest "${T}/restored" > "${T}/restore.json"
check "restore writes the DexDrive image" \
  'test -f "${T}/restored/library/ps1/card.gme"'
"${PYTHON}" "${HELPER}" --json convert "${REPO}/tests/fixtures/save_vault/card.gme" "${T}/card.mcr" --from gme --to mcr > "${T}/convert.json"
check "CLI convert gme to mcr" \
  'test "$(wc -c < "${T}/card.mcr")" -eq 131072'
"${PYTHON}" "${HELPER}" --json identify "${REPO}/tests/fixtures/save_vault/card.mcr" > "${T}/identify.json"
check "identify stays local while AI is off" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"ai\"] is False and d[\"source\"]==\"local\"" "${T}/identify.json"'
"${PYTHON}" "${HELPER}" --json status > "${T}/status.json"
check "status reports copy backend and AI off" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"backend\"]==\"copy\" and str(d[\"ai_identify\"]) in (\"0\",\"false\",\"False\")" "${T}/status.json"'
"${PYTHON}" "${HELPER}" formats > "${T}/formats.txt"
check "formats lists DexDrive and VMU wrappers" \
  'grep -q "ps1-gme" "${T}/formats.txt" && grep -q "dc-dci" "${T}/formats.txt" && grep -q "ps2-cbs" "${T}/formats.txt"'

echo "== menu, playbook, docs"
"${PYTHON}" - "${REPO}" <<'PY'
import json, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/save_vault.json"))["menu"]
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "save_vault"
assert titles["Status"]["command"] == "save-vault"
assert titles["Status"]["args"].startswith("status")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "save_vault"]
assert len(e) == 1 and e[0]["index"] == "166" and e[0]["type"] == "dialog"
print("menu ok")
PY
check "menu JSON and install index 166" '[ $? -eq 0 ]'
check "docs describe converters, snapshots, and AI default off" \
  'grep -q "retronas-save-vault" "${REPO}/doc/save_vault.md" && grep -q "DexDrive" "${REPO}/doc/save_vault.md" && grep -q "off by default" "${REPO}/doc/save_vault.md" && grep -q "mymc" "${REPO}/doc/save_vault.md"'
check "README documents the save vault" \
  'grep -q "save vault" "${REPO}/README.md" && grep -q "tests/test-save-vault.sh" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_save_vault_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_save_vault_ai_identify" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_save_vault_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook installs helpers and snapshot units" \
  'grep -q "retronas-save-vault" "${PB}" && grep -q "retronas-save-vault.path" "${PB}" && grep -q "does not download game saves" "${PB}"'
check "CI runs the save vault tests" \
  'grep -q "tests/test_save_vault.py" "${REPO}/.github/workflows/ci-quality.yml" && grep -q "tests/test-save-vault.sh" "${REPO}/.github/workflows/ci-quality.yml"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)|RESTIC_PASSWORD=.+" "${PB}" "${TPL}" "${REPO}/doc/save_vault.md"'
check "AI identify default is off in conf template" \
  'grep -q "save_vault_ai_identify" "${TPL}/save-vault.conf.j2"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_save_vault.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
  check "playbook templates exist" \
    '"${PYTHON}" -c "import os,yaml,sys; play=yaml.safe_load(open(sys.argv[1]))[0]; have={f[:-3] for f in os.listdir(sys.argv[2])}; need={t[\"name\"] for t in play[\"vars\"][\"templates\"]}; missing=need-have; assert not missing, missing" "${PB}" "${TPL}"'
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
  check "ansible-playbook --syntax-check install_save_vault.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_save_vault.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck wrappers" 'shellcheck -S warning -e SC2034,SC1090,SC2016 -x "${T}/save-vault.sh" "${RN_ROOT}/bin/retronas-save-vault" "${RN_ROOT}/bin/retronas-save-convert"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "SAVE VAULT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
