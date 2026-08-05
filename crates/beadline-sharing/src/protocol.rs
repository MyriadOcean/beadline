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
    #[serde(rename = "catalog_request")]
    CatalogRequest(CatalogRequest),
    #[serde(rename = "catalog_response")]
    CatalogResponse(CatalogResponse),
    #[serde(rename = "catalog_update")]
    CatalogUpdate(CatalogUpdate),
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
pub struct CatalogRequest {}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogResponse {
    #[serde(rename = "songUnits")]
    pub song_units: Vec<serde_json::Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogUpdate {
    #[serde(rename = "songUnits")]
    pub song_units: Vec<serde_json::Value>,
}

// ---------------------------------------------------------------------------
// Queue
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum QueueChangeAction {
    Add,
    Remove,
    Reorder,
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
        });
        let json = msg.to_json_string();
        let parsed = SharingMessage::from_json_str(&json).unwrap();
        match parsed {
            SharingMessage::HandshakeRequest(hr) => {
                assert_eq!(hr.version, "1.0");
                assert_eq!(hr.device_name, "Test Device");
                assert_eq!(hr.device_id, "abc-123");
            }
            _ => panic!("Wrong variant"),
        }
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
}
