//! End-to-end: source file → composite → HLS, then **decode what was
//! served** and check the lyric layer survived.
//!
//! This is the requirement 1 content check for the picture pipeline. It is
//! deliberately split into two independent halves:
//!
//! * the *renderer* half — that Rust's lyric layer equals Flutter's — is
//!   already proven by the `lyric_fidelity` gate (IoU ≈ 0.93), and this test
//!   does not repeat it;
//! * this test proves the *pipeline* does not damage that layer on its way
//!   through decode → composite → encode → mux → segment → decode.
//!
//! Expected frames are produced in-process from the same renderer and the
//! same source decoder, so the comparison isolates pipeline damage alone.
//!
//! Two H.264 sources get the full treatment, because the real world ships
//! both, and then the AV1 shape:
//!
//! * the fixture — Constrained Baseline, no reordering;
//! * a generated High-profile B-frame file — the default shape of every
//!   common encoder, and the one that used to die in the decoder with
//!   `PrefetchPic ERROR, pSps->iNumRefFrames:4` → `dsOutOfMemory`;
//! * a generated AV1 file — input codec ≠ output codec by design: rav1d
//!   decodes it, the burned picture leaves as H.264 for the black box.
//!
//! The last case is audio-only: a FLAC accompaniment (the shape the phone
//! hands over in accompaniment mode) must replace the video's own track in
//! what the TV plays. It runs the whole content contract above *and* proves
//! the tone that survives is the accompaniment's, not the video's.
//!
//! The decode half needs `ffmpeg`, which exists only in the dev shell — a
//! KTV room has no ffmpeg, and this test is a verification tool, not a
//! deliverable. Without it the muxing half still runs.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_capture::renderer::Layout;
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};
use std::sync::{Arc, Mutex};

mod common;
use common::*;

/// Positions to inspect, in seconds — inside the fixture's 6 s.
const PROBES: [f64; 3] = [1.0, 3.0, 5.0];

#[test]
fn pipeline_produces_a_playable_playlist_with_the_lyric_layer_intact() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    produce_and_verify(Path::new(FIXTURE), scratch("run"));
}

/// A mid-song start is produced by the pipeline, not by asking the renderer
/// to seek into a growing playlist. The first segment must begin at the
/// requested source position and still open on a picture a client can enter.
///
/// This is the cast-resume path: the app is at 3:20, the TV has never
/// produced a segment beyond the start of the song, and `Seek` on the
/// renderer is silently ignored for a target the playlist does not contain.
#[test]
fn a_source_taller_than_the_requested_height_is_downscaled() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    let out = scratch("downscale");
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let mut pipeline = PicturePipeline::open(
        FIXTURE,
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
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            output_height: Some(180),
        },
        live,
    )
    .expect("open with a 180p ceiling");

    let (width, height) = pipeline.dims();
    assert_eq!(
        height, 180,
        "the requested ceiling must be the output height"
    );
    assert!(width < 640, "a 360p source must not stay full width");
    assert_eq!(width % 2, 0, "H.264 needs even output dimensions");
    assert_eq!(height % 2, 0, "H.264 needs even output dimensions");

    let stats = pipeline.run().expect("run the downscaled stream");
    assert!(stats.frames > 0 && stats.segments > 0);

    // The served segment, not just the configured encoder, must carry the
    // smaller picture: this is the file the TV actually fetches.
    if have("ffprobe") {
        let segment = out.join("seg00000.ts");
        let probe = Command::new("ffprobe")
            .args([
                "-v",
                "error",
                "-select_streams",
                "v:0",
                "-show_entries",
                "stream=width,height",
                "-of",
                "csv=p=0",
            ])
            .arg(&segment)
            .output()
            .expect("ffprobe first downscaled segment");
        let text = String::from_utf8_lossy(&probe.stdout);
        assert_eq!(
            text.lines().next().unwrap_or("").trim(),
            "320,180",
            "the TV must receive the downscaled picture, not the source size"
        );
    }
}

