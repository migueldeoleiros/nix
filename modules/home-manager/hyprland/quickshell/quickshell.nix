{ pkgs, lib, host, ... }:

{
  home.packages = [ pkgs.quickshell ];

  # Started by Hyprland (quickshell -c bar). The config is a store path, so
  # Quickshell never sees file changes: ask the running bar to reload after a switch.
  xdg.configFile."quickshell/bar".source = pkgs.runCommand "quickshell-bar" { } ''
    cp -r ${./config} $out
    chmod -R u+w $out
    substituteInPlace $out/Right.qml --replace-fail '@batteryId@' '${host.batteryId}'
  '';

  home.activation.reloadQuickshell = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${pkgs.quickshell}/bin/quickshell ipc -c bar call bar reload >/dev/null 2>&1 || true
  '';
}
