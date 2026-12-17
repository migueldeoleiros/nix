{ config, pkgs, lib, ... }:
let
  cfg = config.miguel.pi;
  mcpConfig = import ./config/mcp.nix;
  braveSearchCommand = import ../brave-search-mcp.nix {
    inherit pkgs;
    agentSecretsPackage = config.miguel.agentSecrets.package;
  };
  orgKb = config.miguel.orgKb or { enable = false; };
  render = source: keys: values: builtins.replaceStrings keys values source;
  engramPackage = pkgs.callPackage ../../../../pkgs/engram.nix { };
  engramMcp = profile: pkgs.writeShellApplication {
    name = "pi-engram-${profile}-mcp";
    runtimeInputs = [ engramPackage pkgs.git ];
    text = render (builtins.readFile ./scripts/engram-mcp.sh)
      [ "@ENGRAM_DATA_DIR@" "@ENGRAM_EXE@" ]
      [ (lib.escapeShellArg "${config.xdg.dataHome}/pi-engram/${profile}") (lib.escapeShellArg "${engramPackage}/bin/engram") ];
  };
  codegraphMcp = pkgs.writeShellApplication {
    name = "pi-codegraph-mcp";
    runtimeInputs = [ pkgs.codegraph ];
    text = builtins.readFile ./scripts/codegraph-mcp.sh;
  };
  email = import ../opencode/email.nix {
    inherit config pkgs lib;
    agentSecretsPackage = config.miguel.agentSecrets.package;
  } {
    imapHost = "imap.purelymail.com";
    smtpHost = "smtp.purelymail.com";
  };
in {
  home.packages = [ codegraphMcp email.wrapper ];
  _module.args.piMcpConfig = profile:
    let profileMcpConfig = mcpConfig;
    in {
    mcpServers = profileMcpConfig // {
      brave_search = {
        command = braveSearchCommand;
        description = "Search the public web with Brave Search";
        exposure = "codemode";
      };
      codegraph = profileMcpConfig.codegraph // { command = "${codegraphMcp}/bin/pi-codegraph-mcp"; };
      email = profileMcpConfig.email // { command = "${email.wrapper}/bin/opencode-email-mcp"; };
      engram = profileMcpConfig.engram // { command = "${engramMcp profile}/bin/pi-engram-${profile}-mcp"; };
    } // lib.optionalAttrs orgKb.enable {
      org_kb = {
        command = orgKb.mcpCommand;
        args = [ ];
        description = "Org knowledge base: search/read notes, agenda, tasks and events, agent notes (local copy)";
        exposure = "codemode";
      };
    };
  };
}
