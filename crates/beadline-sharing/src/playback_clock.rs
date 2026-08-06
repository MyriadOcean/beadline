//! Guest-side playback clock: prediction and correction.
//!
//! Guests never poll the host for playback position. Instead they:
//! 1. Predict the current position locally from the last `PlaybackSync`
//!    event, using a host-clock-offset estimate and the reported rate
//!    (1.0 playing / 0.0 paused);
//! 2. Correct against the periodic (10s) truth push:
//!    - snap directly if drift exceeds [`SNAP_THRESHOLD_MS`], or the song or
//!      play-state changed;
//!    - otherwise ease toward the truth at a capped rate
//!      ([`MAX_PULL_MS_PER_SEC`]) so the position does not visibly jerk.
//!
//! Pure Rust so it is fully unit/property testable without a network.

use chrono::DateTime;

use crate::protocol::PlaybackSync;

/// Maximum per-second pull toward host truth while easing (ms/s).
pub const MAX_PULL_MS_PER_SEC: i64 = 50;
/// Snap threshold: if the local prediction drifts from host truth by more
/// than this, jump directly instead of easing (ms).
pub const SNAP_THRESHOLD_MS: i64 = 1_000;

fn parse_rfc3339_ms(s: &str) -> Option<i64> {
    DateTime::parse_from_rfc3339(s)
        .ok()
        .map(|dt| dt.timestamp_millis())
}

/// Guest-side playback clock state.
#[derive(Debug, Clone, PartialEq)]
pub struct PlaybackClock {
    /// Reported position at the sync timestamp (clamped to >= 0).
    position_ms: i64,
    /// Reported media duration (clamped to >= 0).
    duration_ms: i64,
    /// Reported rate: 1.0 when playing, 0.0 when paused.
    rate: f64,
    /// Estimated host-wall-clock offset: host_now ≈ local_now + offset_ms.
    offset_ms: i64,
    /// Host timestamp of the last sync (host wall clock, ms epoch).
    synced_at_ms: i64,
    /// Local arrival time of the last sync (local wall clock, ms epoch).
    received_at_ms: i64,
    /// Song the clock is tracking.
    song_unit_id: String,
    /// Queue index the clock is tracking.
    queue_index: i32,
}

impl PlaybackClock {
    /// Build a clock from a fresh `PlaybackSync` truth.
    pub fn from_sync(sync: &PlaybackSync, received_at_ms: i64) -> Self {
        let host_ts = parse_rfc3339_ms(&sync.timestamp).unwrap_or(received_at_ms);
        Self {
            position_ms: sync.position_ms.max(0),
            duration_ms: sync.duration_ms.max(0),
            rate: if sync.is_playing { 1.0 } else { 0.0 },
            offset_ms: host_ts - received_at_ms,
            synced_at_ms: host_ts,
            received_at_ms,
            song_unit_id: sync.song_unit_id.clone(),
            queue_index: sync.queue_index,
        }
    }

    /// Replace the clock state with a newer truth sync.
    pub fn update(&mut self, sync: &PlaybackSync, received_at_ms: i64) {
        *self = Self::from_sync(sync, received_at_ms);
    }

    /// The song unit this clock is tracking.
    pub fn song_unit_id(&self) -> &str {
        &self.song_unit_id
    }

    /// The queue index this clock is tracking.
    pub fn queue_index(&self) -> i32 {
        self.queue_index
    }

    /// Whether the tracked playback is playing (rate > 0).
    pub fn is_playing(&self) -> bool {
        self.rate > 0.0
    }

    /// Predicted playback position at local time `now_ms`.
    ///
    /// Clamped to `[0, duration]`; never goes backwards while rate is 0.
    pub fn predict_position_ms(&self, now_ms: i64) -> i64 {
        let host_now_ms = now_ms + self.offset_ms;
        let elapsed_ms = (host_now_ms - self.synced_at_ms).max(0);
        let pos = self.position_ms + (elapsed_ms as f64 * self.rate) as i64;
        pos.max(0).min(self.duration_ms.max(0))
    }

