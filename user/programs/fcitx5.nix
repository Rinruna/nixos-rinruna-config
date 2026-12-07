{ config, ... }:

{
  # fcitx5 rewrites these files at runtime.
  home.file.".config/fcitx5".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/fcitx5";
}
