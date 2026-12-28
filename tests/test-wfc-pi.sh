#!/bin/bash
# Wrapper so `tests/test-wfc-pi.sh` runs the maintainer suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec "${HERE}/../scripts/maint/tests/test-wfc-pi.sh" "$@"
