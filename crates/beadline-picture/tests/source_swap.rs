//! Switching source **inside** a running stream.
//!
//! The cast option this pins: instead of minting a new URL and making the
//! renderer reload (the immediate path), the producer can keep the same
//! encoder, muxer, segmenter and playlist, and simply start composing from a
//! different file at the write head. The renderer plays out the seconds it
//! already buffered from the old source and continues into the new one — no
//! reload, no gap, one playlist that never closes until the song ends.
//!
//! What has to hold:
//!
//! * the playlist stays one continuous list (no `ENDLIST`, contiguous names);
//! * the stream clock is continuous across the seam (strictly increasing
//!   timestamps, no dropped or duplicated frames worth of time);
//! * the old source's pictures are still what the earlier segments hold;
//! * the new source's pictures — and its lyric document — take over after it.

use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Arc, Mutex};

use beadline_capture::renderer::{Layout, StyleConfig};
use beadline_lyrics::parse_lyrics_with_format;
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, SourceSwap, LEAD_SECONDS,
    STYLE_REWIND_MARGIN_SECONDS,
};

mod common;
use common::*;

/// A flat red 640×360@30 source with a tone: same shape as the fixture, and
/// unmistakable in a frame comparison.
fn swap_source() -> PathBuf {
    let dst = std::env::temp_dir().join("beadline-picture-swap-solid.mp4");
    if !dst.is_file() {
        let status = Command::new("ffmpeg")
            .args([
                "-y",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "color=c=red:size=640x360:rate=30:duration=6",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=880:duration=6",
                "-c:v",
                "libx264",
                "-profile:v",
                "baseline",
                "-pix_fmt",
                "yuv420p",
                "-c:a",
                "aac",
                "-shortest",
            ])
            .arg(&dst)
            .status()
            .expect("ffmpeg");
        assert!(status.success(), "could not build the swap source");
    }
    dst
}

fn doc_from(text: &str) -> beadline_lyrics::model::LyricsDocument {
    parse_lyrics_with_format(text, "blrc").expect("parse inline document")
}

/// The lyric layer the pipeline would burn for `doc` at `t`, at the geometry
/// `open` derives from a 640×360 source.
fn layer_for(doc: &beadline_lyrics::model::LyricsDocument, t_ms: i64) -> Vec<u8> {
    let font = font();
    let r =
        beadline_capture::renderer::LyricRenderer::new(beadline_capture::renderer::RenderConfig {
            width: 640,
            height: 360,
            font_data: font,
            font_size: font_size_for(360),
            vertical_padding: 16.0,
            horizontal_padding: 24.0,
            style: StyleConfig {
                layout: Layout::Screen,
                ..StyleConfig::default()
            },
        })
        .expect("renderer");
    r.render_frame(doc, t_ms, true).expect("render")
}

/// Mean error over the pixels a lyric layer actually draws, against the
/// frame's own flat background. Comparing the whole band would measure the
/// red fill and the encoder's colour shift, not the glyphs; this measures the
/// text.
fn ink_mae(frame: &[u8], layer: &[u8], bg: [u8; 3]) -> f64 {
    let mut sum = 0f64;
    let mut n = 0u64;
    for (i, px) in frame.chunks_exact(4).enumerate() {
        let a = layer[i * 4 + 3] as u32;
        if a < 128 {
            continue;
        }
        for c in 0..3 {
            let l = layer[i * 4 + c] as u32;
            let expected = (l * a + bg[c] as u32 * (255 - a) + 127) / 255;
            sum += (px[c] as i64 - expected as i64).unsigned_abs() as f64;
            n += 1;
        }
    }
    if n == 0 {
        f64::INFINITY
    } else {
        sum / n as f64
    }
}

