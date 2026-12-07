{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./sunshine.nix
    ../../general/btrfs/autoscrub.nix
    ../../general/linux/zram.nix
    ../../general/ssd/trim.nix
    ../../general/yubikey.nix
    ../../../boot.nix
    ../../../fileSystems.nix
    ../../../firewall.nix
  ];

  networking.hostName = "nixos-rinruna";
  system.stateVersion = "26.05";
}
