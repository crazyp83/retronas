#!/bin/bash
#
# Maintainer test for BeigeBoot Share & Discovery: renders templates, checks
# the Samba share stanza, builds a SHA-256 manifest with incremental cache
# and --force, writes services.json, validates menu JSON, playbook YAML,
# ShellCheck, and ansible --syntax-check.
# No root, Samba daemon, or real install media is required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-beigeboot.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_beigeboot"
PB="${REPO}/ansible/install_beigeboot.yml"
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
BB_PATH="${RN_PATH}/beigeboot"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/etc" "${BB_PATH}" \
  "${T}/etc/samba" "${T}/etc/retronas" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${BB_PATH}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, bbpath, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    beigeboot_path=bbpath,
    beigeboot_guest=True,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "beigeboot-tools.sh renders" \
  'render "${TPL}/beigeboot-tools.sh.j2" "${T}/beigeboot-tools.sh"'
check "Samba share template renders" \
  'render "${TPL}/retronas_beigeboot.conf.j2" "${T}/retronas_beigeboot.conf"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${BB_PATH}/README.txt"'
check "helper config renders" \
  'render "${TPL}/beigeboot.conf.j2" "${T}/beigeboot.conf"'
check "guest-disabled share renders" \
  'render "${TPL}/retronas_beigeboot.conf.j2" "${T}/share-noguest.conf" "{\"beigeboot_guest\": false}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/beigeboot-tools.sh" "${T}/retronas_beigeboot.conf" "${BB_PATH}/README.txt" "${T}/beigeboot.conf"'

echo "== Samba share"
S="${T}/retronas_beigeboot.conf"
check "share path is the BeigeBoot folder" 'grep -q "^path = ${BB_PATH}$" "${S}"'
check "guest ok = yes by default"          'grep -q "^guest ok = yes$" "${S}"'
check "writeable share for the RetroNAS user" \
  'grep -q "^writeable = yes$" "${S}" && grep -q "^force user = retronas$" "${S}" && grep -q "^write list = retronas$" "${S}"'
check "DOS / Win9x attributes and mangling" \
  'grep -q "^store dos attributes = yes$" "${S}" && grep -q "^mangled names = yes$" "${S}"'
check "guest disabled requires retronas" \
  'grep -q "^guest ok = no$" "${T}/share-noguest.conf" && grep -q "^valid users = retronas$" "${T}/share-noguest.conf"'
check "README says RetroNAS does not download OS images" \
  'grep -qi "does not download" "${BB_PATH}/README.txt" && grep -q "installers/win98" "${BB_PATH}/README.txt"'

echo "== layout + helper"
chmod 755 "${T}/beigeboot-tools.sh"
HELPER="${T}/beigeboot-tools.sh"
mkdir -p "${BB_PATH}/installers/dos" "${BB_PATH}/installers/win98" \
  "${BB_PATH}/floppies" "${BB_PATH}/games/dos" "${BB_PATH}/games/win98" \
  "${BB_PATH}/saves" "${BB_PATH}/templates"
cp "${T}/beigeboot.conf" "${T}/etc/retronas/beigeboot.conf"

# Fake systemctl so discovery does not depend on the host.
cat > "${T}/bin/systemctl" <<'EOF'
#!/bin/bash
unit=""
prop=""
while [ $# -gt 0 ]; do
  case "$1" in
    show) shift ;;
    -p) prop="$2"; shift 2 ;;
    --value) shift ;;
    is-active|--quiet|is-enabled) shift ;;
    *) unit="$1"; shift ;;
  esac
done
unit="${unit%.service}"
state_file="${BEIGEBOOT_FAKE_STATE:-/dev/null}"
installed=0
enabled=0
active=0
if [ -f "${state_file}" ]; then
  grep -qx "installed ${unit}" "${state_file}" && installed=1
  grep -qx "enabled ${unit}" "${state_file}" && enabled=1
  grep -qx "active ${unit}" "${state_file}" && active=1
