{ pkgs, ... }:

{
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      addons = with pkgs; [
        qt6Packages.fcitx5-configtool
        fcitx5-gtk
        qt6Packages.fcitx5-qt
        fcitx5-fluent
        (fcitx5-rime.override { rimeDataPkgs = [ rime-ice ]; })
      ];
      waylandFrontend = true;
    };
  };

  environment.sessionVariables = {
    # Also needed in PAM sessions.
    XMODIFIERS = "@im=fcitx";
    QT_IM_MODULES = "wayland;fcitx";
    SDL_IM_MODULE = "fcitx";
    GLFW_IM_MODULE = "fcitx";
  };
}
