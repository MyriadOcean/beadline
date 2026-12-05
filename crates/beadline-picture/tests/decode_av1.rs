//! AV1 through the decode seam: the track parses as `av01`, `av1C` primes
//! the decoder, every sample yields pictures at the source's dimensions, and
//! the pipeline opens an AV1 source instead of refusing it.
//!
//! These are the *unit* guarantees of the AV1 path; the end-to-end
//! decode→composite→encode→serve guarantee (lyric layer MAE against an
//! independent reference) is `pipeline_fixture`'s AV1 test, which shares its
//! verifier with the H.264 sources.
//!
//! Fixtures are generated with `ffmpeg` (dev shell only, a KTV room has
//! neither it nor a network) — verification tooling, never a deliverable.

use std::path::PathBuf;
use std::process::Command;
use std::sync::{Arc, Mutex};

use beadline_mux::mp4::{Codec, Mp4};
use beadline_picture::decode::VideoDecoder;
use beadline_picture::pipeline::{
    validate_source, LiveStyle, Options, PicturePipeline, SharedLive,
};

mod common;
use common::*;

/// A one-second, video-only AV1 MP4. `None` when this shell has no `ffmpeg`
/// or no AV1 encoder — the caller skips rather than failing over a build
/// option the test does not own.
fn av1_source(tag: &str) -> Option<PathBuf> {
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
            "testsrc2=size=320x180:rate=30",
            "-t",
            "1",
            "-an",
            "-pix_fmt",
            "yuv420p",
            "-c:v",
            "libsvtav1",
            "-preset",
            "12",
            "-crf",
            "45",
        ])
        .arg(&out)
        .status()
        .ok()?;
    if !status.success() || !out.exists() {
        return None;
    }
    Some(out)
}

#[test]
fn av1_samples_decode_to_frames_at_source_dimensions() {
    let Some(path) = av1_source("seam") else {
        eprintln!("SKIP: no ffmpeg or no AV1 encoder in this shell");
        return;
    };
    let mp4 = Mp4::open(path.to_str().expect("utf-8 path")).expect("open the generated AV1 file");
    assert!(
        matches!(mp4.video_codec(), Some(Codec::Av1 { .. })),
        "the generated file must parse as av01+av1C (av1_container owns that guarantee), got {:?}",
        mp4.video_codec_name()
    );
    let vi = mp4.video_track().expect("video track");
    let (tw, th) = (mp4.tracks[vi].width, mp4.tracks[vi].height);
    assert_eq!((tw, th), (320, 180), "fixture geometry");
    let total = mp4.tracks[vi].samples.len();
    assert!(total >= 30, "one second at 30 fps, got {total} samples");

    let header = mp4.video_header().expect("av1C header").to_vec();
    let mut dec = VideoDecoder::for_codec(mp4.video_codec().expect("gated above"))
        .expect("construct the AV1 backend");
    dec.prime(&header).expect("prime from configOBUs");
    assert!(
        dec.dims().is_none(),
        "a sequence header decodes no picture — nothing should have been produced yet"
    );

    let mut frames = 0u32;
    let mut dims = None;
    for n in 0..total {
        let au = mp4.read_sample(vi, n).expect("read sample");
        if let Some(f) = dec.decode(&au).expect("decode sample") {
            dims = Some((f.width, f.height));
            dec.recycle(f);
            frames += 1;
        }
    }
    let tail = dec.drain().expect("drain");
    for f in tail {
        dims = Some((f.width, f.height));
        dec.recycle(f);
        frames += 1;
    }

    let (dw, dh) = dims.expect("the stream must have produced at least one picture");
    assert_eq!((dw, dh), (tw, th), "decoded geometry must match the track");

    // Every visible frame must come out — not merely "some did". SVT-AV1's
    // low preset produces all-shown frames, so the count equals the sample
    // count; if an encoder ever emits hidden reference frames the count drops
    // by exactly those, so the floor keeps a decoder that stalls after the
    // first frame from passing.
    assert!(
        frames >= total as u32 * 9 / 10,
        "expected (nearly) every sample to yield a picture: {frames} of {total}"
    );
}

#[test]
fn av1_priming_with_nothing_is_refused_by_name() {
    // Constructing the backend must not depend on the file existing: this is
    // the constructor + priming contract, checked directly.
    let mut dec = VideoDecoder::new_av1().expect("construct the AV1 backend");
    let err = dec.prime(&[]).expect_err("priming with nothing must fail");
    assert!(
        format!("{err:#}").contains("AV1"),
        "the error has to say what could not be primed: {err:#}"
    );
}

/// The pre-flight check and `open` agree: an AV1 source passes the check the
/// cast session runs *before* retiring the current stream, and the pipeline
/// itself opens it. A stale H.264-only gate would refuse the file here and
/// then let it through at `open` — or the reverse — and either disagreement
/// is a bug the user experiences as a cast that randomly won't start.
#[test]
fn the_pipeline_opens_an_av1_source() {
    let Some(path) = av1_source("open") else {
        eprintln!("SKIP: no ffmpeg or no AV1 encoder in this shell");
        return;
    };
    let path = path.to_str().expect("utf-8 path");
    validate_source(path).expect("AV1 must pass the pre-flight check");

    let opened = PicturePipeline::open(
        path,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: scratch("av1-open"),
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
    match opened {
        Ok(p) => {
            let (w, h) = p.dims();
            assert_eq!((w, h), (320, 180), "pipeline geometry follows the source");
        }
        Err(e) => panic!("an AV1 source must open the picture pipeline: {e:#}"),
    }
}
