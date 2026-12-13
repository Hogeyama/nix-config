{ pkgs, ... }:
{
  imports = [
    ./claude-rc
    ./ssh-from-pi.nix
    ./v6mig-gateway.nix
  ];

  networking = {
    # wpa_supplicant is enabled and DBus-controlled by NetworkManager
    # (networking.networkmanager sets wireless.enable since nixos-26.05).
    networkmanager = {
      enable = true;
    };
    useDHCP = pkgs.lib.mkForce true;
    dhcpcd.denyInterfaces = [ "veth*" ];
    # Let the Raspberry Pi (192.168.11.7) power this PC on with a magic packet.
    interfaces.enp0s31f6.wakeOnLan.enable = true;
    firewall = {
      allowedUDPPorts = [ 30000 ];
      trustedInterfaces = [ "docker0" ];
    };
  };
}
