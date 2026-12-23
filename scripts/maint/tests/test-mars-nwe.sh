#!/bin/bash
#
# Test of the MARS_NWE module: renders the templates in a temporary directory with sample values and checks
# nwserv.conf, the systemd unit, the DKMS config, the build script, the menu JSON and the playbook syntax.
#
# Optional, set these to also run the heavy checks:
#   MARS_NWE_SRC=/path/to/mars-nwe   build the source with the module's fixes and check the binaries
#                                     (CMAKE_EXTRA_ARGS="..." adds cmake options, for example on a box without g++)
#   IPX_SRC=/path/to/pasis-ipx KERNEL_DIR=/usr/src/linux-headers-$(uname -r)
#                                     build the IPX module (and run it through "dkms build" if DKMS_BIN is set)
#
#   PYTHON=/workspace/rnvenv/bin/python ANSIBLE_PLAYBOOK=/workspace/rnvenv/bin/ansible-playbook \
#     scripts/maint/tests/test-mars-nwe.sh
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_mars_nwe"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

render() {
  # render SRC DEST [extra python dict entries]
  "${PYTHON}" - "$1" "$2" "${3:-}" <<'PY2'
import sys, json, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_path="/data/retronas", retronas_user="retronas", retronas_group="retronas", retronas_root="/opt/retronas",
    ipx_dkms_version="0~git2aa8748",
    mars_nwe_src="/opt/retronas/src/mars-nwe", mars_nwe_prefix="/opt/retronas/bin/mars_nwe",
    mars_nwe_sys_path="/var/mars_nwe/SYS", mars_nwe_commit="080bfb34b8fe5a6404479114002bb93d63f86b0b",
    mars_nwe_interface="eth0", mars_nwe_server_name="RETRONAS", mars_nwe_internal_net="auto",
    mars_nwe_frames=[{"frame": "802.2", "net": "0x00008022"}, {"frame": "802.3", "net": "0x00008023"}],
    mars_nwe_user="GUEST", mars_nwe_password="", mars_nwe_supervisor_password="",
    mars_nwe_server_version=2, mars_nwe_flags="0x40",
    mars_nwe_volumes=[{"name": "DOS", "path": "/data/retronas/dos", "flags": "kiO", "dirmode": "775", "filemode": "664"}],
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY2
}

echo "== render"
check "nwserv.conf renders"        'render "${TPL}/nwserv.conf.j2" "${T}/nwserv.conf"'
check "service unit renders"       'render "${TPL}/mars-nwe.service.j2" "${T}/mars-nwe.service"'
check "dkms.conf renders"          'render "${TPL}/dkms.conf.j2" "${T}/dkms.conf"'
check "build script renders"       'render "${TPL}/install_mars_nwe.sh.j2" "${T}/install_mars_nwe.sh"'
check "status script renders"      'render "${TPL}/mars-nwe-status.sh.j2" "${T}/mars-nwe-status.sh"'
check "login script renders"       'render "${TPL}/netlog.dat.j2" "${T}/netlog.dat"'
check "nwserv.conf with passwords" 'render "${TPL}/nwserv.conf.j2" "${T}/nwserv-pw.conf" "{\"mars_nwe_password\": \"retro1\", \"mars_nwe_supervisor_password\": \"adm1n\"}"'

