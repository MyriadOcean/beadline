---
name: flutter-rust-bridge
description: Domain knowledge, architecture guidelines, and constraints for the beadline cross-platform media application.
compatibility: opencode
---

## What I do
- Guide development for the **beadline** multi-platform media application.
- Enforce the separation of concerns between core media/systems workloads and the user interface.
- Prevent regressions in the code generation pipeline and binary updating strategies.

## Workspace Architecture Layout
- **Frontend Layer (`/lib`):** Pure UI layer written in Dart. Contains only user interaction code and the generated FRB Dart outputs. 
- **FFI Bridge Crate (`/crates/ffi_beadline`):** The Rust workspace wrapper that exposes API structures to the Flutter bridge. 
- **Core Crate (`/crates/beadline_**`):** Vanilla Rust. Contains high-resolution audio processing, state machines, and custom lyric parsing logic. Completely decoupled from Flutter.

## Strict Operational Constraints
1. **FFI Location:** All raw FFI logic and entry points must sit inside `crates/ffi_beadline_bridge/src/api`. Add rust struct by modifying `rust_input` in `flutter_rust_bridge.yaml`. Do not implement native FFI boilerplate outside this crate space.
2. **Bridge Isolation:** Never manually edit `frb_generated.rs` or `lib/src/rust/**`. If any changes are made to the exposed Rust signatures, immediately run the `codegen` macro command.
3. **Atomic Side-by-Side Updates:** When handling binary installation, updates, or patching for Windows and Linux targets, adhere tightly to the symlink-driven atomic delta update pattern. Do not write inplace binary overwrites.
4. **Localization:** When updating translation configurations or asset files, trigger the custom `slang` macro command to synchronize the localization keys.