use serde::{Deserialize, Serialize};

/// All sharing protocol message types.
///
/// Messages are serialized as JSON with a `type` field discriminator.
/// This mirrors the Dart `SharingMessage` sealed class.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type")]
pub enum SharingMessage {
    #[serde(rename = "handshake_request")]
    HandshakeRequest(HandshakeRequest),
    #[serde(rename = "handshake_ack")]
    HandshakeAck(HandshakeAck),
    #[serde(rename = "connection_denied")]
    ConnectionDenied(ConnectionDenied),
    #[serde(rename = "room_content_request")]
    RoomContentRequest(RoomContentRequest),
    #[serde(rename = "queue_request")]
    QueueRequest(QueueRequest),
    #[serde(rename = "playback_request")]
    PlaybackRequest(PlaybackRequest),
    /// Authoritative room content snapshot (host → guests).
    #[serde(rename = "room_content")]
    RoomContent(crate::room_content::RoomContent),
    /// A guest's contributed catalog (guest → host, merged server-side).
    #[serde(rename = "provider_catalog")]
    ProviderCatalog(crate::room_content::ProviderPayload),
    /// One slice of a large provider catalog; the server reassembles these
    /// before merging. Chunks after the first carry only songs; the last
    /// chunk also carries playlists and tags.
    #[serde(rename = "provider_catalog_chunk")]
    ProviderCatalogChunk(ProviderCatalogChunk),
    #[serde(rename = "queue_change")]
    QueueChange(QueueChange),
    #[serde(rename = "queue_sync")]
    QueueSync(QueueSync),
    #[serde(rename = "playback_sync")]
    PlaybackSync(PlaybackSync),
    #[serde(rename = "playback_action")]
    PlaybackAction(PlaybackAction),
    #[serde(rename = "heartbeat")]
    Heartbeat(Heartbeat),
    #[serde(rename = "heartbeat_ack")]
    HeartbeatAck(HeartbeatAck),
    #[serde(rename = "session_mode_change")]
    SessionModeChange(SessionModeChange),
    #[serde(rename = "room_settings")]
    RoomSettingsBroadcast(RoomSettingsBroadcast),
    #[serde(rename = "settings_change")]
    SettingsChange(SettingsChange),
    #[serde(rename = "permissions_update")]
    PermissionsUpdate(PermissionsUpdate),
    #[serde(rename = "playback_routing_update")]
    PlaybackRoutingUpdate(PlaybackRoutingUpdate),
    #[serde(rename = "cast_status_sync")]
    CastStatusSync(CastStatusSync),
    #[serde(rename = "participant_joined")]
    ParticipantJoined(ParticipantJoined),
    #[serde(rename = "participant_left")]
    ParticipantLeft(ParticipantLeft),
    #[serde(rename = "participant_list")]
    ParticipantList(ParticipantList),
    /// Unknown message type — preserved as raw JSON for forward compatibility.
    #[serde(other)]
    Unknown,
}

