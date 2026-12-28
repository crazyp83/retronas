#!/bin/bash
#
# Offline tests for the GameCube Swiss Network Share module.
# Renders Samba / helper / HTTP templates, runs swiss-share status, audit,
# and generate-config against a temp tree, then ShellCheck and ansible
# syntax-check. No root, Samba daemon, GameCube, or disc images required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/test-gamecube-swiss.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_gamecube_swiss"
PB="${REPO}/ansible/install_gamecube_swiss.yml"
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
SWISS_PATH="${RN_PATH}/gamecube/swiss"
ROMS="${RN_PATH}/roms/nintendo/gamecube/iso"
mkdir -p "${RN_ROOT}/scripts" "${RN_ROOT}/bin/gamecube_swiss" \
  "${SWISS_PATH}/homebrew" "${ROMS}" \
  "${T}/etc/samba" "${T}/etc/retronas" "${T}/bin"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${SWISS_PATH}" "${ROMS}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, rpath, swiss, roms, extra = sys.argv[1:8]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    gamecube_swiss_path=swiss,
    gamecube_swiss_roms=roms,
    gamecube_swiss_share="gamecube",
    gamecube_swiss_guest=False,
    gamecube_swiss_http_enable=True,
    gamecube_swiss_http_host="0.0.0.0",
    gamecube_swiss_http_port=8091,
    gamecube_swiss_fsp_enable=False,
    gamecube_swiss_fsp_port=2121,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "swiss-share.sh renders" \
  'render "${TPL}/swiss-share.sh.j2" "${T}/swiss-share.sh"'
check "Samba share template renders" \
  'render "${TPL}/retronas_gamecube.conf.j2" "${T}/retronas_gamecube.conf"'
check "helper config renders" \
  'render "${TPL}/gamecube-swiss.conf.j2" "${T}/gamecube-swiss.conf" && grep -q "^GAMECUBE_SWISS_HTTP_ENABLE=\"1\"$" "${T}/gamecube-swiss.conf"'
check "HTTP server renders" \
  'render "${TPL}/gamecube-swiss-http.py.j2" "${T}/gamecube-swiss-http.py"'
check "HTTP systemd unit renders" \
  'render "${TPL}/retronas-gamecube-swiss-http.service.j2" "${T}/retronas-gamecube-swiss-http.service"'
check "HTTP firewalld service renders" \
  'render "${TPL}/retronas-gamecube-swiss-http.xml.j2" "${T}/retronas-gamecube-swiss-http.xml"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${SWISS_PATH}/README.txt"'
check "guest-enabled share renders" \
  'render "${TPL}/retronas_gamecube.conf.j2" "${T}/share-guest.conf" "{\"gamecube_swiss_guest\": true}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/swiss-share.sh" "${T}/retronas_gamecube.conf" "${T}/gamecube-swiss.conf" "${T}/gamecube-swiss-http.py" "${T}/retronas-gamecube-swiss-http.service"'

echo "== Samba snippet"
S="${T}/retronas_gamecube.conf"
check "share path is the Swiss folder" 'grep -q "^path = ${SWISS_PATH}$" "${S}"'
check "guest ok = no by default"        'grep -q "^guest ok = no$" "${S}" && grep -q "^valid users = retronas$" "${S}"'
check "writeable share for the RetroNAS user" \
  'grep -q "^writeable = yes$" "${S}" && grep -q "^force user = retronas$" "${S}" && grep -q "^write list = retronas$" "${S}"'
check "follow and wide links for the games symlink" \
  'grep -q "^follow symlinks = yes$" "${S}" && grep -q "^wide links = yes$" "${S}"'
check "SMB encrypt off for libsmb2" 'grep -q "^smb encrypt = off$" "${S}"'
check "share comment mentions Swiss" 'grep -qi "swiss" "${S}"'
check "guest enabled share is guest ok" \
  'grep -q "^guest ok = yes$" "${T}/share-guest.conf"'
check "share snippet does not set a share-level min protocol" \
  '! grep -Eqi "^[[:space:]]*(server )?min protocol" "${S}"'

# Fake a RetroNAS-style smb.conf that still allows SMB2 clients.
cat > "${T}/etc/samba/smb.conf" <<EOF
[global]
   min protocol = CORE
   max protocol = SMB3
   ntlm auth = yes

[gamecube]
   include = ${T}/retronas_gamecube.conf
EOF
cp "${T}/retronas_gamecube.conf" "${T}/etc/samba/retronas_gamecube.conf"

echo "== helper"
chmod 755 "${T}/swiss-share.sh" "${T}/gamecube-swiss-http.py"
HELPER="${T}/swiss-share.sh"
cp "${T}/gamecube-swiss.conf" "${T}/etc/retronas/gamecube-swiss.conf"
ln -s "${ROMS}" "${SWISS_PATH}/games"

