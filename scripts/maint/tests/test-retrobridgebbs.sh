#!/bin/bash
# Wrapper: the RetroBridgeBBS suite lives at tests/test-retrobridgebbs.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../../../tests/test-retrobridgebbs.sh" "$@"
