#!/bin/bash

#
# Menu wrapper for ROM Import DAT mode (see romimport-dat.sh)
# Source files are never deleted, the default mode copies.
#
# usage: romimport-dat-menu.sh <update|import|import-1g1r|link|test|report>
#

set -u

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh

ACTION=${1:-}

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
  *)
    echo "Unknown action, expected update, import, import-1g1r, link, test or report"
    PAUSE
    exit 1
    ;;
esac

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
