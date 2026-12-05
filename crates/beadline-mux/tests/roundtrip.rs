//! End-to-end check against a real decoder.
//!
//! Unit tests prove the bit layout; these tests prove **ffmpeg accepts the
//! stream**: it must find an H.264 video stream, count the right number of
//! frames, and decode with no errors. The previous muxers would have failed
//! every one of these (bad CRC, broken PTS, non-advancing PCR).
//!
//! Every test here is skipped when `ffmpeg`/`ffprobe` are not on PATH, so the
//! suite still runs on a machine without the codecs.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_mux::{nal, TsMuxer};

const FPS: i64 = 30;
const FRAMES: usize = 60;

fn tool(name: &str) -> Option<String> {
    let ok = Command::new(name)
        .arg("-version")
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false);
    ok.then(|| name.to_string())
}

/// A unique scratch directory for this test.
fn scratch(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("beadline-mux-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("create scratch dir");
    dir
}

/// Encode a short H.264 Annex B stream with ffmpeg.
///
/// `-bf 0` keeps PTS == DTS, which is what an MPEG-TS PES carrying only a PTS
/// requires; `aud=1` gives a reliable access-unit boundary to split on.
fn encode_h264(ffmpeg: &str, path: &Path) {
    let status = Command::new(ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-y"])
        .args([
            "-f",
            "lavfi",
            "-i",
            "testsrc=size=320x240:rate=30:duration=2",
        ])
        .args(["-c:v", "libx264", "-preset", "ultrafast"])
        .args(["-g", "15", "-bf", "0", "-x264-params", "aud=1"])
        .args(["-f", "h264"])
        .arg(path)
        .status()
        .expect("run ffmpeg");
    assert!(status.success(), "ffmpeg encode failed");
}

/// Split an Annex B stream into access units on AUD (NAL type 9) boundaries.
fn access_units(data: &[u8]) -> Vec<Vec<u8>> {
    let mut aus: Vec<Vec<u8>> = Vec::new();
    let mut cur: Vec<u8> = Vec::new();
    for n in nal::split_annexb(data) {
        if nal::is_aud(n) && !cur.is_empty() {
            aus.push(std::mem::take(&mut cur));
        }
        nal::to_annexb(n, &mut cur);
    }
    if !cur.is_empty() {
        aus.push(cur);
    }
    aus
}

/// Mux the encoded stream into `out`, one PES per access unit.
fn mux_h264(src: &Path, out: &Path) -> usize {
    let data = std::fs::read(src).expect("read encoded stream");
    let aus = access_units(&data);
    assert!(!aus.is_empty(), "no access units found in encoded stream");

    let file = std::fs::File::create(out).expect("create output");
    let mut mux = TsMuxer::new(std::io::BufWriter::new(file));
    for (i, au) in aus.iter().enumerate() {
        let pts_us = (i as i64) * 1_000_000 / FPS;
        mux.write_sample(au, pts_us, i % 15 == 0)
            .expect("mux sample");
    }
    mux.close().expect("flush muxer");
    aus.len()
}

/// Run `ffprobe` and return its stdout (panicking on a non-zero exit).
fn probe(bin: &str, out: &Path, args: &[&str]) -> String {
    let output = Command::new(bin)
        .arg("-v")
        .arg("error")
        .args(args)
        .arg(out)
        .output()
        .expect("run ffprobe");
    assert!(
        output.status.success(),
        "ffprobe failed:\n{}\n{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8_lossy(&output.stdout).trim().to_string()
}

/// Assert the stream decodes cleanly (no errors on stderr, exit 0).
fn decodes_cleanly(ffmpeg: &str, out: &Path) {
    let output = Command::new(ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-i"])
        .arg(out)
        .args(["-f", "null", "-"])
        .output()
        .expect("run ffmpeg decode");
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(output.status.success(), "ffmpeg decode failed: {stderr}");
    assert!(
        stderr.trim().is_empty(),
        "ffmpeg reported decode errors:\n{stderr}"
    );
}

#[test]
fn muxed_stream_decodes_with_ffmpeg() {
    let (Some(ffmpeg_bin), Some(_ffprobe_bin)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("decode");
    let src = dir.join("src.h264");
    let out = dir.join("out.ts");
    encode_h264(&ffmpeg_bin, &src);
    let muxed = mux_h264(&src, &out);
    assert_eq!(muxed, FRAMES, "expected one access unit per frame");

    decodes_cleanly(&ffmpeg_bin, &out);
}

#[test]
fn ffprobe_sees_an_h264_stream_with_the_right_geometry_and_frames() {
    let (Some(ffmpeg_bin), Some(ffprobe_bin)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("probe");
    let src = dir.join("src.h264");
    let out = dir.join("out.ts");
    encode_h264(&ffmpeg_bin, &src);
    mux_h264(&src, &out);

    let info = probe(
        &ffprobe_bin,
        &out,
        &[
            "-select_streams",
            "v:0",
            "-count_frames",
            "-show_entries",
            "stream=codec_name,width,height,nb_read_frames",
            "-of",
            "default=noprint_wrappers=1",
        ],
    );
    let field = |key: &str| -> String {
        info.lines()
            .find_map(|l| l.strip_prefix(&format!("{key}=")))
            .unwrap_or_else(|| panic!("{key} missing in:\n{info}"))
            .to_string()
    };

    assert_eq!(field("codec_name"), "h264");
    assert_eq!(field("width"), "320");
    assert_eq!(field("height"), "240");
    assert_eq!(field("nb_read_frames"), FRAMES.to_string());
}

#[test]
fn ffprobe_reports_a_plausible_duration() {
    let (Some(ffmpeg_bin), Some(ffprobe_bin)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("duration");
    let src = dir.join("src.h264");
    let out = dir.join("out.ts");
    encode_h264(&ffmpeg_bin, &src);
    mux_h264(&src, &out);

    let dur: f64 = probe(
        &ffprobe_bin,
        &out,
        &["-show_entries", "format=duration", "-of", "csv=p=0"],
    )
    .parse()
    .expect("duration is a number");

    // 60 frames at 30 fps -> ~2 s. The old muxer reported 0 because its PCR
    // never advanced.
    assert!(
        (1.5..2.5).contains(&dur),
        "duration {dur}s outside 1.5..2.5 s"
    );
}

#[test]
fn continuous_stream_has_no_continuity_counter_errors() {
    let (Some(ffmpeg_bin), Some(ffprobe_bin)) = (tool("ffmpeg"), tool("ffprobe")) else {
        eprintln!("skipped: ffmpeg/ffprobe not on PATH");
        return;
    };

    let dir = scratch("cc");
    let src = dir.join("src.h264");
    let out = dir.join("out.ts");
    encode_h264(&ffmpeg_bin, &src);
    mux_h264(&src, &out);

    // ffprobe logs continuity counter errors at -v warning; capture them.
    let output = Command::new(&ffprobe_bin)
        .args(["-v", "warning", "-show_packets", "-of", "compact=p=0:nk=1"])
        .arg(&out)
        .output()
        .expect("run ffprobe");
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        !stderr.to_lowercase().contains("continuity"),
        "continuity counter errors:\n{stderr}"
    );
    assert!(output.status.success(), "ffprobe failed: {stderr}");
}
