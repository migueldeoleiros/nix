{ config, inputs, pkgs, vars, ... }:

# OpenClaw trial (spec: asustor openclaw-trial). Build-only until approved.
# Runs as a Home Manager systemd *user* service for `miguel` (not a dedicated
# unprivileged user: nix-openclaw only supports user services).
# Secrets live outside the Nix store; this file holds paths only.

let
  home = "/home/${vars.user}";
  stateDir = "${home}/.openclaw-trial"; # local disk, not NFS
  secretsRoot = "/var/lib/openclaw-trial";
  secrets = "${secretsRoot}/secrets";
in
{
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputs vars; };
    users.${vars.user} = {
      imports = [ inputs.nix-openclaw.homeManagerModules.openclaw ];

      home.username = vars.user;
      home.homeDirectory = home;
      home.stateVersion = "26.11";

      programs.openclaw = {
        enable = true;
        installApp = false;
        stateDir = stateDir;
        workspaceDir = "${stateDir}/workspace";

        # Values are file paths, read by the gateway wrapper at start-up.
        # Empty/missing file makes startup fail instead of falling back.
        environment = {
          CLAWHUB_DISABLE_TELEMETRY = "1";
        };

        config = {
          gateway = {
            mode = "local";
            bind = "loopback";
            port = 18789;
            resources.profile = "lean";
            # token comes from OPENCLAW_GATEWAY_TOKEN (file above)
          };

        };
      };
    };
  };
}
