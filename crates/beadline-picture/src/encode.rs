//! The encode seam: one contract, two backends, and the hardware
//! preference that picks between them.
//!
//! **Why a seam at all.** The shipped encoder until F was [`H264Encoder`]
//! (openh264, software). F puts the device's `MediaCodec` H.264 encoder
//! behind the same call shape so the pipeline's frame loop — decode →
//! render → composite → encode → mux — learns nothing about which backend
//! produced a given access unit. What differs per backend is exactly what
//! would go silently wrong if it lived in the loop:
//!
//! * **Timestamps.** The software encoder has no pipeline delay: bytes
//!   returned during frame *n*'s call are frame *n*. A hardware encoder
//!   buffers (the device's input format disclosed `latency: 3`), so bytes
//!   returned during frame *n*'s call may be frames *n−3…n*. Every
//!   [`EncodedAu`] therefore carries **its own** `pts_us` — read from the
//!   codec's buffer info — and the muxer stamps what it is handed, not what
//!   the loop thinks it just produced. Muxing frame *n−3*'s pixels under
//!   frame *n*'s presentation time would drift the burned-in lyrics off the
//!   music by the buffer depth (requirement 1) and desync audio.
//! * **Batching.** One input can produce zero, one, or several access units
//!   back (the first hardware output arrives with a `CODEC_CONFIG` buffer
//!   that is not a picture at all). `encode` returns a `Vec`, so nothing is
//!   dropped waiting for a later call that will never come.
//! * **End of stream.** A hardware encoder still holds buffered pictures
//!   when the source runs out; [`FrameEncoder::flush`] drains them so the
//!   final segment is not missing its last frames. The software encoder
//!   holds nothing, so its flush is a no-op.
//!
//! The `bitrate` spelling in `HwEncoder` construction is not decoration:
//! CCodec hard-requires the hyphen-less `bitrate` key for video encoders,
//! and MIUI's VQ layer drops `bit-rate` before CCodec sees the format
//! (measured on the target phone: configure failed with `BAD_VALUE`
//! without it, succeeded with it). Both spellings are set — other
//! platforms map `bit-rate` alone; this one needs the other key too.

use anyhow::Result;
use beadline_capture::encoder::H264Encoder;

pub use beadline_capture::encoder::DEFAULT_BITRATE_BPS;

use crate::yuvconv::Yuv420;

/// One encoded access unit, with the presentation time of the frame it was
/// produced from — on the muxer's timeline, µs.
///
/// The software backend fills `pts_us` from its caller (the picture's own
/// pts, identical to the value the loop had before the seam existed); the
/// hardware backend takes it from the codec, which echoes the timestamp
/// the frame was queued with. Either way the muxer stamps *this* value.
#[derive(Debug, Clone)]
pub struct EncodedAu {
    pub data: Vec<u8>,
    pub is_keyframe: bool,
    pub pts_us: i64,
}

/// Whether a stage may — or must — run on the device's hardware codec
/// instead of the software one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum HwPreference {
    /// Try hardware, fall back to software if it is unavailable or refuses
    /// to open. The shipped cast/export preference defaults to this (the
    /// app's persisted `encoder.mode` starts at 0).
    Auto,
    /// Software only. The enum's low-level default for callers that do not
    /// choose; the shipped paths always pass the persisted preference, and
    /// diagnostics use [`HwPreference::Require`] to prove hardware is active.
    #[default]
    Off,
    /// Hardware or fail. Used by diagnostics to prove a path is truly
    /// active; a silent fall back to software would measure the wrong thing.
    Require,
}

/// Per-stage hardware preference: decoding and encoding are chosen
/// independently (a source may be AV1, which has no hardware decoder in
/// this implementation but still benefits from a hardware *encoder*).
#[derive(Debug, Clone, Copy, Default)]
pub struct HwOptions {
    pub decode: HwPreference,
    pub encode: HwPreference,
}

