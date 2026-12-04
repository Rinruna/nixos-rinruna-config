{ pkgs, ... }:

let
  # Embedded so this module is the single source of truth.
  gamepad-keepawake = pkgs.writeShellScript "gamepad-keepawake" ''
    # Hold a systemd idle inhibitor while a gamepad is connected; nudge the pointer on disconnect
    set -uo pipefail

    # Single instance: avoid duplicates if the old process survives a umbriel restart
    LOCK_FILE="''${XDG_RUNTIME_DIR:-/tmp}/gamepad-keepawake.lock"
    exec 9>"$LOCK_FILE"
    flock -n 9 || exit 0

    INHIBIT_PID=""
    HAS_DOTOOL=""
    command -v dotool >/dev/null 2>&1 && HAS_DOTOOL=1

    cleanup_and_wake() {
        if [[ -n "$INHIBIT_PID" ]] && kill -0 "$INHIBIT_PID" 2>/dev/null; then
            kill "$INHIBIT_PID" 2>/dev/null
            wait "$INHIBIT_PID" 2>/dev/null
        fi
        INHIBIT_PID=""

        # Give D-Bus time to release the inhibitor lock
        sleep 1

        # Two relative moves wake the idle timer and return the pointer to its original spot
        if [[ -n "$HAS_DOTOOL" ]]; then
            dotool << 'EOF'
    mousemove 50 50
    mousemove -50 -50
    EOF
        fi
    }

    # Detect a real joystick via udev's ID_INPUT_JOYSTICK=1.
    # /dev/input/js* is unreliable because virtual devices (e.g. Sunshine) create them too.
    gamepad_present() {
        local node

        for node in /dev/input/event*; do
            [ -e "$node" ] || continue

            if udevadm info -q property -n "$node" 2>/dev/null |
                grep -q '^ID_INPUT_JOYSTICK=1$'; then
                return 0
            fi
        done

        return 1
    }

    apply_state() {
        if gamepad_present; then
            if [[ -z "$INHIBIT_PID" ]] || ! kill -0 "$INHIBIT_PID" 2>/dev/null; then
                systemd-inhibit \
                    --why="Gamepad Active" \
                    --who="Umbriel Gamepad Inhibitor" \
                    --what="idle" \
                    sleep infinity &

                INHIBIT_PID=$!
            fi
        else
            if [[ -n "$INHIBIT_PID" ]]; then
                cleanup_and_wake
            fi
        fi
    }

    trap cleanup_and_wake EXIT

    # Scan once at startup in case a gamepad was already plugged in
    apply_state

    # React to input events, with a 60s timeout fallback if events are missed
    while true; do
        if ${pkgs.inotify-tools}/bin/inotifywait -e create -e delete -e move -t 60 --format '%e' /dev/input 2>/dev/null; then
            # 等设备节点稳定
            sleep 0.5
        else
            [ "$?" -eq 2 ] || sleep 10
        fi

        apply_state
    done
  '';
in
{
  environment.systemPackages = [ pkgs.dotool ];

  # uinput access for dotool (gamepad wakeup)
  users.groups.uinput = { };

  users.users.rinneko.extraGroups = [ "uinput" ];

  services.udev.extraRules = ''
    KERNEL=="uinput", GROUP="uinput", MODE="0660"

    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="e2b7", ATTR{idProduct}=="122c", RUN+="${pkgs.kmod}/bin/modprobe xpad", RUN+="${pkgs.runtimeShell} -c 'echo 0xe2b7 0x122c > /sys/bus/usb/drivers/xpad/new_id'"
  '';

  # Kept for manual use; not enabled at boot.
  # Start with: systemctl --user start gamepad-keepawake
  systemd.user.services.gamepad-keepawake = {
    description = "Hold idle inhibitor while a gamepad is connected";

    serviceConfig = {
      ExecStart = "${gamepad-keepawake}";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
