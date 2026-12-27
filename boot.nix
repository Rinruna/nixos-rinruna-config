# Boot / kernel / Plymouth.
{ config, lib, pkgs, ... }:

let
  # Hackintosh-style verbose boot splash (black background, NixOS watermark,
  # scrolling boot log and a thin progress bar).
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
      # The theme renders its log with Pango, so the font has to be monospace.
      font = "${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf";
    };

    # `splash` is added automatically by the Plymouth module. Keep the console
    # quiet so kernel/systemd logs do not scroll over tty1 once Plymouth hands
    # off to the greeter (with verbose logs, fbcon redraw also stalls greetd).
    consoleLogLevel = 3;
    kernelParams = [ "quiet" ];
  };
}
