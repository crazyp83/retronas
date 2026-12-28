#!/bin/bash
#
# Maintainer test for the Local Retro IRC Server (ngIRCd): YAML / JSON,
# Ansible syntax, default and TLS template rendering, helper CLI, a live
# IRC handshake against a temporary ngircd when the binary is installed,
# menu JSON, and firewalld service XML.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-retro-irc.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_retro_irc"
PLAY="${REPO}/ansible/install_retro_irc.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"

T="$(mktemp -d)"
NGIRCD_PID=""
cleanup() {
  if [ -n "${NGIRCD_PID}" ] && kill -0 "${NGIRCD_PID}" 2>/dev/null; then
    kill "${NGIRCD_PID}" 2>/dev/null || true
    wait "${NGIRCD_PID}" 2>/dev/null || true
  fi
  rm -rf "${T}"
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
    retro_irc_port=6667,
    retro_irc_tls=False,
    retro_irc_tls_port=6697,
    retro_irc_password="",
    retro_irc_server_name="irc.retronas.local",
    retro_irc_network="RetroNAS",
    retro_irc_listen="0.0.0.0",
    retro_irc_max_connections=64,
    retro_irc_max_connections_ip=8,
    retro_irc_motd_file="/etc/ngircd/ngircd.motd",
    retro_irc_tls_cert="/etc/ngircd/tls/retronas.crt",
    retro_irc_tls_key="/etc/ngircd/tls/retronas.key",
    retronas_retro_irc_port=6667,
    retronas_retro_irc_tls=False,
    retronas_retro_irc_tls_port=6697,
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
check "retro_irc menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/retro_irc.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retro-irc.xml.j2\")
"'

echo "== render default vars"
check "ngircd.conf renders"            'render "${TPL}/ngircd.conf.j2" "${T}/ngircd.conf"'
check "ngircd.motd renders"            'render "${TPL}/ngircd.motd.j2" "${T}/ngircd.motd"'
check "retro-irc helper renders"       'render "${TPL}/retro-irc.j2" "${T}/retro-irc"'
check "retro-irc.sh wrapper renders"   'render "${TPL}/retro-irc.sh.j2" "${T}/retro-irc.sh"'
check "retro-irc.conf renders"         'render "${TPL}/retro-irc.conf.j2" "${T}/retro-irc.conf"'
check "firewalld xml renders"          'render "${TPL}/retronas-retro-irc.xml.j2" "${T}/retronas-retro-irc.xml"'
check "zones firewalld xml renders"    'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retro-irc.xml.j2" "${T}/retronas-retro-irc-zones.xml"'
check "no unrendered jinja left" \
  '! grep -q "{{" "${T}/ngircd.conf" "${T}/ngircd.motd" "${T}/retro-irc" "${T}/retro-irc.sh" "${T}/retro-irc.conf" "${T}/retronas-retro-irc.xml"'
check "defaults mention 6667 and optional TLS" \
  'grep -q "retronas_retro_irc_port: 6667" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_retro_irc_tls: false" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_retro_irc_tls_port: 6697" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_retro_irc_[a-z_]+: \"\{\{ retronas_retro_irc_" "${PLAY}" && grep -q "retro_irc_port:" "${PLAY}"'
check "playbook installs ngircd and manages ngircd.service" \
  'grep -q "ngircd" "${PLAY}" && grep -q "ngircd.service" "${PLAY}"'
check "playbook mentions Debian 13 trixie" 'grep -q "Debian 13" "${PLAY}" && grep -q "trixie" "${PLAY}"'
check "playbook does not hardcode a server password" \
  'grep -q "retronas_retro_irc_password | default" "${PLAY}" && ! grep -E "retronas_retro_irc_password: \"[^\"]+\"" "${PLAY}"'

echo "== default ngircd.conf"
C="${T}/ngircd.conf"
check "plain port 6667"                 'grep -q "Ports = 6667" "${C}"'
check "DNS lookups disabled"            'grep -q "^[[:space:]]*DNS = no$" "${C}"'
check "Ident lookups disabled"          'grep -q "^[[:space:]]*Ident = no$" "${C}"'
check "PAM disabled"                    'grep -q "^[[:space:]]*PAM = no$" "${C}"'
check "IPv4 listen only"                'grep -q "Listen = 0.0.0.0" "${C}" && grep -q "ConnectIPv6 = no" "${C}"'
check "RFC nickname length 9"           'grep -q "MaxNickLength = 9" "${C}"'
check "LAN connection limits"           'grep -q "MaxConnections = 64" "${C}" && grep -q "MaxConnectionsIP = 8" "${C}"'
check "persistent #retro and #lobby"    'grep -q "Name = #retro" "${C}" && grep -q "Name = #lobby" "${C}"'
check "MOTD file is configured"         'grep -q "MotdFile = /etc/ngircd/ngircd.motd" "${C}"'
check "no server password by default"   '! grep -q "^[[:space:]]*Password = " "${C}"'
check "no SSL section by default"       '! grep -q "^\[SSL\]" "${C}"'
check "Debian irc user/group"           'grep -q "ServerUID = irc" "${C}" && grep -q "ServerGID = irc" "${C}"'
check "MOTD mentions #lobby and 6667"   'grep -q "#lobby" "${T}/ngircd.motd" && grep -q "6667" "${T}/ngircd.motd"'
check "default firewall xml opens 6667 only" \
  'grep -q "port=\"6667\"" "${T}/retronas-retro-irc.xml" && ! grep -q "port=\"6697\"" "${T}/retronas-retro-irc.xml"'
check "zones firewall xml opens 6667 only by default" \
  'grep -q "port=\"6667\"" "${T}/retronas-retro-irc-zones.xml" && ! grep -q "port=\"6697\"" "${T}/retronas-retro-irc-zones.xml"'
check "helper bash -n" 'bash -n "${T}/retro-irc"'
check "wrapper bash -n" 'bash -n "${T}/retro-irc.sh"'

echo "== TLS and password rendering"
printf '%s\n' '{"retro_irc_tls": true, "retronas_retro_irc_tls": true, "retro_irc_password": "lanparty"}' > "${T}/tls.json"
render_tls() { render "$1" "$2" "$(cat "${T}/tls.json")"; }
check "TLS ngircd.conf renders" 'render_tls "${TPL}/ngircd.conf.j2" "${T}/ngircd-tls.conf"'
check "TLS motd renders" 'render_tls "${TPL}/ngircd.motd.j2" "${T}/ngircd-tls.motd"'
check "TLS firewall xml renders" 'render_tls "${TPL}/retronas-retro-irc.xml.j2" "${T}/retronas-retro-irc-tls.xml"'
check "TLS zones firewall xml renders" 'render_tls "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-retro-irc.xml.j2" "${T}/retronas-retro-irc-tls-zones.xml"'
check "TLS helper conf renders" 'render_tls "${TPL}/retro-irc.conf.j2" "${T}/retro-irc-tls.conf"'
check "TLS config has SSL ports 6697" \
  'grep -q "^\[SSL\]" "${T}/ngircd-tls.conf" && grep -q "Ports = 6697" "${T}/ngircd-tls.conf" && grep -q "CertFile = /etc/ngircd/tls/retronas.crt" "${T}/ngircd-tls.conf"'
check "password is written when set" 'grep -q "Password = lanparty" "${T}/ngircd-tls.conf"'
check "TLS firewall xml opens 6667 and 6697" \
  'grep -q "port=\"6667\"" "${T}/retronas-retro-irc-tls.xml" && grep -q "port=\"6697\"" "${T}/retronas-retro-irc-tls.xml" && grep -q "port=\"6697\"" "${T}/retronas-retro-irc-tls-zones.xml"'
check "TLS helper conf flags TLS on" 'grep -q "RETRO_IRC_TLS=\"1\"" "${T}/retro-irc-tls.conf"'
check "TLS MOTD mentions 6697" 'grep -q "6697" "${T}/ngircd-tls.motd"'

echo "== syntax"
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_retro_irc.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check zones" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found"
fi

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts"
"${PYTHON}" - "${TPL}/retro-irc.j2" "${RN_ROOT}/bin/retro-irc" "${RN_ROOT}" <<'PY'
import sys, jinja2
src, dest, root = sys.argv[1:4]
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True)
open(dest, "w").write(env.from_string(open(src).read()).render(retronas_root=root))
PY
chmod 0755 "${RN_ROOT}/bin/retro-irc"
helper() {
  RETRO_IRC_SKIP_SYSTEMD=1 \
  RETRO_IRC_CONF_FILE="${T}/retro-irc.conf" \
  RETRO_IRC_CONF="${T}/ngircd.conf" \
  RETRO_IRC_MOTD="${T}/ngircd.motd" \
  RETRO_IRC_HOST=127.0.0.1 \
  RETRO_IRC_PORT="${LIVE_PORT:-6667}" \
    bash "${RN_ROOT}/bin/retro-irc" "$@"
}
OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS Retro IRC"'
check "status shows #retro and #lobby" 'echo "${OUT}" | grep -q "#retro" && echo "${OUT}" | grep -q "#lobby"'
check "status reports password none" 'echo "${OUT}" | grep -q "Password:     none"'
check "status status without pause does not wait" '! echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'
OUT="$(helper channels 2>&1)" || true
check "channels lists #retro and #lobby" 'echo "${OUT}" | grep -q "#retro" && echo "${OUT}" | grep -q "#lobby"'
OUT="$(helper motd 2>&1)" || true
check "motd prints the rendered MOTD" 'echo "${OUT}" | grep -q "RetroNAS local IRC"'
OUT="$(helper client-info 2>&1)" || true
check "client-info covers mIRC, Ircle, BitchX/irssi, AmIRC" \
  'echo "${OUT}" | grep -q "mIRC" && echo "${OUT}" | grep -q "Ircle" && echo "${OUT}" | grep -q "BitchX" && echo "${OUT}" | grep -q "irssi" && echo "${OUT}" | grep -q "AmIRC"'
