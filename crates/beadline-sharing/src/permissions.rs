//! Server-side permission enforcement.
//!
//! The sharing server is authoritative for guest actions: every
//! participant-originated message is gated against the device's permissions
//! before it is forwarded to the host or applied. Permissions come from the
//! host-pushed permission map (per-device overrides) with a fallback to the
//! room's default participant permissions. Denied messages are silently
//! dropped and logged — never forwarded.

use crate::protocol::{PlaybackActionType, QueueChangeAction, SharingMessage};
use crate::room::ParticipantPermissions;

/// Whether a guest message is allowed under the given permissions.
///
/// Messages that are read-only (catalog/queue requests) or server-generated
/// are always allowed; only state-mutating guest messages are gated.
pub fn is_action_allowed(permissions: &ParticipantPermissions, message: &SharingMessage) -> bool {
    match message {
        SharingMessage::QueueChange(qc) => match qc.action {
            QueueChangeAction::Add => permissions.can_add_to_queue,
            QueueChangeAction::Remove => permissions.can_remove_from_queue,
            QueueChangeAction::Reorder => permissions.can_rearrange_queue,
            QueueChangeAction::SwitchQueue => permissions.can_rearrange_queue,
            QueueChangeAction::Shuffle => permissions.can_shuffle_queue,
            QueueChangeAction::Clear | QueueChangeAction::Deduplicate => {
                permissions.can_remove_from_queue
            }
            QueueChangeAction::ToggleRemoveAfterPlay => permissions.can_use_remove_after_play,
        },
        SharingMessage::PlaybackAction(pa) => match pa.action {
            PlaybackActionType::Play | PlaybackActionType::Pause => {
                permissions.can_control_playback
            }
            PlaybackActionType::Seek => permissions.can_seek,
            PlaybackActionType::Next | PlaybackActionType::Previous => permissions.can_skip,
        },
        // Changing room settings is treated as a playback-control privilege.
        SharingMessage::SettingsChange(_) => permissions.can_control_playback,
        // Contributing a guest library is a separate grant (host policy).
        SharingMessage::ProviderCatalog(_) | SharingMessage::ProviderCatalogChunk(_) => {
            permissions.can_provide_library
        }
        // Everything else (handshake, requests, acks, unknown) is not gated.
        _ => true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::{PlaybackAction, QueueChange};

    fn queue_change(action: QueueChangeAction) -> SharingMessage {
        SharingMessage::QueueChange(QueueChange {
            queue_id: "default".into(),
            action,
            entries: vec![],
            timestamp: "2024-01-01T00:00:00Z".into(),
        })
    }

    fn playback_action(action: PlaybackActionType) -> SharingMessage {
        SharingMessage::PlaybackAction(PlaybackAction {
            action,
            position_ms: None,
            song_unit_id: None,
            queue_index: None,
        })
    }

    fn default_perms() -> ParticipantPermissions {
        ParticipantPermissions::default()
    }

    #[test]
    fn default_permissions_allow_everything() {
        let p = default_perms();
        for msg in [
            queue_change(QueueChangeAction::Add),
            queue_change(QueueChangeAction::Remove),
            queue_change(QueueChangeAction::Reorder),
            playback_action(PlaybackActionType::Play),
            playback_action(PlaybackActionType::Pause),
            playback_action(PlaybackActionType::Seek),
            playback_action(PlaybackActionType::Next),
            playback_action(PlaybackActionType::Previous),
        ] {
            assert!(is_action_allowed(&p, &msg), "default must allow {:?}", msg);
        }
    }

    #[test]
    fn add_denied_when_flag_off() {
        let mut p = default_perms();
        p.can_add_to_queue = false;
        assert!(!is_action_allowed(
            &p,
            &queue_change(QueueChangeAction::Add)
        ));
        // Other actions still allowed.
        assert!(is_action_allowed(
            &p,
            &queue_change(QueueChangeAction::Remove)
        ));
        assert!(is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Play)
        ));
    }

    #[test]
    fn remove_and_reorder_gate() {
        let mut p = default_perms();
        p.can_remove_from_queue = false;
        assert!(!is_action_allowed(
            &p,
            &queue_change(QueueChangeAction::Remove)
        ));

        let mut p = default_perms();
        p.can_rearrange_queue = false;
        assert!(!is_action_allowed(
            &p,
            &queue_change(QueueChangeAction::Reorder)
        ));
    }

    #[test]
    fn playback_gates() {
        let mut p = default_perms();
        p.can_control_playback = false;
        assert!(!is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Play)
        ));
        assert!(!is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Pause)
        ));

        let mut p = default_perms();
        p.can_seek = false;
        assert!(!is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Seek)
        ));

        let mut p = default_perms();
        p.can_skip = false;
        assert!(!is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Next)
        ));
        assert!(!is_action_allowed(
            &p,
            &playback_action(PlaybackActionType::Previous)
        ));
    }

    #[test]
    fn settings_change_requires_control() {
        let mut p = default_perms();
        p.can_control_playback = false;
        let settings = SharingMessage::SettingsChange(crate::protocol::SettingsChange {
            settings_json: serde_json::json!({}),
        });
        assert!(!is_action_allowed(&p, &settings));
        assert!(is_action_allowed(&default_perms(), &settings));
    }

    #[test]
    fn provider_catalog_requires_the_grant() {
        let payload = crate::room_content::ProviderPayload {
            device_id: "dev-1".into(),
            device_name: "Phone".into(),
            provider_url: "http://10.0.0.2:18522".into(),
            share_songs: true,
            share_playlists: false,
            songs: vec![],
            playlists: vec![],
            tags: vec![],
        };
        let msg = SharingMessage::ProviderCatalog(payload);

        let mut p = default_perms();
        p.can_provide_library = false;
        assert!(!is_action_allowed(&p, &msg));

        p.can_provide_library = true;
        assert!(is_action_allowed(&p, &msg));
    }

    #[test]
    fn provider_catalog_chunks_require_the_grant() {
        let chunk = crate::protocol::ProviderCatalogChunk {
            transfer_id: "t1".into(),
            index: 0,
            total: 1,
            provider_url: "http://10.0.0.2:18522".into(),
            share_songs: true,
            share_playlists: false,
            songs: vec![],
            playlists: vec![],
            tags: vec![],
        };
        let msg = SharingMessage::ProviderCatalogChunk(chunk);
        let mut p = default_perms();
        p.can_provide_library = false;
        assert!(!is_action_allowed(&p, &msg));
        p.can_provide_library = true;
        assert!(is_action_allowed(&p, &msg));
    }

    #[test]
    fn read_only_messages_never_gated() {
        let mut p = default_perms();
        p.can_add_to_queue = false;
        p.can_control_playback = false;
        p.can_seek = false;
        p.can_skip = false;
        for msg in [
            SharingMessage::RoomContentRequest(crate::protocol::RoomContentRequest {}),
            SharingMessage::QueueRequest(crate::protocol::QueueRequest {}),
            SharingMessage::HeartbeatAck(crate::protocol::HeartbeatAck {
                timestamp: String::new(),
            }),
            SharingMessage::Unknown,
        ] {
            assert!(is_action_allowed(&p, &msg));
        }
    }
}
