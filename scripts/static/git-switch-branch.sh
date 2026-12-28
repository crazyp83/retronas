#!/bin/bash

_CONFIG=/opt/retronas/config/retronas.cfg
source $_CONFIG
source ${LIBDIR}/common.sh

# Image rebuilds are the update path in Docker, and gitops can be switched off by the user.
if [ -f "${USER_CONFIG}/disable_gitops" ] || RN_IN_DOCKER
then
    echo "Switching git branches is disabled here (Docker container or disable_gitops is set)."
    echo "Update the Docker image instead: git pull on the host, then docker compose up -d --build"
    PAUSE
    exit 0
fi

usage() {
    echo "usage: git-switch-branch.sh"
    echo "       git-switch-branch.sh --list"
    echo "       git-switch-branch.sh --branch NAME --yes"
}

switch_to() {
    local BRANCH="$1"
    if [ -z "${BRANCH}" ]
    then
        echo "branch name is required"
        exit 1
    fi
    cd /opt/retronas
    git clean -d -f
    git reset --hard
    git checkout "${BRANCH}" 1>/dev/null
    echo "Changed branched to ${BRANCH}, please restart RetroNAS (press CTRL-C key combination)"
    PAUSE
}

if [ "${1:-}" = "--list" ]
then
    cd /opt/retronas
    git fetch --prune origin &> /dev/null || true
    git branch --remotes | awk -F'/' '!/HEAD/{print $2}'
    exit 0
fi

if [ "${1:-}" = "--branch" ]
then
    BRANCH="${2:-}"
    if [ "${3:-}" != "--yes" ] && [ "${RETRONAS_NONINTERACTIVE:-0}" != "1" ]
    then
        echo "refusing to switch without --yes"
        exit 1
    fi
    switch_to "${BRANCH}"
    exit 0
fi

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]
then
    usage
    exit 0
fi

# Get Available branches
SELECT_BRANCH() {
  
    cd /opt/retronas

    # remove deleted remote branches from output
    git fetch --prune origin &> /dev/null

    PS3="Please select a branch ($OLDRNBRANCH): "
    select BRANCH in $(git branch --remotes | awk -F'/' '!/HEAD/{print $2}' ) exit
    do  

    [ "$BRANCH" == "exit" ] && echo "Exiting..." && exit 0

    read -r -p "Are you sure? [y/N]: " ANSWER

    case $ANSWER in
        y|Y)
        if [ ! -z "$BRANCH" ]
        then
            switch_to "$BRANCH"
        fi
        exit
        ;;
        *)  
        SELECT_BRANCH "$OLDRNBRANCH"
        ;;
    esac
    done
}

SELECT_BRANCH
