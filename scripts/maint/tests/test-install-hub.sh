#!/bin/bash
# Maintainer wrapper for the Install Hub offline tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../../../tests/test-install-hub.sh" "$@"
