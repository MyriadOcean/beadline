// FRB-exposed tag types and repository functions.
//
// Types are re-exported directly from beadline_tags — no duplicate
// struct definitions, no conversion functions needed. Domain field
// names were aligned to match the desired Dart API surface.

use super::database_api::lock_db;

// ── Domain types ───────────────────────────────────────────────────────
// pub(crate) — accessible within ffi_beadline, invisible to FRB codegen

pub(crate) use beadline_tags::model::collection::CollectionItem as TagItem;
pub(crate) use beadline_tags::model::collection::CollectionItemType as TagItemType;
pub(crate) use beadline_tags::model::collection::CollectionMetadata as TagMetadata;
pub(crate) use beadline_tags::model::tag::{Tag, TagType};
use chrono::{DateTime, Utc};

// ── FRB mirrors (tells codegen how to translate domain types) ──────────

#[flutter_rust_bridge::frb(mirror(Tag))]
pub struct _Tag {
    pub id: String,
    pub name: String,
    pub key: Option<String>,
    pub tag_type: TagType,
    pub parent_id: Option<String>,
    pub alias_names: Vec<String>,
    pub include_children: bool,
    pub is_group: bool,
    pub is_locked: bool,
    pub display_order: i32,
    pub metadata: Option<TagMetadata>,
}

#[flutter_rust_bridge::frb(mirror(TagType))]
pub enum _TagType {
    BuiltIn,
    User,
    Automatic,
}

#[flutter_rust_bridge::frb(mirror(TagItem))]
pub struct _TagItem {
    pub id: String,
    pub item_type: TagItemType,
    pub target_id: String,
    pub order: i32,
    pub inherit_lock: bool,
}

#[flutter_rust_bridge::frb(mirror(TagItemType))]
pub enum _TagItemType {
    SongUnit,
    TagReference,
}

#[flutter_rust_bridge::frb(mirror(TagMetadata))]
pub struct _TagMetadata {
    pub is_locked: bool,
    pub display_order: i32,
    pub items: Vec<TagItem>,
    pub current_index: i32,
    pub playback_position_ms: i64,
    pub was_playing: bool,
    pub remove_after_play: bool,
    pub is_queue: bool,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

// ── API functions ──────────────────────────────────────────────────────

pub async fn create_tag(
    key: Option<String>,
    name: String,
    parent_id: Option<String>,
) -> Result<Tag, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::create_tag(conn, key, name, parent_id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn delete_tag(id: String) -> Result<(), String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::delete_tag(conn, &id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn update_tag(tag: Tag) -> Result<Tag, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::update_tag(conn, &tag)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_tag(id: String) -> Result<Option<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_tag(conn, &id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_all_tags() -> Result<Vec<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_all_tags(conn)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_children(parent_id: String) -> Result<Vec<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_children(conn, &parent_id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_descendants(tag_id: String) -> Result<Vec<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_descendants(conn, &tag_id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn add_alias(tag_id: String, alias: String) -> Result<(), String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::add_alias(conn, &tag_id, &alias)
        .await
        .map_err(|e| e.to_string())
}

pub async fn remove_alias(alias: String) -> Result<(), String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::remove_alias(conn, &alias)
        .await
        .map_err(|e| e.to_string())
}

pub async fn resolve_tag(name_or_alias: String) -> Result<Option<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::resolve_tag(conn, &name_or_alias)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_tag_path(tag_id: String) -> Result<String, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_tag_path(conn, &tag_id)
        .await
        .map_err(|e| e.to_string())
}

pub async fn get_tags_by_type(tag_type: String) -> Result<Vec<Tag>, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().unwrap();
    beadline_tags::repository::get_tags_by_type(conn, &tag_type)
        .await
        .map_err(|e| e.to_string())
}
