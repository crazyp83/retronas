#!/bin/bash
# Wrapper so the module test can be invoked as tests/test-retro-usenet.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../scripts/maint/tests/test-retro-usenet.sh" "$@"
