#!/usr/bin/env bash
# Feed real systemd-journal boot lines into the nixos-verbose Plymouth theme.
#
# Protocol sent through `plymouth display-message`:
#   "@L" + style letter + one sanitized, width-clipped UTF-8 log line
#   style letters: n normal, d dim, w warning, e error, o ok, a accent
#   "@T" + /proc/uptime in centiseconds (clock for the log pacing on machines
#   where Plymouth refreshes well below 50 fps)
#   "@P" + real boot progress in permille (0..1000), derived from actual
#   journal milestone events and kept monotonic across initrd -> stage2
#
# The journal cursor and bookkeeping live in /run/nixos-verbose-feed so the
# initrd feeder and the real-root feeder continue from the same place across
# switch-root.  Display-message payloads stay well under Plymouth's 255-byte
# limit because gawk clips every line to 112 terminal columns (ASCII 1 column,
# every other valid UTF-8 code point 2 columns, invalid bytes -> '?'), which
# bounds the payload at 227 bytes even for four-byte code points.
set -u
# Byte-oriented C locale: gawk's UTF-8 decoder and the byte tables below never
# depend on a locale archive being present in the initrd.
export LC_ALL=C LANG=C

STATE_DIR="${NIXOS_VERBOSE_STATE_DIR:-/run/nixos-verbose-feed}"
CURSOR_FILE="$STATE_DIR/cursor"
ERR_FILE="$STATE_DIR/journal.err"
TAIL_FILE="$STATE_DIR/tail"
PROGRESS_FILE="$STATE_DIR/progress"
READY_FILE="$STATE_DIR/ready-quit"
PLY="${NIXOS_VERBOSE_PLYMOUTH:-plymouth}"
GAWK="${NIXOS_VERBOSE_GAWK:-gawk}"
JOURNALCTL="${NIXOS_VERBOSE_JOURNALCTL:-journalctl}"
PID_FILE="${NIXOS_VERBOSE_PID_FILE:-/run/plymouth/pid}"
LIVENESS="${NIXOS_VERBOSE_LIVENESS:-1}"
INITIAL_LINES="${NIXOS_VERBOSE_INITIAL_LINES:-31}"
INITIAL_FETCH_LINES="${NIXOS_VERBOSE_INITIAL_FETCH_LINES:-$((INITIAL_LINES * 3))}"
MAX_POLL_LINES="${NIXOS_VERBOSE_MAX_POLL_LINES:-8}"
TAIL_LINES="${NIXOS_VERBOSE_TAIL_LINES:-40}"
POLL_INTERVAL="${NIXOS_VERBOSE_POLL_INTERVAL:-0.04}"
BOOT_PROGRESS="${NIXOS_VERBOSE_BOOT_PROGRESS:-70}"

