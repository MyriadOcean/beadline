//! The picture pipeline: turn a source file plus a lyrics document into a
//! stream the TV can play, with the lyrics burned into the picture.
//!
//! Why a pipeline at all: the target is a **black box** (requirement 4), so
//! it can never be handed a second data channel to draw lyrics on. Whatever
//! the TV shows has to be pixels the phone produced. For the TV to show
//! *exactly* what the app shows (requirement 1) those pixels must come from
//! the same lyric renderer the on-screen widget's decisions are built on —
//! so the phone composites the lyric layer over the decoded video itself and
//! streams the result.
//!
//! Stages, each in its own module so each is testable on its own:
//!
//! | stage    | module           | source                          |
//! |----------|------------------|---------------------------------|
//! | demux    | `beadline_mux::mp4` | this workspace                |
//! | decode   | [`decode`]       | `openh264`, software           |
//! | composite| [`composite`]    | this workspace                  |
//! | encode   | `beadline_capture::encoder` | this workspace       |
//! | mux      | `beadline_mux::TsMuxer` | this workspace           |
//! | segment  | `segment`        | this workspace                  |
//!
//! Everything is pure Rust: a KTV room has no `ffmpeg` binary, and a
//! `ffmpeg` subprocess per song would also make requirement 2's startup
//! budget unachievable.

pub mod composite;
pub mod compositor;
pub mod decode;
pub mod display;
pub mod encode;
pub mod export;
/// FLAC → AAC-LC accompaniment transcode — how a non-AAC backing track
/// reaches the TS stream instead of failing the cast (module docs carry the
/// five-requirement mapping).
pub mod flac_aac;
pub mod frames;
/// Hardware (MediaCodec) decode/encode — candidate F's device backends
/// behind the `decode`/`encode` seams. Android-only (drives `ndk-sys`), so
/// host builds never compile it; the seams' preference logic compiles
/// everywhere and falls back (or errors under `Require`) off-Android.
#[cfg(target_os = "android")]
pub mod hw_android;
/// **Diagnostic only — not a deliverable.** In-app picture-pipeline A/B
/// driver behind `HwPipelineReceiver` (see the module docs for why it must
/// run inside the app process). Android-only.
/// Desktop GPU encode (NVENC) — opt-in, see the module docs.
#[cfg(all(target_os = "linux", feature = "nvenc"))]
pub mod hw_nvidia;
#[cfg(target_os = "android")]
pub mod hw_pipeline_probe;
/// Device MediaCodec survey — **diagnostic only, not a deliverable.**
/// Android-only (drives `ndk-sys`), so host builds never compile it.
#[cfg(target_os = "android")]
pub mod hw_survey;
pub mod pipeline;
pub mod scale;
pub mod segment;
/// The hardware seam's colour conversions as pure functions (YUV→RGBA in,
/// RGBA→NV12 out): no NDK dependency, so the host test suite pins their
/// parallel-vs-serial byte-identity on every `cargo test` (requirement 1).
pub mod yuvconv;
