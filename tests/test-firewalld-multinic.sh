#!/bin/bash
# Wrapper so the suite can be invoked as tests/test-firewalld-multinic.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
