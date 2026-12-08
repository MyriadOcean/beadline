//! One-shot video export with the lyric layer burned in.
//!
//! The cast path produces a *live* HLS stream: pacing, segment cuts, style
//! rewinds. An export needs none of that — it runs the same decode → render →
//! composite → encode chain as fast as the device allows and writes one file.
//! The picture is therefore produced by the same code the TV sees
//! (`LyricRenderer` + `over_straight`), which is what makes an exported video
//! match what the app draws instead of being a second implementation of it.

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use anyhow::{bail, Context, Result};

use beadline_capture::renderer::{LyricRenderer, RenderConfig, StyleConfig};
use beadline_lyrics::model::LyricsDocument;
use beadline_mux::mp4::Codec;
use beadline_mux::mp4_writer::{AudioSpec, Mp4Writer, VideoSpec};

use crate::composite;
use crate::decode::{Frame, VideoDecoder};
use crate::encode::{FrameEncoder, HwOptions, HwPreference};
use crate::pipeline::{load_source, AudioKind, LoadedSource};
use crate::scale;
use crate::yuvconv::yuv420_to_rgba;

/// What to export. Everything is validated in [`Exporter::open`] before a
/// single frame is produced.
pub struct ExportRequest {
    /// Local H.264/AV1 source.
    pub source: String,
    pub doc: LyricsDocument,
    pub font_data: Vec<u8>,
    pub style: StyleConfig,
    pub enable_progress: bool,
    /// `display = source_pts + offset`.
    pub video_offset_ms: i64,
    /// Local AAC/FLAC file to use instead of the source's own audio.
    pub accompaniment: Option<String>,
    /// The accompaniment's own alignment, `song = file + offset`, ms.
    pub audio_offset_ms: i64,
    /// The lyric source's own alignment (positive = lyrics delayed), ms.
    pub lyric_offset_ms: i64,
    /// Encoder choice: 0 = auto (hardware, falling back), 1 = software,
    /// 2 = hardware or fail. Decode stays auto — the setting is about what
    /// produces the output file.
    pub hw_encode: u8,
    pub out_path: PathBuf,
    /// Output height; `None` keeps the source height.
    pub height: Option<u32>,
    pub bitrate_bps: u32,
    /// Song/display time the clip starts at.
    pub start_ms: i64,
    /// Clip length; `None` runs to the end of the source.
    pub duration_ms: Option<i64>,
}

pub struct ExportStats {
    pub frames: u64,
    /// The caller asked to stop; the file is incomplete and should be deleted.
    pub cancelled: bool,
}

pub struct Exporter {
    out_w: u32,
    out_h: u32,
    source_w: u32,
    source_h: u32,
    offset_us: i64,
    start_display_us: i64,
    stop_display_us: Option<i64>,
    total: u64,
    next_sample: usize,
    last_sample: usize,
    loaded: LoadedSource,
    decoder: VideoDecoder,
    encoder: FrameEncoder,
    renderer: LyricRenderer,
    doc: LyricsDocument,
    lyric_offset_us: i64,
    enable_progress: bool,
    writer: Mp4Writer,
    /// Decode order → display order pairing, as the pipeline does it.
    pending_pts: Vec<i64>,
    rgba: Vec<u8>,
    scaled: Vec<u8>,
    audio_next: usize,
}

impl Exporter {
    pub fn open(req: ExportRequest) -> Result<Self> {
        let offset_us = req.video_offset_ms.saturating_mul(1000);
        let start_display_us = req.start_ms.max(0).saturating_mul(1000);
        let loaded = load_source(
            &req.source,
            req.video_offset_ms,
            req.accompaniment.as_deref(),
            req.audio_offset_ms,
            start_display_us,
            format!("export start {}ms", req.start_ms),
        )
        .context("open the export source")?;

        let (out_w, out_h) = scale::fit_height(loaded.width, loaded.height, req.height);
        if out_w != loaded.width || out_h != loaded.height {
            tracing::info!(
                from = ?(loaded.width, loaded.height),
                to = ?(out_w, out_h),
                "export scales the picture"
            );
        }

        let audio = audio_spec(loaded.audio.as_ref())?;
        let writer = Mp4Writer::create(
            &req.out_path,
            VideoSpec {
                width: out_w,
                height: out_h,
                fps: loaded.fps,
                bitrate_bps: req.bitrate_bps,
            },
            audio,
        )
        .with_context(|| format!("create {}", req.out_path.display()))?;

        let decoder = VideoDecoder::open(
            &loaded.codec,
            HwOptions::AUTO.decode,
            loaded.width,
            loaded.height,
            loaded.fps,
            &loaded.header,
        )
        .context("open the export decoder")?;
        let encoder = FrameEncoder::with_bitrate(
            out_w,
            out_h,
            loaded.fps,
            HwPreference::from_code(req.hw_encode),
            req.bitrate_bps,
        )
        .context("open the export encoder")?;
        let renderer = LyricRenderer::new(RenderConfig {
            width: out_w,
            height: out_h,
            font_data: req.font_data,
            font_size: ((out_h as f32) / 480.0 * 28.0).clamp(24.0, 96.0),
            vertical_padding: 16.0,
            horizontal_padding: 24.0,
            style: req.style,
        })
        .context("create the export lyric renderer")?;

        // Frames from the requested start to the end (or the clip's end).
        let stop_display_us = req
            .duration_ms
            .filter(|d| *d > 0)
            .map(|d| start_display_us + d.saturating_mul(1000));
        let last_sample = loaded.sample_count;
        let total = loaded
            .pts_us
            .iter()
            .skip(loaded.decode_base)
            .take(last_sample.saturating_sub(loaded.decode_base))
            .filter(|p| {
                let display = *p + offset_us;
                display >= start_display_us && stop_display_us.is_none_or(|s| display <= s)
            })
            .count() as u64;
        if total == 0 {
            bail!("the export range contains no frames");
        }

        Ok(Self {
            out_w,
            out_h,
            source_w: loaded.width,
            source_h: loaded.height,
            offset_us,
            start_display_us,
            stop_display_us,
            total,
            next_sample: loaded.decode_base,
            last_sample,
            audio_next: loaded.audio.as_ref().map_or(0, |a| a.next),
            loaded,
            decoder,
            encoder,
            renderer,
            doc: req.doc,
            lyric_offset_us: req.lyric_offset_ms.saturating_mul(1000),
            enable_progress: req.enable_progress,
            writer,
            pending_pts: Vec::new(),
            rgba: Vec::new(),
            scaled: Vec::new(),
        })
    }

