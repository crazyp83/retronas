#!/bin/bash
#
# Tests for the Disk Image Manager + iSCSI Target Mode module.
# Renders the templates into a temp directory and exercises image CRUD plus the target helper
# against a mock targetcli. No root, no LIO kernel modules and no real iSCSI sessions.
#
# Needs python3 with jinja2 and pyyaml. Optional extras used when found:
# ShellCheck, systemd-analyze, ansible-playbook, jq.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-iscsi-target.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_iscsi_target"
PLAY="${REPO}/ansible/install_iscsi_target.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

IMGDIR="${T}/images"
MAP="${T}/maps"
CONF="${T}/runtime.conf"
BIN="${T}/bin"
LOG="${T}/targetcli.log"
mkdir -p "${IMGDIR}" "${BIN}" "${T}/etc"

render() {
  "${PYTHON}" - "$1" "$2" <<'PY'
import sys, jinja2
src, dest = sys.argv[1:3]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    iscsi_images_path="/data/retronas/images",
    iscsi_target_port=3260,
    iscsi_target_iqn="",
    iscsi_demo_mode=True,
    iscsi_images_min_bytes=512,
    iscsi_images_reserve_bytes=1048576,
    ansible_managed="Managed by RetroNAS",
)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
for NAME in disk-image-manager.sh iscsi-target.sh retronas-iscsi-target.service retronas-iscsi-target.conf retronas-iscsi-modules.conf
do
  check "${NAME} renders" 'render "${TPL}/${NAME}.j2" "${T}/${NAME}"'
done
chmod +x "${T}/disk-image-manager.sh" "${T}/iscsi-target.sh"

# Point the rendered config at the temp images folder
cat > "${CONF}" <<EOF
IMAGE_DIR="${IMGDIR}"
IMAGE_OWNER=""
IMAGE_GROUP=""
IMAGE_MIN_BYTES="512"
IMAGE_RESERVE_BYTES="1048576"
ISCSI_PORT="3260"
ISCSI_IQN="iqn.2026-12.local.retronas:testhost"
ISCSI_DEMO_MODE="1"
ISCSI_ACLS=""
ISCSI_CHAP_USER=""
ISCSI_CHAP_PASSWORD=""
ISCSI_MAP_FILE="${MAP}"
EOF

DIM="${T}/disk-image-manager.sh"
ISC="${T}/iscsi-target.sh"
export DISK_IMAGE_CONF="${CONF}" ISCSI_CONF="${CONF}" IMAGE_DIR="${IMGDIR}" ISCSI_MAP_FILE="${MAP}"
export DISK_IMAGE_NO_CHOWN=1 ISCSI_NO_ROOT_CHECK=1 ISCSI_HOSTNAME=testhost
export TARGETCLI_BIN="${BIN}/targetcli" TARGETCLI_SAVE="${T}/saveconfig.json"

echo "== mock targetcli"
cat > "${BIN}/targetcli" <<'MOCK'
#!/bin/bash
echo "targetcli $*" >> "${MOCK_LOG}"
if [ "${1:-}" = "saveconfig" ]; then
  echo '{}' > "${MOCK_SAVE}"
  exit 0
fi
if [ "${1:-}" = "ls" ]; then
  echo "o- /"
  exit 0
fi
exit 0
MOCK
chmod +x "${BIN}/targetcli"
export MOCK_LOG="${LOG}" MOCK_SAVE="${T}/saveconfig.json"
: > "${LOG}"

echo "== bash / shellcheck"
check "disk-image-manager passes bash -n" 'bash -n "${DIM}"'
check "iscsi-target passes bash -n" 'bash -n "${ISC}"'
check "test script passes bash -n" 'bash -n "$0"'
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck disk-image-manager" 'shellcheck -S error "${DIM}"'
  check "shellcheck iscsi-target" 'shellcheck -S error "${ISC}"'
  check "shellcheck test script" 'shellcheck -S error "$0"'
else
  skip "shellcheck not installed"
fi
check "image manager never formats" \
  '! grep -v "^[[:space:]]*#" "${DIM}" | grep -E "(^|[^a-z_-])(mkfs[.a-z0-9]*|wipefs|sgdisk|parted|blkdiscard)[[:space:]]"'
