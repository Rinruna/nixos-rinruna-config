#!/usr/bin/env bash
# Quit Plymouth only after the verbose feeder has sent the final real-progress
# update ("@P1000") and written its handoff marker.  A short render delay lets
# the determinate progress bar reach 100% on the retained last frame before
# plymouthd exits.  If no feeder/marker appears (theme disabled or broken),
# the wait is bounded so boot is never blocked.
set -u

PLY="${1:?}"
STATE_DIR="${NIXOS_VERBOSE_STATE_DIR:-/run/nixos-verbose-feed}"
READY_FILE="$STATE_DIR/ready-quit"

tries=0
while [ ! -e "$READY_FILE" ] && [ "$tries" -lt 15 ]; do
  sleep 0.02
  tries=$((tries + 1))
done

if [ -e "$READY_FILE" ]; then
  sleep 0.18
fi

exec "$PLY" quit --retain-splash
