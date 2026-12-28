#!/bin/bash

#
# Menu wrapper for ROM Import DAT mode (see romimport-dat.sh)
# Source files are never deleted, the default mode copies.
#
# usage: romimport-dat-menu.sh <update|import|import-1g1r|link|test|report|hasheous>
#

set -u

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh

ACTION=${1:-}
YES=0
if [ "${2:-}" = "--yes" ] || [ "${1:-}" = "--yes" ]
then
  YES=1
fi
if [ "${1:-}" = "--yes" ]
then
  ACTION="${2:-}"
fi
if [ "${ACTION}" = "hasheous" ] && [ "${2:-}" = "--yes" ]
then
  YES=1
fi

case ${ACTION} in
  update)
    ARGS="-U"
    ;;
  import)
    ARGS=""
    ;;
  import-1g1r)
    ARGS="-1"
    ;;
  link)
    ARGS="-m link"
    ;;
  test)
    ARGS="-t"
    ;;
  report)
    ARGS="-n"
    ;;
  hasheous)
    ARGS="-H"
    ;;
  *)
    echo "Unknown action, expected update, import, import-1g1r, link, test, report or hasheous"
    PAUSE
    exit 1
    ;;
esac

if [ "${ACTION}" = "hasheous" ]
then
  # online and opt-in: say what is sent and ask first
  if [ ! -x /opt/retronas/scripts/romimport-dat.sh ] || [ ! -r /opt/retronas/scripts/romimport-dat-hasheous.py ]
  then
    echo "ROM Import DAT mode is not installed (or needs updating), please use the Install option first."
    PAUSE
    exit 1
  fi
  echo "Identify Unmatched (Hasheous)"
  echo ""
  echo "This looks up the files in romimport/input that no local DAT matches in the free"
  echo "Hasheous database (hasheous.org). It needs the internet and is online only."
  echo "Only file checksums (MD5, SHA1, CRC32) are sent, never file names or the files."
  echo "Your files are not changed. Results go to the screen and a CSV in romimport-dat/reports."
  echo ""
  if [ "${YES}" -eq 1 ]
  then
    HASHEOUS_OK=y
  elif [ "${RETRONAS_NONINTERACTIVE:-0}" = "1" ]
  then
    echo "Hasheous lookup needs --yes in non-interactive mode. Nothing was sent."
    exit 1
  else
    read -r -p "Continue? [y/N] " HASHEOUS_OK
  fi
  case "${HASHEOUS_OK}" in
    y|Y|yes|YES) ;;
    *) echo "Cancelled, nothing was sent."; PAUSE; exit 0 ;;
  esac
  echo ""
  DROP_ROOT /opt/retronas/scripts/romimport-dat.sh ${ARGS}
  PAUSE
  exit 0
fi

if [ ! -x /opt/retronas/scripts/romimport-dat.sh ] || [ ! -x /opt/retronas/bin/igir ]
then
  echo "ROM Import DAT mode is not installed, please use the Install option first."
  PAUSE
  exit 1
fi

echo "ROMs are matched against the DATs by checksum. Your source files are kept."
echo ""

DROP_ROOT /opt/retronas/scripts/romimport-dat.sh ${ARGS}

PAUSE
