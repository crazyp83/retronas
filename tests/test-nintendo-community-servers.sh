#!/bin/bash
# Wrapper so the requested tests/ path runs the maintainer suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-nintendo-community-servers.sh" "$@"
