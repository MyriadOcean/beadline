# Beadline — Development Guide

## Project Overview

Beadline is a Flutter application with a Rust core. The UI and application logic live in Dart/Flutter; performance-critical and platform-independent logic (database, tag engine, query parser, thumbnail cache) lives in Rust crates exposed via `flutter_rust_bridge`.

```
beadline/
├── lib/                    # Dart/Flutter source
│   ├── main.dart
│   ├── models/             # Data models (JSON-serializable)
│   ├── repositories/       # Data access layer
│   ├── services/           # Business logic
│   ├── viewmodels/         # State management (Provider)
│   ├── views/              # UI screens and widgets
│   ├── data/               # Persistent storage helpers
│   ├── core/               # DI, error handling, utilities
│   └── i18n/               # Localization (slang)
├── crates/
│   ├── beadline-core/      # Song Unit DB, thumbnail cache
│   ├── beadline-tags/      # Tag engine, query parser/evaluator
│   └── ffi_beadline/       # flutter_rust_bridge FFI layer
├── hook/
│   └── build.dart          # Native Assets hook: builds/bundles the Rust core
├── android/
├── ios/
├── linux/
├── macos/
├── windows/
└── web/
```

---

## Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart SDK `^3.11.0`)
- [Rust toolchain](https://rustup.rs/) — the exact channel and targets are pinned in
  `crates/ffi_beadline/rust-toolchain.toml`; the Native Assets hook installs them
  through `rustup` on the first build.
- [flutter_rust_bridge_codegen](https://cjycode.com/flutter_rust_bridge/) — for regenerating the FFI bindings
- Platform-specific toolchains as needed (Android SDK, Xcode, etc.)

Check your environment:
```bash
flutter doctor
rustup show
```

---

## Getting Started

```bash
# Install Flutter dependencies
flutter pub get

# Run on a connected device or emulator. The Native Assets hook
# (hook/build.dart) builds and bundles the Rust core automatically; there is no
# separate CargoKit step.
flutter run
```

The hook always builds Rust in release mode. That is intentional: the cast
pipeline's real-time factor must stay > 1, and debug Rust measured ~40x slower
on the picture pipeline. For a standalone Rust-only build (tests, probes):

```bash
rustup run 1.100.0 cargo build --release -p ffi_beadline
```

### Local DLNA receiver (diagnostic only)

There is no TV in CI, so the cast transport can be exercised against a
local renderer on the LAN. Prefer the in-repo renderer, which implements the
same AVTransport/ConnectionManager/RenderingControl calls the app makes:

```bash
just cast-local            # in-repo DMR + mpv, video/audio
just cast-local-headless   # same, no video/audio
just cast-address          # debug-only host:port if discovery misses it
just cast-smoke            # headless HLS/SOAP smoke test, no phone needed
```

`cast-local` is `diagnostic only — not a deliverable`. It is implemented by
`crates/beadline-cast/examples/local_renderer.rs`. For the phone to discover
it, the PC firewall must allow **UDP 1900** (SSDP) and **TCP 49152**
(description/control); with those open, the normal cast sheet discovers the
renderer automatically. If the phone still cannot open a TCP connection to
the PC (AP isolation or host firewall), forward a phone port over USB and
enter `127.0.0.1` in the cast sheet. This is **debug-only** and hidden from
profile/release builds; it is not the normal path and does not prove discovery:

```bash
adb reverse tcp:80 tcp:49152
```

`cast-smoke` still uses `gmediarender`; it generates an HLS fixture, starts a
DMR and an HTTP server, pushes `SetAVTransportURI`/`Play`, and requires
fetched segments and position progress. Both prove the DLNA/HLS plumbing, not
picture/lyric fidelity or the real-TV latency gate. The smoke-test
implementation is `scripts/dlna_smoke.py`; see
`.opencode/skills/beadline-room/SKILL.md` for the cast constraints.

---

## Code Generation

Several parts of the codebase are generated and must be regenerated after changes.

### JSON serialization (json_serializable)

Run after modifying any model annotated with `@JsonSerializable`:
```bash
flutter pub run build_runner build --delete-conflicting-outputs
```

### Localization (slang)

Run after modifying any `.i18n.json` file under `lib/i18n/`:
```bash
dart run build_runner build --delete-conflicting-outputs
```

Translation files:
- `lib/i18n/en.i18n.json` — English (base)
- `lib/i18n/zh-Hans.i18n.json` — Simplified Chinese
- `lib/i18n/zh-Hant.i18n.json` — Traditional Chinese

### Rust FFI bindings (flutter_rust_bridge)

Run after modifying any `#[flutter_rust_bridge::frb]`-annotated Rust API in `crates/ffi_beadline/src/api/`:
```bash
flutter_rust_bridge_codegen generate
```

**Note:** `flutter_rust_bridge_codegen` is a cargo-installed binary, NOT a `dart run` package. It requires `flutter` on PATH. Codegen runs `cargo metadata` from the repo root before entering `crates/ffi_beadline`; the root `rust-toolchain.toml` pins Rust 1.100.0 for that call. Without a pinned root toolchain the generated loader falls back to `stem: 'UNKNOWN'`.

This regenerates `crates/ffi_beadline/src/frb_generated.rs` and the corresponding Dart bindings in `lib/src/rust/`.

---

## Architecture

### Dart layer

| Layer | Location | Responsibility |
|-------|----------|----------------|
| Models | `lib/models/` | Plain data classes, JSON serialization |
| Repositories | `lib/repositories/` | Data access, calls Rust FFI or local storage |
| Services | `lib/services/` | Business logic (player engine, import/export, discovery, etc.) |
| ViewModels | `lib/viewmodels/` | State management via `provider` |
| Views | `lib/views/` | Flutter widgets and screens |
| Data | `lib/data/` | `shared_preferences`-backed storage helpers |
| Core | `lib/core/` | DI setup (`get_it`), error handling, undo manager |

### Rust crates

| Crate | Responsibility |
|-------|----------------|
| `beadline-core` | SQLite database, Song Unit CRUD, thumbnail cache |
| `beadline-tags` | Tag model, query parser (EBNF), query evaluator, tag suggestions |
| `ffi_beadline` | FFI bridge — exposes Rust APIs to Dart via `flutter_rust_bridge` |

The FFI API surface is organized by domain in `crates/ffi_beadline/src/api/`:
- `song_unit_api.rs` — Song Unit CRUD
- `tag_api.rs` — Tag management
- `collection_api.rs` — Source collections
- `parser_api.rs` / `evaluator_api.rs` — Query expression parsing and evaluation
- `thumbnail_cache_api.rs` — Thumbnail cache operations
- `media_api.rs` — Media metadata extraction
- `suggestion_api.rs` — Tag autocomplete suggestions

### Media playback

Media playback uses `media_kit` (replaces the older `audioplayers`/`video_player` split). `media_kit_libs_video` covers both audio and video on all platforms — do **not** add `media_kit_libs_audio` alongside it, as this causes duplicate class errors on Android.

Background audio and media session integration (lock screen controls, MPRIS on Linux) is handled by `audio_service` + `audio_service_mpris`.

### Floating lyrics window

The floating lyrics overlay uses `desktop_multi_window` to spawn a separate native window on desktop platforms. This window is managed by `DesktopWindowManager` in `lib/services/desktop_window_manager.dart` and rendered by `lib/views/floating_lyrics_window.dart`.

---

## Running Tests

### Dart tests
```bash
flutter test
```

### Rust tests
```bash
# Unit and integration tests
cargo test

# Property-based tests (uses proptest)
cargo test -p beadline-core
cargo test -p beadline-tags
```

Property tests live in `crates/beadline-core/tests/` and `crates/beadline-tags/tests/`. Regression files (`.proptest-regressions`) are committed and should not be deleted.

### Android media button testing (adb)

| Action | Command | Keycode |
|--------|---------|---------|
| Play | `adb shell input keyevent KEYCODE_MEDIA_PLAY` | 126 |
| Pause | `adb shell input keyevent KEYCODE_MEDIA_PAUSE` | 127 |
| Next | `adb shell input keyevent KEYCODE_MEDIA_NEXT` | 87 |
| Previous | `adb shell input keyevent KEYCODE_MEDIA_PREVIOUS` | 88 |
| Stop | `adb shell input keyevent KEYCODE_MEDIA_STOP` | 86 |
| Play/Pause | `adb shell input keyevent KEYCODE_MEDIA_PLAY_PAUSE` | 85 |

---

## Release Builds

### Android

Direct distribution (split APKs by ABI, recommended):
```bash
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=debug-info --target-platform android-arm64,android-x64
```

Only for arm64
```bash
flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=debug-info/
```

Google Play Store (App Bundle):
```bash
flutter build appbundle --release
```

Size analysis:
```bash
flutter build apk --release --analyze-size --target-platform android-x64
```

### Windows

Direct distribution:
```bash
flutter build windows --release --obfuscate --split-debug-info=debug-info/ --build-name=0.6.0
```

Size analysis:
```bash
flutter build windows --release --analyze-size
```

### Other platforms

```bash
flutter build ios       # iOS
flutter build macos     # macOS
flutter build linux     # Linux
flutter build web       # Web
```

---

## Dependency Notes

- `slang` / `slang_flutter` / `slang_build_runner` — i18n solution (replaces `flutter_localizations` for string management)
- `get_it ^9.x` — service locator for DI
- `archive ^4.x` — ZIP import/export
- `desktop_multi_window` — floating lyrics window on desktop
- `window_manager` — fullscreen and window control on desktop
- `flutter_native_splash` — splash screen generation; config is at the bottom of `pubspec.yaml`

---

## Splash Screen

Splash screen assets and colors are configured in `pubspec.yaml` under `flutter_native_splash`. To regenerate after changes:
```bash
dart run flutter_native_splash:create
```

---

## Linting & Analysis

```bash
flutter analyze
```

Lint rules are configured in `analysis_options.yaml` using `flutter_lints`.