check "image manager only reads partition tables (sfdisk -d)" \
  'grep -q "sfdisk -d" "${DIM}"'
check "target helper never formats or deletes image files" \
  '! grep -v "^[[:space:]]*#" "${ISC}" | grep -E "(^|[^a-z_-])(mkfs[.a-z0-9]*|wipefs|rm[[:space:]]+-)"'
check "target helper never loads g_mass_storage" '! grep -q "modprobe g_mass_storage" "${ISC}"'
check "image manager help mentions SAFETY" '"${DIM}" help | grep -q SAFETY'
check "unknown image command exits 2" '"${DIM}" bogus >/dev/null 2>&1; [ $? -eq 2 ]'
check "unknown target command exits 2" '"${ISC}" bogus >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== image manager CRUD"
check "presets list floppy and PS2 sizes" '"${DIM}" presets | grep -q floppy1440 && "${DIM}" presets | grep -q ps2-40 && "${DIM}" presets | grep -q xbox8 && "${DIM}" presets | grep -q console-32g'
check "create sparse 1.44M floppy" '"${DIM}" create boot floppy1440 && [ -f "${IMGDIR}/boot.img" ] && [ "$(stat -c %s "${IMGDIR}/boot.img")" -eq 1474560 ]'
check "create refuses a duplicate" '! "${DIM}" create boot.img 2M'
check "create refuses path traversal" '! "${DIM}" create "../escape" 1M && [ ! -e "${T}/escape.img" ]'
check "create refuses a tiny size" '! "${DIM}" create tiny 100'
check "create refuses a bad name" '! "${DIM}" create "bad name" 1M'
check "list shows the floppy" '"${DIM}" list | grep -q boot.img'
check "inspect reports the size" '"${DIM}" inspect boot | grep -q 1474560'
check "grow the floppy to 2M" '"${DIM}" resize boot 2M && [ "$(stat -c %s "${IMGDIR}/boot.img")" -eq 2000000 ]'
check "shrink without --shrink is refused" '! "${DIM}" resize boot 1M && [ "$(stat -c %s "${IMGDIR}/boot.img")" -eq 2000000 ]'
check "shrink with --shrink --yes works" '"${DIM}" resize boot 1M --shrink --yes && [ "$(stat -c %s "${IMGDIR}/boot.img")" -eq 1000000 ]'
check "menu-style duplicated args still create" '"${DIM}" create create win98 win98-2g && [ -f "${IMGDIR}/win98.img" ]'
check "remove without --yes on a non-tty is refused" '! "${DIM}" remove win98 </dev/null && [ -f "${IMGDIR}/win98.img" ]'
check "remove --yes deletes the image" '"${DIM}" remove win98 --yes && [ ! -f "${IMGDIR}/win98.img" ]'
check "gadget notes stay decoupled" '"${DIM}" gadget boot | grep -q g_mass_storage && "${DIM}" gadget boot | grep -q "does not load"'

echo "== mapped images are protected"
printf 'boot.img 0\n' > "${MAP}"
check "resize refuses a mapped image" '! "${DIM}" resize boot 4M'
check "remove refuses a mapped image" '! "${DIM}" remove boot --yes && [ -f "${IMGDIR}/boot.img" ]'
check "mapped check matches the exact filename, not a regex" \
  'printf "bootXimg 0\n" > "${MAP}" && "${DIM}" resize boot 4M && [ "$(stat -c %s "${IMGDIR}/boot.img")" -eq 4000000 ] && "${DIM}" resize boot 1M --shrink --yes'
printf 'boot.img 0\n' > "${MAP}"
check "exact mapped name is still protected" '! "${DIM}" resize boot 4M && [ -f "${IMGDIR}/boot.img" ]'
: > "${MAP}"

echo "== iSCSI target helper dry-run / mock"
check "check accepts the temp config" '"${ISC}" check'
check "dry-run map prints targetcli and writes nothing live" \
  '"${ISC}" -n map boot | grep -q "\[dry-run\]" && "${ISC}" -n map boot | grep -q fileio'
check "dry-run map creates the default portal on 3260" \
  '"${ISC}" -n map boot | grep -q "portals create 0.0.0.0 3260" && ! "${ISC}" -n map boot | grep -q "portals delete 0.0.0.0 3260"'
