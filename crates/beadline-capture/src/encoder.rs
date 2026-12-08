//! H.264 encoder wrapper using the openh264 crate.
//!
//! Provides a simple interface: create encoder with dimensions,
//! feed RGBA frames (converted internally), get H.264 access units back.
//!
//! The input order is **RGBA**, because that is what
//! `LyricRenderer::render_frame` hands us (`tiny_skia::Pixmap::data()` is
//! documented `Byteorder: RGBA`). Feeding those bytes to an API that expects
//! BGRA silently swaps the red and blue channels, which turns every lyric
//! colour in the picture into a different colour.

use anyhow::{Context, Result};
use openh264::encoder::{
    BitRate, Encoder as OpenH264Encoder, EncoderConfig, FrameRate, IntraFramePeriod, Level, Profile,
};
use openh264::formats::{RgbaSliceU8, YUVBuffer};
use openh264::OpenH264API;

pub struct H264Encoder {
    encoder: OpenH264Encoder,
    width: u32,
    height: u32,
    yuv_buffer: YUVBuffer,
}

/// A single encoded H.264 access unit.
pub struct EncodedFrame {
    pub data: Vec<u8>,
    pub is_keyframe: bool,
}

/// How often the encoder must emit a keyframe, in seconds.
///
/// openh264 defaults to [`IntraFramePeriod::auto()`], which produces *no*
/// periodic intra frames — in practice a long stretch with a single keyframe
/// (one was observed across 171 frames of a live capture). A renderer that
/// joins a growing stream mid-flight can only start decoding at a keyframe,
/// so the interval directly bounds how long it takes to pick up a change.
/// Requirement 5 asks for that to land within a second, hence 1.
const IDR_PERIOD_SECONDS: u32 = 1;

/// The cast path's bitrate; the export can choose its own.
pub const DEFAULT_BITRATE_BPS: u32 = 4_000_000;

/// Pick an H.264 level that can actually carry `width x height @ fps`.
///
/// The old fixed Level 3.1 is 720p30: asking openh264 for 1080p or 4K under
/// that level is out of spec and the encoder can fail (or, worse, emit a
/// stream decoders reject). The levels below are the standard's own ceilings.
fn h264_level(width: u32, height: u32, fps: u32) -> Level {
    let fps = fps.max(1);
    let (w, h) = (width.max(2), height.max(2));
    if w <= 1280 && h <= 720 {
        if fps <= 30 {
            Level::Level_3_1
        } else {
            Level::Level_3_2
        }
    } else if w <= 1920 && h <= 1080 {
        if fps <= 30 {
            Level::Level_4_0
        } else if fps <= 60 {
            Level::Level_4_1
        } else {
            Level::Level_4_2
        }
    } else if w <= 3840 && h <= 2160 {
        if fps <= 30 {
            Level::Level_5_0
        } else {
            Level::Level_5_1
        }
    } else {
        Level::Level_5_2
    }
}

impl H264Encoder {
    pub fn new(width: u32, height: u32, fps: u32) -> Result<Self> {
        Self::with_bitrate(width, height, fps, DEFAULT_BITRATE_BPS)
    }

    /// Same encoder, at an explicit bitrate (the export's quality preset).
    pub fn with_bitrate(width: u32, height: u32, fps: u32, bitrate_bps: u32) -> Result<Self> {
        // One keyframe per second: `fps` frames == `IDR_PERIOD_SECONDS`.
        let intra_frame_period = IntraFramePeriod::from_num_frames(fps.max(1) * IDR_PERIOD_SECONDS);

        // Desktop has no hardware encoder, so the software one is the whole
        // budget: slice-level threads are the difference between a preview
        // that feels stuck and one that keeps up. Clamped — slice threads
        // scale to a point, and every core on a 32-thread box is not a win.
        let threads = std::thread::available_parallelism()
            .map(|n| n.get().clamp(1, 8) as u16)
            .unwrap_or(1);

        let level = h264_level(width, height, fps);
        let config = EncoderConfig::new()
            .bitrate(BitRate::from_bps(bitrate_bps.max(1)))
            .max_frame_rate(FrameRate::from_hz(fps as f32))
            .profile(Profile::Baseline)
            .level(level)
            .intra_frame_period(intra_frame_period)
            .num_threads(threads);

        let api = OpenH264API::from_source();
        let encoder = OpenH264Encoder::with_api_config(api, config)
            .context("Failed to create OpenH264 encoder")?;

        tracing::info!(
            width,
            height,
            fps,
            bitrate_bps,
            intra_frames = fps.max(1) * IDR_PERIOD_SECONDS,
            threads,
            level = ?level,
            "H.264 encoder created (openh264)"
        );

        Ok(Self {
            encoder,
            width,
            height,
            yuv_buffer: YUVBuffer::new(width as usize, height as usize),
        })
    }