    /// Correct a predicted position toward a fresh truth sync.
    ///
    /// * Snaps to `truth` when drift > [`SNAP_THRESHOLD_MS`], or when the
    ///   song or play-state changed (the prediction basis is stale).
    /// * Otherwise eases toward `truth`, pulling at most
    ///   [`MAX_PULL_MS_PER_SEC`] × seconds since `truth_arrived_at_ms`.
    pub fn corrected_position_ms(
        &self,
        sync: &PlaybackSync,
        now_ms: i64,
        truth_arrived_at_ms: i64,
    ) -> i64 {
        let predicted = self.predict_position_ms(now_ms);
        let truth = sync.position_ms.max(0);

        let basis_changed = sync.song_unit_id != self.song_unit_id
            || sync.queue_index != self.queue_index
            || sync.is_playing != (self.rate > 0.0);
        let drift = truth - predicted;

        if basis_changed || drift.abs() > SNAP_THRESHOLD_MS {
            return truth;
        }

        // Ease: pull at most MAX_PULL_MS_PER_SEC per second elapsed since the
        // truth sync arrived.
        let seconds = ((now_ms - truth_arrived_at_ms) as f64 / 1000.0).max(0.0);
        let max_pull = (seconds * MAX_PULL_MS_PER_SEC as f64) as i64;
        if drift.abs() <= max_pull {
            truth
        } else if drift > 0 {
            predicted + max_pull
        } else {
            predicted - max_pull
        }
    }
}

