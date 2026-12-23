#!/bin/bash
#
# Tests for the NFSv2 userspace server module: renders the templates into a temp directory and checks the playbook,
# the menus, the systemd unit, the rpcbind helper (against a mock rpcbind and NFS server) and the switch script
# (against a mock systemctl). No root and no NFS server needed, nothing outside the temp directory is touched.
#
# Needs python3 with jinja2 and pyyaml (they come with ansible). Used when found: shellcheck, systemd-analyze,
# ansible-playbook.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook scripts/maint/tests/test-nfsv2.sh
#
# Live test, needs root and a kernel with the NFSv2 client (Debian 12 and 13 have it): mounts a running server with
# version 2 over TCP and reads and writes in a new sub folder of the export, which is removed again.
#
#   NFSV2_LIVE=1 scripts/maint/tests/test-nfsv2.sh                                     server on this machine
#   NFSV2_LIVE=1 NFSV2_HOST=192.168.1.5 NFSV2_EXPORT=/data/retronas scripts/maint/tests/test-nfsv2.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_nfsv2"
PB="${REPO}/ansible/install_nfsv2.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
MNT=""
cleanup() {
  if [ -n "${MNT}" ] && mountpoint -q "${MNT}"; then
    [ -n "${LIVE_DIR:-}" ] && rm -rf "${LIVE_DIR}"
    umount "${MNT}"
  fi
  rm -rf --one-file-system "${T}"
}
trap cleanup EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

