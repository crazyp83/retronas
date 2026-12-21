#!/bin/bash

#
# Menu wrapper for the optional ROM Import clean up (see romimport.sh -c / -C / -n)
# Nothing is deleted without typing DELETE at a prompt.
#
# usage: romimport-clean.sh <preview|clean|import>
#   preview  list the romimport files that are verified as imported, delete nothing
#   clean    offer to delete the romimport files that are verified as imported
#   import   import ROMs for every system, then offer to delete verified files
#

set -u

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh

ACTION=${1:-}

case ${ACTION} in
  preview)
    ARGS="-C -n"
    ;;
  clean)
    ARGS="-C"
    ;;
  import)
    ARGS="-c"
    ;;
  *)
    echo "Unknown action, expected preview, clean or import"
    PAUSE
    exit 1
    ;;
esac

if [ ! -x /opt/retronas/scripts/romimport.sh ]
then
  echo "ROM Import is not installed, please use the Install option first."
  PAUSE
  exit 1
fi

echo "Only files verified as imported (matching database hash and an identical"
echo "copy in the ROM folders) can be removed. Everything else is kept."
echo ""

DROP_ROOT /opt/retronas/scripts/romimport.sh ${ARGS}

PAUSE
