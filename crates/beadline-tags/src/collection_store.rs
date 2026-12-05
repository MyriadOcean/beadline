// Collection file store — persists collections as JSON files on disk.
//
// The SQLite database is a cache/indexer. The canonical source of truth
// for collections (playlists, queues, groups) is the
// `{collections_dir}/{id}.json` file.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use sea_orm::prelude::DateTimeUtc;
use serde::{Deserialize, Serialize};

use crate::model::collection::{CollectionItem, CollectionMetadata};

// ---------------------------------------------------------------------------
// Global config directory
// ---------------------------------------------------------------------------

static COLLECTIONS_DIR: OnceLock<PathBuf> = OnceLock::new();

pub fn set_collections_dir(dir: PathBuf) -> Result<(), PathBuf> {
    COLLECTIONS_DIR.set(dir)
}

fn collections_dir() -> &'static Path {
    // When no directory is configured (e.g. during tests), use the system temp
    // directory to avoid leaking files into the source tree.
    COLLECTIONS_DIR
        .get()
        .map(|p| p.as_path())
        .unwrap_or_else(|| {
            static FALLBACK: OnceLock<PathBuf> = OnceLock::new();
            FALLBACK.get_or_init(|| std::env::temp_dir().join("beadline_collections"))
        })
}

// ---------------------------------------------------------------------------
// File format
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CollectionFile {
    pub id: String,
    pub name: String,
    pub collection_type: String,
    #[serde(default)]
    pub is_locked: bool,
    #[serde(default)]
    pub display_order: i32,
    #[serde(default)]
    pub is_group: bool,
    #[serde(default, rename = "currentIndex")]
    pub current_index: i32,
    #[serde(default, rename = "playbackPositionMs")]
    pub playback_position_ms: i64,
    #[serde(default)]
    pub was_playing: bool,
    #[serde(default, rename = "removeAfterPlay")]
    pub remove_after_play: bool,
    #[serde(default, rename = "isQueue")]
    pub is_queue: bool,
    #[serde(default)]
    pub items: Vec<CollectionItem>,
    pub created_at: DateTimeUtc,
    pub updated_at: DateTimeUtc,
}

impl CollectionFile {
    fn from_metadata(
        id: String,
        name: String,
        collection_type: &str,
        is_group: bool,
        metadata: &CollectionMetadata,
    ) -> Self {
        CollectionFile {
            id,
            name,
            collection_type: collection_type.to_string(),
            is_locked: metadata.is_locked,
            display_order: metadata.display_order,
            is_group,
            current_index: metadata.current_index,
            playback_position_ms: metadata.playback_position_ms,
            was_playing: metadata.was_playing,
            remove_after_play: metadata.remove_after_play,
            is_queue: metadata.is_queue,
            items: metadata.items.clone(),
            created_at: metadata.created_at,
            updated_at: metadata.updated_at,
        }
    }

    fn to_metadata(&self) -> CollectionMetadata {
        CollectionMetadata {
            is_locked: self.is_locked,
            display_order: self.display_order,
            items: self.items.clone(),
            current_index: self.current_index,
            playback_position_ms: self.playback_position_ms,
            was_playing: self.was_playing,
            remove_after_play: self.remove_after_play,
            is_queue: self.is_queue,
            created_at: self.created_at,
            updated_at: self.updated_at,
        }
    }
}

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

/// A scanned collection entry with all fields needed by the caller.
#[derive(Debug, Clone)]
pub struct CollectionScanEntry {
    pub id: String,
    pub name: String,
    pub collection_type: String,
    pub is_group: bool,
    pub metadata: CollectionMetadata,
}

fn collection_path(id: &str) -> PathBuf {
    collections_dir().join(format!("{id}.json"))
}

pub fn ensure_dir() -> io::Result<()> {
    fs::create_dir_all(collections_dir())
}

/// Write a collection to its JSON file on disk.
pub fn write_collection(
    id: &str,
    name: &str,
    collection_type: &str,
    is_group: bool,
    metadata: &CollectionMetadata,
) -> io::Result<()> {
    ensure_dir()?;
    let cf = CollectionFile::from_metadata(
        id.to_string(),
        name.to_string(),
        collection_type,
        is_group,
        metadata,
    );
    let json = serde_json::to_string_pretty(&cf)?;
    fs::write(collection_path(id), json)
}

/// Read a collection from its JSON file.
pub fn read_collection(id: &str) -> io::Result<Option<CollectionScanEntry>> {
    let path = collection_path(id);
    if !path.exists() {
        return Ok(None);
    }
    let json = fs::read_to_string(&path)?;
    let cf: CollectionFile = serde_json::from_str(&json)?;
    let metadata = cf.to_metadata();
    Ok(Some(CollectionScanEntry {
        id: cf.id,
        name: cf.name,
        collection_type: cf.collection_type,
        is_group: cf.is_group,
        metadata,
    }))
}

/// Delete a collection's JSON file.
pub fn delete_collection_file(id: &str) -> io::Result<()> {
    let path = collection_path(id);
    if path.exists() {
        fs::remove_file(&path)?;
    }
    Ok(())
}

/// Scan the collections directory and return all parsed collections.
pub fn scan_all_collections() -> io::Result<Vec<CollectionScanEntry>> {
    ensure_dir()?;
    let mut result = Vec::new();
    for entry in fs::read_dir(collections_dir())? {
        let entry = entry?;
        let path = entry.path();
        if path.extension().map_or(false, |e| e == "json") {
            if let Ok(json) = fs::read_to_string(&path) {
                if let Ok(cf) = serde_json::from_str::<CollectionFile>(&json) {
                    let metadata = cf.to_metadata();
                    result.push(CollectionScanEntry {
                        id: cf.id,
                        name: cf.name,
                        collection_type: cf.collection_type,
                        is_group: cf.is_group,
                        metadata,
                    });
                }
            }
        }
    }
    Ok(result)
}
