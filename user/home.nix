{ config, ... }:

let
  dotfiles = "${config.home.homeDirectory}/dotfiles";
  dotfilesLink = config.lib.file.mkOutOfStoreSymlink;
in
{
  imports = [
    ./programs/fish
    ./programs/kitty.nix
    ./programs/starship.nix
    ./programs/micro.nix
    ./programs/fastfetch.nix
    ./programs/umbriel
    ./programs/fcitx5.nix
    ./programs/honk.nix
    ./programs/noctalia.nix
    ./programs/luciole.nix
    ./programs/zed.nix
  ];

  home.stateVersion = "26.05";
  home.enableNixpkgsReleaseCheck = false;

  programs.home-manager.enable = true;

  # User scripts and input method data stay file-backed.
  home.file = {
    ".local/bin".source = dotfilesLink "${dotfiles}/.local/bin";
    ".local/share/applications".source = dotfilesLink "${dotfiles}/.local/share/applications";
    ".local/share/icons".source = dotfilesLink "${dotfiles}/.local/share/icons";
    ".local/share/fcitx5/rime/default.custom.yaml".source =
      dotfilesLink "${dotfiles}/.local/share/fcitx5/rime/default.custom.yaml";
  };
}
