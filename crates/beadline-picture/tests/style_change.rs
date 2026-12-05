//! Requirement 3, end to end: an in-app settings change reaches the pixels.
//!
//! Reading the shared style every frame is only half of requirement 3. The
//! loop runs [`LEAD_SECONDS`] ahead of the wall clock — that is what makes
//! requirement 2's "no waiting after startup" true — which means the frames
//! for the rest of the song have *already* been produced under the old
//! style. Writing the new style into the next frame would therefore change
//! nothing the renderer ever sees, for minutes.
//!
//! So a generation change also rewinds the write head. This test pins down
//! both halves of that:
//!
//! * **bounded** — the segments the renderer has already been served are
//!   byte-for-byte untouched, and everything that did change forms a suffix.
//!   Re-rendering from the start would satisfy "the change appears" while
//!   silently breaking requirement 2;
//! * **effective** — a frame taken from the re-produced tail decodes to the
//!   *new* style rather than the old one.
//!
//! Both halves run against **two source codecs**, because the rewind is not
//! codec-neutral work: it rebuilds the decoder and walks it forward from the
//! last entry point at or before the boundary. The H.264 fixture exercises
//! the NAL/IDR half; the generated AV1 source (rav1d) exercises `stss`
//! entry points, `av1C` re-priming, and a source whose GOP may span the
//! whole rewind. Requirement 3 has to hold for either shape of file — and
//! requirement 5 across the change is asserted from the same run's stats.
//!
//! The timing knobs are deliberately tightened from the shipped constants so
//! the pacing loop and the rewind can be exercised in a test's time frame
//! rather than the shipped one; what the test pins is the *relationship*
//! between lead and margin, which is what the guarantee rests on.

use std::path::Path;
use std::sync::{Arc, Mutex};

use beadline_capture::renderer::Layout;
use beadline_picture::pipeline::{LiveStyle, Options, PicturePipeline, SharedLive};

mod common;
use common::*;

/// Mid-segment sample points inside the fixture's 6 s, each on a line the
/// fixture has lyrics for. The generated AV1 source is 6 s on the same
/// timeline, so the probes carry over unchanged.
const PROBES: [f64; 5] = [1.5, 2.5, 3.5, 4.5, 5.5];

#[test]
fn a_settings_change_re_renders_the_unconsumed_tail_only() {
    if !Path::new(FIXTURE).exists() {
        eprintln!("SKIP: no fixture at {FIXTURE}");
        return;
    }
    style_change_e2e(Path::new(FIXTURE), "h264");
}

/// The AV1 shape of the same contract: rav1d decodes, the rewind rebuilds
/// and re-primes it, and the served tail still flips style without moving
/// the stream out from under the renderer. Requires the dev shell's ffmpeg
/// with an AV1 encoder — verification tooling, never a deliverable, so the
/// test skips rather than failing over a build option it does not own.
#[test]
fn an_av1_source_re_renders_the_unconsumed_tail_only() {
    if !have("ffmpeg") {
        eprintln!("SKIP: ffmpeg not on PATH (dev shell only)");
        return;
    }
    let dir = scratch("av1-style-source");
    let src = dir.join("src.mp4");
    if !build_av1_source(&src) {
        eprintln!("SKIP: ffmpeg could not build the AV1 source");
        return;
    }
    // Guard: if this parses as anything but av01+av1C the trial would
    // exercise a refusal path and prove nothing about a style change over an
    // AV1 decode — same rule as the pipeline-fixture's AV1 test.
    let probe = beadline_mux::mp4::Mp4::open(src.to_str().expect("utf8 path"))
        .expect("open generated AV1 source");
    match probe.video_codec() {
        Some(beadline_mux::mp4::Codec::Av1 { .. }) => {}
        other => panic!(
            "generated source must parse as AV1 with a usable av1C, got {other:?} — \
             see the av1_container test"
        ),
    }
    style_change_e2e(&src, "av1");
}

