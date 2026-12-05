//! Container-level AV1 support, verified against a file ffmpeg really muxed.
//!
//! The unit tests in `mp4.rs` prove the record layout on a synthetic box
//! tree; these tests prove the parser agrees with the muxer players meet:
//! ffmpeg writes `av01` + `av1C`, and puts each temporal unit in the sample
//! as native OBU framing (`obu_has_size_field` set).
//!
//! Every test here is skipped when `ffmpeg` is not on PATH.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_mux::mp4::{Codec, Mp4};

fn tool(name: &str) -> Option<String> {
    let ok = Command::new(name)
        .arg("-version")
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false);
    ok.then(|| name.to_string())
}

fn scratch(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("beadline-mux-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("create scratch dir");
    dir
}

/// A one-second, 320x180 AV1 file muxed by ffmpeg — no audio, since these
/// tests are about the video track's container plumbing.
fn mux_av1(ffmpeg: &str, path: &Path) {
    let status = Command::new(ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-y"])
        .args([
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=320x180:rate=30:duration=1",
        ])
        .args(["-c:v", "libsvtav1", "-crf", "50", "-pix_fmt", "yuv420p"])
        .arg(path)
        .status()
        .expect("run ffmpeg");
    assert!(status.success(), "ffmpeg AV1 mux failed");
}

/// Walk one sample's native OBU framing to its exact end.
///
/// Returns the OBU header bytes seen, so a caller can check the temporal
/// unit's shape. Panics on framing a decoder could not parse — that is the
/// contract these tests exist to pin down.
fn walk_obus(sample: &[u8]) -> Vec<u8> {
    fn leb128(data: &[u8], i: usize) -> (usize, usize) {
        let mut idx = i;
        let mut val = 0usize;
        let mut s = 0u32;
        loop {
            assert!(idx < data.len(), "truncated leb128 at byte {idx}");
            let byte = data[idx];
            idx += 1;
            val |= ((byte & 0x7f) as usize) << s;
            if byte & 0x80 == 0 {
                return (val, idx);
            }
            s += 7;
            assert!(s < 32, "leb128 overflow");
        }
    }

    let mut headers = Vec::new();
    let mut i = 0usize;
    while i < sample.len() {
        let header = sample[i];
        let has_ext = header & 0b100 != 0;
        let has_size = header & 0b10 != 0;
        i += 1;
        if has_ext {
            assert!(i < sample.len(), "truncated OBU extension byte");
            i += 1;
        }
        headers.push(header);
        assert!(has_size, "ffmpeg must write obu_has_size_field in samples");
        let (size, next) = leb128(sample, i);
        i = next + size;
        assert!(i <= sample.len(), "OBU body overruns the sample");
    }
    assert!(!sample.is_empty(), "a sample must not be empty");
    headers
}

#[test]
fn ffmpeg_av1_mp4_parses_to_codec_av1_with_native_obu_samples() {
    let Some(ffmpeg) = tool("ffmpeg") else {
        eprintln!("SKIP: ffmpeg not on PATH");
        return;
    };
    let dir = scratch("av1-container");
    let path = dir.join("t1.mp4");
    mux_av1(&ffmpeg, &path);

    let mp4 = Mp4::open(path.to_str().expect("utf-8 path")).expect("open");
    let video = mp4.video_track().expect("AV1 file must have a video track");

    // The codec is named and decoded-as-AV1, not carried as Other.
    let codec = mp4.video_codec().expect("video codec").clone();
    let Codec::Av1 {
        ref sequence_header,
    } = codec
    else {
        panic!("expected Codec::Av1, got {codec:?}");
    };
    assert_eq!(mp4.video_codec_name().as_deref(), Some("AV1 (av01)"));
    assert_eq!(codec.describe(), "AV1 (av01)");

    // Geometry comes from the VisualSampleEntry.
    let track = &mp4.tracks[video];
    assert_eq!((track.width, track.height), (320, 180));

    // av1C's configOBUs is what a decoder primes with: a sequence-header OBU
    // (type 1) carrying its size field.
    let header = mp4.video_header().expect("AV1 track carries av1C");
    assert_eq!(header, sequence_header.as_slice());
    let obu = header[0];
    assert_eq!(
        (obu >> 3) & 0xf,
        1,
        "configOBUs must start with a sequence header"
    );
    assert_ne!(obu & 0b10, 0, "its size field must be set");

    // Every sample is a native-OBU temporal unit a dav1d-style decoder can
    // consume without re-framing. Frame OBU (type 6) at minimum; ffmpeg may
    // repeat the sequence header in-band.
    let sample = mp4.read_sample(video, 0).expect("read sample 0");
    let types: Vec<u8> = walk_obus(&sample).iter().map(|h| (h >> 3) & 0xf).collect();
    assert!(
        types.contains(&6),
        "the first temporal unit must contain a frame OBU, got {types:?}"
    );

    // A non-first sample too: the framing must hold beyond the first AU.
    let sample = mp4.read_sample(video, 5).expect("read sample 5");
    let types: Vec<u8> = walk_obus(&sample).iter().map(|h| (h >> 3) & 0xf).collect();
    assert!(
        types.contains(&6),
        "a later temporal unit must still contain a frame OBU, got {types:?}"
    );
}
