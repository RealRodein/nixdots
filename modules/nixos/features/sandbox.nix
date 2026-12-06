# Runtime requirements for sandbox.sh (the bubblewrap game launcher).
#
# This module deliberately does not build or wrap the script. It only installs
# the host packages the launcher shells out to and enables the kernel,
# graphics, and X11/XWayland support it needs. Run the script directly, e.g.:
#
#   ./sandbox.sh
#
# Import this file from a host configuration and rebuild.
{ config, lib, pkgs, ... }:

{
  # bwrap uses unprivileged user namespaces for --unshare-user and overlayfs.
  security.allowUserNamespaces = lib.mkDefault true;

  # Needed by 32-bit and 64-bit Wine/DXVK games (/run/opengl-driver{,-32}).
  hardware.graphics.enable = lib.mkDefault true;
  hardware.graphics.enable32Bit = lib.mkDefault true;

  # Ensure XWayland is available on Wayland sessions for Wine's X11 backend.
  programs.xwayland.enable = lib.mkDefault true;

  environment.systemPackages = with pkgs; [
    # Launcher shell, bwrap, and core CLI utilities.
    bash
    bubblewrap
    coreutils
    findutils
    gawk
    gnugrep
    gnused

    # DXVK/VKD3D-Proton download + extraction (--update-dx / first run)
    # and ENV runner / package.nw archive extraction (replaces winetricks).
    curl
    gnutar
    gzip
    xz
    zstd
    unzip

    # HMAC config signing, pure-Python cBPF seccomp filter, and HTML5 local server.
    python3

    # --attach (pgrep + nsenter) and session/process-group isolation (setsid).
    procps
    util-linux

    # --gs-res auto detection.
    wlr-randr
    xrandr

    # Game runners and display/HUD stack. Must use "full" rather than
    # "waylandFull": waylandFull sets x11Support = false and omits
    # winex11.drv, breaking Wine's X11 and gamescope backends.
    wineWow64Packages.full
    umu-launcher
    gamescope
    mangohud

    # Note: nwjs is intentionally omitted; native NW.js fails on bundled
    # apps, so NW.js titles run via Wine + DXVK instead.
  ];

  # HTML5 games need a supported browser (Firefox, Brave, or Chromium).
  # Add chromium here if a host does not already install one via Home Manager.
}
