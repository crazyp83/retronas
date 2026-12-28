#!/bin/bash
# Wrapper so docs that mention tests/test-firewalld-multinic.sh still work.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
