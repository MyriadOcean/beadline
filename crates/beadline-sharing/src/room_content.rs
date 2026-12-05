//! Room content: the authoritative snapshot of what a room offers.
//!
//! A room's content is the host's catalog (songs + playlists + tags) plus any
//! provider catalogs contributed by guests that the host allowed and that the
//! guest consented to share. Building, merging, provenance stamping, and
//! revisioning live here so every layer consumes one model.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;

/// The effective content of a room.
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RoomContent {
    #[serde(default)]
    pub revision: u64,
    /// SongUnit JSON (host songs + provider songs; provider songs carry
    /// `libraryLocationId = "provider:<deviceId>"`).
    #[serde(default)]
    pub songs: Vec<serde_json::Value>,
    #[serde(default)]
    pub playlists: Vec<RoomPlaylist>,
    #[serde(default)]
    pub tags: Vec<RoomTag>,
    #[serde(default)]
    pub providers: Vec<ProviderInfo>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RoomPlaylist {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub is_queue: bool,
    #[serde(default)]
    pub is_locked: bool,
    #[serde(default)]
    pub items: Vec<RoomPlaylistItem>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub provider_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub provider_name: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RoomPlaylistItem {
    pub song_unit_id: String,
    #[serde(default)]
    pub order: i32,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RoomTag {
    pub id: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key: Option<String>,
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    #[serde(default)]
    pub alias_names: Vec<String>,
    #[serde(default)]
    pub include_children: bool,
    /// `builtIn` | `user` | `automatic`.
    pub tag_type: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ProviderInfo {
    pub device_id: String,
    pub device_name: String,
    pub server_url: String,
    #[serde(default)]
    pub share_songs: bool,
    #[serde(default)]
    pub share_playlists: bool,
}

/// The host's own shareable content (built from the local DB).
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct HostContent {
    #[serde(default)]
    pub songs: Vec<serde_json::Value>,
    #[serde(default)]
    pub playlists: Vec<RoomPlaylist>,
    #[serde(default)]
    pub tags: Vec<RoomTag>,
}

/// A guest's contributed catalog, as received by the server.
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ProviderPayload {
    pub device_id: String,
    pub device_name: String,
    pub provider_url: String,
    #[serde(default)]
    pub share_songs: bool,
    #[serde(default)]
    pub share_playlists: bool,
    #[serde(default)]
    pub songs: Vec<serde_json::Value>,
    #[serde(default)]
    pub playlists: Vec<RoomPlaylist>,
    #[serde(default)]
    pub tags: Vec<RoomTag>,
}

fn prefix_tag_id(device_id: &str, id: &str) -> String {
    format!("provider:{device_id}:{id}")
}

fn prefix_song_tag_ids(song: &mut serde_json::Value, device_id: &str) {
    let Some(obj) = song.as_object_mut() else {
        return;
    };
    let Some(ids) = obj.get_mut("tagIds").and_then(|v| v.as_array_mut()) else {
        return;
    };
    for id in ids.iter_mut() {
        if let Some(s) = id.as_str() {
            *id = serde_json::Value::String(prefix_tag_id(device_id, s));
        }
    }
}

/// Merge the host content with every provider payload into the effective room
/// content for `revision`.
///
/// Provider songs are stamped with `libraryLocationId = "provider:<id>"` so
/// every consumer can attribute (and later evict) them. Provider tag ids and
/// the songs' `tagIds` are namespaced to avoid collisions with host tags.
pub fn build_content(
    host: &HostContent,
    providers: &HashMap<String, ProviderPayload>,
    revision: u64,
) -> RoomContent {
    let mut content = RoomContent {
        revision,
        songs: host.songs.clone(),
        playlists: host.playlists.clone(),
        tags: host.tags.clone(),
        providers: Vec::new(),
    };

    let mut provider_ids: Vec<&String> = providers.keys().collect();
    provider_ids.sort();

    for device_id in provider_ids {
        let Some(provider) = providers.get(device_id) else {
            continue;
        };
        if provider.songs.is_empty() && provider.playlists.is_empty() {
            continue;
        }

        content.providers.push(ProviderInfo {
            device_id: device_id.clone(),
            device_name: provider.device_name.clone(),
            server_url: provider.provider_url.clone(),
            share_songs: provider.share_songs,
            share_playlists: provider.share_playlists,
        });

        for tag in &provider.tags {
            let mut tag = tag.clone();
            tag.id = prefix_tag_id(device_id, &tag.id);
            if let Some(parent) = &tag.parent_id {
                tag.parent_id = Some(prefix_tag_id(device_id, parent));
            }
            content.tags.push(tag);
        }

        for song in &provider.songs {
            let mut song = song.clone();
            if let Some(obj) = song.as_object_mut() {
                obj.insert(
                    "libraryLocationId".to_string(),
                    serde_json::Value::String(format!("provider:{device_id}")),
                );
            }
            prefix_song_tag_ids(&mut song, device_id);
            content.songs.push(song);
        }

        for playlist in &provider.playlists {
            let mut playlist = playlist.clone();
            playlist.provider_id = Some(device_id.clone());
            playlist.provider_name = Some(provider.device_name.clone());
            content.playlists.push(playlist);
        }
    }

    content
}

// ---------------------------------------------------------------------------
// Revision notifications
// ---------------------------------------------------------------------------

fn revision_sender() -> &'static broadcast::Sender<u64> {
    static SENDER: OnceLock<broadcast::Sender<u64>> = OnceLock::new();
    SENDER.get_or_init(|| broadcast::channel(64).0)
}

/// Subscribe to room-content revisions (host server rebuilds + guest client
/// updates both publish here).
pub fn subscribe_revisions() -> broadcast::Receiver<u64> {
    revision_sender().subscribe()
}

pub fn publish_revision(revision: u64) {
    let _ = revision_sender().send(revision);
}

/// Guest-side cache of the content received from the host.
static CLIENT_CONTENT: OnceLock<Mutex<Option<RoomContent>>> = OnceLock::new();

pub fn set_client_content(content: RoomContent) {
    let revision = content.revision;
    let slot = CLIENT_CONTENT.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        *guard = Some(content);
    }
    publish_revision(revision);
}

pub fn client_content() -> Option<RoomContent> {
    CLIENT_CONTENT
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.clone())
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn host() -> HostContent {
        HostContent {
            songs: vec![json!({"id": "h1", "tagIds": ["t1"]})],
            playlists: vec![RoomPlaylist {
                id: "p1".into(),
                name: "Host List".into(),
                items: vec![RoomPlaylistItem {
                    song_unit_id: "h1".into(),
                    order: 0,
                }],
                ..Default::default()
            }],
            tags: vec![RoomTag {
                id: "t1".into(),
                name: "host-tag".into(),
                tag_type: "user".into(),
                ..Default::default()
            }],
        }
    }

    fn provider() -> ProviderPayload {
        ProviderPayload {
            device_id: "dev-1".into(),
            device_name: "Phone".into(),
            provider_url: "http://10.0.0.2:18522".into(),
            share_songs: true,
            share_playlists: true,
            songs: vec![json!({"id": "g1", "tagIds": ["gt1"]})],
            playlists: vec![RoomPlaylist {
                id: "gp1".into(),
                name: "Guest List".into(),
                items: vec![RoomPlaylistItem {
                    song_unit_id: "g1".into(),
                    order: 0,
                }],
                ..Default::default()
            }],
            tags: vec![RoomTag {
                id: "gt1".into(),
                name: "guest-tag".into(),
                tag_type: "user".into(),
                ..Default::default()
            }],
        }
    }

    #[test]
    fn host_only_content_is_unchanged() {
        let content = build_content(&host(), &HashMap::new(), 3);
        assert_eq!(content.revision, 3);
        assert_eq!(content.songs.len(), 1);
        assert_eq!(content.playlists.len(), 1);
        assert!(content.providers.is_empty());
    }

    #[test]
    fn provider_songs_are_stamped_and_tags_namespaced() {
        let mut providers = HashMap::new();
        providers.insert("dev-1".into(), provider());
        let content = build_content(&host(), &providers, 4);

        assert_eq!(content.songs.len(), 2);
        let guest_song = content
            .songs
            .iter()
            .find(|s| s["id"] == "g1")
            .expect("guest song");
        assert_eq!(guest_song["libraryLocationId"], "provider:dev-1");
        assert_eq!(guest_song["tagIds"][0], "provider:dev-1:gt1");

        assert_eq!(content.providers.len(), 1);
        assert_eq!(content.providers[0].device_id, "dev-1");
        assert_eq!(content.providers[0].server_url, "http://10.0.0.2:18522");

        let guest_playlist = content
            .playlists
            .iter()
            .find(|p| p.id == "gp1")
            .expect("guest playlist");
        assert_eq!(guest_playlist.provider_id.as_deref(), Some("dev-1"));
        assert_eq!(guest_playlist.provider_name.as_deref(), Some("Phone"));

        let guest_tag = content.tags.iter().find(|t| t.id == "provider:dev-1:gt1");
        assert!(guest_tag.is_some(), "provider tag must be namespaced");
    }

    #[test]
    fn empty_provider_is_skipped() {
        let mut providers = HashMap::new();
        let mut empty = provider();
        empty.songs.clear();
        empty.playlists.clear();
        providers.insert("dev-1".into(), empty);
        let content = build_content(&host(), &providers, 5);
        assert!(content.providers.is_empty());
        assert_eq!(content.songs.len(), 1);
    }

    #[test]
    fn revision_is_notification_only() {
        let content = build_content(&host(), &HashMap::new(), 9);
        assert_eq!(content.revision, 9);
    }
}
