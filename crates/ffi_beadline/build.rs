//! Link-time flags for the final FFI artifacts.
//!
//! `ffi_beadline` is a `cdylib` — a *shared* library — and it now pulls in
//! rav1d, whose x86/ARM assembly reaches rav1d's Rust-defined lookup tables
//! (`dav1d_sgr_x_by_x` & co.) with PC-relative relocations. Those Rust
//! `#[no_mangle]` statics carry default visibility, and a reference like
//! that to a *preemptible* symbol is exactly what an ELF link of a shared
//! object refuses (`relocation R_X86_64_PC32 cannot be used against symbol
//! ...; recompile with -fPIC`) — the same tables build fine in test
//! binaries, which is why only the Flutter library hit it.
//!
//! `-Bsymbolic` resolves it at the right layer: it binds such references to
//! the definition inside this library — which is the semantics the assembly
//! was written for, and standard for a self-contained FFI `.so`. Verified
//! against the rust-lld link that failed before this file existed.
//!
//! Scope: only targets whose dynamic loader does interposition (ELF), and
//! only this crate — `cargo::rustc-link-arg` reaches the package's own
//! final links and nothing else, so the rest of the workspace rebuilds
//! untouched. Darwin's two-level namespace and PE have no such preemption,
//! and their linkers reject the flag.
fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    let target = std::env::var("TARGET").unwrap_or_default();
    let elf_with_interposition = target.ends_with("-linux-android")
        || target == "x86_64-unknown-linux-gnu"
        || target == "i686-unknown-linux-gnu"
        || target == "aarch64-unknown-linux-gnu"
        || target == "powerpc64le-unknown-linux-gnu";
    if elf_with_interposition {
        println!("cargo::rustc-link-arg=-Wl,-Bsymbolic");
    }
}
