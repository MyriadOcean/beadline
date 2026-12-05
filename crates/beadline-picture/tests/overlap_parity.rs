//! Serial vs overlapped byte parity — the schedule change of requirement 5
//! must not change a single byte (requirement 1: identical display).
//!
//! [`Options::overlap`] moves decode onto its own thread; this test pins
//! that the *only* thing that changed is the schedule: same frame count,
//! same segment count, same playlist, and the same segment bytes in the
//! same order — against the strictly serial loop, which is the byte-parity
//! oracle (`overlap: false`).
//!
//! All three source shapes run through here, because the risks differ:
//!
//! * the H.264 fixture — plain feed/decode/emit ordering;
//! * a B-frame source — decode order ≠ display order, so the pts-pairing
//!   list crosses the worker boundary;
//! * an AV1 source — input codec ≠ output codec, rav1d on the worker.
//!
//! Software encode both runs (`hw: Default::default()`): hardware codecs are
//! not required to be bit-reproducible across runs, and this test is about
//! the pipeline's scheduling, not the codec's.

use std::path::Path;

use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, PipelineStats, SharedLive, LEAD_SECONDS,
    STYLE_REWIND_MARGIN_SECONDS,
};
use std::sync::{Arc, Mutex};

mod common;
use common::*;

/// Produce the whole source under one schedule and hand back the stats plus
/// the exact bytes a renderer would fetch: the playlist, then every segment
/// it lists, in list order.
fn produce(source: &Path, overlap: bool, tag: &str) -> (PipelineStats, Vec<u8>) {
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
            overlap,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    )
    .expect("open pipeline");
    let stats = pipeline.run().expect("run");

    let playlist = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist");
    let mut bytes = playlist.clone().into_bytes();
    for line in playlist.lines() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let segment = std::fs::read(out.join(line)).unwrap_or_else(|e| panic!("read {line}: {e}"));
        bytes.extend_from_slice(&segment);
    }
    (stats, bytes)
}

/// Assert the two schedules produced the same stream, with the mismatch
/// located (position and both lengths) so a failure is actionable.
fn assert_identical(source: &Path, serial_tag: &str, overlap_tag: &str) {
    let (serial, serial_bytes) = produce(source, false, serial_tag);
    let (overlapped, overlap_bytes) = produce(source, true, overlap_tag);

    assert_eq!(
        serial.frames, overlapped.frames,
        "frame count must match: serial {} vs overlapped {}",
        serial.frames, overlapped.frames
    );
    assert_eq!(
        serial.segments, overlapped.segments,
        "segment count must match"
    );
    if serial_bytes != overlap_bytes {
        let first = serial_bytes
            .iter()
            .zip(overlap_bytes.iter())
            .position(|(a, b)| a != b)
            .unwrap_or(serial_bytes.len().min(overlap_bytes.len()));
        panic!(
            "serial and overlapped runs diverged at byte {first}: \
             serial {} bytes, overlapped {} bytes",
            serial_bytes.len(),
            overlap_bytes.len()
        );
    }
    println!(
        "parity: {} frames, {} segments, {} bytes identical",
        serial.frames,
        serial.segments,
        serial_bytes.len()
    );
}

#[test]
fn the_h264_fixture_is_byte_identical_under_overlap() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    assert_identical(
        Path::new(FIXTURE),
        "parity-h264-serial",
        "parity-h264-overlap",
    );
}

#[test]
fn a_b_frame_source_is_byte_identical_under_overlap() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let src = scratch("parity-bframe-source").join("src.mp4");
    if !build_b_frame_source(&src) {
        eprintln!("SKIP: ffmpeg could not build the B-frame source");
        return;
    }
    assert_identical(&src, "parity-bframe-serial", "parity-bframe-overlap");
}

#[test]
fn an_av1_source_is_byte_identical_under_overlap() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let src = scratch("parity-av1-source").join("src.mp4");
    if !build_av1_source(&src) {
        eprintln!("SKIP: ffmpeg could not build the AV1 source");
        return;
    }
    assert_identical(&src, "parity-av1-serial", "parity-av1-overlap");
}
