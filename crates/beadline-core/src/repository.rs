use chrono::Utc;
use sea_orm::*;

use crate::entity::{song_unit, song_unit_tag};
use crate::error::CoreError;
use crate::hash::calculate_hash;
use crate::model::song_unit::SongUnit as DomainSongUnit;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Convert a DB entity model + tag IDs into a domain SongUnit.
fn to_domain(model: song_unit::Model, tag_ids: Vec<String>) -> Result<DomainSongUnit, CoreError> {
    Ok(DomainSongUnit {
        id: model.id,
        metadata: serde_json::from_str(&model.metadata_json)?,
        sources: serde_json::from_str(&model.sources_json)?,
        preferences: serde_json::from_str(&model.preferences_json)?,
        tag_ids,
        library_location_id: model.library_location_id,
        is_temporary: model.is_temporary,
        discovered_at: model.discovered_at,
        original_file_path: model.original_file_path,
    })
}

async fn load_tag_ids(
    conn: &DatabaseConnection,
    song_unit_id: &str,
) -> Result<Vec<String>, CoreError> {
    let tags = song_unit_tag::Entity::find()
        .filter(song_unit_tag::Column::SongUnitId.eq(song_unit_id))
        .all(conn)
        .await?;
    Ok(tags.into_iter().map(|t| t.tag_id).collect())
}

async fn sync_tag_associations(
    conn: &DatabaseConnection,
    song_unit_id: &str,
    tag_ids: &[String],
) -> Result<(), CoreError> {
    delete_tag_associations(conn, song_unit_id).await?;
    for tag_id in tag_ids {
        song_unit_tag::Entity::insert(song_unit_tag::ActiveModel {
            song_unit_id: Set(song_unit_id.to_string()),
            tag_id: Set(tag_id.clone()),
            value: Set(None),
        })
        .exec(conn)
        .await?;
    }
    Ok(())
}

async fn delete_tag_associations(
    conn: &DatabaseConnection,
    song_unit_id: &str,
) -> Result<(), CoreError> {
    song_unit_tag::Entity::delete_many()
        .filter(song_unit_tag::Column::SongUnitId.eq(song_unit_id))
        .exec(conn)
        .await?;
    Ok(())
}

fn now_utc() -> chrono::DateTime<Utc> {
    Utc::now()
}

// ---------------------------------------------------------------------------
// CRUD
// ---------------------------------------------------------------------------

pub async fn insert_song_unit(
    conn: &DatabaseConnection,
    su: &DomainSongUnit,
) -> Result<(), CoreError> {
    let now = now_utc();
    let hash = calculate_hash(su);
    let model = song_unit::ActiveModel {
        id: Set(su.id.clone()),
        metadata_json: Set(serde_json::to_string(&su.metadata)?),
        sources_json: Set(serde_json::to_string(&su.sources)?),
        preferences_json: Set(serde_json::to_string(&su.preferences)?),
        hash: Set(hash),
        library_location_id: Set(su.library_location_id.clone()),
        is_temporary: Set(su.is_temporary),
        discovered_at: Set(su.discovered_at),
        original_file_path: Set(su.original_file_path.clone()),
        created_at: Set(now),
        updated_at: Set(now),
    };
    song_unit::Entity::insert(model).exec(conn).await?;
    sync_tag_associations(conn, &su.id, &su.tag_ids).await?;
    Ok(())
}

pub async fn update_song_unit(
    conn: &DatabaseConnection,
    su: &DomainSongUnit,
) -> Result<(), CoreError> {
    let now = now_utc();
    let hash = calculate_hash(su);
    let model = song_unit::ActiveModel {
        id: Set(su.id.clone()),
        metadata_json: Set(serde_json::to_string(&su.metadata)?),
        sources_json: Set(serde_json::to_string(&su.sources)?),
        preferences_json: Set(serde_json::to_string(&su.preferences)?),
        hash: Set(hash),
        library_location_id: Set(su.library_location_id.clone()),
        is_temporary: Set(su.is_temporary),
        discovered_at: Set(su.discovered_at),
        original_file_path: Set(su.original_file_path.clone()),
        created_at: NotSet,
        updated_at: Set(now),
    };
    song_unit::Entity::update(model).exec(conn).await?;
    sync_tag_associations(conn, &su.id, &su.tag_ids).await?;
    Ok(())
}

