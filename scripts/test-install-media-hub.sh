#!/bin/bash
# Wrapper so docs that mention scripts/test-install-media-hub.sh still work.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../tests/test-install-hub.sh" "$@"
