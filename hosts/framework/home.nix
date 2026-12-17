{ vars, pkgs, ... }:

{
  imports = (
    import ../../modules/home-manager/shell ++
    import ../../modules/home-manager/gnupg ++
    import ../../modules/home-manager/defaults ++
    import ../../modules/home-manager/gtk ++
    import ../../modules/home-manager/bitwarden ++
    import ../../modules/home-manager/battery-notify ++
    import ../../modules/home-manager/agentic-code/agent-secrets ++
    import ../../modules/home-manager/yazi ++
    import ../../modules/home-manager/fcitx5 ++
    import ../../modules/home-manager/hyprland ++
    import ../../modules/home-manager/kitty ++
    import ../../modules/home-manager/mpv ++
    import ../../modules/home-manager/tmux ++
    import ../../modules/home-manager/neovim ++
    import ../../modules/home-manager/emacs ++
    import ../../modules/home-manager/packages ++
    import ../../modules/home-manager/vicinae ++
    import ../../modules/home-manager/handy ++
    import ../../modules/home-manager/dev/rust ++
    import ../../modules/home-manager/dev/nodejs ++
    import ../../modules/home-manager/dev/bruno ++
    import ../../modules/home-manager/dev/java ++
    import ../../modules/home-manager/dev/mysql ++
    import ../../modules/home-manager/dev/act ++
    import ../../modules/home-manager/agentic-code/opencode ++
    import ../../modules/home-manager/org-kb ++
    import ../../modules/home-manager/agentic-code/pi ++
    import ../../modules/home-manager/vm-browser ++
    import ../../modules/home-manager/agentic-code/workmux ++
    import ../../modules/home-manager/agentic-code/browser-hub
  );

  miguel.opencode = {
    profile = "merlin";
    enabledProfiles = [ "merlin" ];
    hrMerlinContext.enable = true;
  };

  miguel.agentSecrets.enable = true;

  # Local org-kb service over ~/notes (synced copy) for Pi / OpenCode. See pkgs/org-kb/README.md.
  miguel.orgKb = {
    enable = true;
    archive = "20240707172055-archive.org";
  };

  miguel.pi = {
    enabledProfiles = [ "personal" ];
  };

  home = {
    username = vars.user;
    homeDirectory = "/home/${vars.user}";
    stateVersion = "25.11";
  };

  xdg.portal = {
    enable = true;
    xdgOpenUsePortal = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-hyprland
    ];
    config.common = {
      default = [ "gtk" ];
      "org.freedesktop.impl.portal.OpenURI" = [ "gtk" ];
    };
  };

  programs.home-manager.enable = true;
}
