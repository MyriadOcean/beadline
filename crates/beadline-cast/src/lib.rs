//! beadline-cast: casting to DLNA renderers (乐播投屏 / Bilibili TV / any DMR).
//!
//! Google Cast support was removed by explicit user decision. The reasoning is
//! recorded in `.opencode/instructions/cast-requirements.md`: DLNA is the
//! transport that works in the KTV rooms the user targets, and — unlike Cast
//! — it works with the internet unplugged, because a Cast device must load a
//! web receiver from Google's servers before it will play anything. The
//! removed receiver (`receiver/`, plus the `cast-sender` protocol crate) also
//! had no pixel-level fidelity check, so it could not honestly claim
//! requirement 1. Git history keeps all of it.
//!
//! - `dlna` — SSDP discovery of `MediaRenderer`/`AVTransport` devices and a
//!   minimal UPnP AVTransport client (`SetAVTransportURI`/`Play`/`Pause`/
//!   `Seek`/`Stop`/`GetPositionInfo`) plus a tiny HTTP/1.1 client for the
//!   LAN SOAP calls. No ffmpeg, no extra HTTP stack.
//! - `discovery` — device discovery, DLNA only.
//! - `server` — HTTP media server with Range support; the picture pipeline
//!   (source video plus the composited lyric layer) is served from here.
//! - `probe` — container/transport survey used by the tuning examples.
//! - `state` — shared status types.
//!
//! A DLNA renderer has no code path of its own, so requirement 1 (lyrics
//! identical to the in-app display) can only be met by compositing the lyrics
//! into the pixels the phone encodes and streams. That compositor is the
//! remaining piece.
//!
//! The crate is UI-agnostic; `ffi_beadline::api::cast_api` exposes it to the
//! Flutter shell.

pub mod cast_plan;
pub mod discovery;
pub mod dlna;
mod mdns;
pub mod probe;
pub mod server;
pub mod state;

pub use state::{
    CastDevice, CastMedia, CastPhase, CastPlayerState, CastStatusSnapshot, LyricStyle,
};
