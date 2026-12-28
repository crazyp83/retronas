#!/bin/bash

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh
MENU_NAME=tcpser-service

cd ${DIDIR}

rn_tcpser_status() {
  source $_CONFIG

  local MODE="${1}"
  READ_MENU_TDESC "${MENU_NAME}"
  MENU_ARRAY=(
    "Listen Port:" 1 5 "$LISTEN"  2 20 20 20
  )

  DLG_FORM "${MENU_TNAME}" "${MENU_ARRAY}" 8 "${MENU_BLURB}"

  [ ${#CHOICE[@]} -gt 0 ] && RN_SYSTEMD_$(echo ${MODE} | tr '[a-z]' '[A-Z]') tcpser@${CHOICE}.service
  PAUSE
}


if [ "${2:-}" = "--noninteractive" ] || [ "${1:-}" = "--noninteractive" ]
then
  MODE="${1}"
  LISTEN=""
  if [ "${1:-}" = "--noninteractive" ]
  then
    MODE="${4:-status}"
  fi
  shift || true
  while [ $# -gt 0 ]
  do
    case "$1" in
      --noninteractive) shift ;;
      --listen) LISTEN="${2:-}"; shift 2 ;;
      --mode) MODE="${2:-}"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [ -z "${LISTEN}" ]
  then
    echo "listen port is required"
    exit 1
  fi
  RN_SYSTEMD_$(echo "${MODE}" | tr '[a-z]' '[A-Z]') "tcpser@${LISTEN}.service"
  exit $?
fi

CLEAR
rn_tcpser_status "${1}"
