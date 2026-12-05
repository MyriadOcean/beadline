//! One frame's **decisions** for the `screen` layout, before anything is laid
//! out or painted.
//!
//! This is rung 2 of the de-duplication. Rung 1 single-sourced the *timeline*
//! (which line is current, how far it has swept). What was still duplicated
//! was the decision layer on top of it: which line goes in which slot, whether
//! the preview shows, whether the line has faded, where the countdown dots go,
//! and which slot carries a sweep. That block existed twice — once in
//! `LyricRenderer::render_screen`, once in `ScreenLyricsWidget.build` — and a
//! third time, partially and with its own drift, in
//! `receiver/js/timeline.js::screenScene`.
//!
//! **Geometry deliberately stays out of here.** Flutter owns text layout
//! (wrapping, `FittedBox` scale-down, ellipsis, `maxLines: 2`) and cannot
//! consume a pre-computed rect without re-implementing it, and the Rust
//! renderer owns its own. What is shared is everything that decides *what* is
//! drawn, not *where the glyphs land*. The layout constants both sides do
//! duplicate are still to be lifted, as rung 2b.
//!
//! The rules are ported verbatim from `ScreenLyricsWidget.build`, which is the
//! reference — the app is the truth, and the cast renderer and the receiver
//! both follow it. Changing anything here changes the picture on every side at
//! once, which is the point.

use crate::model::LyricLine;
use crate::timeline::{current_line_index, line_stop};

/// Where the countdown dots sit.
///
/// The widget appends them in three mutually exclusive places, and which one
/// depends on whether a preview is showing rather than on which slot holds the
/// current line — a subtlety kept rather than "simplified".
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CountdownPlace {
    /// No preview: a row below both slots, on the current line's side.
    Below,
    /// Inside the upper (left) slot, above its text.
    InLeft,
    /// Inside the lower (right) slot, above its text.
    InRight,
    /// Not shown this frame.
    None,
}

/// The four thresholds the `screen` decision layer reads.
///
/// Kept separate from `beadline_capture::renderer::StyleConfig` because
/// `beadline-capture` depends on this crate, not the other way round. The in-app
/// widget builds it straight from its own constructor parameters; the renderer
/// adapts its config.
#[derive(Debug, Clone, Copy, Default)]
pub struct SceneStyle {
    /// `lyricFadeDelay` — hide a finished line after N seconds.
    pub fade_delay_s: i64,
    /// `nextLyricPreviewThreshold` — show the next line as preview within N s.
    pub preview_threshold_s: i64,
    /// `countdownThreshold` — only count down across long (>N s) intervals.
    pub countdown_threshold_s: i64,
    /// `countdownDisplaySeconds` — how many dots to draw.
    pub countdown_display_s: i64,
}

/// Everything the `screen` layout needs for one frame.
#[derive(Debug)]
pub struct ScreenScene<'a> {
    /// Position plus the document offset — every time comparison here uses it.
    pub adj_ms: i64,
    /// `getLineIndexAt`; `None` before the first line starts.
    pub current_idx: Option<usize>,
    /// The line under the cursor, **including** one that has faded out: the
    /// countdown is derived from it, so it must survive the fade.
    pub current: Option<&'a LyricLine>,
    /// What actually gets painted — `current`, unless it has faded.
    pub effective_current: Option<&'a LyricLine>,
    pub next: Option<&'a LyricLine>,
    pub fade_expired: bool,
    pub show_preview: bool,
    /// Milliseconds until `next`; may be negative.
    pub time_until_next: i64,
    /// `-1.isOdd` is `true` in Dart, so the pre-roll window draws on the left.
    pub current_is_left: bool,
    /// The line in the **upper** slot (always laid out first by `Column`).
    pub left_line: Option<&'a LyricLine>,
    /// The line in the **lower** slot.
    pub right_line: Option<&'a LyricLine>,
    /// Which slot holds `current` — it decides which takes the painted branch
    /// and which takes the plain preview branch.
    pub left_is_current: bool,
    pub countdown: CountdownPlace,
    /// Karaoke stop for the **active** slot. The preview slot is always `1.0`,
    /// because it takes the plain branch with `position == null`.
    pub active_stop: f32,
}

