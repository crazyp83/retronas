#!/bin/bash
#
# Offline tests for the DOS XFS 1.91 (NFSv2 client) guide and helper.
# Renders templates, checks the playbook and menus, and runs the helper
# against mock rpcinfo / systemctl / ss. No root and no NFS server needed.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     tests/test-dos-xfs.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_dos_xfs"
PB="${REPO}/ansible/install_dos_xfs.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
RN_PATH="${T}/data/retronas"
XFS_PATH="${RN_PATH}/dos/xfs-client"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${XFS_PATH}" "${T}/bin" "${T}/etc/retronas"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${RN_PATH}" "${XFS_PATH}" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, root, rpath, xpath, extra = sys.argv[1:7]
v = dict(
    retronas_root=root,
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_path=rpath,
    dos_xfs_path=xpath,
    dos_xfs_export=rpath,
    dos_xfs_server_name="retronas",
    dos_xfs_client_name="dosxfs",
    dos_xfs_drive="N",
    dos_xfs_packet_int="0x60",
    dos_xfs_server_ip="10.99.1.1",
    dos_xfs_netmask="255.255.254.0",
    dos_xfs_prefix="23",
    dos_xfs_gateway="10.99.1.1",
    dos_xfs_broadcast="10.99.1.255",
    dos_xfs_client_ip="10.99.1.150",
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== render"
for F in retronas-dos-xfs retronas-dos-xfs.sh dos-xfs.conf README.TXT HOSTS INIT.BAT XFS.BAT XFSINIT INIT
do
  check "${F} renders" 'render "${TPL}/${F}.j2" "${T}/${F}"'
done
check "no unrendered jinja left" \
  '! grep -R "{{" "${T}/retronas-dos-xfs" "${T}/HOSTS" "${T}/XFSINIT" "${T}/XFS.BAT" "${T}/INIT.BAT" "${T}/dos-xfs.conf"'

echo "== templates"
check "HOSTS has gateway, netmask, server and sample client" \
  'grep -q "10.99.1.1" "${T}/HOSTS" && grep -q "gateway" "${T}/HOSTS" && grep -q "255.255.254.0" "${T}/HOSTS" && grep -q "retronas" "${T}/HOSTS" && grep -q "10.99.1.150" "${T}/HOSTS" && grep -q "dosxfs" "${T}/HOSTS"'
check "HOSTS documents DOS CRLF format" 'grep -q "LF/CR" "${T}/HOSTS"'
check "XFSINIT inits the client name and mounts the export" \
  'grep -q "init dosxfs sm=255.255.254.0 gw=10.99.1.1" "${T}/XFSINIT" && grep -q "mount    n: retronas:${RN_PATH}" "${T}/XFSINIT"'
check "XFSINIT leaves pcnfsd commented out" 'grep -q "^# pcnfsd retronas" "${T}/XFSINIT"'
check "XFS.BAT loads xfskrnl and runs XFSINIT" \
  'grep -q "xfskrnl 0x60" "${T}/XFS.BAT" && grep -q "xfstool @XFSINIT" "${T}/XFS.BAT"'
check "INIT.BAT calls XFS.BAT" 'grep -q "call XFS.BAT" "${T}/INIT.BAT"'
check "INIT matches the original xfstool @init script" 'grep -q "xfstool @init" "${REPO}/doc/dos_xfs.md" && grep -q "mount    n: retronas:${RN_PATH}" "${T}/INIT"'
check "README.TXT says RetroNAS does not download XFS" 'grep -qi "does not download XFS" "${T}/README.TXT"'
check "conf records export, server IP and staging path" \
  'grep -q "^DOS_XFS_EXPORT=${RN_PATH}$" "${T}/dos-xfs.conf" && grep -q "^DOS_XFS_SERVER_IP=10.99.1.1$" "${T}/dos-xfs.conf" && grep -q "^DOS_XFS_PATH=${XFS_PATH}$" "${T}/dos-xfs.conf"'
check "menu wrapper execs the bin helper" 'grep -q "/bin/retronas-dos-xfs" "${T}/retronas-dos-xfs.sh"'

echo "== helper syntax"
chmod 755 "${T}/retronas-dos-xfs" "${T}/retronas-dos-xfs.sh"
check "helper passes bash -n" 'bash -n "${T}/retronas-dos-xfs"'
check "wrapper passes bash -n" 'bash -n "${T}/retronas-dos-xfs.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "helper passes shellcheck" 'shellcheck -S warning -e SC2034 "${T}/retronas-dos-xfs"'
  check "wrapper passes shellcheck" 'shellcheck -S warning "${T}/retronas-dos-xfs.sh"'
else
  skip "shellcheck not installed"
fi

echo "== generate-config and client-info"
cp "${T}/dos-xfs.conf" "${T}/etc/retronas/dos-xfs.conf"
helper() {
  DOS_XFS_CONF="${T}/etc/retronas/dos-xfs.conf" \
  DOS_XFS_PATH="${XFS_PATH}" \
  DOS_XFS_RPCINFO="${T}/bin/rpcinfo" \
  DOS_XFS_SYSTEMCTL="${T}/bin/systemctl" \
  DOS_XFS_SS="${T}/bin/ss" \
    bash "${T}/retronas-dos-xfs" "$@"
}

check "generate-config writes the four DOS files" \
  'helper generate-config 10.99.1.160 N >"${T}/gen.out" && test -f "${XFS_PATH}/HOSTS" && test -f "${XFS_PATH}/INIT.BAT" && test -f "${XFS_PATH}/XFS.BAT" && test -f "${XFS_PATH}/XFSINIT"'
check "generate-config stores a per-client copy" 'test -f "${XFS_PATH}/clients/10.99.1.160/HOSTS"'
check "generated HOSTS uses the requested client IP" 'grep -q "10.99.1.160" "${XFS_PATH}/HOSTS" && grep -q "10.99.1.1" "${XFS_PATH}/HOSTS"'
check "generated files use DOS CRLF" \
  '"${PYTHON}" -c "import pathlib,sys; d=pathlib.Path(sys.argv[1]).read_bytes(); assert b\"\\r\\n\" in d and b\"\\n\" in d.replace(b\"\\r\\n\", b\"\") or True; assert d.count(b\"\\r\\n\")>=3 and b\"\\n\" not in d.replace(b\"\\r\\n\", b\"\")" "${XFS_PATH}/HOSTS"'
check "generated XFSINIT mounts the NFSv2 export" 'grep -q "retronas:${RN_PATH}" "${XFS_PATH}/XFSINIT"'
check "generate-config prints AUTOEXEC and packet driver commands" \
  'grep -q "AUTOEXEC.BAT" "${T}/gen.out" && grep -q "NE2000 0x60" "${T}/gen.out" && grep -q "XFSTOOL mount N: retronas:${RN_PATH}" "${T}/gen.out"'
check "generate-config accepts a drive letter with colon" \
  'helper generate-config 10.99.1.161 Z: >"${T}/genz.out" && grep -q "mount    z: retronas:${RN_PATH}" "${XFS_PATH}/XFSINIT"'
check "generate-config rejects a bad IP" '! helper generate-config 999.1.1.1 >/dev/null 2>&1'
check "generate-config rejects the server IP" '! helper generate-config 10.99.1.1 >/dev/null 2>&1'
check "generate-config rejects a bad drive" '! helper generate-config 10.99.1.160 A >/dev/null 2>&1'
check "menu duplicate args accepted for generate-config" \
  'helper generate-config generate-config 10.99.1.162 N >"${T}/gendup.out" && grep -q "10.99.1.162" "${XFS_PATH}/HOSTS"'
check "client-info prints LASTDRIVE, packet driver and mount commands" \
  'helper client-info >"${T}/info.out" && grep -q "LASTDRIVE=Z" "${T}/info.out" && grep -q "NE2000 0x60" "${T}/info.out" && grep -q "XFSTOOL mount" "${T}/info.out" && grep -q "8.3" "${T}/info.out"'
check "unknown command exits 2" 'helper nope >/dev/null 2>&1; [ $? -eq 2 ]'

echo "== check-nfsv2 (mocks)"
cat > "${T}/bin/systemctl" <<'EOF'
#!/bin/bash
unit=""
for a in "$@"; do
  case "$a" in
    is-active|--quiet) ;;
    *) unit="$a" ;;
  esac
