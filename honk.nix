{ config, ... }:

{
  services.honkCore = {
    enable = true;
    configFile = "${config.users.users.rinneko.home}/.config/honk/config.dae";
  };
}
