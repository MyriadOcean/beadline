# cast-sender — local fork (rustls TLS backend)

Local fork of [`haecker-felix/cast-sender`](https://github.com/haecker-felix/cast-sender) v0.3.0 (MIT).

## Why this fork exists

Upstream cast-sender hardcodes `async-native-tls` (which wraps `native-tls`, which uses
**OpenSSL on Android/Linux**) with no feature flag to switch TLS backends. OpenSSL is a C
library that must be bundled or compiled for Android, which:

- required vendoring 36MB of prebuilt OpenSSL static libs + per-target cargo env plumbing
- or required `perl` + `make`/`nmake` on the host to compile OpenSSL from source at build
  time (`openssl-src`'s Android path is explicitly a "cop out... hope it works" hack)

This fork swaps the TLS layer to **rustls** (pure Rust, `ring` crypto provider):

- `async-native-tls` → `futures-rustls` + `rustls` (ring, TLS 1.2/1.3)
- `TlsConnector::new().danger_accept_invalid_certs(true)` → a `NoVerifier`
  `ServerCertVerifier` accepting all certificates (Cast devices use self-signed certs)
- no C code at all: ring ships pregenerated assembly, assembled via the NDK toolchain
  that cargokit already exports (`CC_<target>`, `CFLAGS_<target>`, ...)

## The full diff vs upstream v0.3.0

### `Cargo.toml`
- removed: `async-native-tls = "0.5"`
- added:
  - `futures-rustls = { version = "0.26", default-features = false, features = ["ring", "tls12", "logging"] }`
  - `rustls = { version = "0.23", default-features = false, features = ["ring", "tls12", "logging", "std"] }`
- `futures-util` now enables the `io` feature explicitly (upstream got it implicitly via
  feature unification with `async-native-tls`)

### `src/client.rs`
- `use async_native_tls::{TlsConnector, TlsStream}` → `use futures_rustls::{TlsConnector, TlsStream}`
  (`TlsStream` from `futures_rustls::client`)
- added `NoVerifier` (`impl rustls::client::danger::ServerCertVerifier`, accepts every
  certificate and signature scheme)
- `Client::connect`:
  - builds `ClientConfig` with `builder_with_provider(ring::default_provider())`
    → `.dangerous().with_custom_certificate_verifier(Arc::new(NoVerifier))`
    → `.with_no_client_auth()`
  - `TlsConnector::from(Arc::new(config))`
  - `connect(ServerName::IpAddress(addr.ip().into()), tcp_stream)` (note: upstream passed
    the `"ip:port"` string as hostname, which native-tls tolerated; rustls requires a
    real `ServerName`, so the IP without port is used — functionally identical since
    certificate validation is disabled)
- wire protocol untouched: `(u32 BE length, protobuf)` framing, `ReadHalf`/`WriteHalf`
  split, `receive()`/`send()` unchanged

### `src/error.rs`
- `Tls(#[from] async_native_tls::Error)` → `Tls(#[from] rustls::Error)`

## Pinning & wiring

Both consumers point at this fork as a path dependency:

- `crates/beadline-cast/Cargo.toml`: `cast-sender = { path = "../cast-sender" }`
- `crates/ffi_beadline/Cargo.toml`: `cast-sender = { path = "../cast-sender" }`

The crate is a workspace member via `members = ["crates/*"]` in the root `Cargo.toml`.

## Updating from upstream

When a new upstream release appears:

1. `git diff` this fork against `cast-sender-0.3.0` (should be exactly the diff above)
2. copy the new upstream sources over `src/` and `Cargo.toml`/`LICENSE`/`README.md`
3. re-apply the TLS swap (only `client.rs` and `error.rs` should need changes)
4. `cargo check --workspace && cargo test -p beadline-cast`

If upstream ever adds a native TLS-backend feature flag (or merges a rustls backend),
delete this fork and restore `cast-sender = "0.3"` in both manifests.
