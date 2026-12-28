#!/bin/bash
#
# Maintainer test for the shared AI lookup module: YAML / JSON, Ansible
# syntax, Jinja2 rendering, env contract, existing and local-docker modes,
# helper CLI (including query), and menu JSON.
#
#   PYTHON=/path/to/python3 ANSIBLE_PLAYBOOK=/path/to/ansible-playbook \
#     scripts/maint/tests/test-ai-lookup.sh
#
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
TPL="${REPO}/ansible/templates/install_ai_lookup"
PLAY="${REPO}/ansible/install_ai_lookup.yml"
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

render() {
  "${PYTHON}" - "$1" "$2" "${3:-{\}}" <<'PY'
import json, sys, jinja2
src, dest, extra = sys.argv[1:4]
ctx = dict(
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    retronas_root="/opt/retronas",
    ai_lookup_enabled=True,
    ai_lookup_mode="existing",
    ai_lookup_env="/etc/retronas/ai-lookup.env",
    ai_lookup_dir="/opt/retronas/etc/ai-lookup",
    ai_lookup_searxng_url="http://127.0.0.1:8888",
    ai_lookup_llm_url="http://127.0.0.1:4000/v1",
    ai_lookup_llm_api_key="",
    ai_lookup_llm_model="gpt-4o-mini",
    ai_lookup_upstream_api_key="",
    ai_lookup_upstream_api_base="",
    ai_lookup_searxng_port=8888,
    ai_lookup_llm_port=4000,
    ai_lookup_searxng_image="searxng/searxng:latest",
    ai_lookup_litellm_image="ghcr.io/berriai/litellm:main-stable",
    ai_lookup_searxng_secret="test-searxng-secret",
    ai_lookup_master_key="sk-retronas-test",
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
check "defaults file is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${REPO}/ansible/retronas_vars.yml.default"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "ai_lookup menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/ai_lookup.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
for extra in (\"ai-lookup.env\", \"compose.yml\", \"settings.yml\", \"config.yaml\", \"secrets.env\"):
    assert os.path.exists(\"${TPL}/\" + extra + \".j2\"), extra
"'

echo "== render default vars"
check "ai-lookup.env renders"            'render "${TPL}/ai-lookup.env.j2" "${T}/ai-lookup.env"'
check "compose.yml renders"              'render "${TPL}/compose.yml.j2" "${T}/compose.yml"'
check "settings.yml renders"             'render "${TPL}/settings.yml.j2" "${T}/settings.yml"'
check "config.yaml renders"              'render "${TPL}/config.yaml.j2" "${T}/config.yaml"'
check "secrets.env renders"              'render "${TPL}/secrets.env.j2" "${T}/secrets.env"'
check "retronas-ai-lookup renders"       'render "${TPL}/retronas-ai-lookup.j2" "${T}/retronas-ai-lookup"'
check "service unit renders"             'render "${TPL}/retronas-ai-lookup.service.j2" "${T}/retronas-ai-lookup.service"'
check "default vars mention AI lookup" \
  'grep -q "retronas_ai_lookup_mode: \"existing\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_ai_lookup_llm_model: \"gpt-4o-mini\"" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_ai_lookup_searxng_url: \"http://127.0.0.1:8888\"" "${REPO}/ansible/retronas_vars.yml.default"'
check "playbook uses distinct local var names" \
  '! grep -E "retronas_ai_lookup_[a-z_]+: \"\{\{ retronas_ai_lookup_" "${PLAY}" && grep -q "ai_lookup_mode:" "${PLAY}"'
check "defaults do not contain a real API key" \
  'grep -q "retronas_ai_lookup_llm_api_key: \"\"" "${REPO}/ansible/retronas_vars.yml.default" && ! grep -E "sk-[A-Za-z0-9]{20,}" "${REPO}/ansible/retronas_vars.yml.default"'

echo "== rendered contract"
check "env file has the shared keys" \
  'grep -q "^RETRONAS_AI_LOOKUP_ENABLED=1" "${T}/ai-lookup.env" && grep -q "^RETRONAS_SEARXNG_URL=http://127.0.0.1:8888" "${T}/ai-lookup.env" && grep -q "^RETRONAS_LLM_URL=http://127.0.0.1:4000/v1" "${T}/ai-lookup.env" && grep -q "^RETRONAS_LLM_API_KEY=$" "${T}/ai-lookup.env" && grep -q "^RETRONAS_LLM_MODEL=gpt-4o-mini" "${T}/ai-lookup.env"'
check "compose.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/compose.yml"'
check "settings.yml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/settings.yml"'
check "config.yaml is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${T}/config.yaml"'
check "compose binds SearXNG and LiteLLM to localhost" \
  'grep -q "127.0.0.1:8888:8080" "${T}/compose.yml" && grep -q "127.0.0.1:4000:4000" "${T}/compose.yml"'
check "SearXNG settings enable JSON format" \
  'grep -q "formats:" "${T}/settings.yml" && grep -q -- "- json" "${T}/settings.yml"'
check "LiteLLM config uses the default model and env master key" \
  'grep -q "gpt-4o-mini" "${T}/config.yaml" && grep -q "LITELLM_MASTER_KEY" "${T}/config.yaml"'
check "service unit manages docker compose" \
  'grep -q "docker compose -f /opt/retronas/etc/ai-lookup/compose.yml" "${T}/retronas-ai-lookup.service" && grep -q "^ExecStop=.* down" "${T}/retronas-ai-lookup.service"'
check "service Requires docker.service" 'grep -q "Requires=docker.service" "${T}/retronas-ai-lookup.service"'
check "helper bash -n" 'bash -n "${T}/retronas-ai-lookup"'
check "helper documents the shared query contract" \
  'grep -q "query" "${T}/retronas-ai-lookup" && grep -q -- "--search" "${T}/retronas-ai-lookup" && grep -q -- "--json" "${T}/retronas-ai-lookup"'

echo "== syntax"
check "playbook uses ansible.builtin.shell for docker checks" \
  'grep -q "ansible.builtin.shell" "${PLAY}" && ! grep -n "ansible.builtin.command:.*command -v" "${PLAY}"'
check "playbook supports existing and local-docker" \
  'grep -q "existing" "${PLAY}" && grep -q "local-docker" "${PLAY}"'
check "playbook writes env mode 0640 group retronas" \
  'grep -q "mode: \"0640\"" "${PLAY}" && grep -q "retronas_group" "${PLAY}"'
check "playbook does not hardcode a real API key" \
  '! grep -E "sk-[A-Za-z0-9]{20,}" "${PLAY}"'
if command -v "${ANSIBLE_PLAYBOOK}" >/dev/null 2>&1 || [ -x "${ANSIBLE_PLAYBOOK}" ]; then
  STUB=""
  if [ ! -f "${REPO}/ansible/retronas_vars.yml" ]; then
    cp "${REPO}/ansible/retronas_vars.yml.default" "${REPO}/ansible/retronas_vars.yml"
    STUB=1
  fi
  check "ansible-playbook --syntax-check" '(cd "${REPO}/ansible" && "${ANSIBLE_PLAYBOOK}" --syntax-check install_ai_lookup.yml >/dev/null 2>"${T}/syntax.err" || { cat "${T}/syntax.err"; false; })'
  if [ -n "${STUB}" ]; then
    rm -f "${REPO}/ansible/retronas_vars.yml"
  fi
else
  skip "ansible-playbook not found"
fi
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck helper" 'shellcheck -S warning -e SC2034 "${T}/retronas-ai-lookup"'
  check "shellcheck this test" 'shellcheck -S warning -e SC2034,SC2016 "${HERE}/test-ai-lookup.sh"'
else
  skip "shellcheck not installed"
fi
if command -v systemd-analyze >/dev/null 2>&1; then
  check "systemd-analyze verify (no unit syntax errors)" '! systemd-analyze verify "${T}/retronas-ai-lookup.service" 2>&1 | grep -iE "unknown (key|section)|bad|invalid|failed to parse"'
else
  skip "systemd-analyze not installed"
fi

echo "== helper CLI"
RN_ROOT="${T}/opt/retronas"
ENV_DIR="${T}/etc/retronas"
STACK="${T}/stack"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${ENV_DIR}" "${STACK}"
"${PYTHON}" - "${TPL}/retronas-ai-lookup.j2" "${RN_ROOT}/bin/retronas-ai-lookup" "${ENV_DIR}" "${STACK}" <<'PY'
import sys, jinja2
src, dest, envdir, stack = sys.argv[1:5]
ctx = dict(
    retronas_root="/opt/retronas",
    retronas_group="retronas",
    ai_lookup_env=envdir + "/ai-lookup.env",
    ai_lookup_dir=stack,
    ai_lookup_mode="existing",
    ai_lookup_searxng_url="http://127.0.0.1:8888",
    ai_lookup_llm_url="http://127.0.0.1:4000/v1",
    ai_lookup_llm_model="gpt-4o-mini",
    ai_lookup_searxng_port=8888,
    ai_lookup_llm_port=4000,
    ai_lookup_searxng_image="searxng/searxng:latest",
    ai_lookup_litellm_image="ghcr.io/berriai/litellm:main-stable",
)
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
chmod 0755 "${RN_ROOT}/bin/retronas-ai-lookup"
cp "${RN_ROOT}/bin/retronas-ai-lookup" "${RN_ROOT}/scripts/ai-lookup.sh"
helper() {
  AI_LOOKUP_SKIP_SYSTEMD=1 AI_LOOKUP_SKIP_DOCKER=1 \
  RETRONAS_AI_LOOKUP_ENV="${ENV_DIR}/ai-lookup.env" \
  RETRONAS_AI_LOOKUP_DIR="${STACK}" \
  RETRONAS_AI_LOOKUP_GROUP="$(id -gn)" \
    bash "${RN_ROOT}/bin/retronas-ai-lookup" "$@"
}

OUT="$(helper status status 2>&1)" || true
check "status status runs status" 'echo "${OUT}" | grep -q "RetroNAS AI lookup"'
check "status reports missing env before configure" 'echo "${OUT}" | grep -q "missing"'
OUT="$(printf '\n' | helper status status pause 2>&1)" || true
check "status status pause waits for Enter" 'echo "${OUT}" | grep -q "Press Enter to continue"'

set +e
OUT="$(helper query "what driver?" 2>&1)"
RC=$?
set -e
check "query fails when unconfigured" '[ "${RC}" -eq 2 ] && echo "${OUT}" | grep -qi "not configured"'

echo "== existing mode"
helper configure --mode existing \
  --searxng-url "http://127.0.0.1:18888" \
  --llm-url "http://127.0.0.1:14000/v1" \
  --llm-api-key "test-key-not-real" \
  --llm-model "gpt-4o-mini" >/dev/null
check "existing configure writes the env contract" \
  'grep -q "^RETRONAS_AI_LOOKUP_MODE=existing" "${ENV_DIR}/ai-lookup.env" && grep -q "^RETRONAS_SEARXNG_URL=http://127.0.0.1:18888" "${ENV_DIR}/ai-lookup.env" && grep -q "^RETRONAS_LLM_URL=http://127.0.0.1:14000/v1" "${ENV_DIR}/ai-lookup.env" && grep -q "^RETRONAS_LLM_MODEL=gpt-4o-mini" "${ENV_DIR}/ai-lookup.env"'
MODE="$(stat -c %a "${ENV_DIR}/ai-lookup.env")"
check "env file mode is 0640" '[ "${MODE}" = "640" ]'
OUT="$(helper status 2>&1)" || true
check "status never prints the API key" 'echo "${OUT}" | grep -q "LLM API key:     set" && ! echo "${OUT}" | grep -q "test-key-not-real"'
check "existing mode does not require a compose file" '[ ! -f "${STACK}/compose.yml" ]'

echo "== local-docker mode"
helper configure --mode local-docker --llm-model "gpt-4o-mini" --upstream-api-key "upstream-not-real" >/dev/null
check "local-docker writes compose, SearXNG JSON settings, and LiteLLM config" \
  '[ -f "${STACK}/compose.yml" ] && [ -f "${STACK}/searxng/settings.yml" ] && [ -f "${STACK}/litellm/config.yaml" ] && [ -f "${STACK}/secrets.env" ]'
check "local-docker compose binds localhost ports" \
  'grep -q "127.0.0.1:8888:8080" "${STACK}/compose.yml" && grep -q "127.0.0.1:4000:4000" "${STACK}/compose.yml"'
check "local-docker SearXNG enables JSON" 'grep -q -- "- json" "${STACK}/searxng/settings.yml"'
check "local-docker secrets are mode 0600" '[ "$(stat -c %a "${STACK}/secrets.env")" = "600" ]'
check "local-docker env points at localhost defaults" \
  'grep -q "^RETRONAS_AI_LOOKUP_MODE=local-docker" "${ENV_DIR}/ai-lookup.env" && grep -q "^RETRONAS_SEARXNG_URL=http://127.0.0.1:8888" "${ENV_DIR}/ai-lookup.env" && grep -q "^RETRONAS_LLM_URL=http://127.0.0.1:4000/v1" "${ENV_DIR}/ai-lookup.env"'
check "local-docker generated a master key without printing it in status" \
  'grep -q "^LITELLM_MASTER_KEY=sk-retronas-" "${STACK}/secrets.env" && ! helper status | grep -q "sk-retronas-"'
OUT="$(helper start 2>&1)" || true
check "start skips docker in offline test" 'echo "${OUT}" | grep -qi "skipped\\|Started"'
OUT="$(helper stop 2>&1)" || true
check "stop skips docker in offline test" 'echo "${OUT}" | grep -qi "skipped\\|Stopped\\|no local stack"'

echo "== enable / disable / query"
helper disable >/dev/null
set +e
OUT="$(helper query "hello" 2>&1)"
RC=$?
set -e
check "query fails when disabled" '[ "${RC}" -eq 2 ] && echo "${OUT}" | grep -qi "disabled"'
helper enable >/dev/null
check "enable sets RETRONAS_AI_LOOKUP_ENABLED=1" 'grep -q "^RETRONAS_AI_LOOKUP_ENABLED=1" "${ENV_DIR}/ai-lookup.env"'

# Point the helper at mock SearXNG + LiteLLM servers.
helper configure --mode existing \
  --searxng-url "http://127.0.0.1:18888" \
  --llm-url "http://127.0.0.1:14000/v1" \
  --llm-api-key "test-key-not-real" \
  --llm-model "gpt-4o-mini" >/dev/null

"${PYTHON}" - <<'PY' &
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

class Searx(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/search") and "format=json" in self.path:
            body = json.dumps({
                "query": "retronas",
                "results": [{"title": "3C509 driver", "url": "http://example.test/3c509", "content": "DOS packet driver"}],
            }).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def log_message(self, fmt, *args):
        pass

class Llm(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path in ("/v1/models", "/health"):
            body = json.dumps({"data": [{"id": "gpt-4o-mini"}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def do_POST(self):
        if self.path == "/v1/chat/completions":
            length = int(self.headers.get("Content-Length", "0"))
            self.rfile.read(length)
            body = json.dumps({
                "choices": [{"message": {"content": "Use the 3C509 packet driver."}}]
            }).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def log_message(self, fmt, *args):
        pass

HTTPServer(("127.0.0.1", 18888), Searx).serve_forever()
PY
SEARX_PID=$!
"${PYTHON}" - <<'PY' &
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

class Llm(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path in ("/v1/models", "/health"):
            body = json.dumps({"data": [{"id": "gpt-4o-mini"}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def do_POST(self):
        if self.path == "/v1/chat/completions":
            length = int(self.headers.get("Content-Length", "0"))
            self.rfile.read(length)
            body = json.dumps({
                "choices": [{"message": {"content": "Use the 3C509 packet driver."}}]
            }).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_error(404)
    def log_message(self, fmt, *args):
        pass

HTTPServer(("127.0.0.1", 14000), Llm).serve_forever()
PY
LLM_PID=$!
SERVER_PID="${SEARX_PID}"
cleanup_servers() {
  kill "${SEARX_PID}" "${LLM_PID}" 2>/dev/null || true
  wait "${SEARX_PID}" 2>/dev/null || true
  wait "${LLM_PID}" 2>/dev/null || true
}
trap 'cleanup_servers; rm -rf "${T}"' EXIT

for _ in $(seq 1 40); do
  if "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:18888/search?q=retronas&format=json', timeout=1)" 2>/dev/null \
     && "${PYTHON}" -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:14000/v1/models', timeout=1)" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

OUT="$(helper test 2>&1)" || true
check "test verifies SearXNG JSON and LiteLLM models" 'echo "${OUT}" | grep -q "AI lookup test passed"'
OUT="$(helper query "Which DOS driver?" --search "3Com 3C509" 2>&1)" || true
check "query returns the model answer" 'echo "${OUT}" | grep -q "3C509 packet driver"'
OUT="$(helper query "Which DOS driver?" --search "3Com 3C509" --json 2>&1)" || true
check "query --json returns ok/answer/search" \
  'echo "${OUT}" | "${PYTHON}" -c "import json,sys; d=json.load(sys.stdin); assert d[\"ok\"] is True; assert \"3C509\" in d[\"answer\"]; assert d[\"search\"]"'

echo "== menu JSON"
t_menu() {
  "${PYTHON}" - "${REPO}" <<'PY'
import json, os, sys
repo = sys.argv[1]
items = json.load(open(repo + "/config/menu/install.json"))["menu"]["items"]
matches = [i for i in items if i["id"] == "ai_lookup"]
assert len(matches) == 1, matches
assert matches[0]["index"] == "124", matches[0]
assert matches[0]["type"] == "dialog" and matches[0]["command"] == "ai_lookup", matches[0]
idx = [i["index"] for i in items]
assert len(set(idx)) == len(idx), "duplicate index in install.json"
assert idx == ["%03d" % n for n in range(1, len(idx) + 1)], "indexes are not 001..NNN"
sub = json.load(open(repo + "/config/menu/ai_lookup.json"))["menu"]
assert sub["id"] == "ai_lookup"
inst = [i for i in sub["items"] if i["type"] == "install"]
assert inst and inst[0]["command"] == "ai_lookup"
assert os.path.exists(repo + "/ansible/install_ai_lookup.yml")
scripts = [i for i in sub["items"] if i["type"] == "script"]
wanted = {"status pause", "configure --interactive pause", "test pause", "enable pause", "disable pause", "start pause", "stop pause"}
got = {i["args"] for i in scripts}
assert wanted <= got, got
PY
}
check "install.json index 124 and ai_lookup.json" t_menu
check "docs describe the shared CLI and env contract" \
  'grep -q "retronas-ai-lookup query" "${REPO}/doc/ai_lookup.md" && grep -q "RETRONAS_AI_LOOKUP_ENABLED" "${REPO}/doc/ai_lookup.md" && grep -q "LanDisc" "${REPO}/doc/ai_lookup.md"'
check "README documents AI lookup" \
  'grep -q "Optional: Shared AI Lookup" "${REPO}/README.md" && grep -q "test-ai-lookup.sh" "${REPO}/README.md" && grep -q "124" "${REPO}/README.md"'

echo
echo "AI LOOKUP TEST RESULT: ${PASS} passed, ${FAIL} failed, ${SKIP} skipped"
[ "${FAIL}" -eq 0 ]
