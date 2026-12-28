#!/bin/bash
# Wrapper so maintainer test runs find the mergerfs suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
exec bash "${REPO}/tests/test-mergerfs.sh" "$@"
