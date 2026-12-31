# NixDOTs

A two-machine NixOS + Home Manager flake. Each host keeps the desktop and workflow that suits it, while sharing the shell, CLI tooling, browsers, media apps, and theme plumbing.

## Hosts

| Host | Machine | Desktop | Theme source |
| --- | --- | --- | --- |
| `orbiter` | ASUS laptop | Niri + Noctalia (Luciole file manager) | Noctalia wallpaper templates |
| `railjack` | Desktop | Wayfire + Noctalia, temporarily (Umbriel still installed; Luciole file manager) | Noctalia wallpaper templates |

Shared defaults:

- Fish, `yazi`, `btop`, `zed`, `mpv`, `zathura`, `imv`, Firefox, Brave Origin.
- Orbiter additionally has the Moonlight client.
- Railjack additionally runs the Sunshine game-streaming host and Tailscale.
- `nano` is the default editor; Neovim is intentionally not configured.
- GUI file manager: Luciole on both hosts, with “Open in Yazi” and “Open Terminal Here” integration.

## Game streaming

Railjack runs the Sunshine host (`services.sunshine`) and orbiter has the
Moonlight client. Open `https://railjack:47990` once to set the Sunshine
username/password and application entries; those are deliberately left to
Sunshine's web UI. Sunshine runs as a user graphical-session service and uses a
capability wrapper (`capSysAdmin`), with its firewall ports opened
automatically. Both hosts also run Tailscale, so Moonlight can connect over the
tailnet.

Railjack has two NVIDIA GPUs: the **RTX 3070** (`0000:07:00.0`) drives the
display, the compositor and games, while the **GTX 1050 Ti** (`0000:04:00.0`)
is reserved for NVENC. The wrapper pins the proprietary **580 legacy** driver
(595+ ignores Pascal), sets `CUDA_DEVICE_ORDER=PCI_BUS_ID` and
`CUDA_VISIBLE_DEVICES=0` so CUDA/NVENC picks the 1050 Ti. Keep Sunshine's
`adapter_name` empty — it also selects the capture render node, which must stay
on the 3070. The driver pin only takes effect after a reboot; before that the
running kernel still has the previous driver loaded and NVENC reports
`CUDA_ERROR_SYSTEM_DRIVER_MISMATCH`.

To verify the split while a stream and a game are running:

```sh
nvidia-smi --query-gpu=index,uuid,name --format=csv,noheader
nvidia-smi --query-compute-apps=gpu_uuid,pid,process_name --format=csv,noheader
nvidia-smi --query-gpu=index,utilization.encoder,encoder.stats.sessionCount --format=csv,noheader
glxinfo -B | grep 'OpenGL renderer'
vulkaninfo --summary
```

`nvidia-smi` index 0 is the 1050 Ti (`GPU-0fa70814-…`) and index 1 is the 3070
(`GPU-1be79d02-…`); Vulkan/GLX/EGL enumerate the 3070 first. Sunshine's CUDA
process and all NVENC sessions belong on index 0, while games, the compositor
and the desktop belong on index 1.

