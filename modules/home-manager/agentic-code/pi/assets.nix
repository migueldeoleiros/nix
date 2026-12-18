{ config, lib, pkgs, inputs, piMcpConfig, ... }:

let
  cfg = config.miguel.pi;
  profiles = import ./config/profiles.nix;
  extensions = import ./config/extensions.nix;
  subagentTemplate = builtins.readFile (sharedAssets + "/templates/pi-subagent.md");

  renderSubagent = profile: role: body:
    let
      roleModel = profiles.${profile}.roleModels.${role} or null;
    in builtins.replaceStrings
      [ "@ROLE@" "@MODEL_FIELDS@" "@VERIFIER_FIELDS@" "@ROLE_BODY@" ]
      [ role
        (lib.optionalString (roleModel != null)
          "model: ${roleModel.provider}/${roleModel.modelId}\nthinking: ${roleModel.thinkingLevel}\n")
        (lib.optionalString (role == "verifier")
          "tools: read, grep, find, ls, bash\nsubagent_agents: browser\n")
        body
      ] subagentTemplate;

  sharedAssets = ../agent-prompts;
  # Roles are the shared prompt; ./agents/<name>.md holds Pi-only additions
  # (pi-send/workmux reporting) appended after it.
  resolveRole = name:
    let
      source = sharedAssets + "/agents/${name}.md";
      piAddition = ./agents + "/${name}.md";
    in if !builtins.pathExists source then
      throw "Pi role '${name}' is missing from agent-prompts/agents."
    else builtins.readFile source
      + lib.optionalString (builtins.pathExists piAddition) ("\n" + builtins.readFile piAddition);

  resolveSkill = name:
    let
      piSelected = ./skills + "/${name}";
      selected = if builtins.pathExists piSelected then piSelected else sharedAssets + "/skills/${name}";
      skillFile = selected + "/SKILL.md";
    in if !builtins.pathExists selected then
      throw "Pi shared skill '${name}' is missing."
    else if !builtins.pathExists skillFile then
      throw "Pi shared skill '${name}' is missing SKILL.md in ${toString selected}."
    else builtins.seq (builtins.readFile skillFile) selected;

  profileFiles = lib.concatMap (profile:
    let
      selections = profiles.${profile};
      root = ".config/pi-${profile}";
      modelConfig = selections.models or { };
      commandDefaults = import ./config/commands.nix;
      commands = builtins.attrNames commandDefaults;
      roleFiles = lib.genAttrs selections.roles resolveRole;
    in [
      {
        name = "pi-${profile}.keybindings";
        value = {
          target = "${root}/keybindings.json";
          text = builtins.toJSON {
            "app.session.rename" = "ctrl+shift+r";
          };
          force = true;
        };
      }
      {
        name = "pi-${profile}.primary-roles";
        value = {
          target = "${root}/roles.json";
          text = builtins.toJSON selections.roles;
          force = true;
        };
      }
      {
        name = "pi-${profile}.role-models";
        value = {
          target = "${root}/role-models.json";
          text = builtins.toJSON selections.roleModels;
          force = true;
        };
      }
      {
        name = "pi-${profile}.role-colors";
        value = {
          target = "${root}/role-colors.json";
          text = builtins.toJSON (lib.filterAttrs (role: _: lib.elem role selections.roles) selections.roleColors);
          force = true;
        };
      }
      {
        name = "pi-${profile}.mcp";
        value = {
          target = "${root}/mcp.json";
          text = builtins.toJSON (piMcpConfig profile);
          force = true;
        };
      }
    ]
    ++ [{
      # Pi loads <agent-dir>/AGENTS.md as user-wide context; no other managed AGENTS.md exists.
      name = "pi-${profile}.agents-md";
      value = {
        source = sharedAssets + "/default-instructions.md";
        target = "${root}/AGENTS.md";
        force = true;
      };
    }]
    ++ lib.optional (selections ? models) {
      name = "pi-${profile}.models";
      value = {
        target = "${root}/models.json";
        text = builtins.toJSON modelConfig;
        force = true;
      };
    }
    ++ lib.optionals extensions.commandAliases [
      {
        name = "pi-${profile}.command-aliases";
        value = {
          target = "${root}/command-aliases.json";
          text = builtins.toJSON (import ./config/aliases.nix);
          force = true;
        };
      }
      {
        name = "pi-${profile}.extension.command-aliases";
        value = {
          source = ./extensions/command-aliases.js;
          target = "${root}/extensions/command-aliases.js";
          force = true;
        };
      }
    ]
    ++ map (skill: {
      name = "pi-${profile}.skill.workmux-${skill}";
      value = {
        source = inputs.workmux + "/skills/${skill}";
        target = "${root}/skills/${skill}";
        recursive = true;
        force = true;
      };
    }) [ "merge" "open-pr" "rebase" "worktree" ]
    # Pi-side overrides (reporting + role dispatch rules) replace upstream coordinator/workmux.
    ++ map (skill: {
      name = "pi-${profile}.skill.workmux-${skill}";
      value = {
        source = resolveSkill skill;
        target = "${root}/skills/${skill}";
        recursive = true;
        force = true;
      };
    }) [ "coordinator" "workmux" ]
    ++ [{
      # workmux status tracking; no-op outside a workmux pane.
      name = "pi-${profile}.extension.workmux-status";
      value = {
        # Subagents are separate pi processes in their own panes; only the parent reports status.
        # Pi resolves symlinks before importing; the store file needs its TS suffix.
        source = pkgs.writeText "workmux-status.ts" (builtins.replaceStrings
          [ "export default function (pi: ExtensionAPI) {" ]
          [ "export default function (pi: ExtensionAPI) {\n  if (process.env.PI_SUBAGENT_ID) return;" ]
          (builtins.readFile (inputs.workmux + "/resources/pi/extensions/workmux-status.ts")));
        target = "${root}/extensions/workmux-status.ts";
        force = true;
      };
    }]
    ++ lib.optional extensions.asker {
      # Marks the workmux window as waiting while a pi-asker question is open.
      name = "pi-${profile}.extension.workmux-waiting";
      value = {
        source = ./extensions/workmux-waiting.js;
        target = "${root}/extensions/workmux-waiting.js";
        force = true;
      };
    }
    ++ lib.optional extensions.desktopNotify {
      name = "pi-${profile}.extension.desktop-notify";
      value = {
        source = pkgs.writeText "desktop-notify.js" (builtins.replaceStrings
          [ "@NOTIFY_SEND@" "@GDBUS@" ]
          [ "${pkgs.libnotify}/bin/notify-send" "${lib.getBin pkgs.glib}/bin/gdbus" ]
          (builtins.readFile ./extensions/desktop-notify.js));
        target = "${root}/extensions/desktop-notify.js";
        force = true;
      };
    }
    ++ lib.optional extensions.inbox {
      name = "pi-${profile}.extension.inbox";
      value = {
        source = ./extensions/inbox.js;
        target = "${root}/extensions/inbox.js";
        force = true;
      };
    }
    ++ lib.optional extensions.goal {
      name = "pi-${profile}.extension.goal";
      value = {
        source = ./extensions/goal.js;
        target = "${root}/extensions/goal.js";
        force = true;
      };
    }
    ++ lib.optional extensions.primaryRole {
      name = "pi-${profile}.extension.primary-role";
      value = {
        source = ./extensions/role-switch.js;
        target = "${root}/extensions/role-switch.js";
        force = true;
      };
    }
    ++ lib.optional extensions.subagents {
      name = "pi-${profile}.extension.pi-subagents";
      value = {
        source = "${pkgs.pi-interactive-subagents}/lib/node_modules/pi-interactive-subagents";
        target = "${root}/extensions/pi-subagents";
        force = true;
      };
    }
    ++ lib.optional (profile == "personal") {
      name = "pi-${profile}.extension.miguelllm";
      value = {
        # Keep the JS suffix on the real path, not just the Home Manager symlink.
        source = pkgs.writeText "miguelllm.js" (builtins.replaceStrings
          [ "@AGENT_SECRETS@" ]
          [ "${config.miguel.agentSecrets.package}/bin/agent-secrets" ]
          (builtins.readFile ./extensions/miguelllm.js));
        target = "${root}/extensions/miguelllm.js";
        force = true;
      };
    }
    ++ lib.optional (builtins.elem profile [ "personal" "inditex" ]) {
      name = "pi-${profile}.extension.search-history";
      value = {
        source = pkgs.writeText "search-history.js" (builtins.replaceStrings
          [ ''"@PROFILE_SESSION_ROOT@"'' ]
          [ (builtins.toJSON "${config.xdg.dataHome}/pi/${profile}/sessions") ]
          (builtins.readFile ./extensions/search-history.js));
        target = "${root}/extensions/search-history.js";
        force = true;
      };
    }
    ++ lib.optional (selections.aicontext or false) {
      name = "pi-${profile}.extension.aicontext-mcp";
      value = {
        source = ./extensions/aicontext-mcp.js;
        target = "${root}/extensions/aicontext-mcp.js";
        force = true;
      };
    }
    ++ lib.mapAttrsToList (name: text: {
      name = "pi-${profile}.role.${name}";
      value = {
        inherit text;
        target = "${root}/prompts/${name}.md";
        force = true;
      };
    }) roleFiles
    ++ lib.mapAttrsToList (name: text: {
      name = "pi-${profile}.subagent-role.${name}";
      value = {
        target = "${root}/agents/${name}.md";
        text = renderSubagent profile name text;
        force = true;
      };
    }) roleFiles
    ++ map (name:
      let
        adapter = builtins.readFile (sharedAssets + "/adapters/pi/${name}.md");
        body = builtins.readFile (sharedAssets + "/commands/${name}.md");
        rendered = builtins.replaceStrings
          [ "@BODY@" ] [ (builtins.replaceStrings
            [ "@ARGUMENTS@" ]
            [ ("$" + "{@:-${commandDefaults.${name}}}") ] body) ]
          adapter;
      in {
        name = "pi-${profile}.prompt.${name}";
        value = {
          text = rendered;
          target = "${root}/prompts/${name}.md";
          force = true;
        };
      }) commands
    ++ map (name: {
      name = "pi-${profile}.skill.${name}";
      value = {
        source = resolveSkill name;
        target = "${root}/skills/${name}";
        recursive = true;
        force = true;
      };
    }) selections.skills
  ) cfg.enabledProfiles;
in
{
  home.file = lib.listToAttrs profileFiles;
}