AWK_PROG='
function clip(s,    i, n, b1, b2, b3, b4, ok, len, ch, cw, out, safe, w, lim) {
  # Drop OSC/CSI escape sequences, then turn any remaining control characters
  # into spaces.  Journal payloads can contain arbitrary bytes from daemons.
  gsub(/\033\][^\007\033]*(\007|\033\\)/, "", s)
  gsub(/\033\[[0-9;?]*[ -\/]*[@-~]/, "", s)
  gsub(/\033[()][0-9A-Za-z]/, "", s)
  gsub(/[[:cntrl:]]/, " ", s)
  lim = 112
  n = length(s)
  out = ""
  safe = ""
  w = 0
  i = 1
  while (i <= n) {
    b1 = B[substr(s, i, 1)] + 0
    ok = 0
    if (b1 < 128) {
      ch = (b1 >= 32 && b1 != 127) ? substr(s, i, 1) : " "
      len = 1; cw = 1; ok = 1
    } else if (b1 >= 194 && b1 <= 223) {
      if (i + 1 <= n) {
        b2 = B[substr(s, i + 1, 1)] + 0
        if (b2 >= 128 && b2 <= 191) {
          ch = substr(s, i, 2); len = 2; cw = 2; ok = 1
        }
      }
    } else if (b1 >= 224 && b1 <= 239) {
      if (i + 2 <= n) {
        b2 = B[substr(s, i + 1, 1)] + 0
        b3 = B[substr(s, i + 2, 1)] + 0
        if (b3 >= 128 && b3 <= 191) {
          if (b1 == 224) {
            if (b2 >= 160 && b2 <= 191) ok = 1
          } else if (b1 == 237) {
            if (b2 >= 128 && b2 <= 159) ok = 1
          } else {
            if (b2 >= 128 && b2 <= 191) ok = 1
          }
        }
      }
      if (ok) { ch = substr(s, i, 3); len = 3; cw = 2 }
    } else if (b1 >= 240 && b1 <= 244) {
      if (i + 3 <= n) {
        b2 = B[substr(s, i + 1, 1)] + 0
        b3 = B[substr(s, i + 2, 1)] + 0
        b4 = B[substr(s, i + 3, 1)] + 0
        if (b3 >= 128 && b3 <= 191 && b4 >= 128 && b4 <= 191) {
          if (b1 == 240) {
            if (b2 >= 144 && b2 <= 191) ok = 1
          } else if (b1 == 244) {
            if (b2 >= 128 && b2 <= 143) ok = 1
          } else {
            if (b2 >= 128 && b2 <= 191) ok = 1
          }
        }
      }
      if (ok) { ch = substr(s, i, 4); len = 4; cw = 2 }
    }
    if (!ok) { ch = "?"; len = 1; cw = 1 }
    i += len
    if (w + cw > lim) return safe "…"
    out = out ch
    w += cw
    if (w <= lim - 2) safe = out
  }
  return out
}
function style(line,    l) {
  l = tolower(line)
  if (l ~ /error|failed|failure|fatal|panic|segfault|denied|corrupt|timed out|unable|critical|emergency/) return "e"
  if (l ~ /warn|warning|deprecated|retry|timeout|disconnect/) return "w"
  if (l ~ /systemd\[[0-9]+\]: (starting|stopping|mounting|unmounting|activating|deactivating|reloading|listening|waiting)/) return "a"
  if (l ~ /systemd\[[0-9]+\]: (started|finished|reached target|mounted|unmounted|activated|deactivated|created|listening on|found device|loaded|removed)/) return "o"
  return "n"
}
BEGIN {
  for (i = 1; i < 256; i++) B[sprintf("%c", i)] = i
}
{
  line = $0
  if (line == "" || line ~ /^-- / || line ~ /^[ \t]+$/) next
  text = clip(line)
  if (text == "") next
  print "@L" style(text) text
}
'