# render template dest [json with extra vars]
render() {
  "${PYTHON}" - "${PB}" "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2, yaml
pb, src, dest, extra = sys.argv[1:5]
pv = yaml.safe_load(open(pb))[0]["vars"]
v = dict(retronas_root="/opt/retronas", retronas_user="retronas", retronas_group="retronas",
         nfsv2_repo=pv["nfsv2_repo"], nfsv2_commit=pv["nfsv2_commit"], nfsv2_go_version=pv["nfsv2_go_version"],
         nfsv2_go_archives=pv["nfsv2_go_archives"], nfsv2_arch={"stdout": "arm64"},
         nfsv2_prefix="/opt/retronas/bin/nfsv2", nfsv2_path="/data/retronas", nfsv2_readonly=False,
         nfsv2_clients=["10.0.0.0/8", "192.168.0.0/16"], nfsv2_uid=1000, nfsv2_gid=1001)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = lambda x: str(x).lower() in ("true", "yes", "1")
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== render"
for F in install_nfsv2.sh nfsv2-switch.sh nfsv2-rpcbind.py retronas-nfsv2.service retronas-nfsv2.conf
do
  check "${F} renders" 'render "${TPL}/${F}.j2" "${T}/${F}"'
done
check "read only unit renders" 'render "${TPL}/retronas-nfsv2.service.j2" "${T}/ro.service" "{\"nfsv2_readonly\": true}"'

echo "== scripts"
for F in install_nfsv2.sh nfsv2-switch.sh
do
  check "${F} passes bash -n" 'bash -n "${T}/${F}"'
  if command -v shellcheck >/dev/null 2>&1
  then
    check "${F} passes shellcheck" 'shellcheck -S warning "${T}/${F}"'
  else
    skip "shellcheck not installed (${F})"
  fi
done
check "build script checks the Go download before unpacking it" \
  '[ "$(grep -n "sha256sum -c" "${T}/install_nfsv2.sh" | cut -d: -f1)" -lt "$(grep -n "tar -xzf" "${T}/install_nfsv2.sh" | cut -d: -f1)" ]'
check "build script picks the Go archive of the architecture" 'grep -q "^GO_ARCH=\"arm64\"$" "${T}/install_nfsv2.sh"'
check "build script verifies the commit" 'grep -q "rev-parse HEAD" "${T}/install_nfsv2.sh"'

echo "== systemd"
U="${T}/retronas-nfsv2.service"
check "runs as the RetroNAS user without capabilities" 'grep -q "^User=retronas$" "${U}" && grep -q "^CapabilityBoundingSet=$" "${U}" && grep -q "^NoNewPrivileges=true$" "${U}"'
check "serves UDP and TCP, port 2049, no own port mapper" 'grep -q "^ExecStart=.*-udp -listen 0.0.0.0:2049 -portmap \"\"" "${U}"'
check "maps all clients to the RetroNAS user, limits the networks" 'grep -q "/data/retronas=/data/retronas,squash=all,anon=1000:1001,clients=10.0.0.0/8+192.168.0.0/16$" "${U}"'
check "read only option" 'grep -q "^ExecStart=.*,ro$" "${T}/ro.service"'
check "can only write to the exported folder" 'grep -q "^ProtectSystem=strict$" "${U}" && grep -q "^ReadWritePaths=/data/retronas$" "${U}"'
check "waits for the kernel server to stop" 'grep -q "^After=.*nfs-server.service nfs-mountd.service" "${U}"'
check "kernel NFS server wins: Conflicts= is in its drop-in only" 'grep -q "^Conflicts=retronas-nfsv2.service$" "${T}/retronas-nfsv2.conf" && ! grep -q "^Conflicts=" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  sed -e 's#^\(Exec[A-Za-z]*=-\{0,1\}\)[^ ]*#\1/bin/true#' -e "s#^\(User\|Group\)=.*#\1=root#" -e "/^Requires=/d" "${U}" > "${T}/verify-nfsv2.service"
  check "systemd-analyze finds no unknown settings" '! systemd-analyze verify "${T}/verify-nfsv2.service" 2>&1 | grep "verify-nfsv2.service:.*\(Unknown\|Failed\|Invalid\)"'
else
  skip "systemd-analyze not found"
fi

echo "== rpcbind helper (mock rpcbind and NFS server)"
cat > "${T}/mock.py" <<'PY'
import importlib.util, os, socket, struct, sys, threading
spec = importlib.util.spec_from_file_location("helper", sys.argv[1])
h = importlib.util.module_from_spec(spec)
spec.loader.exec_module(h)
calls, refuse = [], set()

def serve(listener, answer):
    while True:
        c, _ = listener.accept()
        try:
            while True:
                n = struct.unpack(">I", h.read(c, 4))[0] & 0x7FFFFFFF
                m = h.read(c, n)
                xid, kind, rpc, prog, vers, proc = struct.unpack(">6I", m[:24])
                assert (kind, rpc) == (0, 2)
                body = struct.pack(">6I", xid, 1, 0, 0, 0, 0) + answer(prog, vers, proc, m[40:])
                c.sendall(struct.pack(">I", 0x80000000 | len(body)) + body)
        except OSError:
            c.close()

def rpcbind(prog, vers, proc, args):
    assert (prog, vers) == (100000, 2)
    a = (proc,) + struct.unpack(">4I", args)
    calls.append(a)
    return struct.pack(">I", a not in refuse)

nulls = []
def nfs(prog, vers, proc, args):
    nulls.append((prog, vers, proc))
    return b""

h.RPCBIND = os.path.join(sys.argv[2], "rpcbind.sock")
u = socket.socket(socket.AF_UNIX); u.bind(h.RPCBIND); u.listen()
t = socket.create_server(("127.0.0.1", 0)); h.PORT = t.getsockname()[1]
for s, f in ((u, rpcbind), (t, nfs)):
    threading.Thread(target=serve, args=(s, f), daemon=True).start()

unset = [(2, 100003, 2, 0, 0), (2, 100005, 1, 0, 0)]
sets = [(1, 100003, 2, 6, h.PORT), (1, 100003, 2, 17, h.PORT), (1, 100005, 1, 6, h.PORT), (1, 100005, 1, 17, h.PORT)]
sys.argv = ["x", "set"]; h.main()
assert nulls == [(100003, 2, 0), (100005, 1, 0)], nulls
assert calls == unset + sets, calls
calls.clear(); sys.argv = ["x", "unset"]; h.main()
assert calls == unset, calls
refuse.add(sets[2])
sys.argv = ["x", "set"]
try:
    h.main()
except SystemExit as e:
    assert "MOUNT" in str(e), e
else:
    raise AssertionError("a refused registration must fail")
PY
check "registers NFS 2 and MOUNT 1 for tcp and udp, removes them, reports a refusal" '"${PYTHON}" "${T}/mock.py" "${T}/nfsv2-rpcbind.py" "${T}"'

echo "== switch script (mock systemctl)"
mkdir -p "${T}/bin" "${T}/st"
cat > "${T}/bin/systemctl" <<'MOCK'
#!/bin/bash
# state: files <unit>.exists .enabled .active in $ST, start fails when <unit>.broken exists
NOW=""; QUIET=""; A=()
for X in "$@"; do case "$X" in --now) NOW=1 ;; --quiet) QUIET=1 ;; *) A+=("$X") ;; esac; done
V="${A[0]}"; U="${ST}/${A[1]}"
start() { [ -e "${U}.broken" ] && return 1; touch "${U}.active"; }
say() { [ -n "${QUIET}" ] || echo "$1"; }
[ -e "${U}.exists" ] || exit 1
case "${V}" in
  cat) ;;
  is-active)  if [ -e "${U}.active" ]; then say active; else say inactive; exit 3; fi ;;
  is-enabled) if [ -e "${U}.enabled" ]; then say enabled; else say disabled; exit 1; fi ;;
  enable)  touch "${U}.enabled"; [ -z "${NOW}" ] || start ;;
  disable) rm -f "${U}.enabled"; [ -z "${NOW}" ] || rm -f "${U}.active" ;;
  start|restart) start ;;
  *) exit 9 ;;
