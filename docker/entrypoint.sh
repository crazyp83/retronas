#!/bin/bash
# RetroNAS Docker entrypoint: bootstrap users/config, then start systemd or a command.

set -euo pipefail

/opt/retronas/docker/bootstrap.sh

if [ "$#" -eq 0 ]; then
  set -- /lib/systemd/systemd
fi

exec "$@"
