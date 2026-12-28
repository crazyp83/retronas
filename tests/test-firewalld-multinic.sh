#!/bin/bash
# Wrapper so tests/test-firewalld-multinic.sh matches the documented path.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