impl HwOptions {
    /// Software everywhere — diagnostics/tests and callers with no preference.
    pub const OFF: Self = Self {
        decode: HwPreference::Off,
        encode: HwPreference::Off,
    };

    /// Both stages prefer hardware, falling back to software (the `--hw`
    /// probe flag / the post-validation shipped state).
    pub const AUTO: Self = Self {
        decode: HwPreference::Auto,
        encode: HwPreference::Auto,
    };

    /// Both stages must be hardware or the open fails (probe strictness).
    pub const REQUIRE: Self = Self {
        decode: HwPreference::Require,
        encode: HwPreference::Require,
    };
}

impl HwPreference {
    /// Wire code from the app's settings: 0 = auto, 1 = software, 2 = hardware.
    pub const fn from_code(code: u8) -> Self {
        match code {
            1 => Self::Off,
            2 => Self::Require,
            _ => Self::Auto,
        }
    }

    /// The reverse, for sending the stored choice back to the UI.
    pub const fn code(self) -> u8 {
        match self {
            Self::Off => 1,
            Self::Auto => 0,
            Self::Require => 2,
        }
    }
}

/// The encode seam — see the module docs for the contract every backend
/// upholds.
pub enum FrameEncoder {
    Sw(H264Encoder),
    /// Android only: the device's `c2.*.avc.encoder` behind `AMediaCodec`.
    #[cfg(target_os = "android")]
    Hw(crate::hw_android::HwEncoder),
    /// Linux + `nvenc`: the GPU's NVENC engine.
    #[cfg(all(target_os = "linux", feature = "nvenc"))]
    Nv(crate::hw_nvidia::HwEncoder),
}

impl FrameEncoder {
    /// Open the encoder for `pref`, falling back to software under
    /// [`HwPreference::Auto`] when the hardware path fails to open.
    ///
    /// All fallback decisions happen *here*, at construction: the loop
    /// never sees a half-initialized backend, and a rewrite (requirement
    /// 3's rewind) rebuilds through this same function, so the preference
    /// is honoured identically on every rebuild.
    pub fn new(width: u32, height: u32, fps: u32, pref: HwPreference) -> Result<Self> {
        Self::with_bitrate(width, height, fps, pref, DEFAULT_BITRATE_BPS)
    }

    /// Same seam, at an explicit bitrate (the export's quality preset).
    pub fn with_bitrate(
        width: u32,
        height: u32,
        fps: u32,
        pref: HwPreference,
        bitrate_bps: u32,
    ) -> Result<Self> {
        #[cfg(target_os = "android")]
        if pref != HwPreference::Off {
            match crate::hw_android::HwEncoder::with_bitrate(width, height, fps, bitrate_bps) {
                Ok(encoder) => return Ok(Self::Hw(encoder)),
                Err(e) => {
                    if pref == HwPreference::Require {
                        return Err(e.context("hardware encoder required but failed to open"));
                    }
                    tracing::warn!("hardware encoder unavailable, falling back to software: {e:#}");
                }
            }
        }
        #[cfg(all(target_os = "linux", feature = "nvenc"))]
        if pref != HwPreference::Off {
            match crate::hw_nvidia::HwEncoder::with_bitrate(width, height, fps, bitrate_bps) {
                Ok(encoder) => return Ok(Self::Nv(encoder)),
                Err(e) => {
                    if pref == HwPreference::Require {
                        return Err(e.context("hardware encoder required but failed to open"));
                    }
                    tracing::warn!("NVENC unavailable, falling back to software: {e:#}");
                }
            }
        }
        #[cfg(not(any(target_os = "android", all(target_os = "linux", feature = "nvenc"))))]
        if pref == HwPreference::Require {
            anyhow::bail!(
                "hardware encoding was requested, but this build has no hardware encoder \
                 (Android: MediaCodec; Linux: build with `--features nvenc`)"
            );
        }
        Ok(Self::Sw(H264Encoder::with_bitrate(
            width,
            height,
            fps,
            bitrate_bps,
        )?))
    }

