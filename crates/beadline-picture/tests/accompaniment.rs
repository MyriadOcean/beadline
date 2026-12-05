//! Accompaniment audio: when a separate backing track is supplied, the stream
//! must carry *that* track, not the video's own embedded audio.
//!
//! This is the accompaniment-mode half of requirement 1's honesty rule. The
//! phone plays the accompaniment file while casting; if the pipeline muxed the
//! video's original vocal instead, the burned-in picture would look identical
//! but the room would sing over the wrong music — a divergence that no
//! pixel check would catch. So this test pins the *audio* identity.
//!
//! The proof is by construction, not by ear: the video's own track and the
//! accompaniment are built with deliberately different sample rates and channel
//! counts (44.1 kHz mono vs 48 kHz stereo). After a run, `ffprobe` the *served*
//! playlist and assert its audio parameters match the track that should have
//! been muxed. A control run with no accompaniment asserts the served audio is
//! the video's own — so a pipeline that simply ignored the option would fail
//! the accompaniment run, and a pipeline that always used some fixed track
//! would fail the control.
//!
//! Needs `ffmpeg`/`ffprobe` (dev shell only), like every other fixture-building
//! test — a KTV room has neither, and this is verification tooling.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};
use std::sync::{Arc, Mutex};

mod common;
use common::*;

/// The video's own audio: 44.1 kHz mono.
const VIDEO_RATE: &str = "44100";
const VIDEO_CHANNELS: &str = "1";
/// The accompaniment's audio: 48 kHz stereo — unambiguously different.
const ACCOMP_RATE: &str = "48000";
const ACCOMP_CHANNELS: &str = "2";

/// `testsrc2` + a tone, with the audio parameters named so the served stream's
/// identity is unambiguous. H.264 so the pipeline accepts it.
fn build_video_with_audio(dst: &Path, rate: &str, channels: &str, freq: &str) -> bool {
    Command::new("ffmpeg")
        .args([
            "-y",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=640x360:rate=30:duration=6",
            "-f",
            "lavfi",
            "-i",
        ])
        .arg(format!(
            "sine=frequency={freq}:sample_rate={rate}:duration=6"
        ))
        .args([
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-crf",
            "30",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "128k",
            "-ac",
            channels,
            "-ar",
            rate,
        ])
        .arg(dst)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// An audio-only M4A — the shape an accompaniment file takes in a KTV library.
fn build_accompaniment(dst: &Path, rate: &str, channels: &str, freq: &str) -> bool {
    Command::new("ffmpeg")
        .args(["-y", "-v", "error", "-f", "lavfi", "-i"])
        .arg(format!(
            "sine=frequency={freq}:sample_rate={rate}:duration=6"
        ))
        .args(["-c:a", "aac", "-b:a", "128k", "-ac", channels, "-ar", rate])
        .arg(dst)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// An audio-only **FLAC** — what the KTV library on the real device actually
/// contains. Before the transcode existed this is the file that failed to
/// open as "no moov box"; now it must be first-class.
fn build_flac_accompaniment(dst: &Path, rate: &str, channels: &str, freq: &str) -> bool {
    Command::new("ffmpeg")
        .args(["-y", "-v", "error", "-f", "lavfi", "-i"])
        .arg(format!(
            "sine=frequency={freq}:sample_rate={rate}:duration=6"
        ))
        .args(["-c:a", "flac", "-ac", channels, "-ar", rate])
        .arg(dst)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// `sample_rate` and `channels` of the first audio stream `ffprobe` sees in
/// the served playlist, as `(rate, channels)`.
fn served_audio_params(out: &Path) -> Option<(String, String)> {
    let o = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-select_streams",
            "a",
            "-show_entries",
            "stream=sample_rate,channels",
        ])
        .args(["-of", "csv=p=0"])
        .arg(out.join("index.m3u8"))
        .output()
        .ok()?;
    if !o.status.success() {
        return None;
    }
    // `csv=p=0` yields `44100,1` per stream. ffprobe lists an HLS playlist's
    // audio twice (the playlist header and a segment both describe it), so take
    // the first non-empty line rather than concatenating fields across streams.
    let text = String::from_utf8_lossy(&o.stdout);
    let line = text.lines().find(|l| !l.trim().is_empty())?;
    let mut parts = line.split(',');
    let rate = parts.next()?.trim().to_string();
    let channels = parts.next()?.trim().to_string();
    if rate == "N/A" {
        return None;
    }
    Some((rate, channels))
}

/// Run the pipeline over `source`, optionally muxing `accompaniment`, and
/// return the served audio `(sample_rate, channels)`.
fn produce(source: &Path, accompaniment: Option<&Path>, tag: &str) -> Option<(String, String)> {
    let out = scratch(tag);
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let mut pipeline = PicturePipeline::open(
        source.to_str().expect("utf8 path"),
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: out.clone(),
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: accompaniment.map(|p| p.to_string_lossy().into_owned()),
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    )
    .expect("open pipeline");
    pipeline.run().expect("run");
    served_audio_params(&out)
}

/// No accompaniment → the video's own track is muxed. This is the control that
/// makes the accompaniment assertion meaningful: it proves the pipeline reads
/// the *video's* audio by default, so a swapped result in the other test is a
/// real substitution and not a constant.
#[test]
fn without_accompaniment_the_videos_own_audio_is_served() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("accomp-control-src");
    let src = dir.join("src.mp4");
    if !build_video_with_audio(&src, VIDEO_RATE, VIDEO_CHANNELS, "440") {
        eprintln!("SKIP: ffmpeg could not build the video source");
        return;
    }
    let (rate, channels) =
        produce(&src, None, "accomp-control").expect("served stream must have an audio track");
    assert_eq!(
        rate, VIDEO_RATE,
        "control: the video's own audio must be served when no accompaniment is given"
    );
    assert_eq!(
        channels, VIDEO_CHANNELS,
        "control: channel count must match the video's own track"
    );
}

