# Single registry of agent profiles shared by Pi and OpenCode.
# `tools` says which harness may use each profile; hosts still choose explicitly
# through miguel.pi.enabledProfiles / miguel.opencode.enabledProfiles. Model
# routes, auth, plugins and MCP selection stay in each tool's own profile file.
rec {
  tools = {
    personal = [ "pi" ];
    merlin = [ "opencode" ];
    inditex = [ "pi" "opencode" ];
  };

  forTool = tool: builtins.filter (profile: builtins.elem tool tools.${profile}) (builtins.attrNames tools);

  # Skills and agent prompts every profile of every tool gets. Per-tool
  # additions (Pi `pi-send`, ...) live in the tool.
  common = {
    skills = [
      "browser-devtools-investigation" "code-review" "codegraph-context7" "credential-handling" "debugging"
      "engram-memory" "exploration-deep-dive" "frontend-visual-verification" "grilling" "java"
      "plain-writing" "plan-review" "pr-review" "react" "skill-maintenance" "spec-writing" "tech-test-review" "verification"
    ];
    agents = [
      "quick" "assistant" "build" "plan" "investigate" "reviewer" "verifier"
      "general" "worker" "browser"
    ];
  };
}
