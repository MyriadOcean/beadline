//! Filesystem-backed cache store.
//!
//! Layout:
//!
//! ```text
//! <dir>/<key_id>/<height>p.mp4       whole-video rendition
//! <dir>/<key_id>/<height>p.json      its metadata
//! <dir>/<key_id>/<height>p.mp4.part  in-progress write
//! <dir>/warm/<key_id>/<height>p/     HLS prefix directory (segments + playlist)
//! <dir>/warm/<key_id>/<height>p/meta.json
//! ```
//!
//! Writes are published by rename so a reader never sees a half-written file.
//! Eviction is LRU by `last_access_ms` and counts every file under `<dir>`.

use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result, bail};

use crate::key::{ContentKey, SourceFingerprint};
use crate::meta::{CacheEntry, CacheStats, now_ms};

#[derive(Debug, Clone)]
pub struct CacheHit {
    pub entry: CacheEntry,
    pub path: PathBuf,
}

#[derive(Debug, Clone)]
pub struct PrefixHit {
    pub entry: CacheEntry,
    pub dir: PathBuf,
}

#[derive(Debug, Clone)]
pub enum CacheSelection {
    Exact(CacheHit),
    Taller(CacheHit),
    None,
}

#[derive(Debug, Clone)]
pub struct CacheStore {
    dir: PathBuf,
    max_bytes: u64,
    enabled: bool,
}

