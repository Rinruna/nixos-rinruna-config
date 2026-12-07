{ ... }:

{
  hardware = {
    bluetooth.enable = true;
    i2c.enable = true;
  };

  zramSwap = {
    enable = true;
    algorithm = "zstd";
  };
}