Do **not** set `PROTON_ENABLE_WAYLAND=1` globally. A global Wayland driver
breaks many GE-Proton titles: they open a native Wayland window and then hang
at Steam API initialization (Brawlhalla froze on "Connecting to Steam
Servers"). Keep Proton on Xwayland as the default — Brawlhalla and How to Fish
both run there on the 3070.

Two DX12 games are exceptions and need `PROTON_ENABLE_WAYLAND=1 %command%` as
a **per-game Steam launch option**: Dead by Daylight (381210) and Bodycam
(2406770). Under Xwayland they enumerate the 1050 Ti as their primary adapter
and fail D3D12 swapchain creation with `E_INVALIDARG` in
`WindowsD3D12Viewport.cpp`. The Wayland path presents through Umbriel on the
compositor's 3070 instead.

Both also need the newer GE-Proton from `nixpkgs-unstable` (GE-Proton11-12 in
the locked input) rather than the stable GE-Proton11-1. The older build renders
the menu for a while and then hangs with `GameThread timed out waiting for
RenderThread after 120.00 seconds` (Bodycam) or `180.00 seconds` (DBD). With
the newer build both stay on GPU 1 in `nvidia-smi`, keep changing frames, and
do not hang. Both games are mapped to that build:
`~/.local/share/Steam/compatibilitytools.d/GE-Proton11-12/files` symlinks to
the nixpkgs-unstable store path, with a GC root at
`~/.local/state/nix/gcroots/steam-ge-proton-11-12` so it survives rebuilds and
garbage collection. The system-wide `GE-Proton` stays on the stable build so
Warframe and other games keep the Proton version they were verified with.
Valve's Proton Hotfix/Experimental cannot be used here because their `proton`
scripts do not implement `PROTON_ENABLE_WAYLAND`, so these games fall back to
Xwayland and fail swapchain creation with `E_INVALIDARG` in
`WindowsD3D12Viewport.cpp` (`Misc.PrimaryGPUBrand` in the crash context may
still report the 1050 Ti even when the process is on the 3070).

Proton disables Steam Input in Wayland mode, which is another reason to scope
it to the games that require it.

Warframe (230410) stays on Xwayland and the system-wide stable GE-Proton. It
must **not** use a global Wayland option. Its launcher had been forcing
DX12/borderless, which ended at an `Assertion Failure` in `Progress.lua`
(`onViewportSizeChanged`) a few seconds into startup on this dual-monitor
setup. The working settings are pinned in the prefix registry under
`HKCU\Software\Digital Extremes\Warframe\Launcher`: `GraphicsAPI=0` (DX11),
`WindowMode=0` (windowed), and `GPUPreference=2` (high-performance GPU, the
3070). With those keys `EE.log` reports `Dx11Driver` and `Resolution=1920x1080
WINDOWED`, no assertion, and the launcher/game processes appear on GPU 1 in
`nvidia-smi`. Steam launch options do not control this: the launcher regenerates
the game command line, so appending `-graphicsDriver:dx11 -windowMode:0` there
is harmless but ignored. It can be simplified back to `mangohud %command%` the
next time Steam is restarted.

Do not restore the blanket Umbriel rule `match.app_id = "^steam_app_.*$"` with
`confine_pointer = true`. Umbriel has no fullscreen state selector, so that rule
traps the cursor even in windowed/borderless Steam games. Games request pointer
lock themselves when they need it; the rule is removed from both the live
`~/.config/umbriel/config.toml` and the repo source, and Umbriel was reloaded
with `umbriel msg config-reload`.

In `~/.config/sunshine/sunshine.conf`, set `output_name` to the Wayland
connector from `wayland-info`, not X11's `HDMI-0`. On the current Wayfire
session use `capture = wlr`: Wayfire exposes wlr-screencopy through wlroots, so
Sunshine does not need a portal. Keep `address_family = both` as well; the
default IPv4-only listener makes clients that resolve railjack to IPv6
(mDNS/link-local or Tailscale) fail with "connection refused". When switching
back to Umbriel, change `capture` to `portal`: `xdg-desktop-portal-umbriel`
provides the ScreenCast backend, and Umbriel does not advertise wlr-screencopy.

For latency, connect over the LAN (`railjack.local` or the current wired
address) rather than a Tailscale/MagicDNS name. A successful connection can
still stutter badly if `tailscale status` reports the client as `relay`
instead of `direct`.

Railjack's display is on the 3070 while NVENC runs on the 1050 Ti. Sunshine is
built with `cudaSupport = true`; the default nixpkgs build compiles that CUDA
upload path out (`SUNSHINE_ENABLE_CUDA=false`), so captured frames fail in
Sunshine's software converter even though ffmpeg still advertises
`h264_nvenc`. Both capture backends are therefore patched to copy frames
through system memory before uploading them to the 1050 Ti. Without that
split-GPU workaround, importing the 3070's DMA-BUFs into CUDA fails with
`EGL_BAD_MATCH` (`0x3009`). KMS capture is unreliable with the proprietary
NVIDIA driver. With portal capture, the first Moonlight connection may show a
screencast chooser; Sunshine saves the restore token in
`~/.config/sunshine/portal_token`.

## Layout

- `flake.nix` - flake inputs and `orbiter` / `railjack` outputs. Each output passes
  an explicit `hostName` and `hostPath`.
- `lib/mkHost.nix` - shared `nixosSystem` constructor. It imports
  `home/hosts/<hostName>.nix` as the Home Manager entrypoint.
- `hosts/<host>/` - host-local hardware, system, user, package, and machine quirks.
  - `hosts/orbiter/asus.nix` - ASUS keyboard/Fn keys, wakeup rules, `asusd`.
  - `hosts/orbiter/power.nix` - Intel turbo and `auto-cpufreq` workarounds.
- `modules/nixos/base/boot.nix` - shared boot loader and kernel command line.
- `modules/nixos/base/common.nix` - shared system defaults, including the xkb layout.
- `modules/nixos/hardware/nvidia.nix` - shared NVIDIA defaults; host-specific
  driver packages and PRIME wiring stay in `hosts/<host>/system.nix`.
- `modules/nixos/packages/cli.nix` - shared CLI stack.
- `modules/nixos/packages/gui.nix` - shared GUI apps.
- `modules/nixos/desktop/noctalia.nix` - orbiter session, greetd, portals, Noctalia.
- `hosts/railjack/umbriel.nix` - railjack Umbriel session (installed but not the
  current default session), greetd, portals, XWayland and Luciole.
- `home/common/` - shared Home Manager shell, environment, MIME, and GTK config.
- `home/apps/` - per-application Home Manager modules; `home/apps/default.nix`
  imports the shared set.
- `home/desktop/` - orbiter Niri/Noctalia and railjack Umbriel/Wayfire modules.
- `home/hosts/<host>.nix` - per-host Home Manager entrypoint. Host-only modules
  are imported here, so adding or removing a host feature is a visible edit.
- `home/shared/` - mutable configs used by Home Manager (Niri, yazi, scripts).
- `docs/` - reference material that is not consumed by Nix
  (`docs/niri-options.md` is the local Niri 26.04 option reference).

## Where new settings belong

- Shared NixOS behavior: `modules/nixos/`.
- Machine hardware and unavoidable quirks: `hosts/<host>/`.
- Shared shell/apps: `home/common/` and `home/apps/`.
- Host-specific desktop/app selection: `home/hosts/<host>.nix`.
- Desktop-specific Home Manager config: `home/desktop/`.
- Mutable user state that must be edited live (currently Noctalia
  `settings.toml`): `home/orbiter/dotfiles/noctalia/`.

## Rebuild

```bash
sudo nixos-rebuild switch --flake ~/nixdots#orbiter
sudo nixos-rebuild switch --flake ~/nixdots#railjack
```

Lightweight evaluation check (no build):

```bash
nix flake check --no-build

nix eval --raw .#nixosConfigurations.orbiter.config.system.build.toplevel.drvPath
nix eval --raw .#nixosConfigurations.railjack.config.system.build.toplevel.drvPath
```

## Discord Rich Presence

- Vesktop is taken from `nixpkgs-unstable` (1.6.9) in
  `modules/nixos/packages/gui.nix`; the 26.05 build (1.6.5) detects far fewer
  games. Keep **Vesktop Settings → Enable Rich Presence via arRPC** enabled.
- Discord also requires **Activity Privacy → Share your detected activities with
  others** to be on; presence will not be shown to others otherwise.
- `PROTON_DISCORD_BRIDGE=1` is set in `home/common/default.nix`. The installed
  GE-Proton 11-1 uses it to expose Discord RPC to Windows games; stock Proton
  ignores it. If a Proton game still shows no activity, force that game to
  GE-Proton in Steam's Compatibility tab.

## Theming

### orbiter

Noctalia generates its built-in templates (btop, Ghostty, GTK, Niri) and community templates (Zed, yazi, lazygit, etc.) from the current wallpaper. Noctalia state is edited directly in:

```text
~/nixdots/home/orbiter/dotfiles/noctalia/
```

Rebuild with `#orbiter` to link that state into `~/.local/state/noctalia`.
`settings.toml` stays a writable symlink into the checkout because Noctalia
rewrites it from its GUI. Its hook commands point at the managed
`~/.config/my-scripts/` and `~/.config/ghostty/` links, so moving the repository
does not break them. The checkout path itself is set in
`home/desktop/noctalia.nix`.

### orbiter compositor

Niri is the default session (greetd autologin). The system stays on `nixos-26.11`; Noctalia comes from `nixpkgs-unstable`, and Luciole from its upstream flake.

Niri's config lives in `home/shared/niri/` and is linked into `~/.config/niri/` by `home/desktop/niri.nix`. The host-specific `config.d/outputs.kdl` is a declarative Home Manager link to `outputs-orbiter.kdl`; there is no activation-time copy. VRR is enabled on `eDP-1`.

Portals are configured in `modules/nixos/desktop/noctalia.nix`: `xdg-desktop-portal-gnome` handles screencasting (required by Niri), `xdg-desktop-portal-gtk` is the fallback, and Luciole provides the file chooser. There is no Secret Service provider — Noctalia's encrypted storage is session-only. Never set `GDK_BACKEND` globally — it breaks the screencast portal.

Luciole's colors are generated by Noctalia from `home/apps/luciole.nix` into `~/.config/luciole/colors.toml` on every theme change; GUI preferences stay writable in `~/.config/luciole/settings.toml`. Luciole is also registered for "Show in folder" via its `org.freedesktop.FileManager1` D-Bus service.

### railjack

Wayfire + Noctalia is the temporary default session with greetd autologin as the
account defined in `lib/user.nix`; `home/desktop/wayfire.nix` supplies its config,
keybinds and autostart. Umbriel remains installed from the locked
`nixpkgs-unstable` input (the rest of the machine stays on `nixos-26.11`), along
with its portal, XWayland for Steam/Proton, and Luciole with its FileChooser
portal. `hosts/railjack/umbriel.nix` points greetd at the Wayfire wrapper
(`start-wayfire`); switching that command back to `start-umbriel` restores the
Umbriel session. On Wayfire, `xdg-desktop-portal-wlr` handles portal
screen capture and is configured to auto-select HDMI-A-2; on Umbriel,
`xdg-desktop-portal-umbriel` provides the same plus global shortcuts. GTK is
the fallback portal. Umbriel's screencast chooser is replaced on this host with
a script that always selects HDMI-A-2, so portal clients (including Sunshine
after switching back to `capture = portal`) never stop at a share picker when
the single-use restore token expires. Orbiter's Noctalia
config is not imported: railjack's Noctalia settings and bar are edited from
its own GUI and stay user-managed. The seeded settings include the
`muhammadessam/umbriel-monitor-control` plugin.

Desktop icons are provided by `ld-icons` (`home/desktop/ld-icons.nix`); its
appearance, grid and interaction settings live in
`home/shared/ldicons/ldicons.conf` (icon size, spacing, offsets, snapping,
tooltips, hidden files, layer). The derivation in
`hosts/railjack/umbriel.nix` patches ld-icons to destroy each `wl_buffer` after
commit. Upstream 0.5.2 never does that, so every
hover leaks a full-screen SHM buffer until `/dev/shm` is exhausted; the session
then becomes laggy and `ld-icons` dies with `SIGBUS`.

Railjack runs `sshd` only as a recovery path from orbiter. The firewall accepts
port 22 solely from orbiter's Tailscale address (`100.69.25.98`) and its current
LAN address (`192.168.50.106`); these rules are inserted before the trusted
`tailscale0` rule, so the other Tailscale peer cannot reach SSH. Login is limited
to the same account from `lib/user.nix` by password. Update the LAN address if
orbiter's DHCP lease changes.

`home/railjack/dotfiles/umbriel/config.toml` seeds `~/.config/umbriel/config.toml`:
Czech coder keyboard, Noctalia launcher/control-center/window-switcher keybinds,
app shortcuts (Ghostty, Firefox, Luciole, Zed, Yazi), compositor
blur/appearance, and the Noctalia window/layer rules. `home/hosts/railjack.nix`
copies the seed into place once and converts Home Manager's old store symlink
to a regular file, so the config stays writable. Noctalia's
`muhammadessam/umbriel-monitor-control` plugin owns the `[output.*]` sections
and patches them from its bar widget/panel; rebuilds never overwrite an edited
config, so seed changes need a manual merge. The 3070 remains the sole
compositor/capture GPU through `WLR_DRM_DEVICES` on the Umbriel unit and the
temporary Wayfire wrapper in `hosts/railjack/umbriel.nix`.
`home/apps/luciole.nix` supplies Luciole's config, its Noctalia color template
and the Yazi/terminal scripts; Luciole is the `inode/directory` default.

Themes come from Noctalia's templates (Ghostty, btop, Luciole colors); Zed uses
`Ayu Dark` and Zathura a static Ayu palette. There is no matugen wallpaper
watcher and no XFCE/Thunar on this host. None of these modules are imported by
orbiter.

## Add a host

1. Create `hosts/<new-host>/` with `default.nix`, `hardware.nix`, and the rest of the host-local wiring.
2. Import the shared `modules/nixos/...` modules from `hosts/<new-host>/default.nix`.
3. Add `home/hosts/<new-host>.nix` as the Home Manager entrypoint. Import
   `../common`, `../apps`, and only the desktop modules that host needs.
4. Add the flake output in `flake.nix` with `mkHost`, passing both `hostName`
   and `hostPath`.