echo "== nwserv.conf (defaults)"
C="${T}/nwserv.conf"
# only the active lines (no comments, no blank lines)
grep -vE '^\s*(#|$)' "${C}" > "${T}/active.conf"
check "SYS volume is first"          'grep -qE "^1 +SYS +/var/mars_nwe/SYS/ +kt +711 600$" "${T}/active.conf" && [ "$(head -1 "${T}/active.conf" | cut -c1-5)" = "1   S" ]'
check "DOS volume on the RetroNAS dos folder" 'grep -qE "^1 +DOS +/data/retronas/dos/ +kiO +775 664$" "${T}/active.conf"'
check "DOS volume has no 'o' flag"   '! grep -E "^1 +DOS " "${T}/active.conf" | grep -qE " [a-zA-Z]*o[a-zA-Z]* "'
check "server name"                  'grep -qE "^2 +RETRONAS$" "${T}/active.conf"'
check "internal net"                 'grep -qE "^3 +auto +1$" "${T}/active.conf"'
check "802.2 interface line"         'grep -qE "^4 +0x00008022 +eth0 +802.2 +1$" "${T}/active.conf"'
check "802.3 interface line"         'grep -qE "^4 +0x00008023 +eth0 +802.3 +1$" "${T}/active.conf"'
check "net numbers are unique"       '[ "$(grep -E "^4 " "${T}/active.conf" | awk "{print \$2}" | sort -u | wc -l)" = "$(grep -cE "^4 " "${T}/active.conf")" ]'
check "supervisor disabled (no pw)"  'grep -qE "^12 +SUPERVISOR +retronas$" "${T}/active.conf"'
check "GUEST maps to retronas, no pw" 'grep -qE "^13 +GUEST +retronas +- +0x1$" "${T}/active.conf"'
check "version spoof 3.12"           'grep -qE "^6 +2 +0x0$" "${T}/active.conf"'
check "daemonize + syslog"           'grep -qE "^200 +1$" "${T}/active.conf" && grep -qE "^201 +syslog$" "${T}/active.conf"'
check "work folders set"             'for n in 40 41 42 45 46 47; do grep -qE "^$n +/var/" "${T}/active.conf" || exit 1; done'
check "every section number is a number" '! grep -vE "^[0-9]+ " "${T}/active.conf"'
check "no password in default file"  '! grep -q "retro1\|adm1n" "${C}"'

echo "== nwserv.conf (with passwords)"
grep -vE '^\s*(#|$)' "${T}/nwserv-pw.conf" > "${T}/active-pw.conf"
check "supervisor password"          'grep -qE "^12 +SUPERVISOR +retronas +adm1n$" "${T}/active-pw.conf"'
check "user password"                'grep -qE "^13 +GUEST +retronas +retro1 +0x1$" "${T}/active-pw.conf"'

echo "== login script"
check "maps SYS:PUBLIC and DOS"      'grep -q "^MAP INS S1:=SYS:PUBLIC$" "${T}/netlog.dat" && grep -q "^MAP ROOT R:=DOS:$" "${T}/netlog.dat"'

echo "== systemd unit"
U="${T}/mars-nwe.service"
check "forking + pid file"           'grep -q "^Type=forking$" "${U}" && grep -q "^PIDFile=/run/mars_nwe/nwserv.pid$" "${U}" && grep -q "^RuntimeDirectory=mars_nwe$" "${U}"'
check "loads ipx first"              'grep -q "^ExecStartPre=/sbin/modprobe ipx$" "${U}"'
check "starts nwserv from the prefix" 'grep -q "^ExecStart=/opt/retronas/bin/mars_nwe/sbin/nwserv$" "${U}"'
check "stop is bounded"              'grep -q "^TimeoutStopSec=" "${U}" && grep -q "^KillMode=mixed$" "${U}"'
check "waits for the RetroNAS path"  'grep -q "^RequiresMountsFor=/data/retronas$" "${U}"'
check "enabled for multi-user"       'grep -q "^WantedBy=multi-user.target$" "${U}"'
if command -v systemd-analyze >/dev/null 2>&1
then
  mkdir -p "${T}/bin" && printf '#!/bin/sh\nexit 0\n' > "${T}/bin/modprobe"
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== dkms.conf"
D="${T}/dkms.conf"
check "bash can source it"           'bash -n "${D}"'
check "package + version"            'grep -q "^PACKAGE_NAME=\"ipx\"$" "${D}" && grep -q "^PACKAGE_VERSION=\"0~git2aa8748\"$" "${D}"'
check "calls kbuild, not a bare make" 'grep -q "^MAKE\[0\]=\"make -C \${kernel_source_dir} M=" "${D}"'
check "builds ipx.ko, rebuilt on new kernels" 'grep -q "^BUILT_MODULE_NAME\[0\]=\"ipx\"$" "${D}" && grep -q "^AUTOINSTALL=\"yes\"$" "${D}"'

