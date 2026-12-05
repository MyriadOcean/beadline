//! Local lyric-fidelity harness — **subject producer**.
//!
//! **`diagnostic only — not a deliverable`.** It renders the Rust
//! `LyricRenderer`'s output and writes it out so it can be measured against
//! the *in-app widget's* output. It composes nothing, streams nothing, and
//! never touches a TV. It produces no verdict — the comparison lives in
//! `test/player/lyric_fidelity_reference_test.dart`, on the reference side.
//!
//! Requirement mapping:
//!
//! | # | Mapping |
//! |---|---------|
//! | 1 | **Instrument only.** Produces half the evidence for the lyric-layer gap requirement 1 has to close. Nothing here means requirement 1 is met — the picture half of M1 still does not exist. |
//! | 2 | **Not claimed.** |
//! | 3 | **Not claimed.** |
//! | 4 | **Satisfied.** Local files only. |
//! | 5 | **Not claimed / not measured.** |
//!
//! ## Why Rust runs first
//!
//! The shared document is **parsed here, from the BLRC fixture**, and written
//! out as `build/fidelity/doc.tsv`. `flutter test` cannot reach the FFI
//! library, so Dart has no parser of its own; it reads that table instead of
//! re-parsing. One parser of record means both sides cannot drift apart —
//! which is the entire point of measuring them against each other.
//!
//! ```sh
//! ./scripts/lyric_fidelity.sh          # both steps, in order
//! ```
//!
//! Run standalone this test only produces files and checks its own inputs; it
//! asserts nothing about fidelity, so it stays green regardless of how far the
//! renderer is from the widgets.

use std::path::{Path, PathBuf};

use beadline_capture::renderer::{Layout, LyricRenderer, RenderConfig, StyleConfig};
use beadline_lyrics::model::LyricsDocument;
use beadline_lyrics::parse_lyrics_with_format;

const WIDTH: u32 = 1280;
const HEIGHT: u32 = 720;

/// The case table. `name` is the shared key on both sides — the reference
/// step reads these rows and renders the matching widget, so the two renders
/// are pinned to the same layout and the same millisecond.
///
/// Times sit mid-line so the per-word karaoke fill is actually *moving*:
/// `screen_mid_word` lands between two word boundaries, which is where a
/// reimplementation that only rounds to whole words would show up.
const CASES: &[(&str, &str, i64)] = &[
    ("screen_mid_word", "screen", 3800),
    ("screen_line_start", "screen", 6100),
    ("screen_between_lines", "screen", 5500),
    ("rolling_mid", "rolling", 4000),
    ("floating_mid", "floating", 7000),
];

/// Repo root — `crates/beadline-capture` is two levels down.
fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn out_dir(kind: &str) -> PathBuf {
    root().join("build/fidelity").join(kind)
}

/// `build/fidelity` itself — where the shared table (`doc.tsv`) lives,
/// deliberately *not* inside `out_dir("…")`, which nests under it.
fn table_dir() -> PathBuf {
    root().join("build/fidelity")
}

/// The bundled face — the *same bytes* the widgets draw with since the font
/// setting landed.
///
/// Deliberately not `fc-match`: resolving a host font here would measure a
/// font difference and report it as a renderer difference.
fn bundled_font() -> Vec<u8> {
    let path = root().join("assets/fonts/LXGWWenKai-Regular.ttf");
    std::fs::read(&path)
        .unwrap_or_else(|e| panic!("bundled font missing at {}: {e}", path.display()))
}

/// The exact `RenderConfig` `capture::start` builds — 16/24 padding,
/// `(height/480*28).clamp(24,96)` font size — so nothing here is more
/// flattering than the real pipeline.
fn render_config(font: Vec<u8>, layout: Layout) -> RenderConfig {
    let font_size = (HEIGHT as f32 / 480.0 * 28.0).clamp(24.0, 96.0);
    RenderConfig {
        width: WIDTH,
        height: HEIGHT,
        font_data: font,
        font_size,
        vertical_padding: 16.0,
        horizontal_padding: 24.0,
        style: StyleConfig {
            layout,
            ..StyleConfig::default()
        },
    }
}

