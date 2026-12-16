{ config, pkgs, ... }:

let
  # Railjack's Noctalia settings are seeded from this file but stay writable:
  # Noctalia rewrites settings.toml from its GUI, and railjack must never use
  # orbiter's live-edit checkout.
  noctaliaDots = ../railjack/dotfiles/noctalia;

  # Umbriel's config is seeded from this file but stays writable: Noctalia's
  # monitor-control plugin patches its [output.*] sections in place.
  umbrielDots = ../railjack/dotfiles/umbriel;

  # Portal restore tokens are single-use, so Sunshine cannot rely on its saved
  # token forever: once it is consumed, the next session opens Umbriel's share
  # picker. Answer every screencast request with the monitor Sunshine streams,
  # with no UI. Only railjack imports this; orbiter's Niri portal is untouched.
  autoChooser = pkgs.writeShellScript "umbriel-auto-chooser" ''
    input=$(cat)
    printf '%s\n' "$input" | ${pkgs.jq}/bin/jq -c '
      if (.outputs | map(select(.name == "HDMI-A-2")) | length) > 0 then
        {selections: [{kind: "monitor", output: "HDMI-A-2"}]}
      elif (.outputs | length) > 0 then
        {selections: [{kind: "monitor", output: .outputs[0].name}]}
      else
        {selections: []}
      end
    '
  '';
in
{
  imports = [
    ../common
    ../apps
    ../apps/luciole.nix
    ../desktop/wayfire.nix
    ../desktop/ld-icons.nix
  ];

  gtk.gtk2.force = true;

  xdg.configFile."fontconfig/conf.d/10-hm-fonts.conf".force = true;

  home.activation.seedRailjackNoctalia = config.lib.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.local/state/noctalia"
    src="${noctaliaDots}/settings.toml"
    dst="$HOME/.local/state/noctalia/settings.toml"
    if [ -L "$dst" ]; then
      rm -f "$dst"
    fi
    if [ ! -e "$dst" ]; then
      cp -f "$src" "$dst"
      chmod 644 "$dst"
    fi
  '';

  # Seed Umbriel's config as a regular file instead of a Home Manager store
  # symlink: muhammadessam/umbriel-monitor-control rewrites [output.*] sections
  # in this file and reloads the compositor, which would fail on a read-only
  # /nix/store target. Convert an existing symlink to a writable copy, and never
  # replace an already-edited regular file on later rebuilds.
  home.activation.seedRailjackUmbrielConfig = config.lib.dag.entryAfter [ "link" ] ''
    mkdir -p "$HOME/.config/umbriel"
    dst="$HOME/.config/umbriel/config.toml"
    if [ -L "$dst" ]; then
      tmp="$dst.tmp"
      if [ -e "$dst" ]; then
        cp -L -f -- "$dst" "$tmp" && mv -f -- "$tmp" "$dst"
      else
        rm -f -- "$dst"
      fi
    fi
    if [ ! -e "$dst" ]; then
      cp -f -- "${umbrielDots}/config.toml" "$dst"
    fi
    chmod 644 "$dst"
  '';

  # The seeded Umbriel config stays user-writable (the monitor-control plugin
  # rewrites it), so patch autostart in place instead of replacing the file.
  home.activation.ensureLdIconsAutostart = config.lib.dag.entryAfter [ "seedRailjackUmbrielConfig" ] ''
    cfg="$HOME/.config/umbriel/config.toml"
    if [ -f "$cfg" ] && ! grep -q '"ldicons"' "$cfg"; then
      sed -i -E \
        -e 's/^autostart = \[\]$/autostart = [ "ldicons" ]/' \
        -e 's/^(autostart = \[[^]]*[^[:space:]])[[:space:]]*\]/\1 "ldicons" ]/' \
        "$cfg"
    fi
  '';

  # Noctalia creates ~/.local/state/noctalia/logos as a real directory at
  # runtime. Link the asset itself rather than the whole directory: Home Manager
  # cannot replace a real directory with a store symlink, which made activation
  # fail before the rest of the generation was applied.
  home.file.".local/state/noctalia/logos/nix-snowflake-white.svg" = {
    source = "${noctaliaDots}/logos/nix-snowflake-white.svg";
    force = true;
  };

  # Skip the interactive share picker for Sunshine's portal screencasts.
  xdg.configFile."xdg-desktop-portal-umbriel/config.toml".text = ''
    [screencast]
    chooser_cmd = "${autoChooser}"
    max_fps = 0
  '';
}
