//! Correct MPEG-TS muxing for beadline.
//!
//! The previous muxers existed as two copies of the same code (Kotlin in
//! `VirtualWindowPlugin`, Rust in `beadline-capture`) and both were broken at
//! several levels: out-of-bounds payload placement, wrong `adaptation_field_length`,
//! PSI CRC computed with the wrong start offset *and* the wrong final XOR,
//! a PMT `section_length` that did not match the section, a PCR clock that
//! never advanced, PTS fields with an invalid marker nibble, no `pointer_field`
//! before PSI sections, and no handling of AVCC framing. This crate is the
//! single replacement, verified by unit tests and by `ffprobe`.
//!
//! Scope: NAL framing normalisation + MPEG-TS packet construction, plus a
//! narrow MP4 demuxer ([`mp4`]) so the picture pipeline has a *source* to
//! decode from. It is deliberately sink-agnostic (`Box<dyn Write + Send>`) so
//! the same muxer serves the desktop file recorder and the live cast stream.
//!
//! The demuxer lives here rather than in its own crate because both halves
//! speak the same sample framing — MP4 in is AVCC, everything downstream
//! wants Annex B — and the two are only ever used together.

pub mod adts;
pub mod mp4;
pub mod mp4_faststart;
pub mod mp4_writer;
pub mod nal;

mod muxer;

pub use muxer::{build_pat, build_pmt, psi_crc, TsMuxer};
