# Boot / kernel / Plymouth.
{ lib, pkgs, ... }:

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

    initrd.systemd.services.plymouth-start.after = [
      "systemd-modules-load.service"
    ];

    # CachyOS kernel from https://github.com/xddxdd/nix-cachyos-kernel
    kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-zen4;

    plymouth = {
      enable = true;
      theme = "nixos-bgrt";

      themePackages = with pkgs; [
        nixos-bgrt-plymouth
      ];
    };

    consoleLogLevel = 7;

    kernelParams = [
      "splash"
    ];
  };
}
