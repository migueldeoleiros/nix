{ config, lib, pkgs, ... }:

let
  # Parakeet Ultra detects English and Spanish automatically.
  modelRepo = "handy-computer/parakeet-ultra-gguf";
  modelFile = "parakeet-ultra-Q8_0.gguf";
  modelRevision = "39eeb55181f0d354fd934f06e92fd8d5037fed8e";
  model = pkgs.fetchurl {
    url = "https://huggingface.co/${modelRepo}/resolve/${modelRevision}/${modelFile}";
    hash = "sha256-AHpZdh6SWHefGJ3zlrUNErg7tbeeZt9LlVwjDS8qClk=";
  };
  initialSettings = pkgs.writeText "handy-settings.json" (builtins.toJSON {
    settings = {
      selected_model = "${modelRepo}/${modelFile}";
      selected_language = "auto";
      translate_to_english = false;
      post_process_enabled = false;
      onboarding_completed = true;
      shortcut_activation = "toggle";
      start_hidden = true;
      autostart_enabled = false; # Started by the Hyprland binding below.
      update_checks_enabled = false; # Updates come from nixpkgs.
      paste_method = "direct";
      typing_tool = "wtype";
    };
  });
  configure = pkgs.writeShellApplication {
    name = "handy-configure";
    runtimeInputs = [ pkgs.coreutils pkgs.jq ];
    text = ''
      settings_dir="${config.xdg.dataHome}/com.pais.handy"
      settings_file="$settings_dir/settings_store.json"
      mkdir -p "$settings_dir"
      temporary=$(mktemp "$settings_dir/.settings.XXXXXX")
      trap 'rm -f "$temporary"' EXIT
      if [ -s "$settings_file" ]; then
        jq -e --slurpfile defaults ${initialSettings} \
          '. * $defaults[0]' "$settings_file" > "$temporary"
      else
        cp ${initialSettings} "$temporary"
      fi
      test -s "$temporary"
      chmod 600 "$temporary"
      mv "$temporary" "$settings_file"
    '';
  };
  toggle = pkgs.writeShellApplication {
    name = "handy-toggle";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      if systemctl --user is-active --quiet handy.service; then
        exec ${lib.getExe pkgs.handy} --toggle-transcription
      else
        exec systemctl --user start handy.service
      fi
    '';
  };
in
{
  home.packages = [ pkgs.handy pkgs.wtype pkgs.wl-clipboard ];

  xdg.dataFile."com.pais.handy/models/${modelFile}".source = model;

  # Handy needs a writable store. Merge managed defaults before startup,
  # preserving microphone choices, bindings and other unrelated preferences.
  # Activation only seeds missing stores, so a running app cannot race a merge.
  home.activation.handySettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ ! -e "${config.xdg.dataHome}/com.pais.handy/settings_store.json" ]; then
      ${lib.getExe configure}
    fi
  '';

  systemd.user.services.handy = {
    Unit = {
      Description = "Handy local speech-to-text";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStartPre = "${lib.getExe configure}";
      ExecStart = "${lib.getExe pkgs.handy} --start-hidden";
      Environment = "PATH=${lib.makeBinPath [ pkgs.wtype pkgs.wl-clipboard pkgs.coreutils pkgs.which ]}:/run/current-system/sw/bin";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };

  # First press launches Handy hidden; subsequent presses toggle dictation.
  # Trigger on release to avoid typing while X is still held.
  wayland.windowManager.hyprland.extraConfig = lib.mkAfter ''
    hl.bind("SUPER + X", hl.dsp.exec_cmd("${lib.getExe toggle}"), { release = true })
  '';
}
