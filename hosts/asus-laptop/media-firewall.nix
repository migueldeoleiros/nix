{
  config,
  lib,
  pkgs,
  ...
}:

let
  ui = "asus-media-ui";
  input = "asus-media-ui-in";
  peer = "asus-media-peer";
  ports = "7878 8989 9696 8686 8080 5030 8265 5005";
  guard = pkgs.writeShellScript "asus-media-firewall" ''
    set -euo pipefail
    export PATH=${
      lib.makeBinPath [
        config.networking.firewall.package
        pkgs.util-linux
      ]
    }
    case "''${1:-}" in start|stop) ;; *) exit 2 ;; esac
    exec 9>/run/asus-media-firewall.lock
    flock -x 9
    revoke() {
      # On error/signal, fall back to DROP-only; hooks stay attached.
      set +e
      for tool in iptables ip6tables; do
        for table in mangle filter; do
          for chain in ${ui} ${input} ${peer}; do
            if "$tool" -w -t "$table" -nL "$chain" >/dev/null 2>&1; then
              "$tool-restore" -w --noflush <<RULES
    *$table
    -F $chain
    -A $chain -j DROP
    COMMIT
    RULES
            fi
          done
        done
      done
    }
    onExit() {
      rc=$?
      trap - EXIT HUP INT TERM
      if [ "$rc" -ne 0 ]; then revoke; fi
      exit "$rc"
    }
    trap onExit EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    for tool in iptables ip6tables; do
      for table in mangle filter; do
        "$tool" -w -t "$table" -N ${ui} 2>/dev/null || \
          "$tool" -w -t "$table" -nL ${ui} >/dev/null
        "$tool" -w -t "$table" -C ${ui} -j DROP 2>/dev/null || \
          "$tool" -w -t "$table" -A ${ui} -j DROP
      done
      if [ "$tool" = iptables ]; then
        for chain in ${input} ${peer}; do
          "$tool" -w -N "$chain" 2>/dev/null || "$tool" -w -nL "$chain" >/dev/null
          "$tool" -w -C "$chain" -j DROP 2>/dev/null || "$tool" -w -A "$chain" -j DROP
        done
      fi
      "$tool" -w -N DOCKER-USER 2>/dev/null || "$tool" -w -nL DOCKER-USER >/dev/null
      for port in ${ports}; do
        if [ "$tool" = iptables ]; then
          original="-p tcp -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.1.137 --ctorigdstport $port"
          inputChain=${input}
        else
          original="-p tcp -m conntrack --ctdir ORIGINAL --ctorigdstport $port"
          inputChain=${ui}
        fi
        "$tool" -w -t mangle -C PREROUTING $original -j ${ui} 2>/dev/null || \
          "$tool" -w -t mangle -I PREROUTING 1 $original -j ${ui}
        # Original-tuple match: host 5005 still matches after DNAT to 5000.
        "$tool" -w -C DOCKER-USER $original -j ${ui} 2>/dev/null || \
          "$tool" -w -I DOCKER-USER 1 $original -j ${ui}
        "$tool" -w -C INPUT $original -j "$inputChain" 2>/dev/null || \
          "$tool" -w -I INPUT 1 $original -j "$inputChain"
      done
      "$tool" -w -C FORWARD -j DOCKER-USER 2>/dev/null || \
        "$tool" -w -I FORWARD 1 -j DOCKER-USER
    done
    # qBittorrent peer port 6881: open to any source (userland-proxy INPUT path only).
    for protocol in tcp udp; do
      iptables -w -C INPUT -p "$protocol" -d 192.168.1.137 --dport 6881 \
        -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.1.137 --ctorigdstport 6881 \
        -j ${peer} 2>/dev/null || \
        iptables -w -I INPUT 1 -p "$protocol" -d 192.168.1.137 --dport 6881 \
          -m conntrack --ctdir ORIGINAL --ctorigdst 192.168.1.137 --ctorigdstport 6881 -j ${peer}
    done
    for table in mangle filter; do
      if [ "$1" = start ]; then
        iptables-restore -w --noflush <<RULES
    *$table
    -F ${ui}
    -A ${ui} -i wlp2s0 -s 192.168.1.0/24 -j RETURN
    -A ${ui} -i lo -s 192.168.1.137/32 -j RETURN
    -A ${ui} -j DROP
    COMMIT
    RULES
      else
        iptables-restore -w --noflush <<RULES
    *$table
    -F ${ui}
    -A ${ui} -j DROP
    COMMIT
    RULES
      fi
      ip6tables-restore -w --noflush <<RULES
    *$table
    -F ${ui}
    -A ${ui} -j DROP
    COMMIT
    RULES
    done
    if [ "$1" = start ]; then
      iptables-restore -w --noflush <<RULES
    *filter
    -F ${input}
    -A ${input} -j ${ui}
    -A ${input} -j ACCEPT
    -F ${peer}
    -A ${peer} -i wlp2s0 -j ACCEPT
    -A ${peer} -j DROP
    COMMIT
    RULES
    else
      iptables-restore -w --noflush <<RULES
    *filter
    -F ${input}
    -A ${input} -j DROP
    -F ${peer}
    -A ${peer} -j DROP
    COMMIT
    RULES
    fi
  '';
in
{
  assertions = [
    {
      assertion =
        config.networking.firewall.enable
        && config.networking.firewall.backend == "iptables"
        && config.virtualisation.docker.enable;
      message = "asus-laptop media ingress requires Docker and the iptables firewall.";
    }
  ];

  networking.firewall = {
    extraCommands = lib.mkAfter "${guard} start";
    extraStopCommands = lib.mkBefore "${guard} stop";
  };

  systemd.services.docker = {
    requires = [ "firewall.service" ];
    after = [ "firewall.service" ];
    restartIfChanged = false;
    preStart = lib.mkBefore ''
      ${pkgs.systemd}/bin/systemctl is-active --quiet firewall.service
      ${guard} start
    '';
    postStart = lib.mkAfter "${guard} start";
  };
}
