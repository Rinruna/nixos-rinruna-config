{ lib, ... }:

let
  scripts = [
    "brightness.sh"
    "scratch-toggle.sh"
    "session-shell.sh"
    "shell-action.sh"
    "toggle-eyecare.sh"
  ];
in
{
  xdg.configFile = {
    "umbriel/config.toml".source = ./config.toml;
    "umbriel/visuals_normal.toml".source = ./visuals_normal.toml;
    "umbriel/visuals_eyecare.toml".source = ./visuals_eyecare.toml;
    # visuals.toml is a runtime symlink managed by toggle-eyecare.sh.
  };

  home.file = builtins.listToAttrs (map (name: {
    name = ".config/umbriel/scripts/${name}";
    value = {
      source = ./. + "/scripts/${name}";
      executable = true;
    };
  }) scripts);

  # Seed the runtime symlink on first activation; later toggles keep their state.
  home.activation.umbrielVisuals = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ ! -e "$HOME/.config/umbriel/visuals.toml" ]; then
      ln -sfn visuals_normal.toml "$HOME/.config/umbriel/visuals.toml"
    fi
  '';
}