esac
MOCK
printf '#!/bin/bash\n' > "${T}/bin/rpcinfo"
chmod +x "${T}/bin/systemctl" "${T}/bin/rpcinfo"
K=nfs-server.service; N=retronas-nfsv2.service
switch() { ST="${T}/st" PATH="${T}/bin:${PATH}" bash "${T}/nfsv2-switch.sh" "$@" </dev/null >"${T}/switch.out" 2>&1; }
units() { (cd "${T}/st" && find . -name '*.enabled' -o -name '*.active' | sort | tr -d '\n'); }
reset() { rm -f "${T}/st/"*; for X in "$@"; do touch "${T}/st/${X}"; done; }
ON_N="./${N}.active./${N}.enabled"; ON_K="./${K}.active./${K}.enabled"

reset ${K}.exists ${N}.exists ${K}.enabled ${K}.active
check "status changes nothing" 'switch status && [ "$(units)" = "${ON_K}" ]'
check "nfsv2: kernel server off, NFSv2 on, with a warning" 'switch nfsv2 && [ "$(units)" = "${ON_N}" ] && grep -q WARNING "${T}/switch.out"'
check "kernel: NFSv2 off, kernel server on" 'switch kernel && [ "$(units)" = "${ON_K}" ]'
check "works from the menu, script_runner.sh passes the argument twice" \
  'switch nfsv2 nfsv2 && [ "$(units)" = "${ON_N}" ] && switch kernel kernel && [ "$(units)" = "${ON_K}" ]'
touch "${T}/st/${N}.broken"
check "nfsv2 does not start: the kernel server is put back" '! switch nfsv2 && [ "$(units)" = "${ON_K}" ]'
reset ${N}.exists
check "works without the kernel server" 'switch nfsv2 && [ "$(units)" = "${ON_N}" ] && switch kernel && [ -z "$(units)" ]'
check "refuses unknown arguments" '! switch && ! switch bogus'

echo "== playbook, menu, files"
cat > "${T}/files.py" <<'PY'
import json, os, re, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_nfsv2.yml"))[0]
v = play["vars"]
assert re.fullmatch("[0-9a-f]{40}", v["nfsv2_commit"])
assert {"amd64", "arm64", "armhf"} <= set(v["nfsv2_go_archives"])
assert all(re.fullmatch("[0-9a-f]{64}", a["sha256"]) for a in v["nfsv2_go_archives"].values())
have = {f[:-3] for f in os.listdir(repo + "/ansible/templates/install_nfsv2")}
name = lambda t: t["name"].replace("{{ my_file }}", v["my_file"]).replace("{{ service_name }}", v["service_name"])
assert {name(t) for t in v["templates"]} == have, have
assert all(r["zone"] == "retro" for r in v["firewalld_rules"]), "NFSv2 is for the retro zone only"
rules = {r["service"] for r in v["firewalld_rules"]}
assert rules == {"nfs3", "rpc-bind"}
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "nfsv2"]
assert len(z) == 1 and {r["service"] for r in z[0]["rules"]} == rules and {r["zone"] for r in z[0]["rules"]} == {"retro"}
assert any("WARNING" in str(t.get("ansible.builtin.debug", "")) for t in play["tasks"]), "no warning"
for t in play["tasks"] + play["handlers"]:
    s = t.get("ansible.builtin.service")
    if s:
        assert s["name"] == "{{ service_name }}", "must not touch the kernel NFS service"
        assert "nfsv2_kernel_in_use" in t["when"], t
PY
check "playbook: pins, templates, firewall rules, warning, kernel NFS left alone" '"${PYTHON}" "${T}/files.py" "${REPO}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_nfsv2.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
cat > "${T}/menu.py" <<'PY'
import json, os, sys
repo = sys.argv[1]
menu = lambda n: json.load(open("%s/config/menu/%s.json" % (repo, n)))["menu"]
e = [i for i in menu("install")["items"] if i["command"] == "nfs"]
assert len(e) == 1 and e[0]["type"] == "dialog"
for n in ("nfs", "nfsv2"):
    m = menu(n)
    ix = [i["index"] for i in m["items"]]
    assert m["id"] == n and len(ix) == len(set(ix)) and m["items"][0]["command"] == "EXIT_OK"
    for i in m["items"]:
        assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
        if i["type"] == "install":
            assert os.path.exists("%s/ansible/install_%s.yml" % (repo, i["command"])), i
        if i["type"] == "script":
            assert i["command"] == "nfsv2-switch" and i["args"] in ("nfsv2", "kernel", "status"), i
        if i["type"].startswith("service_"):
            assert i["command"] == "retronas-nfsv2", i
