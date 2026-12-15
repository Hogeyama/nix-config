# SSH from the Raspberry Pi. The only key accepted from there is claude-wake's,
# which ./claude-rc limits to starting, listing and stopping Claude Remote
# Control.
#
# The Pi's key sits unencrypted on its disk and this PC has passwordless sudo,
# so the key alone must not be enough: logins from the Pi also need a TOTP code.
# Enrol with `google-authenticator`; until then they are refused. Only
# claude-rc-ctl, which can do no more than list and stop, is exempt.
{ config, lib, pkgs, env, ... }:
let
  totp = config.sops.secrets.google-authenticator.path;
  user = env.user.name;
  file = "${env.user.homeDirectory}/.google_authenticator";
in
{
  # One TOTP secret for NixOS and NixOS-WSL, kept in sops. pam writes used codes
  # back to the file, so it cannot be the read-only secret itself: copy it, and
  # again only when the secret (its first line) changes.
  sops.secrets.google-authenticator.sopsFile = ../../secrets/common.yaml;
  system.activationScripts.google-authenticator = {
    deps = [ "setupSecrets" ];
    text = ''
      if [ -r ${totp} ] && [ "$(head -n1 ${totp})" != "$(head -n1 ${file} 2>/dev/null)" ]; then
        install -m 400 -o ${user} -g ${user} ${totp} ${file}
      fi
    '';
  };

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
    Match Address ${config.my.lan.raspi}
      KbdInteractiveAuthentication yes
      AuthenticationMethods publickey,keyboard-interactive
  '';
}
