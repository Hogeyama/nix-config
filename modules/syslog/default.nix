{ ... }:
{
  services.rsyslogd = {
    enable = true;
    extraConfig = ''
      include(file="/etc/rsyslog/conf.d/*.conf" mode="optional")
    '';
  };

  # The home router (Buffalo) forwards its log here. Accept it from the
  # router alone: allowedUDPPorts would open 514 to the whole LAN and, over
  # IPv6, to anything the router lets through.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s 192.168.11.1/32 -p udp --dport 514 -j nixos-fw-accept
  '';
}
