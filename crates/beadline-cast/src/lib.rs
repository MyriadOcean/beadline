//! beadline-cast: Google Cast (Chromecast) support.
//!
//! Pure-Rust implementation of the Cast v2 protocol so the Flutter app can
//! cast the currently playing song to a Chromecast / Google TV / Android TV:
//!
//! - `discovery` — mDNS browsing of `_googlecast._tcp.local.`
//! - `session` — TLS connection, receiver launch, media control
//! - `server` — HTTP media + WebVTT lyrics server (Range-enabled)
//! - `lyrics` — BLRC/LRC → WebVTT conversion
//! - `state` — shared status types
//!
//! The crate is UI-agnostic; `ffi_beadline::api::cast_api` exposes it to the
//! Flutter shell.

pub mod discovery;
pub mod lyrics;
pub mod server;
pub mod session;
pub mod state;
pub mod transcode;

pub use state::{CastDevice, CastMedia, CastPhase, CastPlayerState, CastStatusSnapshot};
