# TwintailFlake

Nix flake for [Twintail Launcher](https://github.com/TwintailTeam/TwintailLauncher), a multi-platform launcher for anime games. It builds the launcher from its pinned upstream release for `x86_64-linux`.

Both variants require a native Wayland session. They leave hardware compositing and DMA-BUF enabled. Choose `default` for AMD/Intel or `nvidia` for NVIDIA.

## Try it

```sh
# AMD / Intel
nix run github:Yuna404/TwintailFlake

# NVIDIA
nix run github:Yuna404/TwintailFlake#nvidia
```

The first run compiles the launcher from source, which takes a few minutes.

## Install it

Add the flake as an input of your flake:

```nix
inputs.twintail = {
  url = "github:Yuna404/TwintailFlake";
};
```

Keep Twintail's pinned nixpkgs input. Following a different revision can change build dependencies, including the pnpm store format and WebKitGTK version.

Add **one** of these to `home.packages` or `environment.systemPackages`. Both install the same executable and desktop entry.

```nix
# AMD / Intel
inputs.twintail.packages.${pkgs.stdenv.hostPlatform.system}.default

# NVIDIA
inputs.twintail.packages.${pkgs.stdenv.hostPlatform.system}.nvidia
```

Alternatively, add `inputs.twintail.overlays.default` to `nixpkgs.overlays`. It exposes `pkgs.twintaillauncher` and `pkgs.twintaillauncher-nvidia`, built using your nixpkgs. The overlay needs a compatible nixpkgs revision and permission for the unfree `steam-run` dependency.

## Requirements

- Nix flakes, `x86_64-linux`, and a Wayland compositor.
- On NixOS, host graphics drivers exposed through `hardware.graphics.enable`. For NVIDIA, use working NVIDIA DRM modesetting and a compatible driver. Explicit Sync is used when supported by the driver and compositor; it is not a mandatory protocol for running the launcher.
- WebKitGTK 4.1 ≥ 2.54.2. The pinned nixpkgs supplies 2.54.3.

## How it works

- Tauri 2.11.5 / WRY 0.55.1 use GTK **3** and WebKitGTK **4.1** on Linux. `wrapGAppsHook3` supplies GTK 3 schemas and modules. The Tauri GStreamer asset plugin and Ayatana tray library remain available.
- [Tao #1218](https://github.com/tauri-apps/tao/pull/1218) is backported to 0.35.3. At window creation, GTK 3 leaves the title bar to the compositor if it advertises a server-side preference through `org_kde_kwin_server_decoration_manager`. Otherwise GTK keeps the window controls.
- `patches/env-vars.patch` fixes the per-game environment variable setting. Upstream 2.5.4 only splits on `;`, so `A=1 B=2` reached the game as one variable (`A` = `1 B=2`), and one entry without `=` dropped all of them. Entries can now be separated by `;`, line breaks, or spaces before a new `NAME=`. Use double quotes to keep a value that contains `;` or ` NAME=`. Values are never passed through a shell, invalid entries are skipped individually, and the last duplicate wins. Variables are applied after Twintail's own defaults.
- `patches/runner-gio.patch` removes inherited `GIO_EXTRA_MODULES` from runner/game commands before applying per-game variables. This prevents Nix GTK/GIO modules from being loaded against the runtime GLib. The launcher retains its modules; a deliberate per-game override still works.
- `patches/game-icons.patch` gives installed and available game icons, download cards and game details a bundled fallback and up to two bounded, deduplicated retries after an image fails to load. It does not rewrite URLs itself and works with the existing WebView image cache and network-recovery remounts; it does not add a persistent offline image store. Test the retry helper with `node --experimental-strip-types --test tests/game-icon-retry.test.mjs` in the patched upstream source (Node.js 22+).
- `patches/aether-gazer-icon.patch` substitutes the obsolete Aether Gazer favicon URL with the tested SteamGridDB PNG when reading manifest assets or saved installations. It leaves the cloned manifest repository and SQLite database untouched by the correction itself, preserves all other URLs, and survives manifest updates. The image is still fetched over the network; the generic icon fallback remains available. Remove this downstream override if the official manifest supplies a working replacement.
- Both variants use the same Rust/frontend build. `steam-run` retains the FHS environment for Pressure Vessel and downloaded runners; MangoHud remains on `PATH`. The wrapper restores the session's input method instead of inheriting `steam-run`'s `GTK_IM_MODULE=xim`.
- Both variants default to `GDK_BACKEND=wayland` and bypass [Twintail 2.5.4's GPU probe](https://github.com/TwintailTeam/TwintailLauncher/blob/ttl-v2.5.4/src-tauri/src/utils/gpu.rs) with `TTL_BYPASS_NVIDIA_FIXES=1`. These wrapper defaults do not overwrite existing environment settings. Otherwise, detecting any NVIDIA adapter disables the DMA-BUF renderer, accelerated compositing, driver threaded optimizations, and Explicit Sync. The packaging also omits [the blanket Explicit Sync override from nixpkgs' Tauri hook](https://github.com/NixOS/nixpkgs/pull/506657).
- Older `steam-run` builds expose host EGL **vendor** manifests but hide `/etc/egl`, which contains NVIDIA's **external platform** manifests. [nixpkgs #578041](https://github.com/NixOS/nixpkgs/pull/578041) fixes the mount in the pinned revision. The NVIDIA variant adds the NixOS host manifest directory only when `/etc/egl/egl_external_platform.d` is absent inside the FHS and the caller did not set a search path. It does not force an EGL vendor, GBM backend, driver version, or sync mode.
- [WebKitGTK PR #75772](https://github.com/WebKit/WebKit/pull/75772), shipped in 2.54.2, creates GTK 3's EGL context before the frame that needs it. Previously the driver could enable Explicit Sync mid-frame while GTK still committed a shared-memory buffer, causing `Error 71`. This fix is distinct from [older GBM allocation failures](https://github.com/TwintailTeam/TwintailLauncher/issues/36). The [NVIDIA EGL platform documentation](https://github.com/NVIDIA/egl-wayland2#compositor-requirements) lists the separate requirements for DMA-BUF, Explicit Sync, and frame pacing.
- WebKitGTK 2.54.4 also works around a separate [NVIDIA 580.178.04 fence FD leak](https://github.com/WebKit/WebKit/pull/81392). Follow [nixpkgs #596781](https://github.com/NixOS/nixpkgs/pull/596781) for that release; this flake does not carry a private WebKitGTK build.

## Updating

To move to a new release, change `version` in `package.nix` and replace the three hashes (`src`, `cargoHash` and `pnpmDeps`). Set each one to `lib.fakeHash`, build, and copy the hash printed after `got:` from the error.

```sh
nix build .#default .#nvidia --no-link
nix flake check
```

`nix flake check` verifies that the two wrappers build and share the same launcher resources and desktop entry. It does not require graphics hardware.

## Validation

- Both variants built on NixOS unstable. On RTX 5080 (driver 620.73.04), both presented DMA-BUF frames with acquire and release points on Umbriel at 3840×2160 / 160 Hz, with `DISPLAY` unset.
- The NVIDIA variant also passed resize and runner-list scrolling tests in nested Niri 26.04, and downloaded SteamLinuxRuntime 3 and 4 into a fresh on-disk profile. `steam-run` ran a test command inside Pressure Vessel.
- On RTX 5080, the NVIDIA variant also created DMA-BUF buffers with no explicit acquire/release requests when Explicit Sync was disabled by the driver, and in nested Sway with no Explicit Sync global advertised and no NVIDIA disable override. No graphical protocol errors were reported during these short tests. For nested compositors, an absolute `WAYLAND_DISPLAY` socket path can help avoid an FHS connection failure.
- Genshin was launched using native Wine Wayland after the environment/GIO fixes. The default AMD/Intel package has also been reported tested on real hardware by the maintainer; detailed GPU/driver traces were not supplied for this audit.
- These results do not certify every GPU, driver, compositor, 160 Hz frame pacing or long-session stability.

## Troubleshooting

- **`bwrap: Can't chdir to ...`**: `steam-run` has its own private `/tmp`. Run the launcher from your home directory, not from a directory under `/tmp`.
- **Blank window, protocol error, or poor performance**: use the NVIDIA variant on NVIDIA. Check for inherited `WEBKIT_DISABLE_DMABUF_RENDERER`, `WEBKIT_DISABLE_COMPOSITING_MODE`, or `__NV_DISABLE_EXPLICIT_SYNC` settings before comparing runs. Do not set these system-wide.
- **Collect a Wayland trace** from your home directory:

  ```sh
  env -u DISPLAY -u WEBKIT_DISABLE_DMABUF_RENDERER \
    -u WEBKIT_DISABLE_COMPOSITING_MODE -u __NV_DISABLE_EXPLICIT_SYNC \
    WAYLAND_DEBUG=1 nix run github:Yuna404/TwintailFlake#nvidia 2>twintail-wayland.log
  ```

  Look for `xdg_toplevel` for the window, DMA-BUF buffer creation and attachment, and `set_acquire_point` plus `set_release_point` on a compositor offering Explicit Sync. A registry advertisement alone does not prove a protocol is in use. On NVIDIA, `nvidia-smi pmon -s um` can corroborate GPU activity in the launcher and its WebKit process.
