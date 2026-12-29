#!/bin/bash
# Wrapper so the module test can be invoked as scripts/test-save-vault.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
exec bash "${HERE}/../tests/test-save-vault.sh" "$@"
