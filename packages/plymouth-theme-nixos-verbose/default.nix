{ lib, stdenv, bash, python3
, plymouth, libevdev, libxkbcommon, linuxHeaders
, kernelRelease
, nixosRelease
, nixosBanner
}:

let
  plymouthDev = lib.getDev plymouth;
  libevdevDev = lib.getDev libevdev;
  libxkbcommonDev = lib.getDev libxkbcommon;
  linuxHeadersDev = lib.getDev linuxHeaders;
  plymouthLib = lib.getLib plymouth;
in

stdenv.mkDerivation {
  pname = "plymouth-theme-nixos-verbose";
  version = "1.0.0";

  src = ./.;

  dontConfigure = true;
  dontBuild = true;

  buildInputs = [
    python3
    plymouth
    libevdev
    libxkbcommon
    linuxHeaders
  ];

  installPhase = ''
    runHook preInstall

    themeDir="$out/share/plymouth/themes/nixos-verbose"
    install -d "$themeDir"
    install -m644 watermark.png bar-track.png bar-fill.png cursor.png logo.png \
      entry.png bullet.png message-bg.png "$themeDir"/

    # Dedicated native Plymouth boot-splash renderer plugin.
    plyInclude="${plymouthDev}/include/plymouth-1"
    evInclude="${libevdevDev}/include/libevdev-1.0"
    kbInclude="${libxkbcommonDev}/include"
    linuxInclude="${linuxHeadersDev}/include"
    plyLib="${plymouthLib}/lib"

    mkdir -p "$out/build"
    $CC -c -fPIC plugin/nixos-verbose.c \
      -Iplugin \
      -I"$plyInclude/ply" \
      -I"$plyInclude/ply-splash-core" \
      -I"$plyInclude/ply-splash-graphics" \
      -I"$evInclude" \
      -I"$kbInclude" \
      -I"$linuxInclude" \
      -o "$out/build/nixos-verbose.o"
    $CC -shared -o "$out/build/nixos-verbose.so" "$out/build/nixos-verbose.o" \
      -L"$plyLib" -lply-splash-core -lply-splash-graphics -lply
    install -m644 "$out/build/nixos-verbose.so" "$themeDir"/
    rm -r "$out/build"

    install -m644 theme.plymouth "$themeDir/nixos-verbose.plymouth"
    substituteInPlace "$themeDir/nixos-verbose.plymouth" \
      --replace '@themeDir@' "$themeDir"

    # Real journal -> Plymouth display-message feeder and the quit handshake
    # wrapper shared by the initrd and stage-2 systemd units configured in
    # boot.nix.
    install -d "$out/bin"
    install -m755 scripts/feeder.sh "$out/bin/nixos-verbose-feeder"
    substituteInPlace "$out/bin/nixos-verbose-feeder" \
      --replace-fail '#!/usr/bin/env bash' "#!${bash}/bin/bash"
    install -m755 scripts/quit-plymouth.sh "$out/bin/nixos-verbose-quit"
    substituteInPlace "$out/bin/nixos-verbose-quit" \
      --replace-fail '#!/usr/bin/env bash' "#!${bash}/bin/bash"

    runHook postInstall
  '';

  meta = {
    description = "Verbose boot Plymouth theme with a NixOS snowflake watermark";
    platforms = lib.platforms.all;
  };
}
