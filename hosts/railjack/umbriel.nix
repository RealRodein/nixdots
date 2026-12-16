{ config, lib, inputs, pkgs, user, ... }:

let
  # The rest of the system stays on nixos-26.05; the compositor, its portal and
  # Noctalia come from the already-locked unstable input.
  unstablePkgs = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  luciolePkg = inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Python/pywayland desktop icons for wlroots. Pinned to a reviewed commit;
  # ld-icons is not in nixpkgs. Only core Wayland + zwlr_layer_shell_v1 are
  # used, so it works on Umbriel without any compositor-specific IPC.
  ldIconsPython = unstablePkgs.python3.withPackages (ps: [
    ps.cairosvg
    ps.pillow
    ps.pywayland
  ]);

  # Temporary Wayfire session. Keep the compositor on the same unstable input
  # as Umbriel, pin wlroots to the display GPU, and enter the login shell first
  # so Home Manager's session variables are present before the compositor starts.
  wayfirePkg = unstablePkgs.wayfire;
  startWayfire = pkgs.writeShellScript "start-wayfire" ''
    export WLR_DRM_DEVICES=/dev/umbriel-card
    export XKB_DEFAULT_LAYOUT=cz
    export XKB_DEFAULT_VARIANT=coder
    export XKB_DEFAULT_OPTIONS=ctrl:rctrl_shift
    export XDG_CURRENT_DESKTOP=wayfire
    export XDG_SESSION_DESKTOP=wayfire
    export XDG_SESSION_TYPE=wayland

    if [ -z "''${WAYLAND_DISPLAY:-}" ] && [ -z "''${DISPLAY:-}" ] &&
      [ -x "''${SHELL:-}" ]; then
      case "''${SHELL##*/}" in
        fish) exec "$SHELL" -l -c 'exec ${wayfirePkg}/bin/wayfire' ;;
        *) exec "$SHELL" -l -c 'exec "$@"' "$SHELL" "${wayfirePkg}/bin/wayfire" ;;
      esac
    fi

    exec ${wayfirePkg}/bin/wayfire "$@"
  '';

  ldIcons = unstablePkgs.stdenv.mkDerivation {
    pname = "ld-icons";
    version = "0.5.2";
    src = unstablePkgs.fetchFromGitHub {
      owner = "Nightshade-DE";
      repo = "ld-icons";
      rev = "07f0f1019b8883188e803d20645f1e9555d1124d";
      hash = "sha256-vz6UXHZV3ea/2ex0pIQg/fypBiqaRNH99+llYgtd8S0=";
    };
    nativeBuildInputs = [ unstablePkgs.makeWrapper unstablePkgs.python3 ];
    # Upstream never destroys the wl_buffer it attaches on every redraw. Each
    # hover therefore leaks a full-screen SHM buffer, which eventually fills
    # /dev/shm, makes the whole session lag, and finally kills ld-icons with
    # SIGBUS when it writes into the exhausted mapping. Insert the destroy
    # after commit in both the multi-monitor and single-surface render paths.
    postPatch = ''
      python3 - <<'PY'
      import re
      from pathlib import Path

      source = Path("ldicons.py")
      text = source.read_text()
      pattern = re.compile(
          r"(?m)^(?P<indent>[ \t]+)(?P<target>mon|self)\.surface\.attach\(buffer, 0, 0\)\n"
          r"(?:.*\n){1,4}?"
          r"(?P=indent)(?P=target)\.surface\.commit\(\)\n"
      )
      text, count = pattern.subn(
          lambda match: match.group(0) + match.group("indent") + "buffer.destroy()\n",
          text,
      )
      if count != 2:
          raise SystemExit(f"expected 2 refresh commit sites, patched {count}")
      source.write_text(text)
      PY
    '';
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/ld-icons $out/bin
      cp -r . $out/share/ld-icons/
      makeWrapper ${ldIconsPython}/bin/python3 $out/bin/ldicons \
        --add-flags "$out/share/ld-icons/ldicons.py" \
        --prefix PATH : ${lib.makeBinPath [
          unstablePkgs.fontconfig # fc-match for GTK font resolution
          unstablePkgs.glib # gsettings for theme colors
          unstablePkgs.xdg-utils # xdg-open for launching files
          # No zenity/kdialog on purpose: ld-icons fails destructive actions
          # closed when no confirmation dialog is available.
        ]}
      runHook postInstall
    '';
  };
