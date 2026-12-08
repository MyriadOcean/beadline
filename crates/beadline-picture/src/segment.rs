//! HLS segment cutting and playlist writing.
//!
//! The playlist is **growing**: segments are appended as they are produced
//! and the playlist is rewritten after every cut, so the TV can start
//! playing after the first segment exists instead of waiting for the whole
//! song (requirement 2). `#EXT-X-ENDLIST` is written only when the producer
//! says the stream is finished, which is what lets a live client tell
//! "still going" from "done".

use anyhow::{Context, Result};
use std::io::Write;
use std::path::{Path, PathBuf};

/// Directory + playlist for one cast session.
pub struct Segmenter {
    dir: PathBuf,
    playlist: PathBuf,
    target_duration_s: u64,
    /// Media sequence of the next segment, i.e. how many are already live.
    sequence: u64,
    /// True once `finish()` has run; guards against appending after ENDLIST.
    finished: bool,
}

impl Segmenter {
    /// Create `dir` and an empty (but valid) playlist so the HTTP route can
    /// answer `200` from the very first moment of a session.
    pub fn create(dir: impl Into<PathBuf>, target_duration_s: u64) -> Result<Self> {
        let dir = dir.into();
        std::fs::create_dir_all(&dir).with_context(|| format!("create {}", dir.display()))?;
        let playlist = dir.join("index.m3u8");
        let s = Self {
            dir,
            playlist,
            target_duration_s: target_duration_s.max(1),
            sequence: 0,
            finished: false,
        };
        s.write_playlist()?;
        Ok(s)
    }

    /// Like [`Self::create`], but continue the sequence at `start_sequence`.
    ///
    /// Used when a warm look-ahead prefix already occupies `seg00000..`. The
    /// playlist lists whatever segments are on disk and the next [`Self::push`]
    /// writes `seg{start_sequence}`.
    pub fn create_at(
        dir: impl Into<PathBuf>,
        target_duration_s: u64,
        start_sequence: u64,
    ) -> Result<Self> {
        let mut s = Self::create(dir, target_duration_s)?;
        s.sequence = start_sequence;
        s.write_playlist()?;
        Ok(s)
    }