check "client-info mentions Win9x, Classic Mac, DOS, Amiga" \
  'echo "${OUT}" | grep -q "Windows 3.x" && echo "${OUT}" | grep -q "Classic Mac" && echo "${OUT}" | grep -q "DOS" && echo "${OUT}" | grep -q "Amiga"'
OUT="$(helper bogus 2>&1)" || true
check "unknown command fails" '! helper bogus >/dev/null 2>&1'

echo "== live ngircd handshake"
NGIRCD_BIN="$(command -v ngircd || true)"
[ -x /usr/sbin/ngircd ] && NGIRCD_BIN=/usr/sbin/ngircd
if [ -n "${NGIRCD_BIN}" ]; then
  LIVE_PORT=16667
  cat > "${T}/ngircd-live.conf" <<EOF
[Global]
	Name = irc.retronas.local
	AdminInfo1 = RetroNAS test
	AdminInfo2 = test
	AdminEMail = irc@irc.retronas.local
	Info = RetroNAS test
	Listen = 127.0.0.1
	MotdFile = ${T}/ngircd.motd
	Network = RetroNAS
	Ports = ${LIVE_PORT}
[Limits]
	MaxConnections = 16
	MaxConnectionsIP = 8
	MaxNickLength = 9
	PingTimeout = 180
	PongTimeout = 60
