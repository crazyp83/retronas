#!/bin/bash
# Wrapper so tests/test-firewalld-multinic.sh runs the maintainer multi-NIC tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
