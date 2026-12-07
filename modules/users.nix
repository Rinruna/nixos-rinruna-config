{ pkgs, ... }:

{
  users.users.rinneko = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
  };
}
