{ lib, stdenvNoCC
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
      entry.png bullet.png "$themeDir"/
    install -m644 theme.script "$themeDir/theme.script"
    substituteInPlace "$themeDir/theme.script" \
      --replace '@KERNEL_RELEASE@' ${lib.escapeShellArg kernelRelease} \
      --replace '@NIXOS_RELEASE@' ${lib.escapeShellArg nixosRelease} \
      --replace '@NIXOS_BANNER@' ${lib.escapeShellArg nixosBanner}

    install -m644 theme.plymouth "$themeDir/nixos-verbose.plymouth"
    substituteInPlace "$themeDir/nixos-verbose.plymouth" \
      --replace '@themeDir@' "$themeDir"

    runHook postInstall
  '';

  meta = {
    description = "Hackintosh-style verbose boot Plymouth theme with a NixOS snowflake watermark";
    platforms = lib.platforms.all;
  };
}
