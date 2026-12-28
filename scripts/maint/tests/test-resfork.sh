#!/bin/bash
#
# Tests for the ResFork Classic Mac resource-fork module: YAML / JSON, ansible
# syntax, default-var rendering, menu index 124, duplicated-arg helper handling,
# systemd / firewalld templates, SHA-256 release install, and GET /healthz.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-resfork.sh
#
# Optional: RESFORK_BIN=/path/to/resfork   use an existing v0.5.0 binary
#           RESFORK_SKIP_SOURCE=1         skip the from-source fallback build
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_resfork"
PB="${REPO}/ansible/install_resfork.yml"
ZONES="${REPO}/ansible/install_firewalld-zones.yml"
PYTHON="${PYTHON:-python3}"
ANSIBLE_PLAYBOOK="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
COMMIT="956ba7346213ba98aeeba0e7d199d5c18a2d31c1"
AMD64_SHA="9f0ad50e73335553abe696ba65ebbb4b0e16e5e8f165c16d9c6f2d30a4dd4144"
ARM64_SHA="f9012c2f8ef464095fe4eeb0cf5939094205cdf4d3fc42ac6e03fce68465a28b"
SUMS_SHA="0bc24b6fdaca7062e7f96b97429bc611c4be5a788cca74c5b3f4df46e84c88c1"
export PYTHONDONTWRITEBYTECODE=1

T="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "${SERVER_PID}" ]; then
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
v = dict(
    retronas_root="/opt/retronas", retronas_user="retronas", retronas_group="retronas",
    retronas_path="/data/retronas",
    resfork_version="0.5.0",
    resfork_commit="956ba7346213ba98aeeba0e7d199d5c18a2d31c1",
    resfork_repo="https://github.com/CraZyP-industries/resfork",
    resfork_release_base="https://github.com/CraZyP-industries/resfork/releases/download/v0.5.0",
    resfork_checksums_sha256="0bc24b6fdaca7062e7f96b97429bc611c4be5a788cca74c5b3f4df46e84c88c1",
    resfork_assets={
        "amd64": {
            "name": "resfork_0.5.0_linux_amd64.tar.gz",
            "sha256": "9f0ad50e73335553abe696ba65ebbb4b0e16e5e8f165c16d9c6f2d30a4dd4144",
        },
        "arm64": {
            "name": "resfork_0.5.0_linux_arm64.tar.gz",
            "sha256": "f9012c2f8ef464095fe4eeb0cf5939094205cdf4d3fc42ac6e03fce68465a28b",
        },
    },
    resfork_go_version="1.27.3",
    resfork_go_archives={
        "amd64": {"file": "go1.27.3.linux-amd64.tar.gz", "sha256": "65efbc80fdc1fa2cd2631cad5b481777a68e8725f34e89f50fc6ac714e379b40"},
        "arm64": {"file": "go1.27.3.linux-arm64.tar.gz", "sha256": "a06e99309dbcbdca1a8ccd2282c3ee146e55930886e26b4f1193269587165f49"},
        "386": {"file": "go1.27.3.linux-386.tar.gz", "sha256": "cfc243057c03dd131413b91269d16b5061f87f312059c1ed78681cbb95d6afbf"},
        "armv6l": {"file": "go1.27.3.linux-armv6l.tar.gz", "sha256": "d6f4e11dd7157030d7ac11c51c8f73201a2db932d593c3106b1da11cc32bfdf8"},
    },
    resfork_bin="/opt/retronas/bin/resfork",
    resfork_link="/usr/local/bin/resfork",
    resfork_src="/opt/retronas/src/resfork",
    resfork_build_from_source=False,
    resfork_port=8480,
    resfork_backend="xattr",
    resfork_auto_fix_tc=True,
    resfork_poll_interval="5s",
    resfork_path="/data/retronas/macintosh",
    resfork_watch="/data/retronas/macintosh/incoming",
    resfork_mdns=True,
    resfork_mdns_name="ResFork",
    resfork_max_upload_mb=512,
    resfork_allow_private_fetch=False,
    resfork_listen="0.0.0.0:8480",
    resfork_conf="/etc/retronas/resfork/config.yaml",
    retronas_resfork_port=8480,
)
v.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
def _bool(value):
    if isinstance(value, bool):
        return value
    return str(value).strip().lower() in ("1", "true", "yes", "on")
