{ ... }:

{
  programs.starship = {
    enable = true;
    enableFishIntegration = false;
    settings = builtins.fromTOML (builtins.readFile ./starship.toml);
  };
}
