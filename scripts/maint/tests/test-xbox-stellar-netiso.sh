#!/bin/bash
# Wrapper so the maintainer test directory runs the Stellar NetISO suite.
HERE="$(cd "$(dirname "$0")" && pwd)"
exec "${HERE}/../../../tests/test-xbox-stellar-netiso.sh" "$@"
