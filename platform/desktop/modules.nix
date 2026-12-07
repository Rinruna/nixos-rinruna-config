{ pkgs, ... }:

{
  imports = [
    ../modules/fonts.nix
    ../modules/features/audio/pipewire.nix
    ../modules/features/flatpak.nix
    ../modules/features/ime/fcitx5.nix
    ../modules/hardware/bluetooth.nix
    ../modules/hardware/gamepad.nix
    ../modules/hardware/i2c.nix
    ../modules/hardware/imobiledevice.nix
  ];

  environment.sessionVariables = {
    GI_TYPELIB_PATH = "/run/current-system/sw/lib/girepository-1.0:${pkgs.pango.out}/lib/girepository-1.0:${pkgs.glib.out}/lib/girepository-1.0:${pkgs.at-spi2-core.out}/lib/girepository-1.0:${pkgs.harfbuzz.out}/lib/girepository-1.0";
    GSETTINGS_SCHEMA_DIR = "${pkgs.gtk3}/share/gsettings-schemas/gtk+3-${pkgs.gtk3.version}/glib-2.0/schemas";
    XDG_DATA_DIRS = [
      "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
    ];
    TERMINAL = "kitty";
  };
}
