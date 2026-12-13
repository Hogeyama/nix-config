{ config, options, ... }:
{
  services.rsyslogd = {
    enable = true;
    # Keep the router's log apart from this PC's, which is far noisier. `stop`
    # only works ahead of the stock rules, and those come before extraConfig.
    defaultConfig = ''
      if $fromhost-ip == '${config.my.lan.router}' then {
        action(type="omfile" file="/var/log/router.log")
        stop
      }

      ${options.services.rsyslogd.defaultConfig.default}
    '';
    extraConfig = ''
      include(file="/etc/rsyslog/conf.d/*.conf" mode="optional")
    '';
  };

  # NixOS does not rotate these by itself. The timer runs hourly, so maxsize
  # also catches a program that floods the log within a week.
  services.logrotate.settings.rsyslog = {
    files = [
      "/var/log/messages"
      "/var/log/warn"
      "/var/log/router.log"
    ];
    frequency = "weekly";
    maxsize = "500M";
    rotate = 4;
    compress = true;
    delaycompress = true;
    missingok = true;
    notifempty = true;
    create = "0644 root root";
    sharedscripts = true;
    postrotate = "systemctl kill --signal=HUP syslog.service";
  };

  # The home router (Buffalo) forwards its log here. Accept it from the
  # router alone: allowedUDPPorts would open 514 to the whole LAN and, over
  # IPv6, to anything the router lets through.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s ${config.my.lan.router}/32 -p udp --dport 514 -j nixos-fw-accept
  '';
}