fi
if [ "${prop}" = "LoadState" ]; then
  [ "${installed}" -eq 1 ] && echo loaded || echo not-found
  exit 0
fi
if [ "${prop}" = "UnitFileState" ]; then
  [ "${enabled}" -eq 1 ] && echo enabled || echo disabled
  exit 0
fi
if [ "${prop}" = "ActiveState" ]; then
  [ "${active}" -eq 1 ] && echo active || echo inactive
  exit 0
fi
if [ "${active}" -eq 1 ] || [ "${enabled}" -eq 1 ]; then
  exit 0
fi
exit 1
EOF
chmod 755 "${T}/bin/systemctl"
cat > "${T}/fake-state" <<'EOF'
installed smbd
enabled smbd
active smbd
installed retronas-pxe-http
enabled retronas-pxe-http
active retronas-pxe-http
installed webone
enabled webone
EOF

cat > "${T}/etc/retronas/landisc.conf" <<'EOF'
HTTP_PORT=8088
TELNET_PORT=2323
ISCSI_PORT=3260
EOF
cat > "${T}/etc/retronas/pxe.conf" <<'EOF'
HTTP_PORT=8091
EOF
touch "${T}/etc/samba/smb.conf"
mkdir -p "${RN_ROOT}/scripts"
touch "${RN_ROOT}/scripts/floppy-manager.sh"

HELPER_ENV=(
  BEIGEBOOT_CONF="${T}/etc/retronas/beigeboot.conf"
  BEIGEBOOT_PATH="${BB_PATH}"
  BEIGEBOOT_SHARE=beigeboot
  BEIGEBOOT_LANDISC_CONF="${T}/etc/retronas/landisc.conf"
  BEIGEBOOT_PXE_CONF="${T}/etc/retronas/pxe.conf"
  BEIGEBOOT_PXE_HTTP_UNIT="${T}/missing-pxe-http.service"
  BEIGEBOOT_SMB_CONF="${T}/etc/samba/smb.conf"
  BEIGEBOOT_MUNT_UDP_CONF="${T}/missing-munt.conf"
  BEIGEBOOT_WAYBACK_CONF="${T}/missing-wayback.json"
  BEIGEBOOT_SYSTEMCTL="${T}/bin/systemctl"
  BEIGEBOOT_FAKE_STATE="${T}/fake-state"
  RN_ROOT="${RN_ROOT}"
)

run_helper() {
  env "${HELPER_ENV[@]}" bash "${HELPER}" "$@"
}

# Sample media
printf 'WIN98-ISO-CONTENT' > "${BB_PATH}/installers/win98/win98se.iso"
printf 'DOS-FLOPPY' > "${BB_PATH}/floppies/boot.img"
printf 'CUE' > "${BB_PATH}/installers/dos/setup.cue"
printf 'ignore-me' > "${BB_PATH}/installers/dos/readme.txt"
printf 'GAME' > "${BB_PATH}/games/dos/doom.iso"
WIN98_SHA="$(sha256sum "${BB_PATH}/installers/win98/win98se.iso" | awk '{print $1}')"
FLOPPY_SHA="$(sha256sum "${BB_PATH}/floppies/boot.img" | awk '{print $1}')"

echo "== manifest"
check "manifest writes JSON" \
  'run_helper manifest >"${T}/manifest.out" && test -f "${BB_PATH}/manifest.json"'
check "manifest.json mode 0644" \
  'mode=$(stat -c "%a" "${BB_PATH}/manifest.json"); [ "${mode}" = "644" ]'