/// With an accompaniment, the *accompaniment's* audio is served — not the
/// video's. The parameters differ (48 kHz stereo vs 44.1 kHz mono), so this is
/// an unambiguous identity check.
#[test]
fn an_accompaniment_replaces_the_videos_own_audio() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("accomp-src");
    let src = dir.join("src.mp4");
    let accomp = dir.join("accomp.m4a");
    if !build_video_with_audio(&src, VIDEO_RATE, VIDEO_CHANNELS, "440") {
        eprintln!("SKIP: ffmpeg could not build the video source");
        return;
    }
    if !build_accompaniment(&accomp, ACCOMP_RATE, ACCOMP_CHANNELS, "880") {
        eprintln!("SKIP: ffmpeg could not build the accompaniment");
        return;
    }
    let (rate, channels) =
        produce(&src, Some(&accomp), "accomp-run").expect("served stream must have an audio track");
    assert_eq!(
        rate, ACCOMP_RATE,
        "the accompaniment's sample rate must reach the TV, not the video's own"
    );
    assert_eq!(
        channels, ACCOMP_CHANNELS,
        "the accompaniment's channel count must reach the TV, not the video's own"
    );
}

/// A FLAC accompaniment is transcoded and its parameters — not the video's —
/// reach the TV. This is the file shape the real library holds and the one
/// that used to be refused outright, so the identity check is repeated for
/// the transcode path: the served stream must carry the *accompaniment's*
/// 48 kHz stereo identity, which the video's 44.1 kHz mono track cannot fake.
#[test]
fn a_flac_accompaniment_is_transcoded_and_served() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("accomp-flac-src");
    let src = dir.join("src.mp4");
    let accomp = dir.join("accomp.flac");
    if !build_video_with_audio(&src, VIDEO_RATE, VIDEO_CHANNELS, "440") {
        eprintln!("SKIP: ffmpeg could not build the video source");
        return;
    }
    if !build_flac_accompaniment(&accomp, ACCOMP_RATE, ACCOMP_CHANNELS, "880") {
        eprintln!("SKIP: ffmpeg could not build the FLAC accompaniment");
        return;
    }
    if !Path::new(accomp.to_str().unwrap()).exists() {
        eprintln!("SKIP: FLAC encoder unavailable in this ffmpeg build");
        return;
    }
    let (rate, channels) = produce(&src, Some(&accomp), "accomp-flac-run")
        .expect("served stream must have an audio track");
    assert_eq!(
        rate, ACCOMP_RATE,
        "the FLAC accompaniment's sample rate must survive the transcode"
    );
    assert_eq!(
        channels, ACCOMP_CHANNELS,
        "the FLAC accompaniment's channel count must survive the transcode"
    );
    // The sub-test above only proves the header. The tone must be present
    // too, or a silent-but-correctly-labelled stream would pass.
    let out = std::env::temp_dir().join(format!(
        "beadline-picture-pipeline-accomp-flac-run-{}",
        std::process::id()
    ));
    let pcm = decode_audio(&out).expect("decode the served FLAC accompaniment audio");
    assert!(
        tone_amplitude(&pcm, 880.0) > 0.05,
        "the FLAC accompaniment's 880 Hz tone is missing from what we served"
    );
}

