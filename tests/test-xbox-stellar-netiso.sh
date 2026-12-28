#!/bin/bash
#
# Offline tests for the Original Xbox Project Stellar NetISO module.
# Renders templates, checks Ansible / menu / firewalld files, builds synthetic
# XISO and Redump images, runs the helper CLI, and exercises the HTTP catalog.
# No root, Samba daemon, Xbox, or copyrighted images are required.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-xbox-stellar-netiso.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_xbox_stellar_netiso"
PLAY="${REPO}/ansible/install_xbox_stellar_netiso.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
    kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
}
trap cleanup EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
LIB="${RN_PATH}/xbox/netiso"
mkdir -p "${RN_ROOT}/bin/xbox_stellar_netiso" "${RN_ROOT}/scripts" "${LIB}" \
  "${T}/etc/retronas" "${T}/bin"
cat > "${T}/ansible.cfg" <<EOF
[defaults]
roles_path = ${REPO}/ansible/roles
inventory = ${T}/hosts
deprecation_warnings = False
EOF
echo "localhost ansible_connection=local" > "${T}/hosts"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${LIB}" "${3:-}" <<'PY'
import json, sys, jinja2
src, dest, root, rpath, lib, extra = sys.argv[1:7]
ctx = dict(
    retronas_path=rpath,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root=root,
    stellar_netiso_path=lib,
    stellar_netiso_host="0.0.0.0",
    stellar_netiso_http_port=8103,
    stellar_netiso_share="xbox-netiso",
    retronas_xbox_stellar_netiso_http_port=8103,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== render"
check "stellar-netiso-server.py renders" \
  'render "${TPL}/stellar-netiso-server.py.j2" "${T}/stellar-netiso-server.py"'
check "helper CLI renders" \
  'render "${TPL}/retronas-stellar-netiso.j2" "${T}/retronas-stellar-netiso"'
check "menu wrapper renders" \
  'render "${TPL}/retronas-stellar-netiso.sh.j2" "${T}/retronas-stellar-netiso.sh"'
check "service unit renders" \
  'render "${TPL}/retronas-stellar-netiso.service.j2" "${T}/retronas-stellar-netiso.service"'
check "env file renders" \
  'render "${TPL}/stellar-netiso.env.j2" "${T}/stellar-netiso.env"'
check "Samba share template renders" \
  'render "${TPL}/retronas_xbox_stellar_netiso.conf.j2" "${T}/retronas_xbox_stellar_netiso.conf"'
check "README.txt renders" \
  'render "${TPL}/README.txt.j2" "${LIB}/README.txt"'
check "firewalld xml renders" \
  'render "${TPL}/retronas-xbox-stellar-netiso.xml.j2" "${T}/retronas-xbox-stellar-netiso.xml"'
check "zones firewalld xml renders" \
  'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-xbox-stellar-netiso.xml.j2" "${T}/retronas-xbox-stellar-netiso-zones.xml"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/stellar-netiso-server.py" "${T}/retronas-stellar-netiso" "${T}/retronas-stellar-netiso.service" "${T}/retronas_xbox_stellar_netiso.conf" "${T}/retronas-xbox-stellar-netiso.xml"'

echo "== syntax and static files"
check "server compiles" '[ -s "${T}/stellar-netiso-server.py" ] && "${PYTHON}" -m py_compile "${T}/stellar-netiso-server.py"'
check "helper bash -n" 'bash -n "${T}/retronas-stellar-netiso"'
check "wrapper bash -n" 'bash -n "${T}/retronas-stellar-netiso.sh"'
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "default vars file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "default vars mention port 8103" 'grep -q "retronas_xbox_stellar_netiso_http_port: 8103" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_xbox_stellar_netiso_[a-z_]+: \"\{\{ retronas_xbox_stellar_netiso_" "${PLAY}" && grep -q "stellar_netiso_http_port:" "${PLAY}"'
check "library path is xbox/netiso" 'grep -q "xbox/netiso" "${PLAY}" && grep -q "xbox/netiso" "${REPO}/doc/xbox_stellar_netiso.md"'
check "docs cover StellarOS and XISO prep" \
  'grep -q "SMB Filesystem Driver - NetISO" "${REPO}/doc/xbox_stellar_netiso.md" && grep -q "extract-xiso" "${REPO}/doc/xbox_stellar_netiso.md" && grep -q "MICROSOFT\*XBOX\*MEDIA" "${REPO}/doc/xbox_stellar_netiso.md"'
check "README documents the module" \
  'grep -q "Optional: Original Xbox Project Stellar NetISO" "${REPO}/README.md" && grep -q "test-xbox-stellar-netiso.sh" "${REPO}/README.md"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" --syntax-check install_xbox_stellar_netiso.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== systemd, samba, firewall"
U="${T}/retronas-stellar-netiso.service"
check "unit name and ExecStart" \
  'grep -q "retronas-stellar-netiso.service" "${PLAY}" && grep -q "^ExecStart=/usr/bin/python3 ${RN_ROOT}/bin/xbox_stellar_netiso/stellar-netiso-server.py --serve " "${U}"'
check "default HTTP port 8103" 'grep -q -- "--port 8103" "${U}"'
check "RequiresMountsFor set" 'grep -q "^RequiresMountsFor=${RN_PATH}$" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi
S="${T}/retronas_xbox_stellar_netiso.conf"
check "Samba share path is the NetISO library" 'grep -q "^path = ${LIB}$" "${S}"'
check "Samba share requires the RetroNAS user" \
  'grep -q "^guest ok = no$" "${S}" && grep -q "^valid users = retronas$" "${S}"'
check "firewall xml opens SMB2 445 and HTTP 8103" \
  'grep -q "port=\"445\"" "${T}/retronas-xbox-stellar-netiso.xml" && grep -q "port=\"8103\"" "${T}/retronas-xbox-stellar-netiso.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-xbox-stellar-netiso.xml"'
check "zones playbook installs the service XML" \
  'grep -q "retronas-xbox-stellar-netiso.xml" "${ZONES}" && grep -q "retronas-xbox-stellar-netiso" "${ZONES}"'
check "playbook opens retro and modern zones" \
  'grep -q "zone: retro, service: retronas-xbox-stellar-netiso" "${PLAY}" && grep -q "zone: modern, service: retronas-xbox-stellar-netiso" "${PLAY}"'

echo "== menu"
check "menu JSON, index 124, helper commands" '"${PYTHON}" - "${REPO}" <<'"'"'PY'"'"'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "xbox_stellar_netiso"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "xbox_stellar_netiso", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/xbox_stellar_netiso.json"))["menu"]
assert sub["id"] == "xbox_stellar_netiso"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "xbox_stellar_netiso"
assert os.path.exists(repo + "/ansible/install_xbox_stellar_netiso.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "list pause", "validate pause", "client-info pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"] == "script":
        assert i["command"] == "retronas-stellar-netiso", i
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-stellar-netiso", i
PY'

echo "== synthetic images and validator"
chmod 755 "${T}/stellar-netiso-server.py" "${T}/retronas-stellar-netiso" "${T}/retronas-stellar-netiso.sh"
SERVER="${T}/stellar-netiso-server.py"
HELPER="${T}/retronas-stellar-netiso"
cp "${T}/stellar-netiso.env" "${T}/etc/retronas/stellar-netiso.env"

# Point rendered helper at the temp tree.
sed -i "s|${RN_ROOT}|${RN_ROOT}|g" "${HELPER}"
# The rendered helper already uses RN_ROOT from jinja. Copy server into place.
cp "${SERVER}" "${RN_ROOT}/bin/xbox_stellar_netiso/stellar-netiso-server.py"
cp "${HELPER}" "${RN_ROOT}/bin/retronas-stellar-netiso"
chmod 755 "${RN_ROOT}/bin/retronas-stellar-netiso" "${RN_ROOT}/bin/xbox_stellar_netiso/stellar-netiso-server.py"

"${PYTHON}" - "${LIB}" <<'PY'
import os, sys
lib = sys.argv[1]
os.makedirs(lib, exist_ok=True)

def write_xiso(path):
    data = bytearray(0x10000 + 64)
    data[0x10000:0x10000+20] = b"MICROSOFT*XBOX*MEDIA"
    open(path, "wb").write(data)

def write_redump(path):
    data = bytearray(0x10000 + 64)
    data[0x8001:0x8006] = b"CD001"
    data[0x10000:0x10000+20] = b"MICROSOFT*XBOX*MEDIA"
    open(path, "wb").write(data)

def write_cso(path):
    open(path, "wb").write(b"CISO" + b"\x00" * 60)

write_xiso(os.path.join(lib, "Halo (USA).xiso.iso"))
write_redump(os.path.join(lib, "Halo (USA).iso"))
write_cso(os.path.join(lib, "optional.cso"))
open(os.path.join(lib, "broken.iso"), "wb").write(b"not-an-xbox-image" * 20)
open(os.path.join(lib, "notes.txt"), "w").write("ignore me\n")
os.makedirs(os.path.join(lib, "subdir"), exist_ok=True)
write_xiso(os.path.join(lib, "subdir", "nested.xiso.iso"))
PY

export STELLAR_NETISO_SERVER_PY="${RN_ROOT}/bin/xbox_stellar_netiso/stellar-netiso-server.py"
export STELLAR_NETISO_LIBRARY="${LIB}"
export STELLAR_NETISO_SKIP_SYSTEMD=1
export STELLAR_NETISO_ENV="${T}/etc/retronas/stellar-netiso.env"

check "validate accepts a synthetic XISO" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --validate "Halo (USA).xiso.iso" | grep -q "^ok"'
check "validate accepts a synthetic Redump ISO" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --validate "Halo (USA).iso" | grep -q "kind=redump"'
check "validate accepts CSO" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --validate optional.cso | grep -q "kind=cso"'
check "validate rejects a fake .iso" \
  '! "${PYTHON}" "${SERVER}" --library "${LIB}" --validate broken.iso'
check "validate of the library reports the broken image" \
  '! "${PYTHON}" "${SERVER}" --library "${LIB}" --validate'
check "list shows nested and top-level images" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --list | grep -q "Halo (USA).xiso.iso" && "${PYTHON}" "${SERVER}" --library "${LIB}" --list | grep -q "subdir/nested.xiso.iso"'
check "scan writes catalog.json" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --scan >/dev/null && [ -f "${LIB}/catalog.json" ] && grep -q "Halo (USA).xiso.iso" "${LIB}/catalog.json"'
check "client-info names SMB2 and the share" \
  '"${PYTHON}" "${SERVER}" --library "${LIB}" --share-name xbox-netiso --smb-user retronas --advertise 10.0.0.8 --client-info | grep -q "SMB2" && "${PYTHON}" "${SERVER}" --share-name xbox-netiso --smb-user retronas --advertise 10.0.0.8 --client-info | grep -q "retronas@10.0.0.8/xbox-netiso"'

echo "== helper CLI"
check "helper status" \
  '"${HELPER}" status | grep -q "Stellar NetISO" && "${HELPER}" status | grep -q "xbox-netiso"'
check "helper list" \
  '"${HELPER}" list | grep -q "Halo (USA).xiso.iso"'
check "helper validate fails while broken.iso is present" \
  '! "${HELPER}" validate'
rm -f "${LIB}/broken.iso"
check "helper validate succeeds after the bad image is removed" \
  '"${HELPER}" validate | grep -q "^ok"'
check "helper client-info" \
  '"${HELPER}" client-info | grep -q "Network URL" && "${HELPER}" client-info | grep -q "SMB Filesystem Driver"'
check "helper rejects unknown commands" \
  '! "${HELPER}" nope'
check "helper accepts duplicated menu args" \
  '"${HELPER}" status status | grep -q "HTTP catalog"'
check "wrapper execs the helper" \
  'grep -q "retronas-stellar-netiso" "${T}/retronas-stellar-netiso.sh"'

echo "== HTTP catalog"
PORT="$("${PYTHON}" - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
"${PYTHON}" "${SERVER}" --serve --host 127.0.0.1 --port "${PORT}" --library "${LIB}" \
  --share-name xbox-netiso --smb-user retronas --advertise 127.0.0.1 \
  >"${T}/server.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:${PORT}/health', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.2
done
check "HTTP health" \
  '"${PYTHON}" -c "import urllib.request; print(urllib.request.urlopen(\"http://127.0.0.1:${PORT}/health\").read().decode())" | grep -q retronas-stellar-netiso'
check "HTTP index lists the XISO" \
  '"${PYTHON}" -c "import urllib.request; print(urllib.request.urlopen(\"http://127.0.0.1:${PORT}/\").read().decode())" | grep -q "Halo (USA).xiso.iso"'
check "HTTP index.json is valid" \
  '"${PYTHON}" -c "import json,urllib.request; d=json.load(urllib.request.urlopen(\"http://127.0.0.1:${PORT}/index.json\")); assert d[\"counts\"][\"valid\"]>=2"'
check "HTTP client-info" \
  '"${PYTHON}" -c "import json,urllib.request; d=json.load(urllib.request.urlopen(\"http://127.0.0.1:${PORT}/client-info\")); assert d[\"protocol\"]==\"SMB2\" and d[\"smb_port\"]==445"'
check "HTTP Range request returns 206" \
  '"${PYTHON}" - <<PY
import urllib.request
req = urllib.request.Request("http://127.0.0.1:${PORT}/files/Halo%20(USA).xiso.iso", headers={"Range": "bytes=0-3"})
with urllib.request.urlopen(req) as resp:
    assert resp.status == 206
    assert len(resp.read()) == 4
    assert resp.headers.get("Content-Range","").startswith("bytes 0-3/")
PY'
check "HTTP blocks path traversal" \
  '"${PYTHON}" - <<PY
import urllib.error, urllib.request
try:
    urllib.request.urlopen("http://127.0.0.1:${PORT}/files/../../etc/passwd")
    raise SystemExit(1)
except urllib.error.HTTPError as exc:
    assert exc.code == 404
PY'
check "HTTP refuses non-image downloads" \
  '"${PYTHON}" - <<PY
import urllib.error, urllib.request
try:
    urllib.request.urlopen("http://127.0.0.1:${PORT}/files/notes.txt")
    raise SystemExit(1)
except urllib.error.HTTPError as exc:
    assert exc.code == 404
PY'

echo "== secrets and shipped content"
check "no passwords or private keys in the module" \
  '! grep -RIiE "BEGIN (RSA|OPENSSH)|password = .+[A-Za-z0-9]" "${PLAY}" "${TPL}" "${REPO}/doc/xbox_stellar_netiso.md"'
check "README.txt says RetroNAS does not include images" \
  'grep -qi "does not download" "${LIB}/README.txt"'

echo
echo "XBOX STELLAR NETISO TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
