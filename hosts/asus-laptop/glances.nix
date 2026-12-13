{ config, lib, pkgs, ... }:
let
  chain = "asus-glances";
  nas = "192.168.1.135";
  laptop = "192.168.1.137";
  iface = "wlp2s0";
  port = 61208;
  guard = pkgs.writeShellScript "asus-glances-guard" ''
    set -eu
    export PATH=${lib.makeBinPath [ config.networking.firewall.package ]}
    revoke() {
      if iptables -w -nL ${chain} >/dev/null 2>&1; then
        iptables-restore -w --noflush <<'RULES'
    *filter
    -F ${chain}
    -A ${chain} -j DROP
    COMMIT
    RULES
      fi
    }
    case "''${1:-}" in
      stop) revoke; exit 0 ;;
      start) ;;
      *) exit 2 ;;
    esac
    trap 'revoke' EXIT
    iptables -w -N ${chain} 2>/dev/null || iptables -w -nL ${chain} >/dev/null
    iptables -w -C ${chain} -j DROP 2>/dev/null || iptables -w -A ${chain} -j DROP
    iptables -w -C INPUT -p tcp --dport ${toString port} -j ${chain} 2>/dev/null || \
      iptables -w -I INPUT 1 -p tcp --dport ${toString port} -j ${chain}
    ip6tables -w -C INPUT -p tcp --dport ${toString port} -j DROP 2>/dev/null || \
      ip6tables -w -I INPUT 1 -p tcp --dport ${toString port} -j DROP
    iptables-restore -w --noflush <<'RULES'
    *filter
    -F ${chain}
    -A ${chain} -i ${iface} -s ${nas}/32 -d ${laptop}/32 -j ACCEPT
    -A ${chain} -j DROP
    COMMIT
    RULES
    trap - EXIT
  '';
in
{
  # Keep Glances out of the system profile: changing it reloads D-Bus on switch.
  # The service still references the package by absolute path.
  options.environment.systemPackages = lib.mkOption {
    apply = packages: builtins.filter (p: p.outPath != config.services.glances.package.outPath) packages;
  };
  config = {
  assertions = [{
    assertion = config.networking.firewall.enable && config.networking.firewall.backend == "iptables";
    message = "Laptop Glances requires the enabled iptables firewall.";
  }];
  systemd.services.asus-glances-guard = {
    description = "NAS-only Glances ingress guard";
    requires = [ "firewall.service" ];
    after = [ "firewall.service" ];
    before = [ "glances.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${guard} start";
      ExecStop = "${guard} stop";
    };
  };
  services.glances = {
    enable = true;
    inherit port;
    openFirewall = false;
    extraArgs = [ "--webserver" "--bind" laptop "--disable-webui" "--disable-process" "--disable-plugin" "processlist,processcount" ];
  };
  systemd.services.glances = {
    requires = [ "asus-glances-guard.service" ];
    after = [ "asus-glances-guard.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    bindsTo = [ "asus-glances-guard.service" ];
    unitConfig.StartLimitIntervalSec = 0;
    # Glances can exit 0 right after startup on this host; Restart=on-failure never
    # fired for that, leaving HA without laptop CPU/RAM.
    serviceConfig.Restart = lib.mkForce "always";
    serviceConfig.RestartSec = "5s";
  };
  };
}