installs = lambda n: [i["command"] for i in menu(n)["items"] if i["type"] == "install"]
assert installs("nfs") == ["nfs"] and installs("nfsv2") == ["nfsv2"]
assert [i for i in menu("nfs")["items"] if i["type"] == "dialog" and i["command"] == "nfsv2"]
assert "NOT secure" in menu("nfsv2")["description"]
PY
check "menus: install > nfs > NFSv2, kernel NFS installer still there, warning" '"${PYTHON}" "${T}/menu.py" "${REPO}"'
check "README warns about NFSv2" 'grep -q "WARNING: NFSv2 is a legacy protocol and it is not secure" "${REPO}/README.md"'

echo "== live NFSv2 mount (optional, NFSV2_LIVE=1)"
if [ "${NFSV2_LIVE:-0}" != "1" ]
then
  skip "NFSV2_LIVE not set"
elif [ "$(id -u)" -ne 0 ] || ! modprobe nfsv2 2>/dev/null
then
  fail "the live test needs root and a kernel with the NFSv2 client"
else
  H="${NFSV2_HOST:-127.0.0.1}"; E="${NFSV2_EXPORT:-/data/retronas}"
  MNT="${T}/mnt"; mkdir "${MNT}"
  # -i: the mount.nfs helper of Debian 13 refuses version 2, the kernel does not. The port numbers come from rpcbind.
  port() { rpcinfo -p "${H}" | awk -v p="$1" -v v="$2" '$1 == p && $2 == v && $3 == "tcp" { print $4; exit }'; }
  NP="$(port 100003 2)"; MP="$(port 100005 1)"
  check "rpcbind knows NFS 2 and MOUNT 1 (tcp)" '[ -n "${NP}" ] && [ -n "${MP}" ]'
  check "NFS 2 and MOUNT 1 answer over UDP" 'rpcinfo -u "${H}" 100003 2 >/dev/null && rpcinfo -u "${H}" 100005 1 >/dev/null'
  O="vers=2,proto=tcp,mountproto=tcp,mountvers=1,port=${NP},mountport=${MP},nolock,soft,actimeo=0,addr=${H},mountaddr=${H}"
  if mount -i -t nfs -o "${O}" "${H}:${E}" "${MNT}"
  then
    ok "mount ${H}:${E}"
    check "the kernel says it is version 2" 'grep -q " ${MNT} nfs .*vers=2," /proc/mounts'
    D="${MNT}/.nfsv2-test-$$"; LIVE_DIR="${D}"
    check "mkdir" 'mkdir "${D}"'
    head -c 20000000 /dev/urandom > "${T}/data"
    check "write 20 MB" 'cp "${T}/data" "${D}/data" && sync -f "${D}/data"'
    echo 3 > /proc/sys/vm/drop_caches
    check "read it back from the server, identical" 'cmp "${T}/data" "${D}/data"'
    check "append" 'echo one > "${D}/a" && echo two >> "${D}/a" && [ "$(cat "${D}/a")" = "$(printf "one\ntwo")" ]'
    check "rename, chmod, truncate" 'mv "${D}/a" "${D}/b" && chmod 600 "${D}/b" && [ "$(stat -c %a "${D}/b")" = 600 ] && truncate -s 3 "${D}/b" && [ "$(cat "${D}/b")" = one ]'
    check "symlink and hard link" 'ln -s b "${D}/s" && [ "$(cat "${D}/s")" = one ] && ln "${D}/b" "${D}/h" && [ "$(stat -c %h "${D}/h")" = 2 ]'
    check "500 files in one folder are all listed once" 'mkdir "${D}/many" && (cd "${D}/many" && touch $(seq -f "a-rather-long-file-name-%04g.rom" 500)) && [ "$(ls "${D}/many" | wc -l)" = 500 ] && [ "$(ls "${D}/many" | sort -u | wc -l)" = 500 ]'
    check "df works" 'df "${MNT}" >/dev/null'
    check "delete" 'rm -r "${D}" && [ ! -e "${D}" ]'
    LIVE_DIR=""
    check "umount" 'umount "${MNT}"'
  else
    fail "mount ${H}:${E} with ${O}"
  fi
fi

echo
echo "NFSV2 TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
