//! The one place a lyric timeline is interpreted.
//!
//! Requirement 1 asks the cast picture to be identical to the in-app display.
//! Before this module existed those rules were written out **three times** — in
//! `beadline-capture`'s renderer, inline in two Dart widgets' `build()` methods,
//! and as a hand port in the Cast receiver — and they had already drifted:
//!
//! * `line_progress` carried the `own duration → next.start − start → 5000 ms`
//!   fallback in `line_stop` but not in the per-word path, so a plain line with
//!   no explicit duration painted fully *done* on the cast side while the app
//!   swept it.
//! * The Dart rolling layout accepted a bare `line.duration` as "real timing"
//!   and swept even with progress simulation switched off, while the screen
//!   layout (and this module) did not.
//!
//! Drift like that is invisible to a pixel test until it happens to touch a
//! rendered glyph, so the rules live here, once, and every surface calls them.

use crate::model::LyricLine;

/// Index of the last line that has started at `adj_ms`, or `None` before the
/// first one.
pub fn current_line_index(lines: &[LyricLine], adj_ms: i64) -> Option<usize> {
    let mut result = None;
    for (i, line) in lines.iter().enumerate() {
        if line.start.num_milliseconds() <= adj_ms {
            result = Some(i);
        } else {
            break;
        }
    }
    result
}

/// Whether any word in the line carries real timing.
pub fn has_word_timing(line: &LyricLine) -> bool {
    line.words.iter().any(|w| w.duration.num_milliseconds() > 0)
}

/// How long a line is meant to run, in ms: its own duration, else the gap to
/// the next line, else the 5 s default.
///
/// This is the *single* fallback chain. It used to exist in [`line_stop`] but
/// not in [`line_progress`], which is why the app and the cast picture
/// disagreed about lines that have no explicit duration.
pub fn line_total_ms(line: &LyricLine, next_line: Option<&LyricLine>) -> i64 {
    line.duration
        .map(|d| d.num_milliseconds())
        .unwrap_or_else(|| {
            next_line
                .map(|n| n.start.num_milliseconds() - line.start.num_milliseconds())
                .unwrap_or(5000)
        })
}

/// Line-level sweep fraction, or `None` when the line must not sweep.
///
/// `None` means "render the whole line in the done colour" — it is not the
/// same as `Some(0.0)`, which means "nothing done yet".
pub fn line_progress(line: &LyricLine, adj_ms: i64, next_line: Option<&LyricLine>) -> Option<f32> {
    let total_ms = line_total_ms(line, next_line);
    if total_ms <= 0 {
        return None;
    }
    Some(((adj_ms - line.start.num_milliseconds()) as f32 / total_ms as f32).clamp(0.0, 1.0))
}

/// How much of the active line should render in the "done" colour.
///
/// Word-timed lines light up per word; plain lines sweep at line progress when
/// the user enabled progress simulation; otherwise they render fully "done".
pub fn line_stop(
    line: &LyricLine,
    adj_ms: i64,
    enable_progress: bool,
    next_line: Option<&LyricLine>,
) -> f32 {
    // Mirror `LyricLineWidget.build`, in order.
    //
    // It returns early on empty text — there is no picture, so there is no
    // stop to disagree about — and it reaches for the shared per-word stop
    // whenever the line has *words*, not only when some word carries timing.
    // Branching on [`has_word_timing`] instead put a line whose words are all
    // zero-duration onto the plain-line path, where a sweep clamped to exactly
    // 0 reads as "nothing done yet" while the widget reads that same 0 as
    // "immediately done" and paints the word finished. The parity table caught
    // it on 8 of its 864 inputs; a pixel comparison never would have.
    if line.text.is_empty() {
        return 1.0;
    }
    if !line.words.is_empty() {
        return word_stop(line, adj_ms, enable_progress, next_line);
    }

    if !enable_progress {
        return 1.0;
    }
    match line_progress(line, adj_ms, next_line) {
        Some(p) => p,
        // Degenerate window (explicit zero/negative duration): the app lets
        // `lineSweepAt` fall through to its solid-done branch, so the cast
        // side must render done too rather than pending.
        None => 1.0,
    }
}

