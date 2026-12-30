#!/bin/bash
#
# Non-interactive Computers/ import helper for the terminal menu and Cockpit.
# Default is dry-run. Pass --apply to hardlink.
#
# usage: computers-import.sh [dry-run|apply|verify]
#

set -u

_CONFIG=/opt/retronas/config/retronas.cfg
if [ -f "${_CONFIG}" ]
then
  # shellcheck disable=SC1091
  source "${_CONFIG}"
  # shellcheck disable=SC1091
  source "${LIBDIR}/common.sh"
fi

ACTION="${1:-dry-run}"
HELPER="${RETRONAS_ROOT:-/opt/retronas}/bin/retronas-computers-import"
if [ ! -x "${HELPER}" ]
then
  HELPER="$(cd "$(dirname "$0")/../.." && pwd)/bin/retronas-computers-import"
fi

run_helper() {
  if [ -x "${HELPER}" ]
  then
    "${HELPER}" "$@"
  else
    python3 "$(cd "$(dirname "$0")/../.." && pwd)/scripts/computers_import.py" "$@"
  fi
}

case "${ACTION}" in
  dry-run|preview|"")
    run_helper
    ;;
  apply|import)
    run_helper --apply
    ;;
  verify)
    run_helper --verify-dat
    ;;
  apply-verify)
    run_helper --apply --verify-dat
    ;;
  *)
    echo "Usage: $0 [dry-run|apply|verify|apply-verify]"
    exit 1
    ;;
esac

if [ -z "${RNSYSTEMD:-}" ] && [ -n "${PAUSE:-}" ]
then
  PAUSE
fi
