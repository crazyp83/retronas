#!/bin/bash

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh
cd ${DIDIR}

CLEAR

if [ "${1:-}" = "--system" ]
then
  SYSTEM="${2:-}"
  if [ -z "${SYSTEM}" ]
  then
    echo "system id is required"
    exit 1
  fi
  if [ ! -x /opt/retronas/scripts/romimport-dat.sh ]
  then
    echo "ROM Import DAT mode is not installed, please use the Install option first."
    exit 1
  fi
  DROP_ROOT /opt/retronas/scripts/romimport-dat.sh -s "${SYSTEM}"
  exit $?
fi

# Pick one system from the DAT map and import it (copy mode, nothing is deleted)
rn_import_dat_system() {

  if [ ! -x /opt/retronas/scripts/romimport-dat.sh ]
  then
    echo "ROM Import DAT mode is not installed, please use the Install option first."
    PAUSE
    EXIT_OK
  fi

  local -a MENU_ARRAY=()
  local LINE SYS I=1
  while read -r LINE
  do
    [[ "${LINE}" == id:* ]] || continue
    SYS="$(echo "${LINE}" | awk '{print $2}' | tr -d ',')"
    [ -z "${SYS}" ] && continue
    MENU_ARRAY+=("${SYS}" "")
  done < <(/opt/retronas/scripts/romimport-dat.sh -l)

  local CHOICE
  CHOICE=$(dialog \
    --backtitle "${APPNAME}" \
    --title "${APPNAME} Import ROM by System (DAT mode)" \
    --clear \
    --no-shadow \
    --menu "Choose a system to import with igir and DATs" ${MW} ${MH} 15 \
    "${MENU_ARRAY[@]}" 2>&1 >/dev/tty)

  if [ -n "${CHOICE}" ]
  then
    CLEAR
    DROP_ROOT /opt/retronas/scripts/romimport-dat.sh -s "${CHOICE}"
    PAUSE
  fi
  EXIT_OK
}

rn_import_dat_system
