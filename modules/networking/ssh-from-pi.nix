# SSH from the Raspberry Pi, where an unattended Claude Code runs.
#
# The Pi's key sits unencrypted on its disk and this PC has passwordless sudo,
# so the key alone must not be enough: connections from the Pi also need a TOTP
# code. Enrol with `google-authenticator`; until then they are refused.
{ config, lib, pkgs, ... }:
let
  piAddress = "192.168.11.7";
in
{
  users.users.hogeyama.openssh.authorizedKeys.keys = [
    ''from="${piAddress}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJb7iOiRr785k/wiI+Bs5rql1iY472C1ZMYAZJ4cxSmp raspi-claude-to-pc''
  ];

  # security.pam.services.sshd.googleAuthenticator.enable is silently ignored
  # while password auth is off (unixAuth = false), so add the rule by hand.
  # "sufficient" because the stack ends in pam_deny, which would otherwise
  # reject even a correct code.
  security.pam.services.sshd.rules.auth.totp = {
    order = config.security.pam.services.sshd.rules.auth.deny.order - 10;
    control = "sufficient";
    modulePath = "${pkgs.google-authenticator}/lib/security/pam_google_authenticator.so";
    settings.no_increment_hotp = true;
  };

  # A Match block runs to the end of the file, so it has to come last.
  services.openssh.extraConfig = lib.mkAfter ''
    Match Address ${piAddress}
      KbdInteractiveAuthentication yes
      AuthenticationMethods publickey,keyboard-interactive
  '';
}
