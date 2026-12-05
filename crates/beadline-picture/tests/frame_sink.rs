//! The composed-frame seam: a sink sees every finished picture, in
//! presentation order, at the size the encoder receives — the property the
//! display path will rely on so the screen and the stream are the same image.
//!
//! Skipped when the fixture is absent, like the other pipeline end-to-end
//! tests; nothing here needs `ffmpeg`.

mod common;
use common::*;

use std::path::Path;
use std::sync::{Arc, Mutex};

use beadline_picture::frames::{ComposedFrame, FrameSink};
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};

#[derive(Default)]
struct Seen {
    frames: usize,
    last_pts_us: i64,
    dims: (u32, u32),
    dims_consistent: bool,
    luma_non_black: bool,
    shape: &'static str,
}

struct SharedSink(Arc<Mutex<Seen>>);

impl FrameSink for SharedSink {
    fn frame(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32, pts_us: i64) {
        let mut seen = self.0.lock().expect("sink lock");
        assert!(
            pts_us >= seen.last_pts_us,
            "frame {pts_us}us went backwards from {}us",
            seen.last_pts_us
        );
        seen.last_pts_us = pts_us;
        seen.frames += 1;
        if seen.frames == 1 {
            seen.dims = (width, height);
            seen.dims_consistent = true;
        } else if seen.dims != (width, height) {
            seen.dims_consistent = false;
        }
        seen.luma_non_black |= match frame {
            ComposedFrame::Yuv(yuv) => yuv.y.iter().any(|&b| b > 16),
            ComposedFrame::Rgba(rgba) => rgba
                .chunks_exact(4)
                .any(|px| px[0] > 16 || px[1] > 16 || px[2] > 16),
        };
        seen.shape = match frame {
            ComposedFrame::Yuv(_) => "yuv",
            ComposedFrame::Rgba(_) => "rgba",
        };
    }
}

fn open_fixture(tag: &str) -> PicturePipeline {
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    PicturePipeline::open(
        FIXTURE,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: scratch(tag),
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    )
    .expect("open fixture")
}

/// Display mode: pictures reach the sink, and nothing reaches the disk. No
/// encoder bytes, no audio queue, no segments — the producer an in-app
/// renderer can drive without ever producing a stream.
#[test]
fn frames_only_produces_pictures_without_a_stream() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    let out = scratch("frames-only");
    let mut pipeline = open_fixture("frames-only");
    pipeline.set_frames_only(true);
    let seen = Arc::new(Mutex::new(Seen::default()));
    pipeline.set_frame_sink(Box::new(SharedSink(seen.clone())));

    let mut steps = 0;
    while steps < 20 {
        if !pipeline.step().expect("step") {
            break;
        }
        steps += 1;
    }

    let seen = seen.lock().expect("sink lock");
    assert!(seen.frames > 0, "display mode produced no pictures");
    assert_eq!(seen.dims, (640, 360), "display mode changed the picture");

    let segments = std::fs::read_dir(&out)
        .map(|d| {
            d.filter_map(|e| e.ok())
                .filter(|e| e.path().extension().is_some_and(|x| x == "ts"))
                .count()
        })
        .unwrap_or(0);
    assert_eq!(segments, 0, "display mode wrote {segments} segments");
}

#[test]
fn a_frame_sink_sees_each_composed_picture_before_encoding() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    let out = scratch("frame-sink");
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let mut pipeline = PicturePipeline::open(
        FIXTURE,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: out,
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live,
    )
    .expect("open fixture");

    let seen = Arc::new(Mutex::new(Seen::default()));
    pipeline.set_frame_sink(Box::new(SharedSink(seen.clone())));

    let mut steps = 0;
    while steps < 40 {
        if !pipeline.step().expect("step") {
            break;
        }
        steps += 1;
    }

    let seen = seen.lock().expect("sink lock");
    println!(
        "sink saw {} frames over {steps} steps at {:?}",
        seen.frames, seen.dims
    );
    println!("composed shape: {}", seen.shape);
    assert!(steps > 0, "the pipeline produced nothing");
    assert!(seen.frames > 0, "the sink never fired");
    assert!(
        seen.dims_consistent,
        "the frame size changed mid-run: {:?}",
        seen.dims
    );
    assert!(
        seen.dims.0 > 0 && seen.dims.1 > 0,
        "degenerate frame size {:?}",
        seen.dims
    );
    assert!(seen.luma_non_black, "the composed luma is a black frame");
}