#[test]
fn a_source_swap_continues_the_same_stream() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffmpeg") || !have("ffprobe") {
        eprintln!("SKIP: ffmpeg/ffprobe not on PATH (dev shell only)");
        return;
    }
    let solid = swap_source();

    // Document B only exists after the swap; A is the shared fixture.
    let doc_b = doc_from(
        "###\ntitle = \"swap\"\n###\n\n[0 | +6.0] <0.75>换<0.75>源<0.75>之<0.75>后\n[6 | +6.0] <1.0>SECOND\n",
    );

    let out = scratch("swap");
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

            output_height: None,
        },
        Arc::clone(&live),
    )
    .expect("open the first source");

    // ~2 s of the fixture, then ask for the switch the way cast_api does.
    let mut steps = 0;
    for _ in 0..60 {
        if !pipeline.step().expect("step") {
            break;
        }
        steps += 1;
    }
    assert!(
        steps >= 50,
        "expected ~2s of the fixture, got {steps} steps"
    );

    {
        let mut l = live.lock().expect("live");
        l.swap = Some(Arc::new(SourceSwap {
            source: solid.to_string_lossy().into_owned(),
            video_offset_ms: 0,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            restart_display: false,
            duration_ms: 6_000,
            doc: Arc::new(doc_from(
                "###\ntitle = \"swap\"\n###\n\n[0 | +6.0] <0.75>\u{6362}<0.75>\u{6e90}<0.75>\u{4e4b}<0.75>\u{540e}\n[6 | +6.0] <1.0>SECOND\n",
            )),
        }));
        l.swap_id += 1;
    }

    // Mid-stream: the playlist must still be one growing list.
    let mid = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist mid-stream");
    assert!(
        !mid.contains("ENDLIST"),
        "a source swap must not close the playlist:\n{mid}"
    );

    for _ in 0..400 {
        if !pipeline.step().expect("step") {
            break;
        }
    }
    let stats = pipeline.finish().expect("finish");
    println!(
        "swap: {} frames, {} segments, {:.3}s produced",
        stats.frames, stats.segments, stats.media_seconds
    );

    let playlist = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist");
    assert!(playlist.contains("ENDLIST"), "the finished stream closes");
    let names: Vec<&str> = playlist
        .lines()
        .filter(|l| l.starts_with("seg") && l.ends_with(".ts"))
        .collect();
    assert!(names.len() >= 4, "expected several segments, got {names:?}");
    for (i, name) in names.iter().enumerate() {
        assert_eq!(
            *name,
            format!("seg{i:05}.ts"),
            "segment list must stay one contiguous run"
        );
    }

    // Both sources' pictures are in the one stream: real video early, flat
    // red late.
    let before = decode_served(&out, 0.5, 640, 360).expect("decode before the swap");
    let after = decode_served(&out, 4.5, 640, 360).expect("decode after the swap");
    let redness = |px: &[u8]| -> f64 {
        let mut red = 0u64;
        let mut n = 0u64;
        for p in px.chunks_exact(4) {
            if p[0] > 150 && p[1] < 90 && p[2] < 90 {
                red += 1;
            }
            n += 1;
        }
        red as f64 / n as f64
    };
    assert!(
        redness(&before) < 0.25,
        "the pre-swap picture must still be the original source, red fraction {:.2}",
        redness(&before)
    );
    assert!(
        redness(&after) > 0.75,
        "the post-swap picture must be the new source, red fraction {:.2}",
        redness(&after)
    );

    // The lyric document switched with the source: the drawn glyphs match B,
    // not the original document. `after[0..4]` is flat red, so it is the
    // background the layer was composited over.
    let t_after_ms = 4_500;
    let bg = [after[0], after[1], after[2]];
    let to_b = ink_mae(&after, &layer_for(&doc_b, t_after_ms), bg);
    let to_a = ink_mae(&after, &layer_for(&doc(), t_after_ms), bg);
    println!("lyric glyphs after the swap: MAE to B {to_b:.2}, to A {to_a:.2}");
    assert!(
        to_b < to_a * 0.6,
        "the new source's lyrics must be the ones burned in: to B {to_b:.2} vs to A {to_a:.2}"
    );

    // Stream clock: strictly increasing, no gap a renderer would stall on.
    // Probed segment by segment — the muxer stamps absolute times, so the
    // files are directly comparable and ffprobe does not need the playlist.
    let mut segments: Vec<PathBuf> = std::fs::read_dir(&out)
        .expect("read the output dir")
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with("seg") && n.ends_with(".ts"))
        })
        .collect();
    segments.sort();
    assert!(segments.len() >= 4, "expected several segments");
    let mut pts: Vec<f64> = Vec::new();
    for segment in &segments {
        let probe = Command::new("ffprobe")
            .args([
                "-v",
                "error",
                "-select_streams",
                "v:0",
                "-show_entries",
                "packet=pts_time",
                "-of",
                "csv=p=0",
            ])
            .arg(segment)
            .output()
            .expect("ffprobe a segment");
        assert!(
            probe.status.success(),
            "ffprobe failed on {}: {}",
            segment.display(),
            String::from_utf8_lossy(&probe.stderr)
        );
        pts.extend(
            String::from_utf8_lossy(&probe.stdout)
                .lines()
                .filter_map(|l| l.trim().trim_end_matches(',').parse::<f64>().ok()),
        );
    }
    assert!(
        pts.len() > 100,
        "expected the whole stream, got {}",
        pts.len()
    );
    let mut worst_gap: f64 = 0.0;
    for pair in pts.windows(2) {
        let gap = pair[1] - pair[0];
        assert!(
            gap > 0.0,
            "timestamps must strictly increase across the swap, got {:.6} at {:.3}",
            gap,
            pair[0]
        );
        worst_gap = worst_gap.max(gap);
    }
    assert!(
        worst_gap < 0.2,
        "a source swap must not punch a hole in the timeline, worst gap {worst_gap:.3}s"
    );
}

