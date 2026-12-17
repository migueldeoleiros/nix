{ config, pkgs, lib, inputs, ... }:

let
  cfg = config.miguel.opencode;
  orgKb = config.miguel.orgKb or { enable = false; };
  profiles = import ./profiles.nix {
    inherit lib;
    hrMerlinContextEnabled = cfg.hrMerlinContext.enable;
    orgKbEnabled = orgKb.enable;
  };
  merlinOpenCode =
    let
      upstream = inputs.opencode-merlin.packages.${pkgs.stdenv.hostPlatform.system}.opencode;
      # OpenCode 2.2.7 needs Bun >= 1.4.4 (builtin ws extensions/subprotocol);
      # the followed nixpkgs pin ships 1.4.2. Drop once nixpkgs bun >= 1.4.4.
      bun = pkgs.bun.overrideAttrs (old: {
        version = "1.4.4";
        __intentionallyOverridingVersion = true;
        passthru = old.passthru // {
          sources = old.passthru.sources // {
            "x86_64-linux" = pkgs.fetchurl {
              url = "https://github.com/oven-sh/bun/releases/download/bun-v1.4.4/bun-linux-x64-baseline.zip";
              hash = "sha256-4ERutVmVdy65iUvrrppr42jZhai5Jx7hJEhvmUbu3XY=";
            };
          };
        };
      });
    in upstream.override {
      inherit bun;
      node_modules = upstream.node_modules.override {
        inherit bun;
        # Differs from upstream's hash with our nixpkgs pin.
        hash = "sha256-N/VSSutmwwP1S7P0miONCyIXGKBpv9lrIIW9u+4dqnk=";
      };
    };
  profileFor = profile:
    profiles.${profile} or (throw "OpenCode profile '${profile}' is missing from modules/home-manager/agentic-code/opencode/profiles.nix");

  makeEngramProfile = import ./engram.nix { inherit config pkgs lib; };
  makeCodegraphProfile = import ./codegraph.nix { inherit pkgs lib; };
  context7 = import ./context7.nix;
  agentSecrets = config.miguel.agentSecrets.package;
  braveSearchCommand = import ../brave-search-mcp.nix {
    inherit pkgs;
    agentSecretsPackage = agentSecrets;
  };
  makeEmail = import ./email.nix {
    inherit config pkgs lib;
    agentSecretsPackage = agentSecrets;
  };
  opencodeCandidateId = pkgs.callPackage ./candidate-id.nix { };

  workmuxSkills = [ "coordinator" "merge" "open-pr" "rebase" "workmux" "worktree" ];

  profilePaths = {
    merlin = { directory = "opencode-merlin"; filename = "opencode.json"; };
    inditex = { directory = "opencode-inditex"; filename = "opencode.json"; };
  };
  profileConfigDirectory = profile:
    "${config.xdg.configHome}/${profilePaths.${profile}.directory}";

  sharedAssets = ../agent-prompts;
  resolveAgentPrompt = name:
    let source = sharedAssets + "/agents/${name}.md";
    in if !builtins.pathExists source then
      throw "OpenCode agent prompt '${name}' is missing from agent-prompts/agents."
    else builtins.seq (builtins.readFile source) source;
  sharedSkillRoot = sharedAssets + "/skills";
  skillNames = builtins.attrNames (if builtins.pathExists sharedSkillRoot then builtins.readDir sharedSkillRoot else { });
  resolveSkill = name:
    let
      selected = sharedSkillRoot + "/${name}";
      skillFile = selected + "/SKILL.md";
    in if !builtins.pathExists selected then
      throw "OpenCode shared skill '${name}' is missing."
    else if !builtins.pathExists skillFile then
      throw "OpenCode shared skill '${name}' is missing SKILL.md in ${toString selected}."
    else builtins.seq (builtins.readFile skillFile) selected;

  engramProfiles = lib.genAttrs cfg.enabledProfiles makeEngramProfile;
  codegraphProfiles = lib.genAttrs cfg.enabledProfiles makeCodegraphProfile;

  trivyMcp = pkgs.writeShellApplication {
    name = "opencode-trivy-mcp";
    runtimeInputs = with pkgs; [ gnugrep trivy ];
    text = ''
      set -euo pipefail

      if ! trivy plugin list 2>/dev/null | grep -q '^mcp[[:space:]]'; then
        trivy plugin install mcp
      fi

      exec trivy mcp
    '';
  };

  makeGiteaMcp = server:
    let
      name = "opencode-${server}-mcp";
      wrapper = pkgs.writeShellApplication {
        inherit name;
        text = ''
          set +x
          exec ${agentSecrets}/bin/agent-secrets exec \
            --env-line GITEA_HOST=${server}-url \
            --env-line GITEA_ACCESS_TOKEN=${server}-token -- \
            ${pkgs.gitea-mcp-server}/bin/gitea-mcp -transport stdio
        '';
      };
    in {
      mcp = {
        type = "local";
        disabled = false;
        command = [ "${wrapper}/bin/${name}" ];
        timeout = { catalog = 60000; execution = 60000; };
      };
      packages = [ wrapper ];
    };

  sonarqubeMcp = pkgs.writeShellApplication {
    name = "opencode-sonarqube-mcp";
    runtimeInputs = with pkgs; [ coreutils docker-client ];
    text = ''
      set +x
      SONARQUBE_URL="$(${agentSecrets}/bin/agent-secrets read --trim-eol sonarqube-url)"
      case "$SONARQUBE_URL" in
        http://*|https://*) ;;
        *) echo "SonarQube MCP URL must start with http:// or https://" >&2; exit 1 ;;
      esac
      SONARQUBE_TOKEN="$(${agentSecrets}/bin/agent-secrets read --trim-eol sonarqube-token)"
      export SONARQUBE_URL SONARQUBE_TOKEN
      exec docker run --init --rm --network=host -i \
        -e SONARQUBE_TOKEN -e SONARQUBE_URL mcp/sonarqube
    '';
  };

  grafanaMcp = pkgs.writeShellApplication {
    name = "opencode-grafana-mcp";
    text = ''
      set +x
      exec ${agentSecrets}/bin/agent-secrets exec \
        --env-line GRAFANA_URL=grafana-merlin-url \
        --env-line GRAFANA_SERVICE_ACCOUNT_TOKEN=grafana-merlin-service-account-token \
        -- ${pkgs.mcp-grafana}/bin/mcp-grafana --transport stdio --disable-write
    '';
  };

  trivyDockerScan = pkgs.writeShellApplication {
    name = "trivy-docker-scan";
    runtimeInputs = with pkgs; [ docker-client trivy ];
    text = ''
      set -euo pipefail

      image="''${1:-$(basename "$PWD"):local}"
      context="''${2:-.}"
      severity="''${TRIVY_SEVERITY:-HIGH,CRITICAL}"
      scanners="''${TRIVY_SCANNERS:-vuln,secret,misconfig,license}"

      docker build -t "$image" "$context"
      trivy image \
        --scanners "$scanners" \
        --severity "$severity" \
        --exit-code 1 \
        "$image"
    '';
  };

  # Definitions and supporting packages live together; profiles only select names.
  mcpRegistryFor = profile: {
    gitea = let server = makeGiteaMcp "gitea"; in server // {
      packages = [ pkgs.tea ] ++ server.packages;
    };
    "new-gitea" = makeGiteaMcp "new-gitea";
    sonarqube = {
      mcp = {
        type = "local";
        disabled = false;
        command = [ "${sonarqubeMcp}/bin/opencode-sonarqube-mcp" ];
        timeout = { catalog = 60000; execution = 60000; };
      };
      packages = [ sonarqubeMcp ];
    };
    grafana = {
      mcp = {
        type = "local";
        disabled = false;
        command = [ "${grafanaMcp}/bin/opencode-grafana-mcp" ];
        timeout = { catalog = 60000; execution = 60000; };
      };
      packages = [ grafanaMcp ];
    };
    trivy = {
      mcp = { type = "local"; disabled = false; command = [ "opencode-trivy-mcp" ]; timeout = { catalog = 120000; execution = 120000; }; };
      packages = [ pkgs.trivy trivyMcp trivyDockerScan pkgs.docker-client ];
    };
    engram = {
      mcp = engramProfiles.${profile}.mcp;
      packages = [ engramProfiles.${profile}.engramPackage engramProfiles.${profile}.wrapper ];
    };
    codegraph = {
      mcp = codegraphProfiles.${profile}.mcp;
      packages = [ codegraphProfiles.${profile}.codegraphPackage codegraphProfiles.${profile}.wrapper ];
    };
    context7 = { mcp = context7.mcp.context7; packages = [ ]; };
    brave_search = {
      mcp = { type = "local"; command = [ braveSearchCommand ]; };
      packages = [ ];
    };
    org_kb = {
      mcp = {
        type = "local";
        command = [ orgKb.mcpCommand ];
        disabled = false;
        timeout = { startup = 60000; catalog = 60000; execution = 120000; };
      };
      packages = [ ];
    };
    email = let email = makeEmail (profileFor profile).email; in {
      mcp = email.mcp;
      packages = [ email.wrapper ];
    };
    "hr-merlin-context" = {
      mcp = {
        type = "remote";
        url = "https://hr-api.merlinsoftware.es/mcp";
        disabled = false;
        oauth = false;
        headers.Authorization = "Bearer {file:{env:OPENCODE_HR_TOKEN_FILE}}";
        timeout = { catalog = 60000; execution = 60000; };
      };
      packages = [ ];
    };
  };
  selectedServersFor = profile:
    let registry = mcpRegistryFor profile;
    in lib.genAttrs (profileFor profile).mcp (name:
      if name == "hr-merlin-context" && !(profile == "merlin" && cfg.hrMerlinContext.enable) then
        throw "OpenCode hr-merlin-context requires the merlin profile and miguel.opencode.hrMerlinContext.enable."
      else if name == "email" && profile != "personal" then
        throw "OpenCode email is restricted to the personal profile."
      else registry.${name} or (throw "OpenCode ${profile} profile selects unknown MCP '${name}' in modules/home-manager/agentic-code/opencode/profiles.nix"));

  baseConfig = builtins.fromJSON (builtins.readFile ./opencode.json);
  # Command frontmatter uses an explicit, unquoted `agent: name` line. Keep
  # metadata checked against that convention, without introducing a YAML parser.
  commandAgents = {
    debug = "build";
    pr-review = "reviewer";
    review = "reviewer";
    tech-test-review = "reviewer";
    verify = "verifier";
  };
  commandRegistry = lib.mapAttrs (name: agent:
    let
      adapter = builtins.readFile (sharedAssets + "/adapters/opencode/${name}.md");
      body = builtins.readFile (sharedAssets + "/commands/${name}.md");
      text = builtins.replaceStrings [ "@BODY@" ] [ (builtins.replaceStrings
        [ "@ARGUMENTS@" ] [ "$ARGUMENTS" ] body) ] adapter;
      sections = lib.splitString "---\n" text;
      frontmatter = if builtins.length sections > 1 then lib.splitString "\n" (builtins.elemAt sections 1) else [ ];
      targets = builtins.filter (line: builtins.match "[ \t]*agent[ \t]*:.*" line != null) frontmatter;
    in if builtins.length sections < 3 || builtins.head sections != ""
      || targets != [ "agent: ${agent}" ] then
      throw "OpenCode command '${name}' must declare 'agent: ${agent}' in its frontmatter; update commandAgents in opencode.nix when changing targets."
    else { inherit text agent; }
  ) commandAgents;
  skillRegistry = lib.genAttrs skillNames resolveSkill;
  selectedAssetsFor = profile:
    let
      selections = profileFor profile;
      select = kind: registry: names: lib.genAttrs names (name:
        registry.${name} or (throw "OpenCode ${profile} profile selects unknown ${kind} '${name}' in modules/home-manager/agentic-code/opencode/profiles.nix"));
      agents = select "agent" baseConfig.agents selections.enabledAgents;
      commands = select "command" commandRegistry selections.commands;
      skills = select "skill" skillRegistry selections.skills;
      invalidCommands = lib.filterAttrs (_: command: !(builtins.hasAttr command.agent agents)) commands;
    in builtins.deepSeq [ agents commands skills ] (
      if !(builtins.hasAttr baseConfig.default_agent agents) then
        throw "OpenCode ${profile} profile must select default_agent '${baseConfig.default_agent}'."
      else if invalidCommands != { } then
        throw "OpenCode ${profile} profile commands target unselected agents: ${lib.concatStringsSep ", " (builtins.attrNames invalidCommands)}"
      else { inherit agents commands skills; });
  defaultInstructionsPath = profile:
    "${profileConfigDirectory profile}/default-instructions.md";
  opencodeConfigFor = profile:
    let
      profileRoutes = profileFor profile;
      agentRoutes = profileRoutes.agents or { };
      routeFor = name:
        if builtins.hasAttr name agentRoutes then agentRoutes.${name}
        else if !profileRoutes.externalModels then
          throw "OpenCode ${profile} profile is missing a route for agent '${name}' in modules/home-manager/agentic-code/opencode/profiles.nix"
        else null;
      smallModel =
        if profileRoutes ? smallModel then profileRoutes.smallModel
        else if !profileRoutes.externalModels then
          throw "OpenCode ${profile} profile is missing smallModel in modules/home-manager/agentic-code/opencode/profiles.nix"
        else null;
      specDirectory = "${config.home.homeDirectory}/.local/share/agent-specs";
      # plan and build write specs directly under the shared agent-specs dir.
      withSpecAccess = name: agent:
        if !lib.elem name [ "plan" "build" ] then agent
        else agent // { permissions = (agent.permissions or [ ]) ++ [
          { action = "shell"; resource = "git rev-parse*"; effect = "allow"; }
          { action = "external_directory"; resource = "${specDirectory}/**"; effect = "allow"; }
        ] ++ lib.optional (name == "plan") { action = "edit"; resource = "${specDirectory}/**"; effect = "allow"; }; };
      agentConfig = lib.mapAttrs (name: agent0:
        let
          agent = withSpecAccess name agent0;
          route = routeFor name;
        in (removeAttrs agent [ "model" ])
          // lib.optionalAttrs (lib.elem "gitea" profileRoutes.mcp) {
            # Official MCP consolidates operations; profile policy replaces legacy rules.
            permissions = builtins.filter (rule: !(lib.hasPrefix "gitea_" rule.action))
              (agent.permissions or [ ]) ++ profileRoutes.gitea.permissions;
          }
          // lib.optionalAttrs (lib.elem "email" profileRoutes.mcp && !lib.elem name [ "browser" "email" ]) {
            # Browser's full authority is intentional. Other managed agents
            # get mail reads, with writes reserved for user-facing primaries.
            permissions = (agent.permissions or [ ]) ++ [
              { action = "email_*"; resource = "*"; effect = "deny"; }
            ] ++ map (tool: { action = "email_${tool}"; resource = "*"; effect = "allow"; }) [
              "list_available_accounts" "list_allowed_recipients" "list_allowed_senders"
              "list_email_tags" "list_mailboxes" "list_emails_metadata" "get_emails_content"
            ] ++ lib.optionals (lib.elem name [ "assistant" "build" "quick" ]) (
              map (tool: { action = "email_${tool}"; resource = "*"; effect = "ask"; })
                [ "send_email" "forward_email" "save_draft" ]
            );
          }
          // lib.optionalAttrs (lib.elem "org_kb" profileRoutes.mcp) {
            # Reads for every agent; writes only for the user-facing primaries, and they ask first.
            permissions = (agent.permissions or [ ]) ++ [
              { action = "org_kb_*"; resource = "*"; effect = "deny"; }
            ] ++ map (tool: { action = "org_kb_${tool}"; resource = "*"; effect = "allow"; }) [
              "kb_status" "search_notes" "read_note" "list_agenda" "list_task_files"
            ] ++ lib.optionals (lib.elem name [ "assistant" "build" "quick" ]) (
              map (tool: { action = "org_kb_${tool}"; resource = "*"; effect = "ask"; }) [
                "create_task" "create_event" "update_entry" "archive_entry" "refile_entry"
                "create_ai_note" "update_ai_note"
              ]
            );
          }
          // lib.optionalAttrs (route != null) { model = route.model; }
      ) (selectedAssetsFor profile).agents;
      sharedConfig = (removeAttrs baseConfig [ "agents" "mcp" "providers" "plugins" ]) // {
        # Title is an upstream internal agent, not a selected managed prompt asset.
        agents = agentConfig // lib.optionalAttrs (smallModel != null) { title.model = smallModel; };
      };
    in sharedConfig // {
      plugins = profileRoutes.plugins;
      instructions = [ (defaultInstructionsPath profile) ];
      mcp.servers = lib.mapAttrs (_: server:
        server.mcp // lib.optionalAttrs (server.mcp.type == "local") {
          # MCP tools keep their normal data roots, not OpenCode's private roots.
          environment = (server.mcp.environment or { }) // {
            XDG_DATA_HOME = config.xdg.dataHome;
            XDG_STATE_HOME = config.xdg.stateHome;
            XDG_CACHE_HOME = config.xdg.cacheHome;
          };
        }) (selectedServersFor profile);
    } // lib.optionalAttrs (profileRoutes ? model) { model = profileRoutes.model; }
      // lib.optionalAttrs (profileRoutes ? providers) { providers = profileRoutes.providers; };

  configWithManagedDefaults = profile:
    let local = opencodeConfigFor profile;
    in if profile != "merlin" then local else
      let managed = profiles.merlin.managedConfig;
      # Managed settings win collisions; keep every managed plugin spec and its options.
      in local // managed // {
        plugins = (managed.plugins or []) ++ local.plugins;
        # Shallow merge replaces lists; keep managed and local instructions.
        instructions = (managed.instructions or []) ++ local.instructions;
      };

  profilePackages = profile: with pkgs;
    [ nodejs opencodeCandidateId ]
    ++ lib.optional (!singleProfile && profile == "inditex") opencode
    ++ lib.concatMap (server: server.packages) (lib.attrValues (selectedServersFor profile));
  # Reuse the pinned CLI's parser, but copy just this dependency-free package so
  # launcher runtime references do not retain the entire upstream node_modules.
  launcherJsoncParser = pkgs.runCommand "opencode-launcher-jsonc-parser" { } ''
    mkdir -p "$out"
    cp -RL ${pkgs.opencode.node_modules}/packages/cli/node_modules/jsonc-parser/. "$out/"
  '';
  withRuntimeCredentials = import ../agent-secrets/runtime-files.nix {
    inherit lib pkgs;
    agentSecretsPackage = agentSecrets;
  };
  singleProfile = builtins.length cfg.enabledProfiles == 1;
  launcherName = profile: if singleProfile then "opencode" else "opencode-${profile}";
  opencodeLauncher = profile:
    let
      configDirectory = profileConfigDirectory profile;
      launcher = pkgs.writeShellApplication {
      name = launcherName profile;
      text = ''
        unset OPENCODE_CONFIG OPENCODE_CONFIG_DIR OPENCODE_CONFIG_CONTENT OPENCODE_DB
        # Like the server overlay, inherited client overlays belong to neither profile.
        unset OPENCODE_CLI_CONFIG_CONTENT
        export OPENCODE_CONFIG_DIR=${lib.escapeShellArg configDirectory}
        ${lib.optionalString (profile == "inditex") ''
          # Read corporate providers at launch, never during Nix evaluation.
          # Project MCPs/skills/tools remain owned by the AIContext runtime.
          provider_directory="''${OPENCODE_INDITEX_PROVIDER_DIR:-${config.xdg.configHome}/opencode}"
          provider_overlay="$(${pkgs.nodejs}/bin/node ${./launcher-helper.mjs} providers "$provider_directory" ${launcherJsoncParser})"
          export OPENCODE_CONFIG_CONTENT="$provider_overlay"
        ''}
        export XDG_DATA_HOME=${lib.escapeShellArg "${config.xdg.dataHome}/opencode-v2/${profile}"}
        export XDG_STATE_HOME=${lib.escapeShellArg "${config.xdg.stateHome}/opencode-v2/${profile}"}
        export XDG_CACHE_HOME=${lib.escapeShellArg "${config.xdg.cacheHome}/opencode-v2/${profile}"}

        # service.json and cli.json remain writable, client-owned preferences.
        # Only commands supporting private servers receive the flag (before --).
        insert="$(${pkgs.nodejs}/bin/node ${./launcher-helper.mjs} standalone "$@")"
        args=("$@")
        if (( insert >= 0 )); then
          args=("''${args[@]:0:insert}" --standalone "''${args[@]:insert}")
        fi
        exec ${pkgs.opencode}/bin/opencode "''${args[@]}"
      '';
    };
      merlinLauncher = pkgs.writeShellApplication {
      name = launcherName profile;
      runtimeInputs = [ pkgs.git ];
      text = ''
        unset OPENCODE_CONFIG OPENCODE_CONFIG_CONTENT OPENCODE_CLI_CONFIG_CONTENT OPENCODE_DB
        export OPENCODE_CONFIG_DIR=${lib.escapeShellArg configDirectory}
        ${lib.optionalString cfg.hrMerlinContext.enable ''
          if [[ " ''${AGENT_CREDENTIALS_MISSING:-} " == *" OPENCODE_HR_TOKEN_FILE "* ]]; then
            export OPENCODE_CONFIG_CONTENT=${lib.escapeShellArg (builtins.toJSON {
              mcp.servers."hr-merlin-context".disabled = true;
            })}
            echo "OpenCode: HR context disabled for this session; continuing startup" >&2
          fi
        ''}
        export XDG_DATA_HOME=${lib.escapeShellArg "${config.xdg.dataHome}/opencode-v2/merlin"}
        export XDG_STATE_HOME=${lib.escapeShellArg "${config.xdg.stateHome}/opencode-v2/merlin"}
        export XDG_CACHE_HOME=${lib.escapeShellArg "${config.xdg.cacheHome}/opencode-v2/merlin"}
        # Use Merlin's own server so another profile cannot supply its config.
        insert="$(${pkgs.nodejs}/bin/node ${./launcher-helper.mjs} standalone "$@")"
        args=("$@")
        if (( insert >= 0 )); then
          args=("''${args[@]:0:insert}" --standalone "''${args[@]:insert}")
        fi
        exec ${merlinOpenCode}/bin/opencode "''${args[@]}"
      '';
    };
    in if profile != "merlin" then launcher
      else if !cfg.hrMerlinContext.enable then merlinLauncher
      else withRuntimeCredentials {
        name = launcherName profile;
        credentials.OPENCODE_HR_TOKEN_FILE = {
          name = "hr-merlin-context-token";
          trimEol = true;
        };
        required = false;
        command = [ "${merlinLauncher}/bin/${launcherName profile}" ];
      };
  # Private PATH entry, not a replacement for the system/ASDF opencode binary.
  aicontextOpenCode = pkgs.writeShellScriptBin "opencode" ''
    exec ${opencodeLauncher "inditex"}/bin/${launcherName "inditex"} "$@"
  '';
  aicontextInditex = pkgs.writeShellApplication {
    name = "aicontext-inditex";
    text = ''
      if ! command -v aicontext >/dev/null 2>&1; then
        echo "aicontext-inditex: install the corporate AIContext CLI first" >&2
        exit 1
      fi
      # Keep AIContext's cwd, arguments, credentials, and installed tools.
      # Both CLI launch and a console started here inherit this scoped shim.
      export PATH=${aicontextOpenCode}/bin:"$PATH"
      exec aicontext "$@"
    '';
  };
  profileFiles = lib.concatMap (profile:
    let
      profilePath = profilePaths.${profile};
      assets = selectedAssetsFor profile;
    in [
      {
        name = "opencode-${profile}.${profilePath.filename}";
        value = {
          text = builtins.toJSON (configWithManagedDefaults profile);
          target = ".config/${profilePath.directory}/${profilePath.filename}";
          force = true;
        };
      }
      {
        name = "opencode-${profile}.default-instructions";
        value = {
          source = sharedAssets + "/default-instructions.md";
          target = ".config/${profilePath.directory}/default-instructions.md";
          force = true;
        };
      }
      {
        name = "opencode-${profile}.dcp.json";
        value = {
          source = ./dcp.json;
          target = ".config/${profilePath.directory}/dcp.json";
          force = true;
        };
      }
      {
        name = "opencode-${profile}.gitignore";
        value = {
          text = ''
            node_modules
            package.json
            package-lock.json
            bun.lock
            .gitignore
          '';
          target = ".config/${profilePath.directory}/.gitignore";
          force = true;
        };
      }
    ] ++ lib.mapAttrsToList (name: agent: {
        name = "opencode-${profile}.agent-prompts.${name}";
        value = {
          # Fail closed if the shared definition stops following the prompt convention.
          source = if agent.system == "{file:./agent-prompts/${name}.md}" then
            resolveAgentPrompt name
          else throw "OpenCode agent '${name}' must reference agent-prompts/${name}.md.";
          target = ".config/${profilePath.directory}/agent-prompts/${name}.md";
          force = true;
        };
      }) assets.agents
      ++ lib.mapAttrsToList (name: command: {
        name = "opencode-${profile}.commands.${name}";
        value = {
          text = command.text;
          target = ".config/${profilePath.directory}/commands/${name}.md";
          force = true;
        };
      }) assets.commands
      ++ lib.mapAttrsToList (name: source: {
        name = "opencode-${profile}.skills.${name}";
        value = {
          inherit source;
          target = ".config/${profilePath.directory}/skills/${name}";
          recursive = true;
          force = true;
        };
      }) assets.skills
      ++ map (skill: {
        name = "opencode-${profile}.skills.workmux-${skill}";
        value = {
          source = inputs.workmux + "/skills/${skill}";
          target = ".config/${profilePath.directory}/skills/${skill}";
          recursive = true;
          force = true;
        };
      }) workmuxSkills
      ++ [{
        # workmux status tracking (OpenCode v2 plugin); no-op outside a workmux pane.
        name = "opencode-${profile}.plugins.workmux-status";
        value = {
          source = inputs.workmux + "/resources/opencode/v2/workmux-status";
          target = ".config/${profilePath.directory}/plugins/workmux-status";
          recursive = true;
          force = true;
        };
      }]) cfg.enabledProfiles;