echo "== build script"
S="${T}/install_mars_nwe.sh"
check "passes bash -n"               'bash -n "${S}"'
check "status script passes bash -n" 'bash -n "${T}/mars-nwe-status.sh"'
check "uses the pinned commit stamp" 'grep -q "\.built-080bfb34b8fe5a6404479114002bb93d63f86b0b" "${S}"'
check "keeps nwserv.conf across rebuilds" 'grep -q "KEEPDIR}/nwserv.conf" "${S}"'
# the uint32 fix, run on the original line
printf '#include <stdint.h>\ntypedef unsigned char       uint8;\ntypedef unsigned long  int uint32;\n/* typedef unsigned int uint32; */\n' > "${T}/emutli.h"
SEDEXPR="$(grep -m1 "sed -i 's/^typedef unsigned long" "${S}" | sed -E "s/^sed -i '(.*)' include.*$/\1/")"
check "uint32 fix found in script"   '[ -n "${SEDEXPR}" ]'
sed -i "${SEDEXPR}" "${T}/emutli.h"
check "uint32 fix makes it 4 bytes"  'grep -q "^typedef unsigned int uint32;$" "${T}/emutli.h" && ! grep -q "^typedef unsigned long" "${T}/emutli.h"'
cp "${T}/emutli.h" "${T}/emutli.h.once"; sed -i "${SEDEXPR}" "${T}/emutli.h"
check "uint32 fix is repeatable"     'cmp -s "${T}/emutli.h" "${T}/emutli.h.once"'
# the SIGQUIT SA_RESTART fixes for graceful shutdown
printf '  signal(SIGQUIT,  sig_quit);\n' > "${T}/ncpserv.c"
printf '  signal(SIGQUIT,  sig_handler);\n' > "${T}/nwbind.c"
NCPSED="$(grep -m1 "sed -i 's/signal(SIGQUIT, \*sig_quit);" "${S}" | sed -E "s/^sed -i '(.*)' src.*$/\1/")"
NWBSED="$(grep -m1 "sed -i 's/signal(SIGQUIT, \*sig_handler);" "${S}" | sed -E "s/^sed -i '(.*)' src.*$/\1/")"
check "SIGQUIT fixes found in script" '[ -n "${NCPSED}" ] && [ -n "${NWBSED}" ]'
sed -i "${NCPSED}" "${T}/ncpserv.c" && sed -i "${NWBSED}" "${T}/nwbind.c"
check "SIGQUIT fixes use sigaction"  'grep -q "sigaction(SIGQUIT" "${T}/ncpserv.c" && grep -q "sigaction(SIGQUIT" "${T}/nwbind.c" && ! grep -q "signal(SIGQUIT" "${T}/ncpserv.c" "${T}/nwbind.c"'
cp "${T}/ncpserv.c" "${T}/ncpserv.c.once"; sed -i "${NCPSED}" "${T}/ncpserv.c"
cp "${T}/nwbind.c" "${T}/nwbind.c.once"; sed -i "${NWBSED}" "${T}/nwbind.c"
check "SIGQUIT fixes are repeatable" 'cmp -s "${T}/ncpserv.c" "${T}/ncpserv.c.once" && cmp -s "${T}/nwbind.c" "${T}/nwbind.c.once"'
# the SIGTERM fix for a stop while nwserv is still starting
printf '  if (!mode) {\n    signal(SIGTERM,  SIG_IGN);\n    signal(SIGQUIT,  SIG_IGN);\n  } else {\n    signal(SIGTERM,  sig_quit);\n  }\n' > "${T}/nwserv.c"
NWSSED="$(grep -m1 "sed -i 's/signal(SIGTERM, \*SIG_IGN);" "${S}" | sed -E "s/^sed -i '(.*)' src.*$/\1/")"
check "SIGTERM fix found in script"  '[ -n "${NWSSED}" ]'
sed -i "${NWSSED}" "${T}/nwserv.c"
check "SIGTERM is not ignored during startup" '[ "$(grep -c "signal(SIGTERM,  sig_quit);" "${T}/nwserv.c")" = "2" ] && grep -q "signal(SIGQUIT,  SIG_IGN);" "${T}/nwserv.c"'
cp "${T}/nwserv.c" "${T}/nwserv.c.once"; sed -i "${NWSSED}" "${T}/nwserv.c"
check "SIGTERM fix is repeatable"    'cmp -s "${T}/nwserv.c" "${T}/nwserv.c.once"'
t_stamp() {
  local a b
  a="$(grep -oE '[.]built-[{][{] mars_nwe_commit [}][}]-[0-9]+' "${REPO}/ansible/install_mars_nwe.yml")"
  b="$(grep -oE '[.]built-[{][{] mars_nwe_commit [}][}]-[0-9]+' "${TPL}/install_mars_nwe.sh.j2")"
  [ -n "${a}" ] && [ "${a}" = "${b}" ] && [ "${a##*-}" -ge 3 ]
}
check "playbook and build script use the same build stamp" t_stamp

