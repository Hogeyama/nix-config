# Send this PC's IPv4 through the Raspberry Pi that terminates the v6mig
# IPIP tunnel, so it goes out from the fixed IPv4 instead of the home
# router's shared DS-Lite address.
#
# The kernel does not notice a dead gateway on its own, so a loop pings the
# Pi and keeps a default route through it only while it answers; otherwise
# the DHCP default route via the home router (metric 100) takes over again.
# A tunnel that is down while the Pi itself is up is not detected.
{ config, pkgs, ... }:
let
  gateway = config.my.lan.raspi;
  # Below the DHCP default routes (NetworkManager 100, dhcpcd 1002).
  metric = "50";
in
{
  systemd.services.v6mig-gateway = {
    description = "Route IPv4 through the v6mig-ipip host while it answers";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [ pkgs.iproute2 pkgs.iputils ];
    # Switch after 2 answers in a row, back after 3 misses (about 9 s).
    script = ''
      up=0 down=0
      while true; do
        if ping -4 -c 1 -W 1 -q ${gateway} >/dev/null 2>&1; then
          up=$((up + 1)) down=0
        else
          down=$((down + 1)) up=0
        fi
        present=$(ip -4 route show default via ${gateway} metric ${metric})
        if [ "$up" -ge 2 ] && [ -z "$present" ]; then
          if ip -4 route replace default via ${gateway} metric ${metric}; then
            echo "${gateway} answers: routing IPv4 through it"
          fi
        elif [ "$down" -ge 3 ] && [ -n "$present" ]; then
          if ip -4 route del default via ${gateway} metric ${metric}; then
            echo "${gateway} does not answer: back to the DHCP default route"
          fi
        fi
        sleep 2
      done
    '';
    # Stopping the service leaves the router's default route in charge.
    postStop = "ip -4 route del default via ${gateway} metric ${metric} 2>/dev/null || true";
    serviceConfig = {
      Restart = "always";
      RestartSec = 5;
    };
  };
}
