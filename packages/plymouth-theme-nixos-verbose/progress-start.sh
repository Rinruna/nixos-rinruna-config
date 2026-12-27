#!/usr/bin/env bash
# Guaranteed first boot-progress seed for Plymouth.
#
# This one-shot unit is wanted by initrd-switch-root.target, so systemd's
# initrd isolate cleanup keeps it alive long enough to deliver the initial
# "@P<permille>" message.  The short-lived initrd log feeder may be stopped
# before it gets its own @P out, so this seed is the deterministic first
# update; it also stores the value in /run/nixos-verbose-feed/progress for
# the stage-2 feeder to inherit immediately.
set -u

PLY="${1:-plymouth}"
STATE_DIR="${NIXOS_VERBOSE_STATE_DIR:-/run/nixos-verbose-feed}"
PROGRESS_FILE="$STATE_DIR/progress"
PID_FILE="${NIXOS_VERBOSE_PID_FILE:-/run/plymouth/pid}"
BASE="${NIXOS_VERBOSE_BOOT_PROGRESS:-0}"

mkdir -p "$STATE_DIR" || exit 0

tries=0
while [ ! -e "$PID_FILE" ] && [ "$tries" -lt 50 ]; do
  sleep 0.02
  tries=$((tries + 1))
done
[ -e "$PID_FILE" ] || exit 0

PROGRESS="$BASE"
if ! [[ "$PROGRESS" =~ ^[0-9]+$ ]] || [ "$PROGRESS" -gt 1000 ]; then
  PROGRESS=0
fi
if [ -s "$PROGRESS_FILE" ]; then
  pv=$(<"$PROGRESS_FILE")
  if [[ "$pv" =~ ^[0-9]+$ ]] && [ "$pv" -ge 0 ] && [ "$pv" -le 1000 ]; then
    PROGRESS="$pv"
  fi
fi

tries=0
while ! "$PLY" display-message --text="@P$PROGRESS" >/dev/null 2>&1; do
  [ -e "$PID_FILE" ] || exit 0
  tries=$((tries + 1))
  [ "$tries" -ge 25 ] && exit 0
  sleep 0.02
done

# Never overwrite a larger value written concurrently by another feeder.
pv=""
[ -s "$PROGRESS_FILE" ] && pv=$(<"$PROGRESS_FILE")
if ! [[ "$pv" =~ ^[0-9]+$ ]] || [ "$pv" -lt "$PROGRESS" ]; then
  printf '%s\n' "$PROGRESS" > "$PROGRESS_FILE.tmp" && mv -f "$PROGRESS_FILE.tmp" "$PROGRESS_FILE"
fi

exit 0