"${PYTHON}" - "${BB_PATH}/manifest.json" "${WIN98_SHA}" "${FLOPPY_SHA}" <<'PY'
import json, sys
path, win98, floppy = sys.argv[1:4]
data = json.load(open(path, encoding="utf-8"))
assert data["schema_version"] == 1
assert data["root"] == "beigeboot"
assert data["generated_at"].endswith("Z")
files = {item["path"]: item for item in data["files"]}
assert "installers/win98/win98se.iso" in files
assert "floppies/boot.img" in files
assert "installers/dos/setup.cue" in files
assert "installers/dos/readme.txt" not in files
assert "games/dos/doom.iso" not in files
iso = files["installers/win98/win98se.iso"]
assert iso["category"] == "installer" and iso["os"] == "win98"
assert iso["sha256"] == win98
assert iso["size"] == len(b"WIN98-ISO-CONTENT")
img = files["floppies/boot.img"]
assert img["category"] == "floppy" and img["sha256"] == floppy
print("manifest schema ok")
PY
check "manifest schema, hashes, and skipped files" '[ $? -eq 0 ]'

# Incremental cache: keep size+mtime, change bytes on disk by rewriting then restoring times.
ISO="${BB_PATH}/installers/win98/win98se.iso"
OLD_SHA="$("${PYTHON}" -c "import json; print([f['sha256'] for f in json.load(open('${BB_PATH}/manifest.json'))['files'] if f['path'].endswith('win98se.iso')][0])")"
MTIME="$(stat -c "%Y" "${ISO}")"
SIZE="$(stat -c "%s" "${ISO}")"
printf 'WIN98-ISO-CHANGED' > "${ISO}"
# restore original size if needed
if [ "$(stat -c "%s" "${ISO}")" != "${SIZE}" ]; then
  fail "cache test setup changed file size"
fi
touch -d "@${MTIME}" "${ISO}"
check "incremental cache reuses sha256 when size and mtime match" \
  'run_helper manifest >/dev/null && NEW="$('"${PYTHON}"' -c "import json; print([f[\"sha256\"] for f in json.load(open(\"${BB_PATH}/manifest.json\"))[\"files\"] if f[\"path\"].endswith(\"win98se.iso\")][0])")" && [ "${NEW}" = "${OLD_SHA}" ]'

REAL_SHA="$(sha256sum "${ISO}" | awk '{print $1}')"
check "cached hash differs from the rewritten file" '[ "${OLD_SHA}" != "${REAL_SHA}" ]'
check "--force re-hashes and matches sha256sum" \
  'run_helper manifest --force >/dev/null && NEW="$('"${PYTHON}"' -c "import json; print([f[\"sha256\"] for f in json.load(open(\"${BB_PATH}/manifest.json\"))[\"files\"] if f[\"path\"].endswith(\"win98se.iso\")][0])")" && [ "${NEW}" = "${REAL_SHA}" ]'

# size/mtime change without --force must re-hash
printf 'WIN98-ISO-AGAIN-LONGER' > "${ISO}"
check "mtime/size change re-hashes without --force" \
  'run_helper manifest >/dev/null && NEW="$('"${PYTHON}"' -c "import json; print([f[\"sha256\"] for f in json.load(open(\"${BB_PATH}/manifest.json\"))[\"files\"] if f[\"path\"].endswith(\"win98se.iso\")][0])")" && [ "${NEW}" = "$(sha256sum "${ISO}" | awk "{print \$1}")" ]'

check "menu duplicate args accepted for manifest" \
  'run_helper manifest manifest >"${T}/manifest-dup.out" && grep -q "Wrote" "${T}/manifest-dup.out"'

echo "== discovery"
check "discovery writes JSON" \
  'run_helper discovery >"${T}/disc.out" && test -f "${BB_PATH}/services.json"'
check "services.json mode 0644" \
  'mode=$(stat -c "%a" "${BB_PATH}/services.json"); [ "${mode}" = "644" ]'
"${PYTHON}" - "${BB_PATH}/services.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data["schema_version"] == 1
assert data["share"] == "beigeboot"
assert data["generated_at"].endswith("Z")
assert data["hostname"]
svc = data["services"]
for name in ("smb", "landisc", "pxe_http", "floppy_manager", "mtcp_netdrive",
             "etherdfs", "munt", "webone", "waybackproxy"):
    assert name in svc, name
    for key in ("installed", "enabled", "active", "ports"):
        assert key in svc[name], (name, key)
