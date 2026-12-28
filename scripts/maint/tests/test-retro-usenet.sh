#!/bin/bash
#
# Maintainer test for the Local Usenet / WendzelNNTPd module: renders
# templates, checks Ansible syntax, menu JSON, systemd / firewalld units,
# helper CLI (status, list-groups, add-group, post, client-info), starter
# groups, and a live NNTP LIST/POST when the daemon can be built.
# No public Usenet feed is contacted.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-retro-usenet.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_retro_usenet"
PLAY="${REPO}/ansible/install_retro_usenet.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
DAEMON_PID=""
FAKE_PID=""
cleanup() {
  for pid in "${DAEMON_PID}" "${FAKE_PID}"; do
    if [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      wait "${pid}" 2>/dev/null || true
    fi
  done
  if [ -n "${DAEMON_PID}" ]; then
    sudo kill "${DAEMON_PID}" 2>/dev/null || true
    sudo pkill -f "${T}/src/WendzelNNTPd-2.1.3/bin/wendzelnntpd" 2>/dev/null || true
  fi
  sudo rm -rf "${T}" 2>/dev/null || rm -rf "${T}"
}
trap cleanup EXIT

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    retro_usenet_port=119,
    retro_usenet_bind="0.0.0.0",
    retro_usenet_client_host="",
    retro_usenet_auth=False,
    retro_usenet_welcome=True,
    retro_usenet_max_post=20971520,
    retro_usenet_groups=["retro.general", "retro.pc", "retro.mac", "retro.consoles", "retro.binaries"],
    retro_usenet_daemon="/opt/retronas/bin/wendzelnntpd/sbin/wendzelnntpd",
    retro_usenet_adm="/opt/retronas/bin/wendzelnntpd/sbin/wendzelnntpadm",
    retro_usenet_conf="/etc/retronas/wendzelnntpd/wendzelnntpd.conf",
    retro_usenet_confdir="/etc/retronas/wendzelnntpd",
    retro_usenet_spool="/var/spool/news/wendzelnntpd",
    retro_usenet_prefix="/opt/retronas/bin/wendzelnntpd",
    retro_usenet_src="/opt/retronas/src/wendzelnntpd",
    retro_usenet_version="2.1.3",
    retro_usenet_commit="17d557dd922565ffd4a637b2b0a501a3ee71849f",
    retro_usenet_sha256="d0b604399c210875abdb529069aaae0eb1783fc1eba44e9cb08af207df3c02f5",
    retro_usenet_tarball="https://github.com/cdpxe/WendzelNNTPd/archive/refs/tags/v2.1.3.tar.gz",
    retronas_retro_usenet_port=119,
)
ctx.update(json.loads(extra))
def ansible_bool(value):
    if isinstance(value, bool):
        return value
    if value is None:
        return False
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
env.filters["bool"] = ansible_bool
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "retro_usenet menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/retro_usenet.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retro-usenet.xml.j2\")
"'

echo "== render"
check "helper CLI renders"            'render "${TPL}/retro-usenet.j2" "${T}/retro-usenet"'
check "menu wrapper renders"          'render "${TPL}/retro-usenet.sh.j2" "${T}/retro-usenet.sh"'
check "build script renders"          'render "${TPL}/install_retro_usenet.sh.j2" "${T}/install_retro_usenet.sh"'
check "daemon config renders"         'render "${TPL}/wendzelnntpd.conf.j2" "${T}/wendzelnntpd.conf"'
check "helper config renders"         'render "${TPL}/retro-usenet.conf.j2" "${T}/retro-usenet.conf"'
check "welcome text renders"          'render "${TPL}/welcome.txt.j2" "${T}/welcome.txt"'
check "service unit renders"          'render "${TPL}/retronas-retro-usenet.service.j2" "${T}/retronas-retro-usenet.service"'
check "firewalld xml renders"         'render "${TPL}/retronas-retro-usenet.xml.j2" "${T}/retronas-retro-usenet.xml"'
check "docs template renders"         'render "${TPL}/retro_usenet.md.j2" "${T}/retro_usenet.md"'
check "zones firewalld xml renders"   'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retro-usenet.xml.j2" "${T}/retronas-retro-usenet-zones.xml"'
check "custom port 1119 renders"      'render "${TPL}/wendzelnntpd.conf.j2" "${T}/wendzelnntpd-1119.conf" "{\"retro_usenet_port\": 1119}"'
check "auth-enabled config renders"   'render "${TPL}/wendzelnntpd.conf.j2" "${T}/wendzelnntpd-auth.conf" "{\"retro_usenet_auth\": true}"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/retro-usenet" "${T}/wendzelnntpd.conf" "${T}/retronas-retro-usenet.service" "${T}/retronas-retro-usenet.xml" "${T}/retro_usenet.md"'