impl CacheStore {
    pub fn configure(dir: impl Into<PathBuf>, max_bytes: u64, enabled: bool) -> Result<Self> {
        let dir = dir.into();
        fs::create_dir_all(&dir)
            .with_context(|| format!("create video cache dir {}", dir.display()))?;
        Ok(Self {
            dir,
            max_bytes,
            enabled,
        })
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn enabled(&self) -> bool {
        self.enabled
    }

    pub fn max_bytes(&self) -> u64 {
        self.max_bytes
    }

    fn key_dir(&self, key_id: &str) -> PathBuf {
        self.dir.join(key_id)
    }

    fn warm_key_dir(&self, key_id: &str) -> PathBuf {
        self.dir.join("warm").join(key_id)
    }

    fn whole_meta_path(&self, key_id: &str, height: u32) -> PathBuf {
        self.key_dir(key_id).join(format!("{height}p.json"))
    }

    fn whole_data_path(&self, key_id: &str, height: u32) -> PathBuf {
        self.key_dir(key_id).join(format!("{height}p.mp4"))
    }

    fn prefix_dir(&self, key_id: &str, height: u32) -> PathBuf {
        self.warm_key_dir(key_id).join(format!("{height}p"))
    }

    /// Publish a finished whole-video MP4 into the cache.
    ///
    /// `tmp_path` is moved, not copied (same filesystem expected); a cross-device
    /// move falls back to copy+remove.
    pub fn put(
        &self,
        tmp_path: &Path,
        key: &ContentKey,
        mut entry: CacheEntry,
    ) -> Result<CacheEntry> {
        if !self.enabled {
            bail!("video cache is disabled");
        }
        let meta =
            fs::metadata(tmp_path).with_context(|| format!("stat {}", tmp_path.display()))?;
        if !meta.is_file() || meta.len() == 0 {
            bail!("{} is not a non-empty file", tmp_path.display());
        }
        let key_id = key.id();
        let key_dir = self.key_dir(&key_id);
        fs::create_dir_all(&key_dir).with_context(|| format!("create {}", key_dir.display()))?;

        entry.key_id = key_id.clone();
        entry.prefix = false;
        entry.partial = false;
        entry.file_name = format!("{}p.mp4", entry.height);
        entry.size_bytes = meta.len();
        entry.created_ms = now_ms();
        entry.last_access_ms = entry.created_ms;

        let dest = key_dir.join(&entry.file_name);
        if dest.exists() {
            let _ = fs::remove_file(&dest);
        }
        move_file(tmp_path, &dest)?;
        write_json(&self.whole_meta_path(&key_id, entry.height), &entry)?;

        tracing::info!(
            "video cache: stored {}p rendition {} ({} bytes)",
            entry.height,
            key_id,
            entry.size_bytes
        );
        self.evict_lru()?;
        Ok(entry)
    }

    /// Select a rendition for `target_height`.
    ///
    /// * `Exact` — same height; the caller serves the file as-is.
    /// * `Taller` — the smallest rendition above the target; the caller may
    ///   downscale it. A rendition **smaller** than the target is never
    ///   returned: a 720p cache must not serve or seed a 1080p cast.
    pub fn lookup(&self, key: &ContentKey, target_height: u32) -> CacheSelection {
        if !self.enabled {
            return CacheSelection::None;
        }
        let key_id = key.id();
        let entries = self.load_whole(&key_id);
        if entries.is_empty() {
            return CacheSelection::None;
        }

        let mut exact: Option<CacheEntry> = None;
        let mut taller: Option<CacheEntry> = None;
        for entry in entries {
            if entry.height == target_height {
                if exact
                    .as_ref()
                    .is_none_or(|current| entry.created_ms > current.created_ms)
                {
                    exact = Some(entry);
                }
            } else if entry.height > target_height {
                let better = taller.as_ref().is_none_or(|current| {
                    entry.height < current.height
                        || (entry.height == current.height && entry.created_ms > current.created_ms)
                });
                if better {
                    taller = Some(entry);
                }
            }
        }

        if let Some(entry) = exact {
            self.touch(&entry);
            return CacheSelection::Exact(CacheHit {
                path: self.whole_data_path(&key_id, entry.height),
                entry,
            });
        }
        if let Some(entry) = taller {
            self.touch(&entry);
            return CacheSelection::Taller(CacheHit {
                path: self.whole_data_path(&key_id, entry.height),
                entry,
            });
        }
        CacheSelection::None
    }

    /// Exact-height lookup, used by export's `prefer_cache`. Never returns a
    /// taller or shorter rendition: the export asked for that height.
    pub fn lookup_exact(&self, key: &ContentKey, height: u32) -> Option<CacheHit> {
        if !self.enabled {
            return None;
        }
        let key_id = key.id();
        let entry = self
            .load_whole(&key_id)
            .into_iter()
            .filter(|e| e.height == height)
            .max_by_key(|e| e.created_ms)?;
        self.touch(&entry);
        Some(CacheHit {
            path: self.whole_data_path(&key_id, entry.height),
            entry,
        })
    }

    /// Publish an HLS prefix directory.
    pub fn put_prefix(
        &self,
        tmp_dir: &Path,
        key: &ContentKey,
        mut entry: CacheEntry,
    ) -> Result<CacheEntry> {
        if !self.enabled {
            bail!("video cache is disabled");
        }
        if !tmp_dir.is_dir() {
            bail!("{} is not a directory", tmp_dir.display());
        }
        let key_id = key.id();
        let parent = self.warm_key_dir(&key_id);
        fs::create_dir_all(&parent).with_context(|| format!("create {}", parent.display()))?;
        let dest = self.prefix_dir(&key_id, entry.height);
        if dest.exists() {
            fs::remove_dir_all(&dest)
                .with_context(|| format!("remove stale {}", dest.display()))?;
        }
        move_dir(tmp_dir, &dest)?;

        entry.key_id = key_id.clone();
        entry.prefix = true;
        entry.partial = true;
        entry.file_name = String::new();
        entry.size_bytes = dir_size(&dest);
        entry.created_ms = now_ms();
        entry.last_access_ms = entry.created_ms;
        write_json(&dest.join("meta.json"), &entry)?;

        tracing::info!(
            "video cache: stored {}p look-ahead prefix {} ({} bytes)",
            entry.height,
            key_id,
            entry.size_bytes
        );
        self.evict_lru()?;
        Ok(entry)
    }

    pub fn lookup_prefix(&self, key: &ContentKey, height: u32) -> Option<PrefixHit> {
        if !self.enabled {
            return None;
        }
        let key_id = key.id();
        let dir = self.prefix_dir(&key_id, height);
        let meta_path = dir.join("meta.json");
        let entry: CacheEntry = read_json(&meta_path).ok()?;
        if entry.height != height || !entry.prefix {
            return None;
        }
        self.touch(&entry);
        Some(PrefixHit { entry, dir })
    }

    pub fn list(&self) -> Vec<CacheEntry> {
        let mut out = self.load_all();
        out.sort_by(|a, b| b.created_ms.cmp(&a.created_ms));
        out
    }

    pub fn delete(&self, key_id: &str, height: u32) -> Result<()> {
        if !is_safe_id(key_id) {
            bail!("invalid cache key id");
        }
        let mut removed = false;
        for path in [
            self.whole_data_path(key_id, height),
            self.whole_meta_path(key_id, height),
        ] {
            if path.exists() {
                fs::remove_file(&path).with_context(|| format!("remove {}", path.display()))?;
                removed = true;
            }
        }
        let prefix = self.prefix_dir(key_id, height);
        if prefix.exists() {
            fs::remove_dir_all(&prefix).with_context(|| format!("remove {}", prefix.display()))?;
            removed = true;
        }
        remove_if_empty(&self.key_dir(key_id));
        remove_if_empty(&self.warm_key_dir(key_id));
        if removed {
            tracing::info!("video cache: deleted {key_id} {height}p");
        }
        Ok(())
    }

    pub fn clear(&self) -> Result<()> {
        if !self.dir.exists() {
            return Ok(());
        }
        for entry in
            fs::read_dir(&self.dir).with_context(|| format!("read {}", self.dir.display()))?
        {
            let entry = entry?;
            let path = entry.path();
            if entry.file_type()?.is_dir() {
                fs::remove_dir_all(&path).with_context(|| format!("remove {}", path.display()))?;
            } else {
                fs::remove_file(&path).with_context(|| format!("remove {}", path.display()))?;
            }
        }
        tracing::info!("video cache: cleared");
        Ok(())
    }

    pub fn stats(&self) -> CacheStats {
        CacheStats {
            total_bytes: dir_size(&self.dir),
            file_count: self.load_all().len() as u64,
            max_bytes: self.max_bytes,
        }
    }

    fn load_whole(&self, key_id: &str) -> Vec<CacheEntry> {
        let dir = self.key_dir(key_id);
        let Ok(read) = fs::read_dir(&dir) else {
            return Vec::new();
        };
        read.filter_map(|entry| {
            let path = entry.ok()?.path();
            if path.extension().and_then(|e| e.to_str()) != Some("json") {
                return None;
            }
            read_json::<CacheEntry>(&path).ok().filter(|e| !e.prefix)
        })
        .collect()
    }

    fn load_all(&self) -> Vec<CacheEntry> {
        let mut out = Vec::new();
        let Ok(keys) = fs::read_dir(&self.dir) else {
            return out;
        };
        for key in keys.flatten() {
            let path = key.path();
            if !path.is_dir() {
                continue;
            }
            if path.file_name().and_then(|n| n.to_str()) == Some("warm") {
                if let Ok(warm_keys) = fs::read_dir(&path) {
                    for warm_key in warm_keys.flatten() {
                        if let Ok(heights) = fs::read_dir(warm_key.path()) {
                            for height in heights.flatten() {
                                let meta = height.path().join("meta.json");
                                if let Ok(entry) = read_json::<CacheEntry>(&meta) {
                                    out.push(entry);
                                }
                            }
                        }
                    }
                }
                continue;
            }
            if let Ok(files) = fs::read_dir(&path) {
                for file in files.flatten() {
                    let meta = file.path();
                    if meta.extension().and_then(|e| e.to_str()) != Some("json") {
                        continue;
                    }
                    if let Ok(entry) = read_json::<CacheEntry>(&meta) {
                        out.push(entry);
                    }
                }
            }
        }
        out
    }

    fn touch(&self, entry: &CacheEntry) {
        let mut updated = entry.clone();
        updated.last_access_ms = now_ms();
        let path = if entry.prefix {
            self.prefix_dir(&entry.key_id, entry.height)
                .join("meta.json")
        } else {
            self.whole_meta_path(&entry.key_id, entry.height)
        };
        let _ = write_json(&path, &updated);
    }

    /// Delete least-recently-used entries until the total fits.
    ///
    /// `max_bytes == 0` means unlimited.
    fn evict_lru(&self) -> Result<()> {
        if self.max_bytes == 0 {
            return Ok(());
        }
        if dir_size(&self.dir) <= self.max_bytes {
            return Ok(());
        }
        let mut entries = self.load_all();
        entries.sort_by_key(|e| e.last_access_ms);
        for entry in entries {
            // Recompute from disk: a delete removes the media file *and* its
            // metadata, so subtracting only the media size would over-evict.
            if dir_size(&self.dir) <= self.max_bytes {
                break;
            }
            let size = if entry.prefix {
                dir_size(&self.prefix_dir(&entry.key_id, entry.height))
            } else {
                fs::metadata(self.whole_data_path(&entry.key_id, entry.height))
                    .map(|m| m.len())
                    .unwrap_or(entry.size_bytes)
            };
            if let Err(error) = self.delete(&entry.key_id, entry.height) {
                tracing::warn!(
                    "video cache: could not evict {} {}p: {error}",
                    entry.key_id,
                    entry.height
                );
                continue;
            }
            tracing::info!(
                "video cache: evicted {} {}p ({size} bytes)",
                entry.key_id,
                entry.height
            );
        }
        Ok(())
    }
}

/// Build a fingerprint without failing on a missing file.
pub fn fingerprint(path: &str) -> SourceFingerprint {
    SourceFingerprint::of(path)
}

fn is_safe_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.chars().all(|c| c.is_ascii_hexdigit())
}

