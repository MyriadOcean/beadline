use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use std::path::Path;
use std::sync::OnceLock;
use tokio::sync::Mutex;

const SCHEMA_VERSION: &str = "0.2.0";

static DB: OnceLock<Mutex<Option<DatabaseConnection>>> = OnceLock::new();

fn db_slot() -> &'static Mutex<Option<DatabaseConnection>> {
    DB.get_or_init(|| Mutex::new(None))
}

pub(crate) async fn lock_db(
) -> Result<tokio::sync::MutexGuard<'static, Option<DatabaseConnection>>, String> {
    let guard = db_slot().lock().await;
    if guard.is_none() {
        return Err("database not initialized — call init_database() first".to_string());
    }
    Ok(guard)
}

pub async fn init_database(db_path: String) -> Result<(), String> {
    // Derive config directory from the database path.
    let parent = Path::new(&db_path).parent().unwrap_or(Path::new("."));
    let config_dir = parent.join("beadline");
    let tags_dir = config_dir.join("tags");
    let coll_dir = config_dir.join("collections");

    // Create directories.
    std::fs::create_dir_all(&tags_dir).map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&coll_dir).map_err(|e| e.to_string())?;

    // Set global directories for file stores.
    if beadline_tags::tag_store::set_tags_dir(tags_dir).is_err() {
        tracing::debug!("tag_store directory already set — skipping");
    }
    if beadline_tags::collection_store::set_collections_dir(coll_dir).is_err() {
        tracing::debug!("collection_store directory already set — skipping");
    }

    let conn = beadline_tags::database::open_database(&db_path)
        .await
        .map_err(|e| e.to_string())?;

    if read_schema_version(&conn).await.as_deref() != Ok(SCHEMA_VERSION) {
        drop_all_tables(&conn).await?;
    }

    beadline_tags::database::run_migrations(&conn)
        .await
        .map_err(|e| e.to_string())?;

    beadline_tags::database::ensure_built_in_tags(&conn)
        .await
        .map_err(|e| e.to_string())?;

    beadline_core::database::init_song_units_schema(&conn)
        .await
        .map_err(|e| e.to_string())?;

    // Sync tags and collections from file stores into the database cache.
    beadline_tags::database::sync_tags_from_files(&conn)
        .await
        .map_err(|e| e.to_string())?;
    beadline_tags::database::sync_collections_from_files(&conn)
        .await
        .map_err(|e| e.to_string())?;

    write_schema_version(&conn).await?;

    let mut guard = db_slot().lock().await;
    *guard = Some(conn);
    Ok(())
}

async fn read_schema_version(conn: &DatabaseConnection) -> Result<String, String> {
    conn.query_one_raw(Statement::from_string(
        DbBackend::Sqlite,
        "SELECT version FROM schema_info LIMIT 1".to_owned(),
    ))
    .await
    .map_err(|e| e.to_string())?
    .ok_or("schema_info not found".to_string())?
    .try_get::<String>("", "version")
    .map_err(|e| e.to_string())
}

async fn write_schema_version(conn: &DatabaseConnection) -> Result<(), String> {
    conn.execute_raw(Statement::from_string(
        DbBackend::Sqlite,
        "CREATE TABLE IF NOT EXISTS schema_info (version TEXT NOT NULL)".to_owned(),
    ))
    .await
    .map_err(|e| e.to_string())?;

    conn.execute_raw(Statement::from_string(
        DbBackend::Sqlite,
        "DELETE FROM schema_info".to_owned(),
    ))
    .await
    .map_err(|e| e.to_string())?;

    conn.execute_raw(Statement::from_string(
        DbBackend::Sqlite,
        format!(
            "INSERT INTO schema_info (version) VALUES ('{}')",
            SCHEMA_VERSION
        ),
    ))
    .await
    .map_err(|e| e.to_string())?;

    Ok(())
}

async fn drop_all_tables(conn: &DatabaseConnection) -> Result<(), String> {
    conn.execute_raw(Statement::from_string(
        DbBackend::Sqlite,
        "PRAGMA foreign_keys = OFF".to_owned(),
    ))
    .await
    .map_err(|e| e.to_string())?;

    for table in [
        "song_unit_tags",
        "tag_aliases",
        "collections",
        "song_units",
        "tags",
    ] {
        conn.execute_raw(Statement::from_string(
            DbBackend::Sqlite,
            format!("DROP TABLE IF EXISTS {}", table),
        ))
        .await
        .map_err(|e| e.to_string())?;
    }
    Ok(())
}

pub async fn close_database() -> Result<(), String> {
    let mut guard = db_slot().lock().await;
    if let Some(conn) = guard.take() {
        beadline_tags::database::close_database(conn)
            .await
            .map_err(|e| e.to_string())
    } else {
        Err("database not initialized".to_string())
    }
}
