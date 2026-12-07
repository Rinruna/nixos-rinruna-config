{ lib, pkgs, ... }:

let
  filesIn = dir:
    lib.mapAttrs' (name: _: lib.nameValuePair "fish/${dir}/${name}" {
      source = ./. + "/${dir}/${name}";
    }) (lib.filterAttrs (_: type: type == "regular") (builtins.readDir (./. + "/${dir}")));
in
{
  programs.fish = {
    enable = true;
    interactiveShellInit = builtins.readFile ./config.fish;

    plugins = [
      {
        name = "autopair";
        src = pkgs.fishPlugins.autopair.src;
      }
      {
        name = "fzf-fish";
        src = pkgs.fishPlugins.fzf-fish.src;
      }
    ];
  };

  xdg.configFile = filesIn "conf.d" // filesIn "completions";
}
