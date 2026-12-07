{ config, ... }:

{
  # Contains subscription and API URLs; keep out of the Nix store.
  home.file.".config/honk".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/honk";
}