#[test]
fn a_mid_song_start_begins_at_the_requested_position() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffprobe") {
        eprintln!("SKIP: ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("start-at");
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    let mut pipeline = PicturePipeline::open(
        FIXTURE,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 2_500,
            out_dir: out.clone(),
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
    .expect("open at 2.5s");

    let stats = pipeline.run().expect("run");
    println!(
        "start-at: {} frames, {} segments, {:.3}s media",
        stats.frames, stats.segments, stats.media_seconds
    );
    assert!(
        (stats.media_seconds - 3.5).abs() < 0.15,
        "a 2.5s start on a 6s source must produce ~3.5s, got {:.3}s",
        stats.media_seconds
    );
    assert!(
        stats.frames > 80 && stats.frames < 130,
        "expected ~105 frames after the skipped 2.5s, got {}",
        stats.frames
    );

    // The first segment has to open on a keyframe: a renderer entering a
    // growing stream can start only there. `-show_entries packet` prints
    // `pts_time,flags`, with `K` marking a keyframe. The muxer anchors the
    // first timestamp at zero by design, so the *content* starts at 2.5s
    // while the stream clock starts at 0; the cast status adds the offset.
    let first = out.join("seg00000.ts");
    let probe = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "packet=pts_time,flags",
            "-of",
            "csv=p=0",
        ])
        .arg(&first)
        .output()
        .expect("ffprobe first segment");
    assert!(
        probe.status.success(),
        "ffprobe could not read {}: {}",
        first.display(),
        String::from_utf8_lossy(&probe.stderr)
    );
    let text = String::from_utf8_lossy(&probe.stdout);
    let first_packet = text.lines().next().unwrap_or_default();
    assert!(
        first_packet.contains('K'),
        "segment 0 does not begin on a keyframe: {first_packet:?}"
    );
    let pts: f64 = first_packet
        .split(',')
        .next()
        .and_then(|v| v.parse().ok())
        .unwrap_or(-1.0);
    assert!(
        pts.abs() < 0.001,
        "the muxer anchors the stream clock at zero, got first pts {pts}"
    );
}

/// A source offset is a *display* timeline shift, not a license to start the
/// audio at a different song time. Starting at display 2.5 s with a -1 s
/// picture offset must land the picture at source 3.5 s while the audio still
/// begins at 2.5 s, and both muxed streams must begin at stream zero.
#[test]
fn a_source_offset_keeps_picture_and_audio_on_the_same_display_clock() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffprobe") {
        eprintln!("SKIP: ffprobe not on PATH (dev shell only)");
        return;
    }
    let out = scratch("start-offset");
    let mut pipeline = PicturePipeline::open(
        FIXTURE,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: -1_000,
            start_at_ms: 2_500,
            out_dir: out.clone(),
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
        Arc::new(Mutex::new(LiveStyle::default())),
    )
    .expect("open at display 2.5s with a -1s picture offset");

    assert_eq!(pipeline.start_position_ms(), 2_500);
    assert!(
        (pipeline.end_position_ms() - 5_000).abs() <= 50,
        "display end should be the last source frame (5 s) after the offset, got {}",
        pipeline.end_position_ms()
    );
    let stats = pipeline.run().expect("run");
    println!(
        "offset start: {} frames, {} segments, {:.3}s media",
        stats.frames, stats.segments, stats.media_seconds
    );
    assert!(
        (stats.media_seconds - 2.5).abs() < 0.15,
        "display 2.5s..5s is 2.5s of tail, got {:.3}s",
        stats.media_seconds
    );

    // Both streams are rebased onto the display clock, so the first packet
    // of each must be at (or within one AAC frame of) zero.
    for stream in ["v:0", "a:0"] {
        let probe = Command::new("ffprobe")
            .args([
                "-v",
                "error",
                "-select_streams",
                stream,
                "-show_entries",
                "packet=pts_time,flags",
                "-of",
                "csv=p=0",
            ])
            .arg(out.join("seg00000.ts"))
            .output()
            .expect("ffprobe first segment");
        assert!(
            probe.status.success(),
            "ffprobe {stream} failed: {}",
            String::from_utf8_lossy(&probe.stderr)
        );
        let text = String::from_utf8_lossy(&probe.stdout);
        let first = text.lines().next().unwrap_or_default();
        assert!(!first.is_empty(), "no {stream} packet in segment 0");
        if stream == "v:0" {
            assert!(
                first.contains('K'),
                "offset start must still open on a keyframe: {first:?}"
            );
        }
        let pts: f64 = first
            .split(',')
            .next()
            .and_then(|v| v.parse().ok())
            .unwrap_or(-1.0);
        assert!(
            pts.abs() < 0.05,
            "{stream} must start on the display clock, got pts {pts}"
        );
    }

    // The first segment must not stuff the whole offset's worth of audio
    // ahead of the picture: both streams are cut at the same display second.
    let probe = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "stream=codec_type,duration",
            "-of",
            "csv=p=0",
        ])
        .arg(out.join("seg00000.ts"))
        .output()
        .expect("ffprobe segment durations");
    let text = String::from_utf8_lossy(&probe.stdout);
    let duration = |kind: &str| -> f64 {
        text.lines()
            .find_map(|l| {
                let (k, d) = l.split_once(',')?;
                (k == kind).then(|| d.parse().ok()).flatten()
            })
            .unwrap_or(-1.0)
    };
    let (video, audio) = (duration("video"), duration("audio"));
    assert!(
        video > 0.0 && (audio - video).abs() < 0.1,
        "segment 0 must align audio and picture, got video {video}s, audio {audio}s"
    );
}

