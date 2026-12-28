#!/bin/bash
#
# Offline test suite for Flash-Cart Packs: renders templates, lists profiles,
# dry-runs pack building with temporary ROM files, checks symlink and copy
# export, verifies originals stay in place, and confirms AI-lookup fallback.
# No root, SD card, or network lookup is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-flashcart-packs.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_flashcart_packs"
PB="${REPO}/ansible/install_flashcart_packs.yml"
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
FC_PATH="${RN_PATH}/flashcarts"
ROMS="${RN_PATH}/roms"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${FC_PATH}" "${ROMS}" \
  "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${FC_PATH}" "${ROMS}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, fcpath, roms, extra = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    flashcart_path=fcpath,
    flashcart_roms=roms,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "retronas-flashcart renders" \
  'render "${TPL}/retronas-flashcart.j2" "${T}/retronas-flashcart"'
check "menu wrapper renders" \
  'render "${TPL}/flashcart-packs.sh.j2" "${T}/flashcart-packs.sh"'
check "helper config renders" \
  'render "${TPL}/flashcart-packs.conf.j2" "${T}/flashcart-packs.conf"'
check "profiles.json renders" \
  'render "${TPL}/profiles.json.j2" "${FC_PATH}/profiles.json"'
check "root README renders" \
  'render "${TPL}/README.txt.j2" "${FC_PATH}/README.txt"'
check "profile README renders" \
  'render "${TPL}/profile-README.txt.j2" "${T}/profile-README.txt" "{\"item\": {\"id\": \"everdrive-n8\", \"name\": \"EverDrive N8\", \"description\": \"NES pack\"}}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retronas-flashcart" "${T}/flashcart-packs.sh" "${T}/flashcart-packs.conf" "${FC_PATH}/profiles.json" "${FC_PATH}/README.txt" "${T}/profile-README.txt"'

chmod 755 "${T}/retronas-flashcart" "${T}/flashcart-packs.sh"
HELPER="${T}/retronas-flashcart"
export FLASHCART_CONF="${T}/flashcart-packs.conf"
export FLASHCART_PATH="${FC_PATH}"
export FLASHCART_ROMS="${ROMS}"
export FLASHCART_PROFILES="${FC_PATH}/profiles.json"
export FLASHCART_AI_ENV="${T}/etc/retronas/ai-lookup.env"
export FLASHCART_AI_BIN="${T}/missing-ai-lookup"

