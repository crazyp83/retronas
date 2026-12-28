#!/bin/bash
# Wrapper for the multi-NIC firewalld suite used by module tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