    /// Encode one composited RGBA frame for the picture presented at
    /// `pts_us`. Returns every access unit the backend produced during
    /// this call — zero or more, never assumed to be exactly one.
    pub fn encode(&mut self, rgba: &[u8], pts_us: i64) -> Result<Vec<EncodedAu>> {
        match self {
            Self::Sw(encoder) => Ok(encoder
                .encode(rgba)?
                .map(|f| EncodedAu {
                    data: f.data,
                    is_keyframe: f.is_keyframe,
                    pts_us,
                })
                .into_iter()
                .collect()),
            #[cfg(target_os = "android")]
            Self::Hw(encoder) => encoder.encode(rgba, pts_us),
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(encoder) => encoder.encode(rgba, pts_us),
        }
    }

    /// Ask for the next encoded picture to be an IDR, returning whether this
    /// backend can honour the request.
    ///
    /// A mid-song start decodes from an earlier source entry point and drops
    /// the frames before the requested position, so the first surviving
    /// picture may not be a source IDR. The segment it opens must still be
    /// enterable by a black-box renderer. Software openh264 exposes the
    /// control; the hardware path does not yet, so a start on hardware is
    /// aligned to a source IDR instead (see `PicturePipeline::open`).
    pub fn force_keyframe(&mut self) -> bool {
        match self {
            Self::Sw(encoder) => {
                encoder.force_intra_frame();
                true
            }
            #[cfg(target_os = "android")]
            Self::Hw(_) => false,
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => false,
        }
    }

    /// Whether [`Self::force_keyframe`] can produce an IDR on this backend.
    pub fn supports_forced_keyframe(&self) -> bool {
        match self {
            Self::Sw(_) => true,
            #[cfg(target_os = "android")]
            Self::Hw(_) => false,
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => false,
        }
    }

    /// Whether this backend takes frames in decoded YUV form
    /// ([`Self::encode_yuv`]) — the hardware path's native input. Software
    /// consumes RGBA only; the pipeline converts a full frame first when a
    /// hardware decoder feeds a software encoder.
    pub fn takes_yuv(&self) -> bool {
        match self {
            Self::Sw(_) => false,
            #[cfg(target_os = "android")]
            Self::Hw(_) => true,
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => false,
        }
    }

    /// Encode one frame still in its decoded YUV form — the hardware
    /// path's native pairing (the pipeline composited the lyric band in
    /// place; the rest of the picture is the decoder's own bytes, copied
    /// onward without colour conversion). Software cannot take planes:
    /// under a software-encoder/hardware-decoder pairing the pipeline
    /// converts the whole frame to RGBA first and calls [`Self::encode`].
    #[cfg_attr(not(target_os = "android"), allow(unused_variables))]
    pub fn encode_yuv(&mut self, frame: &Yuv420, pts_us: i64) -> Result<Vec<EncodedAu>> {
        match self {
            Self::Sw(_) => Err(anyhow::anyhow!(
                "the software encoder takes RGBA, not planes; convert the frame first \
                 (the pipeline does this when a hardware decoder feeds a software encoder)"
            )),
            #[cfg(target_os = "android")]
            Self::Hw(encoder) => encoder.encode_yuv(frame, pts_us),
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => Err(anyhow::anyhow!(
                "NVENC takes RGBA; convert the frame first (the pipeline does this \
                 because `takes_yuv` is false)"
            )),
        }
    }

    /// Drain whatever the backend still holds, at end of stream. Software
    /// holds nothing (`encode` is synchronous); hardware holds its pipeline
    /// delay's worth of pictures, and losing them would freeze the final
    /// frames of every song. Called once, before the last segment is
    /// published.
    pub fn flush(&mut self) -> Result<Vec<EncodedAu>> {
        match self {
            Self::Sw(_) => Ok(Vec::new()),
            #[cfg(target_os = "android")]
            Self::Hw(encoder) => encoder.flush(),
            // Synchronous host path: every picture is emitted by its own
            // `encode` call, so nothing is held at end of stream.
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => Ok(Vec::new()),
        }
    }

