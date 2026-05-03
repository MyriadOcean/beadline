use chrono::Utc;
use sea_orm::{entity::prelude::*, Set};
use serde_json;

use crate::model::collection::CollectionMetadata;

type DateTimeUtc = chrono::DateTime<Utc>;

/// Entity for the `collections` table.
///
/// Collections are playlists, queues, and groups.
/// They have their own identity separate from tags, but
/// tags can reference collections via `collection_id`.
#[derive(Clone, Debug, PartialEq, Eq, DeriveEntityModel)]
#[sea_orm(table_name = "collections")]
pub struct Model {
    #[sea_orm(primary_key, auto_increment = false)]
    pub id: String,
    pub name: String,
    /// One of: "playlist", "queue", "group".
    pub collection_type: String,
    pub is_locked: bool,
    pub display_order: i32,
    /// The CollectionMetadata as JSON.
    pub metadata_json: String,
    pub created_at: DateTimeUtc,
    pub updated_at: DateTimeUtc,
}

#[derive(Copy, Clone, Debug, EnumIter, DeriveRelation)]
pub enum Relation {}

impl ActiveModelBehavior for ActiveModel {}

impl Model {
    /// Parse the stored metadata JSON into a CollectionMetadata struct.
    pub fn metadata(&self) -> Result<CollectionMetadata, serde_json::Error> {
        serde_json::from_str(&self.metadata_json)
    }

    /// Create a new ActiveModel for insertion.
    pub fn new_active(
        id: String,
        name: String,
        collection_type: &str,
        metadata: &CollectionMetadata,
    ) -> ActiveModel {
        let now = Utc::now();
        ActiveModel {
            id: Set(id),
            name: Set(name),
            collection_type: Set(collection_type.to_string()),
            is_locked: Set(metadata.is_locked),
            display_order: Set(metadata.display_order),
            metadata_json: Set(serde_json::to_string(metadata).unwrap_or_default()),
            created_at: Set(now),
            updated_at: Set(now),
        }
    }

    /// Derive the CollectionMetadata type enum from the stored string.
    pub fn collection_type_enum(&self) -> crate::model::collection::CollectionType {
        match self.collection_type.as_str() {
            "queue" => crate::model::collection::CollectionType::Queue,
            "group" => crate::model::collection::CollectionType::Group,
            _ => crate::model::collection::CollectionType::Playlist,
        }
    }
}
