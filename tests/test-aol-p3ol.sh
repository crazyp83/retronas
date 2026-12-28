#!/bin/bash
# Wrapper so the module test can be invoked as tests/test-aol-p3ol.sh.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-aol-p3ol.sh" "$@"
