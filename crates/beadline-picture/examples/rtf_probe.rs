//! **Diagnostic only — not a deliverable.**
//!
//! The requirement-5 device-survey instrument: race the picture pipeline to
//! the end of a source on the *actual* target CPU and report the real-time
//! factor, N times, so headroom (and thermal slope across passes) can be
//! judged before any tuning is considered. It is verification tooling in the
//! same family as the `ffmpeg`-dependent test harness — a KTV room gets the
//! library, not this binary — and it must never be described as meeting any
//! of the five requirements; it claims none. It produces nothing a renderer
//! ever sees and changes no shipped code path.
//!
//! Unpaced on purpose (`PicturePipeline::run`, not `run_paced`): a paced
//! loop sleeps once it is ahead of the lead, which would report the *lead*
//! as the ratio. What matters for reliability is capability — how fast one
//! second of content can be produced when catching up from a hitch — so this
//! races and measures. Repeats are separate passes with fresh output
//! directories: pass 1 vs pass 3 shows thermal decay on a phone.
//!
//! Usage (paths are whatever the target can read — on Android, push them
//! under `/data/local/tmp` first):
//!
//! ```text
//! rtf_probe --source src.mp4 --font font.ttf --lyrics song.blrc \
//!           --out out/ [--passes 3] [--stage-split]
//! ```
//!
//! `--stage-split` attributes the wall time to the per-frame stages exactly
//! the way `PicturePipeline::emit_frame` sequences them — demux read,
//! decode, lyric render, composite, encode — each with its ms/frame, share
//! of the compute, and *exclusive* RTF (what the whole pipeline's RTF would
//! be if that stage were the only cost), against a full `run()` wall for
//! the residual (mux, segment writes, loop overhead). Decision input for
//! requirement-5 tuning; still diagnostic, still claims nothing.
//!
//! No `ffmpeg` on the target: everything here is the shipped Rust path.

use std::path::{Path, PathBuf};
use std::time::Instant;

use beadline_capture::renderer::{LyricRenderer, RenderConfig};
use beadline_mux::mp4::{Codec, Mp4};
use beadline_picture::decode::VideoDecoder;
use beadline_picture::encode::{FrameEncoder, HwOptions};
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};
use std::sync::{Arc, Mutex};

fn usage() -> ! {
    eprintln!(
        "usage: rtf_probe --source <file> --font <ttf> --lyrics <blrc> --out <dir> \
         [--output-height N] [--passes N] [--stage-split] [--hw | --hw-require]"
    );
    std::process::exit(2);
}

