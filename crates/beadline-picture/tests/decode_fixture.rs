//! Decode the real source file and report throughput.
//!
//! This is the spike that proves the riskiest link in the picture pipeline:
//! software-decoding H.264 out of a real MP4, at a rate the pipeline can
//! actually keep up with. Requirement 5 needs a real-time factor above 1, so
//! the number this prints is the first evidence either way.
//!
//! Skipped when the fixture is absent:
//!
//! ```text
//! nix develop --command cargo test -p beadline-picture --test decode_fixture -- --nocapture
//! ```
//! Fixture defaults to `/tmp/opencode/pipeline/src.mp4`; override with
//! `BEADLINE_PIPELINE_FIXTURE=/path/to/file.mp4`.

use std::path::PathBuf;
use std::time::Instant;

use beadline_mux::mp4::{Mp4, TrackKind};
use beadline_picture::decode::VideoDecoder;

fn fixture() -> Option<PathBuf> {
    let p = std::env::var("BEADLINE_PIPELINE_FIXTURE")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("/tmp/opencode/pipeline/src.mp4"));
    p.exists().then_some(p)
}

#[test]
fn decodes_every_video_sample_of_the_fixture() {
    let Some(path) = fixture() else {
        eprintln!(
            "SKIP: no fixture at {:?} (set BEADLINE_PIPELINE_FIXTURE)",
            fixture()
        );
        return;
    };
    let mp4 = Mp4::open(path.to_str().expect("utf8 path")).expect("open mp4");
    let vi = mp4.video_track().expect("fixture must carry a video track");
    // Copy the table out before any `&mut mp4` call: `read_sample` needs
    // the whole file handle, so borrowing the track across it will not compile.
    assert_eq!(mp4.tracks[vi].kind, TrackKind::Video);
    let timescale = mp4.tracks[vi].timescale;
    let dts_us: Vec<i64> = mp4.tracks[vi]
        .samples
        .iter()
        .map(|s| s.dts_us(timescale))
        .collect();
    let total = dts_us.len();

    let mut dec = VideoDecoder::new().expect("decoder");
    let header = mp4.video_header().expect("avcC header").to_vec();
    dec.prime(&header).expect("prime");

    let started = Instant::now();
    let mut frames = 0usize;
    let mut dims = (0u32, 0u32);
    let mut non_black = 0usize;
    let mut last_dts = 0i64;

    for i in 0..total {
        let au = mp4.read_sample(vi, i).expect("read sample");
        last_dts = dts_us[i];
        let Some(frame) = dec.decode(&au).expect("decode") else {
            // Header-only or not-yet-displayed AU: legal, not a failure —
            // a B-frame source holds its first `has_b_frames` pictures for
            // display order and they arrive from the drain below.
            continue;
        };
        frames += 1;
        dims = (frame.width, frame.height);
        // A real frame from `testsrc2` is not a flat colour field.
        if frame.rgba.iter().any(|&b| b != 0) {
            non_black += 1;
        }
        dec.recycle(frame);
    }
    // The reordering tail the decoder was still holding (0 frames without
    // B-frames, `has_b_frames` with them) — without this a B-frame source
    // would report fewer frames than it has and fail `frames == total`.
    for frame in dec.drain().expect("drain") {
        frames += 1;
        dims = (frame.width, frame.height);
        if frame.rgba.iter().any(|&b| b != 0) {
            non_black += 1;
        }
        dec.recycle(frame);
    }
    let elapsed = started.elapsed();

    println!(
        "decode: {frames}/{total} frames, {}x{} at {} timescale, {:?} wall, last DTS {} ms",
        dims.0,
        dims.1,
        timescale,
        elapsed,
        last_dts / 1000
    );

    assert_eq!(
        dims,
        (640, 360),
        "the fixture is 640x360; decoding at another size means SPS was ignored"
    );
    assert_eq!(
        frames, total,
        "every sample of this fixture must yield a frame"
    );
    assert_eq!(
        non_black, frames,
        "every decoded frame must carry image data"
    );

    // Real-time factor for decode alone: >1.0 is the floor requirement 5
    // demands of the *whole* pipeline, so decode must be comfortably above it
    // to leave room for composite + encode.
    let media_s = last_dts as f64 / 1_000_000.0;
    let wall_s = elapsed.as_secs_f64();
    let rtf = if wall_s > 0.0 {
        media_s / wall_s
    } else {
        f64::INFINITY
    };
    println!("decode RTF = {rtf:.1}x (media {media_s:.3}s in {wall_s:.3}s)");
    assert!(rtf > 1.0, "decode alone must beat real time, got {rtf:.2}x");
}
