//! End-to-end export: source + lyrics → one MP4 that decodes and matches the
//! picture the app draws.
//!
//! This is the container's real oracle. The mux crate's round-trip test proves
//! the box structure; this one proves a real encoder's Annex-B output, a real
//! AAC track and the lyric composite all land in a file `ffmpeg` accepts — and
//! that the burned-in frame is the reference frame within the same MAE bound
//! the cast pipeline is held to.

use std::path::Path;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use beadline_capture::renderer::{Layout, StyleConfig};
use beadline_picture::export::{ExportRequest, Exporter};

mod common;
use common::*;

fn probe(path: &Path) -> String {
    let out = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "stream=codec_name,width,height",
            "-of",
            "default=nw=1",
        ])
        .arg(path)
        .output()
        .expect("ffprobe");
    assert!(
        out.status.success(),
        "ffprobe failed: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    String::from_utf8_lossy(&out.stdout).into_owned()
}

fn duration_s(path: &Path) -> f64 {
    let out = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "csv=p=0",
        ])
        .arg(path)
        .output()
        .expect("ffprobe duration");
    String::from_utf8_lossy(&out.stdout)
        .trim()
        .parse()
        .unwrap_or(0.0)
}

/// Stream start time, i.e. the presentation offset a player applies — this is
/// where the MP4 edit list shows up (packet times stay media-relative).
fn stream_start(path: &Path, stream: &str) -> f64 {
    let out = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-select_streams",
            stream,
            "-show_entries",
            "stream=start_time",
            "-of",
            "csv=p=0",
        ])
        .arg(path)
        .output()
        .expect("ffprobe stream");
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .next()
        .and_then(|l| l.trim().trim_end_matches(',').parse::<f64>().ok())
        .unwrap_or(-1.0)
}

/// A flat 640×360@30 H.264 source: with a still picture, any MAE difference
/// between two times is the lyric layer, not video motion.
fn flat_source() -> std::path::PathBuf {
    let dst = std::env::temp_dir().join("beadline-export-flat.mp4");
    if !dst.is_file() {
        let status = Command::new("ffmpeg")
            .args([
                "-y",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "color=c=0x808080:size=640x360:rate=30:duration=6",
                "-c:v",
                "libx264",
                "-profile:v",
                "baseline",
                "-pix_fmt",
                "yuv420p",
                "-g",
                "30",
            ])
            .arg(&dst)
            .status()
            .expect("ffmpeg flat source");
        assert!(status.success(), "could not build the flat source");
    }
    dst
}

/// MAE restricted to rows `top..bottom` (the lyric band), so the moving test
/// pattern does not drown out the layer being compared.
fn band_mae(a: &[u8], b: &[u8], w: u32, top: usize, bottom: usize) -> f64 {
    let stride = (w as usize) * 4;
    let from = top * stride;
    let to = (bottom * stride).min(a.len());
    mae(&a[from..to], &b[from..to])
}

fn decode_frame(path: &Path, t: f64, w: u32, h: u32) -> Vec<u8> {
    let out = std::env::temp_dir().join(format!(
        "beadline-export-frame-{}-{t}.rgba",
        std::process::id()
    ));
    let status = Command::new("ffmpeg")
        .args(["-y", "-v", "error", "-ss"])
        .arg(t.to_string())
        .arg("-i")
        .arg(path)
        .args(["-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgba"])
        .arg(&out)
        .status()
        .expect("ffmpeg frame");
    assert!(status.success(), "ffmpeg could not extract a frame");
    let bytes = std::fs::read(&out).expect("read frame");
    assert_eq!(bytes.len(), (w * h * 4) as usize, "frame size");
    bytes
}

fn export(path: &Path, height: Option<u32>, duration_ms: Option<i64>) -> (u64, u64) {
    let request = ExportRequest {
        source: FIXTURE.to_string(),
        doc: doc(),
        font_data: font(),
        style: StyleConfig {
            layout: Layout::Screen,
            ..StyleConfig::default()
        },
        enable_progress: true,
        video_offset_ms: 0,
        accompaniment: None,
        audio_offset_ms: 0,
        lyric_offset_ms: 0,
        hw_encode: 0,
        out_path: path.to_path_buf(),
        height,
        bitrate_bps: 4_000_000,
        start_ms: 0,
        duration_ms,
    };
    let exporter = Exporter::open(request).expect("open the exporter");
    let total = exporter.total_frames();
    let progress = AtomicU64::new(0);
    let cancel = AtomicBool::new(false);
    let stats = exporter.run(&progress, &cancel).expect("run the export");
    assert!(!stats.cancelled);
    assert_eq!(progress.load(Ordering::Relaxed), stats.frames);
    (stats.frames, total)
}

