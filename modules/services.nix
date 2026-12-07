{ ... }:

{
  services = {
    # Btrfs
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };
    fstrim.enable = true;

    # Audio
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };

    # Power management
    power-profiles-daemon.enable = true;
    upower.enable = true;

    # Sunshine
    sunshine = {
      enable = true;
      autoStart = true;
      capSysAdmin = true;
      settings = {
        capture = "wlr";
        locale = "zh";
      };
    };

    # iOS devices
    usbmuxd.enable = true;
  };

  security = {
    rtkit.enable = true;
    polkit.enable = true;
  };
}
