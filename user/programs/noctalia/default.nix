{ config, ... }:

{
  # Noctalia rewrites its config at runtime.
  home.file.".config/noctalia".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/user/programs/noctalia/assets";
}
