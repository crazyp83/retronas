#!/bin/bash
# Wrapper so `tests/test-firewalld-multinic.sh` runs the maintainer suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
