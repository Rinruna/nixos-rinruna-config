{ pkgs, ... }:

{
  programs = {
    java = {
      enable = true;
      package = pkgs.jdk25;
    };

    kdeconnect.enable = true;

    appimage = {
      enable = true;
      binfmt = true;
    };

    nix-ld = {
      enable = true;
      libraries = [ pkgs.glibc ];
    };
  };
}
