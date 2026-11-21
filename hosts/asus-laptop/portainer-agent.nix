{
  config,
  lib,
  pkgs,
  ...
}:

let
  nasAddress = "192.168.1.135";
  laptopAddress = "192.168.1.137"; # Needs a router DHCP reservation.
  lanInterface = "wlp2s0";
  chain = "asus-portainer-agent";
  allowNas = "-i ${lanInterface} -s ${nasAddress}/32 -d ${laptopAddress}/32 -j ACCEPT";
in
{
  assertions = [
    {
      assertion = config.networking.firewall.enable && config.networking.firewall.backend == "iptables";
      message = "asus-laptop Portainer Agent requires the enabled iptables INPUT guard.";
    }
    {
      assertion = config.virtualisation.docker.enable;
      message = "asus-laptop Portainer Agent requires Docker's local Unix socket.";
    }
  ];

  virtualisation.oci-containers = {
    backend = "docker";
    containers.portainer-agent = {
      # Must match the NAS Portainer CE version.
      image = "portainer/agent:2.45.4@sha256:481254e877ca278b8d6e4ffd37e352ee221fbf712dfb4635edf93c6378ae8c35";
      networks = [ "host" ];
      ports = [ ]; # Never publish/DNAT: host-network traffic traverses INPUT.
      privileged = false;
      environment = {
        AGENT_HOST = laptopAddress;
        AGENT_PORT = "9001";
        # No AGENT_SECRET: NAS Portainer has none. Pairing resets on every Agent restart.
      };
      volumes = [
        "/var/run/docker.sock:/var/run/docker.sock"
        "/var/lib/docker/volumes:/var/lib/docker/volumes"
      ];
      # Docker socket access is root-equivalent; only the NAS may reach it (firewall below).
    };
  };

  networking.firewall = {
    # NAS-only guard on 9001; stays DROP-only on firewall stop (stock stop fails open).
    extraCommands = ''
      iptables -w -N ${chain} 2>/dev/null || iptables -w -nL ${chain} >/dev/null
      iptables -w -C ${chain} -j DROP 2>/dev/null || iptables -w -A ${chain} -j DROP
      iptables -w -C INPUT -p tcp --dport 9001 -j ${chain} 2>/dev/null || \
        iptables -w -I INPUT 1 -p tcp --dport 9001 -j ${chain}
      ip6tables -w -C INPUT -p tcp --dport 9001 -j DROP 2>/dev/null || \
        ip6tables -w -I INPUT 1 -p tcp --dport 9001 -j DROP
      iptables-restore -w --noflush <<'PORTAINER_RULES'
      *filter
      -F ${chain}
      -A ${chain} ${allowNas}
      -A ${chain} -j DROP
      COMMIT
      PORTAINER_RULES
    '';
    extraStopCommands = ''
      if iptables -w -nL ${chain} >/dev/null 2>&1; then
        iptables-restore -w --noflush <<'PORTAINER_STOP_RULES'
      *filter
      -F ${chain}
      -A ${chain} -j DROP
      COMMIT
      PORTAINER_STOP_RULES
      fi
    '';
  };

  systemd.services.docker-portainer-agent = {
    requires = [
      "docker.service"
      "firewall.service"
    ];
    after = [ "firewall.service" ];
    bindsTo = [ "firewall.service" ];
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig.RestartSec = "10s";
    path = [ config.networking.firewall.package ];
    preStart = lib.mkBefore ''
      ${pkgs.systemd}/bin/systemctl is-active --quiet firewall.service
      iptables -w -C INPUT -p tcp --dport 9001 -j ${chain}
      iptables -w -C ${chain} ${allowNas}
      iptables -w -C ${chain} -j DROP
      ip6tables -w -C INPUT -p tcp --dport 9001 -j DROP
    '';
  };
}