/// A *song* change through the same stream: the new song restarts its own
/// timeline at the seam while the stream clock keeps running. The old song's
/// buffered seconds still play first, and the new one plays in full from 0 —
/// which is what distinguishes it from a same-song source change (that one
/// continues the position and only plays the remainder).
#[test]
fn a_song_change_through_the_stream_restarts_the_song_clock() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    if !have("ffmpeg") || !have("ffprobe") {
        eprintln!("SKIP: ffmpeg/ffprobe not on PATH (dev shell only)");
        return;
    }
    let solid = swap_source();
    let doc_b = doc_from(
        "###\ntitle = \"next song\"\n###\n\n[0 | +6.0] <0.75>下<0.75>一<0.75>首\n[6 | +6.0] <1.0>END\n",
    );

    let out = scratch("song-swap");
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

            output_height: None,
        },
        Arc::clone(&live),
    )
    .expect("open the first song");

    // ~1 s of song A, then the next song takes over the same stream.
    for _ in 0..40 {
        if !pipeline.step().expect("step") {
            break;
        }
    }
    {
        let mut l = live.lock().expect("live");
        l.swap = Some(Arc::new(SourceSwap {
            source: solid.to_string_lossy().into_owned(),
            video_offset_ms: 0,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            restart_display: true,
            duration_ms: 6_000,
            doc: Arc::new(doc_b),
        }));
        l.swap_id += 1;
    }
    for _ in 0..400 {
        if !pipeline.step().expect("step") {
            break;
        }
    }
    let stats = pipeline.finish().expect("finish");
    let report = live
        .lock()
        .expect("live")
        .swap_report
        .expect("the producer reports where the swap landed");
    println!(
        "song swap at {:.3}s stream, {} frames, {:.3}s produced",
        report.at_out_us as f64 / 1e6,
        stats.frames,
        stats.media_seconds
    );
    assert!(
        report.restart_display,
        "the report must say the clock restarted"
    );

    // Song B starts at its own 0 and is 6 s long, so the produced span is the
    // seam plus the whole new song — not just its remainder (which is what a
    // same-song source change would produce).
    let seam_s = report.at_out_us as f64 / 1e6;
    assert!(
        (stats.media_seconds - (seam_s + 6.0)).abs() < 0.3,
        "expected the full new song after the seam ({:.3}s + 6s), got {:.3}s",
        seam_s,
        stats.media_seconds
    );

    let playlist = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist");
    assert!(
        playlist.contains("ENDLIST"),
        "the stream only closes after the new song"
    );
    // A segment begins exactly at the seam so a client can enter there.
    let mut starts: Vec<f64> = std::fs::read_dir(&out)
        .expect("dir")
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with("seg") && n.ends_with(".ts"))
        })
        .filter_map(|segment| {
            let probe = Command::new("ffprobe")
                .args([
                    "-v",
                    "error",
                    "-select_streams",
                    "v:0",
                    "-show_entries",
                    "packet=pts_time",
                    "-of",
                    "csv=p=0",
                ])
                .arg(&segment)
                .output()
                .ok()?;
            String::from_utf8_lossy(&probe.stdout)
                .lines()
                .next()
                .and_then(|l| l.trim().trim_end_matches(',').parse::<f64>().ok())
        })
        .collect();
    starts.sort_by(|a, b| a.partial_cmp(b).unwrap());
    assert!(
        starts.iter().any(|s| (s - seam_s).abs() < 0.05),
        "a segment must open at the seam ({seam_s:.3}s), segment starts: {starts:?}"
    );
}
