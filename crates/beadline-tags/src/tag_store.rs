// Tag file store — persists tags as JSON files on disk.
//
// The SQLite database is a cache/indexer. The canonical source of truth
// for tags is the `{tags_dir}/{id}.json` file. On startup, files are
// synced into the database. Runtime mutations write to both.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

use crate::model::tag::{Tag, TagType};

// ---------------------------------------------------------------------------
// Global config directory
// ---------------------------------------------------------------------------

static TAGS_DIR: OnceLock<PathBuf> = OnceLock::new();

pub fn set_tags_dir(dir: PathBuf) -> Result<(), PathBuf> {
    TAGS_DIR.set(dir)
}

fn tags_dir() -> &'static Path {
    // When no directory is configured (e.g. during tests), use the system temp
    // directory to avoid leaking files into the source tree.
    TAGS_DIR.get().map(|p| p.as_path()).unwrap_or_else(|| {
        static FALLBACK: OnceLock<PathBuf> = OnceLock::new();
        FALLBACK.get_or_init(|| std::env::temp_dir().join("beadline_tags"))
    })
}

// ---------------------------------------------------------------------------
// File format
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
struct TagFile {
    pub id: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key: Option<String>,
    pub name: String,
    pub tag_type: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    #[serde(default)]
    pub alias_names: Vec<String>,
    #[serde(default = "default_true")]
    pub include_children: bool,
    #[serde(default)]
    pub is_locked: bool,
    #[serde(default)]
    pub display_order: i32,
    #[serde(default)]
    pub is_group: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub collection_id: Option<String>,
}

fn default_true() -> bool {
    true
}

fn tag_type_to_str(tt: &TagType) -> &str {
    match tt {
        TagType::BuiltIn => "builtin",
        TagType::User => "user",
        TagType::Automatic => "automatic",
    }
}

fn str_to_tag_type(s: &str) -> TagType {
    match s {
        "builtin" => TagType::BuiltIn,
        "user" => TagType::User,
        _ => TagType::Automatic,
    }
}

impl From<&Tag> for TagFile {
    fn from(t: &Tag) -> Self {
        TagFile {
            id: t.id.clone(),
            key: t.key.clone(),
            name: t.name.clone(),
            tag_type: tag_type_to_str(&t.tag_type).to_string(),
            parent_id: t.parent_id.clone(),
            alias_names: t.alias_names.clone(),
            include_children: t.include_children,
            is_locked: t.is_locked,
            display_order: t.display_order,
            is_group: t.is_group,
            collection_id: t.metadata.as_ref().map(|_| t.id.clone()), // placeholder
        }
    }
}

impl TagFile {
    fn into_tag(self) -> Tag {
        Tag {
            id: self.id,
            key: self.key,
            name: self.name,
            tag_type: str_to_tag_type(&self.tag_type),
            parent_id: self.parent_id,
            alias_names: self.alias_names,
            include_children: self.include_children,
            is_locked: self.is_locked,
            display_order: self.display_order,
            is_group: self.is_group,
            metadata: None, // loaded separately from collection store
        }
    }
}

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

fn tag_path(id: &str) -> PathBuf {
    tags_dir().join(format!("{id}.json"))
}

/// Ensure the tags directory exists.
pub fn ensure_dir() -> io::Result<()> {
    fs::create_dir_all(tags_dir())
}

/// Write a tag to its JSON file on disk.
pub fn write_tag(tag: &Tag) -> io::Result<()> {
    ensure_dir()?;
    let tf: TagFile = tag.into();
    let json = serde_json::to_string_pretty(&tf)?;
    fs::write(tag_path(&tag.id), json)
}

/// Read a tag from its JSON file on disk.
pub fn read_tag(id: &str) -> io::Result<Option<Tag>> {
    let path = tag_path(id);
    if !path.exists() {
        return Ok(None);
    }
    let json = fs::read_to_string(&path)?;
    let tf: TagFile = serde_json::from_str(&json)?;
    Ok(Some(tf.into_tag()))
}

/// Delete a tag's JSON file from disk.
pub fn delete_tag_file(id: &str) -> io::Result<()> {
    let path = tag_path(id);
    if path.exists() {
        fs::remove_file(&path)?;
    }
    Ok(())
}

/// Scan the tags directory and return all parsed tags.
pub fn scan_all_tags() -> io::Result<Vec<Tag>> {
    ensure_dir()?;
    let mut tags = Vec::new();
    for entry in fs::read_dir(tags_dir())? {
        let entry = entry?;
        let path = entry.path();
        if path.extension().map_or(false, |e| e == "json") {
            if let Ok(json) = fs::read_to_string(&path) {
                if let Ok(tf) = serde_json::from_str::<TagFile>(&json) {
                    tags.push(tf.into_tag());
                }
            }
        }
    }
    Ok(tags)
}
