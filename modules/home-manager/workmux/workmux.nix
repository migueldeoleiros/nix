{ config, inputs, lib, pkgs, ... }:

# Worktree + tmux session manager: spawn, message (`workmux send`), and status for agents.
# Named agents map to the profile launchers so panes start with the right harness and config.
let
  # OpenCode is optional per host (e.g. nitro is pi-only).
  ocProfiles = config.miguel.opencode.enabledProfiles or [ ];
  piProfiles = config.miguel.pi.enabledProfiles;
  # Launchers drop the profile suffix when only one profile is enabled (see opencode.nix, pi/launchers.nix).
  command = harness: profiles: p: if builtins.length profiles == 1 then harness else "${harness}-${p}";
  agents =
    lib.genAttrs (map (p: "opencode-${p}") ocProfiles) (name: { type = "opencode"; command = command "opencode" ocProfiles (lib.removePrefix "opencode-" name); })
    // lib.genAttrs (map (p: "pi-${p}") piProfiles) (name: { type = "pi"; command = command "pi" piProfiles (lib.removePrefix "pi-" name); });
  # Role-specific pi agents: `workmux add -a pi-<profile>-<role>` starts the session in that role
  # (role-switch.js reads PI_ROLE). workmux looks past `env VAR=x` when detecting the pi profile.
  piRoles = [ "build" "worker" "plan" "reviewer" ];
  piRoleAgents = lib.listToAttrs (lib.concatMap (p: map (r: {
    name = "pi-${p}-${r}";
    value = { type = "pi"; command = "env PI_ROLE=${r} ${command "pi" piProfiles p}"; };
  }) piRoles) piProfiles);
in
{
  # Without a forced backend, workmux picks kitty when run from a kitty window outside tmux.
  # A wrapper applies from any launcher, with no re-login needed.
  home.packages = [
    (pkgs.symlinkJoin {
      name = "workmux-tmux";
      paths = [ inputs.workmux.packages.${pkgs.stdenv.hostPlatform.system}.default ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      # Pin workmux's state to the real XDG dir: the OpenCode launchers export a per-profile
      # XDG_STATE_HOME, which would otherwise hide hook-registered agents from the dashboard.
      postBuild = "wrapProgram $out/bin/workmux --set-default WORKMUX_BACKEND tmux --set XDG_STATE_HOME ${config.xdg.stateHome}";
    })
  ];

  xdg.configFile."workmux/config.yaml".text = builtins.toJSON {
    nerdfont = true; # the config is read-only, so workmux can't save its first-run prompt
    dashboard.close_on_jump = false;
    agent = if ocProfiles == [ ] then "pi-${config.miguel.pi.defaultProfile}" else "opencode-${config.miguel.opencode.profile}";
    panes = [ { command = "<agent>"; focus = true; } ];
    agents = agents // piRoleAgents;
  };
}