[Options]
	DNS = no
	Ident = no
	PAM = no
	ConnectIPv6 = no
[Channel]
	Name = #retro
	Topic = RetroNAS retro computing chat
	Modes = +tn
[Channel]
	Name = #lobby
	Topic = RetroNAS lobby
	Modes = +tn
EOF
  # Rendered production config must pass ngircd --configtest (drop privileges).
  sed -e 's/ServerUID = irc/ServerUID = '"$(id -un)"'/' \
      -e 's/ServerGID = irc/ServerGID = '"$(id -gn)"'/' \
      -e 's#PidFile = /run/ngircd/ngircd.pid#PidFile = '"${T}"'/ngircd-test.pid#' \
      -e 's#MotdFile = /etc/ngircd/ngircd.motd#MotdFile = '"${T}"'/ngircd.motd#' \
      -e 's#HelpFile = /usr/share/doc/ngircd/Commands.txt#HelpFile = /usr/share/doc/ngircd/Commands.txt#' \
      "${T}/ngircd.conf" > "${T}/ngircd-configtest.conf"
  check "rendered ngircd.conf passes --configtest" \
    '"${NGIRCD_BIN}" --configtest --config "${T}/ngircd-configtest.conf" >"${T}/configtest.out" 2>&1'
  "${NGIRCD_BIN}" --nodaemon --config "${T}/ngircd-live.conf" >"${T}/ngircd-live.log" 2>&1 &
  NGIRCD_PID=$!
  LIVE_OK=0
  for _ in $(seq 1 40); do
    if bash -c "echo >/dev/tcp/127.0.0.1/${LIVE_PORT}" 2>/dev/null; then
      LIVE_OK=1
      break
    fi
    sleep 0.1
  done
  if [ "${LIVE_OK}" -eq 1 ]; then
    check "temporary ngircd listens on ${LIVE_PORT}" 'true'
    OUT="$(helper test 2>&1)" || true
    check "helper test registers, joins #retro, and PINGs" \
      'echo "${OUT}" | grep -q "IRC test passed" && echo "${OUT}" | grep -q "joined #retro"'
  else
    fail "temporary ngircd did not listen (see ${T}/ngircd-live.log)"
    cat "${T}/ngircd-live.log" || true
  fi