/// Build a `PlaybackSync` from fields (test helper).
#[cfg(test)]
fn sync(
    song_unit_id: &str,
    position_ms: i64,
    duration_ms: i64,
    is_playing: bool,
    timestamp: &str,
    queue_index: i32,
) -> PlaybackSync {
    PlaybackSync {
        song_unit_id: song_unit_id.into(),
        position_ms,
        duration_ms,
        is_playing,
        queue_index,
        timestamp: timestamp.into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::Utc;

    fn now_ms() -> i64 {
        Utc::now().timestamp_millis()
    }

    fn ts_from_ms(ms: i64) -> String {
        DateTime::from_timestamp_millis(ms)
            .unwrap()
            .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
    }

    #[test]
    fn predicts_forward_at_rate_one() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 200_000, true, &ts_from_ms(host_ts), 0),
            host_ts, // zero skew
        );
        // 5s later the host has advanced 5s.
        let predicted = clock.predict_position_ms(host_ts + 5_000);
        assert_eq!(predicted, 15_000);
    }

    #[test]
    fn paused_clock_does_not_move() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 42_000, 200_000, false, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        for delta in [0, 1_000, 60_000] {
            assert_eq!(clock.predict_position_ms(host_ts + delta), 42_000);
        }
    }

    #[test]
    fn predicts_with_positive_skew() {
        // Host clock is 3s ahead of local clock.
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 0, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts - 3_000,
        );
        // Locally 2s after arrival, the host has advanced 2s since the sync.
        assert_eq!(clock.predict_position_ms(host_ts - 1_000), 2_000);
    }

    #[test]
    fn clamps_to_zero_and_duration() {
        let host_ts = now_ms();
        // Negative position clamps to 0.
        let clock = PlaybackClock::from_sync(
            &sync("song-1", -500, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        assert_eq!(clock.predict_position_ms(host_ts), 0);
        // Long pause-free playback clamps at duration.
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 99_000, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        assert_eq!(clock.predict_position_ms(host_ts + 30_000), 100_000);
    }

    #[test]
    fn small_drift_eases_toward_truth() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        // Truth sent 1s after the sync with a consistent position (11_000).
        // Correcting 500ms after the truth arrived: prediction is 11_500,
        // drift −500 (within snap threshold) → ease at 50ms/s × 0.5s = 25ms.
        let corrected = clock.corrected_position_ms(
            &sync(
                "song-1",
                11_000,
                100_000,
                true,
                &ts_from_ms(host_ts + 1_000),
                0,
            ),
            host_ts + 1_500,
            host_ts + 1_000,
        );
        assert_eq!(corrected, 11_475);
    }

    #[test]
    fn small_drift_within_budget_snaps_to_truth() {
        let host_ts = now_ms();
        // Paused clock: prediction never moves, so drift stays small.
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 100_000, false, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        // Truth (paused, position nudged +40ms by a seek) arrives; correcting
        // 1s later: drift +40 ≤ 50ms/s budget → take truth fully.
        let corrected = clock.corrected_position_ms(
            &sync(
                "song-1",
                10_040,
                100_000,
                false,
                &ts_from_ms(host_ts + 2_000),
                0,
            ),
            host_ts + 3_000,
            host_ts + 2_000,
        );
        assert_eq!(corrected, 10_040);
    }

    #[test]
    fn large_drift_snaps() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        // Truth says the host seeked far ahead: prediction is 12_000, truth
        // is 15_000 → drift 3_000 > 1s threshold → snap directly.
        let corrected = clock.corrected_position_ms(
            &sync(
                "song-1",
                15_000,
                100_000,
                true,
                &ts_from_ms(host_ts + 2_000),
                0,
            ),
            host_ts + 2_000,
            host_ts + 2_000,
        );
        assert_eq!(corrected, 15_000);
    }

    #[test]
    fn song_change_snaps() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        let corrected = clock.corrected_position_ms(
            &sync(
                "song-2",
                500,
                100_000,
                true,
                &ts_from_ms(host_ts + 1_000),
                0,
            ),
            host_ts + 1_000,
            host_ts + 1_000,
        );
        assert_eq!(corrected, 500);
    }

    #[test]
    fn pause_sync_snaps_and_stops() {
        let host_ts = now_ms();
        let clock = PlaybackClock::from_sync(
            &sync("song-1", 10_000, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        let mut clock = clock;
        clock.update(
            &sync(
                "song-1",
                12_500,
                100_000,
                false,
                &ts_from_ms(host_ts + 2_000),
                0,
            ),
            host_ts + 2_000,
        );
        // Frozen at the pause position.
        assert_eq!(clock.predict_position_ms(host_ts + 60_000), 12_500);
    }

    #[test]
    fn update_replaces_basis() {
        let host_ts = now_ms();
        let mut clock = PlaybackClock::from_sync(
            &sync("song-1", 0, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts,
        );
        clock.update(
            &sync("song-1", 0, 100_000, true, &ts_from_ms(host_ts), 0),
            host_ts - 10_000, // 10s of local time since host ts → +10s
        );
        assert_eq!(clock.predict_position_ms(host_ts), 10_000);
    }

    #[cfg(test)]
    mod property_tests {
        use proptest::prelude::*;

        use super::*;

        proptest! {
            #[test]
            fn prediction_never_negative_or_beyond_duration(
                position in 0i64..1_000_000,
                duration in 1_000i64..2_000_000,
                elapsed in 0i64..10_000_000,
                playing in proptest::bool::ANY,
            ) {
                let host_ts = now_ms();
                let clock = PlaybackClock::from_sync(
                    &sync("song-1", position, duration, playing, &ts_from_ms(host_ts), 0),
                    host_ts,
                );
                let predicted = clock.predict_position_ms(host_ts + elapsed);
                prop_assert!(predicted >= 0, "prediction must never be negative");
                prop_assert!(
                    predicted <= duration,
                    "prediction must never exceed duration ({} > {})",
                    predicted,
                    duration
                );
            }

            #[test]
            fn prediction_is_monotonic_while_playing(
                position in 0i64..1_000_000,
                duration in 1_000i64..2_000_000,
                t1 in 0i64..60_000,
                t2 in 0i64..60_000,
            ) {
                let host_ts = now_ms();
                let clock = PlaybackClock::from_sync(
                    &sync("song-1", position, duration, true, &ts_from_ms(host_ts), 0),
                    host_ts,
                );
                let p1 = clock.predict_position_ms(host_ts + t1.min(t2));
                let p2 = clock.predict_position_ms(host_ts + t1.max(t2));
                prop_assert!(p2 >= p1, "position must not go backwards while playing");
            }

            #[test]
            fn correction_never_overshoots_budget(
                position in 0i64..1_000_000,
                duration in 1_000i64..2_000_000,
                truth_pos in 0i64..1_000_000,
                elapsed in 0i64..60_000,
            ) {
                let host_ts = now_ms();
                let clock = PlaybackClock::from_sync(
                    &sync("song-1", position, duration, true, &ts_from_ms(host_ts), 0),
                    host_ts,
                );
                let truth = sync("song-1", truth_pos, duration, true, &ts_from_ms(host_ts + elapsed), 0);
                let corrected = clock.corrected_position_ms(&truth, host_ts + elapsed, host_ts + elapsed);
                let predicted = clock.predict_position_ms(host_ts + elapsed);
                let drift = (corrected - predicted).abs();
                if (truth_pos - predicted).abs() <= SNAP_THRESHOLD_MS {
                    // Easing path: pull is bounded by budget.
                    let max_pull = elapsed as f64 / 1000.0 * MAX_PULL_MS_PER_SEC as f64;
                    prop_assert!(drift as f64 <= max_pull + 1.0, "eased pull exceeded budget: {} > {}", drift, max_pull);
                } else {
                    // Snap path: correction lands exactly on truth.
                    prop_assert_eq!(corrected, truth_pos);
                }
            }
        }
    }
}
