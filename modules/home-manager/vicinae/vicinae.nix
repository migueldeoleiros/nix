{ config, lib, pkgs, inputs, vars, ... }:

{
  home = {
    packages = with pkgs; [
      pulseaudio
    ];
  };
  programs.vicinae = {
    enable = true;
    package = inputs.vicinae.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
      # Vicinae uses GCC 15; keep Numen on the same libstdc++ ABI.
      numen = inputs.vicinae.inputs.numen.packages.${pkgs.stdenv.hostPlatform.system}.numen.override {
        stdenv = pkgs.gcc15Stdenv;
        withRepl = false;
      };
    };
    systemd = {
      enable = true;
      autoStart = true;
    };
    settings = {
      close_on_focus_loss= false;
      consider_preedit= false;
      favicon_service= "twenty";
      font= {
        normal = {
          size= 11.5;
        };
      };
      global_shortcuts = {
        toggle = "";
      };
      keybinding= "default";
      keybinds= {
      };
      pop_to_root_on_close= true;
      search_files_in_root= false;
      providers = {
        ai.enabled = false;
        dictation.enabled = false;
      };
      theme= {
        dark= {
          name= "deep-dark";
          icon_theme = config.gtk.iconTheme.name;
        };
        light= {
          name= "deep-dark";
          icon_theme = config.gtk.iconTheme.name;
        };
      };
      launcher_window= {
        opacity= 1.0;
        size= {
          width= 900;
          height= 560;
        };
        client_side_decorations= {
          enabled= true;
          rounding= 10;
        };
      };
    };

    extensions = with inputs.vicinae-extensions.packages.${pkgs.stdenv.hostPlatform.system}; [
      nix
      # bluetooth
      wifi-commander
      player-pilot
      pulseaudio
      process-manager
    ];
  };

  xdg.dataFile."vicinae/themes/adwaita-dark.toml".source = ./themes/adwaita-dark.toml;
  xdg.dataFile."vicinae/themes/deep-dark.toml".source = ./themes/deep-dark.toml;
  xdg.dataFile."icons/vicinae-monochrome".source = ./icons/vicinae-monochrome;

  systemd.user.services.vicinae.Service = {
    Environment = "PATH=%h/.local/bin:%h/programs/flutter/bin:%h/.cargo/bin:/run/wrappers/bin:%h/.local/share/flatpak/exports/bin:/var/lib/flatpak/exports/bin:%h/.nix-profile/bin:/nix/profile/bin:%h/.local/state/nix/profile/bin:/etc/profiles/per-user/${vars.user}/bin:/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin";
    ExecStart = lib.mkForce "${config.programs.vicinae.package}/bin/vicinae server --replace";
    KillMode = lib.mkForce "control-group";
  };
}
