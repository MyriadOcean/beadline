# Third-party notices

Beadline itself is licensed under the **GNU Affero General Public License
v3.0** (see [`LICENSE`](LICENSE)). Third-party components keep the licenses
their authors gave them; those terms govern those components.

**Obligations follow what is redistributed, not what is installed.** This file
is split along that line. The authoritative list users see is generated from
the actual linked set — see [In-app notices](#in-app-notices).

---

## In-app notices

Settings → About → *Third-Party Notices* shows both sources, offline:

| Source | Covers | Produced by |
|---|---|---|
| `NOTICES.Z` (Flutter) | Dart and pub packages | the Flutter tool |
| `assets/licenses/third_party_notices.txt` | the Rust crates linked into `libffi_beadline.so` | `tool/gen_notices.dart` |

Regenerate the Rust asset whenever the dependency graph changes:

```sh
dart tool/gen_notices.dart
```

It resolves with `cargo metadata`, intersects against `cargo tree -p
ffi_beadline --target <abi> --edges normal` for `aarch64-linux-android` and
`x86_64-linux-android`, and embeds each crate's own `LICENSE` verbatim. Current
output: **292 components, 2.4 MB** (276 with embedded license text; 16
identifier-only, mostly proc-macro helpers that ship no text of their own).

This matters because Flutter's `NOTICES.Z` covers only Dart/pub packages. It
never looks at Rust, so before this generator the APK carried 301 statically
linked crates with 278 un-noticed — including OpenH264 and rav1d
(BSD-2-Clause, which explicitly requires the notice in binary redistribution),
tiny-skia (BSD-3-Clause) and symphonia (MPL-2.0).

---

## Distributed source

Code that ships as source in this repository, and is therefore redistributed
with it.

### irondash_engine_context

- **License:** MIT — © 2022 Matej Knopp and the contributors
- **Location:** `third_party/irondash_engine_context/`
- **Modifications:** `cargokit/gradle/plugin.gradle` only — the published 0.5.5
  calls `Project.exec(Action)`, removed in Gradle 9; the vendored copy uses
  `providers.exec` and path stringification. Also the edition-2024 syntax
  migration in `android/rust/src/`.
- **License text:** `third_party/irondash_engine_context/LICENSE`

### CargoKit

- **License:** MIT — © 2022 Matej Knopp
- **Location:** `third_party/irondash_engine_context/cargokit/`
- **Note:** build-time only. It ends up in no binary, so it carries no
  distribution obligation — it is listed because its source lives here.
- **License text:** `third_party/irondash_engine_context/cargokit/LICENSE`

---

## Distributed binaries

### Statically linked into `libffi_beadline.so`

The licenses needing the most care, because the code is compiled in:

| Component | License | Obligation |
|---|---|---|
| OpenH264 (`openh264`, `openh264-sys2`) | BSD-2-Clause, © 2013 Cisco Systems | Notice must appear in binary redistribution — reproduced in the generated asset |
| rav1d (AV1 decode) | BSD-2-Clause | Same as above |
| tiny-skia, tiny-skia-path | BSD-3-Clause | Notice + no-endorsement clause |
| symphonia × 11 | MPL-2.0 | File-level copyleft; crates unmodified, so nothing reaches Beadline's own files |
| Arrow × 12 | Apache-2.0 | Each ships a `NOTICE` file Apache-2.0 requires be propagated — reproduced in the generated asset |
| ~299 dual MIT/Apache-2.0, 91 MIT, 17 Apache-2.0 | permissive | Attribution |
| Unicode-3.0 × 18 | permissive | Attribution |
| Zlib / 0BSD / ISC / CC0-1.0 / Unlicense | permissive | Attribution |

The `nvidia-video-codec-sdk` crate (MIT) is desktop-only and is not part of an
Android build.

### Bundled as shared libraries in the APK

#### libmpv

- **License:** LGPL-3.0-or-later — the bundled build is compiled with
  `-Dgpl=false`
- **Source:** `https://github.com/media-kit/libmpv-android-video-build` release
  `v1.1.7`, fetched by `media_kit_libs_android_video` 1.3.8
- **Bundled as:** `lib/arm64-v8a/libmpv.so` (and other ABIs)
- **Modifications:** none — Beadline does not patch or relink it
- **Why this is compliant:** the LGPL requires that users can replace the
  library. It is a separate `.so`, dynamically loaded, not statically linked.

#### FFmpeg libraries inside `libmpv.so`

- **License:** LGPL-3.0-or-later
- Confirmed from the shipped binary's own configuration string:
  `--disable-gpl --disable-nonfree --enable-version3`, with the runtime
  reporting `libavcodec license: LGPL version 3 or later` (likewise
  `libavformat`, `libavutil`, `libswscale`, `libswresample`).
- No GPL-only components enabled — no `x264`, no `x265`, no `--enable-gpl`.

#### media_kit

- **License:** MIT — © 2021 & onwards Hitesh Kumar Saini
- **Packages:** `media_kit`, `media_kit_video`, `media_kit_libs_video`,
  `media_kit_libs_android_video`, `media_kit_libs_linux`,
  `media_kit_libs_windows_video`, `media_kit_libs_macos_video`,
  `media_kit_libs_ios_video`

---

## Build-time only

Present in the repository or fetched during a build, but **not** redistributed
in the application binary. No notice obligation attaches to these; they are
documented so the toolchain stays auditable.

- `third_party/irondash_engine_context/cargokit/` — Gradle/CMake plumbing.
- Rust build dependencies (`-build` crates, `cc`, `bindgen`, `pkg-config`, …).
- The Nix shell's Android SDK/NDK, CMake, Ninja, `git`, `which`.
- `cargo` itself and the pinned `1.100.1` toolchain.

---

## Why the JNI entry points are written by hand

`crates/ffi_beadline/src/hw_survey_jni.rs` and `hw_pipeline_jni.rs` declare
`extern "system"` functions against the raw `jni-sys` vtable instead of using
the safe `jni` crate. Three reasons, in order of weight:

1. **They are diagnostic-only, not product code.** Both modules are marked
   *"not a deliverable"* and are reached only by a `BroadcastReceiver`
   (`adb shell am broadcast …`) that hardcoded A/B runs invoke on a device. The
   safe `jni` crate's `Env` wrapper, `JString` handling and error conversion are
   machinery that would exist purely to serve a debug path.
2. **`jni` 0.21 is built on `jni-sys` 0.4**, whose function pointers moved into
   versioned sub-structs (`v1_1`, `v1_2`, …). Pulling it in means either a second
   copy of `jni-sys` in the tree or rewriting the vtable access; pinning
   `jni-sys = "0.3.1"` keeps one flat layout.
3. **The surface is tiny.** Reading one `jstring` is the only operation either
   entry performs, and it lives in one function that null-checks both pointers.
   The wrapper crate would replace it with `env.get_string(&s)?`, which is nicer,
   but not worth a second JNI stack in an app whose primary FFI boundary is
   already generated by `flutter_rust_bridge`.

Should these graduate from diagnostics to product code, the right move is to
adopt the `jni` crate and delete the manual vtable access.

---

## Reproducing the per-crate list

```sh
# Machine-readable license metadata for everything in the lockfile
cargo metadata --format-version 1 \
  | jq -r '.packages[] | "\(.name) \(.version) \(.license)"'

# Just what the shipped binary contains
cargo tree -p ffi_beadline --target aarch64-linux-android --edges normal
```

Per-crate texts, including the BSD-2-Clause, BSD-3-Clause, MPL-2.0 and Apache
`NOTICE` files those licenses require, live in the generated
`assets/licenses/third_party_notices.txt` rather than being duplicated here.