env.filters["bool"] = _bool
open(dest, "w").write(env.from_string(open(src).read()).render(**v))
PY
}

echo "== yaml, json, files"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PB}"'
check "zones playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${ZONES}"'
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "resfork menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/resfork.json"'
check "services menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/services.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PB}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
"'

echo "== default-var rendering (no self-referential Ansible vars)"
check "playbook uses distinct local var names" '"${PYTHON}" -c "
import re, pathlib
text = \"\\n\".join(line for line in pathlib.Path(\"${PB}\").read_text().splitlines() if not line.lstrip().startswith(\"#\"))
bad = re.findall(r\"retronas_resfork_[A-Za-z0-9_]+:\\s*\\\"\\{\\{\\s*retronas_resfork_\", text)
assert not bad, bad
assert \"resfork_port:\" in text and \"retronas_resfork_port | default\" in text
assert \"resfork_backend:\" in text and \"retronas_resfork_backend | default\" in text
assert \"resfork_version:\" in text and \"retronas_resfork_version | default\" in text
"'
check "defaults mention ResFork keys" 'grep -q "retronas_resfork_version: \"0.5.0\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_resfork_port: 8480" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_resfork_backend: \"xattr\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "^retronas_resfork_mdns: true" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "^retronas_resfork_mdns_name: \"ResFork\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "^retronas_resfork_max_upload_mb: 512" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "^retronas_resfork_allow_private_fetch: false" "${REPO}/ansible/retronas_vars.yml.default"'
check "update-retronas_vars.sh copies ResFork keys" 'grep -q "retronas_resfork_version" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_port" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_backend" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_mdns" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_mdns_name" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_max_upload_mb" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_allow_private_fetch" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_version: \"0.2.0\"" "${REPO}/scripts/patch/update-retronas_vars.sh" && grep -q "retronas_resfork_version: \"0.3.0\"" "${REPO}/scripts/patch/update-retronas_vars.sh"'
check "update_config_literal defaults stay uncommented with no duplicate YAML keys" '"${PYTHON}" -c "
import re, pathlib
from collections import Counter
defaults = pathlib.Path(\"${REPO}/ansible/retronas_vars.yml.default\").read_text().splitlines()
script = pathlib.Path(\"${REPO}/scripts/patch/update-retronas_vars.sh\").read_text()
keys = re.findall(r\"update_config_literal \\\"([^\\\"]+)\\\"\", script)
live = [m.group(1) for line in defaults for m in [re.match(r\"^([A-Za-z0-9_]+):\", line)] if m]
dups = [k for k, n in Counter(live).items() if n > 1]
assert not dups, dups
missing = [k for k in keys if k not in live]
assert not missing, missing
"'
check "playbook quotes the Go archive key 386" 'grep -q "\"386\":" "${PB}"'
check "playbook installs unar" 'grep -q "^      - unar$" "${PB}"'
check "rendered defaults produce port 8480 and backend xattr" '"${PYTHON}" -c "
import yaml, jinja2
play = yaml.safe_load(open(\"${PB}\"))[0]
ctx = dict(retronas_path=\"/data/retronas\", retronas_root=\"/opt/retronas\")
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
port = env.from_string(str(play[\"vars\"][\"resfork_port\"])).render(**ctx)
backend = env.from_string(str(play[\"vars\"][\"resfork_backend\"])).render(**ctx)
path = env.from_string(str(play[\"vars\"][\"resfork_path\"])).render(**ctx)
assert str(port) == \"8480\", port
assert backend == \"xattr\", backend
assert path == \"/data/retronas/macintosh\", path
"'

echo "== render"
check "install script renders" 'render "${TPL}/install_resfork.sh.j2" "${T}/install_resfork.sh"'
check "helper renders" 'render "${TPL}/resfork.sh.j2" "${T}/resfork.sh"'
check "config renders" 'render "${TPL}/config.yaml.j2" "${T}/config.yaml"'
check "config with custom port and appledouble renders" 'render "${TPL}/config.yaml.j2" "${T}/config-apple.yaml" "{\"resfork_port\": 8481, \"resfork_listen\": \"0.0.0.0:8481\", \"resfork_backend\": \"appledouble\", \"resfork_auto_fix_tc\": false}"'
check "service unit renders" 'render "${TPL}/resfork.service.j2" "${T}/resfork.service"'
check "firewalld service renders" 'render "${TPL}/retronas-resfork.xml.j2" "${T}/retronas-resfork.xml"'
check "zones firewalld service renders" 'render "${REPO}/ansible/templates/install_firewalld-zones/services/retronas-resfork.xml.j2" "${T}/retronas-resfork-zones.xml"'

echo "== templates"
C="${T}/config.yaml"
U="${T}/resfork.service"
check "config uses v0.2.0 serve keys" 'grep -q "^listen: 0.0.0.0:8480$" "${C}" && grep -q "^watch: /data/retronas/macintosh/incoming$" "${C}" && grep -q "^root: /data/retronas/macintosh$" "${C}" && grep -q "^backend: xattr$" "${C}" && grep -q "^auto_fix_tc: true$" "${C}" && grep -q "^poll_interval: 5s$" "${C}"'
check "config documents optional v0.3.0 keys without writing secrets" 'grep -q "read_only" "${C}" && grep -q "auth_token" "${C}" && grep -q "unar" "${C}" && ! grep -q "^read_only:" "${C}" && ! grep -q "^auth_token:" "${C}" && ! grep -q "^unar:" "${C}"'
check "config writes optional v0.4.0 keys with defaults" 'grep -q "^mdns: true$" "${C}" && grep -q "^mdns_name: \"ResFork\"$" "${C}" && grep -q "^max_upload_mb: 512$" "${C}"'
check "config writes optional v0.5.0 allow_private_fetch with default false" 'grep -q "^allow_private_fetch: false$" "${C}"'
check "config can enable allow_private_fetch" 'render "${TPL}/config.yaml.j2" "${T}/config-private.yaml" "{\"resfork_allow_private_fetch\": true}" && grep -q "^allow_private_fetch: true$" "${T}/config-private.yaml"'
check "custom config uses appledouble and port 8481" 'grep -q "^listen: 0.0.0.0:8481$" "${T}/config-apple.yaml" && grep -q "^backend: appledouble$" "${T}/config-apple.yaml" && grep -q "^auto_fix_tc: false$" "${T}/config-apple.yaml"'
check "unit is resfork and runs serve with verbatim flags" 'grep -q "^Description=RetroNAS ResFork" "${U}" && grep -q "serve --config /etc/retronas/resfork/config.yaml --listen 0.0.0.0:8480 --watch /data/retronas/macintosh/incoming --root /data/retronas/macintosh --backend xattr --auto-fix-tc --poll-interval 5s" "${U}"'
check "unit checks GET /healthz" 'grep -q "/healthz" "${U}" && grep -q "200" "${U}"'
check "unit waits for the RetroNAS path" 'grep -q "^RequiresMountsFor=/data/retronas$" "${U}"'
check "unit is not root" 'grep -q "^User=retronas$" "${U}" && grep -q "^Group=retronas$" "${U}"'
check "unit restarts on failure" 'grep -q "^Restart=on-failure$" "${U}"'
check "starts at boot" 'grep -q "^WantedBy=multi-user.target$" "${U}"'
check "firewalld XML opens TCP 8480" '"${PYTHON}" -c "
import xml.etree.ElementTree as e
p = [(i.get(\"protocol\"), i.get(\"port\")) for i in e.parse(\"${T}/retronas-resfork.xml\").getroot().findall(\"port\")]
assert p == [(\"tcp\", \"8480\")], p
"'
check "zones firewalld XML opens TCP 8480" 'grep -q "protocol=\"tcp\"" "${T}/retronas-resfork-zones.xml" && grep -q "port=\"8480\"" "${T}/retronas-resfork-zones.xml"'
check "firewalld XML does not open a UDP port" '! grep -q "protocol=\"udp\"" "${T}/retronas-resfork.xml"'
if command -v systemd-analyze >/dev/null 2>&1
then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${U}" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== scripts"
check "install and helper scripts pass bash -n" 'bash -n "${T}/install_resfork.sh" && bash -n "${T}/resfork.sh"'
if command -v shellcheck >/dev/null 2>&1
then
  check "shellcheck" 'shellcheck -S warning -e SC2034 "${T}/install_resfork.sh" "${T}/resfork.sh"'
  check "test script passes shellcheck" 'shellcheck -S warning -e SC2034 "$0"'
else
  skip "shellcheck not installed"
fi
check "install script pins the release checksums" 'grep -q "${AMD64_SHA}" "${T}/install_resfork.sh" && grep -q "${ARM64_SHA}" "${T}/install_resfork.sh" && grep -q "${SUMS_SHA}" "${T}/install_resfork.sh" && grep -q "${COMMIT}" "${T}/install_resfork.sh"'
check "install script has a go build fallback" 'grep -q "go\" build" "${T}/install_resfork.sh" && grep -q "./cmd/resfork" "${T}/install_resfork.sh"'
check "helper documents duplicated menu args" 'grep -q "status status pause" "${T}/resfork.sh"'

echo "== helper duplicated-arg handling"
mkdir -p "${T}/macintosh/incoming" "${T}/bin"
# Stand-in binary so audit / fix-tc can run without a full install.
cat > "${T}/bin/resfork" <<'EOF'
#!/bin/sh
echo "stand-in resfork $*"
if [ "$1" = "version" ]; then
  echo "resfork 0.5.0"
fi
exit 0
EOF
chmod 0755 "${T}/bin/resfork"
sed -i \
  -e "s#/etc/retronas/resfork/config.yaml#${T}/config.yaml#" \
  -e "s#/opt/retronas/bin/resfork#${T}/bin/resfork#" \
  -e "s#/data/retronas/macintosh/incoming#${T}/macintosh/incoming#" \
  -e "s#/data/retronas/macintosh#${T}/macintosh#" \
  "${T}/resfork.sh"
sed -i \
  -e "s#/data/retronas/macintosh/incoming#${T}/macintosh/incoming#" \
  -e "s#/data/retronas/macintosh#${T}/macintosh#" \
  "${T}/config.yaml"

check "status prints the ResFork banner" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" status | grep -q "ResFork"'
check "duplicated status status pause still prints the banner" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" status status pause </dev/null | grep -q "ResFork"'
check "audit defaults to the macintosh share" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" audit | grep -q "audit -r ${T}/macintosh"'
check "duplicated audit audit pause still audits" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" audit audit pause </dev/null | grep -q "audit -r ${T}/macintosh"'
check "fix-tc is a dry run by default" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" fix-tc | grep -q "fix-tc --dry-run -r ${T}/macintosh"'
check "fix-tc --apply drops the dry-run flag" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" fix-tc --apply | grep -q "fix-tc -r ${T}/macintosh" && ! RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" fix-tc --apply | grep -q -- "--dry-run"'
check "guide mentions the web UI and appledouble fallback" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "8480" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "appledouble"'
check "guide mentions unar and optional v0.3.0 config keys" 'RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "unar" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "read_only" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "auth_token"'
check "guide mentions v0.4.0 upload, mDNS, and optional keys" 'RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "/api/upload" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "Upload File" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "_resfork._tcp.local." && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "mdns" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "max_upload_mb" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q ".dmg"'
check "guide mentions v0.5.0 fetch, Fix Icons, and allow_private_fetch" 'RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "/api/fetch" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "Fix Icons" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "allow_private_fetch" && RESFORK_CONF="${T}/config.yaml" bash "${T}/resfork.sh" guide | grep -q "BlueSCSI"'
check "check fails when the binary is missing" 'RESFORK_BIN="${T}/bin/missing" RESFORK_CONF="${T}/config.yaml" RESFORK_SKIP_SYSTEMD=1 RESFORK_SKIP_HEALTH=1 bash "${T}/resfork.sh" check; rc=$?; [ "${rc}" -ne 0 ]'
check "check succeeds when systemd and health checks are skipped" 'RESFORK_BIN="${T}/bin/resfork" RESFORK_CONF="${T}/config.yaml" RESFORK_SKIP_SYSTEMD=1 RESFORK_SKIP_HEALTH=1 bash "${T}/resfork.sh" check check pause </dev/null'

echo "== playbook, menu, firewall, docs"
cat > "${T}/files.py" <<'PY'
import json, os, sys, yaml
repo = sys.argv[1]
play = yaml.safe_load(open(repo + "/ansible/install_resfork.yml"))[0]
v = play["vars"]
assert v["my_file"] == "install_resfork"
assert v["service_name"] == "resfork"
assert v["resfork_commit"] == "956ba7346213ba98aeeba0e7d199d5c18a2d31c1"
assert v["resfork_assets"]["amd64"]["sha256"] == "9f0ad50e73335553abe696ba65ebbb4b0e16e5e8f165c16d9c6f2d30a4dd4144"
assert v["resfork_assets"]["arm64"]["sha256"] == "f9012c2f8ef464095fe4eeb0cf5939094205cdf4d3fc42ac6e03fce68465a28b"
assert v["resfork_assets"]["amd64"]["name"] == "resfork_0.5.0_linux_amd64.tar.gz"
assert v["resfork_assets"]["arm64"]["name"] == "resfork_0.5.0_linux_arm64.tar.gz"
assert v["resfork_checksums_sha256"] == "0bc24b6fdaca7062e7f96b97429bc611c4be5a788cca74c5b3f4df46e84c88c1"
assert "curl" in v["packages"] and "git" in v["packages"] and "unar" in v["packages"]
assert "386" in v["resfork_go_archives"] and 386 not in v["resfork_go_archives"]
assert {r["zone"] for r in v["firewalld_rules"]} == {"retro", "modern"}
assert {r["service"] for r in v["firewalld_rules"]} == {"retronas-resfork"}
conf = [t for t in v["templates"] if t["name"] == "config.yaml"][0]
assert conf["dest"] == "/etc/retronas/resfork" or conf["dest"] == "{{ resfork_conf_dir }}"
assert conf["mode"] == "0640"
assert conf["owner"] == "{{ retronas_user }}"
svc = [t for t in v["templates"] if t["name"] == "resfork.service"][0]
assert svc["dest"] == "/etc/systemd/system"
text = open(repo + "/ansible/install_resfork.yml").read()
assert "ansible.builtin.command: \"command -v" not in text
assert "curl -kLs" not in text
assert "/healthz" in text
assert "appledouble" in text
zones = [p for p in yaml.safe_load(open(repo + "/ansible/install_firewalld-zones.yml")) if "vars" in p and "firewalld_installed_services" in p["vars"]][0]
assert any(t["name"] == "retronas-resfork.xml" for t in zones["vars"]["firewalld_templates_base"])
z = [s for s in zones["vars"]["firewalld_installed_services"] if s["name"] == "resfork"]
assert len(z) == 1 and {r["zone"] for r in z[0]["rules"]} == {"retro", "modern"}
defaults = open(repo + "/ansible/retronas_vars.yml.default").read()
for key in ("retronas_resfork_version", "retronas_resfork_port", "retronas_resfork_backend", "retronas_resfork_build_from_source", "retronas_resfork_mdns", "retronas_resfork_mdns_name", "retronas_resfork_max_upload_mb", "retronas_resfork_allow_private_fetch"):
    assert key in defaults, key
readme = open(repo + "/README.md").read()
assert "## Optional: ResFork (Classic Mac resource forks)" in readme
assert "8480" in readme and "healthz" in readme and "appledouble" in readme
assert "v0.5.0" in readme and "unar" in readme and "read_only" in readme and "auth_token" in readme
assert "/api/upload" in readme and "Upload File" in readme and "_resfork._tcp.local." in readme
assert "mdns" in readme and "max_upload_mb" in readme and ".dmg" in readme and "NDIF" in readme
assert "allow_private_fetch" in readme and "/api/fetch" in readme and "Fix Icons" in readme and "BlueSCSI" in readme
menu = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
idx = [i["index"] for i in menu]
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
assert len(idx) == len(set(idx))
entry = [i for i in menu if i.get("command") == "resfork"]
assert len(entry) == 1 and entry[0]["index"] == "129" and entry[0]["type"] == "dialog"
assert int(entry[0]["index"]) >= 118
sub = json.load(open(repo + "/config/menu/resfork.json"))["menu"]
assert sub["id"] == "resfork" and sub["items"][0]["command"] == "EXIT_OK"
titles = [i["title"] for i in sub["items"]]
for need in ("Install/Update", "Status", "Check", "Audit Mac Share", "Fix Type/Creator Dry-Run", "Restart Service", "Guide"):
    assert need in titles, need
for i in sub["items"]:
    assert set(i) == {"index", "title", "description", "id", "prompt", "type", "group", "command", "args"}, i
    if i["type"] == "install":
        assert os.path.exists(repo + "/ansible/install_%s.yml" % i["command"])
    if i["type"] == "script":
        assert i["command"] == "resfork"
        assert i["args"].endswith(" pause")
        assert os.path.exists(repo + "/ansible/templates/install_resfork/resfork.sh.j2")
services = json.load(open(repo + "/config/menu/services.json"))["menu"]["items"]
svc = [i for i in services if i.get("command") == "resfork"]
assert len(svc) == 1 and svc[0]["type"] == "service_status"
print("playbook+menu ok")
PY
check "playbook, menus, zones, defaults and README" '"${PYTHON}" "${T}/files.py" "${REPO}"'
check "install.json index 124" 'grep -q "\"index\": \"124\"" "${REPO}/config/menu/install.json" && grep -q "\"command\": \"resfork\"" "${REPO}/config/menu/install.json"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1
then
  printf '[defaults]\nroles_path = %s\n' "${REPO}/ansible/roles" > "${T}/ansible.cfg"
  check "ansible-playbook --syntax-check install_resfork.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_resfork.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  check "ansible-playbook --syntax-check install_firewalld-zones.yml" '(cd "${REPO}/ansible" && ANSIBLE_CONFIG="${T}/ansible.cfg" "${ANSIBLE_PLAYBOOK}" -i localhost, --syntax-check install_firewalld-zones.yml >/dev/null 2>"${T}/syntax-zones.err" || { cat "${T}/syntax-zones.err"; false; })'
else
  skip "ansible-playbook not found (set ANSIBLE_PLAYBOOK)"
fi

echo "== install release tarball and talk to the binary"
BIN="${RESFORK_BIN:-}"
if [ -z "${BIN}" ]
then
  render "${TPL}/install_resfork.sh.j2" "${T}/install-live.sh" "{\"resfork_bin\": \"${T}/prefix/resfork\", \"resfork_link\": \"${T}/prefix/resfork-link\", \"resfork_src\": \"${T}/src\"}"
  if bash "${T}/install-live.sh" >"${T}/install.log" 2>&1 && [ -x "${T}/prefix/resfork" ]
  then
    BIN="${T}/prefix/resfork"
    ok "release install verifies SHA-256 and installs the binary"
    check "release binary reports 0.5.0" '"${BIN}" version | grep -q "0.5.0"'
    check "release install creates the symlink" '[ -L "${T}/prefix/resfork-link" ] && [ "$(readlink "${T}/prefix/resfork-link")" = "${T}/prefix/resfork" ]'
    check "second release install is a no-op" 'bash "${T}/install-live.sh" >"${T}/install2.log" 2>&1 && ! grep -q INSTALLED "${T}/install2.log"'
  else
    fail "release install verifies SHA-256 and installs the binary (see ${T}/install.log)"
    cat "${T}/install.log" || true
  fi
else
  ok "using RESFORK_BIN=${BIN}"
fi

if [ -n "${BIN}" ] && [ -x "${BIN}" ]
then
  mkdir -p "${T}/live/incoming"
  printf 'hello\n' > "${T}/live/readme.txt"
  check "live audit runs on a temp share" '"${BIN}" audit -r "${T}/live" >/dev/null'
  check "live fix-tc dry-run does not rewrite the file" '"${BIN}" fix-tc --dry-run -r "${T}/live" >/dev/null && grep -q hello "${T}/live/readme.txt"'
  PORT="$("${PYTHON}" - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"
  cat > "${T}/live.yaml" <<EOF
listen: 127.0.0.1:${PORT}
watch: ${T}/live/incoming
root: ${T}/live
backend: xattr
auto_fix_tc: true
poll_interval: 5s
EOF
  "${BIN}" serve --config "${T}/live.yaml" --listen "127.0.0.1:${PORT}" --watch "${T}/live/incoming" --root "${T}/live" --backend xattr --auto-fix-tc --poll-interval 5s >"${T}/serve.log" 2>&1 &
  SERVER_PID=$!
  READY=0
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if curl -fsS -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/healthz" 2>/dev/null | grep -qx 200; then
      READY=1
      break
    fi
    sleep 0.3
  done
  check "live serve stays up" 'kill -0 "${SERVER_PID}"'
  check "GET /healthz returns HTTP 200" '[ "${READY}" -eq 1 ]'
  # Point a freshly rendered helper at the live daemon.
  render "${TPL}/resfork.sh.j2" "${T}/resfork-live.sh" "{\"resfork_bin\": \"${BIN}\", \"resfork_conf\": \"${T}/live.yaml\", \"resfork_path\": \"${T}/live\", \"resfork_watch\": \"${T}/live/incoming\", \"resfork_port\": ${PORT}}"
  check "helper check sees HTTP 200 from the live daemon" 'RESFORK_SKIP_SYSTEMD=1 bash "${T}/resfork-live.sh" check'
  check "v0.5.0 serve accepts a v0.2.0 config.yaml" 'grep -q "^listen:" "${T}/live.yaml" && ! grep -q "^read_only:" "${T}/live.yaml" && ! grep -q "^auth_token:" "${T}/live.yaml" && ! grep -q "^unar:" "${T}/live.yaml" && ! grep -q "^mdns:" "${T}/live.yaml" && ! grep -q "^max_upload_mb:" "${T}/live.yaml" && [ "${READY}" -eq 1 ]'
  kill "${SERVER_PID}" 2>/dev/null || true
  wait "${SERVER_PID}" 2>/dev/null || true
  SERVER_PID=""
  check "v0.5.0 serve accepts the generated config.yaml keys" '"${BIN}" serve --config "${T}/config.yaml" --listen "127.0.0.1:${PORT}" --watch "${T}/live/incoming" --root "${T}/live" --backend xattr --auto-fix-tc --poll-interval 5s --no-mdns >"${T}/serve-config.log" 2>&1 & SERVER_PID=$!; READY2=0; for _ in 1 2 3 4 5 6 7 8 9 10; do if curl -fsS -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/healthz" 2>/dev/null | grep -qx 200; then READY2=1; break; fi; sleep 0.3; done; [ "${READY2}" -eq 1 ]'
else
  skip "resfork binary not available"
fi

echo "== source fallback build"
if [ "${RESFORK_SKIP_SOURCE:-0}" = "1" ]
then
  skip "RESFORK_SKIP_SOURCE=1"
else
  render "${TPL}/install_resfork.sh.j2" "${T}/install-src.sh" "{\"resfork_bin\": \"${T}/src-prefix/resfork\", \"resfork_link\": \"${T}/src-prefix/resfork-link\", \"resfork_src\": \"${T}/src-build\", \"resfork_build_from_source\": true}"
  if bash "${T}/install-src.sh" >"${T}/source.log" 2>&1 && [ -x "${T}/src-prefix/resfork" ]
  then
    ok "source fallback builds resfork"
    check "source binary reports 0.5.0" '"${T}/src-prefix/resfork" version | grep -q "0.5.0"'
  else
    fail "source fallback builds resfork (see ${T}/source.log)"
    cat "${T}/source.log" || true
  fi
fi

echo
echo "RESFORK TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
