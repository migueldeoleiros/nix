{ inputs, lib, pkgs, system, vars, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./nvidia.nix
    ../../modules/nixos/profiles/base-desktop.nix
  ] ++
      import ../../modules/nixos/btop ++
  #   import ../../modules/nixos/vm ++
      import ../../modules/nixos/syncthing ++
      import ../../modules/nixos/docker ++
      import ../../modules/nixos/podman ++
      import ../../modules/nixos/flatpak ++
      import ../../modules/nixos/gnupg ++
      import ../../modules/nixos/kdeconnect ++
      import ../../modules/nixos/games ++
      import ../../modules/nixos/packet ++
      import ../../modules/nixos/orca ++
      import ../../modules/nixos/netbird;

  services.gnome.gnome-keyring.enable = true;
  services.netbird.enable = true;

  # SSH with password login (phone has no key yet). Switch to key-only once it does.
  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ vars.user ];
      X11Forwarding = false;
    };
  };

  system.stateVersion = "25.11";
}
