#!/bin/bash

set -u

GITREPO='https://github.com/retronas/retronas.git'
GITBRANCH=''
FORCE=0
TARGET=/opt/retronas

MYID=$( whoami )

_usage() {
  echo "Usage $0" 
  echo "-h this help"
  echo "-o override git repo to install from (URL)"
  echo "-b branch to check out after cloning (e.g. testing)"
  echo "-f force re-installation (EXPERT)"
  exit 0
}

if [ "${MYID}" != "root" ]
then
  echo "This script needs to be run as sudo/root"
  echo "Please re-run:"
  echo "sudo $0"
  exit 1
fi

OPTSTRING="fho:b:"
while getopts $OPTSTRING ARG
do
  case $ARG in
    h)
      _usage
      ;;
    o)
      GITREPO="${OPTARG}"
      ;;
    b)
      GITBRANCH="${OPTARG}"
      ;;
    f)
      FORCE=1
      ;;
  esac
done

# handle existing installations
[ -f ${TARGET}/.git/config ] && [ $FORCE -eq 0 ] && echo "Existing installation pass -f to overwrite" && exit 1
[ -f ${TARGET}/.git/config ] && [ $FORCE -eq 1 ] && echo "Installation exists, -f passed, removing" && rm -rf "${TARGET}/"


echo
echo "Updating repo cache..."
apt update

echo
echo "Installing necessary tools..."
apt install -y ansible git dialog jq pandoc lynx sudo

if [ ! -f ${TARGET}/.git/config ]
then
  echo
  echo "Downloading RetroNAS...from ${GITREPO}"
  cd /opt
  if [ -n "${GITBRANCH}" ]
  then
    git clone --branch "${GITBRANCH}" "$GITREPO" "${TARGET}"
  else
    git clone "$GITREPO" "${TARGET}"
  fi
  CLONE_RC=$?

  if [ ${CLONE_RC} -eq 0 ]
  then
    chmod a+x /opt/retronas/retronas.sh

    # docs
    if [ ! -f ${TARGET}/doc/.git/config ]
    then
      echo "Downloading RetroNAS documentation ...from https://github.com/retronas/retronas.wiki.git"
      if [ -d "${TARGET}/doc" ] && [ -n "$(ls -A "${TARGET}/doc" 2>/dev/null)" ]
      then
        # Keep module docs already in the tree (for example doc/retro_irc.md).
        WIKI_TMP=$(mktemp -d)
        git clone https://github.com/retronas/retronas.wiki.git "${WIKI_TMP}/wiki"
        mkdir -p "${TARGET}/doc"
        cp -a "${WIKI_TMP}/wiki/." "${TARGET}/doc/"
        rm -rf "${WIKI_TMP}"
      else
        git clone https://github.com/retronas/retronas.wiki.git  ${TARGET}/doc
      fi
    fi

    #installing a simple starup script
    cp /opt/retronas/dist/retronas /usr/local/bin/retronas
    chmod a+x /usr/local/bin/retronas

    echo
    echo "All done.  You can now run the RetroNAS config tool with the following command:"
    echo
    echo "retronas"
    echo
  else
    echo "Installation FAILED, check previous messages"
    exit 1
  fi
fi