else
  skip "ngircd not installed; live handshake skipped"
fi

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "retro_irc"]
assert len(matches) == 1, matches
assert matches[0]["index"].isdigit() and len(matches[0]["index"]) == 3, matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "retro_irc", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/retro_irc.json"))["menu"]
assert sub["id"] == "retro_irc"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "retro_irc"
assert os.path.exists(repo + "/ansible/install_retro_irc.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "channels pause", "motd pause", "test pause", "client-info pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
for i in sub["items"]:
    if i["type"] == "script":
        assert i["command"] == "retro-irc", i
        assert os.path.exists(repo + "/ansible/templates/install_retro_irc/retro-irc.sh.j2")
        assert os.path.exists(repo + "/ansible/templates/install_retro_irc/retro-irc.j2")
    if i["type"].startswith("service_"):
        assert i["command"] == "ngircd", i
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-retro-irc.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "retro_irc"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
print("menu ok")
PY
}
check "install.json index 124 and retro_irc.json" t_menu
check "documentation covers retro clients" \
  'grep -q "mIRC" "${REPO}/doc/retro_irc.md" && grep -q "Ircle" "${REPO}/doc/retro_irc.md" && grep -q "AmIRC" "${REPO}/doc/retro_irc.md" && grep -q "BitchX" "${REPO}/doc/retro_irc.md"'
check "README documents Retro IRC" \
  'grep -q "Optional: Retro IRC" "${REPO}/README.md" && grep -q "test-retro-irc.sh" "${REPO}/README.md" && grep -q "6667" "${REPO}/README.md"'
check "docs and playbook contain no committed password" \
  '! grep -E "retronas_retro_irc_password: \"[^\"]+\"" "${REPO}/ansible/retronas_vars.yml.default" && ! grep -qi "Password = wealllike" "${REPO}/doc/retro_irc.md"'

echo
echo "RETRO IRC TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
