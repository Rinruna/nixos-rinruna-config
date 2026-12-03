
{ config, pkgs, nix-cachyos-kernel, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./fileSystems.nix
    ./boot.nix
    ./firewall.nix
    ./honk.nix
  ];


  # ============================================================
  # Nixpkgs / Overlay
  # ============================================================

  nixpkgs = {
    config.allowUnfree = true;
    overlays = [
    # Provides pkgs.cachyosKernels.*; pinned uses the flake's nixpkgs for cache hits.
    nix-cachyos-kernel.overlays.pinned

    (final: prev: {
      terracotta = prev.terracotta.overrideAttrs (old: {
        nativeBuildInputs =
          (old.nativeBuildInputs or [ ])
          ++ [ final.pkg-config ];
  
        buildInputs =
          (old.buildInputs or [ ])
          ++ [ final.zstd ];
      });
  

      # （ModuleNotFoundError: No module named 'gi'）
      warehouse = prev.warehouse.overrideAttrs (old: {
        preFixup = (old.preFixup or "") + ''
          gappsWrapperArgs+=(--prefix PYTHONPATH : "${final.python3.withPackages (ps: [ ps.pygobject3 ])}/${final.python3.sitePackages}")
        '';
      });

    })
  ];
  };
  

  # ============================================================
  # Networking
  # ============================================================

  networking = {
    hostName = "nixos-rinruna";

    networkmanager.enable = true;
  };

  # ============================================================
  # Hardware
  # ============================================================

  hardware = {
    bluetooth.enable = true;
    i2c.enable = true;
  };

  # ============================================================
  # Locale / Time / Input Method
  # ============================================================

  time.timeZone = "Asia/Shanghai";

  i18n = {
    defaultLocale = "zh_CN.UTF-8";

    extraLocaleSettings = {
      LC_TIME = "zh_CN.UTF-8";
    };

    inputMethod = {
      enable = true;
      type = "fcitx5";

      fcitx5 = {
        addons = with pkgs; [
          qt6Packages.fcitx5-configtool
          fcitx5-gtk
          qt6Packages.fcitx5-qt
          fcitx5-fluent

          (fcitx5-rime.override {
            rimeDataPkgs = [ rime-ice ];
          })
        ];

        waylandFrontend = true;
      };
    };
  };

  # ============================================================
  # Users / Groups
  # ============================================================

  users = {
    users.rinneko = {
      isNormalUser = true;
      shell = pkgs.fish;

      extraGroups = [
        "wheel"
        "networkmanager"
        "uinput" # dotool write /dev/uinput (gamepad wakeup)
      ];
    };

    # Create uinput group
    groups.uinput = { };
  };

  # ============================================================
  # System Services
  # ============================================================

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

    # Noctalia Greeter
    displayManager.noctalia-greeter = {
      enable = true;

      settings = {
        keyboard.numlock = true;
      };
    };

    # Desktop / Storage
    flatpak.enable = true;
    udisks2.enable = true;
    gvfs.enable = true;
    envfs.enable = true;

    # Keyring
    gnome.gnome-keyring.enable = true;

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

    # Udev
    udev.extraRules = ''
      KERNEL=="uinput", GROUP="uinput", MODE="0660"

      ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="e2b7", ATTR{idProduct}=="122c", RUN+="${pkgs.kmod}/bin/modprobe xpad", RUN+="${pkgs.runtimeShell} -c 'echo 0xe2b7 0x122c > /sys/bus/usb/drivers/xpad/new_id'"
    '';

    # iOS Device
    usbmuxd.enable = true;

  };

  # ============================================================
  # Security / Polkit
  # ============================================================

  security = {
    rtkit.enable = true;

    polkit = {
      enable = true;

      # noctalia-greeter 外观同步
      extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.noctalia.greeter.sync-appearance" &&
              subject.isInGroup("wheel")) {
            return polkit.Result.YES;
          }
        });
      '';
    };
  };

  # ============================================================
  # Systemd / Tmpfiles
  # ============================================================

  # 同步 dotfiles 到 /root/.config/micro 指向用户家目录里的同一份
  systemd.tmpfiles.rules = [
    "L+ /root/.config/micro - - - - /home/rinneko/dotfiles/.config/micro"
  ];

  # ============================================================
  # XDG / Wayland Portals
  # ============================================================

  xdg.portal = {
    enable = true;

    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      gnome-keyring
    ];

    config.umbriel = {
      default = [
        "umbriel"
        "gtk"
      ];
      "org.freedesktop.impl.portal.Access" = "gtk";
      "org.freedesktop.impl.portal.FileChooser" = "gtk";
      "org.freedesktop.impl.portal.Notification" = "gtk";
      "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
    };
  };

  # ============================================================
  # Programs / Desktop Environment
  # ============================================================

  programs = {
    fish.enable = true;

    dconf.enable = true;

    umbriel.enable = true;

    java = {
      enable = true;
      package = pkgs.jdk25;
    };

    gdk-pixbuf.modulePackages = with pkgs; [
      webp-pixbuf-loader
      librsvg
    ];

    noctalia = {
      enable = true;
      recommendedServices.enable = true;
    };

    kdeconnect.enable = true;

    appimage = {
      enable = true;
      binfmt = true;
    };

    nix-ld = {
      enable = true;

      libraries = with pkgs; [
        glibc
      ];
    };

    steam.enable = true;
  };

  # ============================================================
  # Fonts
  # ============================================================

  fonts = {
    enableDefaultPackages = true;

    fontconfig = {
      enable = true;

      defaultFonts = {
        serif = [
          "Noto Serif CJK SC"
          "Noto Serif"
        ];

        sansSerif = [
          "Noto Sans CJK SC"
          "Noto Sans"
        ];

        monospace = [
          "JetBrainsMono Nerd Font"
          "Noto Sans Mono CJK SC"
        ];

        emoji = [
          "Noto Color Emoji"
        ];
      };
    };

    packages = with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-cjk-serif
      noto-fonts-color-emoji

      nerd-fonts.jetbrains-mono
      nerd-fonts.fira-code
      nerd-fonts.meslo-lg

      source-han-sans
      source-han-serif
    ];
  };

  # ============================================================
  # Environment / Packages
  # ============================================================

  environment = {
    # Login Shells
    shells = with pkgs; [
      fish
    ];

    # System Packages
    systemPackages = with pkgs; [
      gsettings-desktop-schemas

      # Basic Tools
      git
      vim
      micro
      wget
      curl
      htop
      playerctl
      wl-clipboard
      binutils
      xdg-user-dirs
      polkit_gnome
      file-roller

      # Shell / Terminal
      starship
      kitty

      # CLI
      fastfetch
      eza
      jq
      tmux
      fzf
      inotify-tools

      # Multimedia / Wallpaper
      ffmpeg
      mpvpaper
      wlsunset
      haruna

      # WM Misc
      grim
      slurp
      swappy
      cliphist
      brightnessctl
      ddcutil
      cava
      gpu-screen-recorder
      wdisplays
      mission-center
      libnotify # toggle-eyecare.sh 的 notify-send
      dotool # gamepad-keepawake.sh 拔手柄后的鼠标唤醒（需配合上面的 uinput 组）

      # GTK / Runtime
      (python3.withPackages (
        ps: with ps; [
          pygobject3
          pycairo
        ]
      ))

      jdk25
      jdk21
      gobject-introspection
      gtk3
      gtk4
      gtk-layer-shell
      adwaita-icon-theme
      pango
      glib
      cairo
      gdk-pixbuf

      # File Manager
      nautilus
      udiskie

      # Network
      firefox
      opencode

      # Tools
      warehouse
      obs-studio
      iloader
      libimobiledevice # idevice_id 

      # Games
      protonplus
      gamescope
      mangohud
      hmcl
    ];

    # Session Variables
    sessionVariables = {
      GI_TYPELIB_PATH = "/run/current-system/sw/lib/girepository-1.0:${pkgs.pango.out}/lib/girepository-1.0:${pkgs.glib.out}/lib/girepository-1.0:${pkgs.at-spi2-core.out}/lib/girepository-1.0:${pkgs.harfbuzz.out}/lib/girepository-1.0";
      GSETTINGS_SCHEMA_DIR = "${pkgs.gtk3}/share/gsettings-schemas/gtk+3-${pkgs.gtk3.version}/glib-2.0/schemas";
      XDG_DATA_DIRS = [
        "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"
      ];

      XMODIFIERS = "@im=fcitx";
      QT_IM_MODULES = "wayland;fcitx";
      SDL_IM_MODULE = "fcitx";
      GLFW_IM_MODULE = "fcitx";

      TERMINAL = "kitty";
    };
  };

  # ============================================================
  # Swap / Memory
  # ============================================================

  zramSwap = {
    enable = true;
    algorithm = "zstd";
  };

  # ============================================================
  # Decky Loader (Steam Big Picture Mode Plugin)
  # ============================================================

  jovian.decky-loader = {
    enable = true;
    user = "rinneko";
    stateDir = "/var/lib/decky-loader";
  };

  systemd.services.decky-loader.path = pkgs.lib.mkAfter [
    pkgs.procps
  ];

  # ============================================================
  # Nix Settings
  # ============================================================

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

  # ============================================================
  # NixOS State Version
  # ============================================================

  system.stateVersion = "26.05";
}