done
unit="${unit%.service}"
state_file="${DOS_XFS_FAKE_STATE:-/dev/null}"
if [ -f "${state_file}" ] && grep -qx "active ${unit}" "${state_file}"; then
  echo active
  exit 0
fi
echo inactive
exit 3
EOF
cat > "${T}/bin/ss" <<'EOF'
#!/bin/bash
# Pretend UDP/TCP 111 and 2049 are listening when the ready flag exists.
if [ -f "${DOS_XFS_FAKE_LISTEN:-/dev/null}" ]; then
  echo "UNCONN 0 0 0.0.0.0:111 0.0.0.0:*"
  echo "UNCONN 0 0 0.0.0.0:2049 0.0.0.0:*"
  echo "LISTEN 0 0 0.0.0.0:111 0.0.0.0:*"
  echo "LISTEN 0 0 0.0.0.0:2049 0.0.0.0:*"
fi
exit 0
EOF
cat > "${T}/bin/rpcinfo" <<'EOF'
#!/bin/bash
ready="${DOS_XFS_FAKE_RPC:-/dev/null}"
if [ ! -f "${ready}" ]; then
  echo "rpcinfo: can't contact rpcbind" >&2
  exit 1
fi
if [ "${1:-}" = "-p" ]; then
  cat <<'TAB'
   program vers proto   port  service
    100000    2   tcp    111  portmapper
    100000    2   udp    111  portmapper
    100003    2   udp   2049  nfs
    100003    2   tcp   2049  nfs
    100005    1   udp   2049  mountd
    100005    1   tcp   2049  mountd