/// The whole contract against `source`, tagged for scratch dirs and prints.
fn style_change_e2e(source: &Path, tag: &str) {
    let source = source.to_str().expect("utf8 source path");
    let out = scratch(&format!("style_change-{tag}"));
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));

    let mut pipeline = PicturePipeline::open(
        source,
        doc(),
        Options {
            font_data: font(),
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: out.clone(),
            segment_target_s: 1.0,
            // Tightened so the loop moves in a test's time frame rather than
            // the shipped one. The invariant that matters — `lead > margin`,
            // and `lead` large enough that reaching two segments implies the
            // wall clock is past `margin + cut_starts[1]` — is preserved: two
            // cuts at the 1 s IDR period means ~2 s of media is behind us, so
            // `elapsed >= 2 - 0.5 = 1.5 s` and the rewind target is `1.3 s`,
            // which falls in segment 1.
            lead_seconds: 0.5,
            style_rewind_margin_s: 0.2,
            hw: Default::default(),
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,

            output_height: None,
        },
        live.clone(),
    )
    .expect("open pipeline");

    // Produce at least two segments, so there is one to preserve and at least
    // one to replace. Two cuts at the 1 s IDR period means ~2 s of media is
    // behind us, which is what makes the rewind target land *after* segment 0.
    let mut guard = 0usize;
    while pipeline.segmenter().segment_count() < 2 {
        assert!(
            pipeline.paced_step().expect("paced step"),
            "source ran out before two segments were published"
        );
        guard += 1;
        assert!(guard < 200_000, "paced loop never reached two segments");
    }

    let before = snapshot(&out);
    assert!(!before.is_empty());

    // The user flips `lyricsMode` from screen to floating while casting.
    {
        let mut g = live.lock().expect("live lock");
        g.style.layout = Layout::Floating;
        g.generation += 1;
    }

    let mut guard = 0usize;
    while pipeline.paced_step().expect("paced step") {
        guard += 1;
        assert!(guard < 500_000, "paced loop never exhausted the source");
    }
    let stats = pipeline.finish().expect("finish");

    // Requirement 5 across the change: production of the whole song —
    // including the rewound tail — must outrun the wall clock. The claim is
    // about the build that ships, so the assertion lands on an optimised
    // binary only (same rule as `pipeline_fixture`); a debug build keeps a
    // half-speed floor so a stalled loop still fails.
    println!(
        "[{tag}] {} frames, {} segments, {:.3}s media in {:.3}s wall → RTF {:.2}x",
        stats.frames, stats.segments, stats.media_seconds, stats.wall_seconds, stats.rtf
    );
    if cfg!(debug_assertions) {
        assert!(
            stats.rtf > 0.5,
            "[{tag}] even a debug build should not fall below half speed, got {:.2}x",
            stats.rtf
        );
    } else {
        assert!(
            stats.rtf > 1.0,
            "[{tag}] requirement 5 needs more than one second of content per wall \
             second across a style change, got {:.2}x",
            stats.rtf
        );
    }

    let after = snapshot(&out);
    // `before` is a partial snapshot — the song is still being produced — so
    // the invariant is checked over the prefix that existed at the change.
    let prefix = before.len();
    assert!(
        after.len() >= prefix,
        "a rewind lost segments: {} published before, {} after",
        prefix,
        after.len()
    );

    // --- bounded ------------------------------------------------------------
    //
    // The renderer may already hold anything up to the lead window, so a
    // change has to land on a *suffix* of what was published: nothing before
    // it moves, nothing after it stays stale.
    let mut first_changed: Option<usize> = None;
    for i in 0..prefix {
        let changed = before.get(&i) != after.get(&i);
        if changed {
            if first_changed.is_none() {
                first_changed = Some(i);
            }
        } else if first_changed.is_some() {
            panic!(
                "seg{i:05}.ts is unchanged but an earlier segment changed — the rewind \
                 punched a hole instead of taking a tail"
            );
        }
    }
    let first_changed = first_changed.expect(
        "no segment was re-produced after the style changed — the new style never reached \
         the stream, so requirement 3 is unmet",
    );
    assert!(
        first_changed > 0,
        "segment 0 was re-rendered: the rewind went back further than the renderer \
         could have read, trading requirement 2 for requirement 3"
    );
    println!(
        "[{tag}] rewound at segment {first_changed} of {}",
        after.len()
    );

    // --- the playlist still makes sense ------------------------------------
    let playlist = std::fs::read_to_string(out.join("index.m3u8")).expect("playlist");
    assert!(playlist.contains("#EXT-X-ENDLIST"), "{playlist}");
    assert!(
        playlist.contains("#EXT-X-MEDIA-SEQUENCE:0"),
        "a rewind must not restart the timeline: {playlist}"
    );
    for i in 0..after.len() {
        let name = format!("seg{i:05}.ts");
        assert!(
            playlist.contains(&name),
            "segment list is missing {name}: {playlist}"
        );
    }

    // --- what the renderer would actually decode ---------------------------
    if !have("ffmpeg") {
        eprintln!("SKIP decode half: ffmpeg not on PATH (dev shell only)");
        return;
    }

    let (w, h) = pipeline.dims();
    let mut proven = 0usize;
    for t in PROBES {
        let Some(actual) = decode_served(&out, t, w, h) else {
            eprintln!("SKIP probe {t}: ffmpeg could not decode it");
            continue;
        };
        let Some(as_new) = expected_frame_with(source, t, Layout::Floating) else {
            eprintln!("SKIP probe {t}: could not build a floating reference");
            continue;
        };
        let Some(as_old) = expected_frame_with(source, t, Layout::Screen) else {
            eprintln!("SKIP probe {t}: could not build a screen reference");
            continue;
        };
        let to_new = mae(&as_new.0, &actual);
        let to_old = mae(&as_old.0, &actual);
        println!("probe t={t}s: MAE vs new {to_new:.2}, vs old {to_old:.2}");
        if to_new < 18.0 && to_new < to_old {
            proven += 1;
        }
    }
    assert!(
        proven > 0,
        "no served frame is closer to the new style than the old one — the setting \
         changed in the playlist but not in the picture"
    );
    println!("{proven} of {} probes show the new style", PROBES.len());
}

/// Name → bytes for every published segment, keyed by its position in the
/// playlist. Returns keys in ascending order.
fn snapshot(dir: &Path) -> std::collections::BTreeMap<usize, Vec<u8>> {
    let mut out = std::collections::BTreeMap::new();
    for i in 0.. {
        let p = dir.join(format!("seg{i:05}.ts"));
        if !p.exists() {
            break;
        }
        out.insert(i, std::fs::read(&p).expect("read segment"));
    }
    out
}
