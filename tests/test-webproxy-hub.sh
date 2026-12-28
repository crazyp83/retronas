#!/bin/bash
# User-facing path for the Web Proxy Hub offline suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-webproxy-hub.sh" "$@"