impl<'a> ScreenScene<'a> {
    /// Build the scene for one frame.
    pub fn build(
        lines: &'a [LyricLine],
        offset_ms: i64,
        position_ms: i64,
        style: &SceneStyle,
        enable_progress: bool,
    ) -> Self {
        let adj_ms = position_ms + offset_ms;

        let current_idx = current_line_index(lines, adj_ms);
        let current = current_idx.and_then(|i| lines.get(i));
        // `getNextLine` is positional, not structural: before the first line
        // starts, the "next" line is still the first one.
        let next = match current_idx {
            Some(i) => lines.get(i + 1),
            None => lines.first(),
        };

        let fade_delay_ms = style.fade_delay_s * 1000;
        let (fade_expired, time_until_next) = match current {
            Some(cur) => {
                let end_ms = cur.start.num_milliseconds()
                    + cur.duration.map(|d| d.num_milliseconds()).unwrap_or(5000);
                let expired = adj_ms > end_ms && (adj_ms - end_ms) >= fade_delay_ms;
                let until = next
                    .map(|n| n.start.num_milliseconds() - adj_ms)
                    .unwrap_or(0);
                (expired, until)
            }
            None => (
                false,
                next.map(|n| n.start.num_milliseconds() - adj_ms)
                    .unwrap_or(0),
            ),
        };
        let effective_current = if fade_expired { None } else { current };

        // In-app decides the side from `currentIndex.isOdd`; `-1.isOdd` is
        // true in Dart, so a pre-roll window draws on the left.
        let current_is_left = match current_idx {
            Some(i) => i % 2 == 1,
            None => true,
        };

        // The preview is derived independently of the fade — it stays up after
        // the current line has faded — and truncates to whole seconds
        // (`Duration.inSeconds <= threshold`), i.e. a floor division rather
        // than an `* 1000` comparison.
        let show_preview = next.is_some()
            && time_until_next > 0
            && time_until_next.div_euclid(1000) <= style.preview_threshold_s;

        // `Column` lays the **left** slot out first, so the left slot is always
        // the upper one and the right slot below it — whichever of the two
        // holds the current line.
        let preview_or_none = if show_preview { next } else { None };
        let (left_line, right_line) = if current_is_left {
            (effective_current, preview_or_none)
        } else {
            (preview_or_none, effective_current)
        };

        // Countdown reads the *un-faded* current line, and is gated on the
        // whole interval rather than on the preview alone.
        let countdown = match (current, next) {
            (Some(cur), Some(nxt)) => {
                let total_s =
                    (nxt.start.num_milliseconds() - cur.start.num_milliseconds()).div_euclid(1000);
                let shown = total_s > style.countdown_threshold_s
                    && time_until_next > 0
                    && time_until_next.div_euclid(1000) <= style.countdown_display_s;
                if !shown {
                    CountdownPlace::None
                } else if !show_preview {
                    CountdownPlace::Below
                } else if current_is_left {
                    // Current is upper, preview lower → dots ride above the
                    // preview, i.e. in the lower slot.
                    CountdownPlace::InRight
                } else {
                    CountdownPlace::InLeft
                }
            }
            _ => CountdownPlace::None,
        };

        let active_stop = current
            .map(|cur| line_stop(cur, adj_ms, enable_progress, next))
            .unwrap_or(1.0);

        Self {
            adj_ms,
            current_idx,
            current,
            effective_current,
            next,
            fade_expired,
            show_preview,
            time_until_next,
            current_is_left,
            left_line,
            right_line,
            left_is_current: current_is_left,
            countdown,
            active_stop,
        }
    }

    /// Karaoke stop for the upper slot.
    pub fn left_stop(&self) -> f32 {
        if self.left_is_current {
            self.active_stop
        } else {
            1.0
        }
    }

    /// Karaoke stop for the lower slot.
    pub fn right_stop(&self) -> f32 {
        if self.left_is_current {
            1.0
        } else {
            self.active_stop
        }
    }
}

