#!/usr/bin/env bash
# Quit Plymouth only after the verbose feeder has sent the final real-progress
# update ("@P1000") and written its handoff marker.  Wait long enough for the
# feeder to finish sending the final log batch (up to 8 display-message calls)
# and @P1000 even on a slow single-vCPU boot, while keeping the wait bounded so
# boot is never blocked if the feeder/theme is broken.  A short render delay
# lets the determinate progress bar reach 100% on the retained last frame
# before plymouthd exits.
set -u

PLY="${1:?}"
STATE_DIR="${NIXOS_VERBOSE_STATE_DIR:-/run/nixos-verbose-feed}"
READY_FILE="$STATE_DIR/ready-quit"

tries=0
while [ ! -e "$READY_FILE" ] && [ "$tries" -lt 100 ]; do
  sleep 0.02
  tries=$((tries + 1))
done

if [ -e "$READY_FILE" ]; then
  sleep 0.25
fi

exec "$PLY" quit --retain-splash
