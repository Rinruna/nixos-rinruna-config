{ pkgs, nix-cachyos-kernel, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./fileSystems.nix
    ./boot.nix
    ./firewall.nix
    ./honk.nix
    ./gamecontroller.nix
    ./yubikey.nix
    ./desktop.nix
    ./steam.nix
    ./fcitx5.nix
    ./fonts.nix
  ];

  # Nixpkgs / Overlay
  nixpkgs = {
    config.allowUnfree = true;
    overlays = [
      # Provides pkgs.cachyosKernels.*; pinned uses the flake's nixpkgs for cache hits.
      nix-cachyos-kernel.overlays.pinned
      (final: prev: {
        # （ModuleNotFoundError: No module named 'gi'）
        warehouse = prev.warehouse.overrideAttrs (old: {
          preFixup = (old.preFixup or "") + ''
            gappsWrapperArgs+=(--prefix PYTHONPATH : "${
              final.python3.withPackages (ps: [ ps.pygobject3 ])
            }/${final.python3.sitePackages}")
          '';
        });
      })
    ];
  };

  # Networking
  networking = {
    hostName = "nixos-rinruna";
    networkmanager.enable = true;
  };

  # Hardware
  hardware = {
    bluetooth.enable = true;
    i2c.enable = true;
  };

  # Locale / Time
  time.timeZone = "Asia/Shanghai";
  i18n = {
    defaultLocale = "zh_CN.UTF-8";
    extraLocaleSettings.LC_TIME = "zh_CN.UTF-8";
  };

  # Users / Groups
  users.users.rinneko = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
  };

  # System Services
  services = {
    # Btrfs
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };
    fstrim.enable = true;

    # SSH
    openssh.enable = true;

    # Tailscale
    tailscale.enable = true;

    # Audio
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };

    # Power Management
    power-profiles-daemon.enable = true;
    upower.enable = true;

    # Sunshine
    sunshine = {
      enable = true;
      autoStart = true;
      capSysAdmin = true;
    };

    # iOS Device
    usbmuxd.enable = true;
  };

  # Security / Polkit
  security = {
    rtkit.enable = true;
    polkit.enable = true;
  };

  # Systemd / Tmpfiles
  # 同步 dotfiles 到 /root/.config/micro 指向用户家目录里的同一份
  systemd.tmpfiles.rules = [
    "L+ /root/.config/micro - - - - /home/rinneko/dotfiles/.config/micro"
  ];

  # Programs
  programs = {
    fish.enable = true;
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

  # Environment / Packages
  environment = {
    # System Packages
    systemPackages = with pkgs; [
      # Basic Tools
      git
      vim
      micro
      wget
      curl
      htop
      binutils

      # Shell / Terminal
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

      # Dev
      jdk21
    ];

    # Session Variables
    sessionVariables = {
      GI_TYPELIB_PATH = "/run/current-system/sw/lib/girepository-1.0:${pkgs.pango.out}/lib/girepository-1.0:${pkgs.glib.out}/lib/girepository-1.0:${pkgs.at-spi2-core.out}/lib/girepository-1.0:${pkgs.harfbuzz.out}/lib/girepository-1.0";
      GSETTINGS_SCHEMA_DIR = "${pkgs.gtk3}/share/gsettings-schemas/gtk+3-${pkgs.gtk3.version}/glib-2.0/schemas";
      XDG_DATA_DIRS = [
        "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
      ];
      TERMINAL = "kitty";
    };
  };

  # Swap / Memory
  zramSwap = {
    enable = true;
    algorithm = "zstd";
  };

  # Nix Settings
  nix = {
    settings = {
      substituters = [
        "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/store"
        "https://cache.nixos.org/"
        "https://cache.lantian.pub/lantian"
      ];
      # Keep the cache.nixos.org key when overriding this list.
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      ];
      experimental-features = [
        "nix-command"
        "flakes"
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
  };

  # NixOS State Version
  system.stateVersion = "26.05";
}