in
{
  options.miguel.opencode.hrMerlinContext = {
    enable = lib.mkEnableOption "the hr-merlin-context OpenCode MCP server";
  };

  options.miguel.opencode.profile = lib.mkOption {
    type = lib.types.enum ((import ../registry.nix).forTool "opencode");
    default = "merlin";
    description = "OpenCode configuration profile.";
  };

  options.miguel.opencode.enabledProfiles = lib.mkOption {
    type = lib.types.listOf (lib.types.enum ((import ../registry.nix).forTool "opencode"));
    default = [ cfg.profile ];
    description = "OpenCode profiles to materialize.";
  };

  config = {
    assertions = [
      {
        assertion = config.miguel.agentSecrets.enable or false;
        message = "OpenCode credential consumers require miguel.agentSecrets.enable.";
      }
      {
        assertion = lib.elem cfg.profile cfg.enabledProfiles;
        message = "miguel.opencode.enabledProfiles must contain miguel.opencode.profile.";
      }
      {
        assertion = !cfg.hrMerlinContext.enable
          || (cfg.profile == "merlin" && lib.elem "merlin" cfg.enabledProfiles);
        message = "miguel.opencode.hrMerlinContext requires profile = \"merlin\" and merlin in enabledProfiles.";
      }
    ];

    home = {
      packages = lib.unique (
        lib.concatMap profilePackages cfg.enabledProfiles
        ++ lib.map opencodeLauncher cfg.enabledProfiles
        ++ lib.optional (lib.elem "inditex" cfg.enabledProfiles) aicontextInditex
      );

      shellAliases = lib.optionalAttrs (!singleProfile) {
        opencode = launcherName cfg.profile;
      } // lib.optionalAttrs (cfg.profile == "inditex") {
        aicontext = "aicontext-inditex";
      };

      file = lib.listToAttrs profileFiles;
    };
  };
}
