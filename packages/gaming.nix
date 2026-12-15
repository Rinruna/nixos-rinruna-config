{ pkgs, ... }:

{
  programs.steam.enable = true;

  # Decky Loader (Steam Big Picture Mode plugin)
  services.decky-loader = {
    enable = true;
    user = "rinneko";
    stateDir = "/var/lib/decky-loader";

    # procps provides pgrep/pkill used by the loader scripts.
    extraPackages = [ pkgs.procps ];
  };

  environment.systemPackages = with pkgs; [
    protonplus
    gamescope
    mangohud
    hmcl
  ];
}
