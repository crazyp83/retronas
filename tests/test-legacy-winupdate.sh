#!/bin/bash
# Compatibility wrapper for the original Legacy Windows Update Mirror test name.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/test-win-updates.sh" "$@"
