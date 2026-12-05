//! Refusing a source the compositor cannot decode — **and naming it**.
//!
//! H.264/AVC and AV1 can be decoded, burned with the lyric layer and
//! re-encoded for the TV, so every *other* video codec is a hard error. The
//! decision itself is taken upstream (`validate_source`, and the codec gate
//! inside `PicturePipeline::open`); what these tests hold it to is that the
//! error is *informative*: a user holding an HEVC file must be told which
//! codec their file uses, not handed "no avcC header" or "reports no
//! dimensions" and left to guess — and, in the other direction, that an AV1
//! source is no longer refused by a stale H.264-only gate.
//!
//! The negative cases need `ffmpeg` (and that build's encoder) to *make* a
//! wrong-codec file, so they skip when it is absent: `ffmpeg` lives in the
//! dev shell only, and a KTV room has neither it nor a network to fetch it.
//! The fixture is a test input, never a deliverable.

use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Arc, Mutex};

use beadline_picture::pipeline::{
    validate_source, LiveStyle, Options, PicturePipeline, SharedLive,
};

mod common;
use common::*;

/// A one-second MP4 in the requested codec. `None` when this shell has no
/// `ffmpeg`, or lacks that encoder, or rejects these flags — the caller then
/// skips rather than failing over a build option the test does not own.
fn codec_file(tag: &str, encoder: &str, flags: &[&str]) -> Option<PathBuf> {
    if !have("ffmpeg") {
        return None;
    }
    let out = scratch(tag).join(format!("{tag}.mp4"));
    let status = Command::new("ffmpeg")
        .args([
            "-y",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=320x240:rate=30",
            "-t",
            "1",
            "-an",
            "-pix_fmt",
            "yuv420p",
            "-c:v",
            encoder,
        ])
        .args(flags)
        .arg(&out)
        .status()
        .ok()?;
    if !status.success() || !out.exists() {
        return None;
    }
    Some(out)
}

/// The AV1 fixture, if this shell can build one.
fn av1_file() -> Option<PathBuf> {
    codec_file("av1", "libsvtav1", &["-preset", "12", "-crf", "45"])
}

/// The HEVC fixture, if this shell can build one.
fn hevc_file() -> Option<PathBuf> {
    codec_file("hevc", "libx265", &["-preset", "ultrafast", "-crf", "45"])
}

#[test]
fn the_h264_fixture_passes_the_pre_flight_check() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if let Err(e) = validate_source(FIXTURE) {
        panic!("the H.264 fixture is exactly what must be accepted: {e}");
    }
}

/// The check the cast session runs *before* it retires whatever is already
/// playing. AV1 passes it since the decoder landed: a stale H.264-only gate
/// would refuse every AV1 file the pipeline can now handle (requirement 3 —
/// the user's choice of source must not be second-guessed).
#[test]
fn an_av1_source_passes_the_pre_flight_check() {
    let Some(path) = av1_file() else {
        eprintln!("SKIP: no ffmpeg or no AV1 encoder in this shell");
        return;
    };
    let path = path.to_str().expect("utf-8 path");
    if let Err(e) = validate_source(path) {
        panic!("AV1 is a supported input and must pass the pre-flight check: {e}");
    }
}

#[test]
fn an_hevc_source_is_refused_and_named() {
    let Some(path) = hevc_file() else {
        eprintln!("SKIP: no ffmpeg or no HEVC encoder in this shell");
        return;
    };
    let path = path.to_str().expect("utf-8 path");
    let err = validate_source(path).expect_err("HEVC cannot be composited, so it must be refused");
    assert!(
        err.contains("HEVC/H.265"),
        "the refusal has to name the codec the file actually uses: {err}"
    );
    // ffmpeg writes `hev1` into mp4 by default; taggers that signal full
    // compatibility write `hvc1`. Both are HEVC, so either is the right answer.
    assert!(
        err.contains("hvc1") || err.contains("hev1"),
        "and it has to quote the fourcc the file carries: {err}"
    );
    assert!(
        err.contains("H.264/AVC"),
        "and it has to say what *would* have been accepted: {err}"
    );
}

/// Defence in depth: `PicturePipeline::open` gates on the codec itself, so a
/// caller that forgets `validate_source` still gets the named refusal rather
/// than a symptom reported further down (dimensions, audio, frame rate).
#[test]
fn opening_the_pipeline_refuses_a_wrong_codec_too() {
    let Some(path) = hevc_file() else {
        eprintln!("SKIP: no ffmpeg or no HEVC encoder in this shell");
        return;
    };
    let path = path.to_str().expect("utf-8 path");
    let opened = PicturePipeline::open(
        path,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: scratch("hevc-open"),
            segment_target_s: 1.0,
            lead_seconds: beadline_picture::pipeline::LEAD_SECONDS,
            style_rewind_margin_s: beadline_picture::pipeline::STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        Arc::new(Mutex::new(LiveStyle::default())) as SharedLive,
    );
    // `expect_err` needs `Debug`, which the pipeline deliberately does
    // not implement — it owns a decoder and a file handle, neither of
    // which is meaningfully printable.
    let err = match opened {
        Ok(_) => panic!("a non-H.264/non-AV1 source must not open a pipeline"),
        Err(e) => e,
    };
    let msg = format!("{err:#}");
    assert!(
        msg.contains("HEVC") && msg.contains("H.264"),
        "the error must name the codec and the ones that are accepted, got: {msg}"
    );
}