    /// Ask openh264 to make the next encoded picture an IDR.
    ///
    /// A mid-song cast starts its decoder at an earlier source entry point
    /// and drops everything before the requested position. The first picture
    /// that survives can therefore be a P/B frame, which cannot open a
    /// segment a black-box renderer may enter. Forcing the encoder's next
    /// output to an IDR makes segment 0 start on a decodable picture while
    /// keeping the requested position exact.
    pub fn force_intra_frame(&mut self) {
        self.encoder.force_intra_frame();
    }

    /// Encode a single RGBA frame and return the encoded H.264 access unit.
    pub fn encode(&mut self, rgba: &[u8]) -> Result<Option<EncodedFrame>> {
        let expected = (self.width * self.height * 4) as usize;
        if rgba.len() < expected {
            anyhow::bail!(
                "RGBA buffer too small: expected {expected}, got {}",
                rgba.len()
            );
        }

        let rgba_source = RgbaSliceU8::new(rgba, (self.width as usize, self.height as usize));
        self.yuv_buffer.read_rgba8(rgba_source);

        let encoded = self
            .encoder
            .encode(&self.yuv_buffer)
            .context("H.264 encode failed")?;

        let frame_type = encoded.frame_type();
        let is_keyframe = matches!(
            frame_type,
            openh264::encoder::FrameType::IDR | openh264::encoder::FrameType::I
        );

        let data = encoded.to_vec();

        if data.is_empty() {
            Ok(None)
        } else {
            Ok(Some(EncodedFrame { data, is_keyframe }))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const W: usize = 160;
    const H: usize = 90;

    fn gradient(i: u32) -> Vec<u8> {
        let mut rgba = vec![0u8; W * H * 4];
        for y in 0..H {
            for x in 0..W {
                let o = (y * W + x) * 4;
                rgba[o] = ((x as u32 + i) % 256) as u8;
                rgba[o + 1] = (y as u32 % 256) as u8;
                rgba[o + 2] = ((i * 3) % 256) as u8;
                rgba[o + 3] = 255;
            }
        }
        rgba
    }

    /// A renderer joining a growing stream can only start decoding at a
    /// keyframe, so the gap between them bounds how fast it can pick up a
    /// change. Requirement 5 puts that at one second.
    #[test]
    fn idr_cadence_is_at_most_one_second() {
        let fps = 30;
        let mut encoder = H264Encoder::new(W as u32, H as u32, fps).unwrap();

        let mut produced = 0u32;
        let mut last_keyframe: Option<u32> = None;
        let mut max_gap = 0u32;
        let mut keyframes = 0u32;

        for i in 0..(fps * 4) {
            let Some(frame) = encoder.encode(&gradient(i)).unwrap() else {
                continue;
            };
            if frame.is_keyframe {
                keyframes += 1;
                if let Some(previous) = last_keyframe {
                    max_gap = max_gap.max(produced - previous);
                }
                last_keyframe = Some(produced);
            }
            produced += 1;
        }

        assert!(
            produced >= fps * 4 - 2,
            "encoder dropped most frames: only {produced} produced"
        );
        assert!(
            keyframes >= 3,
            "expected a keyframe about every second, got {keyframes} in {produced} frames"
        );
        assert!(
            max_gap <= fps,
            "largest gap between keyframes was {max_gap} frames (> {fps} = 1s):              a renderer joining the stream would wait longer than requirement 5 allows"
        );
    }

    /// The frames still have to be decodable — a tight GOP is worthless if it
    /// produces garbage.
    #[test]
    fn a_tight_gop_still_produces_decodable_output() {
        let mut encoder = H264Encoder::new(W as u32, H as u32, 30).unwrap();
        let mut bytes = 0usize;
        let mut frames = 0usize;
        for i in 0..60 {
            if let Some(frame) = encoder.encode(&gradient(i)).unwrap() {
                bytes += frame.data.len();
                frames += 1;
            }
        }
        assert!(frames > 0, "no frames encoded");
        assert!(bytes > 0, "no bytes produced");
        // Annex-B start code 00 00 00 01 or 00 00 01 must appear.
        let mut encoder2 = H264Encoder::new(W as u32, H as u32, 30).unwrap();
        let first = encoder2.encode(&gradient(0)).unwrap().unwrap();
        let has_start_code = first.data.windows(4).any(|w| w == [0, 0, 0, 1])
            || first.data.windows(3).any(|w| w == [0, 0, 1]);
        assert!(has_start_code, "encoded bytes are not Annex-B framed");
    }
}
