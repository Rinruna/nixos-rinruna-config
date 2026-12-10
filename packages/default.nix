{ pkgs, inputs, ... }:

let
  # Temporary until the official NUR syncs rinruna.
  nurRinruna = inputs.nur-rinruna.packages.${pkgs.stdenv.hostPlatform.system};
in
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

    # Temporary NUR packages
    nurRinruna.blender-npr-port
    nurRinruna.jmcomic-qt
    nurRinruna.nexacl
    nurRinruna.open-orpheus

    # Development
    jdk21
  ];
}
