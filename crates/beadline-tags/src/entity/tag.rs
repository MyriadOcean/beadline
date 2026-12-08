use sea_orm::entity::prelude::*;

/// sea-orm entity for the `tags` table.
///
/// The `key` column distinguishes named tags (key is Some) from nameless tags (key is None).
/// Collection-specific data has been moved to the `collections` table.
/// Tags that represent a collection have a non-null `collection_id`.
#[derive(Clone, Debug, PartialEq, Eq, DeriveEntityModel)]
#[sea_orm(table_name = "tags")]
pub struct Model {
    #[sea_orm(primary_key, auto_increment = false)]
    pub id: String,
    /// For named tags, this is the tag key (e.g. "artist", "album").
    /// For nameless tags, this is None/NULL.
    pub key: Option<String>,
    /// The tag's display name / value.
    pub name: String,
    /// One of: "builtin", "user", "automatic".
    pub tag_type: String,
    pub parent_id: Option<String>,
    pub include_children: bool,
    pub is_locked: bool,
    pub display_order: i32,
    /// JSON metadata for collections that haven't been migrated yet.
    /// Deprecated: use the `collections` table instead.
    pub playlist_metadata_json: Option<String>,
    pub is_group: bool,
    /// FK to the `collections` table. Non-null when this tag represents a collection.
    pub collection_id: Option<String>,
}

#[derive(Copy, Clone, Debug, EnumIter, DeriveRelation)]
pub enum Relation {
    #[sea_orm(has_many = "super::tag_alias::Entity")]
    Aliases,
    #[sea_orm(
        belongs_to = "super::collection::Entity",
        from = "Column::CollectionId",
        to = "super::collection::Column::Id"
    )]
    Collection,
}

impl Related<super::tag_alias::Entity> for Entity {
    fn to() -> RelationDef {
        Relation::Aliases.def()
    }
}

impl Related<super::collection::Entity> for Entity {
    fn to() -> RelationDef {
        Relation::Collection.def()
    }
}

impl ActiveModelBehavior for ActiveModel {}