assert svc["smb"]["ports"] == [445, 139]
assert svc["smb"]["installed"] is True and svc["smb"]["active"] is True
assert svc["landisc"]["ports"] == [8088, 2323, 3260]
assert svc["pxe_http"]["ports"] == [8091]
assert svc["pxe_http"]["installed"] is True
assert svc["floppy_manager"]["installed"] is True
assert svc["webone"]["installed"] is True and svc["webone"]["ports"] == [8080]
assert svc["mtcp_netdrive"]["ports"] == [2002]
assert svc["waybackproxy"]["ports"] == [8888]
assert svc["munt"]["ports"] == [1999]
print("discovery schema ok")
PY
check "discovery schema, ports, and fake service state" '[ $? -eq 0 ]'

# Default PXE port when conf is missing
check "pxe_http defaults to 8081 without pxe.conf" \
  'env "${HELPER_ENV[@]}" BEIGEBOOT_PXE_CONF="${T}/no-pxe.conf" bash "${HELPER}" discovery >/dev/null && '"${PYTHON}"' -c "import json; assert json.load(open(\"${BB_PATH}/services.json\"))[\"services\"][\"pxe_http\"][\"ports\"]==[8081]"'

# Default landisc ports when conf is missing
check "landisc defaults to 8080/2323/3260 without landisc.conf" \
  'env "${HELPER_ENV[@]}" BEIGEBOOT_LANDISC_CONF="${T}/no-landisc.conf" bash "${HELPER}" discovery >/dev/null && '"${PYTHON}"' -c "import json; assert json.load(open(\"${BB_PATH}/services.json\"))[\"services\"][\"landisc\"][\"ports\"]==[8080,2323,3260]"'

echo "== refresh + status"
rm -f "${BB_PATH}/manifest.json" "${BB_PATH}/services.json"
check "refresh writes both JSON files" \
  'run_helper refresh >"${T}/refresh.out" && test -f "${BB_PATH}/manifest.json" && test -f "${BB_PATH}/services.json"'
check "status reports path and indexes" \
  'run_helper status >"${T}/status.out" && grep -q "BeigeBoot" "${T}/status.out" && grep -q "manifest.json" "${T}/status.out" && grep -q "services.json" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "share:" "${T}/status2.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== playbook, menu, files"
check "beigeboot.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/beigeboot.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/beigeboot.json"))["menu"]
assert menu["id"] == "beigeboot"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "beigeboot"
assert titles["Refresh Manifest & Discovery"]["command"] == "beigeboot-tools"
assert titles["Refresh Manifest & Discovery"]["args"].startswith("refresh")
assert titles["Status"]["command"] == "beigeboot-tools"
assert titles["Status"]["args"].startswith("status")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "beigeboot"]
assert len(e) == 1 and e[0]["index"] == "123" and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_beigeboot.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_beigeboot")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "beigeboot"
paths = [p["name"] for p in play["vars"]["paths"]]
for name in ("beigeboot", "installers", "floppies", "games", "saves", "templates"):
    assert name in paths, name
print("menu+playbook ok")
PY
check "menu JSON, install index 123, templates, folders" '[ $? -eq 0 ]'
check "README documents BeigeBoot, manifest.json, and services.json" \
  'grep -q "BeigeBoot Share" "${REPO}/README.md" && grep -q "manifest.json" "${REPO}/README.md" && grep -q "services.json" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_beigeboot_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_beigeboot_guest" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_beigeboot_path" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_beigeboot_guest" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the share include and reloads smbd only when running" \
  'grep -q "retronas_beigeboot.conf" "${PB}" && grep -q "systemctl is-active smbd" "${PB}" && grep -q "beigeboot-tools.sh refresh" "${PB}"'
check "playbook creates the standard subdirectories" \
  'grep -q "installers" "${PB}" && grep -q "win98" "${PB}" && grep -q "floppies" "${PB}" && grep -q "templates" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_beigeboot.yml is valid YAML" \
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
  check "ansible-playbook --syntax-check install_beigeboot.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_beigeboot.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/beigeboot-tools.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "BEIGEBOOT TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