// ── unit tests ──────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::Duration;

    fn line(text: &str, start_ms: u64, duration_ms: Option<u64>) -> LyricLine {
        LyricLine {
            channels: vec![],
            start: Duration::milliseconds(start_ms as i64),
            duration: duration_ms.map(|ms| Duration::milliseconds(ms as i64)),
            text: text.to_string(),
            words: vec![],
        }
    }

    fn style() -> SceneStyle {
        SceneStyle {
            fade_delay_s: 3,
            preview_threshold_s: 10,
            countdown_threshold_s: 5,
            countdown_display_s: 3,
        }
    }

    fn scene(lines: &[LyricLine], position_ms: i64) -> ScreenScene<'_> {
        ScreenScene::build(lines, 0, position_ms, &style(), true)
    }

    #[test]
    fn pre_roll_draws_on_the_left_because_dart_minus_one_is_odd() {
        let lines = [
            line("first", 1000, Some(4000)),
            line("second", 6000, Some(4000)),
        ];
        let s = scene(&lines, 0);
        assert!(s.current_idx.is_none());
        assert!(s.current_is_left, "Dart's -1.isOdd is true");
        // Non-obvious but correct: nothing has *started*, yet the first line
        // is 1 s away and within the 10 s threshold, so it shows as a preview
        // — in the lower slot, because `currentIsLeft` is true and the upper
        // slot is the (empty) current line.
        assert!(
            s.show_preview,
            "the first line is 1 s away, within threshold"
        );
        assert!(
            s.left_line.is_none(),
            "the upper slot holds the current line"
        );
        assert_eq!(s.right_line.map(|l| l.text.as_str()), Some("first"));
        assert_eq!(s.countdown, CountdownPlace::None, "no current line");
        assert_eq!(s.active_stop, 1.0, "no active line, nothing to sweep");
    }

    #[test]
    fn before_the_first_line_the_first_line_is_the_next_one() {
        let lines = [
            line("first", 1000, Some(4000)),
            line("second", 6000, Some(4000)),
        ];
        let s = scene(&lines, 0);
        assert_eq!(s.next.map(|l| l.text.as_str()), Some("first"));
        assert_eq!(s.time_until_next, 1000);
    }

    #[test]
    fn slots_follow_index_parity_not_current_first_order() {
        let lines = [line("a", 0, Some(4000)), line("b", 6000, Some(4000))];

        // index 0 → even → current is the lower slot, preview the upper one.
        let s = scene(&lines, 1000);
        assert!(!s.current_is_left);
        assert_eq!(s.left_line.map(|l| l.text.as_str()), Some("b"));
        assert_eq!(s.right_line.map(|l| l.text.as_str()), Some("a"));
        assert!(!s.left_is_current);

        // index 1 → odd → current is the upper slot, and `b` is the last
        // line, so there is no successor and the lower slot stays empty.
        let s = scene(&lines, 7000);
        assert!(s.current_is_left);
        assert_eq!(s.left_line.map(|l| l.text.as_str()), Some("b"));
        assert!(s.right_line.is_none(), "b has no successor to preview");
        assert!(s.left_is_current);
    }

    #[test]
    fn the_preview_survives_the_fade() {
        // `a` runs 0..4000 with a 3 s fade, so by 7000 it has expired — but
        // the preview is derived independently and must still show.
        let lines = [line("a", 0, Some(4000)), line("b", 8000, Some(4000))];
        let s = scene(&lines, 7000);
        assert!(s.fade_expired);
        assert!(
            s.effective_current.is_none(),
            "the faded line is not painted"
        );
        assert!(s.current.is_some(), "but the countdown still reads it");
        assert!(s.show_preview, "the preview is independent of the fade");
        assert_eq!(s.left_line.map(|l| l.text.as_str()), Some("b"));
    }

    #[test]
    fn the_faded_line_takes_no_slot() {
        let lines = [line("a", 0, Some(4000)), line("b", 60000, Some(4000))];
        let s = scene(&lines, 7000);
        assert!(s.fade_expired);
        assert!(!s.show_preview, "60 s away, far beyond the 10 s threshold");
        assert!(s.left_line.is_none());
        assert!(s.right_line.is_none());
        assert_eq!(s.countdown, CountdownPlace::None);
    }

    #[test]
    fn the_preview_never_shows_once_the_next_line_is_current() {
        // `b` starts at 4000 and `a` has no gap to it, so at 4500 the preview
        // would be *negative* remaining time — must not show.
        let lines = [line("a", 0, Some(4000)), line("b", 4000, Some(4000))];
        let s = scene(&lines, 4500);
        assert!(!s.show_preview);
        // `getNextLine` returns *null* here rather than a line already in the
        // past, so the remaining time reads 0, never negative.
        assert_eq!(s.time_until_next, 0);
    }

    #[test]
    fn the_preview_threshold_truncates_to_whole_seconds() {
        // 10 400 ms away → `inSeconds == 10` → still within a 10 s threshold.
        let lines = [line("a", 0, Some(10000)), line("b", 30400, Some(4000))];
        let s = scene(&lines, 20000);
        assert_eq!(s.time_until_next, 10400);
        assert!(s.show_preview, "10400.div_euclid(1000) == 10 <= 10");
    }

    #[test]
    fn countdown_needs_a_long_interval_and_a_near_next_line() {
        let lines = [line("a", 0, Some(4000)), line("b", 20000, Some(4000))];
        // 20 s apart (> 5) but 12 s away (> 3) → off.
        assert_eq!(scene(&lines, 8000).countdown, CountdownPlace::None);
        // Now 2 s away, inside the 3 s window → on, and no preview shown yet
        // (12 s then 2 s: at 18000 the remaining is 2000 ms = 2 s ≤ 10, so the
        // preview *is* showing and the dots ride in it).
        assert_eq!(scene(&lines, 18000).countdown, CountdownPlace::InLeft);
    }

    #[test]
    fn countdown_moves_to_the_side_the_preview_occupies() {
        let lines = [line("a", 0, Some(4000)), line("b", 8000, Some(4000))];
        // index 0 → current lower, preview upper → dots in the lower slot.
        let s = scene(&lines, 6500);
        assert!(s.show_preview);
        assert_eq!(s.countdown, CountdownPlace::InLeft);

        // Three lines: at index 1 the preview sits in the lower slot, so the
        // dots follow it there. The interval must clear the 5 s threshold too
        // — `b` to `c` is 8 s, and `c` is 2.5 s away.
        let lines = [
            line("a", 0, Some(4000)),
            line("b", 10000, Some(4000)),
            line("c", 18000, Some(4000)),
        ];
        let s = scene(&lines, 15500);
        assert!(s.show_preview, "2500 ms away, within 10 s");
        assert!(!s.fade_expired, "b ended 1.5 s ago, inside the 3 s fade");
        assert!(s.current_is_left, "index 1 is odd");
        assert_eq!(s.countdown, CountdownPlace::InRight);
    }

    #[test]
    fn only_the_active_slot_carries_a_sweep() {
        let lines = [
            LyricLine {
                channels: vec![],
                start: Duration::zero(),
                duration: Some(Duration::milliseconds(4000)),
                text: "ab".into(),
                // Two 2 000 ms words so a half-line sweep lands exactly on
                // the boundary between them.
                words: vec![crate::model::LyricWord {
                    text: "ab".into(),
                    rel_start: Duration::zero(),
                    duration: Duration::milliseconds(4000),
                    channels: vec![],
                }],
            },
            line("cd", 6000, Some(4000)),
        ];

        // index 0 → current is the lower slot, so it is the one that sweeps.
        let s = scene(&lines, 2000);
        assert!(!s.left_is_current);
        assert!(
            (s.active_stop - 0.5).abs() < 1e-6,
            "halfway through the line"
        );
        assert_eq!(s.left_stop(), 1.0, "the preview slot is fully done");
        assert!((s.right_stop() - 0.5).abs() < 1e-6);
    }
}