echo "== profiles"
check "profiles.json is valid JSON with the requested carts" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); ids=[p[\"id\"] for p in d[\"profiles\"]]; need=[\"everdrive-n8\",\"fxpak\",\"mega-everdrive\",\"everdrive-64\",\"everdrive-gba\",\"everdrive-gb\",\"ez-flash\",\"r4-twilight\",\"saroo\",\"mode\",\"fenrir\",\"gdemu\"]; missing=[i for i in need if i not in ids]; assert not missing, missing" "${FC_PATH}/profiles.json"'
LIST_OUT="$("${HELPER}" list-profiles)"
check "list-profiles prints EverDrive N8" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "everdrive-n8"'
check "list-profiles prints FXPAK" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "fxpak"'
check "list-profiles prints Mega EverDrive" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "mega-everdrive"'
check "list-profiles prints EverDrive-64" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "everdrive-64"'
check "list-profiles prints EverDrive GBA" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "everdrive-gba"'
check "list-profiles prints EverDrive GB" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "everdrive-gb"'
check "list-profiles prints EZ-Flash" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "ez-flash"'
check "list-profiles prints R4 / TwilightMenu" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "r4-twilight"'
check "list-profiles prints Saroo" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "saroo"'
check "list-profiles prints MODE" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "mode"'
check "list-profiles prints Fenrir" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "fenrir"'
check "list-profiles prints GDEMU" \
  'printf "%s\n" "${LIST_OUT}" | grep -q "gdemu"'
check "duplicated menu args still list profiles" \
  '"${HELPER}" list-profiles list-profiles | grep -q "everdrive-n8"'
check "unknown profile fails" \
  '! "${HELPER}" build not-a-cart >/dev/null 2>&1'

echo "== temp ROM library"
mkdir -p "${ROMS}/nintendo/famicom" "${ROMS}/nintendo/nes" \
  "${ROMS}/nintendo/famicom/disk" "${ROMS}/nintendo/superfamicom" \
  "${ROMS}/nintendo/gameboyadvance" "${ROMS}/nintendo/ds" \
  "${ROMS}/sega/megadrive" "${ROMS}/sega/dreamcast" "${ROMS}/sega/saturn"
printf 'NESROM' > "${ROMS}/nintendo/famicom/Alpha Quest (USA).nes"
printf 'NESROM2' > "${ROMS}/nintendo/nes/Beta Hop.nes"
printf 'FDSROM' > "${ROMS}/nintendo/famicom/disk/Disk Tale.fds"
printf 'SNESROM' > "${ROMS}/nintendo/superfamicom/Star Lane.sfc"
printf 'GBAROM' > "${ROMS}/nintendo/gameboyadvance/Pocket Rally.gba"
printf 'NDSROM' > "${ROMS}/nintendo/ds/Castle Cart.nds"
printf 'MDROM' > "${ROMS}/sega/megadrive/Blast Ring.md"
printf 'SATISO' > "${ROMS}/sega/saturn/Night Disc.iso"
printf 'GDI1' > "${ROMS}/sega/dreamcast/Sky Circuit.gdi"
printf 'GDI2' > "${ROMS}/sega/dreamcast/Wave Race DC.gdi"
printf 'IGNORE' > "${ROMS}/nintendo/famicom/notes.txt"
ORIG_NES="${ROMS}/nintendo/famicom/Alpha Quest (USA).nes"
ORIG_SUM="$(cksum "${ORIG_NES}")"
ORIG_COUNT="$(find "${ROMS}" -type f | wc -l)"

echo "== dry-run build"
DRY_OUT="$("${HELPER}" build everdrive-n8 --dry-run)"
check "dry-run mentions DRY-RUN" \
  'printf "%s\n" "${DRY_OUT}" | grep -q "DRY-RUN"'
check "dry-run sees the Famicom ROM" \
  'printf "%s\n" "${DRY_OUT}" | grep -q "Alpha Quest (USA).nes"'
check "dry-run sees the FDS ROM" \
  'printf "%s\n" "${DRY_OUT}" | grep -q "Disk Tale.fds"'
check "dry-run ignores non-ROM files" \
  '! printf "%s\n" "${DRY_OUT}" | grep -q "notes.txt"'
check "dry-run does not create pack links" \
  '[ ! -e "${FC_PATH}/everdrive-n8/pack/NES/Alpha Quest (USA).nes" ]'
check "dry-run leaves original ROM bytes unchanged" \
  '[ "$(cksum "${ORIG_NES}")" = "${ORIG_SUM}" ]'

echo "== build symlinks"
mkdir -p "${FC_PATH}/everdrive-n8/pack" "${FC_PATH}/everdrive-n8/curated" \
  "${FC_PATH}/gdemu/pack" "${FC_PATH}/gdemu/curated" \
  "${FC_PATH}/fxpak/pack" "${FC_PATH}/mega-everdrive/pack" \
  "${FC_PATH}/everdrive-gba/pack" "${FC_PATH}/r4-twilight/pack" \
  "${FC_PATH}/saroo/pack"
BUILD_OUT="$("${HELPER}" build everdrive-n8)"
check "build reports symlink count" \
  'printf "%s\n" "${BUILD_OUT}" | grep -q "built everdrive-n8"'
check "NES pack entry is a symlink" \
  '[ -L "${FC_PATH}/everdrive-n8/pack/NES/Alpha Quest (USA).nes" ]'
check "NES pack symlink resolves to the original ROM" \
  '[ "$(readlink -f "${FC_PATH}/everdrive-n8/pack/NES/Alpha Quest (USA).nes")" = "$(readlink -f "${ORIG_NES}")" ]'
check "FDS pack entry is a symlink" \
  '[ -L "${FC_PATH}/everdrive-n8/pack/FDS/Disk Tale.fds" ]'
check "original ROM file is still a regular file" \
  '[ -f "${ORIG_NES}" ] && [ ! -L "${ORIG_NES}" ]'
check "original ROM checksum is unchanged after build" \
  '[ "$(cksum "${ORIG_NES}")" = "${ORIG_SUM}" ]'
check "ROM library file count is unchanged after build" \
  '[ "$(find "${ROMS}" -type f | wc -l)" = "${ORIG_COUNT}" ]'
check "pack manifest was written" \
  '[ -f "${FC_PATH}/everdrive-n8/pack/manifest.json" ]'
check "verify succeeds on a fresh pack" \
  '"${HELPER}" verify everdrive-n8 | grep -q "original ROM library is intact"'

echo "== GDEMU numbered layout"
"${HELPER}" build gdemu >/dev/null
check "GDEMU pack uses numbered folders" \
  '[ -L "${FC_PATH}/gdemu/pack/01/Sky Circuit.gdi" ] || [ -L "${FC_PATH}/gdemu/pack/01/Wave Race DC.gdi" ]'
check "GDEMU created a second numbered folder" \
  '[ -d "${FC_PATH}/gdemu/pack/02" ]'

echo "== export copy and symlink"
EXPORT_COPY="${T}/sd-copy"
EXPORT_LINK="${T}/sd-link"
COPY_OUT="$("${HELPER}" export everdrive-n8 "${EXPORT_COPY}")"
check "copy export reports copied files" \
  'printf "%s\n" "${COPY_OUT}" | grep -q "copied file"'
check "copy export writes a real file, not a symlink" \
  '[ -f "${EXPORT_COPY}/NES/Alpha Quest (USA).nes" ] && [ ! -L "${EXPORT_COPY}/NES/Alpha Quest (USA).nes" ]'
check "copy export content matches the original ROM" \
  'cmp -s "${ORIG_NES}" "${EXPORT_COPY}/NES/Alpha Quest (USA).nes"'
LINK_OUT="$("${HELPER}" export everdrive-n8 "${EXPORT_LINK}" --symlink)"
check "symlink export reports symlinks" \
  'printf "%s\n" "${LINK_OUT}" | grep -q "symlink"'
check "symlink export creates a symlink" \
  '[ -L "${EXPORT_LINK}/NES/Alpha Quest (USA).nes" ]'
check "export refuses a destination inside the ROM library" \
  '! "${HELPER}" export everdrive-n8 "${ROMS}/nintendo/famicom" >/dev/null 2>&1'
check "original ROM still present after export" \
  '[ -f "${ORIG_NES}" ] && [ "$(cksum "${ORIG_NES}")" = "${ORIG_SUM}" ]'
check "ROM library file count is unchanged after export" \
  '[ "$(find "${ROMS}" -type f | wc -l)" = "${ORIG_COUNT}" ]'

echo "== AI lookup optional fallback"
rm -f "${FLASHCART_AI_ENV}"
AI_OUT="$("${HELPER}" ai-curate everdrive-n8)"
check "ai-curate without lookup prints a fallback message" \
  'printf "%s\n" "${AI_OUT}" | grep -qi "not configured"'
check "fallback writes top-games.txt" \
  '[ -f "${FC_PATH}/everdrive-n8/curated/top-games.txt" ]'
check "fallback list includes a local ROM title" \
  'grep -q "Alpha Quest (USA).nes" "${FC_PATH}/everdrive-n8/curated/top-games.txt"'
check "fallback suggestions.json records local-fallback" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"source\"]==\"local-fallback\" and d[\"ai_lookup\"] is False" "${FC_PATH}/everdrive-n8/curated/suggestions.json"'

cat > "${FLASHCART_AI_ENV}" <<'EOF'
AI_LOOKUP_ENABLED=0
LITELLM_URL=http://127.0.0.1:9
SEARXNG_URL=http://127.0.0.1:9
EOF
AI_DISABLED="$("${HELPER}" ai-curate everdrive-n8)"
check "disabled AI_LOOKUP_ENABLED still falls back cleanly" \
  'printf "%s\n" "${AI_DISABLED}" | grep -qi "not configured" && [ -f "${FC_PATH}/everdrive-n8/curated/suggestions.json" ]'

cat > "${T}/retronas-ai-lookup" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "query" ]; then
  printf '%s\n' '{"ok": true, "answer": "{\"top_games\": [\"Alpha Quest\", \"Missing Title\"], \"genres\": [\"platform\", \"puzzle\"]}", "model": "stub", "search": []}'
  exit 0
fi
exit 2
EOF
chmod 755 "${T}/retronas-ai-lookup"
cat > "${FLASHCART_AI_ENV}" <<'EOF'
RETRONAS_AI_LOOKUP_ENABLED=1
RETRONAS_LLM_URL=http://127.0.0.1:9
RETRONAS_SEARXNG_URL=http://127.0.0.1:9
EOF
export FLASHCART_AI_BIN="${T}/retronas-ai-lookup"
AI_ON="$("${HELPER}" ai-curate everdrive-n8)"
check "configured AI lookup writes suggestions" \
  'printf "%s\n" "${AI_ON}" | grep -qi "AI lookup suggestions written"'
check "AI suggestions.json records ai-lookup" \
  '"${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"source\"]==\"ai-lookup\" and \"Alpha Quest\" in d[\"top_games\"]" "${FC_PATH}/everdrive-n8/curated/suggestions.json"'
check "AI genre list includes platform" \
  'grep -q "platform" "${FC_PATH}/everdrive-n8/curated/genres.txt"'
check "AI titles matching local ROMs are recorded" \
  'grep -q "Alpha Quest" "${FC_PATH}/everdrive-n8/curated/matched.txt"'

cat > "${T}/retronas-ai-lookup" <<'EOF'
#!/bin/bash
echo "lookup disabled" >&2
exit 2
EOF
chmod 755 "${T}/retronas-ai-lookup"
AI_FAIL="$("${HELPER}" ai-curate everdrive-n8)"
check "failed AI lookup degrades to the local fallback" \
  'printf "%s\n" "${AI_FAIL}" | grep -qi "local pack list" && "${PYTHON}" -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"source\"]==\"local-fallback\"" "${FC_PATH}/everdrive-n8/curated/suggestions.json"'

echo "== menu, playbook, docs"
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/flashcart_packs.json"))["menu"]
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "flashcart_packs"
assert titles["List Profiles"]["command"] == "flashcart-packs"
assert titles["List Profiles"]["args"].startswith("list-profiles")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "flashcart_packs"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
print("menu ok")
PY
check "menu JSON and install index 124" '[ $? -eq 0 ]'
check "docs describe profiles, helper commands, and AI fallback" \
  'grep -q "everdrive-n8" "${REPO}/doc/flashcart_packs.md" && grep -q "retronas-flashcart" "${REPO}/doc/flashcart_packs.md" && grep -q "ai-curate" "${REPO}/doc/flashcart_packs.md" && grep -q "AI_LOOKUP_ENABLED" "${REPO}/doc/flashcart_packs.md"'
check "README documents Flash-Cart Packs" \
  'grep -q "Flash-Cart Packs" "${REPO}/README.md" && grep -q "tests/test-flashcart-packs.sh" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_flashcart_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_flashcart_roms" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_flashcart_path" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_flashcart_roms" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook installs the helper under bin and keeps original ROMs" \
  'grep -q "retronas-flashcart" "${PB}" && grep -q "flashcarts" "${PB}" && grep -q "never moved or deleted" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)|LITELLM_API_KEY=.+" "${PB}" "${TPL}" "${REPO}/doc/flashcart_packs.md"'
check "README says RetroNAS does not download games" \
  'grep -qi "does not download" "${FC_PATH}/README.txt"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_flashcart_packs.yml is valid YAML" \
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
  check "ansible-playbook --syntax-check install_flashcart_packs.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_flashcart_packs.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034,SC1090,SC2016 -x "${T}/retronas-flashcart"'
  check "shellcheck wrapper" 'shellcheck -S warning -e SC2034 -x "${T}/flashcart-packs.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "FLASHCART PACKS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
