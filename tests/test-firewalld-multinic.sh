#!/bin/bash
# User-facing path for the multi-NIC firewalld suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-firewalld-multinic.sh" "$@"