# Real boot-progress milestones.  Every update comes from an actual systemd
# journal event; no wall-clock interpolation is fed into the bar.  Values are
# permille weights for the visible Plymouth phase (root switch -> greeter
# handoff), not a claim of exact CPU/IO work completed.
AWK_PRogRESS='
function bump(v) {
  if (v > progr) {
    progr = v
    changed = 1
  }
}
BEGIN {
  progr = progr + 0
  if (progr < 0) progr = 0
  if (progr > 1000) progr = 1000
  changed = 0
  handoff = 0
}
{
  line = $0
  if (line ~ /Finished Plymouth switch root service\./) bump(90)
  if (line ~ /Reached target Switch Root\./) bump(100)
  if (line ~ /Finished NixOS Activation\./) bump(120)
  if (line ~ /Reached target Local Encrypted Volumes\./) bump(150)
  if (line ~ /Finished Load Kernel Modules\./) bump(170)
  if (line ~ /Finished Create swap on \/dev\/zram0\./) bump(180)
  if (line ~ /Reached target Swaps\./) bump(190)
  if (line ~ /Finished Coldplug All udev Devices\./) bump(210)
  if (line ~ /Finished File System Check on \/dev\/disk\//) bump(225)
  if (line ~ /Finished Firewall\./) bump(235)
  if (line ~ /Reached target Local File Systems\./) bump(280)
  if (line ~ /Finished Create SUID\/SGID Wrappers\./) bump(310)
  if (line ~ /Finished Set Up Additional Binary Formats\./) bump(350)
  if (line ~ /Finished Kernel Core Pattern Register\./) bump(380)
  if (line ~ /Started D-Bus System Message Bus\./) bump(400)
  if (line ~ /Started mandb\.service\./) bump(410)
  if (line ~ /Started Network Manager Script Dispatcher Service\./) bump(430)
  if (line ~ /Started Authorization Manager\./) bump(445)
  if (line ~ /Started Accounts Service\./) bump(460)
  if (line ~ /Finished Home Manager environment for /) bump(520)
  if (line ~ /Started Network Manager\./) bump(650)
  if (line ~ /Reached target Network\./) bump(680)
  if (line ~ /Finished Permit User Sessions\./) bump(760)
  if (line ~ /Started Decky Loader\./) bump(800)
  if (line ~ /Starting Hold until boot process finishes up/) bump(860)
  if (line ~ /Starting Terminate Plymouth Boot Screen/) {
    bump(1000)
    handoff = 1
  }
}
END {
  if (handoff) {
    print "@P1000"
    print "@Q"
  } else if (changed) {
    print "@P" progr
  }
}
'

# Wait briefly for plymouthd in case a unit was started just before it wrote
# its pid file.  Once plymouthd exits (pid file removed), the feeder ends.
if [ "$LIVENESS" = 1 ]; then
  tries=0
  while [ ! -e "$PID_FILE" ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
  done
  [ -e "$PID_FILE" ] || exit 0
fi

mkdir -p "$STATE_DIR" || exit 0

PROGRESS="$BOOT_PROGRESS"
if ! [[ "$PROGRESS" =~ ^[0-9]+$ ]] || [ "$PROGRESS" -gt 1000 ]; then
  PROGRESS=70
fi
if [ -s "$PROGRESS_FILE" ]; then
  pv=$(<"$PROGRESS_FILE")
  if [[ "$pv" =~ ^[0-9]+$ ]] && [ "$pv" -ge 0 ] && [ "$pv" -le 1000 ]; then
    PROGRESS="$pv"
  fi
fi
FORCE_PROGRESS_RESEND=0
if [ "$PROGRESS" -gt "$BOOT_PROGRESS" ]; then
  FORCE_PROGRESS_RESEND=1
fi
write_progress() {
  printf '%s\n' "$PROGRESS" > "$PROGRESS_FILE.tmp" && mv -f "$PROGRESS_FILE.tmp" "$PROGRESS_FILE"
}
write_progress

NOW_CS=0
clock_now() {
  local up dummy int frac
  if read -r up dummy < /proc/uptime 2>/dev/null && [ -n "$up" ]; then
    int=${up%%.*}
    frac=${up#*.}
    [ "$frac" = "$up" ] && frac=00
    frac="${frac}00"
    NOW_CS=$((10#${int:-0} * 100 + 10#${frac:0:2}))
  else
    NOW_CS=$((NOW_CS + 15))
  fi
}

# A single transient failure while switching graphics modes should not end the
# feed; if plymouthd is still alive, retry once before giving up.
send_msg() {
  local msg="$1"
  "$PLY" display-message --text="$msg" >/dev/null 2>&1 && return 0
  if [ "$LIVENESS" = 1 ] && [ -e "$PID_FILE" ]; then
    sleep 0.05
    "$PLY" display-message --text="$msg" >/dev/null 2>&1 && return 0
  fi
  return 1
}

format_and_send() {
  local raw="$1" keep="${2:-0}" dedupe="${3:-0}"
  local -a lines=() msgs=() old=() kept=() merged=() ptoks=()
  local start n formatted msg i j k p ok found suffix_start
  local old_n msg_n match_k match_start
  local scan ptok pval progress_msg got_final

  [ -n "$raw" ] || return 0

  # Scan every raw journal line (including lines later dropped by keep/dedupe)
  # for real boot-progress milestones.
  got_final=0
  progress_msg=""
  scan=$(printf '%s\n' "$raw" | "$GAWK" -v progr="$PROGRESS" "$AWK_PRogRESS" 2>/dev/null) || scan=""
  if [ -n "$scan" ]; then
    mapfile -t ptoks <<< "$scan"
    for ptok in "${ptoks[@]}"; do
      if [ "$ptok" = "@Q" ]; then
        got_final=1
      elif [ "${ptok:0:2}" = "@P" ]; then
        pval=${ptok#@P}
        if [[ "$pval" =~ ^[0-9]+$ ]]; then
          if [ "$pval" -gt "$PROGRESS" ]; then PROGRESS="$pval"; fi
          if [ "$PROGRESS" -gt 1000 ]; then PROGRESS=1000; fi
          progress_msg="@P$PROGRESS"
        fi
      fi
    done
  fi
  # A newer saved milestone may exist without appearing in this batch (for
  # example after a feeder restart); resend it with the first batch, but only
  # after the log rows below so the sweep screen shows logs first.
  if [ -z "$progress_msg" ] && [ "$FORCE_PROGRESS_RESEND" = 1 ] &&
     [ "$PROGRESS" -gt "$BOOT_PROGRESS" ]; then
    progress_msg="@P$PROGRESS"
  fi
  FORCE_PROGRESS_RESEND=0
  if [ -n "$progress_msg" ]; then
    # Persist the milestone immediately, so a transient send failure cannot
    # lose it when the feeder restarts from an advanced journal cursor.
    write_progress
  fi

  mapfile -t lines <<< "$raw"
  n=${#lines[@]}
  start=0
  if [ "$keep" -gt 0 ] && [ "$n" -gt "$keep" ]; then
    start=$((n - keep))
  fi
  formatted=$(printf '%s\n' "${lines[@]:start}" | "$GAWK" "$AWK_PROG" 2>/dev/null) || formatted=""

  if [ -n "$formatted" ]; then
    mapfile -t msgs <<< "$formatted"

    # When recovering from a lost/invalid journal cursor, the refill may contain
    # lines that were already shown before switch-root or before a crash.  Drop
    # everything up to and including the first occurrence of the longest suffix
    # of the saved tail found in the refill.  Using the first occurrence keeps
    # new logs even when the same line repeats after the overlap.
    if [ "$dedupe" = 1 ] && [ -s "$TAIL_FILE" ]; then
      mapfile -t old < "$TAIL_FILE"
      old_n=${#old[@]}
      msg_n=${#msgs[@]}
      match_k=0
      match_start=0
      k=1
      while [ "$k" -le "$old_n" ] && [ "$k" -le "$msg_n" ]; do
        suffix_start=$((old_n - k))
        found=-1
        p=0
        while [ "$p" -le $((msg_n - k)) ]; do
          j=0
          ok=1
          while [ "$j" -lt "$k" ]; do
            if [ "${msgs[$((p + j))]}" != "${old[$((suffix_start + j))]}" ]; then
              ok=0
              break
            fi
            j=$((j + 1))
          done
          if [ "$ok" = 1 ]; then
            found=$p
            break
          fi
          p=$((p + 1))
        done
        if [ "$found" -ge 0 ]; then
          match_k=$k
          match_start=$((found + k))
        fi
        k=$((k + 1))
      done
      if [ "$match_k" -gt 0 ]; then
        i=$match_start
        while [ "$i" -lt "$msg_n" ]; do
          kept+=("${msgs[$i]}")
          i=$((i + 1))
        done
        msgs=("${kept[@]}")
      fi
    fi

    if [ "${#msgs[@]}" -gt 0 ]; then
      for msg in "${msgs[@]}"; do
        [ -n "$msg" ] || continue
        send_msg "$msg" || return 1
      done

      # Remember the last few messages actually shown, for cursor-refill dedupe.
      if [ -s "$TAIL_FILE" ]; then
        mapfile -t merged < "$TAIL_FILE"
      fi
      merged+=("${msgs[@]}")
      n=${#merged[@]}
      if [ "$n" -gt "$TAIL_LINES" ]; then
        merged=("${merged[@]:$((n - TAIL_LINES))}")
      fi
      printf '%s\n' "${merged[@]}" > "$TAIL_FILE.tmp" && mv -f "$TAIL_FILE.tmp" "$TAIL_FILE"
    fi
  fi

  # Send @P only after this batch's @L rows.  The plugin keeps the sweep bar
  # on screen for a short minimum dwell anyway, but ordering the logs first
  # guarantees the loading-bar screen already has scrolling journal rows when
  # the first real milestone arrives.
  if [ -n "$progress_msg" ]; then
    send_msg "$progress_msg" || return 1
  fi

  # The quit wrapper waits for this marker (and a short render delay) so the
  # final 100% progress update is actually drawn before plymouthd exits.
  if [ "$got_final" = 1 ]; then
    : > "$READY_FILE"
  fi
  return 0
}

clock_now
tries=0
while ! send_msg "@T$NOW_CS"; do
  if [ "$LIVENESS" = 1 ] && [ ! -e "$PID_FILE" ]; then
    exit 0
  fi
  tries=$((tries + 1))
  [ "$tries" -ge 10 ] && exit 0
  sleep 0.05
  clock_now
done

# Do not send the initial 70 permille baseline as a @P message: that would
# switch the bar out of the scrolling fallback before any real boot milestone
# has happened.  A newer saved value (> the baseline) is re-sent with the
# first log batch, after its @L rows.
FIRST_POLL=1
while :; do
  if [ "$LIVENESS" = 1 ] && [ ! -e "$PID_FILE" ]; then
    exit 0
  fi

  clock_now
  send_msg "@T$NOW_CS" || exit 0

  tail_lines=0
  if [ -s "$TAIL_FILE" ]; then
    tail_lines=$(wc -l < "$TAIL_FILE" 2>/dev/null) || tail_lines=0
  fi

  # On the first poll of each feeder instance (initrd, stage 2, or a restart),
  # if fewer than a full screen of rows has ever been committed, fetch the
  # newest journal tail and send one full screen window.  This covers
  # initrd -> stage 2 handoff both when the initrd feeder sent nothing and
  # when it only managed to show a handful of rows before switch-root.  The
  # full window scrolls any partial old screen out and arrives in journal
  # order, without reordering or duplicating rows.
  if [ ! -s "$TAIL_FILE" ] || { [ "$FIRST_POLL" = 1 ] && [ "$tail_lines" -lt "$INITIAL_LINES" ]; }; then
    [ "$FIRST_POLL" = 1 ] && FIRST_POLL=0
    # An initrd cursor may exist even though no/few lines were displayed, so
    # discard it and rebuild from the newest journal window.
    rm -f "$CURSOR_FILE"
    raw=$("$JOURNALCTL" -b -q -n "$INITIAL_FETCH_LINES" --cursor-file="$CURSOR_FILE" \
      -o short-monotonic --no-hostname --no-pager 2>"$ERR_FILE")
    rc=$?
    if [ "$rc" -ne 0 ] || [ ! -e "$CURSOR_FILE" ]; then
      [ "$tail_lines" -lt "$INITIAL_LINES" ] && FIRST_POLL=1
      sleep "$POLL_INTERVAL"
      continue
    fi
    if [ -n "$raw" ]; then
      format_and_send "$raw" "$INITIAL_LINES" 0 || exit 0
    fi
  elif [ ! -s "$CURSOR_FILE" ]; then
    # Cursor was rejected while the screen already has rows from an earlier
    # batch: refill from the trailing window and drop the repeated overlap.
    rm -f "$CURSOR_FILE"
    raw=$("$JOURNALCTL" -b -q -n "$INITIAL_FETCH_LINES" --cursor-file="$CURSOR_FILE" \
      -o short-monotonic --no-hostname --no-pager 2>"$ERR_FILE")
    rc=$?
    if [ "$rc" -ne 0 ] || [ ! -e "$CURSOR_FILE" ]; then
      sleep "$POLL_INTERVAL"
      continue
    fi
    if [ -n "$raw" ]; then
      format_and_send "$raw" "$INITIAL_LINES" 1 || exit 0
    fi
  else
    # Incremental poll.  When a burst is larger than MAX_POLL_LINES, keep the
    # newest lines so the display stays live instead of lagging behind boot.
    raw=$("$JOURNALCTL" -b -q --cursor-file="$CURSOR_FILE" \
      -o short-monotonic --no-hostname --no-pager 2>"$ERR_FILE")
    rc=$?
    if [ "$rc" -ne 0 ]; then
      err=""
      [ -f "$ERR_FILE" ] && err=$(<"$ERR_FILE")
      if [[ "$err" == *"Failed to seek to cursor"* ]]; then
        rm -f "$CURSOR_FILE"
        continue
      fi
      sleep "$POLL_INTERVAL"
      continue
    fi
    if [ -n "$raw" ]; then
      format_and_send "$raw" "$MAX_POLL_LINES" 0 || exit 0
    fi
  fi

  sleep "$POLL_INTERVAL"
done
