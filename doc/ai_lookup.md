# Shared AI Lookup (SearXNG + LiteLLM)

RetroNAS can share one online lookup service so LanDisc, PS2 OPL Artwork,
GameCube Swiss, Dial-in PPP, and other tools do not each run their own
SearXNG or LLM client.

Install from *Install > ai-lookup* (index 124), or:

```
ansible-playbook ansible/install_ai_lookup.yml
```

## Shared env contract

Every consumer reads `/etc/retronas/ai-lookup.env` (mode `0640`, group
`retronas`):

| Variable | Default | Meaning |
| --- | --- | --- |
| `RETRONAS_AI_LOOKUP_ENABLED` | `1` | `1` enabled, `0` disabled |
| `RETRONAS_AI_LOOKUP_MODE` | `existing` | `existing` or `local-docker` |
| `RETRONAS_SEARXNG_URL` | `http://127.0.0.1:8888` | SearXNG base URL |
| `RETRONAS_LLM_URL` | `http://127.0.0.1:4000/v1` | OpenAI-compatible / LiteLLM `/v1` URL |
| `RETRONAS_LLM_API_KEY` | empty | Optional bearer token. Never commit a real secret |
| `RETRONAS_LLM_MODEL` | `gpt-4o-mini` | Model name sent to the LLM |

If the file is missing, unreadable, or `RETRONAS_AI_LOOKUP_ENABLED` is not
`1`, consumers must skip online lookup.

## Shared CLI contract

Other modules should call the helper instead of speaking HTTP themselves:

```
/opt/retronas/bin/retronas-ai-lookup query "<prompt>" [--search "<searxng query>"] [--json]
```

The helper reads `/etc/retronas/ai-lookup.env`.

- Disabled or unconfigured: exit `2` and a clear message on stderr
- `--search` runs a SearXNG JSON search and adds the hits to the prompt
- Default output is the model answer as plain text
- `--json` prints `{"ok": true, "answer": "...", "model": "...", "search": [...]}`

Example for another module:

```
if /opt/retronas/bin/retronas-ai-lookup query \
    "Which DOS packet driver matches a 3Com 3C509?" \
    --search "3Com 3C509 DOS packet driver" \
    --json; then
  : # use the JSON answer
else
  : # lookup disabled, unconfigured, or the endpoints failed
fi
```

Do not hardcode API keys in module scripts. Read them from the env file
only if you must talk to the endpoints directly.

## Modes

### existing

Points the env file at a SearXNG and/or OpenAI-compatible / LiteLLM
endpoint that already exists on the LAN. Docker is not required.

```
retronas-ai-lookup configure --mode existing \
  --searxng-url http://192.168.1.10:8888 \
  --llm-url http://192.168.1.10:4000/v1 \
  --llm-model gpt-4o-mini
```

### local-docker

Writes a Compose stack under `/opt/retronas/etc/ai-lookup/` and manages it
with `retronas-ai-lookup.service`:

- SearXNG on `127.0.0.1:8888` with `format=json` enabled in `settings.yml`
- LiteLLM proxy on `127.0.0.1:4000` (OpenAI-compatible `/v1`)
- Random SearXNG secret and LiteLLM master key in `secrets.env` (mode `0600`)
- Optional upstream provider key from `retronas_ai_lookup_upstream_api_key`

Docker Engine and `docker compose` must already be installed. The ports
bind to localhost only, so they are not opened on the LAN firewall.

```
retronas-ai-lookup configure --mode local-docker --llm-model gpt-4o-mini
```

Set `retronas_ai_lookup_mode: "local-docker"` in `ansible/retronas_vars.yml`
and run the installer again if you want Ansible to deploy the stack.

## Helper commands

```
/opt/retronas/bin/retronas-ai-lookup status
/opt/retronas/bin/retronas-ai-lookup configure
/opt/retronas/bin/retronas-ai-lookup test
/opt/retronas/bin/retronas-ai-lookup enable
/opt/retronas/bin/retronas-ai-lookup disable
/opt/retronas/bin/retronas-ai-lookup start
/opt/retronas/bin/retronas-ai-lookup stop
/opt/retronas/bin/retronas-ai-lookup query "<prompt>" [--search "<q>"] [--json]
```

`test` checks SearXNG JSON search and LiteLLM `/v1/models` or `/health`.
`status` reports whether the API key is set and never prints the key.

Ansible defaults live in `ansible/retronas_vars.yml` as `retronas_ai_lookup_*`.

Tests: `scripts/test-ai-lookup.sh` and `scripts/maint/tests/test-ai-lookup.sh`.
