{
  lib,
  pkgs,
  vars,
  ...
}:

let
  checkAdminHash = ''
    adminHash=/var/lib/nixos-secrets/miguel-password-hash
    if ! test -f "$adminHash" ||
       ! test "$(${pkgs.coreutils}/bin/stat -c '%u:%g:%a' "$adminHash")" = 0:0:600 ||
       ! test "$(${pkgs.gnugrep}/bin/grep -c '^' "$adminHash")" = 1 ||
       ! ${pkgs.gnugrep}/bin/grep -Eq '^[$](y|6)[$][^[:space:]]+$' "$adminHash"; then
      echo "asus-laptop: admin password hash missing, invalid, or not root:root 0600" >&2
      exit 1
    fi
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ./boot.nix
    ./portainer-agent.nix
    ./anki-firewall.nix
    ./nfs-client.nix
    ./media-firewall.nix
    ./glances.nix
    ./openclaw.nix
    ./org-kb.nix
    ./org-kb.nix
    ./podman.nix
    ./optical-iscsi.nix
    ../../modules/nixos/profiles/base-server.nix
  ];

  # Org knowledge-base API + MCP for OpenClaw, and Syncthing for the notes tree (see org-kb.nix).
  # Starts only once /var/lib/org-kb-pilot/secrets/token has been filled in.
  services.org-kb-pilot = {
    enable = true;
    archive = "20240707172055-archive.org";
  };

  users.mutableUsers = false;
  users.users.root.hashedPassword = "!";
  users.users.${vars.user} = {
    # Runtime path string (not a Nix path) so the hash never enters the store.
    hashedPasswordFile = "/var/lib/nixos-secrets/miguel-password-hash";
    openssh.authorizedKeys.keyFiles = vars.sshKeyFiles;
  };

  # Refuse to switch with a bad hash (would lock out the only account).
  system.preSwitchChecks.adminPassword = checkAdminHash;

  # Same check at boot: keep existing accounts instead of applying a bad hash.
  system.activationScripts.users.text = lib.mkMerge [
    (lib.mkBefore ''
      if (
        ${checkAdminHash}
      ); then
    '')
    (lib.mkAfter ''
      else
        echo "asus-laptop: retaining existing accounts; repair admin password hash" >&2
        _status=1
        _localstatus=1
      fi
    '')
  ];

  # OpenClaw delegates cgroup controllers to agent exec; the user manager must
  # hand down cpu/io/memory/pids (stock user@.service omits io).
  systemd.services."user@".serviceConfig.Delegate = "cpu io memory pids";

  swapDevices = [
    {
      device = "/swapfile";
      size = 4096;
    }
  ];

  # Keep using OpenSSH and its authorized keys over the tailnet.
  services.tailscale.enable = true;

  # No docker group for the user (it bypasses sudo's password); use sudo docker.
  virtualisation.docker.enable = true;
  environment.systemPackages = [ pkgs.docker-compose ];

  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
    IdleAction = "ignore";
  };
  systemd.sleep.settings.Sleep = {
    AllowSuspend = false;
    AllowHibernation = false;
    AllowHybridSleep = false;
    AllowSuspendThenHibernate = false;
  };

  # Accept store paths signed by nitro (OpenClaw closure is not in public caches).
  # Merges with the default cache.nixos.org key.
  nix.settings.trusted-public-keys = [
    "nitro-openclaw-1:cLyGy8DetkgghAYp8Vr62PGCrNTocL1MhqJcaKlmFs8="
  ];

  # Install-time baseline; do not bump on upgrades.
  system.stateVersion = "26.11";
}