fn write_json<T: serde::Serialize>(path: &Path, value: &T) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).with_context(|| format!("create {}", parent.display()))?;
    }
    let tmp = path.with_extension("json.tmp");
    let bytes = serde_json::to_vec_pretty(value).context("serialize cache metadata")?;
    fs::write(&tmp, bytes).with_context(|| format!("write {}", tmp.display()))?;
    fs::rename(&tmp, path).with_context(|| format!("publish {}", path.display()))?;
    Ok(())
}

fn read_json<T: serde::de::DeserializeOwned>(path: &Path) -> Result<T> {
    let bytes = fs::read(path).with_context(|| format!("read {}", path.display()))?;
    serde_json::from_slice(&bytes).context("parse cache metadata")
}

fn move_file(from: &Path, to: &Path) -> Result<()> {
    match fs::rename(from, to) {
        Ok(()) => Ok(()),
        Err(_) => {
            fs::copy(from, to)
                .with_context(|| format!("copy {} -> {}", from.display(), to.display()))?;
            fs::remove_file(from).with_context(|| format!("remove {}", from.display()))?;
            Ok(())
        }
    }
}

fn move_dir(from: &Path, to: &Path) -> Result<()> {
    match fs::rename(from, to) {
        Ok(()) => Ok(()),
        Err(_) => {
            copy_dir(from, to)?;
            fs::remove_dir_all(from).with_context(|| format!("remove {}", from.display()))?;
            Ok(())
        }
    }
}

