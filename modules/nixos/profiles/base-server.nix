{
  pkgs,
  vars,
  host,
  ...
}:

{
  users.users.${vars.user} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };
  security.sudo = {
    enable = true;
    wheelNeedsPassword = true;
  };

  networking = {
    hostName = host.hostName;
    networkmanager.enable = true;
    firewall.enable = true;
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "no";
      PubkeyAuthentication = true;
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      AuthenticationMethods = "publickey";
      AllowUsers = [ vars.user ];
      X11Forwarding = false;
    };
  };

  services.avahi = {
    enable = true;
    openFirewall = true;
    nssmdns4 = true;
    settings.publish = {
      disable-publishing = false;
      publish-addresses = true;
    };
  };

  services.timesyncd.enable = true;
  time.timeZone = "Europe/Madrid";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  environment.systemPackages = with pkgs; [
    git
    curl
    tmux
    vim
    htop
    jq
    rsync
  ];

  nix.settings = {
    auto-optimise-store = true;
    max-jobs = 1;
    cores = 2;
  };
}
