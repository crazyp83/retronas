#!/bin/bash
# Wrapper so `scripts/test-ai-lookup.sh` runs the maintainer AI lookup tests.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/maint/tests/test-ai-lookup.sh" "$@"