/// Sum of the playlist's declared segment durations.
fn playlist_seconds(path: &Path) -> f64 {
    std::fs::read_to_string(path)
        .unwrap_or_else(|e| panic!("read {}: {e}", path.display()))
        .lines()
        .filter_map(|line| line.strip_prefix("#EXTINF:"))
        .filter_map(|value| value.split(',').next())
        .filter_map(|value| value.parse::<f64>().ok())
        .sum()
}

/// A producer stopped between segments must close its playlist where
/// production actually got to — not at the source's end.
///
/// `run_paced` calls `finish()` on both of its exits: the source running out
/// and a stop flag raised by a retire (song change, seek, teardown). The
/// source's end is a constant of the file, so using it for the final cut made
/// every stopped stream mux the rest of the song's *audio* into one segment
/// and declare that segment's duration as the whole remaining song. A
/// renderer still reading that playlist then sits on a segment that lasts
/// minutes and stops — reproduced on a device, where a cast retired three
/// seconds in served `#EXTINF:194.440` + `ENDLIST`.
#[test]
fn a_stopped_run_ends_where_production_stopped_not_at_the_source_end() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    let out = scratch("stopped-early");
    let mut pipeline = PicturePipeline::open(
        FIXTURE,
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
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        Arc::new(Mutex::new(LiveStyle::default())),
    )
    .expect("open");

    // Two seconds of the six-second fixture, then the stop path `run_paced`
    // takes when its flag is raised: `finish()` with the source unfinished.
    let mut framed = 0;
    for _ in 0..60 {
        if !pipeline.step().expect("step") {
            break;
        }
        framed += 1;
    }
    let stats = pipeline.finish().expect("finish");
    println!(
        "stopped early: {framed} steps, {} frames, {} segments, {:.3}s media",
        stats.frames, stats.segments, stats.media_seconds
    );

    let source_seconds = 6.0;
    assert!(
        (stats.media_seconds - 2.0).abs() < 0.4,
        "a run stopped after ~2s of a {source_seconds}s source must report what it \
         produced, got {:.3}s",
        stats.media_seconds
    );
    let playlist = playlist_seconds(&out.join("index.m3u8"));
    assert!(
        (playlist - stats.media_seconds).abs() < 0.3,
        "the playlist must declare the produced span ({:.3}s), got {playlist:.3}s",
        stats.media_seconds
    );
    assert!(
        playlist < source_seconds - 1.0,
        "the final segment must not absorb the rest of the song: playlist is {playlist:.3}s \
         for a {source_seconds}s source"
    );
}

/// The B-frame shape: High profile, `has_b_frames ≥ 1` — what `ffmpeg`,
/// x264, hardware encoders and virtually every real file produce by default.
///
/// Before the flush-policy fix this source killed the decoder at access unit
/// 9 with `dsOutOfMemory (16384)`; now it must satisfy every guarantee the
/// baseline fixture does, because a KTV room's files are overwhelmingly of
/// this kind (requirement 1 and 5 apply to them too).
#[test]
fn a_b_frame_source_produces_the_same_guarantees() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("bframe-source");
    let src = dir.join("src.mp4");
    if !build_b_frame_source(&src) {
        eprintln!("SKIP: ffmpeg could not build the B-frame source");
        return;
    }
    if !has_b_frames(&src) {
        eprintln!("SKIP: generated source unexpectedly has no B-frames — not a valid trial");
        return;
    }
    produce_and_verify(&src, scratch("bframe-run"));
}

