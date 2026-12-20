#!/bin/bash
# Healthy when systemd is up. "degraded" is normal in a container.

state="$(systemctl is-system-running 2>/dev/null || true)"
case "${state}" in
  running|degraded)
    exit 0
    ;;
  *)
    exit 1
    ;;
esac
