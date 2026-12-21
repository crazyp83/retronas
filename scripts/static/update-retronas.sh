#!/bin/bash

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh

# Image rebuilds are the update path in Docker, and gitops can be switched off by the user.
if [ -f "${USER_CONFIG}/disable_gitops" ] || RN_IN_DOCKER
then
    echo "Updating RetroNAS with git is disabled here (Docker container or disable_gitops is set)."
    echo "Update the Docker image instead: git pull on the host, then docker compose up -d --build"
    PAUSE
    exit 0
fi

cd ${RNDIR}

git config pull.rebase false
git reset --hard HEAD
git pull

PAUSE
