#!/bin/bash
# Wrapper so tests/test-mac-updates.sh runs the maintainer Mac updates tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-mac-updates.sh" "$@"
