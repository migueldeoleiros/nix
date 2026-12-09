{pkgs, lib, vars, osConfig ? {}, ...}:

let
  gtk3ThemeName = "adw-gtk3-dark";
  # Like Gradience, feed the same palette to libadwaita and its GTK3 port.
  deepDark = let
    background = "#0b0b0d";
    surface = "#141418";
    foreground = "#ffffff";
  in {
    window-bg-color = background;
    window-fg-color = foreground;
    view-bg-color = background;
    view-fg-color = foreground;
    headerbar-bg-color = surface;
    headerbar-backdrop-color = surface;
    sidebar-bg-color = surface;
    sidebar-backdrop-color = surface;
    secondary-sidebar-bg-color = surface;
    secondary-sidebar-backdrop-color = surface;
    card-bg-color = surface;
    popover-bg-color = "#202024";
  };
  iconThemeName = "Papirus-Grayscale";
  papirus = pkgs.papirus-icon-theme.override { color = "white"; };
  netbirdClient = lib.attrByPath [ "services" "netbird" "clients" "default" ] null osConfig;
  netbirdUi = lib.attrByPath [ "services" "netbird" "ui" "package" ] pkgs.netbird-ui osConfig;
  netbirdIcon = "${netbirdUi}/share/icons/hicolor/256x256/apps/netbird.png";
  iconThemePackage = pkgs.runCommand "papirus-grayscale-icons" {
    nativeBuildInputs = [ pkgs.python3 pkgs.gtk3 pkgs.imagemagick ];
  } ''
    mkdir -p "$out/share/icons"
    ln -s ${papirus}/share/icons/* "$out/share/icons/"
    magick ${netbirdIcon} -colorspace Gray -colorspace sRGB netbird.png
    python3 ${./grayscale-app-icons.py} \
      ${papirus}/share/icons/Papirus "$out/share/icons/${iconThemeName}" netbird.png \
      ${pkgs.overskride}/share/icons/hicolor/scalable/apps/io.github.kaii_lb.Overskride.svg \
      ${pkgs.crosspipe}/share/icons/hicolor/scalable/apps/io.github.dp0sk.Crosspipe.svg \
      ${pkgs.packet}/share/icons/hicolor/scalable/apps/io.github.nozwock.Packet.svg
    gtk-update-icon-cache --force "$out/share/icons/${iconThemeName}"
  '';
in
{
  home = {
    packages = with pkgs; [
      dconf
      dconf-editor
      kdePackages.breeze
      kdePackages.breeze-icons
      kdePackages.qtstyleplugin-kvantum
      libsForQt5.qtstyleplugin-kvantum
      qadwaitadecorations-qt6
    ];

    pointerCursor = {
      enable = true;
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Classic";
      size = 24;
      gtk.enable = true;
      x11.enable = true;
    };
  };
  
  dconf = {
    enable = true;
    settings = {
      "org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
        gtk-theme = gtk3ThemeName;
        icon-theme = iconThemeName;
      };
    };
  };

  gtk = {
    enable = true;
    theme = {
      name = gtk3ThemeName;
      package = pkgs.adw-gtk3;
    };
    iconTheme = {
      name = iconThemeName;
      package = iconThemePackage;
    };
    gtk3 = {
      extraCss = lib.concatStringsSep "\n" (lib.mapAttrsToList
        (name: color: "@define-color ${builtins.replaceStrings [ "-" ] [ "_" ] name} ${color};")
        deepDark);
      extraConfig = {
        gtk-application-prefer-dark-theme = 1;
      };
      bookmarks = [
        "file:///home/${vars.user}/downloads"
        "file:///home/${vars.user}/documents"
        "file:///home/${vars.user}/pictures"
        "file:///home/${vars.user}/pictures/Screenshots"
        "sftp://192.168.1.135/volume1/home/admin asustor"
      ];
    };
    gtk4 = {
      # Keep native libadwaita for GTK4 instead of importing the port's GTK4 CSS.
      theme = null;
      extraCss = ''
        :root {
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: color: "  --${name}: ${color};") deepDark)}
        }
      '';
      extraConfig = {
        gtk-application-prefer-dark-theme = 1;
      };
    };
  };

  # Keep the NixOS launcher and its wrapper arguments, but let icon themes resolve the icon.
  xdg.dataFile."applications/netbird.desktop" = lib.mkIf (netbirdClient != null && netbirdClient.ui.enable) {
    source = pkgs.runCommand "netbird-themed.desktop" {} ''
      substitute ${netbirdClient.wrapper}/share/applications/netbird.desktop "$out" \
        --replace-fail 'Icon=${netbirdIcon}' 'Icon=netbird'
    '';
  };

  xdg.configFile = {
    "Kvantum/kvantum.kvconfig".text = ''
      [General]
      theme=KvSimplicityDark
    '';

    # KDE apps read this outside Plasma too. Use the full Breeze Dark color
    # scheme; a minimal kdeglobals can make apps fall back to a light palette.
    "kdeglobals".text = builtins.readFile "${pkgs.kdePackages.breeze}/share/color-schemes/BreezeDark.colors" + ''

      [Icons]
      Theme=${iconThemeName}

      [KDE]
      widgetStyle=kvantum
    '';
  };

  # Use qtct + Kvantum so Qt5/Qt6 apps are themed from files, not UI tools.
  qt = {
    enable = true;
    platformTheme.name = "qtct";
    style.name = "kvantum";

    qt5ctSettings.Appearance = {
      style = "kvantum";
      icon_theme = iconThemeName;
      standard_dialogs = "xdgdesktopportal";
    };

    qt6ctSettings.Appearance = {
      style = "kvantum";
      icon_theme = iconThemeName;
      standard_dialogs = "xdgdesktopportal";
    };
  };
}
