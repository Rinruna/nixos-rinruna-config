{ inputs, ... }:

{
  nixpkgs.overlays = [
    inputs.nur-rinruna.overlays.default
  ];

  imports = [
    # Nix / Home Manager.
    ./nixpkgs.nix
    ./home-manager.nix

    # Generic modules.
    ./modules/time.nix
    ./modules/i18n.nix
    ./modules/shell.nix
    ./modules/nix.nix
    ./modules/security.nix
    ./modules/power.nix
    ./modules/ssh.nix
    ./modules/network
    ./modules/network/features/tailscale.nix
    ./modules/features/appimage.nix
    ./modules/features/nix-ld.nix

    # Desktop platform.
    ./platform/desktop

    # System packages and programs.
    ./packages
    ./packages/gaming.nix
    ./programs/honk.nix
    ./programs/java.nix
    ./programs/kdeconnect.nix

    # User-specific and Home Manager.
    ./specific/user-specific
    ./user

    # Third-party modules.
    inputs.jovian.nixosModules.default
    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.nur.modules.nixos.default
    inputs.nur-rinruna.nixosModules.modules
  ];
}