// ---------------------------------------------------------------------------
// Handshake
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HandshakeRequest {
    pub version: String,
    #[serde(rename = "deviceName")]
    pub device_name: String,
    #[serde(rename = "deviceId")]
    pub device_id: String,
    /// Room access code (plaintext, sent once over the local WebSocket).
    /// Treated as a credential: the server only ever stores/compares the
    /// salted hash, and never logs or broadcasts the code.
    #[serde(default)]
    pub access_code: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HandshakeAck {
    #[serde(rename = "sessionToken")]
    pub session_token: String,
    pub version: String,
    #[serde(default, rename = "hostName")]
    pub host_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConnectionDenied {
    pub reason: String,
}

// ---------------------------------------------------------------------------
// Catalog
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RoomContentRequest {}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderCatalogChunk {
    /// Identifies one multi-message transfer for this device.
    pub transfer_id: String,
    pub index: u32,
    pub total: u32,
    pub provider_url: String,
    #[serde(default)]
    pub share_songs: bool,
    #[serde(default)]
    pub share_playlists: bool,
    #[serde(default)]
    pub songs: Vec<serde_json::Value>,
    #[serde(default)]
    pub playlists: Vec<crate::room_content::RoomPlaylist>,
    #[serde(default)]
    pub tags: Vec<crate::room_content::RoomTag>,
}

/// Guest asks the server for the current queue snapshot (after the join
/// snapshot, e.g. after a reconnect or when the guest activates the queue).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QueueRequest {}

/// Guest asks the server for the current playback snapshot. The server
/// answers from its stored state — or with an explicit empty sync when the
/// host has never pushed playback (fresh idle host), so guests never wait
/// for the first host mutation to learn "nothing is playing".
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackRequest {}

// ---------------------------------------------------------------------------
// Queue
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum QueueChangeAction {
    Add,
    Remove,
    Reorder,
    /// Switch the shared/active queue (host-owned; forwarded, not applied
    /// server-side).
    SwitchQueue,
    /// Shuffle the active queue (host-owned; forwarded).
    Shuffle,
    /// Clear the active queue (host-owned; forwarded).
    Clear,
    /// Deduplicate the active queue (host-owned; forwarded).
    Deduplicate,
    /// Toggle remove-after-play on the active queue (host-owned; forwarded).
    ToggleRemoveAfterPlay,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QueueChange {
    #[serde(rename = "queueId")]
    pub queue_id: String,
    pub action: QueueChangeAction,
    pub entries: Vec<serde_json::Value>,
    pub timestamp: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QueueSync {
    #[serde(rename = "queueId")]
    pub queue_id: String,
    pub entries: Vec<serde_json::Value>,
    /// Optional list of the host's queues `[{id, name, itemCount, isActive}]`
    /// carried with the snapshot so guests can list/switch queues.
    #[serde(default, rename = "queueList", skip_serializing_if = "Option::is_none")]
    pub queue_list: Option<Vec<serde_json::Value>>,
    /// Host's remove-after-play setting for the active queue, so guests
    /// mirror the toggle (not just the entries).
    #[serde(
        default,
        rename = "removeAfterPlay",
        skip_serializing_if = "Option::is_none"
    )]
    pub remove_after_play: Option<bool>,
}

// ---------------------------------------------------------------------------
// Playback
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PlaybackActionType {
    Play,
    Pause,
    Seek,
    Next,
    Previous,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackSync {
    #[serde(rename = "songUnitId")]
    pub song_unit_id: String,
    #[serde(rename = "positionMs")]
    pub position_ms: i64,
    #[serde(rename = "durationMs")]
    pub duration_ms: i64,
    #[serde(rename = "isPlaying")]
    pub is_playing: bool,
    #[serde(rename = "queueIndex")]
    pub queue_index: i32,
    pub timestamp: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackAction {
    pub action: PlaybackActionType,
    #[serde(rename = "positionMs", skip_serializing_if = "Option::is_none")]
    pub position_ms: Option<i64>,
    #[serde(rename = "songUnitId", skip_serializing_if = "Option::is_none")]
    pub song_unit_id: Option<String>,
    #[serde(rename = "queueIndex", skip_serializing_if = "Option::is_none")]
    pub queue_index: Option<i32>,
}

// ---------------------------------------------------------------------------
// Heartbeat
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Heartbeat {
    #[serde(default)]
    pub timestamp: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HeartbeatAck {
    #[serde(default)]
    pub timestamp: String,
}

// ---------------------------------------------------------------------------
// Session
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SessionMode {
    Normal,
    ListenTogether,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionModeChange {
    pub mode: SessionMode,
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RoomSettingsBroadcast {
    #[serde(rename = "settings")]
    pub settings_json: serde_json::Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SettingsChange {
    #[serde(rename = "settings")]
    pub settings_json: serde_json::Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PermissionsUpdate {
    pub device_id: String,
    #[serde(rename = "permissions")]
    pub permissions_json: serde_json::Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackRoutingUpdate {
    #[serde(rename = "routing")]
    pub routing_json: serde_json::Value,
}

// ---------------------------------------------------------------------------
// Cast
// ---------------------------------------------------------------------------

/// Broadcast from host to guests mirroring the host's cast session
/// (`beadline-cast`'s `CastStatusSnapshot`), so a guest's UI can show
/// "host is casting" with the same phase/position the host sees. `phase` and
/// `player_state` carry the `CastPhase` / `CastPlayerState` variant names
/// (camelCase, e.g. `"playing"`, `"buffering"`, `"IDLE"`).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CastStatusSync {
    /// Whether the host currently has an active cast session.
    pub active: bool,
    /// Friendly name of the cast device (None while idle).
    #[serde(rename = "deviceName", skip_serializing_if = "Option::is_none")]
    pub device_name: Option<String>,
    /// `CastPhase` variant name (camelCase).
    pub phase: String,
    /// `CastPlayerState` variant name (SCREAMING_SNAKE_CASE), None when idle.
    #[serde(rename = "playerState", skip_serializing_if = "Option::is_none")]
    pub player_state: Option<String>,
    #[serde(rename = "positionMs")]
    pub position_ms: i64,
    #[serde(rename = "durationMs")]
    pub duration_ms: i64,
    #[serde(rename = "isPlaying")]
    pub is_playing: bool,
    /// Server timestamp (ISO 8601).
    pub timestamp: String,
}

// ---------------------------------------------------------------------------
// Participants
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParticipantJoined {
    #[serde(rename = "deviceId")]
    pub device_id: String,
    #[serde(rename = "deviceName")]
    pub device_name: String,
    #[serde(default)]
    pub role: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParticipantLeft {
    #[serde(rename = "deviceId")]
    pub device_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParticipantList {
    pub participants: Vec<serde_json::Value>,
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

impl SharingMessage {
    /// Parse a JSON string into a SharingMessage. Returns None on parse error.
    pub fn from_json_str(s: &str) -> Option<Self> {
        serde_json::from_str(s).ok()
    }

    /// Serialize to JSON string.
    pub fn to_json_string(&self) -> String {
        serde_json::to_string(self).unwrap_or_default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_handshake_roundtrip() {
        let msg = SharingMessage::HandshakeRequest(HandshakeRequest {
            version: "1.0".into(),
            device_name: "Test Device".into(),
            device_id: "abc-123".into(),
            access_code: Some("secret".into()),
        });
        let json = msg.to_json_string();
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::HandshakeRequest(hr) => {
                assert_eq!(hr.version, "1.0");
                assert_eq!(hr.device_name, "Test Device");
                assert_eq!(hr.device_id, "abc-123");
                assert_eq!(hr.access_code.as_deref(), Some("secret"));
            }
            _ => panic!("Wrong variant"),
        }

        // Old clients without an access code still parse (serde default).
        let legacy =
            r#"{"type":"handshake_request","version":"1.0","deviceName":"Old","deviceId":"x"}"#;
        let parsed = SharingMessage::from_json_str(legacy).unwrap();
        match parsed {
            SharingMessage::HandshakeRequest(hr) => assert!(hr.access_code.is_none()),
            _ => panic!("Wrong variant"),
        }
    }

    #[test]
    fn test_queue_request_roundtrip() {
        let msg = SharingMessage::QueueRequest(QueueRequest {});
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"queue_request""#));
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        assert!(matches!(parsed, SharingMessage::QueueRequest(_)));
    }

    #[test]
    fn test_playback_action_roundtrip() {
        let msg = SharingMessage::PlaybackAction(PlaybackAction {
            action: PlaybackActionType::Play,
            position_ms: None,
            song_unit_id: Some("song-123".into()),
            queue_index: None,
        });
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"playback_action""#));
        assert!(json.contains(r#""songUnitId":"song-123""#));

        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::PlaybackAction(pa) => {
                assert_eq!(pa.action, PlaybackActionType::Play);
                assert_eq!(pa.song_unit_id.as_deref(), Some("song-123"));
                assert!(pa.position_ms.is_none());
            }
            _ => panic!("Wrong variant"),
        }
    }

    #[test]
    fn test_room_content_roundtrip() {
        let content = crate::room_content::RoomContent {
            revision: 7,
            songs: vec![serde_json::json!({"id": "s1", "tagIds": ["t1"]})],
            playlists: vec![crate::room_content::RoomPlaylist {
                id: "p1".into(),
                name: "List".into(),
                items: vec![crate::room_content::RoomPlaylistItem {
                    song_unit_id: "s1".into(),
                    order: 0,
                }],
                ..Default::default()
            }],
            tags: vec![crate::room_content::RoomTag {
                id: "t1".into(),
                name: "tag".into(),
                tag_type: "user".into(),
                ..Default::default()
            }],
            providers: vec![],
        };
        let msg = SharingMessage::RoomContent(content.clone());
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"room_content""#));
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::RoomContent(back) => assert_eq!(back, content),
            other => panic!("wrong variant: {other:?}"),
        }
    }

    #[test]
    fn test_provider_catalog_roundtrip() {
        let payload = crate::room_content::ProviderPayload {
            device_id: "dev-1".into(),
            device_name: "Phone".into(),
            provider_url: "http://10.0.0.2:18522".into(),
            share_songs: true,
            share_playlists: true,
            songs: vec![serde_json::json!({"id": "s1"})],
            playlists: vec![],
            tags: vec![],
        };
        let msg = SharingMessage::ProviderCatalog(payload.clone());
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"provider_catalog""#));
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::ProviderCatalog(back) => assert_eq!(back, payload),
            other => panic!("wrong variant: {other:?}"),
        }
    }

    #[test]
    fn test_unknown_type_returns_unknown() {
        let json = r#"{"type":"future_message","data":"something"}"#;
        let parsed = SharingMessage::from_json_str(json);
        assert!(matches!(parsed, Some(SharingMessage::Unknown)));
    }

    #[test]
    fn test_queue_change_roundtrip() {
        let msg = SharingMessage::QueueChange(QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Add,
            entries: vec![serde_json::json!({"songUnitId": "su-1"})],
            timestamp: "2024-01-01T00:00:00Z".into(),
        });
        let json = msg.to_json_string();
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::QueueChange(qc) => {
                assert_eq!(qc.action, QueueChangeAction::Add);
                assert_eq!(qc.entries.len(), 1);
            }
            _ => panic!("Wrong variant"),
        }
    }

    #[test]
    fn test_queue_change_host_owned_actions_camel_case() {
        // Host-owned actions serialize as camelCase so Dart's enum `.name`
        // matches the wire without a translation layer.
        for (action, expected) in [
            (QueueChangeAction::SwitchQueue, "switchQueue"),
            (QueueChangeAction::Shuffle, "shuffle"),
            (QueueChangeAction::Clear, "clear"),
            (QueueChangeAction::Deduplicate, "deduplicate"),
            (
                QueueChangeAction::ToggleRemoveAfterPlay,
                "toggleRemoveAfterPlay",
            ),
        ] {
            let msg = SharingMessage::QueueChange(QueueChange {
                queue_id: "q-1".into(),
                action: action.clone(),
                entries: vec![],
                timestamp: "2024-01-01T00:00:00Z".into(),
            });
            let json = msg.to_json_string();
            assert!(
                json.contains(format!(r#""action":"{expected}""#).as_str()),
                "expected {expected} in {json}"
            );
            let parsed = SharingMessage::from_json_str(&json).unwrap();
            match parsed {
                SharingMessage::QueueChange(qc) => assert_eq!(qc.action, action),
                _ => panic!("Wrong variant"),
            }
        }
    }

    #[test]
    fn test_queue_sync_with_queue_list_roundtrip() {
        let msg = SharingMessage::QueueSync(QueueSync {
            queue_id: "q-1".into(),
            entries: vec![serde_json::json!({"songUnitId": "su-1"})],
            queue_list: Some(vec![serde_json::json!({
                "id": "q-1",
                "name": "My Queue",
                "itemCount": 3,
                "isActive": true,
            })]),
            remove_after_play: Some(true),
        });
        let json = msg.to_json_string();
        assert!(json.contains(r#""queueList":"#));
        assert!(json.contains(r#""removeAfterPlay":true"#));

        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::QueueSync(sync) => {
                assert_eq!(sync.queue_id, "q-1");
                let list = sync.queue_list.expect("queue list present");
                assert_eq!(list[0]["name"], "My Queue");
                assert_eq!(list[0]["itemCount"], 3);
                assert_eq!(sync.remove_after_play, Some(true));
            }
            _ => panic!("Wrong variant"),
        }

        // Absent queue_list deserializes as None (backward compatible).
        let bare =
            SharingMessage::from_json_str(r#"{"type":"queue_sync","queueId":"q-1","entries":[]}"#)
                .unwrap();
        match bare {
            SharingMessage::QueueSync(sync) => assert!(sync.queue_list.is_none()),
            _ => panic!("Wrong variant"),
        }
    }

    #[test]
    fn test_queue_sync_omits_absent_optional_fields() {
        let msg = SharingMessage::QueueSync(QueueSync {
            queue_id: "q-1".into(),
            entries: vec![],
            queue_list: None,
            remove_after_play: None,
        });
        let json = msg.to_json_string();
        assert!(
            !json.contains("queueList"),
            "absent queueList must be omitted: {json}"
        );
        assert!(
            !json.contains("removeAfterPlay"),
            "absent removeAfterPlay must be omitted: {json}"
        );

        // The bare shape still parses (old peers omit the fields too).
        assert!(SharingMessage::from_json_str(&json).is_some());
    }

    #[test]
    fn test_playback_sync_roundtrip_camel_case() {
        let msg = SharingMessage::PlaybackSync(PlaybackSync {
            song_unit_id: "su-1".into(),
            position_ms: 42_000,
            duration_ms: 180_000,
            is_playing: true,
            queue_index: 3,
            timestamp: "2026-01-01T00:00:00Z".into(),
        });
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"playback_sync""#));
        assert!(json.contains(r#""songUnitId":"su-1""#));
        assert!(json.contains(r#""positionMs":42000"#));
        assert!(json.contains(r#""durationMs":180000"#));
        assert!(json.contains(r#""isPlaying":true"#));
        assert!(json.contains(r#""queueIndex":3"#));

        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::PlaybackSync(sync) => {
                assert_eq!(sync.song_unit_id, "su-1");
                assert_eq!(sync.position_ms, 42_000);
                assert_eq!(sync.duration_ms, 180_000);
                assert!(sync.is_playing);
                assert_eq!(sync.queue_index, 3);
            }
            _ => panic!("Wrong variant"),
        }
    }

    #[test]
    fn test_cast_status_sync_roundtrip() {
        let msg = SharingMessage::CastStatusSync(CastStatusSync {
            active: true,
            device_name: Some("Living Room".into()),
            phase: "buffering".into(),
            player_state: Some("BUFFERING".into()),
            position_ms: 12_345,
            duration_ms: 240_000,
            is_playing: false,
            timestamp: "2024-01-01T00:00:00Z".into(),
        });
        let json = msg.to_json_string();
        assert!(json.contains(r#""type":"cast_status_sync""#));
        assert!(json.contains(r#""deviceName":"Living Room""#));

        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::CastStatusSync(cast) => {
                assert!(cast.active);
                assert_eq!(cast.phase, "buffering");
                assert_eq!(cast.player_state.as_deref(), Some("BUFFERING"));
                assert_eq!(cast.position_ms, 12_345);
            }
            _ => panic!("Wrong variant"),
        }

        // Idle broadcasts omit the optional fields.
        let idle = SharingMessage::CastStatusSync(CastStatusSync {
            active: false,
            device_name: None,
            phase: "idle".into(),
            player_state: None,
            position_ms: 0,
            duration_ms: 0,
            is_playing: false,
            timestamp: "2024-01-01T00:00:00Z".into(),
        });
        let parsed = SharingMessage::from_json_str(&idle.to_json_string()).unwrap();
        match parsed {
            SharingMessage::CastStatusSync(cast) => {
                assert!(!cast.active);
                assert!(cast.device_name.is_none());
            }
            _ => panic!("Wrong variant"),
        }
    }
}
