{ lib, hrMerlinContextEnabled, orgKbEnabled ? false }:

let
  registry = import ../registry.nix;
  commonAgents = registry.common.agents;
  commonCommands = [ "debug" "pr-review" "review" "tech-test-review" "verify" ];
  commonSkills = registry.common.skills;
  commonMcp = [ "engram" "codegraph" "context7" "brave_search" ] ++ lib.optional orgKbEnabled "org_kb";
  # V1-only vibeguard is disabled; automatic secret redaction is unavailable.
  commonPlugins = [ "@tarquinen/opencode-dcp@3.2.0" ];
in {
  merlin = {
    gitea = {
      permissions = [
        { action = "gitea_*"; resource = "*"; effect = "allow"; }
        { action = "new-gitea_*"; resource = "*"; effect = "allow"; }
      ];
    };
    managedConfig = builtins.fromJSON (builtins.readFile (builtins.fetchurl {
      url = "https://llm.merlinsoftware.es/.well-known/opencode/managed-v1.json";
      sha256 = "1yj7ra13z99li7jwsszr3bagvpgbrmym5jg9wk46vfn4kjnignw8";
    }));
    enabledAgents = commonAgents ++ [ "gitea-repo" ];
    commands = commonCommands;
    skills = commonSkills ++ [
      "gitea-ci-investigation" "gitea-issue-triage" "gitea-pr-management"
      "gitea-release-changelog" "sonarqube-review"
    ];
    externalModels = true; # Agents inherit the managed default rather than custom model routes.
    mcp = [ "gitea" "new-gitea" "sonarqube" "grafana" "trivy" ] ++ commonMcp
      ++ lib.optional hrMerlinContextEnabled "hr-merlin-context";
    plugins = commonPlugins;
  };

  inditex = {
    enabledAgents = commonAgents;
    commands = commonCommands;
    skills = commonSkills;
    # Explicit Copilot routes; corporate provider definitions still load at runtime.
    externalModels = false;
    mcp = commonMcp;
    plugins = commonPlugins;
    model = "github-copilot/gpt-6.1-sol";
    smallModel = "github-copilot/gpt-6-luna#low";
    agents = {
      quick = { model = "github-copilot/claude-haiku-5.5#low"; };
      assistant = { model = "github-copilot/gpt-6.1-sol#medium"; };
      build = { model = "github-copilot/claude-opus-5.5#low"; };
      plan = { model = "github-copilot/gpt-6.1-sol#medium"; };
      investigate = { model = "github-copilot/claude-haiku-5.5#low"; };
      reviewer = { model = "github-copilot/claude-sonnet-5.5#medium"; };
      verifier = { model = "github-copilot/gpt-5.6-terra#low"; };
      general = { model = "github-copilot/claude-haiku-5.5#low"; };
      # Keep delegated implementation on Sol so Sonnet reviews another model's work.
      worker = { model = "github-copilot/gpt-6.1-sol#medium"; };
      browser = { model = "github-copilot/gpt-5.6-terra#low"; };
    };
  };
}