check "mock map records the image and calls targetcli" \
  '"${ISC}" map boot && grep -q "boot.img 0" "${MAP}" && grep -q "backstores/fileio create" "${LOG}" && grep -q "portals create 0.0.0.0 3260" "${LOG}"'
check "list shows the mapped image" '"${ISC}" list | grep -q boot.img'
check "status shows the IQN and port" '"${ISC}" status | grep -q "iqn.2026-12.local.retronas:testhost" && "${ISC}" status | grep -q 3260'
check "iso maps are forced read-only" \
  'truncate -s 4096 "${IMGDIR}/disc.iso" && "${ISC}" map disc.iso && grep -q "disc.iso 1" "${MAP}"'
check "unmap keeps the image file" '"${ISC}" unmap boot && [ -f "${IMGDIR}/boot.img" ] && ! grep -q "boot.img" "${MAP}"'
check "apply remaps from the saved map" '"${ISC}" apply && grep -q "disc.iso" "${MAP}"'
check "dry-run apply does not need root" '"${ISC}" -n apply | grep -q "\[dry-run\]"'
check "dry-run apply on port 3261 creates that portal and drops 3260" \
  'ISCSI_PORT=3261 "${ISC}" -n apply | grep -q "portals create 0.0.0.0 3261" && ISCSI_PORT=3261 "${ISC}" -n apply | grep -q "portals delete 0.0.0.0 3260"'
check "re-running apply on port 3261 stays idempotent" \
  'ISCSI_PORT=3261 "${ISC}" apply && ISCSI_PORT=3261 "${ISC}" apply && grep -c "portals create 0.0.0.0 3261" "${LOG}" | grep -Eq "^[2-9]|^[1-9][0-9]" && grep -c "portals delete 0.0.0.0 3260" "${LOG}" | grep -Eq "^[2-9]|^[1-9][0-9]"'
check "gadget command does not call modprobe" '"${ISC}" gadget | grep -q linux-gadgets && ! grep -q "modprobe g_mass_storage" "${LOG}"'
check "menu-style duplicated args still list" '"${ISC}" list list pause </dev/null | grep -q IMAGE'

echo "== systemd / firewalld / config"
U="${T}/retronas-iscsi-target.service"
check "unit restores the map at boot" 'grep -q "^ExecStart=/opt/retronas/scripts/iscsi-target.sh --quiet apply$" "${U}"'
check "unit waits for the images folder" 'grep -q "^RequiresMountsFor=/data/retronas/images$" "${U}"'
check "unit starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi
check "modules-load asks for LIO" 'grep -q target_core_mod "${T}/retronas-iscsi-modules.conf" && grep -q iscsi_target_mod "${T}/retronas-iscsi-modules.conf"'
check "default config uses port 3260 and the images folder" \
  'grep -q "^ISCSI_PORT=\"3260\"$" "${T}/retronas-iscsi-target.conf" && grep -q "/data/retronas/images" "${T}/retronas-iscsi-target.conf"'
check "playbook opens the configured iSCSI port in the retro zone" \
  '"${PYTHON}" -c "import yaml,sys; v=yaml.safe_load(open(sys.argv[1]))[0][\"vars\"]; p=v[\"firewalld_ports\"]; assert p==[{\"port\":\"{{ iscsi_target_port }}\",\"protocol\":\"tcp\",\"zone\":\"retro\"}], p" "${PLAY}"'
check "playbook local vars do not default to themselves" \
  '"${PYTHON}" -c "
