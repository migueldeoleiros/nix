{ pkgs, agentSecretsPackage }:

let
  # Keep npm and the server out of the project directory so they cannot pick
  # up a project's npm configuration, node_modules, or .env file.
  workDir = pkgs.runCommand "brave-search-mcp-workdir" { } ''mkdir "$out"'';
  wrapper = pkgs.writeShellApplication {
    name = "agent-brave-search-mcp";
    runtimeInputs = [ pkgs.nodejs ];
    text = ''
      cd ${workDir}
      # npm resolves and caches the package before the key is loaded.
      exec npm exec --yes --ignore-scripts --package=@brave/brave-search-mcp-server@2.2.0 -- \
        ${agentSecretsPackage}/bin/agent-secrets exec \
        --env-line BRAVE_API_KEY=brave-search-api \
        -- brave-search-mcp-server --transport stdio
    '';
  };
in "${wrapper}/bin/agent-brave-search-mcp"