t_templates_exist() {
  "${PYTHON}" - "${REPO}" <<'PY3'
import re, sys, os
repo = sys.argv[1]
pb = open(repo + "/ansible/install_mars_nwe.yml").read()
names = re.findall(r'templates/{{ my_file }}/([^"]+)"', pb)
names += [m + ".j2" for m in re.findall(r'name: "([^"{]+[.](?:sh|service))"', pb)]
names += ["nwserv.conf.j2", "dkms.conf.j2"]
missing = [n for n in set(names) if not os.path.exists(repo + "/ansible/templates/install_mars_nwe/" + n)]
if missing:
    print("missing:", missing)
sys.exit(1 if missing else 0)
PY3
}

t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY4'
import json, sys, os
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
e = [i for i in items if i["id"] == "mars-nwe"]
assert len(e) == 1 and e[0]["type"] == "dialog" and e[0]["command"] == "mars-nwe", e
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
# entries added at the end (index 101 and up) keep their place until the menu is sorted again
titles = [i["title"].lower() for i in items[1:100]]
assert titles == sorted(titles), "menu is not sorted"
sub = json.load(open(repo + "/config/menu/mars-nwe.json"))["menu"]
assert sub["id"] == "mars-nwe"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "mars_nwe"
assert os.path.exists(repo + "/ansible/install_%s.yml" % inst[0]["command"])
PY4
}

echo "== playbook, menu, files"
check "playbook is valid YAML"       '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/install_mars_nwe.yml"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]
then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_mars_nwe.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi
check "every template the playbook names exists" t_templates_exist
check "install menu entry, index order and sub menu" t_menu
check "service name in the menu matches the unit" 'grep -c "\"command\": \"mars-nwe\"" "${REPO}/config/menu/mars-nwe.json" | grep -q "^3$"'
check "scripts the menu runs exist as templates" 'grep -q "mars-nwe-status.sh" "${REPO}/ansible/install_mars_nwe.yml" && [ -f "${TPL}/mars-nwe-status.sh.j2" ]'
check "no secrets in the module files" '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${REPO}/ansible/install_mars_nwe.yml" "${TPL}"'
check "playbook refuses containers"  'grep -q "docker" "${REPO}/ansible/install_mars_nwe.yml"'
check "pins both sources to a commit" 'grep -qE "mars_nwe_commit: \"[0-9a-f]{40}\"" "${REPO}/ansible/install_mars_nwe.yml" && grep -qE "ipx_commit: \"[0-9a-f]{40}\"" "${REPO}/ansible/install_mars_nwe.yml"'
t_git_clone_task() {
  "${PYTHON}" - "${REPO}/ansible/install_mars_nwe.yml" <<'PY5'
import sys, yaml
tasks = yaml.safe_load(open(sys.argv[1]))[0]["tasks"]
git_idx = next(
    i for i, t in enumerate(tasks)
    if "ansible.builtin.git" in t and t["ansible.builtin.git"].get("repo") == "{{ mars_nwe_repo }}"
)
git_task = tasks[git_idx]["ansible.builtin.git"]
assert git_task.get("recursive") is False, f"expected recursive: false, got {git_task}"
cleanup = [
    t for t in tasks[:git_idx]
    if "ansible.builtin.file" in t
    and t["ansible.builtin.file"].get("path") == "{{ mars_nwe_src }}"
    and t["ansible.builtin.file"].get("state") == "absent"
]
assert cleanup, "missing cleanup task for incomplete mars_nwe_src before git clone"
PY5
}
check "mars-nwe git clone disables submodules and recovers incomplete dir" t_git_clone_task