/// The AV1 shape: an `av01` track with its `av1C` header — decoded by
/// rav1d, burned with the lyric layer, re-encoded as H.264 for the TV.
///
/// Input codec ≠ output codec is the design, not an accident: the black box
/// must only ever see H.264 (requirement 4), while the *source* the user
/// picked may be anything we can decode (requirement 3).
#[test]
fn an_av1_source_produces_the_same_guarantees() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("av1-source");
    let src = dir.join("src.mp4");
    if !build_av1_source(&src) {
        eprintln!("SKIP: ffmpeg could not build the AV1 source");
        return;
    }
    // Guard: if this parses as anything but av01+av1C, `produce_and_verify`
    // would exercise a refusal path and prove nothing about AV1 decode —
    // `av1_container` owns the parsing guarantee, this just refuses to run
    // an empty trial.
    let probe = beadline_mux::mp4::Mp4::open(src.to_str().expect("utf8 path"))
        .expect("open generated AV1 source");
    match probe.video_codec() {
        Some(beadline_mux::mp4::Codec::Av1 { .. }) => {}
        other => panic!(
            "generated source must parse as AV1 with a usable av1C, got {other:?} — \
             see the av1_container test"
        ),
    }
    produce_and_verify(&src, scratch("av1-run"));
}

/// The AV1 builder lives in `common`: the style-change test (requirement 3)
/// must exercise the *same* AV1 source shape this test proves requirement 1
/// with, so a divergence between the two would be invisible.
fn has_b_frames(path: &Path) -> bool {
    Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-select_streams",
            "v",
            "-show_entries",
            "stream=has_b_frames",
        ])
        .args(["-of", "csv=p=0"])
        .arg(path)
        .output()
        .ok()
        .map(|o| {
            String::from_utf8_lossy(&o.stdout)
                .trim()
                .parse::<u64>()
                .unwrap_or(0)
                > 0
        })
        .unwrap_or(false)
}

/// Requirement 1's audio half: with an accompaniment file, the TV must hear
/// *that* track, not the video's own audio.
///
/// The failure that started this work was a FLAC accompaniment refused as
/// "no moov box"; the fix transcodes it. The fixture's own track is a 440 Hz
/// sine, so an 880 Hz FLAC makes the outcome unmistakable: after transcode →
/// mux → segment → decode, the 880 must dominate and the 440 must be gone.
/// Running the full content contract as well proves the substitution did not
/// disturb the picture — requirement 1 is one display, not two halves.
#[test]
fn pipeline_serves_the_flac_accompaniment_instead_of_the_video_audio() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffmpeg") {
        eprintln!("SKIP: no ffmpeg to build and decode the audio fixture");
        return;
    }
    let out = scratch("accomp");
    let flac = out.join("accompaniment.flac");
    assert!(
        build_tone_flac(&flac, 880.0),
        "ffmpeg could not build the FLAC accompaniment"
    );

    produce_and_verify_with(Path::new(FIXTURE), out.clone(), Some(&flac));

    let pcm = decode_served_audio(&out).expect("decode the audio we served");
    let own = tone_amplitude(&pcm, 440.0);
    let accompaniment = tone_amplitude(&pcm, 880.0);
    println!(
        "served audio tone amplitude: 440 Hz (video's own) {own:.4},          880 Hz (accompaniment) {accompaniment:.4}"
    );
    assert!(
        accompaniment > 0.1,
        "the accompaniment's 880 Hz tone is missing from what we served \
         (amplitude {accompaniment:.4}); the TV would play the wrong track"
    );
    assert!(
        accompaniment > 20.0 * own,
        "the video's own 440 Hz track leaked through alongside the accompaniment \
         (440 {own:.4}, 880 {accompaniment:.4})"
    );
}

