let
  registry = import ../../registry.nix;
  commonSkills = registry.common.skills ++ [ "pi-send" "spec-writing" ];
  commonRoles = registry.common.agents;
  commonProfile = {
    skills = commonSkills;
    roles = commonRoles;
    roleModels = {};
    roleColors = {};
  };
in {
  personal = commonProfile // {
    roleColors = import ./role-colors.nix;
    roleModels = {
      quick = { provider = "opencode"; modelId = "big-pickle"; thinkingLevel = "low"; };
      assistant = { provider = "openai-codex"; modelId = "gpt-6.2-sol"; thinkingLevel = "low"; };
      build = { provider = "miguelllm"; modelId = "claude-sonnet-5-5"; thinkingLevel = "medium"; };
      plan = { provider = "openai-codex"; modelId = "gpt-6.2-sol"; thinkingLevel = "low"; };
      investigate = { provider = "opencode-go"; modelId = "glm-5.3-flash"; thinkingLevel = "low"; };
      reviewer = { provider = "openai-codex"; modelId = "gpt-6.2-sol"; thinkingLevel = "low"; };
      verifier = { provider = "opencode-go"; modelId = "glm-5.3-flash"; thinkingLevel = "low"; };
      general = { provider = "miguelllm"; modelId = "claude-sonnet-5-5"; thinkingLevel = "low"; };
      worker = { provider = "miguelllm"; modelId = "claude-sonnet-5-5"; thinkingLevel = "low"; };
      browser = { provider = "opencode-go"; modelId = "glm-5.3-flash"; thinkingLevel = "low"; };
    };
  };
  inditex = commonProfile // {
    aicontext = true;
    # Match the owned-agent routes in the corresponding OpenCode profile.
    roleModels = {
      quick = { provider = "github-copilot"; modelId = "claude-haiku-5.5"; thinkingLevel = "low"; };
      assistant = { provider = "github-copilot"; modelId = "gpt-6.2-sol"; thinkingLevel = "medium"; };
      build = { provider = "github-copilot"; modelId = "claude-opus-5.5"; thinkingLevel = "low"; };
      plan = { provider = "github-copilot"; modelId = "gpt-6.2-sol"; thinkingLevel = "medium"; };
      investigate = { provider = "github-copilot"; modelId = "claude-haiku-5.5"; thinkingLevel = "low"; };
      reviewer = { provider = "github-copilot"; modelId = "claude-sonnet-5.5"; thinkingLevel = "medium"; };
      verifier = { provider = "github-copilot"; modelId = "gpt-5.6-terra"; thinkingLevel = "low"; };
      general = { provider = "github-copilot"; modelId = "claude-haiku-5.5"; thinkingLevel = "low"; };
      # Keep implementation on Sol and independent review on Sonnet.
      worker = { provider = "github-copilot"; modelId = "gpt-6.2-sol"; thinkingLevel = "medium"; };
      browser = { provider = "github-copilot"; modelId = "gpt-5.6-terra"; thinkingLevel = "low"; };
    };
  };
}