    /// Copy an existing prefix directory's segments into this session and move
    /// the write head after them.
    pub fn preload(&mut self, src: &Path) -> Result<u64> {
        let mut count = 0u64;
        loop {
            let name = format!("seg{count:05}.ts");
            let source = src.join(&name);
            if !source.is_file() {
                break;
            }
            std::fs::copy(&source, self.dir.join(&name))
                .with_context(|| format!("copy {}", source.display()))?;
            let dur = src.join(format!("{name}.dur"));
            if dur.is_file() {
                std::fs::copy(&dur, self.dir.join(format!("{name}.dur")))
                    .with_context(|| format!("copy {}", dur.display()))?;
            }
            count += 1;
        }
        self.sequence = count;
        self.finished = false;
        // A preloaded segment may be longer than the new session's target; a
        // playlist whose TARGETDURATION is shorter than a segment is rejected
        // by strict clients.
        if let Ok(existing) = self.read_existing() {
            let max = existing
                .iter()
                .map(|(_, duration)| duration.ceil().max(1.0) as u64)
                .max()
                .unwrap_or(0);
            self.target_duration_s = self.target_duration_s.max(max);
        }
        self.write_playlist()?;
        Ok(count)
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    /// Sum of the published segments' durations, in seconds. The authoritative
    /// HLS timeline (the `.dur` sidecars), used as the warm-start offset so the
    /// live continuation does not overlap or gap the prefix.
    pub fn total_duration_s(&self) -> f64 {
        self.read_existing()
            .map(|segments| segments.iter().map(|(_, duration)| *duration).sum())
            .unwrap_or(0.0)
    }

    pub fn playlist_path(&self) -> &Path {
        &self.playlist
    }

    pub fn segment_count(&self) -> u64 {
        self.sequence
    }

    pub fn is_finished(&self) -> bool {
        self.finished
    }

    /// Write one segment and publish it in the playlist.
    ///
    /// `duration_s` is rounded **up** — `#EXT-X-TARGETDURATION` must be at
    /// least every segment's duration, and rounding down would make a client
    /// reject the playlist outright.
    pub fn push(&mut self, bytes: &[u8], duration_s: f64) -> Result<PathBuf> {
        if self.finished {
            anyhow::bail!("cannot append a segment after ENDLIST");
        }
        let name = format!("seg{:05}.ts", self.sequence);
        let path = self.dir.join(&name);
        // Publish atomically. A renderer is free to fetch this file the
        // instant the playlist mentions it, and a half-written segment would
        // stall it for the rest of the song. The same is true — more so — of
        // a *rewind*, which overwrites a segment that has already been
        // advertised.
        {
            let tmp = self.dir.join(format!("{name}.tmp"));
            {
                let mut f = std::fs::File::create(&tmp)
                    .with_context(|| format!("create {}", tmp.display()))?;
                f.write_all(bytes).context("write segment")?;
                f.flush().context("flush segment")?;
            }
            std::fs::rename(&tmp, &path).with_context(|| format!("publish {}", path.display()))?;
        }
        let dur = duration_s.max(0.0);
        let rounded = dur.ceil().max(1.0) as u64;
        if rounded > self.target_duration_s {
            // Never advertise a target shorter than a segment we emit.
            self.target_duration_s = rounded;
        }
        // The duration lives beside the segment so a playlist rewrite — which
        // re-reads the directory rather than threading state through every
        // call — can still recover it.
        std::fs::write(self.dir.join(format!("{name}.dur")), format!("{dur:.6}"))
            .context("write segment duration")?;
        self.sequence += 1;
        self.write_playlist()?;
        Ok(path)
    }

    /// Hand the write head back to segment `n`, so the next [`push`](Self::push)
    /// overwrites `seg{n}` instead of appending after the tail.
    ///
    /// This is the *next segment boundary* a renderer honours: after an
    /// in-app settings change (requirement 3) everything from `n` on is
    /// re-produced under the new style, while segments the renderer has
    /// already displayed are left alone. Files above `n` are deliberately
    /// **not** deleted — the playlist keeps naming them, so a client that
    /// re-fetches sees the same URLs in the same order rather than a list
    /// that shrank underneath it.
    pub fn reset_from(&mut self, n: u64) -> Result<()> {
        if n > self.sequence {
            anyhow::bail!("cannot rewind to segment {n}, only {} exist", self.sequence);
        }
        self.sequence = n;
        // We are live again: `ENDLIST` would tell a client the stream is over
        // just as we start re-producing it.
        self.finished = false;
        self.write_playlist()?;
        Ok(())
    }

    /// Mark the stream complete. The playlist gets its `#EXT-X-ENDLIST`.
    pub fn finish(&mut self) -> Result<()> {
        if !self.finished {
            // A rewind deliberately leaves the segments it did not re-produce
            // in place (see `reset_from`), and `read_existing` lists every
            // contiguous file. If the re-render ended earlier than the run it
            // replaced, those leftovers are the *old* style and would be
            // served as the song's ending. Unreachable is not the same as
            // harmless: drop them before the playlist says ENDLIST.
            let mut i = self.sequence;
            while self.dir.join(format!("seg{i:05}.ts")).exists() {
                let _ = std::fs::remove_file(self.dir.join(format!("seg{i:05}.ts")));
                let _ = std::fs::remove_file(self.dir.join(format!("seg{i:05}.ts.dur")));
                i += 1;
            }
            self.finished = true;
            self.write_playlist()?;
        }
        Ok(())
    }

    /// Rewrite the whole playlist. Cheap (a few hundred bytes) and the only
    /// way to keep it consistent for a client that re-fetches it mid-song.
    fn write_playlist(&self) -> Result<()> {
        let names: Vec<(String, f64)> = self.read_existing()?;
        let mut out = String::new();
        out.push_str("#EXTM3U\n");
        out.push_str("#EXT-X-VERSION:3\n");
        out.push_str("#EXT-X-ALLOW-CACHE:NO\n");
        out.push_str(&format!(
            "#EXT-X-TARGETDURATION:{}\n",
            self.target_duration_s
        ));
        // EVENT: segments are only ever appended, which is exactly what a
        // client needs in order to start now and keep catching up.
        out.push_str("#EXT-X-PLAYLIST-TYPE:EVENT\n");
        // Ask a live client to enter at the start of the playlist rather
        // than at its live edge. A seek/recast deliberately restarts the
        // stream at the requested picture; a client that joins near the
        // edge would silently show a later position than the app. Clients
        // that do not implement the tag ignore it, so this is not a
        // correctness dependency — it is the difference between exact and
        // live-edge entry on the ones that do.
        out.push_str("#EXT-X-START:TIME-OFFSET=0.000,PRECISE=YES\n");
        // `sequence` is the *write head*, `names.len()` what is actually on
        // disk. They differ after a rewind, where the head moves back over
        // segments that are still listed. Media sequence must never move
        // backwards — a client that has already begun at 0 must not be told
        // the timeline restarted — so clamp rather than subtract. (The head
        // only ever moves *behind* the listed set; nothing is ever removed
        // from the front, so 0 stays correct.)
        let media_sequence = self.sequence.saturating_sub(names.len() as u64);
        out.push_str(&format!("#EXT-X-MEDIA-SEQUENCE:{media_sequence}\n"));
        for (name, dur) in &names {
            out.push_str(&format!("#EXTINF:{:.3},\n", dur));
            out.push_str(&name);
            out.push('\n');
        }
        if self.finished {
            out.push_str("#EXT-X-ENDLIST\n");
        }

        let tmp = self.dir.join("index.m3u8.tmp");
        std::fs::write(&tmp, out.as_bytes()).with_context(|| format!("write {}", tmp.display()))?;
        std::fs::rename(&tmp, &self.playlist)
            .with_context(|| format!("publish {}", self.playlist.display()))?;
        Ok(())
    }

    /// Re-derive the segment list from disk so the durations survive a
    /// rewrite without being threaded through every call.
    ///
    /// Durations are recovered from a sidecar `.dur` file written alongside
    /// each segment; without one a segment counts as one target duration.
    fn read_existing(&self) -> Result<Vec<(String, f64)>> {
        let mut out = Vec::new();
        let mut i = 0u64;
        loop {
            let name = format!("seg{i:05}.ts");
            let path = self.dir.join(&name);
            if !path.exists() {
                break;
            }
            let dur = std::fs::read_to_string(self.dir.join(format!("{name}.dur")))
                .ok()
                .and_then(|s| s.trim().parse::<f64>().ok())
                .unwrap_or(self.target_duration_s as f64);
            out.push((name, dur));
            i += 1;
        }
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(tag: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("beadline-picture-seg-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir
    }

    fn read(p: &Path) -> String {
        std::fs::read_to_string(p).expect("read playlist")
    }

    #[test]
    fn starts_with_a_publishable_empty_playlist() {
        let dir = scratch("empty");
        let s = Segmenter::create(&dir, 1).expect("create");
        let pl = read(s.playlist_path());
        // The HTTP route must be able to answer 200 from moment zero, so the
        // playlist is valid before any segment exists (requirement 2).
        assert!(
            pl.starts_with("#EXTM3U\n"),
            "must be a valid media playlist"
        );
        assert!(pl.contains("#EXT-X-TARGETDURATION:1\n"));
        assert!(pl.contains("#EXT-X-MEDIA-SEQUENCE:0\n"));
        assert!(!pl.contains("#EXT-X-ENDLIST"), "not finished yet");
        assert!(!pl.contains("#EXTINF"), "no segments yet");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn segments_appear_in_order_and_survive_a_rewrite() {
        let dir = scratch("append");
        let mut s = Segmenter::create(&dir, 1).expect("create");
        for i in 0..3 {
            s.push(format!("SEG{i}").as_bytes(), 1.5).expect("push");
        }
        let pl = read(s.playlist_path());
        assert_eq!(pl.matches("#EXTINF:1.500,").count(), 3, "{pl}");
        assert!(pl.find("seg00000.ts").unwrap() < pl.find("seg00002.ts").unwrap());
        assert_eq!(s.segment_count(), 3);
        assert!(!pl.contains("#EXT-X-ENDLIST"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn target_duration_is_never_shorter_than_a_segment() {
        let dir = scratch("target");
        let mut s = Segmenter::create(&dir, 1).expect("create");
        s.push(b"x", 4.0).expect("push");
        let pl = read(s.playlist_path());
        assert!(
            pl.contains("#EXT-X-TARGETDURATION:4\n"),
            "a 4s segment under a 1s target would be rejected: {pl}"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn media_sequence_tracks_the_number_of_live_segments() {
        let dir = scratch("seq");
        let mut s = Segmenter::create(&dir, 1).expect("create");
        s.push(b"a", 1.0).expect("push");
        // MEDIA-SEQUENCE is the index of the *first* segment in the playlist,
        // i.e. how many have already slid out. Nothing has slid, so 0.
        assert!(read(s.playlist_path()).contains("#EXT-X-MEDIA-SEQUENCE:0\n"));
        s.push(b"b", 1.0).expect("push");
        assert!(read(s.playlist_path()).contains("#EXT-X-MEDIA-SEQUENCE:0\n"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn finish_writes_endlist_and_then_refuses_more_segments() {
        let dir = scratch("finish");
        let mut s = Segmenter::create(&dir, 1).expect("create");
        s.push(b"a", 1.0).expect("push");
        s.finish().expect("finish");
        assert!(read(s.playlist_path()).contains("#EXT-X-ENDLIST\n"));
        assert!(s.push(b"b", 1.0).is_err(), "no segments after ENDLIST");
        // finish() is idempotent — a double-stop must not corrupt the file.
        s.finish().expect("finish again");
        assert_eq!(read(s.playlist_path()).matches("#EXT-X-ENDLIST").count(), 1);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn rewinding_the_write_head_overwrites_and_keeps_the_media_sequence() {
        let dir = scratch("rewind");
        let mut seg = Segmenter::create(&dir, 1).unwrap();
        seg.push(b"aaaa", 1.0).unwrap();
        seg.push(b"bbbb", 1.0).unwrap();
        seg.push(b"cccc", 1.0).unwrap();
        assert_eq!(seg.segment_count(), 3);

        // A settings change: re-produce everything from segment 1 on.
        seg.reset_from(1).unwrap();
        assert_eq!(seg.segment_count(), 1, "write head moved back");
        assert!(
            dir.join("seg00002.ts").exists(),
            "already-advertised segments must not be deleted out from under a client"
        );
        let plist = read(&seg.playlist_path());
        // Still EVENT, still starting at 0 — the timeline never restarts.
        assert!(plist.contains("#EXT-X-MEDIA-SEQUENCE:0\n"), "{plist}");
        assert!(plist.contains("#EXT-X-PLAYLIST-TYPE:EVENT\n"), "{plist}");
        assert!(!plist.contains("#EXT-X-ENDLIST"), "live again: {plist}");

        // The next push re-uses the name rather than appending after the tail.
        seg.push(b"BBBB", 1.0).unwrap();
        assert_eq!(seg.segment_count(), 2);
        assert_eq!(
            std::fs::read(dir.join("seg00001.ts")).unwrap(),
            b"BBBB",
            "segment 1 must have been replaced in place"
        );
        assert_eq!(seg.segment_count(), 2);
    }

    #[test]
    fn finishing_drops_segments_a_rewind_never_re_produced() {
        let dir = scratch("prune");
        let mut seg = Segmenter::create(&dir, 1).unwrap();
        seg.push(b"old0", 1.0).unwrap();
        seg.push(b"old1", 1.0).unwrap();
        seg.push(b"old2", 1.0).unwrap();

        // Re-produce from segment 1 but stop after one segment.
        seg.reset_from(1).unwrap();
        seg.push(b"new1", 1.0).unwrap();
        seg.finish().unwrap();

        assert!(dir.join("seg00000.ts").exists());
        assert_eq!(std::fs::read(dir.join("seg00001.ts")).unwrap(), b"new1");
        assert!(
            !dir.join("seg00002.ts").exists(),
            "the old-style tail must not survive into the served playlist"
        );
        let plist = read(&seg.playlist_path());
        assert!(!plist.contains("seg00002"), "{plist}");
        assert!(plist.contains("#EXT-X-ENDLIST"), "{plist}");
    }

    #[test]
    fn a_rewind_past_the_end_is_refused() {
        let dir = scratch("rewind-too-far");
        let mut seg = Segmenter::create(&dir, 1).unwrap();
        seg.push(b"aaaa", 1.0).unwrap();
        assert!(seg.reset_from(5).is_err());
    }

    #[test]
    fn a_playlist_is_rewritten_atomically() {
        let dir = scratch("atomic");
        let mut s = Segmenter::create(&dir, 1).expect("create");
        s.push(b"a", 1.0).expect("push");
        // A half-written playlist would make a re-fetching client see a
        // truncated file; the rename must leave no .tmp behind.
        assert!(!dir.join("index.m3u8.tmp").exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
    #[test]
    fn preload_continues_after_the_prefix() {
        let src = scratch("prefix-src");
        let mut prefix = Segmenter::create(&src, 1).unwrap();
        prefix.push(b"p0", 1.0).unwrap();
        prefix.push(b"p1", 1.0).unwrap();
        prefix.finish().unwrap();

        let dst = scratch("prefix-dst");
        let mut live = Segmenter::create(&dst, 1).unwrap();
        let count = live.preload(&src).unwrap();
        assert_eq!(count, 2);
        assert_eq!(live.segment_count(), 2);

        live.push(b"l2", 1.0).unwrap();
        assert!(dst.join("seg00002.ts").exists());
        let plist = read(&live.playlist_path());
        assert!(!plist.contains("#EXT-X-ENDLIST"), "{plist}");
        assert!(plist.contains("seg00000.ts"), "{plist}");
        assert!(plist.contains("seg00002.ts"), "{plist}");
    }

}