fn main() {
    // Diagnostic label up front: whoever runs this must not mistake it for
    // the feature (gate rule: quarantine diagnostics).
    println!("rtf_probe — DIAGNOSTIC ONLY, not a deliverable; claims none of requirements 1-5");

    let mut source: Option<PathBuf> = None;
    let mut font: Option<PathBuf> = None;
    let mut lyrics: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let mut passes: usize = 3;
    let mut output_height: Option<u32> = None;
    let mut stage_split_flag = false;
    let mut survey_flag = false;
    // Which backends this run measures. Software (the default) measures the
    // path that shipped; `--hw` *prefers* hardware with software fallback
    // (what a device would actually run); `--hw-require` must fail loudly
    // instead — a probe that fell back and kept quiet would measure the
    // wrong codec while claiming the right one.
    let mut hw = HwOptions::OFF;

    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        let mut val = |name: &str| {
            args.next().unwrap_or_else(|| {
                eprintln!("{name} needs a value");
                usage();
            })
        };
        match a.as_str() {
            "--source" => source = Some(val("--source").into()),
            "--font" => font = Some(val("--font").into()),
            "--lyrics" => lyrics = Some(val("--lyrics").into()),
            "--out" => out = Some(val("--out").into()),
            "--passes" => {
                passes = val("--passes").parse().unwrap_or_else(|e| {
                    eprintln!("--passes must be a number: {e}");
                    usage();
                })
            }
            "--output-height" => {
                output_height = Some(val("--output-height").parse().unwrap_or_else(|e| {
                    eprintln!("--output-height must be a number: {e}");
                    usage();
                }))
            }
            "--stage-split" => stage_split_flag = true,
            "--hw" => hw = HwOptions::AUTO,
            "--hw-require" => hw = HwOptions::REQUIRE,
            // Cross-check of the survey harness itself from a shell process
            // (the in-app receiver run remains authoritative — see
            // `hw_survey`'s module docs on the ART/binder thread pool).
            "--survey" => survey_flag = true,
            "-h" | "--help" => usage(),
            other => {
                eprintln!("unknown argument: {other}");
                usage();
            }
        }
    }
    let (source, font, lyrics, out) = (source, font, lyrics, out);
    let (Some(source), Some(font), Some(lyrics), Some(out)) = (source, font, lyrics, out) else {
        usage();
    };

    let font_data = std::fs::read(&font).unwrap_or_else(|e| {
        eprintln!("read font {}: {e}", font.display());
        std::process::exit(1);
    });
    let lyrics_text = std::fs::read_to_string(&lyrics).unwrap_or_else(|e| {
        eprintln!("read lyrics {}: {e}", lyrics.display());
        std::process::exit(1);
    });
    // Parsed per pass: `LyricsDocument` is not `Clone`, and parsing is
    // trivial next to a pass's decode/encode work.

    // Context for the number: an RTF without the CPU it was measured on is
    // the thing this instrument exists to stop us from writing down.
    let cores = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(0);
    println!(
        "env: arch={} os={} release={} cores={cores}",
        std::env::consts::ARCH,
        std::env::consts::OS,
        cfg!(not(debug_assertions)),
    );
    if let Ok(cpuinfo) = std::fs::read_to_string("/proc/cpuinfo") {
        for key in ["model name", "Hardware", "Processor"] {
            if let Some(line) = cpuinfo.lines().find(|l| l.starts_with(key)) {
                println!("cpu: {}", line.trim());
                break;
            }
        }
    }
    println!(
        "source={} segment_target=1.0s lead={LEAD_SECONDS}s margin={STYLE_REWIND_MARGIN_SECONDS}s \
         hw={hw:?} output_height={output_height:?} (lead/margin unused by the unpaced race; \
         printed for provenance)",
        source.display()
    );

    if survey_flag {
        // Diagnostic cross-check: the same survey code the in-app receiver
        // runs, executed from this shell process — expected to be crippled
        // (no ART binder thread pool; `hw_survey`'s docs), which is exactly
        // what makes it a useful control for in-app vs shell behaviour.
        #[cfg(target_os = "android")]
        {
            let report = beadline_picture::hw_survey::run_survey(
                source.to_str().expect("utf8 source path"),
                30,
                true,
            );
            print!("{report}");
        }
        #[cfg(not(target_os = "android"))]
        eprintln!("--survey drives MediaCodec and exists only on Android");
        return;
    }

    if stage_split_flag {
        stage_split(&source, &font_data, &lyrics_text, &out, hw, output_height);
        return;
    }

    let mut rtfs: Vec<f64> = Vec::with_capacity(passes);
    for pass in 1..=passes {
        let out_dir = out.join(format!("pass{pass}"));
        let _ = std::fs::remove_dir_all(&out_dir);
        std::fs::create_dir_all(&out_dir).unwrap_or_else(|e| {
            eprintln!("create {}: {e}", out_dir.display());
            std::process::exit(1);
        });

        let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
        let doc =
            beadline_lyrics::parse_lyrics_with_format(&lyrics_text, "blrc").unwrap_or_else(|e| {
                eprintln!("parse lyrics: {e:#}");
                std::process::exit(1);
            });
        let mut pipeline = PicturePipeline::open(
            source.to_str().expect("utf8 source path"),
            doc,
            Options {
                font_data: font_data.clone(),
                video_offset_ms: 0,
                start_at_ms: 0,
                out_dir: out_dir.clone(),
                segment_target_s: 1.0,
                lead_seconds: LEAD_SECONDS,
                style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
                hw,
                overlap: true,
                accompaniment: None,
                audio_offset_ms: 0,
                lyric_offset_ms: 0,
                output_height,
            },
            live,
        )
        .unwrap_or_else(|e| {
            eprintln!("pass {pass}: open pipeline: {e:#}");
            std::process::exit(1);
        });

        let stats = pipeline.run().unwrap_or_else(|e| {
            eprintln!("pass {pass}: run: {e:#}");
            std::process::exit(1);
        });
        println!(
            "pass {pass}: {} frames, {} segments, {:.3}s media in {:.3}s wall → RTF {:.2}x",
            stats.frames, stats.segments, stats.media_seconds, stats.wall_seconds, stats.rtf
        );
        rtfs.push(stats.rtf);
    }

    let mut sorted = rtfs.clone();
    sorted.sort_by(|a, b| a.partial_cmp(b).expect("finite rtfs"));
    let median = sorted[sorted.len() / 2];
    println!(
        "summary over {passes} passes: first {:.2}x, median {median:.2}x, best {:.2}x",
        rtfs.first().copied().unwrap_or(0.0),
        sorted.last().copied().unwrap_or(0.0),
    );
    if sorted.first().copied().unwrap_or(0.0) < 1.0 {
        // Loud, because this is the number requirement 5 turns on.
        println!("WARNING: slowest pass below 1.0x — requirement 5 not met on this target");
        std::process::exit(1);
    }
}