import yaml,sys,re
v=yaml.safe_load(open(sys.argv[1]))[0][\"vars\"]
for name, expr in v.items():
    if not isinstance(expr, str):
        continue
    if re.search(r\"\\b\" + re.escape(name) + r\"\\b\", expr):
        raise SystemExit(\"recursive play var %s: %s\" % (name, expr))
" "${PLAY}"'

echo "== YAML / ansible / menu JSON"
check "install_iscsi_target.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "installer lists every template it uses" \
  'for f in disk-image-manager.sh iscsi-target.sh retronas-iscsi-target.service retronas-iscsi-target.conf retronas-iscsi-modules.conf; do grep -q "name: \"$f\"" "${PLAY}" && [ -f "${TPL}/$f.j2" ] || exit 1; done'
check "installer never formats" '! grep -Eqi "mkfs|wipefs|parted|filesystem:" "${PLAY}"'
check "installer never loads g_mass_storage" '! grep -E "^[^#]*modprobe g_mass_storage" "${PLAY}"'
if "${ANSIBLE_PLAYBOOK}" --version >/dev/null 2>&1; then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check passes" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_iscsi_target.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'

  # Default install: retronas_vars.yml has none of the optional retronas_iscsi_* / retronas_images_* keys.
  cat > "${T}/stub_retronas_vars.yml" <<'EOF'
retronas_path: "/data/retronas"
retronas_user: "retronas"
retronas_group: "retronas"
retronas_root: "/opt/retronas"
EOF
  "${PYTHON}" - "${PLAY}" "${T}/render-defaults.yml" "${T}/stub_retronas_vars.yml" "${TPL}" "${T}" <<'PY'
import sys, yaml
play_path, out_path, stub, tpl, dest = sys.argv[1:6]
play = yaml.safe_load(open(play_path))[0]
keep = [
    "iscsi_images_path",
    "iscsi_target_port",
    "iscsi_target_iqn",
    "iscsi_demo_mode",
    "iscsi_images_min_bytes",
    "iscsi_images_reserve_bytes",
]
vars_ = {k: play["vars"][k] for k in keep}
doc = [{
    "hosts": "localhost",
    "gather_facts": False,
    "vars": vars_,
    "tasks": [
        {"ansible.builtin.include_vars": stub},
        {"ansible.builtin.template": {
            "src": tpl + "/retronas-iscsi-target.conf.j2",
            "dest": dest + "/ansible-default.conf",
        }},
        {"ansible.builtin.template": {
            "src": tpl + "/retronas-iscsi-target.service.j2",
            "dest": dest + "/ansible-default.service",
        }},
        {"ansible.builtin.assert": {"that": [
            "iscsi_target_port | int == 3260",
            "iscsi_target_iqn == ''",
            "iscsi_demo_mode | bool",
            "iscsi_images_min_bytes | int == 512",
            "iscsi_images_reserve_bytes | int == 67108864",
            "iscsi_images_path == '/data/retronas/images'",
        ]}},
    ],
}]
yaml.safe_dump(doc, open(out_path, "w"), default_flow_style=False)
PY
  check "ansible renders playbook vars with no optional retronas_iscsi/images keys" \
    'ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, -c local "${T}/render-defaults.yml" >"${T}/render-defaults.out" 2>"${T}/render-defaults.err" || { cat "${T}/render-defaults.out" "${T}/render-defaults.err"; false; }'
  check "default ansible render writes port 3260 and the images folder" \
    'grep -q "^ISCSI_PORT=\"3260\"$" "${T}/ansible-default.conf" && grep -q "^IMAGE_DIR=\"/data/retronas/images\"$" "${T}/ansible-default.conf" && grep -q "^RequiresMountsFor=/data/retronas/images$" "${T}/ansible-default.service"'

  cat > "${T}/stub_retronas_vars_custom.yml" <<'EOF'
retronas_path: "/data/retronas"
retronas_user: "retronas"
retronas_group: "retronas"
retronas_root: "/opt/retronas"
retronas_iscsi_target_port: 3261
retronas_iscsi_target_iqn: "iqn.2026-12.local.retronas:custom"
retronas_iscsi_demo_mode: false
retronas_images_min_bytes: 1024
retronas_images_reserve_bytes: 2097152
EOF
  "${PYTHON}" - "${PLAY}" "${T}/render-custom.yml" "${T}/stub_retronas_vars_custom.yml" "${TPL}" "${T}" <<'PY'
import sys, yaml
play_path, out_path, stub, tpl, dest = sys.argv[1:6]
play = yaml.safe_load(open(play_path))[0]
keep = [
    "iscsi_images_path",
    "iscsi_target_port",
    "iscsi_target_iqn",
    "iscsi_demo_mode",
    "iscsi_images_min_bytes",
    "iscsi_images_reserve_bytes",
]
vars_ = {k: play["vars"][k] for k in keep}
doc = [{
    "hosts": "localhost",
    "gather_facts": False,
    "vars": vars_,
    "tasks": [
        {"ansible.builtin.include_vars": stub},
        {"ansible.builtin.template": {
            "src": tpl + "/retronas-iscsi-target.conf.j2",
            "dest": dest + "/ansible-custom.conf",
        }},
        {"ansible.builtin.assert": {"that": [
            "iscsi_target_port | int == 3261",
            "iscsi_target_iqn == 'iqn.2026-12.local.retronas:custom'",
            "not (iscsi_demo_mode | bool)",
            "iscsi_images_min_bytes | int == 1024",
            "iscsi_images_reserve_bytes | int == 2097152",
        ]}},
    ],
}]
yaml.safe_dump(doc, open(out_path, "w"), default_flow_style=False)
PY
  check "ansible honours optional retronas_iscsi/images vars when they are set" \
    'ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, -c local "${T}/render-custom.yml" >"${T}/render-custom.out" 2>"${T}/render-custom.err" || { cat "${T}/render-custom.out" "${T}/render-custom.err"; false; }'
  check "custom ansible render writes port 3261" \
    'grep -q "^ISCSI_PORT=\"3261\"$" "${T}/ansible-custom.conf" && grep -q "^ISCSI_DEMO_MODE=\"0\"$" "${T}/ansible-custom.conf"'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "menu JSON files are valid" \
  '"${PYTHON}" -c "import json;[json.load(open(f)) for f in [\"${REPO}/config/menu/iscsi_target.json\",\"${REPO}/config/menu/install.json\"]]"'

cat > "${T}/menu.py" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
entry = [i for i in items if i["id"] == "iscsi_target"]
assert len(entry) == 1 and entry[0]["type"] == "dialog" and entry[0]["command"] == "iscsi_target", entry
assert entry[0]["index"] == "104", entry
index = [i["index"] for i in items]
assert len(set(index)) == len(index), "duplicate index"
assert index == sorted(index), index
sub = json.load(open(repo + "/config/menu/iscsi_target.json"))["menu"]
assert sub["id"] == "iscsi_target" and sub["type"] == "menu"
ix = [i["index"] for i in sub["items"]]
assert len(ix) == len(set(ix)) and ix[0] == "01" and sub["items"][0]["command"] == "EXIT_OK"
keys = {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}
types = {"menu", "install", "script", "service_start", "service_stop", "service_status"}
known_dim = {"list", "create", "inspect", "resize", "remove", "presets", "gadget"}
known_isc = {"list", "map", "unmap", "status", "gadget"}
for i in sub["items"]:
    assert set(i) == keys, i
    assert i["type"] in types, i
    assert "." not in i["command"], i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    elif i["type"] == "script":
        cmd = i["args"].split()[0]
        if i["command"] == "disk-image-manager":
            assert cmd in known_dim, i
            assert os.path.exists(repo + "/ansible/templates/install_iscsi_target/disk-image-manager.sh.j2")
        elif i["command"] == "iscsi-target":
            assert cmd in known_isc, i
            assert os.path.exists(repo + "/ansible/templates/install_iscsi_target/iscsi-target.sh.j2")
        else:
            raise AssertionError(i)
        assert i["args"].endswith("pause"), i
    elif i["type"].startswith("service_"):
        assert i["command"] == "retronas-iscsi-target", i
        assert os.path.exists(repo + "/ansible/templates/install_iscsi_target/retronas-iscsi-target.service.j2")
assert any(i["type"] == "script" for i in sub["items"])
PY
check "menu: schema, index 104, script commands, pause" '"${PYTHON}" "${T}/menu.py" "${REPO}"'
check "defaults document the new variables" 'grep -q retronas_iscsi_target_port "${REPO}/ansible/retronas_vars.yml.default"'
check "README documents the module, presets and gadget notes" \
  'grep -q "^## Optional: Disk Image Manager + iSCSI Target Mode" "${REPO}/README.md" && grep -q g_mass_storage "${REPO}/README.md" && grep -q ps2-40 "${REPO}/README.md"'

echo
echo "ISCSI TARGET TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