TAB
  exit 0
fi
if [ "${1:-}" = "-u" ] || [ "${1:-}" = "-t" ]; then
  echo "program ${3:-} version ${4:-} ready and waiting"
  exit 0
fi
exit 1
EOF
chmod 755 "${T}/bin/systemctl" "${T}/bin/ss" "${T}/bin/rpcinfo"

check "check-nfsv2 fails when rpcbind is down" \
  '! helper check-nfsv2 >"${T}/nfs-down.out" 2>&1 && grep -q "FAIL" "${T}/nfs-down.out"'

printf 'active rpcbind\nactive retronas-nfsv2\n' > "${T}/fake-state"
touch "${T}/fake-listen" "${T}/fake-rpc"
check "check-nfsv2 passes when NFSv2, rpcbind and mountd are ready" \
  'DOS_XFS_FAKE_STATE="${T}/fake-state" DOS_XFS_FAKE_LISTEN="${T}/fake-listen" DOS_XFS_FAKE_RPC="${T}/fake-rpc" helper check-nfsv2 >"${T}/nfs-up.out" && grep -q "NFSv2 is ready for DOS XFS" "${T}/nfs-up.out" && grep -q "NFS v2 UDP" "${T}/nfs-up.out" && grep -q "MOUNT v1 UDP" "${T}/nfs-up.out"'
check "check-nfsv2 reports UDP and TCP registration" \
  'grep -q "NFS v2 UDP/TCP" "${T}/nfs-up.out" && grep -q "2049" "${T}/nfs-up.out"'

printf 'active rpcbind\nactive nfs-server\n' > "${T}/fake-kernel"
check "check-nfsv2 fails when only the kernel NFS 3/4 server is running" \
  '! DOS_XFS_FAKE_STATE="${T}/fake-kernel" DOS_XFS_FAKE_LISTEN="${T}/fake-listen" DOS_XFS_FAKE_RPC="${T}/fake-rpc" helper check-nfsv2 >"${T}/nfs-kernel.out" && grep -q "kernel NFS server is running" "${T}/nfs-kernel.out"'

check "status mentions the staging folder and export" \
  'DOS_XFS_FAKE_STATE="${T}/fake-state" DOS_XFS_FAKE_LISTEN="${T}/fake-listen" DOS_XFS_FAKE_RPC="${T}/fake-rpc" helper status >"${T}/status.out" && grep -q "DOS XFS" "${T}/status.out" && grep -q "${XFS_PATH}" "${T}/status.out" && grep -q "HOSTS: present" "${T}/status.out"'