/// Per-frame stage totals, seconds.
#[derive(Default)]
struct Stages {
    read: f64,
    decode: f64,
    render: f64,
    composite: f64,
    encode: f64,
}

/// One frame's render → composite → encode, each timed exactly where
/// `PicturePipeline::emit_frame` performs it. Returns the frame so the
/// caller can recycle it, keeping the decoder's buffer warm the way the
/// shipped loop does.
///
/// `enc_pts_us` is the picture's own presentation time passed through to
/// the encode seam — irrelevant to the timing itself, but it is the value
/// the shipped loop passes, so the seam is exercised the same way here.
/// `scratch` is the pipeline's `band_rgba` twin: the banded YUV path's
/// convert/composite buffer (callers keep one across frames).
fn timed_frame(
    renderer: &LyricRenderer,
    encoder: &mut FrameEncoder,
    doc: &beadline_lyrics::model::LyricsDocument,
    pos_ms: i64,
    enable_progress: bool,
    mut frame: beadline_picture::decode::Frame,
    stages: &mut Stages,
    enc_pts_us: i64,
    scratch: &mut Vec<u8>,
) -> anyhow::Result<beadline_picture::decode::Frame> {
    // The shipped hot path: draw into the renderer's reused buffer,
    // composite inside the `with_layer` closure (zero copies). The split
    // between the two stages is taken at closure entry — everything before
    // it is render, the closure's own span is composite. Hardware-decoded
    // frames arrive as planes: convert the band (±1 row for the 4:2:0
    // cell edges), blend the exact dirty rows, write the band back — the
    // same recipe `emit_frame` runs.
    let t0 = Instant::now();
    let width = frame.width as usize;
    let height = frame.height as usize;
    if frame.yuv.is_some() && scratch.len() != width * height * 4 {
        scratch.resize(width * height * 4, 0);
    }
    let composite_secs = renderer.with_layer(doc, pos_ms, enable_progress, |lyrics, rows| {
        let t1 = Instant::now();
        if let Some(yuv) = frame.yuv.as_mut() {
            let padded: Vec<(u32, u32)> = rows
                .iter()
                .map(|&(y0, y1)| (y0.saturating_sub(1), (y1 + 1).min(height as u32)))
                .collect();
            beadline_picture::yuvconv::yuv420_to_rgba_rows(yuv, scratch, &padded);
            beadline_picture::composite::over_straight_banded(scratch, lyrics, width, rows);
            beadline_picture::yuvconv::rgba_to_yuv_rows(scratch, yuv, &padded);
        } else {
            beadline_picture::composite::over_straight_banded(&mut frame.rgba, lyrics, width, rows);
        }
        t1.elapsed().as_secs_f64()
    })?;
    stages.render += t0.elapsed().as_secs_f64() - composite_secs;
    stages.composite += composite_secs;

    let t = Instant::now();
    if let Some(yuv) = frame.yuv.as_ref() {
        if encoder.takes_yuv() {
            let _ = encoder.encode_yuv(yuv, enc_pts_us)?;
        } else {
            beadline_picture::yuvconv::yuv420_to_rgba(
                &yuv.y,
                &yuv.chroma_view(),
                yuv.y_stride,
                width,
                height,
                scratch,
            );
            let _ = encoder.encode(scratch, enc_pts_us)?;
        }
    } else {
        let _ = encoder.encode(&frame.rgba, enc_pts_us)?;
    }
    stages.encode += t.elapsed().as_secs_f64();
    Ok(frame)
}