# Sample library
printf 'iso'  > "${ROMS}/Luigis Mansion (USA).iso"
printf 'gcm'  > "${ROMS}/Metroid Prime (USA).gcm"
printf 'ciso' > "${ROMS}/F-Zero GX (USA).ciso"
printf 'nkit' > "${ROMS}/Mario Kart Double Dash (USA).nkit.iso"
printf 'dol'  > "${SWISS_PATH}/homebrew/swiss.dol"
printf 'rvz'  > "${ROMS}/Pikmin (USA).rvz"
printf 'd1'   > "${ROMS}/Resident Evil (USA) (Disc 1).iso"
printf 'd2'   > "${ROMS}/Resident Evil (USA) (Disc 2).iso"
printf 'solo' > "${ROMS}/Tales of Symphonia (USA) (Disc 1).iso"
printf 'gap'  > "${ROMS}/Metal Gear Solid Twin Snakes (USA) (Disc 2).gcm"

run_helper() {
  GAMECUBE_SWISS_CONF="${T}/etc/retronas/gamecube-swiss.conf" \
  GAMECUBE_SWISS_PATH="${SWISS_PATH}" \
  GAMECUBE_SWISS_ROMS="${ROMS}" \
  GAMECUBE_SWISS_SHARE="gamecube" \
  GAMECUBE_SWISS_USER="retronas" \
  GAMECUBE_SWISS_SMB_CONF="${T}/etc/samba/smb.conf" \
  GAMECUBE_SWISS_SMB_SHARE_CONF="${T}/etc/samba/retronas_gamecube.conf" \
  GAMECUBE_SWISS_SKIP_SYSTEMD=1 \
  GAMECUBE_SWISS_IP="192.168.1.50" \
  bash "${HELPER}" "$@"
}

check "bash -n helper" 'bash -n "${HELPER}"'
check "bash -n HTTP server" '"${PYTHON}" -m py_compile "${T}/gamecube-swiss-http.py"'

run_helper status >"${T}/status.out"
check "status reports share and rom paths" \
  'grep -q "share path: ${SWISS_PATH} (present)" "${T}/status.out" && grep -q "rom path:   ${ROMS} (present)" "${T}/status.out"'
check "status reports samba smb2 compatible" \
  'grep -q "samba smb2: compatible" "${T}/status.out"'
check "status counts GameCube images" \
  'grep -Eq "images:[[:space:]]+[1-9]" "${T}/status.out"'
check "status reports HTTP and FSP ports" \
  'grep -q "http enable:" "${T}/status.out" && grep -q "8091" "${T}/status.out" && grep -q "fsp enable:" "${T}/status.out" && grep -q "2121" "${T}/status.out"'
check "status reports the gamecube share name" \
  'grep -q "share name: gamecube" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'run_helper status status >"${T}/status2.out" && grep -q "share name: gamecube" "${T}/status2.out"'

run_helper audit >"${T}/audit.out"
check "audit accepts iso gcm ciso nkit.iso dol" \
  'grep -q "OK   iso" "${T}/audit.out" && grep -q "OK   gcm" "${T}/audit.out" && grep -q "OK   ciso" "${T}/audit.out" && grep -q "OK   nkit" "${T}/audit.out" && grep -q "OK   dol" "${T}/audit.out"'
check "audit warns on rvz" \
  'grep -q "WARN rvz" "${T}/audit.out" && grep -q "Pikmin" "${T}/audit.out"'
check "audit accepts a complete Disc 1 / Disc 2 pair" \
  '! grep -q "Resident Evil" "${T}/audit.out" || ! grep "Resident Evil" "${T}/audit.out" | grep -q WARN'
check "audit warns when Disc 1 has no Disc 2" \
  'grep -q "Tales of Symphonia" "${T}/audit.out" && grep "Tales of Symphonia" "${T}/audit.out" | grep -q "Disc 2"'
check "audit warns when Disc 2 has no Disc 1" \
  'grep -q "Twin Snakes" "${T}/audit.out" && grep "Twin Snakes" "${T}/audit.out" | grep -q "Disc 1 is missing"'

run_helper generate-config >"${T}/config.out"
check "generate-config writes swiss.ini SMB2 keys" \
  'grep -q "^InitNetwork=Yes$" "${T}/config.out" && grep -q "^SMBHostIP=192.168.1.50$" "${T}/config.out" && grep -q "^SMBShareName=gamecube$" "${T}/config.out" && grep -q "^SMBUserName=retronas$" "${T}/config.out"'
check "generate-config includes FSP and HTTP parameters" \
  'grep -q "^FSPHostIP=192.168.1.50$" "${T}/config.out" && grep -q "^FSPPort=2121$" "${T}/config.out" && grep -q "http://192.168.1.50:8091/" "${T}/config.out"'
