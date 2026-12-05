//! Audio round trip: demux a real file, re-mux it **with sound**, and make
//! `ffprobe`/`ffmpeg` confirm both streams survive.
//!
//! This is the test for the ADTS header and the two-stream PMT — the parts
//! that decide whether the TV plays music or silence. The phone's own engine
//! is paused during a cast (`cast_view_model.dart`), so the stream we serve
//! is the *only* thing producing sound.
//!
//! Skipped when `ffmpeg`/`ffprobe` are not on PATH.

use std::path::{Path, PathBuf};
use std::process::Command;

use beadline_mux::adts;
use beadline_mux::mp4::{Codec, Mp4};
use beadline_mux::TsMuxer;

fn tool(name: &str) -> bool {
    Command::new(name)
        .arg("-version")
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

fn scratch(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("beadline-mux-audio-{tag}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("scratch dir");
    dir
}

fn ffprobe_json(path: &Path) -> Option<String> {
    let out = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-show_entries",
            "stream=index,codec_type,codec_name",
            "-of",
            "json",
        ])
        .arg(path)
        .output()
        .ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// Build an MP4 with one video and one audio track.
fn make_source(ffmpeg: &str, path: &Path) {
    let status = Command::new(ffmpeg)
        .args(["-hide_banner", "-loglevel", "error", "-y"])
        .args([
            "-f",
            "lavfi",
            "-i",
            "testsrc=size=320x240:rate=30:duration=2",
        ])
        .args(["-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100"])
        .args([
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-g",
            "15",
            "-bf",
            "0",
        ])
        .args(["-c:a", "aac", "-b:a", "64k"])
        .args(["-shortest", "-movflags", "+faststart"])
        .arg(path)
        .status()
        .expect("run ffmpeg");
    assert!(status.success(), "ffmpeg source build failed");
}

/// Demux `src` and re-mux it into an MPEG-TS carrying both streams.
fn remux(src: &Path, dst: &Path) -> (usize, usize) {
    let mp4 = Mp4::open(src.to_str().expect("utf8")).expect("open source");
    let vi = mp4.video_track().expect("video track");
    let ai = mp4.audio_track().expect("audio track");

    let adts_params = match &mp4.tracks[ai].codec {
        Codec::Aac {
            audio_specific_config,
            sample_rate,
            channels,
        } => adts::AdtsParams::from_asc(audio_specific_config, *sample_rate, *channels)
            .expect("adts params"),
        other => panic!("expected AAC, got {other:?}"),
    };
    let header = mp4.video_header().expect("avcC").to_vec();

    // Merge the two tracks by presentation time. Writing one track whole
    // before the other would leave a renderer holding a long stretch of one
    // stream while the other's clock advances.
    let mut events: Vec<(i64, bool, usize)> = Vec::new(); // (dts_us, is_audio, index)
    for (i, s) in mp4.tracks[vi].samples.iter().enumerate() {
        events.push((s.dts_us(mp4.tracks[vi].timescale), false, i));
    }
    for (i, s) in mp4.tracks[ai].samples.iter().enumerate() {
        events.push((s.dts_us(mp4.tracks[ai].timescale), true, i));
    }
    events.sort_by_key(|&(t, is_audio, i)| (t, !is_audio, i)); // video first on ties

    let file = std::fs::File::create(dst).expect("create ts");
    let mut mux = TsMuxer::with_audio(std::io::BufWriter::new(file));
    assert!(mux.has_audio());
    mux.write_codec_config(&header);

    let mut video_written = 0usize;
    let mut audio_written = 0usize;
    for (dts, is_audio, idx) in events {
        if is_audio {
            // MP4 stores AAC raw; a TS declaring `stream_type = 0x0F` needs
            // the 7-byte ADTS header in front of every frame.
            let raw = mp4.read_sample(ai, idx).expect("read audio");
            let head = adts::header(&adts_params, raw.len()).expect("adts header");
            let mut framed = head.to_vec();
            framed.extend_from_slice(&raw);
            mux.write_audio_sample(&framed, dts).expect("mux audio");
            audio_written += 1;
        } else {
            let data = mp4.read_sample(vi, idx).expect("read video");
            let is_key = mp4.tracks[vi].samples[idx].is_sync;
            mux.write_sample(&data, dts, is_key).expect("mux video");
            video_written += 1;
        }
    }
    mux.flush().expect("flush");
    (video_written, audio_written)
}

#[test]
fn remuxed_stream_carries_decodable_audio() {
    if !(tool("ffmpeg") && tool("ffprobe")) {
        eprintln!("SKIP: ffmpeg/ffprobe not on PATH");
        return;
    }
    let ffmpeg = "ffmpeg";
    let dir = scratch("roundtrip");
    let src = dir.join("src.mp4");
    let dst = dir.join("out.ts");
    make_source(ffmpeg, &src);
    let (v, a) = remux(&src, &dst);
    println!("remuxed {v} video + {a} audio samples -> {}", dst.display());
    assert!(v > 0 && a > 0);

    let json = ffprobe_json(&dst).expect("ffprobe the muxed stream");
    println!("ffprobe: {json}");
    // Both streams must be discoverable under their real codec names — a PMT
    // that only advertises video would show `nb_streams: 1` here.
    assert!(
        json.contains("\"codec_name\": \"h264\""),
        "no H.264 stream: {json}"
    );
    assert!(
        json.contains("\"codec_name\": \"aac\""),
        "no AAC stream: {json}"
    );
    // `nb_streams` lives in the format section, and `-show_streams` repeats
    // each entry both under its program and at the top level — so count
    // *distinct* indices rather than raw occurrences.
    let mut indices: Vec<usize> = json
        .split("\"index\":")
        .skip(1)
        .filter_map(|rest| {
            rest.trim_start()
                .split([',', '\n'])
                .next()?
                .trim()
                .parse()
                .ok()
        })
        .collect();
    indices.sort_unstable();
    indices.dedup();
    assert_eq!(indices, vec![0, 1], "expected exactly two streams: {json}");

    // Decode the whole thing: a bad ADTS header or a broken PES shows up as
    // decoder errors rather than as a wrong byte somewhere.
    let decode = Command::new("ffmpeg")
        .args(["-hide_banner", "-v", "error", "-i"])
        .arg(&dst)
        .args(["-f", "null", "-"])
        .output()
        .expect("run ffmpeg decode");
    let log = String::from_utf8_lossy(&decode.stderr);
    println!("ffmpeg decode stderr: {log:?}");
    assert!(
        decode.status.success(),
        "ffmpeg could not decode the stream we produced: {log}"
    );
    assert!(log.trim().is_empty(), "decoder reported errors: {log}");

    let _ = std::fs::remove_dir_all(&dir);
}