# Runs the playbook's own check, cleanup and clone tasks on a source folder inside another git checkout, the way
# /opt/retronas/src/mars-nwe is inside /opt/retronas. A local repository stands in for the mars-nwe one.
t_src_run() {
  "${ANSIBLE_PLAYBOOK}" -i localhost, -c local "${T}/src-tasks.yml" -e "mars_nwe_src=$1" >"${T}/src.log" 2>&1 || { tail -20 "${T}/src.log"; return 1; }
  [ "$(git -C "$1" rev-parse --show-toplevel)" = "$(cd "$1" && pwd -P)" ] &&
    [ "$(git -C "$1" rev-parse HEAD)" = "${SRC_COMMIT}" ] && [ -f "$1/CMakeLists.txt" ]
}
t_src_setup() {
  local g="git -c user.name=test -c user.email=test@example.invalid -c init.defaultBranch=main"
  $g init -q "${T}/upstream" && touch "${T}/upstream/CMakeLists.txt" && git -C "${T}/upstream" add . &&
    $g -C "${T}/upstream" commit -q -m one || return 1
  SRC_COMMIT="$(git -C "${T}/upstream" rev-parse HEAD)"
  $g init -q "${T}/root" && $g -C "${T}/root" commit -q --allow-empty -m parent && mkdir "${T}/root/src" || return 1
  "${PYTHON}" - "${REPO}/ansible/install_mars_nwe.yml" "${T}/src-tasks.yml" "${T}/upstream" "${SRC_COMMIT}" <<'PY6'
import sys, yaml
src, dest, repo, commit = sys.argv[1:5]
tasks = yaml.safe_load(open(src))[0]["tasks"]
clone = next(i for i, t in enumerate(tasks) if t.get("ansible.builtin.git", {}).get("repo") == "{{ mars_nwe_repo }}")
first = next(i for i, t in enumerate(tasks) if t.get("register") == "mars_nwe_git_check")
play = dict(hosts="localhost", gather_facts=False, tasks=tasks[first:clone + 1],
            vars=dict(my_name="mars-nwe", mars_nwe_repo=repo, mars_nwe_commit=commit))
yaml.safe_dump([play], open(dest, "w"), sort_keys=False)
PY6
}
t_src_missing()  { t_src_run "${T}/root/src/missing"; }
t_src_leftover() { local d="${T}/root/src/leftover"; mkdir -p "${d}/dosutils" && touch "${d}/junk" && t_src_run "${d}" && [ ! -e "${d}/junk" ]; }
t_src_broken()   { local d="${T}/root/src/broken"; mkdir -p "${d}/.git/objects" && touch "${d}/junk" && t_src_run "${d}" && [ ! -e "${d}/junk" ]; }
t_src_nocommit() { local d="${T}/root/src/nocommit"; git init -q "${d}" && touch "${d}/junk" && t_src_run "${d}" && [ ! -e "${d}/junk" ]; }
t_src_valid()    { local d="${T}/root/src/valid"; git clone -q "${T}/upstream" "${d}" && touch "${d}/keep" "${d}/.git/keep" && t_src_run "${d}" && [ -e "${d}/keep" ] && [ -e "${d}/.git/keep" ]; }
t_src_symlink()  { ln -s "${T}/root" "${T}/link" && t_src_run "${T}/link/src/valid" && [ -e "${T}/root/src/valid/.git/keep" ]; }
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 && command -v git >/dev/null 2>&1
then
  check "source folder tests set up"                         t_src_setup
  check "source: missing folder is cloned"                   t_src_missing
  check "source: leftover folder without .git is replaced"   t_src_leftover
  check "source: leftover folder with a broken .git is replaced" t_src_broken
  check "source: leftover repository without a commit is replaced" t_src_nocommit
  check "source: valid checkout is preserved"                t_src_valid
  check "source: valid checkout behind a symlink is preserved" t_src_symlink
