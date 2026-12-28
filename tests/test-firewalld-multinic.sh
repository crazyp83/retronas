#!/bin/bash
# Wrapper so the documented tests/ path runs the maintainer multi-NIC suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