    /// Which backend is live — for logs and probes, so a run's numbers can
    /// be attributed to the path that actually produced them.
    pub fn backend(&self) -> &'static str {
        match self {
            Self::Sw(_) => "software (openh264)",
            #[cfg(target_os = "android")]
            Self::Hw(_) => "hardware (MediaCodec)",
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => "hardware (NVENC)",
        }
    }

    /// Nanoseconds spent in pure colour conversion since construction, for
    /// `Stages` attribution (requirement 5's tuning lever) — the decoder
    /// seam documents the contract. The software encoder converts inside
    /// openh264's own call with no separable boundary, so it reports 0
    /// (its `encode` time is all conversion + codec together); the hardware
    /// encoder isolates its `rgba_to_yuv`. A rebuild (requirement 3's
    /// rewind) constructs a fresh backend, so delta trackers reset then.
    pub fn convert_ns(&self) -> u64 {
        match self {
            Self::Sw(_) => 0,
            #[cfg(target_os = "android")]
            Self::Hw(encoder) => encoder.convert_ns(),
            // NVENC's ARGB input conversion happens on the GPU.
            #[cfg(all(target_os = "linux", feature = "nvenc"))]
            Self::Nv(_) => 0,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The desktop GPU path must actually be the one that ran — `Auto` that
    /// silently fell back would make every hardware measurement a software
    /// measurement in disguise.
    #[cfg(all(target_os = "linux", feature = "nvenc"))]
    #[test]
    fn nvenc_is_selected_when_available() {
        let encoder =
            FrameEncoder::with_bitrate(320, 240, 30, HwPreference::Auto, 1_000_000).unwrap();
        assert_eq!(encoder.backend(), "hardware (NVENC)");
    }

    /// The default must be the safe shipped state: software everywhere,
    /// until a device has been validated.
    #[test]
    fn default_is_off() {
        assert_eq!(HwOptions::default().decode, HwPreference::Off);
        assert_eq!(HwOptions::default().encode, HwPreference::Off);
        assert_eq!(HwPreference::default(), HwPreference::Off);
    }

    /// Under `Off` (the shipped default) and on the host, `new` must open
    /// the software backend — the exact encoder the pipeline had before
    /// the seam existed, so fixture tests measure unchanged behaviour.
    #[test]
    fn off_opens_software_everywhere() {
        let enc = FrameEncoder::new(64, 64, 30, HwPreference::Off).expect("open");
        assert_eq!(enc.backend(), "software (openh264)");
    }

    /// `Require` outside Android is an error, never a silent software
    /// open: a probe that asked for hardware must not measure software.
    #[test]
    fn require_without_hardware_fails() {
        let err = FrameEncoder::new(64, 64, 30, HwPreference::Require)
            .err()
            .expect("Require cannot open on this target");
        let msg = format!("{err:#}");
        assert!(msg.contains("hardware"), "unhelpful error: {msg}");
    }

    /// The seam must not change software behaviour: one picture in, at
    /// most one AU back, stamped with the pts the caller passed.
    #[test]
    fn software_encode_echoes_the_caller_pts() {
        let mut enc = FrameEncoder::new(64, 64, 30, HwPreference::Off).expect("open");
        let rgba = vec![0x80u8; 64 * 64 * 4];
        let mut last = None;
        for i in 0..30 {
            let outs = enc.encode(&rgba, i * 33_333).expect("encode");
            assert!(outs.len() <= 1, "software must never batch");
            if let Some(au) = outs.into_iter().next() {
                assert_eq!(au.pts_us, i * 33_333, "pts must pass through");
                last = Some(au.pts_us);
            }
        }
        assert!(last.is_some(), "no frames produced");
        assert!(
            enc.flush().expect("flush").is_empty(),
            "software holds nothing"
        );
    }
}
