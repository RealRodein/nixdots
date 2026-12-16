{ pkgs, ... }:

let
  ini = pkgs.formats.ini { };
in
{
  # Temporary railjack session while Umbriel is disabled at startup. The
  # compositor package (from nixpkgs-unstable), greetd entry and GPU pinning live
  # in hosts/railjack/umbriel.nix; this module only supplies Wayfire's config
  # and autostart, mirroring the Umbriel session behavior on this host.
  xdg.configFile."wayfire.ini".source = ini.generate "wayfire.ini" {
    core = {
      # Default window-management plugins plus autostart; no wf-shell/panel.
      plugins = "autostart command foreign-toplevel gtk-shell idle move place resize session-lock shortcuts-inhibit vswitch window-rules xdg-activation";
      vwidth = 2;
      vheight = 2;
      xwayland = true;
    };

    input = {
      xkb_layout = "cz";
      xkb_variant = "coder";
      xkb_options = "ctrl:rctrl_shift";
    };

    autostart = {
      # Import the session environment and start the graphical-session target so
      # services like Sunshine bind to this Wayfire session.
      session = "sh -c 'dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_TYPE NIXOS_OZONE_WL && systemctl --user start wayfire-session.target'";
      noctalia = "noctalia";
      ldicons = "ldicons";
      autostart_wf_shell = "false";
    };

    command = {
      binding_terminal = "<super> KEY_T";
      command_terminal = "ghostty";
      binding_launcher = "<super> KEY_SPACE";
      command_launcher = "noctalia msg panel-toggle launcher";
      binding_control_center = "<super> KEY_S";
      command_control_center = "noctalia msg panel-toggle control-center";
      binding_lock = "<super> KEY_L";
      command_lock = "noctalia msg session lock";
      binding_files = "<super> KEY_E";
      command_files = "luciole";
      binding_editor = "<super> KEY_C";
      command_editor = "zed";
    };

    # Common window actions.
    "wm-actions" = {
      toggle_fullscreen = "<super> KEY_F";
      close_top_view = "<super> KEY_Q";
    };
  };

  # Bind Wayfire's session to the generic graphical-session target used by
  # user services (e.g. Sunshine).
  systemd.user.targets.wayfire-session = {
    Unit = {
      Description = "Wayfire compositor session";
      Documentation = [ "man:systemd.special(7)" ];
      BindsTo = [ "graphical-session.target" ];
      Wants = [ "graphical-session-pre.target" ];
      After = [ "graphical-session-pre.target" ];
    };
  };
}
