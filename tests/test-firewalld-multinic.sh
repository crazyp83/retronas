#!/bin/bash
#
# Wrapper so the requested tests/ path runs the RetroNAS multi-NIC firewalld
# maintainer suite. The real checks live in scripts/maint/tests/.
#
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
exec bash "${REPO}/scripts/maint/tests/test-firewalld-multinic.sh" "$@"
