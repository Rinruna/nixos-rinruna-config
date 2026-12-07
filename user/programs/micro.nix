{ ... }:

{
  programs.micro = {
    enable = true;
    settings = {
      colorscheme = "transparent";
    };
  };

  xdg.configFile = {
    "micro/colorschemes/transparent.micro".source = ./micro/colorschemes/transparent.micro;
    # micro creates bindings.json itself; keep it out of the store.
  };
}