    pub fn total_frames(&self) -> u64 {
        self.total
    }

    /// Which decode/encode backends actually opened (after any `Auto`
    /// fallback). The export preflight uses these to refuse a software 4K
    /// transcode, which would otherwise run for hours (and look like a crash).
    pub fn backends(&self) -> (&'static str, &'static str) {
        (self.decoder.backend(), self.encoder.backend())
    }

    pub fn source_size(&self) -> (u32, u32) {
        (self.source_w, self.source_h)
    }

    pub fn output_size(&self) -> (u32, u32) {
        (self.out_w, self.out_h)
    }

    /// Produce the file. `progress` is advanced once per published picture;
    /// `cancel` stops between frames and leaves a partial file behind (the
    /// caller deletes it).
    pub fn run(self, progress: &AtomicU64, cancel: &AtomicBool) -> Result<ExportStats> {
        let pause = AtomicBool::new(false);
        self.run_with_pause(progress, cancel, &pause)
    }

    /// Same as [`Self::run`], but freezes between frames while `pause` is set.
    ///
    /// The look-ahead scheduler pauses a background render whenever the live
    /// cast's lead buffer drops, so the two never compete for the CPU past real
    /// time.
    pub fn run_with_pause(
        mut self,
        progress: &AtomicU64,
        cancel: &AtomicBool,
        pause: &AtomicBool,
    ) -> Result<ExportStats> {
        let mut frames = 0u64;
        let mut cancelled = false;
        while self.next_sample < self.last_sample {
            while pause.load(Ordering::Relaxed) {
                if cancel.load(Ordering::Relaxed) {
                    cancelled = true;
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            if cancelled {
                break;
            }
            if cancel.load(Ordering::Relaxed) {
                cancelled = true;
                break;
            }
            let i = self.next_sample;
            self.next_sample += 1;
            let au = self
                .loaded
                .mp4
                .read_sample(self.loaded.video_track, i)
                .map_err(|e| anyhow::anyhow!("read sample {i}: {e}"))?;
            self.pending_pts.push(self.loaded.pts_us[i]);
            let Some(frame) = self.decoder.decode(&au).context("decode")? else {
                continue;
            };
            let Some(display) = self.next_display() else {
                self.decoder.recycle(frame);
                continue;
            };
            if display < self.start_display_us {
                // Decode-ahead from the entry point before the requested start.
                self.decoder.recycle(frame);
                continue;
            }
            if let Some(stop) = self.stop_display_us {
                if display > stop {
                    self.decoder.recycle(frame);
                    break;
                }
            }

            self.write_audio_up_to(display)?;
            self.publish(frame, display)?;
            frames += 1;
            progress.store(frames, Ordering::Relaxed);
        }

        if !cancelled {
            self.write_audio_up_to(self.stop_display_us.unwrap_or(i64::MAX))?;
            let tail = self.encoder.flush().context("flush the encoder")?;
            for au in tail {
                self.writer
                    .write_video(&au.data, au.pts_us, au.pts_us, au.is_keyframe)?;
            }
            let writer = self.writer;
            writer.finish().context("finish the MP4")?;
        }
        Ok(ExportStats { frames, cancelled })
    }

    /// Presentation time of the picture the decoder just released, in display
    /// time. Display-order pairing: the released picture is the pending frame
    /// with the smallest pts.
    fn next_display(&mut self) -> Option<i64> {
        if self.pending_pts.is_empty() {
            return None;
        }
        let (idx, pts) = self
            .pending_pts
            .iter()
            .enumerate()
            .min_by_key(|(_, p)| **p)
            .map(|(i, p)| (i, *p))?;
        self.pending_pts.remove(idx);
        Some(pts + self.offset_us)
    }

    fn publish(&mut self, frame: Frame, display_us: i64) -> Result<()> {
        let pts_out = display_us - self.start_display_us;
        // Full-frame RGBA: export does not need the cast path's band-limited
        // YUV round-trip, and a straight copy keeps the composite exact.
        // The hardware decoder returns YUV planes in `frame.yuv` and leaves
        // `frame.rgba` empty. The conversion writes *into* the output slice,
        // so it must be sized first — passing the just-cleared Vec wrote
        // nothing, and `scale_rgba` then aborted on a 0-byte source buffer
        // (the 4K export crash).
        self.rgba.clear();
        let (frame_w, frame_h) = (frame.width, frame.height);
        if let Some(yuv) = frame.yuv.as_ref() {
            self.rgba
                .resize(frame_w as usize * frame_h as usize * 4, 0);
            yuv420_to_rgba(
                &yuv.y,
                &yuv.chroma_view(),
                yuv.y_stride,
                frame_w as usize,
                frame_h as usize,
                &mut self.rgba,
            );
        } else {
            self.rgba.extend_from_slice(&frame.rgba);
        }
        let expected = frame_w as usize * frame_h as usize * 4;
        if self.rgba.len() != expected {
            self.decoder.recycle(frame);
            bail!(
                "decoder returned {} bytes for a {frame_w}x{frame_h} frame \
                 (expected {expected}); refusing to scale a malformed picture",
                self.rgba.len()
            );
        }
        self.decoder.recycle(frame);

        let scaled = (self.out_w, self.out_h) != (frame_w, frame_h);
        if scaled {
            scale::scale_rgba(
                &self.rgba,
                frame_w,
                frame_h,
                &mut self.scaled,
                self.out_w,
                self.out_h,
            );
        }
        // The app draws the widgets at `song − lyric_offset`.
        let position_ms = (display_us - self.lyric_offset_us) / 1000;
        let renderer = &self.renderer;
        let doc = &self.doc;
        let enable = self.enable_progress;
        let out_w = self.out_w as usize;
        let target: &mut Vec<u8> = if scaled {
            &mut self.scaled
        } else {
            &mut self.rgba
        };
        renderer
            .with_layer(doc, position_ms, enable, |lyrics, rows| {
                composite::over_straight_banded(target, lyrics, out_w, rows);
            })
            .context("render the lyric layer")?;
        let aus = self
            .encoder
            .encode(target, pts_out)
            .context("encode the frame")?;
        for au in aus {
            self.writer
                .write_video(&au.data, au.pts_us, au.pts_us, au.is_keyframe)?;
        }
        Ok(())
    }

    fn write_audio_up_to(&mut self, display_us: i64) -> Result<()> {
        let Some(audio) = self.loaded.audio.as_mut() else {
            return Ok(());
        };
        while self.audio_next < audio.dts().len()
            && audio.dts()[self.audio_next] + audio.offset_us <= display_us
        {
            let j = self.audio_next;
            self.audio_next += 1;
            let raw = audio.read_au(j)?;
            let pts = audio.dts()[j] + audio.offset_us - self.start_display_us;
            self.writer.write_audio(&raw, pts)?;
        }
        Ok(())
    }
}

/// The MP4 audio track's config, from the AAC source or a transcoded FLAC.
fn audio_spec(audio: Option<&crate::pipeline::AudioSource>) -> Result<Option<AudioSpec>> {
    let Some(audio) = audio else {
        return Ok(None);
    };
    match &audio.kind {
        AudioKind::Mp4(mp4) => match &mp4.tracks[audio.track.index].codec {
            Codec::Aac {
                audio_specific_config,
                sample_rate,
                channels,
            } => Ok(Some(AudioSpec {
                audio_specific_config: audio_specific_config.clone(),
                sample_rate: *sample_rate,
                channels: *channels,
            })),
            other => bail!(
                "the export's audio track is {}, and MP4 export only carries AAC",
                other.describe()
            ),
        },
        AudioKind::Flac(_) => {
            // FLAC accompaniment is transcoded to AAC-LC; describe that stream.
            let p = audio.params();
            Ok(Some(AudioSpec {
                audio_specific_config: aac_lc_asc(p.sample_rate, p.channels)?,
                sample_rate: p.sample_rate,
                channels: p.channels,
            }))
        }
    }
}

/// AAC-LC `AudioSpecificConfig` for a rate/channel pair (2 bytes).
fn aac_lc_asc(sample_rate: u32, channels: u16) -> Result<Vec<u8>> {
    const RATES: [u32; 13] = [
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
    ];
    let index = RATES
        .iter()
        .position(|r| *r == sample_rate)
        .ok_or_else(|| anyhow::anyhow!("unsupported AAC sample rate {sample_rate}"))?;
    let mut v = vec![0u8; 2];
    v[0] = (2 << 3) | ((index as u8) >> 1); // object type 2 (AAC-LC), rate high bits
    v[1] = (((index as u8) & 1) << 7) | ((channels.min(15) as u8) << 3);
    Ok(v)
}
