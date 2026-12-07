{ pkgs, ... }:

{
  environment = {
    systemPackages = with pkgs; [
      # Basic tools
      git
      vim
      micro
      wget
      curl
      htop
      binutils

      # Shell / terminal
      starship

      # CLI
      fastfetch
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
      obs-studio
      iloader
      libimobiledevice # idevice_id

      # Games
      mangohud
      hmcl

      # Development
      jdk21
    ];

    sessionVariables = {
      GI_TYPELIB_PATH = "/run/current-system/sw/lib/girepository-1.0:${pkgs.pango.out}/lib/girepository-1.0:${pkgs.glib.out}/lib/girepository-1.0:${pkgs.at-spi2-core.out}/lib/girepository-1.0:${pkgs.harfbuzz.out}/lib/girepository-1.0";
      GSETTINGS_SCHEMA_DIR = "${pkgs.gtk3}/share/gsettings-schemas/gtk+3-${pkgs.gtk3.version}/glib-2.0/schemas";
      XDG_DATA_DIRS = [
        "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
      ];
      TERMINAL = "kitty";
    };
  };
}