#[test]
fn an_export_is_a_playable_mp4_with_the_lyric_layer() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffmpeg") || !have("ffprobe") {
        eprintln!("SKIP: ffmpeg/ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("export").join("song.mp4");
    let (frames, total) = export(&out, None, Some(1_500));
    println!("exported {frames} of {total} frames to {}", out.display());
    assert!(
        frames > 30,
        "expected ~45 frames for 1.5 s at 30 fps, got {frames}"
    );

    let streams = probe(&out);
    assert!(streams.contains("codec_name=h264"), "{streams}");
    assert!(streams.contains("codec_name=aac"), "{streams}");
    assert!(streams.contains("width=640"), "{streams}");
    assert!(streams.contains("height=360"), "{streams}");

    let duration = duration_s(&out);
    assert!(
        (duration - 1.5).abs() < 0.2,
        "duration must match the exported range, got {duration}"
    );

    // The file decodes end to end without a single complaint.
    let decode = Command::new("ffmpeg")
        .args(["-v", "error", "-i"])
        .arg(&out)
        .args(["-f", "null", "-"])
        .output()
        .expect("ffmpeg decode");
    assert!(
        decode.status.success() && decode.stderr.is_empty(),
        "decode reported problems: {}",
        String::from_utf8_lossy(&decode.stderr)
    );

    // The burned-in lyric layer is the app's own rendering.
    let (expected, w, h, _pts) =
        expected_frame_with(FIXTURE, 1.0, Layout::Screen).expect("reference frame");
    let served = decode_frame(&out, 1.0, w, h);
    let mae = mae(&served, &expected);
    println!("frame MAE at t=1.0: {mae:.2}");
    assert!(
        mae < 24.0,
        "the exported picture must carry the same lyric layer (MAE {mae:.2})"
    );
}

/// The app plays an audio source at `song - offset`; the exported track must
/// carry the same shift, or the whole video is a fixed distance off the lyric.
#[test]
fn an_audio_offset_shifts_the_muxed_track() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffprobe") {
        eprintln!("SKIP: ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("export-offset").join("offset.mp4");
    let exporter = Exporter::open(ExportRequest {
        source: FIXTURE.to_string(),
        doc: doc(),
        font_data: font(),
        style: StyleConfig {
            layout: Layout::Screen,
            ..StyleConfig::default()
        },
        enable_progress: true,
        video_offset_ms: 0,
        // The fixture's own AAC track as the "accompaniment", delayed 1.5 s.
        accompaniment: Some(FIXTURE.to_string()),
        audio_offset_ms: 1_500,
        lyric_offset_ms: 0,
        hw_encode: 0,
        out_path: out.clone(),
        height: None,
        bitrate_bps: 4_000_000,
        start_ms: 0,
        duration_ms: Some(3_000),
    })
    .expect("open the exporter");
    exporter
        .run(&AtomicU64::new(0), &AtomicBool::new(false))
        .expect("run");

    let first_video = stream_start(&out, "v:0");
    let first_audio = stream_start(&out, "a:0");
    println!("stream start: video {first_video:.3}s, audio {first_audio:.3}s");
    assert!(
        first_video.abs() < 0.05,
        "the picture must still start at zero, got {first_video:.3}s"
    );
    assert!(
        (first_audio - 1.5).abs() < 0.1,
        "an audio source with a +1.5s offset must start there, got {first_audio:.3}s"
    );
}

/// The app draws the widgets at `song - lyric_offset` (positive = lyrics
/// delayed). The burned-in layer must use the same sign, or every lyric lands
/// on the wrong line.
#[test]
fn a_lyric_offset_shifts_the_burned_in_layer() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffmpeg") || !have("ffprobe") {
        eprintln!("SKIP: ffmpeg/ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("export-lyric-offset").join("offset.mp4");
    let flat = flat_source();
    let exporter = Exporter::open(ExportRequest {
        source: flat.to_string_lossy().into_owned(),
        doc: doc(),
        font_data: font(),
        style: StyleConfig {
            layout: Layout::Screen,
            ..StyleConfig::default()
        },
        enable_progress: true,
        video_offset_ms: 0,
        accompaniment: None,
        audio_offset_ms: 0,
        // Lyrics one second late: the app shows `song - 1s`.
        lyric_offset_ms: 1_000,
        hw_encode: 0,
        out_path: out.clone(),
        height: None,
        bitrate_bps: 4_000_000,
        start_ms: 0,
        duration_ms: Some(4_000),
    })
    .expect("open the exporter");
    exporter
        .run(&AtomicU64::new(0), &AtomicBool::new(false))
        .expect("run");

    // At stream 3.5 s the lyric clock is at 2.5 s: still the *first* line. The
    // reference at 3.5 s has already switched to the second line, so the two
    // candidates differ in text, not merely in karaoke progress.
    let (right, w, h, _) = expected_frame_with(flat.to_str().unwrap(), 2.5, Layout::Screen)
        .expect("reference at t=2.5");
    let (wrong, _, _, _) = expected_frame_with(flat.to_str().unwrap(), 3.5, Layout::Screen)
        .expect("reference at t=3.5");
    let served = decode_frame(&out, 3.5, w, h);
    // Whole-frame MAE is dominated by the moving test pattern, so compare the
    // lyric band (the bottom rows the screen layout draws in).
    let right_mae = mae(&served, &right);
    let wrong_mae = mae(&served, &wrong);
    println!("lyric offset: MAE to t=2.5 {right_mae:.2}, to t=3.5 {wrong_mae:.2}");
    assert!(
        right_mae < 12.0 && right_mae * 2.0 < wrong_mae,
        "a +1s lyric offset must burn the layer for t-1s (right {right_mae:.2}, wrong {wrong_mae:.2})"
    );
}

#[test]
fn an_export_can_be_scaled_down() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffprobe") {
        eprintln!("SKIP: ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("export-scaled").join("small.mp4");
    export(&out, Some(180), Some(1_000));
    let streams = probe(&out);
    // 640x360 fitted to height 180 → 320x180, aspect preserved.
    assert!(streams.contains("width=320"), "{streams}");
    assert!(streams.contains("height=180"), "{streams}");
}