echo "== daemon config"
C="${T}/wendzelnntpd.conf"
check "sqlite backend"                 'grep -q "^database-engine sqlite3$" "${C}"'
check "default port 119"               'grep -q "^port 119$" "${C}"'
check "listen on all IPv4 addresses"   'grep -q "^listen 0.0.0.0$" "${C}"'
check "auth off by default"            '! grep -q "^use-authentication$" "${C}"'
check "custom port 1119 is written"    'grep -q "^port 1119$" "${T}/wendzelnntpd-1119.conf"'
check "optional AUTHINFO can be enabled" 'grep -q "^use-authentication$" "${T}/wendzelnntpd-auth.conf"'
check "no database password in config" '! grep -qi "database-password" "${C}"'

echo "== systemd and firewalld"
U="${T}/retronas-retro-usenet.service"
check "unit starts WendzelNNTPd in the foreground" \
  'grep -q "^Type=simple$" "${U}" && grep -q "^ExecStart=/opt/retronas/bin/wendzelnntpd/sbin/wendzelnntpd$" "${U}" && ! grep -q "^ExecStart=.* -d" "${U}"'
check "WantedBy multi-user.target" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewall xml opens 119/tcp" 'grep -q "port=\"119\"" "${T}/retronas-retro-usenet.xml" && grep -q "protocol=\"tcp\"" "${T}/retronas-retro-usenet.xml"'
check "zones firewall xml opens 119/tcp" 'grep -q "port=\"119\"" "${T}/retronas-retro-usenet-zones.xml"'
check "firewalld template is named retronas-retro-usenet" \
  'grep -q "name: retronas-retro-usenet" "${PLAY}" && [ -f "${TPL}/retronas-retro-usenet.xml.j2" ]'
check "firewalld-zones lists retronas-retro-usenet.xml" 'grep -q "retronas-retro-usenet.xml" "${ZONES}"'
check "playbook opens retro and modern zones" \
  'grep -q "zone: retro, service: retronas-retro-usenet" "${PLAY}" && grep -q "zone: modern, service: retronas-retro-usenet" "${PLAY}"'
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" \
    '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== syntax"
chmod 0755 "${T}/retro-usenet" "${T}/retro-usenet.sh" "${T}/install_retro_usenet.sh"
check "helper bash -n"        'bash -n "${T}/retro-usenet"'
check "wrapper bash -n"       'bash -n "${T}/retro-usenet.sh"'
check "build script bash -n"  'bash -n "${T}/install_retro_usenet.sh"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_retro_usenet_[a-z_]+: \"\{\{ retronas_retro_usenet_" "${PLAY}" && grep -q "retro_usenet_port:" "${PLAY}"'
check "source build pins version, commit and sha256" \
  'grep -q "2.1.3" "${PLAY}" && grep -q "17d557dd922565ffd4a637b2b0a501a3ee71849f" "${PLAY}" && grep -q "d0b604399c210875abdb529069aaae0eb1783fc1eba44e9cb08af207df3c02f5" "${PLAY}"'
check "source build disables MySQL and keeps SQLite" \
  'grep -q "MYSQL=NO" "${T}/install_retro_usenet.sh" && grep -q "sqlite3" "${T}/install_retro_usenet.sh"'
check "installer tries the Debian package first" \
  'grep -q "apt-cache show wendzelnntpd" "${T}/install_retro_usenet.sh"'
check "helper lives at /opt/retronas/bin/retro-usenet" \
  'grep -q "dest: \"{{ retronas_root }}/bin\"" "${PLAY}" && grep -q "name: \"retro-usenet\"" "${PLAY}"'
check "no secrets in the module files" \
  '! grep -rIiE "password: *\"[^\"{ ]|BEGIN (RSA|OPENSSH)" "${PLAY}" "${TPL}" "${REPO}/doc/retro_usenet.md"'

if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  printf '[defaults]\nroles_path = %s\ninventory = localhost,\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check install_retro_usenet.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_retro_usenet.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" \
    '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi

echo "== menu"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "retro_usenet"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "retro_usenet", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/retro_usenet.json"))["menu"]
assert sub["id"] == "retro_usenet"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "retro_usenet"
assert os.path.exists(repo + "/ansible/install_retro_usenet.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "list-groups pause", "client-info pause", "seed pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"] == "script":
        assert i["command"] == "retro-usenet", i
        assert os.path.exists(repo + "/ansible/templates/install_retro_usenet/retro-usenet.sh.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "retronas-retro-usenet", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-retro-usenet.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "retro_usenet"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu ok")
PY
}
check "install.json index 124 and retro_usenet.json" t_menu
check "README documents Local Usenet" \
  'grep -q "Optional: Local Usenet" "${REPO}/README.md" && grep -q "test-retro-usenet.sh" "${REPO}/README.md" && grep -q "WendzelNNTPd" "${REPO}/README.md"'
check "doc/retro_usenet.md covers vintage newsreaders" \
  'grep -q "Outlook Express" "${REPO}/doc/retro_usenet.md" && grep -q "Collabra" "${REPO}/doc/retro_usenet.md" && grep -q "NewsWatcher" "${REPO}/doc/retro_usenet.md" && grep -q "slrn" "${REPO}/doc/retro_usenet.md"'
check "defaults mention port 119 and starter groups" \
  'grep -q "retronas_retro_usenet_port: 119" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retro.general" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies the new vars" \
  'grep -q "retronas_retro_usenet_port" "${REPO}/scripts/patch/update-retronas_vars.sh"'

echo "== helper CLI with a fake admin tool and NNTP server"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin/wendzelnntpd/sbin" "${RN_ROOT}/bin" "${T}/etc" "${T}/spool"
# Fake wendzelnntpadm that stores groups in a text file.
cat > "${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpadm" <<'EOF'
#!/bin/bash
DB="${RETRO_USENET_FAKE_DB:?}"
touch "${DB}"
case "${1:-}" in
  listgroups)
    echo "Newsgroup, Low-, High-Value, Posting-Flag"
    echo "-----------------------------------------"
    cat "${DB}"
    echo "done."
    ;;
  addgroup)
    if awk '{print $1}' "${DB}" | grep -qx "$2"; then
      echo "Newsgroup $2 exists: okay."
      exit 1
    fi
    echo "$2 0 0 ${3:-y}" >> "${DB}"
    echo "Newsgroup $2 does not exist. Creating new group."
    echo "done."
    ;;
  modgroup)
    grep -v "^$2 " "${DB}" > "${DB}.tmp" || true
    echo "$2 0 0 ${3:-y}" >> "${DB}.tmp"
    mv "${DB}.tmp" "${DB}"
    echo "done."
    ;;
  *)
    echo "unknown $*" >&2
    exit 1
    ;;
esac
EOF
chmod 0755 "${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpadm"
cat > "${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpd" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "-v" ]; then
  echo "WendzelNNTPd 2.1.3 test"
  exit 1
fi
exit 0
EOF
chmod 0755 "${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpd"

# Fake NNTP server: LIST, GROUP, POST, QUIT
FAKE_PORT="$("${PYTHON}" - <<'PY'
import socket
s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()
PY
)"
"${PYTHON}" - "${FAKE_PORT}" "${T}/fake-groups" "${T}/fake-posts" <<'PY' &
import socket, sys, threading
port = int(sys.argv[1])
gdb, pdb = sys.argv[2], sys.argv[3]
open(gdb, "a").close()
open(pdb, "a").close()

def handle(conn):
    conn.sendall(b"200 RetroNAS fake NNTP ready (posting ok).\r\n")
    buf = b""
    posting = False
    article = []
    while True:
        chunk = conn.recv(4096)
        if not chunk:
            break
        buf += chunk
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            text = line.decode("latin1", "replace").rstrip("\r")
            if posting:
                if text == ".":
                    posting = False
                    open(pdb, "a").write("\n".join(article) + "\n---\n")
                    article = []
                    conn.sendall(b"240 article posted\r\n")
                else:
                    article.append(text)
                continue
            cmd = text.split(" ", 1)[0].upper()
            if cmd == "LIST":
                conn.sendall(b"215 list of newsgroups follows\r\n")
                for row in open(gdb):
                    conn.sendall(row.strip().encode() + b"\r\n")
                conn.sendall(b".\r\n")
            elif cmd == "GROUP":
                conn.sendall(b"211 0 0 0 group selected\r\n")
            elif cmd == "POST":
                posting = True
                conn.sendall(b"340 send article\r\n")
            elif cmd == "QUIT":
                conn.sendall(b"205 goodbye\r\n")
                conn.close()
                return
            else:
                conn.sendall(b"500 unknown\r\n")
    conn.close()

srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port))
srv.listen(5)
while True:
    c, _ = srv.accept()
    threading.Thread(target=handle, args=(c,), daemon=True).start()
PY
FAKE_PID=$!
for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${FAKE_PORT}), 0.2); s.close()" 2>/dev/null; then
    break
  fi
  sleep 0.05
done

# Seed fake group db with starter groups
: > "${T}/fake-groups"
printf '%s\n' "retro.general 0 0 y" "retro.pc 0 0 y" > "${T}/fake-groups"

"${PYTHON}" - "${TPL}/retro-usenet.j2" "${RN_ROOT}/bin/retro-usenet" "${RN_ROOT}" <<'PY'
import sys, jinja2
src, dest, root = sys.argv[1:4]
ctx = dict(retronas_root=root)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/bin/retro-usenet"

cat > "${T}/retro-usenet.conf" <<EOF
RETRO_USENET_HOST=127.0.0.1
RETRO_USENET_BIND=127.0.0.1
RETRO_USENET_PORT=${FAKE_PORT}
RETRO_USENET_DAEMON=${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpd
RETRO_USENET_ADM=${RN_ROOT}/bin/wendzelnntpd/sbin/wendzelnntpadm
RETRO_USENET_CONF=${T}/wendzelnntpd.conf
RETRO_USENET_SPOOL=${T}/spool
RETRO_USENET_WELCOME=1
RETRO_USENET_GROUPS="retro.general retro.pc retro.mac retro.consoles retro.binaries"
EOF

helper() {
  RETRO_USENET_SKIP_SYSTEMD=1 \
  RETRO_USENET_CONF_FILE="${T}/retro-usenet.conf" \
  RETRO_USENET_FAKE_DB="${T}/fake-groups" \
  "${RN_ROOT}/bin/retro-usenet" "$@"
}

OUT="$(helper status 2>&1)" || true
check "status prints NNTP port and daemon path" \
  'echo "${OUT}" | grep -q "NNTP:" && echo "${OUT}" | grep -q "wendzelnntpd"'
OUT="$(helper status status pause </dev/null 2>&1)" || true
check "menu duplicate args still run status" 'echo "${OUT}" | grep -q "local Usenet"'
OUT="$(helper list-groups 2>&1)"
check "list-groups shows retro.general" 'echo "${OUT}" | grep -q "retro.general"'
check "add-group creates retro.mac" \
  'helper add-group retro.mac y >/dev/null && grep -q "^retro.mac " "${T}/fake-groups"'
check "add-group rejects a bad name" '! helper add-group "bad name" y >/dev/null 2>&1'
OUT="$(helper client-info 2>&1)"
check "client-info mentions Outlook Express, Collabra, NewsWatcher, slrn" \
  'echo "${OUT}" | grep -q "Outlook Express" && echo "${OUT}" | grep -q "Collabra" && echo "${OUT}" | grep -q "NewsWatcher" && echo "${OUT}" | grep -q "slrn"'
check "post sends an article through NNTP" \
  'helper post retro.general "Test subject" "Hello news" | grep -q "240"'
check "posted article was stored by the fake server" 'grep -q "Test subject" "${T}/fake-posts"'
check "seed creates remaining starter groups" \
  'helper seed >/dev/null && grep -q "^retro.mac " "${T}/fake-groups" && grep -q "^retro.consoles " "${T}/fake-groups" && grep -q "^retro.binaries " "${T}/fake-groups"'
check "unknown command fails" '! helper nosuch >/dev/null 2>&1'

echo "== optional live WendzelNNTPd"
LIVE=0
if command -v gcc >/dev/null 2>&1 && command -v flex >/dev/null 2>&1 && command -v bison >/dev/null 2>&1 \
   && command -v sqlite3 >/dev/null 2>&1 && [ -f /usr/include/sqlite3.h ] && [ -f /usr/include/mhash.h ]; then
  SRC="${T}/src"
  mkdir -p "${SRC}"
  if curl -fsSL -o "${SRC}/v2.1.3.tar.gz" "https://github.com/cdpxe/WendzelNNTPd/archive/refs/tags/v2.1.3.tar.gz" \
     && echo "d0b604399c210875abdb529069aaae0eb1783fc1eba44e9cb08af207df3c02f5  ${SRC}/v2.1.3.tar.gz" | sha256sum -c - >/dev/null; then
    tar -xzf "${SRC}/v2.1.3.tar.gz" -C "${SRC}"
    if (cd "${SRC}/WendzelNNTPd-2.1.3" && MYSQL=NO CONFDIR="${T}/live-etc" ./configure >/dev/null && make -j"$(nproc)" >/dev/null); then
      LIVE=1
    fi
  fi
fi

if [ "${LIVE}" -eq 1 ]; then
  mkdir -p "${T}/live-etc"
  LIVE_PORT="$("${PYTHON}" - <<'PY'
import socket
s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()
PY
)"
  cat > "${T}/live-etc/wendzelnntpd.conf" <<EOF