/// Per-word karaoke stop fraction.
///
/// Mirrors `LyricLineWidget._buildPerWordTimed`: a word that has finished
/// contributes its characters, the active word stops at its intra-word
/// position, and a word with no duration of its own falls back to the
/// line-level sweep when progress simulation is on (and counts as finished
/// when it is off).
pub fn word_stop(
    line: &LyricLine,
    adj_ms: i64,
    enable_progress: bool,
    next_line: Option<&LyricLine>,
) -> f32 {
    let words = &line.words;
    let total_chars: usize = words
        .iter()
        .filter(|w| !w.text.is_empty())
        .map(|w| w.text.chars().count())
        .sum();
    let total_chars = total_chars.max(1);

    let mut char_offset = 0usize;
    let mut active_char_pos: f32 = -1.0;
    let mut any_done = false;
    // The widget paints a *separate* done layer and masks it at `stop`, but it
    // builds that layer word by word — a word whose turn has not come yet is
    // drawn fully transparent, so the pending layer shows through it no matter
    // how far the mask reaches. `stop` therefore has to stop at the first such
    // word, or a later `any_done` would lift it to 1.0 and paint words that
    // have not started in the done colour.
    let mut first_transparent: Option<f32> = None;

    for w in words.iter().filter(|w| !w.text.is_empty()) {
        let len = w.text.chars().count();
        let word_start = line.start.num_milliseconds() + w.rel_start.num_milliseconds();
        let word_end = word_start + w.duration.num_milliseconds();
        let start_frac = char_offset as f32 / total_chars as f32;
        let end_frac = (char_offset + len) as f32 / total_chars as f32;

        if w.duration.num_milliseconds() > 0 {
            if adj_ms >= word_end {
                any_done = true;
            } else if adj_ms >= word_start {
                let intra = (adj_ms - word_start) as f32 / w.duration.num_milliseconds() as f32;
                active_char_pos = char_offset as f32 + len as f32 * intra.clamp(0.0, 1.0);
            } else {
                // Turn has not come: transparent in the widget's done layer.
                first_transparent = Some(first_transparent.unwrap_or(start_frac).min(start_frac));
            }
        } else if enable_progress {
            match line_progress(line, adj_ms, next_line) {
                // The widget gates this branch on `lineProgress > 0` and
                // treats a zero or absent progress as "the word is done".
                Some(p) if p > 0.0 && p >= end_frac => any_done = true,
                Some(p) if p > 0.0 && p > start_frac => {
                    let frac = (p - start_frac) / (end_frac - start_frac);
                    active_char_pos = char_offset as f32 + len as f32 * frac;
                }
                Some(p) if p > 0.0 => {
                    first_transparent =
                        Some(first_transparent.unwrap_or(start_frac).min(start_frac));
                }
                Some(_) => any_done = true,
                None => any_done = true,
            }
        } else {
            any_done = true;
        }
        char_offset += len;
    }

    let stop = if active_char_pos >= 0.0 {
        (active_char_pos / total_chars as f32).clamp(0.0, 1.0)
    } else if any_done {
        1.0
    } else {
        0.0
    };
    match first_transparent {
        Some(t) => stop.min(t),
        None => stop,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::LyricLine;
    use chrono::Duration;

    fn line(start_ms: i64, dur_ms: Option<i64>, text: &str) -> LyricLine {
        LyricLine {
            channels: vec![],
            start: Duration::milliseconds(start_ms),
            duration: dur_ms.map(Duration::milliseconds),
            text: text.to_string(),
            words: vec![],
        }
    }

    #[test]
    fn current_line_index_is_none_before_first_line() {
        let lines = vec![line(1000, None, "a"), line(5000, None, "b")];
        assert_eq!(current_line_index(&lines, 0), None);
        assert_eq!(current_line_index(&lines, 999), None);
        assert_eq!(current_line_index(&lines, 1000), Some(0));
        assert_eq!(current_line_index(&lines, 4999), Some(0));
        assert_eq!(current_line_index(&lines, 5000), Some(1));
        assert_eq!(current_line_index(&lines, 99999), Some(1));
    }

    #[test]
    fn uniform_line_progress_sweeps_over_the_line_duration() {
        let l = line(0, Some(7000), "abc");
        assert!((line_stop(&l, 3500, true, None) - 0.5).abs() < 1e-6);
        // Progress simulation off → the line is simply done.
        assert_eq!(line_stop(&l, 3500, false, None), 1.0);
        assert_eq!(line_stop(&l, 0, true, None), 0.0);
        assert_eq!(line_stop(&l, 99999, true, None), 1.0);
    }

    #[test]
    fn line_without_duration_falls_back_to_the_next_line() {
        let l = line(1000, None, "abc");
        let next = line(6000, None, "def");
        // 2500 ms into the 5000 ms gap to the next line → halfway.
        assert!((line_stop(&l, 3500, true, Some(&next)) - 0.5).abs() < 1e-6);
        // No next line either → the 5000 ms default window, same arithmetic.
        assert!((line_stop(&l, 3500, true, None) - 0.5).abs() < 1e-6);
        // A nearer next line shortens the window.
        let soon = line(3000, None, "def");
        assert!((line_stop(&l, 2000, true, Some(&soon)) - 0.5).abs() < 1e-6);
    }

    /// The drift this module exists to prevent: `line_progress` used to have no
    /// fallback at all, so the per-word path painted the line fully done while
    /// `line_stop` swept it. Both must now report the same fraction.
    #[test]
    fn line_progress_and_line_stop_agree_on_a_undated_line() {
        let l = line(0, None, "abc");
        let next = line(7000, None, "def");
        let p = line_progress(&l, 3500, Some(&next)).expect("fallback applies");
        assert!((p - 0.5).abs() < 1e-6);
        // `line_stop` for a line with no word timing is just the line progress.
        assert!((line_stop(&l, 3500, true, Some(&next)) - p).abs() < 1e-6);
    }

    #[test]
    fn a_degenerate_line_renders_done_on_both_sides() {
        let l = line(0, Some(0), "abc");
        // No sweep is defined for an empty window …
        assert!(line_progress(&l, 0, None).is_none());
        // … and Dart's `lineSweepAt` returns null, which its widget turns into
        // the solid-done branch. `line_stop` must agree rather than paint the
        // line pending forever.
        assert_eq!(line_stop(&l, 0, true, None), 1.0);
    }

    #[test]
    fn word_timed_line_sweeps_per_word() {
        let mut l = line(0, Some(4000), "ab cd");
        l.words = vec![
            crate::model::LyricWord {
                text: "ab".into(),
                rel_start: Duration::milliseconds(0),
                duration: Duration::milliseconds(2000),
                channels: vec![],
            },
            crate::model::LyricWord {
                text: "cd".into(),
                rel_start: Duration::milliseconds(2000),
                duration: Duration::milliseconds(2000),
                channels: vec![],
            },
        ];
        assert!(has_word_timing(&l));
        assert_eq!(line_stop(&l, 0, true, None), 0.0);
        assert!((line_stop(&l, 1000, true, None) - 0.25).abs() < 1e-6);
        assert!((line_stop(&l, 3000, true, None) - 0.75).abs() < 1e-6);
        assert_eq!(line_stop(&l, 4000, true, None), 1.0);
    }

    /// A word whose turn has not come is painted *transparent* in the widget's
    /// done layer, so the pending colour shows through it. Painting it done
    /// because an earlier zero-duration word lifted `stop` to 1.0 would be a
    /// picture the in-app display never shows.
    #[test]
    fn an_unstarted_word_is_never_painted_done() {
        let mut l = line(0, None, "abc");
        l.words = vec![
            crate::model::LyricWord {
                text: "a".into(),
                rel_start: Duration::milliseconds(0),
                duration: Duration::milliseconds(0),
                channels: vec![],
            },
            crate::model::LyricWord {
                text: "bc".into(),
                rel_start: Duration::milliseconds(3000),
                duration: Duration::milliseconds(1000),
                channels: vec![],
            },
        ];
        // Simulation off → the zero-duration word counts as finished, which
        // used to lift `stop` to 1.0 and paint "bc" (not due until 3000 ms)
        // in the done colour.
        assert!((line_stop(&l, 500, false, None) - 1.0 / 3.0).abs() < 1e-6);
        // Once "bc" has finished there is nothing transparent left.
        assert!((line_stop(&l, 4000, false, None) - 1.0).abs() < 1e-6);
    }

    /// The widget gates its zero-duration branch on `lineProgress > 0`, so a
    /// progress of exactly zero still counts the word as finished.
    #[test]
    fn a_zero_sweep_counts_a_zero_duration_word_as_done() {
        let mut l = line(0, Some(4000), "ab");
        l.words = vec![
            crate::model::LyricWord {
                text: "w".into(),
                rel_start: Duration::milliseconds(0),
                duration: Duration::milliseconds(0),
                channels: vec![],
            },
            crate::model::LyricWord {
                text: "xy".into(),
                rel_start: Duration::milliseconds(1000),
                duration: Duration::milliseconds(3000),
                channels: vec![],
            },
        ];
        assert_eq!(line_progress(&l, 0, None), Some(0.0));
        // "w" is done (zero progress → the widget's else branch), "xy" is
        // transparent until 1000 ms, so exactly one of three characters shows.
        assert!((line_stop(&l, 0, true, None) - 1.0 / 3.0).abs() < 1e-6);
        // Mid-line the active word drives the stop, as the widget does.
        assert!((line_stop(&l, 2000, true, None) - 5.0 / 9.0).abs() < 1e-6);
        // Past the end every word is finished, so nothing is transparent.
        assert!((line_stop(&l, 4000, true, None) - 1.0).abs() < 1e-6);
    }

    /// Simulation off must not sweep a plain line — this is the rule the Dart
    /// rolling layout used to break.
    #[test]
    fn simulation_off_renders_a_plain_line_done() {
        let l = line(0, Some(4000), "abc");
        assert_eq!(line_stop(&l, 1000, false, None), 1.0);
        assert_eq!(line_progress(&l, 1000, None), Some(0.25));
    }
}