/// A missing accompaniment file is refused at open, not silently ignored — a
/// quiet fallback would leave the TV on the video's vocal while the app plays
/// the backing track.
#[test]
fn a_missing_accompaniment_is_refused() {
    let dir = scratch("accomp-missing-src");
    let src = dir.join("src.mp4");
    if !have("ffmpeg") || !build_video_with_audio(&src, VIDEO_RATE, VIDEO_CHANNELS, "440") {
        eprintln!("SKIP: ffmpeg not on PATH or could not build the source");
        return;
    }
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let missing = dir.join("does-not-exist.m4a");
    let result = PicturePipeline::open(
        src.to_str().expect("utf8 path"),
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: scratch("accomp-missing-out"),
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: Some(missing.to_string_lossy().into_owned()),
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    );
    let err = match result {
        Ok(_) => panic!("a missing accompaniment must be refused"),
        Err(e) => e,
    };
    assert!(
        err.to_string().contains("accompaniment"),
        "the refusal must name the accompaniment, got: {err}"
    );
}

/// An accompaniment that carries no audio track is refused rather than
/// producing a silent stream.
#[test]
fn an_accompaniment_without_an_audio_track_is_refused() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("accomp-noaudio-src");
    let src = dir.join("src.mp4");
    let silent = dir.join("silent.m4a");
    if !build_video_with_audio(&src, VIDEO_RATE, VIDEO_CHANNELS, "440") {
        eprintln!("SKIP: ffmpeg could not build the video source");
        return;
    }
    // A video-only file with no audio stream, used as the "accompaniment".
    let built = Command::new("ffmpeg")
        .args([
            "-y",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=64x64:rate=5:duration=1",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
        ])
        .arg(&silent)
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !built {
        eprintln!("SKIP: ffmpeg could not build the silent file");
        return;
    }
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let result = PicturePipeline::open(
        src.to_str().expect("utf8 path"),
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: scratch("accomp-noaudio-out"),
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: Some(silent.to_string_lossy().into_owned()),
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    );
    let err = match result {
        Ok(_) => panic!("an accompaniment with no audio track must be refused"),
        Err(e) => e,
    };
    assert!(
        err.to_string().contains("no audio track"),
        "the refusal must say the accompaniment has no audio track, got: {err}"
    );
}

// Keep PathBuf in scope for scratch()'s return type across the helper above.
#[allow(dead_code)]
fn _assert_scratch_type(_: PathBuf) {}

/// Decode the served playlist's first audio track to mono 48 kHz `f32` PCM.
fn decode_audio(out: &Path) -> Option<Vec<f32>> {
    let o = Command::new("ffmpeg")
        .args(["-v", "error", "-i"])
        .arg(out.join("index.m3u8"))
        .args([
            "-map", "0:a:0", "-ac", "1", "-ar", "48000", "-f", "f32le", "-",
        ])
        .output()
        .ok()?;
    if !o.status.success() || o.stdout.is_empty() {
        return None;
    }
    Some(
        o.stdout
            .chunks_exact(4)
            .map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]]))
            .collect(),
    )
}

/// Amplitude of a pure `freq` tone over an integer number of cycles.
fn tone_amplitude(pcm: &[f32], freq: f64) -> f64 {
    const RATE: f64 = 48_000.0;
    let skip = RATE as usize;
    let n = (((2.0 * RATE) / freq).floor() * freq) as usize;
    let n = n.min(pcm.len().saturating_sub(skip));
    if n == 0 {
        return 0.0;
    }
    let (mut re, mut im) = (0.0f64, 0.0f64);
    for (i, &s) in pcm[skip..skip + n].iter().enumerate() {
        let phase = std::f64::consts::TAU * freq * i as f64 / RATE;
        re += s as f64 * phase.cos();
        im += s as f64 * phase.sin();
    }
    2.0 * (re * re + im * im).sqrt() / n as f64
}
