{ ... }:

{
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    settings = {
      capture = "wlr";
      locale = "zh";
    };
  };
}