/// A 6 s FLAC sine at `freq` — the accompaniment a KTV file ships as, and
/// the exact input the cast path used to refuse.
fn build_tone_flac(dst: &Path, freq: f64) -> bool {
    Command::new("ffmpeg")
        .args(["-y", "-v", "error", "-f", "lavfi", "-i"])
        .arg(format!(
            "sine=frequency={freq}:duration=6:sample_rate=44100"
        ))
        .args(["-c:a", "flac"])
        .arg(dst)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// Decode the stream's first audio track to mono 48 kHz `f32` PCM.
fn decode_served_audio(dir: &Path) -> Option<Vec<f32>> {
    let out = Command::new("ffmpeg")
        .args(["-v", "error", "-i"])
        .arg(dir.join("index.m3u8"))
        .args([
            "-map", "0:a:0", "-ac", "1", "-ar", "48000", "-f", "f32le", "-",
        ])
        .output()
        .ok()?;
    if !out.status.success() || out.stdout.is_empty() {
        eprintln!(
            "ffmpeg audio decode failed: {}",
            String::from_utf8_lossy(&out.stderr)
        );
        return None;
    }
    Some(
        out.stdout
            .chunks_exact(4)
            .map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]]))
            .collect(),
    )
}

/// Amplitude of a pure `freq` tone in `pcm`.
///
/// The window is an integer number of cycles at 48 kHz, so a present tone
/// integrates to its own amplitude and an absent one integrates to noise.
fn tone_amplitude(pcm: &[f32], freq: f64) -> f64 {
    const RATE: f64 = 48_000.0;
    let skip = RATE as usize; // past the AAC decoder's first frame
    let frames = ((2.0 * RATE) / freq).floor() * freq; // whole cycles
    let n = (frames as usize).min(pcm.len().saturating_sub(skip));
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

/// The whole contract, against either source: publish-early playlist,
/// RTF > 1 in release, every segment listed, audio present, and the lyric
/// layer undamaged at the probe positions.
fn produce_and_verify(source: &Path, out: PathBuf) {
    produce_and_verify_with(source, out, None);
}

fn produce_and_verify_with(source: &Path, out: PathBuf, accompaniment: Option<&Path>) {
    let source = source.to_str().expect("utf8 path");
    let font_bytes = font();
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));

    let mut pipeline = PicturePipeline::open(
        source,
        doc(),
        Options {
            font_data: font_bytes.clone(),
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

    // Requirement 2: a valid playlist exists before any frame is produced.
    let early = std::fs::read_to_string(out.join("index.m3u8")).expect("early playlist");
    assert!(
        early.starts_with("#EXTM3U"),
        "playlist must publish at open: {early}"
    );

    let stats = pipeline.run().expect("run");
    println!(
        "pipeline: {} frames, {} segments, {:.3}s media in {:.3}s wall → RTF {:.1}x",
        stats.frames, stats.segments, stats.media_seconds, stats.wall_seconds, stats.rtf
    );

    assert!(
        stats.frames > 150,
        "expected the whole 6 s source, got {}",
        stats.frames
    );
    assert!(
        stats.segments >= 4,
        "1 s segments over 6 s, got {}",
        stats.segments
    );
    // Requirement 5's real-time factor applies to the build that ships, so
    // the claim is only asserted against an optimised binary: a debug build
    // runs this loop at roughly one-tenth speed and would report ~1.0x for
    // reasons that have nothing to do with the pipeline.
    if cfg!(debug_assertions) {
        println!(
            "RTF assertion skipped: debug build measures {:.1}x; requirement 5 is \
             verified with `cargo test --release -p beadline-picture`",
            stats.rtf
        );
        assert!(
            stats.rtf > 0.5,
            "even a debug build should not fall below half speed, got {:.2}x",
            stats.rtf
        );
    } else {
        assert!(
            stats.rtf > 1.0,
            "requirement 5 needs more than one second of content per wall second, got {:.2}x",
            stats.rtf
        );
    }

    let playlist = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist");
    assert!(
        playlist.contains("#EXT-X-ENDLIST"),
        "a finished stream must be marked complete: {playlist}"
    );
    let segs = playlist.matches("#EXTINF").count();
    assert_eq!(
        segs, stats.segments as usize,
        "playlist lists every segment"
    );

    // The stream must open with picture, not an audio-only stub: a renderer
    // starting on an `EXTINF:0.000` segment carrying no video packet and no
    // PCR (the muxer clocks the stream only on video packets) never reaches
    // PLAYING. Proven against a real TV — it played this very content the
    // moment the stub segment was dropped from the playlist. Structural, so
    // it runs with or without ffmpeg.
    {
        let lines: Vec<&str> = playlist.lines().collect();
        let mut durations: Vec<f64> = Vec::new();
        let mut first_seg: Option<&str> = None;
        for (n, line) in lines.iter().enumerate() {
            if let Some(rest) = line.strip_prefix("#EXTINF:") {
                let dur: f64 = rest.trim_end_matches(',').parse().unwrap_or(-1.0);
                durations.push(dur);
                if first_seg.is_none() {
                    first_seg = lines.get(n + 1).copied();
                }
            }
        }
        assert!(
            !durations.is_empty(),
            "no segments in playlist:\n{playlist}"
        );
        assert!(
            durations.iter().all(|d| *d > 0.0),
            "zero-duration segment in playlist: {durations:?}"
        );
        let name = first_seg.expect("playlist lists a first segment");
        let bytes = std::fs::read(out.join(name)).expect("read first segment");
        let video_pid_seen = bytes.chunks_exact(188).any(|pkt| {
            pkt[0] == 0x47 && {
                let pid = (((pkt[1] as u16) & 0x1f) << 8) | pkt[2] as u16;
                pid == 256 // muxer VIDEO_PID
            }
        });
        assert!(
            video_pid_seen,
            "first segment {name} carries no video — a renderer cannot start on it"
        );
    }

    if !have("ffmpeg") {
        eprintln!("SKIP decode half: ffmpeg not on PATH (dev shell only)");
        return;
    }

    if let Some(o) = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=nw=1:nk=1",
        ])
        .arg(out.join("index.m3u8"))
        .output()
        .ok()
    {
        println!(
            "ffprobe duration = {:?}",
            String::from_utf8_lossy(&o.stdout)
        );
    }

    // The phone pauses its own engine while casting, so the TV is the only
    // thing making sound: a stream without an audio track means a silent room.
    let streams = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "stream=codec_type,codec_name",
        ])
        .args(["-of", "csv=p=0"])
        .arg(out.join("index.m3u8"))
        .output()
        .expect("ffprobe streams");
    let streams = String::from_utf8_lossy(&streams.stdout);
    println!("ffprobe streams:\n{streams}");
    assert!(
        streams.contains("video") && streams.contains("h264"),
        "no video stream in what we served:\n{streams}"
    );
    assert!(
        streams.contains("audio") && streams.contains("aac"),
        "no audio stream in what we served — the TV would be silent:\n{streams}"
    );

    let (w, h) = pipeline.dims();
    for t in PROBES {
        let Some(expected) = expected_frame_with(source, t, Layout::Screen) else {
            eprintln!("SKIP probe {t}: could not build expected frame");
            continue;
        };
        let Some(actual) = decode_served(&out, t, w, h) else {
            panic!("ffmpeg could not decode the frame we served at {t}s");
        };
        // Whole-frame error: the background must not be wrecked either.
        let all = mae(&expected.0, &actual);
        // Error over the pixels the lyric layer actually touched — the part
        // requirement 1 is about.
        let lyrics = lyric_layer_with(expected.3, w, h, &font_bytes, Layout::Screen);
        let (mut lyric_sum, mut lyric_n) = (0u64, 0u64);
        for (i, l) in lyrics.chunks_exact(4).enumerate() {
            if l[3] > 0 {
                for c in 0..3 {
                    lyric_sum +=
                        (expected.0[i * 4 + c] as i64 - actual[i * 4 + c] as i64).unsigned_abs();
                    lyric_n += 1;
                }
            }
        }
        let lyric_mae = if lyric_n > 0 {
            lyric_sum as f64 / lyric_n as f64
        } else {
            0.0
        };
        println!("probe t={t}s: frame MAE={all:.2}, lyric MAE={lyric_mae:.2}");
        // H.264 is lossy; what matters is that the layer survived rather than
        // being blurred away or shifted. 18/255 ≈ 7% is well clear of that.
        assert!(
            lyric_mae < 18.0,
            "lyric layer degraded at t={t}s: MAE {lyric_mae:.2}"
        );
        assert!(all < 24.0, "whole frame degraded at t={t}s: MAE {all:.2}");
    }
}