database-engine sqlite3
port ${LIVE_PORT}
listen 127.0.0.1
max-size-of-postings 20971520
enable-anonym-mids
hash-salt retronas-usenet-salt
EOF
  LIVE_OK=0
  if sudo -n true 2>/dev/null; then
    sudo mkdir -p /var/spool/news/wendzelnntpd
    sudo chmod 0700 /var/spool/news/wendzelnntpd
    if ! sudo test -f /var/spool/news/wendzelnntpd/usenet.db; then
      sudo sqlite3 /var/spool/news/wendzelnntpd/usenet.db < "${SRC}/WendzelNNTPd-2.1.3/database/usenet.db_struct"
    fi
    if ! sudo test -f /var/spool/news/wendzelnntpd/nextmsgid; then
      echo 1 | sudo tee /var/spool/news/wendzelnntpd/nextmsgid >/dev/null
    fi
    sudo touch /var/log/wendzelnntpd
    sudo chown root:root "${T}/live-etc/wendzelnntpd.conf"
    sudo chmod 0644 "${T}/live-etc/wendzelnntpd.conf"
    sudo chmod -R a+rX "${T}/live-etc" "${SRC}/WendzelNNTPd-2.1.3/bin"
    sudo "${SRC}/WendzelNNTPd-2.1.3/bin/wendzelnntpadm" addgroup retro.general y >/dev/null 2>&1 || true
    # shellcheck disable=SC2024
    sudo "${SRC}/WendzelNNTPd-2.1.3/bin/wendzelnntpd" >"${T}/live.log" 2>&1 &
    DAEMON_PID=$!
    for _ in $(seq 1 50); do
      if "${PYTHON}" -c "import socket; s=socket.create_connection(('127.0.0.1', ${LIVE_PORT}), 0.2); s.close()" 2>/dev/null; then
        LIVE_OK=1
        break
      fi
      sleep 0.1
    done
    if [ "${LIVE_OK}" -ne 1 ]; then
      echo "live daemon log:"
      cat "${T}/live.log" || true
      sudo cat /var/log/wendzelnntpd | tail -20 || true
    fi
  fi
  if [ "${LIVE_OK}" -eq 1 ]; then
    cat > "${T}/live.conf" <<EOF
RETRO_USENET_HOST=127.0.0.1
RETRO_USENET_BIND=127.0.0.1
RETRO_USENET_PORT=${LIVE_PORT}
RETRO_USENET_DAEMON=${SRC}/WendzelNNTPd-2.1.3/bin/wendzelnntpd
RETRO_USENET_ADM=${SRC}/WendzelNNTPd-2.1.3/bin/wendzelnntpadm
RETRO_USENET_CONF=${T}/live-etc/wendzelnntpd.conf
RETRO_USENET_SPOOL=/var/spool/news/wendzelnntpd
RETRO_USENET_WELCOME=1
RETRO_USENET_GROUPS="retro.general retro.pc retro.mac retro.consoles retro.binaries"
EOF
    live() {
      sudo env RETRO_USENET_SKIP_SYSTEMD=1 RETRO_USENET_CONF_FILE="${T}/live.conf" \
        "${RN_ROOT}/bin/retro-usenet" "$@"
    }
    check "live daemon banner is reachable" 'live status | grep -q "NNTP banner:  reachable"'
    check "live list-groups includes retro.general" 'live list-groups | grep -q retro.general'
    check "live post to retro.general" 'live post retro.general "Live welcome" "Hello from the test" | grep -q "240"'
    check "live seed creates retro.pc" 'live seed >/dev/null && live list-groups | grep -q retro.pc'
  else
    skip "live WendzelNNTPd did not start"
  fi
else
  skip "could not build WendzelNNTPd for the live NNTP check"
fi

if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034,SC1090,SC1091 -x "${T}/retro-usenet"'
  check "shellcheck test script" 'shellcheck -S warning -e SC2034 -x "$0"'
else
  skip "shellcheck not installed"
fi

echo
echo "RETRO USENET TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ] && echo PASS || { echo FAIL; exit 1; }
