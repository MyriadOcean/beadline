{
  description = "beadline — Flutter UI shell + Rust core (flake-parts dev environment)";

  inputs = {
    # Flutter 3.50.1 / Dart 3.14.0 and flutter_rust_bridge_codegen 2.13.0
    # (exact match for flutter_rust_bridge: 2.13.0).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
  };

  outputs = inputs @ {
    self,
    flake-parts,
    ...
  }:
    flake-parts.lib.mkFlake {inherit inputs;} {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      perSystem = {
        config,
        pkgs,
        system,
        ...
      }: let
        inherit (pkgs) lib;
        isLinux = pkgs.stdenv.isLinux;

        # nixpkgs with Android SDK license accepted + unfree allowed
        # (androidenv components are proprietary).
        pkgsAndroid = import inputs.nixpkgs {
          inherit system;
          config = {
            allowUnfree = true;
            android_sdk.accept_license = true;
          };
        };

        # Android toolchain for `flutter build apk` / `flutter run -d <device>`.
        # abiFilters in android/app: arm64-v8a (prod) + x86_64 (emulator).
        androidComposition = pkgsAndroid.androidenv.composeAndroidPackages {
          buildToolsVersions = ["36.0.0"];
          platformVersions = ["36"];
          abiVersions = ["arm64-v8a" "x86_64"];
          cmakeVersions = ["3.22.1"];
          includeNDK = true;
          ndkVersions = ["27.2.12479018"];
          cmdLineToolsVersion = "11.0";
        };

        androidSdk = androidComposition.androidsdk;

        # Native libs required by:
        #  - Flutter Linux desktop runner (GTK3 / GLib)
        #  - media_kit_libs_linux (libmpv) + media_kit video pipeline
        #  - audio_service_mpris (DBus MPRIS)
        #  - Rust workspace (pkg-config, sqlite for sea-orm/sqlx, openh264/cmake)
        linuxNativeDeps = lib.optionals isLinux (with pkgs; [
          gtk3
          glib
          pango
          cairo
          gdk-pixbuf
          at-spi2-core
          libepoxy
          libx11
          libxcursor
          libxrandr
          libxinerama
          libxi
          libxext
          libGL
          libxkbcommon
          wayland
          alsa-lib
          libpulseaudio
          dbus
          mpg123
          ffmpeg
          mpv-unwrapped
          libplacebo # mpv.pc Requires=libplacebo (also needed by media_kit's CMake probe)
          libass # mpv.pc Requires=libass
          libmpdclient
          openssl
          sqlite
          zlib
          libappindicator-gtk3
          xdg-desktop-portal
          xdg-desktop-portal-gtk
        ]);

        # Always needed for the Rust cdylib (native assets hook), openh264, sea-orm/sqlx.
        buildTools = with pkgs; [
          pkg-config
          cmake
          ninja
          gnumake
          clang
          lld
          llvmPackages.libclang
          gcc
          git
          just
          curl
          wget
          unzip
          zip
          xz
          which
          gnupg
          # rav1d (AV1 decode) assembles its SIMD kernels on x86 with nasm.
          # Without it the build *succeeds but silently takes the slow
          # path*, so requirement-5 RTF numbers would be measured on the
          # worst case. On aarch64 the asm comes from .S files via cc and
          # nasm is simply ignored.
          nasm
        ];

        rustToolchain = with pkgs; [
          rustup # native assets hook installs the pinned toolchain/targets
          rust-analyzer
          clippy
          rustfmt
          cargo-expand
          cargo-nextest
          cargo-watch
          cargo-audit
        ];

        flutterToolchain = with pkgs; [
          flutter
          flutter_rust_bridge_codegen # 2.13.0 — matches flutter_rust_bridge: 2.13.0
          dart
        ];

        androidToolchain = lib.optionals isLinux (with pkgsAndroid; [
          jdk21
          androidSdk
        ]);

        # Node runs tooling that is not part of the product build.
        receiverToolchain = with pkgs; [
          nodejs
        ];

        # Local DLNA renderer for exercising the cast path on this machine
        # (dev-only; nothing here ships). `gmediarender` is a plain DLNA DMR,
        # which is exactly the shape the app targets: it proves what a
        # black-box TV sees — the HLS URL, its buffering and its timing.
        #
        # Its wrapper already puts the GStreamer plugins it needs on
        # GST_PLUGIN_SYSTEM_PATH_1_0, so `autovideosink`/`autoaudiosink` work
        # without a system-wide GStreamer setup. The plugin packages are listed
        # here as well so `gst-launch-1.0`/`gst-inspect-1.0` can be used to
        # poke at the same pipeline by hand.
        castToolchain = with pkgs; [
          gmrender-resurrect
          gst_all_1.gstreamer
          gst_all_1.gst-plugins-base
          gst_all_1.gst-plugins-good
          gst_all_1.gst-plugins-bad
          gst_all_1.gst-plugins-ugly
          gst_all_1.gst-libav
        ];
      in {
        # `nix develop` — full Flutter + Rust + Android shell.
        devShells.default = pkgs.mkShell ({
            name = "beadline";

            packages =
              buildTools
              ++ rustToolchain
              ++ flutterToolchain
              ++ androidToolchain
              ++ receiverToolchain
              ++ castToolchain
              ++ linuxNativeDeps;

            # Helpful for media_kit / mpv / alsa / pulse discovery at build+runtime.
            PKG_CONFIG_PATH = lib.makeSearchPath "lib/pkgconfig" (
              with pkgs;
                [
                  libpulseaudio
                  alsa-lib
                  openssl
                  sqlite
                  zlib
                  dbus
                ]
                ++ lib.optionals isLinux [
                  mpv-unwrapped
                  ffmpeg
                  libass
                  libplacebo
                ]
            );

            shellHook = ''
              # Desktop GPU encode (NVENC): the Rust crate links the driver's
              # encode libraries, so both the build script and the runtime
              # need to find them. Only set when the driver is installed —
              # machines without it fall back to the software encoder.
              if [ -e /run/opengl-driver/lib/libnvidia-encode.so ]; then
                export NVIDIA_VIDEO_CODEC_SDK_PATH=/run/opengl-driver
                export LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
              fi
              echo "┌─────────────────────────────────────────────────────────┐"
              echo "│ beadline dev shell                                     │"
              echo "│  flutter : $(flutter --version 2>/dev/null | head -1 | tr -d '\n' | cut -c1-42) │"
              echo "│  frb     : $(flutter_rust_bridge_codegen --version 2>/dev/null | tr -d '\n' | cut -c1-42) │"
              echo "│  rustup  : $(rustup --version 2>/dev/null | tr -d '\n' | cut -c1-42) │"
              echo "└─────────────────────────────────────────────────────────┘"
              echo ""
              echo "Common commands:"
              echo "  flutter pub get          # resolve Dart deps"
              echo "  cargo test               # pure-Rust crates (no FFI needed)"
              echo "  flutter_rust_bridge_codegen generate   # after rust_input changes"
              echo "  dart run slang build     # i18n"
              echo "  flutter run -d linux     # desktop"
              echo "  flutter build apk        # Android (SDK in shell)"
              echo "  cargo test -p beadline-capture --test lyric_fidelity   # lyric fidelity gate"
              echo "     (then run the Flutter half: test/player/lyric_fidelity_reference_test.dart)"
              echo ""
              echo "Note: if android/local.properties has a stale flutter.sdk path,"
              echo "delete it and re-run flutter so it picks up the Nix store path."
            '';
          }
          # --- Android / Gradle (Linux only) ------------------------------------
          // lib.optionalAttrs isLinux {
            ANDROID_HOME = "${androidSdk}/libexec/android-sdk";
            ANDROID_SDK_ROOT = "${androidSdk}/libexec/android-sdk";
            JAVA_HOME = "${pkgsAndroid.jdk21}";
          });

        # Convenience alias: `nix develop#android` is the same shell (SDK included on Linux).
        devShells.android = config.devShells.default;

        # `nix flake check` smoke test: shell must evaluate.
        checks.devshell = config.devShells.default;
      };
    };
}