in
{
  # Register the Umbriel session/portal with the nixos-26.05 module system.
  # Its wayland-session helper deliberately leaves XWayland off, hence the
  # explicit programs.xwayland.enable below.
  imports = [
    (import (inputs.nixpkgs-unstable + "/nixos/modules/programs/wayland/umbriel.nix"))
    inputs.luciole.nixosModules.default
  ];

  programs.umbriel = {
    enable = true;
    package = unstablePkgs.umbriel;
    portalPackage = unstablePkgs.xdg-desktop-portal-umbriel;
  };

  # Temporary default session while Umbriel is being tested/changed. Umbriel
  # stays installed and registered above; only the greetd command below selects
  # Wayfire at boot. Home Manager owns Wayfire's config and autostart in
  # home/desktop/wayfire.nix.
  programs.wayfire = {
    enable = true;
    package = wayfirePkg;
    plugins = with unstablePkgs.wayfirePlugins; [ wf-shell ];
  };

  # Wayfire's session uses xdg-desktop-portal-wlr for ScreenCast. Sunshine
  # itself uses capture = wlr here (its split-GPU build copies wlr-screencopy
  # frames through RAM), but other portal clients still need the same
  # unattended HDMI-A-2 selection. chooser_type = "none" is what makes
  # output_name take effect.
  xdg.portal.wlr.settings.screencast = {
    output_name = "HDMI-A-2";
    chooser_type = "none";
    max_fps = 0;
  };

  # Pin wlroots to the RTX 3070, which owns the connected display. wlroots
  # splits WLR_DRM_DEVICES on ":", so the PCI by-path symlink cannot be used;
  # expose the same card through a colon-free udev symlink instead. This must
  # be a service environment rather than Umbriel's [environment] config table:
  # the latter is applied after backend creation. Do not use [drm] exclusions
  # for the 1050 Ti on the proprietary NVIDIA driver; the EGL allocator opens
  # /dev/nvidia0 too, which makes Umbriel reject its own exclusion policy.
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card*", ENV{ID_PATH}=="pci-0000:07:00.0", SYMLINK+="umbriel-card"
  '';
  systemd.user.services.umbriel.environment.WLR_DRM_DEVICES = "/dev/umbriel-card";

  # Umbriel starts Xwayland lazily for Steam/Proton and other X11 clients; the
  # package wrapper only puts the binary on PATH, it does not install the unit.
  programs.xwayland.enable = true;

  # greetd autologin, mirroring orbiter. The usual Umbriel command is
  # "${unstablePkgs.umbriel}/bin/start-umbriel"; while Wayfire is the temporary
  # default, use its wrapper instead. Switching this one line back restores the
  # Umbriel session without touching the rest of the configuration.
  services.greetd = {
    enable = true;
    settings.default_session = {
      command = "${startWayfire}";
      user = user.name;
    };
  };

  # Noctalia is the shell. Its own config/state is user-managed, so only the
  # package and the session autostart entries are declarative: Wayfire's live in
  # home/desktop/wayfire.nix, Umbriel's in its seeded config.toml for when that
  # session is restored.
  environment.systemPackages = [ unstablePkgs.noctalia ldIcons ];

  # Luciole is the file manager on both hosts. Its portal backend provides the
  # FileChooser implementation; xdg-desktop-portal-umbriel already prefers it.
  programs.luciole = {
    enable = true;
    package = luciolePkg;
  };
  xdg.portal.extraPortals = [ luciolePkg ];

  # Removable drives and trash for Luciole.
  services.gvfs.enable = true;
  services.udisks2.enable = true;

  # No location service on this host.
  services.geoclue2.enable = lib.mkForce false;

  # Activate Home Manager with the graphical session, not from a boot-time
  # system unit. Files that apps rewrite in the meantime (mimeapps.list,
  # fontconfig, GTK) otherwise trip Home Manager's collision check and leave
  # the generation silently unapplied.
  home-manager.startAsUserService = true;
}