fn copy_dir(from: &Path, to: &Path) -> Result<()> {
    fs::create_dir_all(to).with_context(|| format!("create {}", to.display()))?;
    for entry in fs::read_dir(from).with_context(|| format!("read {}", from.display()))? {
        let entry = entry?;
        let target = to.join(entry.file_name());
        if entry.file_type()?.is_dir() {
            copy_dir(&entry.path(), &target)?;
        } else {
            fs::copy(entry.path(), &target).with_context(|| {
                format!("copy {} -> {}", entry.path().display(), target.display())
            })?;
        }
    }
    Ok(())
}

fn remove_if_empty(path: &Path) -> Option<()> {
    let mut read = fs::read_dir(path).ok()?;
    if read.next().is_none() {
        let _ = fs::remove_dir(path);
    }
    Some(())
}

fn dir_size(path: &Path) -> u64 {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return 0;
    };
    if meta.is_file() {
        return meta.len();
    }
    let Ok(read) = fs::read_dir(path) else {
        return 0;
    };
    read.flatten().map(|entry| dir_size(&entry.path())).sum()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::key::{AudioIdentity, CodecTag, ContentKey};
    use crate::meta::CacheEntry;

    fn temp_dir(tag: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("beadline-cache-test-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn key(tag: &str) -> ContentKey {
        ContentKey {
            source: SourceFingerprint {
                path: format!("/music/{tag}.mp4"),
                size: 100,
                mtime_ms: 1,
            },
            lyrics_hash: 11,
            font_hash: 12,
            style_hash: 13,
            video_offset_ms: 0,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            accompaniment: AudioIdentity::VideoTrack,
            codec: CodecTag::Avc,
            schema: crate::CACHE_SCHEMA_VERSION,
        }
    }

    fn entry(height: u32) -> CacheEntry {
        CacheEntry {
            key_id: String::new(),
            title: "Song".into(),
            song_id: "song".into(),
            source_path: "/music/a.mp4".into(),
            width: height * 16 / 9,
            height,
            fps: 30,
            bitrate_bps: 8_000_000,
            codec: CodecTag::Avc,
            duration_ms: 240_000,
            has_lyrics: true,
            style_summary: "karaoke".into(),
            created_ms: 0,
            last_access_ms: 0,
            size_bytes: 0,
            prefix: false,
            partial: false,
            file_name: String::new(),
        }
    }

    fn put(store: &CacheStore, key: &ContentKey, height: u32, bytes: usize) -> CacheEntry {
        let tmp = store.dir().join(format!("in-{height}.mp4"));
        fs::write(&tmp, vec![7u8; bytes]).unwrap();
        store.put(&tmp, key, entry(height)).unwrap()
    }

    #[test]
    fn exact_beats_taller_and_smaller_is_never_selected() {
        let dir = temp_dir("select");
        let store = CacheStore::configure(&dir, 0, true).unwrap();
        let key = key("select");
        put(&store, &key, 720, 10);
        put(&store, &key, 1080, 10);

        match store.lookup(&key, 720) {
            CacheSelection::Exact(hit) => assert_eq!(hit.entry.height, 720),
            other => panic!("expected exact 720, got {other:?}"),
        }
        match store.lookup(&key, 480) {
            CacheSelection::Taller(hit) => assert_eq!(hit.entry.height, 720),
            other => panic!("expected taller 720, got {other:?}"),
        }
        assert!(matches!(store.lookup(&key, 2160), CacheSelection::None));
    }

    #[test]
    fn lookup_exact_does_not_return_a_taller_rendition() {
        let dir = temp_dir("exact");
        let store = CacheStore::configure(&dir, 0, true).unwrap();
        let key = key("exact");
        put(&store, &key, 720, 10);
        assert!(store.lookup_exact(&key, 1080).is_none());
        assert!(store.lookup_exact(&key, 720).is_some());
    }

    #[test]
    fn eviction_removes_oldest_until_under_limit() {
        let dir = temp_dir("evict");
        let key = key("evict");
        let unlimited = CacheStore::configure(&dir, 0, true).unwrap();
        let a = put(&unlimited, &key, 720, 100);
        // Make the first entry unambiguously older; two writes in the same
        // millisecond would otherwise tie.
        let mut old = a.clone();
        old.last_access_ms = crate::meta::now_ms() - 10_000;
        write_json(&unlimited.whole_meta_path(&a.key_id, a.height), &old).unwrap();
        // Fit exactly one entry plus a little slack: adding the second must
        // evict the older (720p) one.
        let limit = unlimited.stats().total_bytes + 20;
        let store = CacheStore::configure(&dir, limit, true).unwrap();
        put(&store, &key, 1080, 100);
        let entries = store.list();
        assert_eq!(entries.len(), 1, "one entry must be evicted");
        assert_eq!(entries[0].height, 1080);
    }

    #[test]
    fn prefix_round_trips_and_is_deleted_with_the_key() {
        let dir = temp_dir("prefix");
        let store = CacheStore::configure(&dir, 0, true).unwrap();
        let key = key("prefix");
        let tmp = dir.join("prefix-src");
        fs::create_dir_all(&tmp).unwrap();
        fs::write(tmp.join("seg00000.ts"), vec![1u8; 8]).unwrap();
        let mut meta = entry(1080);
        meta.partial = true;
        let stored = store.put_prefix(&tmp, &key, meta).unwrap();
        assert!(stored.prefix);
        assert_eq!(store.lookup_prefix(&key, 1080).unwrap().entry.height, 1080);
        store.delete(&stored.key_id, 1080).unwrap();
        assert!(store.lookup_prefix(&key, 1080).is_none());
    }

    #[test]
    fn stats_and_clear() {
        let dir = temp_dir("stats");
        let store = CacheStore::configure(&dir, 0, true).unwrap();
        let key = key("stats");
        put(&store, &key, 720, 12);
        let stats = store.stats();
        assert_eq!(stats.file_count, 1);
        assert!(stats.total_bytes >= 12);
        store.clear().unwrap();
        assert_eq!(store.stats().file_count, 0);
    }

    #[test]
    fn disabled_store_does_nothing() {
        let dir = temp_dir("disabled");
        let store = CacheStore::configure(&dir, 0, false).unwrap();
        let key = key("disabled");
        assert!(matches!(store.lookup(&key, 720), CacheSelection::None));
        assert!(store.lookup_exact(&key, 720).is_none());
        let tmp = dir.join("x.mp4");
        fs::write(&tmp, b"x").unwrap();
        assert!(store.put(&tmp, &key, entry(720)).is_err());
    }
}
