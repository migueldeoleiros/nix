{
  config,
  lib,
  pkgs,
  ...
}:

let
  chain = "asus-anki-ingress";
  original4 = "-p tcp -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.1.137 --ctorigdstport 8020";
  original6 = "-p tcp -m conntrack --ctdir ORIGINAL --ctorigdstport 8020";
  allowNas = "-i wlp2s0 -s 192.168.1.135/32 -j RETURN";
  guard = pkgs.writeShellScript "asus-anki-firewall" ''
    set -euo pipefail
    export PATH=${
      lib.makeBinPath [
        config.networking.firewall.package
        pkgs.util-linux
      ]
    }
    case "''${1:-}" in start|stop) ;; *) exit 2 ;; esac
    exec 9>/run/asus-anki-firewall.lock
    flock -x 9
    for tool in iptables ip6tables; do
      if [ "$tool" = iptables ]; then
        original='${original4}'
      else
        original='${original6}'
      fi
      for table in mangle filter; do
        "$tool" -w -t "$table" -N ${chain} 2>/dev/null || \
          "$tool" -w -t "$table" -nL ${chain} >/dev/null
        "$tool" -w -t "$table" -C ${chain} -j DROP 2>/dev/null || \
          "$tool" -w -t "$table" -A ${chain} -j DROP
      done
      # Pre-DNAT guard: Docker FORWARD churn cannot displace it.
      "$tool" -w -t mangle -C PREROUTING $original -j ${chain} 2>/dev/null || \
        "$tool" -w -t mangle -I PREROUTING 1 $original -j ${chain}
      # Matches the original tuple, so post-DNAT port 8000 is still covered.
      "$tool" -w -N DOCKER-USER 2>/dev/null || "$tool" -w -nL DOCKER-USER >/dev/null
      "$tool" -w -C DOCKER-USER $original -j ${chain} 2>/dev/null || \
        "$tool" -w -I DOCKER-USER 1 $original -j ${chain}
      "$tool" -w -C FORWARD -j DOCKER-USER 2>/dev/null || \
        "$tool" -w -I FORWARD 1 -j DOCKER-USER
      "$tool" -w -C INPUT $original -j ${chain} 2>/dev/null || \
        "$tool" -w -I INPUT 1 $original -j ${chain}
    done
    for table in mangle filter; do
      if [ "$1" = start ]; then
        iptables-restore -w --noflush <<RULES
    *$table
    -F ${chain}
    -A ${chain} ${allowNas}
    -A ${chain} -j DROP
    COMMIT
    RULES
      else
        iptables-restore -w --noflush <<RULES
    *$table
    -F ${chain}
    -A ${chain} -j DROP
    COMMIT
    RULES
      fi
      # IPv6 8020 is always dropped.
      ip6tables-restore -w --noflush <<RULES
    *$table
    -F ${chain}
    -A ${chain} -j DROP
    COMMIT
    RULES
    done
  '';
in
{
  assertions = [
    {
      assertion =
        config.networking.firewall.enable
        && config.networking.firewall.backend == "iptables"
        && config.virtualisation.docker.enable;
      message = "asus-laptop Anki ingress requires Docker and the iptables firewall.";
    }
  ];

  networking.firewall = {
    extraCommands = lib.mkAfter "${guard} start";
    extraStopCommands = lib.mkBefore "${guard} stop";
  };

  systemd.services.docker = {
    requires = [ "firewall.service" ];
    after = [ "firewall.service" ];
    # Don't restart Docker (and the paired Portainer Agent) just to install hooks.
    restartIfChanged = false;
    preStart = lib.mkBefore ''
      ${pkgs.systemd}/bin/systemctl is-active --quiet firewall.service
      ${guard} start
    '';
    postStart = lib.mkAfter "${guard} start";
  };
}
