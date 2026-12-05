{ pkgs, ... }:

{
  # Smartcard / PIV / OpenPGP support
  services.pcscd.enable = true;

  # Allow non-root access to YubiKey devices
  services.udev.packages = [ pkgs.yubikey-personalization ];

  environment.systemPackages = with pkgs; [
    yubikey-manager
    yubikey-personalization
    yubioath-flutter
    pcsc-tools
  ];

  # GPG agent for OpenPGP and SSH keys stored on the YubiKey
  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
  };

  # Optional: FIDO2/U2F PAM login.
  # Keep disabled until a recovery key is configured.
  # security.pam.u2f = {
  #   enable = true;
  #   control = "sufficient";
  #   cue = true;
  # };
}
