#!/bin/bash
# Wrapper so maintainer test runners find the hub suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../../../tests/test-legacy-os-updates.sh" "$@"