else
  skip "ansible-playbook or git not found (source folder tests)"
fi

echo "== MARS_NWE binary build (optional, MARS_NWE_SRC)"
if [ -n "${MARS_NWE_SRC:-}" ] && [ -f "${MARS_NWE_SRC}/CMakeLists.txt" ] && command -v cmake >/dev/null 2>&1
then
  B="${T}/build-src"
  cp -r "${MARS_NWE_SRC}" "${B}" && rm -rf "${B}/.git"
  # the same fixes as the build script
  sed -i "${SEDEXPR}" "${B}/include/emutli.h"
  sed -i "${NCPSED}" "${B}/src/ncpserv.c"
  sed -i "${NWBSED}" "${B}/src/nwbind.c"
  sed -i "${NWSSED}" "${B}/src/nwserv.c"
  # nwserv's own signal code: a SIGTERM in startup mode must still be pending when the main loop starts
  {
    printf '#include <signal.h>\n#include <unistd.h>\n#define XDPRINTF(x)\n'
    sed -n '/^static int  fl_get_int=0;/,/^}/p; /^static void sig_hup(/,/^}/p; /^static void sig_usr[12](/,/^}/p; /^static void set_sigs(/,/^}/p' "${B}/src/nwserv.c"
    printf 'int main(void){ set_sigs(0); raise(SIGTERM); set_sigs(1); return (fl_get_int & 2) ? 0 : 1; }\n'
  } > "${T}/sigs.c"
  check "nwserv remembers a SIGTERM sent during startup" 'gcc -w "${T}/sigs.c" -o "${T}/sigs" && "${T}/sigs"'
  sed -i -e '/^add_subdirectory(dosutils)/d' -e '/^add_subdirectory(mail)/d' "${B}/CMakeLists.txt"
  # shellcheck disable=SC2086
  check "cmake configure"  'cmake -S "${B}" -B "${B}/build" -DCMAKE_INSTALL_PREFIX="${T}/prefix" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 ${CMAKE_EXTRA_ARGS:-} >"${T}/cmake.log" 2>&1 || { tail -20 "${T}/cmake.log"; false; }'
  check "cmake build"      'cmake --build "${B}/build" -j"$(nproc)" >"${T}/make.log" 2>&1 || { grep -E "error" "${T}/make.log" | head; false; }'
  for BIN in nwserv nwbind ncpserv nwconn nwclient nwrouted dbmtool; do
    check "binary built: ${BIN}" '[ -x "${B}/build/src/${BIN}" ]'
  done
  check "uint32 is 4 bytes in the build" 'printf "#include \"emutli.h\"\nchar a[sizeof(uint32)==4?1:-1];\nint main(void){return 0;}\n" > "${T}/sz.c" && gcc -I"${B}/include" -I"${B}/build/include" -D_GNU_SOURCE -DLINUX -c "${T}/sz.c" -o "${T}/sz.o"'
  check "nwserv links against libgdbm" 'ldd "${B}/build/src/nwbind" | grep -q gdbm'
  if [ "$(id -u)" = "0" ] && [ ! -d /proc/net/ipx ]
  then
    echo "  note - this kernel has no IPX: nwserv will say so, as expected"
  fi
else
  skip "MARS_NWE_SRC not set (source build)"
fi

echo "== IPX kernel module build (optional, IPX_SRC + KERNEL_DIR)"
if [ -n "${IPX_SRC:-}" ] && [ -n "${KERNEL_DIR:-}" ] && [ -f "${IPX_SRC}/af_ipx.c" ] && [ -d "${KERNEL_DIR}" ]
then
  M="${T}/ipx"; cp -r "${IPX_SRC}" "${M}" && rm -rf "${M}/.git"
  check "ipx.ko builds with the DKMS make line" '(cd "${M}" && make -C "${KERNEL_DIR}" M="${M}" modules >"${T}/ipx.log" 2>&1 || { grep -E "error|Error" "${T}/ipx.log" | head; false; }) && [ -f "${M}/ipx.ko" ]'
else
  skip "IPX_SRC / KERNEL_DIR not set (kernel module build)"
fi

echo
echo "MARS_NWE TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
