//! The production byte path end to end: real `openh264` encoder → real TS
//! muxer → `ffprobe`/`ffmpeg`.
//!
//! This is the test that would have caught both old muxers. It proves the
//! bytes actually produced by `H264Encoder` — its real NAL framing, its real
//! SPS/PPS delivery, its real timestamp cadence — survive muxing and decode.
//! The synthetic-fixture tests in `beadline-mux` cannot substitute for this,
//! because they cannot tell us what `openh264` hands us.
//!
//! Skipped when `ffmpeg`/`ffprobe` are not on PATH.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_capture::encoder::H264Encoder;
use beadline_mux::TsMuxer;

const WIDTH: u32 = 320;
const HEIGHT: u32 = 240;
const FPS: u32 = 30;
const FRAMES: usize = 60;

fn tool(name: &str) -> Option<String> {
    Command::new(name)
        .arg("-version")
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|_| name.to_string())
}

fn scratch(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("beadline-capture-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("create scratch dir");
    dir
}

/// Encode `FRAMES` BGRA frames and mux them, exactly as `capture::tick` does.
///
/// Returns the output path and how many frames the encoder actually emitted.
fn encode_and_mux(dir: &Path) -> (PathBuf, usize, Vec<usize>) {
    let out = dir.join("out.ts");
    let mut encoder = H264Encoder::new(WIDTH, HEIGHT, FPS).expect("create encoder");
    let file = std::fs::File::create(&out).expect("create output");
    let mut mux = TsMuxer::new(std::io::BufWriter::new(file));

    let frame_bytes = (WIDTH * HEIGHT * 4) as usize;
    let mut written = 0usize;
    let mut sizes = Vec::new();

    for i in 0..FRAMES {
        // A frame that actually changes, so the encoder has inter frames too.
        let mut bgra = vec![0u8; frame_bytes];
        let v = ((i * 7) % 256) as u8;
        for px in bgra.chunks_exact_mut(4) {
            px[0] = v;
            px[1] = 255 - v;
            px[2] = (i as u8).wrapping_mul(3);
            px[3] = 255;
        }

        let Some(frame) = encoder.encode(&bgra).expect("encode frame") else {
            continue;
        };
        let pts_us = (i as i64) * 1_000_000 / i64::from(FPS);
        sizes.push(frame.data.len());
        mux.write_sample(&frame.data, pts_us, frame.is_keyframe)
            .expect("mux frame");
        written += 1;
    }
    mux.close().expect("flush muxer");
    (out, written, sizes)
}

#[test]
fn openh264_output_decodes_with_ffmpeg() {
    let (Some(ffmpeg), Some(ffprobe)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("prod");
    let (out, written, sizes) = encode_and_mux(&dir);
    assert!(written > 0, "encoder produced no frames");
    assert!(
        sizes.iter().any(|&s| s > 0),
        "encoder produced only empty access units"
    );

    // ffprobe must find H.264 and count the frames back — a broken PTS, a
    // non-advancing PCR or a bad CRC all show up here.
    let info = Command::new(&ffprobe)
        .args(["-v", "error", "-select_streams", "v:0", "-count_frames"])
        .args([
            "-show_entries",
            "stream=codec_name,width,height,nb_read_frames",
            "-of",
            "default=noprint_wrappers=1",
        ])
        .arg(&out)
        .output()
        .expect("run ffprobe");
    let stdout = String::from_utf8_lossy(&info.stdout);
    let stderr = String::from_utf8_lossy(&info.stderr);
    assert!(info.status.success(), "ffprobe failed:\n{stdout}\n{stderr}");

    let field = |key: &str| -> String {
        stdout
            .lines()
            .find_map(|l| l.strip_prefix(&format!("{key}=")))
            .unwrap_or_else(|| panic!("{key} missing in:\n{stdout}"))
            .to_string()
    };
    assert_eq!(field("codec_name"), "h264");
    assert_eq!(field("width"), WIDTH.to_string());
    assert_eq!(field("height"), HEIGHT.to_string());
    assert_eq!(
        field("nb_read_frames"),
        written.to_string(),
        "ffprobe could not count the frames — stream is malformed\n{stdout}"
    );

    // A full decode must be silent.
    let decode = Command::new(&ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-i"])
        .arg(&out)
        .args(["-f", "null", "-"])
        .output()
        .expect("run ffmpeg decode");
    let decode_err = String::from_utf8_lossy(&decode.stderr);
    assert!(decode.status.success(), "decode failed: {decode_err}");
    assert!(decode_err.trim().is_empty(), "decode errors:\n{decode_err}");

    // Duration must track the frames we fed in (~2 s at 30 fps).
    let dur_out = Command::new(&ffprobe)
        .args([
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "csv=p=0",
        ])
        .arg(&out)
        .output()
        .expect("run ffprobe");
    let dur: f64 = String::from_utf8_lossy(&dur_out.stdout)
        .trim()
        .parse()
        .expect("duration is a number");
    assert!(
        (1.5..2.5).contains(&dur),
        "duration {dur}s outside 1.5..2.5 s"
    );
}

#[test]
fn openh264_access_units_are_decodable_input_for_the_muxer() {
    // Guards the encoder/muxer contract: the muxer's normalisation must cope
    // with whatever framing `openh264` actually emits, so assert the muxer can
    // find an IDR and a parameter set in a real access unit.
    let mut encoder = H264Encoder::new(WIDTH, HEIGHT, FPS).expect("create encoder");
    let mut sps_seen = false;
    let mut idr_seen = false;

    let frame_bytes = (WIDTH * HEIGHT * 4) as usize;
    for _ in 0..FRAMES {
        let bgra = vec![0xA0u8; frame_bytes];
        let Some(frame) = encoder.encode(&bgra).expect("encode frame") else {
            continue;
        };
        if frame.is_keyframe {
            let types: Vec<u8> = beadline_mux::nal::split(&frame.data)
                .iter()
                .filter_map(|n| beadline_mux::nal::nal_type(n))
                .collect();
            if types.contains(&7) {
                sps_seen = true;
            }
            if types.contains(&5) {
                idr_seen = true;
            }
        }
    }
    assert!(sps_seen, "openh264 never emitted an SPS in-band");
    assert!(
        idr_seen,
        "openh264 never emitted an IDR — keyframe cadence broken"
    );
}

/// Keyframe spacing as it actually lands in the recorded `.ts`.
///
/// The renderer joining a stream mid-flight can only start decoding at a
/// keyframe, so this gap is what bounds how fast it picks up a change
/// (requirement 5's N = 1000 ms). Checked through the *muxed* file rather
/// than only at the encoder, because `ffprobe` is a real demuxer: it proves
/// the spacing survives `TsMuxer`'s PAT/PMT and random-access signalling.
///
/// Requires `ffmpeg`/`ffprobe` on PATH.
#[test]
fn recorded_ts_exposes_a_keyframe_at_most_every_second() {
    let (Some(_ffmpeg), Some(ffprobe)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("keyframes");
    let (out, written, _sizes) = encode_and_mux(&dir);
    assert!(
        written > FPS as usize,
        "need more than one second of frames to test cadence"
    );

    let info = Command::new(&ffprobe)
        .args(["-v", "error", "-select_streams", "v:0", "-show_frames"])
        .args(["-show_entries", "frame=key_frame", "-of", "csv=p=0"])
        .arg(&out)
        .output()
        .expect("run ffprobe");
    assert!(
        info.status.success(),
        "ffprobe failed:\n{}",
        String::from_utf8_lossy(&info.stderr)
    );

    let flags: Vec<u8> = String::from_utf8_lossy(&info.stdout)
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .map(|l| l.parse::<u8>().expect("key_frame flag is 0 or 1"))
        .collect();

    assert_eq!(
        flags.len(),
        written,
        "ffprobe saw {} frames, the muxer wrote {written}",
        flags.len()
    );

    let keyframe_indices: Vec<usize> = flags
        .iter()
        .enumerate()
        .filter_map(|(i, &k)| (k == 1).then_some(i))
        .collect();

    assert!(
        !keyframe_indices.is_empty(),
        "no keyframes in the recorded stream — a renderer could never start decoding"
    );
    assert_eq!(keyframe_indices[0], 0, "the stream must open on a keyframe");

    let max_gap = keyframe_indices
        .windows(2)
        .map(|w| w[1] - w[0])
        .chain(std::iter::once(
            written - 1 - keyframe_indices.last().unwrap(),
        ))
        .max()
        .unwrap_or(0);

    assert!(
        max_gap <= FPS as usize,
        "largest gap between keyframes in the recorded .ts was {max_gap} frames \
         (> {FPS} = 1 s); a renderer joining the stream would wait longer than \
         requirement 5 allows. keyframes at {keyframe_indices:?}"
    );
}

/// Colours must survive the encode path unchanged.
///
/// Requirement 1 says the picture shows the *same colours* as the in-app
/// display. `LyricRenderer::render_frame` hands the encoder tiny-skia's
/// **RGBA** bytes (`Pixmap::data()` is documented `Byteorder: RGBA`), but
/// `BgraSliceU8` is documented `[BGRA BGRA ...]`. Feeding one into the other
/// without conversion swaps R and B: screen mode's default yellow `done`
/// colour would reach the picture as cyan, and rolling mode's cyan as yellow.
///
/// This test feeds the encoder exactly what `capture::tick` feeds it — RGBA —
/// and asserts the decoded pixel is still red.
///
/// **`diagnostic only — not a deliverable`.** It verifies colour fidelity of
/// the encode path; it says nothing about requirement 1 as a whole (the cast
/// stream carries no lyric layer at all).
///
/// Requires `ffmpeg` on PATH.
#[test]
fn encoded_frames_preserve_rendered_colours() {
    let (Some(ffmpeg), Some(_ffprobe)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("colours");
    let out = dir.join("solid.ts");

    // Pure red in RGBA — the byte order `render_frame` actually produces.
    const RED_RGBA: [u8; 4] = [255, 0, 0, 255];

    let mut encoder = H264Encoder::new(WIDTH, HEIGHT, FPS).expect("create encoder");
    let file = std::fs::File::create(&out).expect("create output");
    let mut mux = TsMuxer::new(std::io::BufWriter::new(file));

    let px_count = (WIDTH * HEIGHT) as usize;
    let mut rgba = Vec::with_capacity(px_count * 4);
    for _ in 0..px_count {
        rgba.extend_from_slice(&RED_RGBA);
    }

    let mut written = 0usize;
    for i in 0..FPS {
        // Identical call shape to `capture::tick`.
        let Some(frame) = encoder.encode(&rgba).expect("encode frame") else {
            continue;
        };
        let pts_us = (i as i64) * 1_000_000 / i64::from(FPS);
        mux.write_sample(&frame.data, pts_us, frame.is_keyframe)
            .expect("mux frame");
        written += 1;
    }
    mux.close().expect("flush muxer");
    assert!(written > 0, "encoder produced no frames");

    // Decode the first frame back to raw RGB.
    let raw = dir.join("solid.raw");
    let decode = Command::new(&ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-i"])
        .arg(&out)
        .args(["-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24"])
        .arg(&raw)
        .output()
        .expect("run ffmpeg");
    assert!(
        decode.status.success(),
        "ffmpeg failed: {}",
        String::from_utf8_lossy(&decode.stderr)
    );

    let bytes = std::fs::read(&raw).expect("read decoded frame");
    assert!(bytes.len() >= 3, "decoded frame is empty");
    let (r, g, b) = (bytes[0], bytes[1], bytes[2]);
    eprintln!("fed RGBA(255,0,0) -> decoded RGB({r},{g},{b})");

    assert!(
        r > 180 && g < 90 && b < 90,
        "colour channels are wrong: fed pure red RGBA(255,0,0), decoded \
         RGB({r},{g},{b}). If this reads RGB(0,0,255) the R and B channels \
         are swapped — `render_frame` emits RGBA but the encoder reads BGRA, \
         so every lyric colour in the picture is wrong"
    );
}
