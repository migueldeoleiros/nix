{ config, lib, pkgs, ... }:

# Local Org knowledge-base service for a workstation. Runs the same org-kb API as asus-laptop,
# but against this machine's own synced copy of the notes, and gives Pi / OpenCode a stdio MCP
# adapter pointed at it. The always-on instance on asus-laptop stays the endpoint for phones
# and Pebble. Permissions are file tags (`tasks`, `ai`); `private/`, `journal/` and `finances/`
# are never read or indexed (see pkgs/org-kb/README.md).
let
  cfg = config.miguel.orgKb;
  orgKb = pkgs.callPackage ../../../pkgs/org-kb { };
  dataDir = "${config.xdg.dataHome}/org-kb";
  tokenFile = "${dataDir}/token";

  ensureToken = pkgs.writeShellScript "org-kb-ensure-token" ''
    set -eu
    umask 077
    ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg dataDir}/state
    if [ ! -s ${lib.escapeShellArg tokenFile} ]; then
      ${pkgs.coreutils}/bin/head -c 32 /dev/urandom | ${pkgs.coreutils}/bin/base64 > ${lib.escapeShellArg tokenFile}
    fi
  '';

  mcpLocal = pkgs.writeShellScript "org-kb-mcp-local" ''
    export ORG_KB_URL=http://127.0.0.1:${toString cfg.port}
    export ORG_KB_TOKEN_FILE=${tokenFile}
    exec ${orgKb}/bin/org-kb-mcp
  '';
in
{
  options.miguel.orgKb = {
    enable = lib.mkEnableOption "the local Org knowledge-base service and its MCP adapter";
    root = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/notes";
      description = "The synced notes tree this machine serves.";
    };
    port = lib.mkOption { type = lib.types.port; default = 8765; };
    inbox = lib.mkOption { type = lib.types.str; default = "inbox.org"; };
    archive = lib.mkOption {
      type = lib.types.str;
      default = "archive.org";
      description = "Task file (relative to root) that receives archived entries.";
    };
    mcpCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${mcpLocal}";
      description = "Stdio MCP command for agent harnesses (Pi, OpenCode).";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.org-kb = {
      Unit.Description = "Org knowledge-base API (local copy of the notes)";
      Service = {
        ExecStartPre = "${ensureToken}";
        ExecStart = "${orgKb}/bin/org-kb-api";
        Environment = [
          "ORG_KB_HOST=127.0.0.1"
          "ORG_KB_PORT=${toString cfg.port}"
          "ORG_KB_ROOT=${cfg.root}"
          "ORG_KB_STATE=${dataDir}/state"
          "ORG_KB_TOKEN_FILE=${tokenFile}"
          "ORG_KB_INBOX=${cfg.inbox}"
          "ORG_KB_ARCHIVE=${cfg.archive}"
        ];
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
