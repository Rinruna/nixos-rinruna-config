{ inputs, ... }:

{
  imports = [
    # Machine-specific files.
    ./hardware-configuration.nix
    ./fileSystems.nix
    ./boot.nix
    ./firewall.nix

    # Nix / Home Manager.
    ./nixpkgs.nix
    ./home-manager.nix

    # System modules.
    ./modules/nix.nix
    ./modules/network.nix
    ./modules/locale.nix
    ./modules/users.nix
    ./modules/shell.nix
    ./modules/hardware.nix
    ./modules/services.nix
    ./modules/programs.nix
    ./modules/packages.nix

    # Desktop and programs.
    ./modules/desktop.nix
    ./modules/fonts.nix
    ./modules/fcitx5.nix
    ./modules/steam.nix
    ./modules/gamecontroller.nix
    ./modules/yubikey.nix
    ./modules/honk.nix

    # Third-party modules.
    inputs.jovian.nixosModules.default
    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.nur.modules.nixos.default
    inputs.nur-rinruna.nixosModules.honk
  ];

  # Share micro config with root.
  systemd.tmpfiles.rules = [
    "L+ /root/.config/micro - - - - /home/rinneko/.config/micro"
  ];

  system.stateVersion = "26.05";
}
