{ pkgs, ... }:

let
  version = "0.1.0-beta.7";

  # Prebuilt static engine; the full build embeds doona.
  honk = pkgs.stdenvNoCC.mkDerivation {
    pname = "honk-core";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://github.com/daeuniverse/honk/releases/download/v${version}/honk-core-v${version}-x86_64-unknown-linux-musl-full.tar.gz";
      hash = "sha256-nz0iSo3OOPfhUcYUB6tu3bPHoYJ18T6zdDMCsaEgxmw=";
    };

    dontUnpack = true;

    installPhase = ''
      mkdir -p $out/bin
      tar -xzf $src --strip-components=1 -C $out/bin \
        honk-core-v${version}-x86_64-unknown-linux-musl-full/honk-core
      chmod +x $out/bin/honk-core
    '';
  };

  assets = pkgs.symlinkJoin {
    name = "honk-assets";
    paths = [
      pkgs.v2ray-geoip
      pkgs.v2ray-domain-list-community
    ];
  };
in
{
  environment.systemPackages = [ honk ];

  systemd.services.honk = {
    description = "honk transparent proxy engine";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "systemd-sysctl.service"
      "home-manager-rinneko.service"
    ];
    conflicts = [ "dae.service" ];
    unitConfig.RequiresMountsFor = "/home/rinneko";

    environment.DAE_LOCATION_ASSET = "${assets}/share/v2ray";

    serviceConfig = {
      Type = "notify";
      User = "root";
      StateDirectory = "honk";
      WorkingDirectory = "/var/lib/honk";
      ExecStart = "${honk}/bin/honk-core --disable-timestamp -c /home/rinneko/.config/honk/config.dae";
      ExecReload = "${honk}/bin/honk-core reload";
      Restart = "on-abnormal";
      RestartSec = "5s";
      TimeoutStartSec = 120;
      TimeoutStopSec = 30;
      LimitNPROC = 4096;
      LimitNOFILE = 1048576;
      LimitMEMLOCK = "infinity";
      OOMScoreAdjust = -100;
      UMask = "0077";
    };
  };
}
