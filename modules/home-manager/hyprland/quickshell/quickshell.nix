{ pkgs, host, ... }:

{
  home.packages = [ pkgs.quickshell ];

  # Built next to eww. Launch with: quickshell -c bar
  xdg.configFile."quickshell/bar".source = pkgs.runCommand "quickshell-bar" { } ''
    cp -r ${./config} $out
    chmod -R u+w $out
    substituteInPlace $out/Right.qml --replace-fail '@batteryId@' '${host.batteryId}'
  '';
}
