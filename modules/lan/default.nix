# Fixed addresses on the home LAN. raspi/ is deployed without Nix and keeps its
# own copies.
{ config, lib, ... }:
let
  cfg = config.my.lan;
  address = description: lib.mkOption {
    type = lib.types.str;
    inherit description;
  };
in
{
  options.my.lan = {
    router = address "IPv4 address of the home router.";
    raspi = address "IPv4 address of the Raspberry Pi.";
  };

  # `ssh raspi` from both NixOS and NixOS-WSL, which share no ~/.ssh. The Pi's
  # host key is pinned so that neither has to trust it on first use.
  config.programs.ssh = {
    knownHosts.raspi = {
      hostNames = [ "raspi" cfg.raspi ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIRwWmkh9cCgEmEbSgtSuE1HEtMaf5y5pddTUzZGFeOK";
    };
    extraConfig = ''
      Host raspi
        HostName ${cfg.raspi}
    '';
  };
}