check "generate-config names SMB2 and port 445" \
  'grep -q "protocol: SMB2" "${T}/config.out" && grep -q "port:     445" "${T}/config.out"'
check "generate-config does not invent a real password" \
  'grep -q "^SMBPassword=YOUR_SAMBA_PASSWORD$" "${T}/config.out"'
check "unknown command exits 2" \
  'run_helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== HTTP index"
HTTP_PORT=18091
"${PYTHON}" "${T}/gamecube-swiss-http.py" --host 127.0.0.1 --port "${HTTP_PORT}" --root "${SWISS_PATH}" \
  >"${T}/http.log" 2>&1 &
HTTP_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.1
done
check "HTTP health endpoint" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/health" | grep -q "GameCube Swiss"'
check "HTTP directory listing includes games" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/" | grep -q "games"'
check "HTTP can fetch a file through the games symlink" \
  'curl -fsS "http://127.0.0.1:${HTTP_PORT}/games/Metroid%20Prime%20(USA).gcm" | grep -q gcm'
check "HTTP rejects path traversal" \
  'code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HTTP_PORT}/../../etc/passwd"); [ "${code}" = "400" ] || [ "${code}" = "404" ]'
kill "${HTTP_PID}" >/dev/null 2>&1 || true
wait "${HTTP_PID}" 2>/dev/null || true

echo "== playbook, menu, files"
check "gamecube_swiss.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/gamecube_swiss.json"'
check "install.json is valid JSON" \
  '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
menu = json.load(open(repo + "/config/menu/gamecube_swiss.json"))["menu"]
assert menu["id"] == "gamecube_swiss"
idx = [i["index"] for i in menu["items"]]
assert len(idx) == len(set(idx))
titles = {i["title"]: i for i in menu["items"]}
assert titles["Install/Configure"]["type"] == "install"
assert titles["Install/Configure"]["command"] == "gamecube_swiss"
assert titles["Status"]["command"] == "swiss-share"
assert titles["Status"]["args"].startswith("status")
assert titles["Audit"]["args"].startswith("audit")
assert titles["Generate Config"]["args"].startswith("generate-config")
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "gamecube_swiss"]
assert len(e) == 1 and e[0]["index"] == "127" and e[0]["type"] == "dialog"
play = yaml.safe_load(open(repo + "/ansible/install_gamecube_swiss.yml"))[0]
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_gamecube_swiss")}
need = {t["name"] for t in play["vars"]["templates"]}
assert need <= have, (need, have)
assert play["vars"]["module_name"] == "gamecube_swiss"
assert "retronas_gamecube.conf" not in need  # share file is written by a dedicated task
text = open(repo + "/ansible/install_gamecube_swiss.yml").read()
assert "nintendo/gamecube/iso" in text
assert "retronas_gamecube.conf" in text
assert "swiss-share" in text
assert "retronas-gamecube-swiss-http" in text
print("menu+playbook ok")
PY
check "menu JSON, install index 127, templates, ROM path" '[ $? -eq 0 ]'
check "docs describe Swiss SMB2, rvz, and the helper" \
  'grep -q "GameCube Swiss" "${REPO}/doc/gamecube_swiss.md" && grep -q "libsmb2" "${REPO}/doc/gamecube_swiss.md" && grep -q ".rvz" "${REPO}/doc/gamecube_swiss.md" && grep -q "swiss-share" "${REPO}/doc/gamecube_swiss.md"'
check "README documents the GameCube Swiss module" \
  'grep -q "GameCube Swiss Network Share" "${REPO}/README.md" && grep -q "swiss-share" "${REPO}/README.md"'
check "defaults mention the new vars" \
  'grep -q "retronas_gamecube_swiss_share" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_gamecube_swiss_http_port" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_gamecube_swiss_share" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_gamecube_swiss_roms" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes the share include and HTTP unit" \
  'grep -q "retronas_gamecube.conf" "${PB}" && grep -q "retronas-gamecube-swiss-http" "${PB}" && grep -q "bin/swiss-share" "${PB}"'
check "playbook does not raise the global Samba min protocol" \
  '! grep -Eq "option:[[:space:]]*\"?min protocol|server min protocol[[:space:]]*=" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/gamecube_swiss.md"'

"${PYTHON}" -c "import yaml" 2>/dev/null; HAVE_YAML=$?
if [ ${HAVE_YAML} -eq 0 ]
then
  check "install_gamecube_swiss.yml is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
  check "defaults file is valid YAML" \
    '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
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
  check "ansible-playbook --syntax-check install_gamecube_swiss.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_gamecube_swiss.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 -x "${T}/swiss-share.sh"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "GAMECUBE SWISS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
