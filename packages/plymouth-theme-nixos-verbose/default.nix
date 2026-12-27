{ lib, stdenvNoCC, bash
, kernelRelease
, nixosRelease
, nixosBanner
}:

stdenvNoCC.mkDerivation {
  pname = "plymouth-theme-nixos-verbose";
  version = "1.0.0";

  src = ./.;

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    themeDir="$out/share/plymouth/themes/nixos-verbose"
    install -d "$themeDir"
    install -m644 watermark.png bar-track.png bar-fill.png cursor.png logo.png \
      entry.png bullet.png message-bg.png "$themeDir"/
    install -m644 theme.script "$themeDir/theme.script"
    substituteInPlace "$themeDir/theme.script" \
      --replace '@KERNEL_RELEASE@' ${lib.escapeShellArg kernelRelease} \
      --replace '@NIXOS_RELEASE@' ${lib.escapeShellArg nixosRelease} \
      --replace '@NIXOS_BANNER@' ${lib.escapeShellArg nixosBanner}

    install -m644 theme.plymouth "$themeDir/nixos-verbose.plymouth"
    substituteInPlace "$themeDir/nixos-verbose.plymouth" \
      --replace '@themeDir@' "$themeDir"

    # Real journal -> Plymouth display-message feeder and the quit handshake
    # wrapper shared by the initrd and stage-2 systemd units configured in
    # boot.nix.
    install -d "$out/bin"
    install -m755 feeder.sh "$out/bin/nixos-verbose-feeder"
    substituteInPlace "$out/bin/nixos-verbose-feeder" \
      --replace-fail '#!/usr/bin/env bash' "#!${bash}/bin/bash"
    install -m755 quit-plymouth.sh "$out/bin/nixos-verbose-quit"
    substituteInPlace "$out/bin/nixos-verbose-quit" \
      --replace-fail '#!/usr/bin/env bash' "#!${bash}/bin/bash"
    install -m755 progress-start.sh "$out/bin/nixos-verbose-progress-start"
    substituteInPlace "$out/bin/nixos-verbose-progress-start" \
      --replace-fail '#!/usr/bin/env bash' "#!${bash}/bin/bash"

    runHook postInstall
  '';

  meta = {
    description = "Hackintosh-style verbose boot Plymouth theme with a NixOS snowflake watermark";
    platforms = lib.platforms.all;
  };
}
