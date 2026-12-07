{ ... }:

{
  networking = {
    hostName = "nixos-rinruna";
    networkmanager.enable = true;
  };

  services.openssh.enable = true;
  services.tailscale.enable = true;
}
