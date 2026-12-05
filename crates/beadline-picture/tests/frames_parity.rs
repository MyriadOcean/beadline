//! Phase 2's verification half: the picture a display producer composes is the
//! picture the cast pipeline burns in.
//!
//! Two runs over the same fixture:
//! * display — `set_frames_only(true)`, frames captured through a sink;
//! * cast — the real pipeline, encoded and segmented.
//!
//! The captured frame is compared against what was *served*, decoded back, at
//! the same timestamp. The codec's own loss is the only difference allowed,
//! so the threshold is a mean absolute error, not equality.

mod common;
use common::*;

use std::path::Path;
use std::sync::{Arc, Mutex};

use beadline_picture::display::DisplayBuffer;
use beadline_picture::frames::{ComposedFrame, FrameSink};
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};

struct Capture {
    frames: Arc<Mutex<Vec<(i64, Vec<u8>, u32, u32)>>>,
}

impl FrameSink for Capture {
    fn frame(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32, pts_us: i64) {
        let mut buffer = DisplayBuffer::default();
        if buffer.write(frame, width, height) {
            self.frames.lock().expect("capture lock").push((
                pts_us,
                buffer.rgba().to_vec(),
                width,
                height,
            ));
        }
    }
}

fn options(out_dir: std::path::PathBuf) -> Options {
    Options {
        font_data: font(),
        video_offset_ms: 0,
        start_at_ms: 0,
        out_dir,
        segment_target_s: 1.0,
        lead_seconds: LEAD_SECONDS,
        style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
        hw: Default::default(),
        overlap: false,
        accompaniment: None,
        audio_offset_ms: 0,
        lyric_offset_ms: 0,
        output_height: None,
    }
}

#[test]
fn a_display_frame_matches_what_the_stream_serves() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));

    // Display: compose, keep three frames, produce no stream.
    let mut display = PicturePipeline::open(
        FIXTURE,
        doc(),
        options(scratch("parity-display")),
        live.clone(),
    )
    .expect("open display");
    display.set_frames_only(true);
    let frames = Arc::new(Mutex::new(Vec::new()));
    display.set_frame_sink(Box::new(Capture {
        frames: frames.clone(),
    }));
    for _ in 0..90 {
        if !display.step().expect("display step") {
            break;
        }
        if frames.lock().expect("capture lock").len() >= 3 {
            break;
        }
    }
    let captured = frames.lock().expect("capture lock").clone();
    assert_eq!(captured.len(), 3, "display produced too few pictures");

    // Cast: the same pictures, encoded and served.
    let out = scratch("parity-cast");
    let mut cast =
        PicturePipeline::open(FIXTURE, doc(), options(out.clone()), live).expect("open cast");
    cast.run().expect("cast run");

    for (pts_us, rgba, width, height) in captured {
        let seconds = pts_us as f64 / 1e6;
        let served = decode_served(&out, seconds, width, height)
            .unwrap_or_else(|| panic!("no served frame at {seconds:.3}s"));
        let error = mae(&rgba, &served);
        println!("t={seconds:.3}s mae={error:.2}");
        assert!(
            error < 12.0,
            "display frame at {seconds:.3}s differs from the served one: mae={error:.2}"
        );
    }
}
