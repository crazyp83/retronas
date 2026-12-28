#!/bin/bash
# Wrapper so the requested tests/ path runs the RetroNAS multi-NIC firewalld suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
