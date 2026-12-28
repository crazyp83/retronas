#!/bin/bash
# Wrapper so the requested tests/ path runs the maintainer multi-NIC firewalld suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
exec bash "${REPO}/scripts/maint/tests/test-firewalld-multinic.sh" "$@"
