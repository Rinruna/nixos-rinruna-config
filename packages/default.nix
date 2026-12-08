{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    # Basic tools
    git
    vim
    micro
    wget
    curl
    htop
    binutils

    # CLI
    eza
    jq
    tmux
    fzf
    inotify-tools
    util-linux

    # Python / GTK bindings
    (python3.withPackages (
      ps: with ps; [
        pygobject3
        pycairo
      ]
    ))

    # Multimedia
    ffmpeg
    haruna

    # Network
    firefox
    opencode

    # Tools
    warehouse
    (wrapOBS {
      plugins = [ obs-studio-plugins.obs-bilibili-stream ];
    })
    iloader

    # Development
    jdk21
  ];
}
