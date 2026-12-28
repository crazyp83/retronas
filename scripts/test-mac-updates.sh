#!/bin/bash
# Wrapper so scripts/test-mac-updates.sh runs the maintainer Mac updates tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/maint/tests/test-mac-updates.sh" "$@"