fn layout_of(s: &str) -> Option<Layout> {
    match s {
        "screen" => Some(Layout::Screen),
        "rolling" => Some(Layout::Rolling),
        "floating" => Some(Layout::Floating),
        _ => None,
    }
}

fn load_doc() -> LyricsDocument {
    let path = root().join("test/fixtures/lyric_fidelity.blrc");
    let text = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("fixture missing at {}: {e}", path.display()));
    parse_lyrics_with_format(&text, "blrc")
        .unwrap_or_else(|e| panic!("fixture failed to parse: {e}"))
}

fn write_png(path: &Path, rgba: &[u8], w: u32, h: u32) {
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let file = std::fs::File::create(path)
        .unwrap_or_else(|e| panic!("cannot create {}: {e}", path.display()));
    let mut enc = png::Encoder::new(file, w, h);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    let mut writer = enc.write_header().expect("png header");
    writer.write_image_data(rgba).expect("png data");
}

/// `build/fidelity/doc.tsv` — the parsed document, handed to the Dart side.
///
/// Columns are tab-separated and ms are integers so the reader is a
/// `split('\t')` away from working in a test with no FFI.
///
/// `L <start_ms> <duration_ms|-> <text>`   one lyric line
/// `W <line> <rel_start_ms> <duration_ms> <text>`   one word inside that line
fn write_doc(doc: &LyricsDocument) -> PathBuf {
    let path = table_dir().join("doc.tsv");
    let _ = std::fs::create_dir_all(path.parent().unwrap());
    let mut s = String::new();
    for (i, line) in doc.lines.iter().enumerate() {
        let dur = match line.duration {
            Some(d) => d.num_milliseconds().to_string(),
            None => "-".to_string(),
        };
        s.push_str(&format!(
            "L\t{}\t{}\t{}\t{}\n",
            line.start.num_milliseconds(),
            dur,
            escape(&line.text),
            i
        ));
        for w in &line.words {
            s.push_str(&format!(
                "W\t{}\t{}\t{}\t{}\n",
                i,
                w.rel_start.num_milliseconds(),
                w.duration.num_milliseconds(),
                escape(&w.text)
            ));
        }
    }
    std::fs::write(&path, s).expect("write doc.tsv");
    path
}

/// Tabs/newlines would corrupt a TSV row; the fixture contains neither, but a
/// reader should not be one edited line away from silently truncating text.
fn escape(s: &str) -> String {
    s.replace('\t', " ").replace(['\n', '\r'], " ")
}

// ── Tests ───────────────────────────────────────────────────────────────────

