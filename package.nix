{
  lib,
  rustPlatform,
  fetchFromGitHub,
  fetchurl,
  cargo-tauri,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm,
  nodejs,
  pkg-config,
  protobuf,
  perl,
  coreutils,
  runtimeShell,
  symlinkJoin,
  wrapGAppsHook3,
  writeShellScript,
  steam-run,
  mangohud,
  aws-lc,
  openssl,
  libgit2,
  sqlite,
  webkitgtk_4_1,
  libsoup_3,
  glib-networking,
  librsvg,
  libayatana-appindicator,
  cacert,
  makeFontsConf,
  inter,
  dejavu_fonts,
  noto-fonts-cjk-sans,
}:

assert lib.assertMsg (lib.versionAtLeast webkitgtk_4_1.version "2.54.2")
  "Twintail Wayland requires WebKitGTK 4.1 >= 2.54.2 (Explicit Sync fix).";

let
  # Older buildFHSEnv versions do not expose /etc/egl in the container.
  nvidiaEgl = writeShellScript "twintail-nvidia-egl" ''
    hostEgl=/run/opengl-driver/share/egl/egl_external_platform.d
    if [[ ! -v __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS &&
          ! -d /etc/egl/egl_external_platform.d && -d "$hostEgl" ]]; then
      export __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS="/etc/egl/egl_external_platform.d:/usr/share/egl/egl_external_platform.d:$hostEgl"
    fi
    exec "$@"
  '';

  launcher = command: ''
    #!${runtimeShell}
    export PATH="${lib.makeBinPath [ mangohud ]}:\$PATH"
    export FONTCONFIG_FILE="${
      makeFontsConf {
        fontDirectories = [
          inter
          dejavu_fonts
          noto-fonts-cjk-sans
        ];
      }
    }"
    # steam-run forces the X11 input method; restore the caller's choice.
    exec ${steam-run}/bin/steam-run ${coreutils}/bin/env -u GTK_IM_MODULE \
      \''${GTK_IM_MODULE:+"GTK_IM_MODULE=\$GTK_IM_MODULE"} ${command} "\$@"
  '';
in

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "twintaillauncher";
  version = "2.5.4";

  src = fetchFromGitHub {
    owner = "TwintailTeam";
    repo = "TwintailLauncher";
    tag = "ttl-v${finalAttrs.version}";
    hash = "sha256-hhTh8DE0cOPFz5jErQuASHQKL3dwD/EHOjUaBFbE92k=";
  };

  cargoRoot = "src-tauri";
  buildAndTestSubdir = finalAttrs.cargoRoot;
  cargoHash = "sha256-rJ38CjP+7ahNw6t4VAgoTy8F8QEO2fuItVYWlx+NJ+Q=";

  # Parse the per-game environment setting into independent KEY=VALUE pairs
  # (separated by `;`, line breaks or spaces) instead of one concatenated value.
  patches = [
    ./patches/env-vars.patch
    ./patches/runner-gio.patch
    ./patches/game-icons.patch
  ];

  # Backport Tao #1218 until Twintail ships Tao 0.36 or later.
  postPatch = ''
    tao="$cargoDepsCopy/source-registry-0/tao-0.35.3"
    if [ -d "$tao" ]; then
      patch --batch --forward --fuzz=0 -d "$tao" -p1 < ${
        fetchurl {
          url = "https://github.com/tauri-apps/tao/commit/07f3742b1833b64be27b1ef991e38d557d4276c9.patch";
          hash = "sha256-RjEFG1wf0pMfb/3t76eXw6FFC+EQR6UTWLzGLP3Y6/M=";
        }
      }
    fi
  '';

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    fetcherVersion = 4;
    hash = "sha256-lpqberANUFYlPKn83WeK2H5owlODjxEKxgU8aw1q6to=";
  };

  nativeBuildInputs = [
    cargo-tauri.hook
    pnpmConfigHook
    pnpm
    nodejs
    pkg-config
    protobuf
    perl
    wrapGAppsHook3
  ];

  buildInputs = [
    aws-lc
    openssl
    libgit2
    sqlite
    webkitgtk_4_1
    libsoup_3
    glib-networking
    librsvg
    libayatana-appindicator
  ];

  # Keep the asset plugin, but not the hook's blanket NVIDIA Explicit Sync override.
  dontTauriFixup = true;
  preFixup = ''
    gappsWrapperArgs+=(
      --prefix WEBKIT_GST_ALLOWED_URI_PROTOCOLS : asset
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${cargo-tauri.gst-plugin}/lib/gstreamer-1.0/"
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ libayatana-appindicator ]}
      --set-default GDK_BACKEND wayland
      --set-default TTL_BYPASS_NVIDIA_FIXES 1
      --set SSL_CERT_FILE "${cacert}/etc/ssl/certs/ca-bundle.crt"
      --set NIX_SSL_CERT_FILE "${cacert}/etc/ssl/certs/ca-bundle.crt"
    )
  '';

  postFixup = ''
    mv $out/bin/twintaillauncher $out/bin/.twintaillauncher-real

    cat > $out/bin/twintaillauncher <<EOF
    ${launcher "$out/bin/.twintaillauncher-real"}EOF

    chmod +x $out/bin/twintaillauncher
  '';

  passthru.nvidia = symlinkJoin {
    pname = "${finalAttrs.pname}-nvidia";
    inherit (finalAttrs) version meta;
    paths = [ finalAttrs.finalPackage ];
    postBuild = ''
      rm "$out/bin/twintaillauncher"
      cat > "$out/bin/twintaillauncher" <<EOF
      ${launcher "${nvidiaEgl} ${finalAttrs.finalPackage}/bin/.twintaillauncher-real"}EOF
      chmod +x "$out/bin/twintaillauncher"
    '';
  };

  meta = {
    description = "Multi-platform launcher for anime games";
    homepage = "https://github.com/TwintailTeam/TwintailLauncher";
    license = lib.licenses.gpl3Only;
    platforms = [ "x86_64-linux" ];
    mainProgram = "twintaillauncher";
  };
})
