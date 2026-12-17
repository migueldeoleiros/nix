{ config, lib, pkgs, vars, ... }:

# Org knowledge-base pilot (spec: org-knowledge-base-pilot). DISABLED by default:
# importing this module changes nothing until `services.org-kb-pilot.enable = true`.
# One shared Org tree under dataDir/notes (everything the agents may read; the user's
# `private/` tree is never placed on this host). Pilot data is synthetic. The service
# runs as its own user; OpenClaw (user `miguel`) can reach the API only through the
# token, never the Org files. Permissions inside the tree are file tags (`tasks`, `ai`).

let
  cfg = config.services.org-kb-pilot;
  orgKb = pkgs.callPackage ../../pkgs/org-kb { };
  secretsDir = "${cfg.dataDir}/secrets";
  tokenFile = "${secretsDir}/token";

  mcpWrapper = pkgs.writeShellScript "org-kb-mcp" ''
    export ORG_KB_URL=http://127.0.0.1:${toString cfg.port}
    export ORG_KB_TOKEN_FILE=${tokenFile}
    exec ${orgKb}/bin/org-kb-mcp
  '';
in
{
  options.services.org-kb-pilot = {
    enable = lib.mkEnableOption "the Org knowledge-base pilot API (synthetic data)";
    dataDir = lib.mkOption { type = lib.types.path; default = "/var/lib/org-kb-pilot"; };
    port = lib.mkOption { type = lib.types.port; default = 8765; };
    inbox = lib.mkOption {
      type = lib.types.str;
      default = "inbox.org";
      description = "Task file (relative to the tree) used when a task names no file. Created if missing.";
    };
    archive = lib.mkOption {
      type = lib.types.str;
      default = "archive.org";
      description = "Task file that receives archived entries. Point at the existing archive to reuse it.";
    };
    syncthing = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run Syncthing as the `org-kb` user so the notes tree (the shared `notes` folder, `private/`
        included) lands in dataDir/notes. Devices and the folder are paired in its GUI, like on the
        workstations. The GUI is a unix socket inside a directory only `org-kb` can enter (and it still
        needs the API key), so the agents (user `miguel`) cannot reconfigure sync.
      '';
    };
    mcpCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${mcpWrapper}";
      description = "Stdio MCP adapter wrapper for OpenClaw's `mcp.servers`.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.org-kb = { };
    users.groups.org-kb-clients = { };
    users.users.org-kb = {
      isSystemUser = true;
      group = "org-kb";
      home = cfg.dataDir;
    };
    # The OpenClaw gateway runs as this user and may use the API token, nothing else.
    users.users.${vars.user}.extraGroups = [ "org-kb-clients" ];

    # Roots are private to org-kb. Token is delivered attended (root writes it via sudo),
    # same as the OpenClaw secrets.
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0711 org-kb org-kb -"
      "d ${cfg.dataDir}/notes 0750 org-kb org-kb -"
      "d ${cfg.dataDir}/state 0750 org-kb org-kb -"
      "d ${secretsDir} 0750 org-kb org-kb-clients -"
      "f ${tokenFile} 0640 org-kb org-kb-clients -"
    ];

    systemd.services.org-kb-pilot = {
      description = "Org knowledge-base pilot API";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      unitConfig.ConditionFileNotEmpty = tokenFile;
      environment = {
        ORG_KB_HOST = "127.0.0.1";
        ORG_KB_PORT = toString cfg.port;
        ORG_KB_ROOT = "${cfg.dataDir}/notes";
        ORG_KB_INBOX = cfg.inbox;
        ORG_KB_ARCHIVE = cfg.archive;
        ORG_KB_STATE = "${cfg.dataDir}/state";
        ORG_KB_TOKEN_FILE = tokenFile;
      };
      serviceConfig = {
        ExecStart = "${orgKb}/bin/org-kb-api";
        User = "org-kb";
        Group = "org-kb";
        UMask = "0027";
        Restart = "on-failure";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
        RestrictNamespaces = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        CapabilityBoundingSet = "";
        ReadWritePaths = [ cfg.dataDir ];
      };
    };
    # Syncthing for the notes tree. Not declarative on purpose (like nitro/framework): the device IDs
    # and the `notes` folder (id 1nsi5-clx0n, path dataDir/notes) are set up once in the GUI.
    # Access it as root:  sudo -u org-kb curl --unix-socket <dataDir>/syncthing/gui.sock ...
    services.syncthing = lib.mkIf cfg.syncthing {
      enable = true;
      user = "org-kb";
      group = "org-kb";
      dataDir = "${cfg.dataDir}/syncthing";
      guiAddress = "unix://${cfg.dataDir}/syncthing/gui.sock";
      openDefaultPorts = true;
    };
    systemd.tmpfiles.settings."org-kb-stignore" = lib.mkIf cfg.syncthing {
      "${cfg.dataDir}/notes/.stignore"."f" = {
        user = "org-kb";
        group = "org-kb";
        mode = "0640";
        argument = "*.orgkb.tmp\n/.git\n/.org-caldav";
      };
    };
    # Only the API (loopback) and Syncthing's sync ports are exposed; see openDefaultPorts above.
  };
}