pub async fn delete_song_unit(conn: &DatabaseConnection, id: &str) -> Result<(), CoreError> {
    delete_tag_associations(conn, id).await?;
    song_unit::Entity::delete_by_id(id).exec(conn).await?;
    Ok(())
}

pub async fn get_song_unit(
    conn: &DatabaseConnection,
    id: &str,
) -> Result<Option<DomainSongUnit>, CoreError> {
    let model = song_unit::Entity::find_by_id(id).one(conn).await?;
    match model {
        Some(m) => {
            let tag_ids = load_tag_ids(conn, &m.id).await?;
            Ok(Some(to_domain(m, tag_ids)?))
        }
        None => Ok(None),
    }
}

pub async fn get_all_song_units(
    conn: &DatabaseConnection,
) -> Result<Vec<DomainSongUnit>, CoreError> {
    let models = song_unit::Entity::find().all(conn).await?;
    let mut result = Vec::with_capacity(models.len());
    for m in models {
        let id = m.id.clone();
        result.push(to_domain(m, load_tag_ids(conn, &id).await?)?);
    }
    Ok(result)
}

pub async fn get_song_units_paginated(
    conn: &DatabaseConnection,
    offset: u64,
    limit: u64,
) -> Result<Vec<DomainSongUnit>, CoreError> {
    let models = song_unit::Entity::find()
        .offset(offset)
        .limit(limit)
        .all(conn)
        .await?;
    let mut result = Vec::with_capacity(models.len());
    for m in models {
        let id = m.id.clone();
        result.push(to_domain(m, load_tag_ids(conn, &id).await?)?);
    }
    Ok(result)
}

pub async fn get_song_unit_count(conn: &DatabaseConnection) -> Result<u64, CoreError> {
    Ok(song_unit::Entity::find().count(conn).await?)
}

pub async fn get_song_units_by_library_location(
    conn: &DatabaseConnection,
    location_id: &str,
) -> Result<Vec<DomainSongUnit>, CoreError> {
    let models = song_unit::Entity::find()
        .filter(song_unit::Column::LibraryLocationId.eq(location_id))
        .all(conn)
        .await?;
    let mut result = Vec::with_capacity(models.len());
    for m in models {
        let id = m.id.clone();
        result.push(to_domain(m, load_tag_ids(conn, &id).await?)?);
    }
    Ok(result)
}

pub async fn get_song_units_by_hash(
    conn: &DatabaseConnection,
    hash: &str,
) -> Result<Vec<DomainSongUnit>, CoreError> {
    let models = song_unit::Entity::find()
        .filter(song_unit::Column::Hash.eq(hash))
        .all(conn)
        .await?;
    let mut result = Vec::with_capacity(models.len());
    for m in models {
        let id = m.id.clone();
        result.push(to_domain(m, load_tag_ids(conn, &id).await?)?);
    }
    Ok(result)
}

pub async fn get_temporary_song_units(
    conn: &DatabaseConnection,
) -> Result<Vec<DomainSongUnit>, CoreError> {
    let models = song_unit::Entity::find()
        .filter(song_unit::Column::IsTemporary.eq(true))
        .all(conn)
        .await?;
    let mut result = Vec::with_capacity(models.len());
    for m in models {
        let id = m.id.clone();
        result.push(to_domain(m, load_tag_ids(conn, &id).await?)?);
    }
    Ok(result)
}

pub async fn has_temporary_for_path(
    conn: &DatabaseConnection,
    path: &str,
) -> Result<bool, CoreError> {
    let count = song_unit::Entity::find()
        .filter(song_unit::Column::IsTemporary.eq(true))
        .filter(song_unit::Column::OriginalFilePath.eq(path))
        .count(conn)
        .await?;
    Ok(count > 0)
}

pub async fn delete_all_temporary(conn: &DatabaseConnection) -> Result<(), CoreError> {
    let temps = get_temporary_song_units(conn).await?;
    for t in temps {
        delete_song_unit(conn, &t.id).await?;
    }
    Ok(())
}

pub async fn delete_temporary_by_path(
    conn: &DatabaseConnection,
    path: &str,
) -> Result<(), CoreError> {
    let models = song_unit::Entity::find()
        .filter(song_unit::Column::IsTemporary.eq(true))
        .filter(song_unit::Column::OriginalFilePath.eq(path))
        .all(conn)
        .await?;
    for m in models {
        delete_song_unit(conn, &m.id).await?;
    }
    Ok(())
}