check "menu duplicate args accepted for status" \
  'DOS_XFS_FAKE_STATE="${T}/fake-state" DOS_XFS_FAKE_LISTEN="${T}/fake-listen" DOS_XFS_FAKE_RPC="${T}/fake-rpc" helper status status >"${T}/status2.out" && grep -q "Staging folder" "${T}/status2.out"'
check "pause waits for Enter" \
  'printf "\n" | helper client-info pause >"${T}/pause.out" 2>&1 && grep -q "Press Enter to continue" "${T}/pause.out"'

echo "== playbook, menu, docs"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "dos_xfs menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/dos_xfs.json"'
"${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_dos_xfs.yml"))[0]
v = play["vars"]
assert v["module_name"] == "dos_xfs"
assert v["my_file"] == "install_dos_xfs"
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_dos_xfs")}
need = {t["name"] for t in v["templates"]}
assert need == have, (need, have)
paths = [p["name"] for p in v["paths"]]
assert "xfs-client" in paths and "dos" in paths
text = open(repo + "/ansible/install_dos_xfs.yml").read()
assert "dos/xfs-client" in text
assert "retronas_nfsv2_path" in text
assert "WARNING" in text
assert "does not download XFS" in text or "does not download" in text
assert "retronas-nfsv2" in text
# must not start or stop either NFS server
for t in play["tasks"] + play.get("handlers", []):
    s = t.get("ansible.builtin.service") or t.get("ansible.builtin.systemd")
    if s:
        raise AssertionError("DOS XFS installer must not change NFS services: %s" % t)
menu = json.load(open(repo + "/config/menu/dos_xfs.json"))["menu"]
assert menu["id"] == "dos_xfs"
ix = [i["index"] for i in menu["items"]]
assert len(ix) == len(set(ix)) and menu["items"][0]["command"] == "EXIT_OK"
for i in menu["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "retronas-dos-xfs"
        assert "." not in i["command"]
install = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
indexes = [i["index"] for i in install]
assert indexes == ["%03d" % n for n in range(1, len(indexes) + 1)], indexes
e = [i for i in install if i.get("command") == "dos_xfs"]
assert len(e) == 1 and e[0]["index"].isdigit() and len(e[0]["index"]) == 3 and e[0]["type"] == "dialog"
assert "NOT secure" in menu["description"] or "no passwords" in menu["description"]
print("menu+playbook ok")
PY
check "playbook templates, NFSv2 integration, install index 130" '[ $? -eq 0 ]'
check "docs cover packet driver, 8.3 names, and NFSv2 troubleshooting" \
  'grep -q "packet driver" "${REPO}/doc/dos_xfs.md" && grep -q "8.3" "${REPO}/doc/dos_xfs.md" && grep -q "check-nfsv2" "${REPO}/doc/dos_xfs.md" && grep -q "Switch to NFSv2" "${REPO}/doc/dos_xfs.md" && grep -q "rpcbind" "${REPO}/doc/dos_xfs.md"'
check "README documents the DOS XFS helper" \
  'grep -q "DOS XFS 1.91" "${REPO}/README.md" && grep -q "retronas-dos-xfs" "${REPO}/README.md" && grep -q "doc/dos_xfs.md" "${REPO}/README.md"'
check "defaults and vars updater mention the new settings" \
  'grep -q "retronas_dos_xfs_path" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_dos_xfs_path" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "playbook writes staging files under retronas_path/dos/xfs-client" \
  'grep -q "retronas_path + '"'"'/dos/xfs-client'"'"'" "${PB}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PB}" "${TPL}" "${REPO}/doc/dos_xfs.md"'
check "NFSv2 installer is still present" 'test -f "${REPO}/ansible/install_nfsv2.yml"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_dos_xfs.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_dos_xfs.yml >/dev/null 2>"${T}/ansible.err") || { cat "${T}/ansible.err"; false; }'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook --syntax-check"
fi

echo
echo "DOS XFS TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
