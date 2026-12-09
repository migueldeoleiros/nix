{ pkgs, lib, host, ... }:

{
  home.packages = [ pkgs.quickshell ];

  # Started by Hyprland (quickshell -c bar). The config is a store path, so
  # Quickshell never sees file changes: ask the running bar to reload after a switch.
  xdg.configFile."quickshell/bar".source = pkgs.runCommand "quickshell-bar" { } ''
    cp -r ${./config} $out
    if [ ! -f "$out/BarPalette.qml" ]; then
      echo 'BarPalette.qml is missing from the flake source. Include it or build with a path: flake reference.' >&2
      exit 1
    fi
    chmod -R u+w $out
    substituteInPlace $out/Right.qml --replace-fail '@batteryId@' '${host.batteryId}'
  '';

  home.activation.reloadQuickshell = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${pkgs.quickshell}/bin/quickshell ipc -c bar call bar reload >/dev/null 2>&1 || true
  '';
}