fn stage_split(
    source: &Path,
    font_data: &[u8],
    lyrics_text: &str,
    out: &Path,
    hw: HwOptions,
    output_height: Option<u32>,
) {
    let path = source.to_str().expect("utf8 source path");
    let mp4 = Mp4::open(path).unwrap_or_else(|e| {
        eprintln!("open {path}: {e}");
        std::process::exit(1);
    });
    let video_track = mp4.video_track().unwrap_or_else(|| {
        eprintln!("no video track in {path}");
        std::process::exit(1);
    });
    let codec =
        match mp4.video_codec() {
            Some(c @ (Codec::H264 { .. } | Codec::Av1 { .. })) => c.clone(),
            other => {
                // Same rule as `PicturePipeline::open`: refused for the codec and
                // no other reason, and the message keeps "H.264" + its name.
                eprintln!(
                "video track is encoded with {}, which cannot be composited; only H.264/AVC and \
                 AV1 sources can be decoded, composited with the lyric layer and re-encoded for \
                 the TV, so this file cannot be cast",
                other.map(|c| c.describe()).unwrap_or_else(|| "nothing".into())
            );
                std::process::exit(1);
            }
        };
    let header = mp4.video_header().expect("gated codec carries a header");
    let (w, h, fps, pts_us) = {
        let t = &mp4.tracks[video_track];
        let fps = if t.fps > 1.0 && t.fps < 240.0 {
            t.fps.round() as u32
        } else {
            30
        };
        let pts: Vec<i64> = t
            .samples
            .iter()
            .map(|s| s.pts_us(t.timescale, t.pts_shift))
            .collect();
        (t.width, t.height, fps, pts)
    };
    let sample_count = pts_us.len();
    let media_s = (pts_us.last().copied().unwrap_or(0) - pts_us.first().copied().unwrap_or(0))
        as f64
        / 1_000_000.0
        + 1.0 / fps as f64;

    let doc = beadline_lyrics::parse_lyrics_with_format(lyrics_text, "blrc").unwrap_or_else(|e| {
        eprintln!("parse lyrics: {e:#}");
        std::process::exit(1);
    });
    let live = LiveStyle::default();
    let renderer = LyricRenderer::new(RenderConfig {
        width: w,
        height: h,
        font_data: font_data.to_vec(),
        font_size: (h as f32 / 480.0 * 28.0).clamp(24.0, 96.0),
        vertical_padding: 16.0,
        horizontal_padding: 24.0,
        style: live.style.clone(),
    })
    .unwrap_or_else(|e| {
        eprintln!("renderer: {e:#}");
        std::process::exit(1);
    });
    // Through the seams, so this split measures the *same* backends the
    // shipped pipeline would choose for this `hw` (construction-time
    // selection — `Require` exits here rather than measuring software).
    let mut decoder =
        VideoDecoder::open(&codec, hw.decode, w, h, fps, &header).unwrap_or_else(|e| {
            eprintln!("decoder: {e:#}");
            std::process::exit(1);
        });
    let mut encoder = FrameEncoder::new(w, h, fps, hw.encode).unwrap_or_else(|e| {
        eprintln!("encoder: {e:#}");
        std::process::exit(1);
    });
    let dec_backend = match &decoder {
        VideoDecoder::H264(_) => "software (openh264)",
        VideoDecoder::Av1(_) => "software (rav1d)",
        #[cfg(target_os = "android")]
        VideoDecoder::Hw(_) => "hardware (MediaCodec)",
    };
    println!(
        "backends: decode={dec_backend}, encode={}",
        encoder.backend()
    );

    // Full shipped path first: its wall is the denominator for the residual
    // the stage loop cannot see (mux, segment file writes, loop overhead).
    let full_out = out.join("stage_full");
    let _ = std::fs::remove_dir_all(&full_out);
    std::fs::create_dir_all(&full_out).unwrap_or_else(|e| {
        eprintln!("create {}: {e}", full_out.display());
        std::process::exit(1);
    });
    let doc_full =
        beadline_lyrics::parse_lyrics_with_format(lyrics_text, "blrc").unwrap_or_else(|e| {
            eprintln!("parse lyrics: {e:#}");
            std::process::exit(1);
        });
    let mut pipeline = PicturePipeline::open(
        path,
        doc_full,
        Options {
            font_data: font_data.to_vec(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: full_out,
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw,
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            output_height,
        },
        Arc::new(Mutex::new(LiveStyle::default())),
    )
    .unwrap_or_else(|e| {
        eprintln!("open pipeline: {e:#}");
        std::process::exit(1);
    });
    let full = pipeline.run().unwrap_or_else(|e| {
        eprintln!("run: {e:#}");
        std::process::exit(1);
    });

    // The instrumented loop: same order as `step`/`emit_frame`, without the
    // mux/segment half so each compute stage stands alone.
    let mut stages = Stages::default();
    let mut frames_out = 0u64;
    let mut scratch = Vec::new();
    for i in 0..sample_count {
        let t = Instant::now();
        let au = mp4.read_sample(video_track, i).unwrap_or_else(|e| {
            eprintln!("read sample {i}: {e}");
            std::process::exit(1);
        });
        stages.read += t.elapsed().as_secs_f64();

        let t = Instant::now();
        let frame = decoder.decode(&au).unwrap_or_else(|e| {
            eprintln!("decode sample {i}: {e:#}");
            std::process::exit(1);
        });
        stages.decode += t.elapsed().as_secs_f64();
        let Some(frame) = frame else { continue };

        let pos_ms = pts_us[i] / 1000;
        let frame = timed_frame(
            &renderer,
            &mut encoder,
            &doc,
            pos_ms,
            live.enable_progress,
            frame,
            &mut stages,
            pts_us[i],
            &mut scratch,
        )
        .unwrap_or_else(|e| {
            eprintln!("frame {i}: {e:#}");
            std::process::exit(1);
        });
        decoder.recycle(frame);
        frames_out += 1;
    }
    let t = Instant::now();
    let drained = decoder.drain().unwrap_or_else(|e| {
        eprintln!("drain: {e:#}");
        std::process::exit(1);
    });
    stages.decode += t.elapsed().as_secs_f64();
    let last_pos = pts_us.last().copied().unwrap_or(0) / 1000;
    let last_pos_us = pts_us.last().copied().unwrap_or(0);
    for (k, frame) in drained.into_iter().enumerate() {
        let pos_ms = last_pos + (k as i64 + 1) * 1000 / fps.max(1) as i64;
        let frame = timed_frame(
            &renderer,
            &mut encoder,
            &doc,
            pos_ms,
            live.enable_progress,
            frame,
            &mut stages,
            last_pos_us + (k as i64 + 1) * 1_000_000 / fps.max(1) as i64,
            &mut scratch,
        )
        .unwrap_or_else(|e| {
            eprintln!("drain frame {k}: {e:#}");
            std::process::exit(1);
        });
        decoder.recycle(frame);
        frames_out += 1;
    }

    // The encoder's own tail (hardware pipeline delay) leaves only at
    // end-of-stream — the same flush `PicturePipeline::finish` performs,
    // timed into the encode stage so this split is not flattered.
    let t = Instant::now();
    let tail = encoder.flush().unwrap_or_else(|e| {
        eprintln!("encoder flush: {e:#}");
        std::process::exit(1);
    });
    stages.encode += t.elapsed().as_secs_f64();
    frames_out += tail.len() as u64;

    let stage_sum = stages.read + stages.decode + stages.render + stages.composite + stages.encode;
    let residual = full.wall_seconds - stage_sum;
    println!(
        "stage split: {frames_out} frames, {media_s:.3}s media, {w}x{h} @ {fps}fps, codec {}",
        codec.describe()
    );
    println!(
        "  full run(): {:.3}s wall → RTF {:.2}x (segmented output)",
        full.wall_seconds, full.rtf
    );
    let row = |name: &str, secs: f64| {
        let share = secs / stage_sum * 100.0;
        println!(
            "  {name:<10} total {secs:6.3}s   {:5.2} ms/frame   {share:5.1}% of stages   \
             excl-RTF {:5.2}x",
            secs * 1000.0 / frames_out.max(1) as f64,
            media_s / secs.max(1e-9)
        );
    };
    row("demux", stages.read);
    row("decode", stages.decode);
    row("render", stages.render);
    row("composite", stages.composite);
    row("encode", stages.encode);
    println!(
        "  stage sum {stage_sum:.3}s ({:.1}% of full wall); residual mux+segment+loop = \
         {residual:.3}s ({:.1}%)",
        stage_sum / full.wall_seconds * 100.0,
        residual / full.wall_seconds * 100.0
    );
}
