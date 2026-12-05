//! Generates the cross-implementation timeline parity table.
//!
//! Requirement 1 asks the cast picture to be identical to the in-app display.
//! The picture can only be compared at pixels the harness happens to render,
//! which says nothing about inputs it never sees — a line with no explicit
//! duration, progress simulation switched off, an empty line, a zero-length
//! window. Those are exactly the cases three separate implementations used to
//! disagree about, silently.
//!
//! So this test sweeps a generated input space, writes what Rust computes to
//! `build/fidelity/timeline_parity.tsv`, and
//! `test/models/timeline_parity_test.dart` rebuilds the same inputs from the
//! table and asserts Dart reaches the same answers. Rust is the parser of
//! record, so Rust generates and Dart verifies — the same split the pixel
//! harness uses.
//!
//! Covered: `current_line_index`, `line_progress`, `line_stop`.
//! Not covered: the per-word *painting* (which word is transparent) — that is
//! `wordStopAt`'s `stop`, covered here, plus the widget's span colours, which
//! only a pixel comparison can reach.

use beadline_lyrics::model::{LyricLine, LyricWord};
use beadline_lyrics::timeline::{current_line_index, line_progress, line_stop};
use chrono::Duration;
use std::fs;
use std::path::Path;

fn ms(v: i64) -> Duration {
    Duration::milliseconds(v)
}

/// `text/rel/dur` joined by `;`, empty when the line has no words.
fn encode_words(words: &[(&str, i64, i64)]) -> String {
    words
        .iter()
        .map(|(t, r, d)| format!("{t}/{r}/{d}"))
        .collect::<Vec<_>>()
        .join(";")
}

fn build_line(start: i64, dur: Option<i64>, text: &str, words: &[(&str, i64, i64)]) -> LyricLine {
    LyricLine {
        channels: Vec::new(),
        start: ms(start),
        duration: dur.map(ms),
        text: text.to_string(),
        words: words
            .iter()
            .map(|(t, r, d)| LyricWord {
                text: t.to_string(),
                rel_start: ms(*r),
                duration: ms(*d),
                channels: Vec::new(),
            })
            .collect(),
    }
}

#[test]
fn write_timeline_parity_table() {
    let durations: [Option<i64>; 3] = [None, Some(0), Some(4000)];
    let next_starts: [Option<i64>; 2] = [None, Some(6000)];
    let texts: [&str; 2] = ["", "ab"];
    let word_sets: [(&str, Vec<(&str, i64, i64)>); 4] = [
        ("", vec![]),
        ("w", vec![("w", 0, 0)]),
        ("timed", vec![("one", 0, 2000), ("two", 2000, 2000)]),
        ("single", vec![("x", 0, 4000)]),
    ];
    let adjs: [i64; 9] = [-100, 0, 1000, 2000, 3000, 4000, 5000, 6000, 9000];
    let enables = [false, true];

    let mut out = String::from(
        "#start_ms\tdur_ms\tnext_start_ms\ttext\twords\tadj_ms\tenable\tidx\tline_stop\tline_progress\n",
    );
    let mut rows = 0usize;

    for dur in durations {
        for next_start in next_starts {
            for text in texts {
                for (_, words) in &word_sets {
                    for adj in adjs {
                        for enable in enables {
                            // Rebuild rather than clone: `LyricLine` is not
                            // `Clone` and these are one-line documents.
                            let lines: Vec<LyricLine> = {
                                let mut v = vec![build_line(0, dur, text, words)];
                                if let Some(n) = next_start {
                                    v.push(build_line(n, None, "next", &[]));
                                }
                                v
                            };
                            let idx = current_line_index(&lines, adj)
                                .map(|i| i as i64)
                                .unwrap_or(-1);

                            let line = build_line(0, dur, text, words);
                            let next = next_start.map(|n| build_line(n, None, "next", &[]));
                            let stop = line_stop(&line, adj, enable, next.as_ref());
                            let progress = line_progress(&line, adj, next.as_ref());

                            out.push_str(&format!(
                                "0\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{:.6}\t{}\n",
                                dur.map(|d| d.to_string()).unwrap_or_else(|| "-1".into()),
                                next_start
                                    .map(|n| n.to_string())
                                    .unwrap_or_else(|| "-1".into()),
                                text,
                                encode_words(words),
                                adj,
                                i32::from(enable),
                                idx,
                                stop,
                                progress.map(|p| format!("{p:.6}")).unwrap_or_default(),
                            ));
                            rows += 1;
                        }
                    }
                }
            }
        }
    }

    // Cargo runs integration tests with the *package* directory as CWD, but
    // `flutter test` reads from the workspace root — same convention the
    // pixel harness uses.
    let dir = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .join("build/fidelity");
    fs::create_dir_all(&dir).expect("create build/fidelity");
    fs::write(dir.join("timeline_parity.tsv"), &out).expect("write parity table");

    // The table must be complete and stable — a truncated one would let the
    // Dart side pass by comparing nothing.
    // 3 durations x 2 next-lines x 2 texts x 4 word sets x 9 times x 2 switches.
    assert!(rows >= 800, "generated only {rows} rows");
    assert_eq!(
        out.lines().count(),
        rows + 1,
        "header + rows must be the whole file"
    );
    assert!(
        out.lines().skip(1).all(|l| l.split('\t').count() == 10),
        "every row must have exactly 10 columns"
    );
}
