{ pkgs, inputs, ... }:

let
  luciole = inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  # XDG / Wayland Portals
  xdg.portal = {
    enable = true;
    extraPortals = [ luciole pkgs.xdg-desktop-portal-gtk ];
    config.umbriel = {
      default = [ "umbriel" "gtk" ];
      "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
      "org.freedesktop.impl.portal.FileChooser" = [ "luciole" "gtk" ];
    };
  };

  # Compositor / Shell / Greeter
  programs = {
    dconf.enable = true;
    umbriel.enable = true;
    gdk-pixbuf.modulePackages = with pkgs; [
      webp-pixbuf-loader
      librsvg
    ];
    noctalia = {
      enable = true;
      recommendedServices.enable = true;
    };
  };

  services = {
    displayManager.noctalia-greeter = {
      enable = true;
      # Allow the greeter to sync appearance without a polkit prompt.
      passwordlessSyncUsers = [ "rinneko" ];
      settings.keyboard.numlock = true;
    };

    # Desktop / Storage
    udisks2.enable = true;
    gvfs.enable = true;
    envfs.enable = true;

    # Keyring
    gnome.gnome-keyring.enable = true;
  };

  # Luciole is the default file manager; Nautilus is no longer installed.
  environment.etc."xdg/mimeapps.list".text = ''
    [Default Applications]
    inode/directory=dev.noctalia.luciole.desktop;
  '';

  # Desktop Packages
  environment.systemPackages = with pkgs; [
    gsettings-desktop-schemas

    # Terminal
    kitty

    # Desktop Tools
    playerctl
    wl-clipboard
    xdg-user-dirs
    polkit_gnome
    file-roller

    # Screenshot / Clipboard / Display
    grim
    slurp
    swappy
    cliphist
    brightnessctl
    ddcutil
    wdisplays
    libnotify

    # Wallpaper / Desktop
    mpvpaper
    wlsunset
    cava
    gpu-screen-recorder
    mission-center

    # GTK / icons
    gtk3
    gtk4
    gtk-layer-shell
    adwaita-icon-theme

    # GLib / graphics runtime
    gobject-introspection
    glib
    pango
    cairo
    gdk-pixbuf

    # Mount tray
    udiskie
  ];
}