/// Produces the subject images and the shared document table.
#[test]
fn subject_producer_writes_frames_and_document() {
    let font = bundled_font();
    let doc = load_doc();

    // The fixture exists to exercise per-word karaoke (requirement 1 names
    // it explicitly). A fixture that parses with no words measures only
    // line-level progress and would under-report the real gap.
    let wordy = doc.lines.iter().filter(|l| !l.words.is_empty()).count();
    assert!(
        wordy > 0,
        "fixture produced no word-level timings, so the per-word karaoke half \
         of requirement 1 would not be exercised"
    );

    let doc_path = write_doc(&doc);

    let mut cases_tsv = String::from("# name\tlayout\tt_ms\twidth\theight\n");
    for (name, layout, t) in CASES {
        assert!(
            layout_of(layout).is_some(),
            "case {name} has unknown layout {layout}"
        );
        cases_tsv.push_str(&format!("{name}\t{layout}\t{t}\t{WIDTH}\t{HEIGHT}\n"));
    }
    let cases_path = table_dir().join("cases.tsv");
    std::fs::write(&cases_path, cases_tsv).expect("write cases.tsv");

    let mut wrote = 0usize;
    for (name, layout, t) in CASES {
        let renderer = LyricRenderer::new(render_config(font.clone(), layout_of(layout).unwrap()))
            .unwrap_or_else(|e| panic!("renderer rejected the bundled font: {e}"));

        let rgba = renderer
            .render_frame(&doc, *t, true)
            .unwrap_or_else(|e| panic!("render {name} at {t}ms: {e}"));

        let lit = rgba.chunks_exact(4).filter(|px| px[3] > 0).count();
        assert!(
            lit > 500,
            "{name} @ {t}ms drew only {lit} pixels — the subject would be an \
             empty canvas and any comparison against it would be meaningless"
        );

        write_png(
            &out_dir("subject").join(format!("{name}.png")),
            &rgba,
            WIDTH,
            HEIGHT,
        );
        std::fs::write(&out_dir("subject").join(format!("{name}.rgba")), &rgba)
            .expect("write raw subject");
        eprintln!("{name:<24} @ {t:>5}ms → {lit} drawn pixels");
        wrote += 1;
    }

    assert_eq!(wrote, CASES.len());
    eprintln!(
        "\nwrote {wrote} subject frames to {}",
        out_dir("subject").display()
    );
    eprintln!("wrote shared document  → {}", doc_path.display());
    eprintln!("wrote case table       → {}", cases_path.display());
}

/// The glyph cache is an optimisation only: the first (cold) frame and the
/// next (warm) frame must be byte-identical, including when the karaoke clip
/// advances between frames. This is the requirement-1 guard for caching.
#[test]
fn glyph_cache_is_byte_identical() {
    let font = bundled_font();
    let doc = load_doc();
    for layout in [Layout::Screen, Layout::Rolling, Layout::Floating] {
        let renderer = LyricRenderer::new(render_config(font.clone(), layout))
            .unwrap_or_else(|e| panic!("renderer rejected the bundled font: {e}"));
        let cold = renderer
            .render_frame(&doc, 3800, true)
            .expect("cold render");
        let warm = renderer
            .render_frame(&doc, 3800, true)
            .expect("warm render");
        assert_eq!(cold, warm, "{layout:?}: cached frame differs at same time");

        let moved = renderer
            .render_frame(&doc, 3900, true)
            .expect("moved cold render");
        let moved_again = renderer
            .render_frame(&doc, 3900, true)
            .expect("moved warm render");
        assert_eq!(
            moved, moved_again,
            "{layout:?}: cached frame differs after clip advance"
        );
    }
}

/// The bundled font must cover the fixture, or both sides draw `.notdef`
/// boxes and any eventual "match" would be two sets of hollow rectangles.
#[test]
fn bundled_font_covers_the_fixture() {
    let font = bundled_font();
    let doc = load_doc();
    let renderer = LyricRenderer::new(render_config(font, Layout::Screen)).expect("renderer");
    let missing = renderer.missing_glyphs(&doc);
    assert!(
        missing.is_empty(),
        "bundled LXGW WenKai cannot draw {:?} ({} chars) — requirement 1 \
         (identical lyrics) would fail on glyph coverage alone",
        missing.iter().take(24).collect::<String>(),
        missing.len()
    );
}

/// The three modes must actually differ, otherwise the harness cannot tell
/// requirement 1's "lyric mode" apart at all and would report one number for
/// three different layouts.
#[test]
fn each_layout_renders_a_distinct_frame() {
    let font = bundled_font();
    let doc = load_doc();
    let frames: Vec<Vec<u8>> = ["screen", "rolling", "floating"]
        .iter()
        .map(|l| {
            LyricRenderer::new(render_config(font.clone(), layout_of(l).unwrap()))
                .expect("renderer")
                .render_frame(&doc, 4000, true)
                .expect("render")
        })
        .collect();
    assert_ne!(frames[0], frames[1], "screen and rolling are identical");
    assert_ne!(frames[1], frames[2], "rolling and floating are identical");
    assert_ne!(frames[0], frames[2], "screen and floating are identical");
}
