{ ... }:

{
  # Share micro config with root.
  systemd.tmpfiles.rules = [
    "L+ /root/.config/micro - - - - /home/rinneko/.config/micro"
  ];
}
