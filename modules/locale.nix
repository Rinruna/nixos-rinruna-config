{ ... }:

{
  time.timeZone = "Asia/Shanghai";

  i18n = {
    defaultLocale = "zh_CN.UTF-8";
    extraLocaleSettings.LC_TIME = "zh_CN.UTF-8";
  };
}
