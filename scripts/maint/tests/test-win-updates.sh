#!/bin/bash
# Maintainer wrapper for tests/test-win-updates.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
exec bash "${REPO}/tests/test-win-updates.sh" "$@"
