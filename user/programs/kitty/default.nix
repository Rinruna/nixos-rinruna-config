{ config, ... }:

# Noctalia and the eye-care script rewrite kitty.conf/theme files at runtime.
# Keep the whole directory writable instead of linking it into the store.
{
  home.file.".config/kitty".source =
    config.lib.file.mkOutOfStoreSymlink
      "${config.home.homeDirectory}/dotfiles/user/programs/kitty/assets";
}
