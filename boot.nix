# Boot / kernel / Plymouth.
{ config, lib, pkgs, ... }:

let
  # Hackintosh-style verbose boot splash (black background, NixOS watermark,
  # scrolling boot log and a thin indeterminate loading bar).
  plymouthTheme = pkgs.callPackage ./packages/plymouth-theme-nixos-verbose {
    kernelRelease = config.boot.kernelPackages.kernel.modDirVersion;
    nixosRelease = config.system.nixos.release;
    nixosBanner = "${config.system.nixos.distroName} ${config.system.nixos.label} (${config.system.nixos.codeName})";
  };
in
{
  environment.systemPackages = [ pkgs.sbctl ];

  boot = {
    loader = {
      timeout = 2;
      systemd-boot.enable = lib.mkForce false;
      efi.canTouchEfiVariables = true;
    };

    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      configurationLimit = 6;
    };

    initrd.systemd.services.plymouth-start.after = [ "systemd-modules-load.service" ];

    # CachyOS kernel from https://github.com/xddxdd/nix-cachyos-kernel
    kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-zen4;

    plymouth = {
      enable = true;
      theme = "nixos-verbose";
      themePackages = [ plymouthTheme ];
      # Match the kernel tty1 console font (built-in TER16x32 = Terminus
      # 16x32); the script theme requests "Terminus (TTF)" via Pango.
      font = "${pkgs.terminus_font_ttf}/share/fonts/truetype/TerminusTTF.ttf";
    };

    # `splash` is added automatically by the Plymouth module. Keep the console
    # quiet so kernel/systemd logs do not scroll over tty1 once Plymouth hands
    # off to the greeter (with verbose logs, fbcon redraw also stalls greetd).
    consoleLogLevel = 3;
    kernelParams = [ "quiet" ];
  };

  # Keep Plymouth's last frame visible while greetd/greeter starts.  A plain
  # `plymouth quit` hides the splash and resets the display, exposing the
  # black framebuffer until the greeter presents its first frame.  The quit
  # wrapper waits briefly for the verbose feeder's final real-progress update
  # ("@P1000") before quitting with --retain-splash.
  systemd.services.plymouth-quit.serviceConfig.ExecStart = [
    ""
    "-${plymouthTheme}/bin/nixos-verbose-quit ${config.boot.plymouth.package}/bin/plymouth"
  ];

  # greetd.service is Type=idle upstream.  In systemd, idle children park in
  # exec-invoke's 5s+1s idle-pipe wait whenever boot jobs (fsck/mounts/network)
  # are still running.  That delayed greeter by ~6s after Plymouth had quit.
  # Start greetd directly once plymouth-quit-wait has completed instead.
  systemd.services.greetd.serviceConfig.Type = lib.mkForce "exec";

  # Feed real systemd-journal boot lines into the nixos-verbose theme from
  # both initrd and stage 2.  The two units share /run/nixos-verbose-feed so
  # the stage-2 feeder resumes at the journal cursor left by the initrd one.
  # The feeder exits normally once Plymouth removes /run/plymouth/pid, so
  # Restart=on-failure never revives it after the splash is gone.
  # Guaranteed first @P seed.  initrd's isolate cleanup stops units wanted by
  # initrd.target (including the short-lived initrd log feeder), but keeps
  # units wanted by initrd-switch-root.target.  This one-shot seed therefore
  # completes the first determinate progress update and writes the shared
  # progress state that the stage-2 feeder inherits immediately.
  boot.initrd.systemd.services.nixos-verbose-progress-start = {
    description = "Seed initial Plymouth boot progress before root switch";
    wantedBy = [ "initrd-switch-root.target" ];
    after = [ "plymouth-start.service" ];
    path = [
      pkgs.coreutils
      config.boot.plymouth.package
      plymouthTheme
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${plymouthTheme}/bin/nixos-verbose-progress-start ${config.boot.plymouth.package}/bin/plymouth";
    };
  };

  boot.initrd.systemd.services.nixos-verbose-feeder = {
    description = "Feed real boot logs to the Plymouth nixos-verbose theme";
    wantedBy = [ "initrd.target" ];
    after = [ "plymouth-start.service" "systemd-journald.service" "systemd-journald.socket" ];
    path = [
      pkgs.gawk
      pkgs.coreutils
      config.boot.initrd.systemd.package
      config.boot.plymouth.package
      plymouthTheme
    ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${plymouthTheme}/bin/nixos-verbose-feeder";
      Restart = "on-failure";
      RestartSec = "200ms";
    };
  };

  systemd.services.nixos-verbose-feeder = {
    description = "Feed real boot logs to the Plymouth nixos-verbose theme";
    wantedBy = [ "sysinit.target" ];
    after = [ "systemd-journald.service" "systemd-journald.socket" ];
    path = [
      pkgs.gawk
      config.systemd.package
      config.boot.plymouth.package
      plymouthTheme
    ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${plymouthTheme}/bin/nixos-verbose-feeder";
      Restart = "on-failure";
      RestartSec = "200ms";
    };
  };
}
