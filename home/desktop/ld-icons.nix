{ config, ... }:

{
  # ld-icons is started from the session autostart (Wayfire's for now, Umbriel's
  # when it is re-enabled), after Noctalia. Both the wallpaper and the icon grid
  # use layer-shell, so creation order decides which bottom-layer surface
  # receives pointer events.
  xdg.configFile."ldicons/ldicons.conf" = {
    source = ../shared/ldicons/ldicons.conf;
    force = true;
  };

  xdg.userDirs.desktop = "${config.home.homeDirectory}/Desktop";
  home.file."Desktop/.keep".text = "";
}
