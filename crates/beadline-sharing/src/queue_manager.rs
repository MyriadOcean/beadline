use serde::{Deserialize, Serialize};

use crate::protocol::{QueueChange, QueueChangeAction};

/// An entry in a shared queue with attribution tracking.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SharedQueueEntry {
    pub id: String,
    pub song_unit_id: String,
    pub added_by_user_id: String,
    pub added_by_device_name: String,
    pub added_at: String,
    pub order: i32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub origin_server_url: Option<String>,
}

/// Immutable snapshot of the shared queue state.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SharedQueueState {
    pub entries: Vec<SharedQueueEntry>,
    pub last_timestamp: String,
}

impl Default for SharedQueueState {
    fn default() -> Self {
        Self {
            entries: Vec::new(),
            last_timestamp: String::new(),
        }
    }
}

/// Manages the shared queue state with real-time collaboration support.
///
/// - Add, remove, and reorder entries.
/// - Apply remote changes broadcast from the server.
/// - Resolve conflicts using last-write-wins with server-assigned timestamps.
pub struct SharedQueueManager {
    state: SharedQueueState,
    device_name: String,
}

impl SharedQueueManager {
    pub fn new(device_name: String) -> Self {
        Self {
            state: SharedQueueState::default(),
            device_name,
        }
    }

    pub fn state(&self) -> &SharedQueueState {
        &self.state
    }

    pub fn take_state(&mut self) -> SharedQueueState {
        std::mem::take(&mut self.state)
    }

    /// Clear all entries.
    pub fn clear(&mut self) {
        self.state = SharedQueueState::default();
    }

    /// Add an entry from JSON (used for QueueSync).
    pub fn add_entry_from_json(&mut self, json: &serde_json::Value) {
        let entry = Self::entry_from_json(json, self.state.entries.len() as i32);
        self.state.entries.push(entry);
    }

    /// Add a song unit to the shared queue with attribution.
    pub fn add_to_queue(&mut self, song_unit_id: String, added_by_user_id: String, id: String) {
        let next_order = self
            .state
            .entries
            .iter()
            .map(|e| e.order)
            .max()
            .unwrap_or(-1)
            + 1;

        let entry = SharedQueueEntry {
            id,
            song_unit_id,
            added_by_user_id,
            added_by_device_name: self.device_name.clone(),
            added_at: chrono::Utc::now().to_rfc3339(),
            order: next_order,
            origin_server_url: None,
        };

        self.state.entries.push(entry);
    }

    /// Remove an entry by its ID.
    pub fn remove_from_queue(&mut self, entry_id: &str) {
        self.state.entries.retain(|e| e.id != entry_id);
    }

    /// Reorder entries to match the given ID order.
    pub fn reorder(&mut self, entry_ids: &[String]) {
        let entry_map: std::collections::HashMap<&str, &SharedQueueEntry> = self
            .state
            .entries
            .iter()
            .map(|e| (e.id.as_str(), e))
            .collect();

        let mut reordered = Vec::new();
        for (i, id) in entry_ids.iter().enumerate() {
            if let Some(entry) = entry_map.get(id.as_str()) {
                let mut updated = (*entry).clone();
                updated.order = i as i32;
                reordered.push(updated);
            }
        }

        self.state.entries = reordered;
    }

    /// Apply a remote queue change broadcast from the server.
    ///
    /// Uses last-write-wins: ignore changes with timestamps older than the last applied change.
    pub fn apply_remote_change(&mut self, change: &QueueChange) {
        // Last-write-wins
        if !self.state.last_timestamp.is_empty() && change.timestamp < self.state.last_timestamp {
            return;
        }

        match change.action {
            QueueChangeAction::Add => self.apply_add(change),
            QueueChangeAction::Remove => self.apply_remove(change),
            QueueChangeAction::Reorder => self.apply_reorder(change),
            // Host-owned operations (switch/shuffle/clear/deduplicate/
            // remove-after-play): the server only forwards these to the host,
            // which applies them and pushes the resulting queue snapshot.
            // Nothing to apply here.
            QueueChangeAction::SwitchQueue
            | QueueChangeAction::Shuffle
            | QueueChangeAction::Clear
            | QueueChangeAction::Deduplicate
            | QueueChangeAction::ToggleRemoveAfterPlay => {}
        }
    }

    fn apply_add(&mut self, change: &QueueChange) {
        let base_order = self.state.entries.len() as i32;
        let mut incoming: std::collections::HashMap<String, SharedQueueEntry> =
            std::collections::HashMap::new();
        let mut new_ids: Vec<String> = Vec::new();

        for (i, entry_json) in change.entries.iter().enumerate() {
            let entry = Self::entry_from_json(entry_json, base_order + i as i32);
            if !incoming.contains_key(&entry.id) {
                new_ids.push(entry.id.clone());
            }
            incoming.insert(entry.id.clone(), entry);
        }

        // Re-applying an add that is already present replaces the entry with
        // the same ID instead of duplicating it. The WS layer is reliable,
        // but redundant snapshots are deliberate here (join replay, retry
        // after a reconnect, repeated truth pushes); applying one twice must
        // leave the queue identical.
        let mut merged = Vec::new();
        let mut applied = std::collections::HashSet::new();
        for existing in std::mem::take(&mut self.state.entries) {
            if let Some(replacement) = incoming.get(&existing.id) {
                if applied.insert(existing.id.clone()) {
                    merged.push(replacement.clone());
                }
            } else {
                merged.push(existing);
            }
        }
        for id in new_ids {
            if let Some(entry) = incoming.get(&id) {
                if applied.insert(id.clone()) {
                    merged.push(entry.clone());
                }
            }
        }

        self.state.entries = merged;
        self.state.last_timestamp = change.timestamp.clone();
    }

    fn apply_remove(&mut self, change: &QueueChange) {
        let ids_to_remove: std::collections::HashSet<String> = change
            .entries
            .iter()
            .filter_map(|e| e.get("id").and_then(|v| v.as_str()).map(String::from))
            .collect();

        self.state
            .entries
            .retain(|e| !ids_to_remove.contains(&e.id));
        self.state.last_timestamp = change.timestamp.clone();
    }

    fn apply_reorder(&mut self, change: &QueueChange) {
        let entry_map: std::collections::HashMap<&str, &SharedQueueEntry> = self
            .state
            .entries
            .iter()
            .map(|e| (e.id.as_str(), e))
            .collect();

        let mut reordered = Vec::new();
        let mut seen = std::collections::HashSet::new();
        for (i, entry_json) in change.entries.iter().enumerate() {
            if let Some(id) = entry_json.get("id").and_then(|v| v.as_str()) {
                if seen.insert(id) {
                    if let Some(entry) = entry_map.get(id) {
                        let mut updated = (*entry).clone();
                        updated.order = i as i32;
                        reordered.push(updated);
                    }
                }
            }
        }

        self.state.entries = reordered;
        self.state.last_timestamp = change.timestamp.clone();
    }

    fn entry_from_json(json: &serde_json::Value, fallback_order: i32) -> SharedQueueEntry {
        SharedQueueEntry {
            id: json
                .get("id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            song_unit_id: json
                .get("songUnitId")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            added_by_user_id: json
                .get("addedByUserId")
                .and_then(|v| v.as_str())
                .unwrap_or("host")
                .to_string(),
            added_by_device_name: json
                .get("addedByDeviceName")
                .and_then(|v| v.as_str())
                .unwrap_or("Host")
                .to_string(),
            added_at: json
                .get("addedAt")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string(),
            order: json
                .get("order")
                .and_then(|v| v.as_i64())
                .unwrap_or(fallback_order as i64) as i32,
            origin_server_url: json
                .get("originServerUrl")
                .and_then(|v| v.as_str())
                .map(String::from),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_add_and_remove() {
        let mut mgr = SharedQueueManager::new("Test".into());
        mgr.add_to_queue("song-1".into(), "user-1".into(), "entry-1".into());
        mgr.add_to_queue("song-2".into(), "user-1".into(), "entry-2".into());
        assert_eq!(mgr.state().entries.len(), 2);

        mgr.remove_from_queue("entry-1");
        assert_eq!(mgr.state().entries.len(), 1);
        assert_eq!(mgr.state().entries[0].song_unit_id, "song-2");
    }

    #[test]
    fn test_reorder() {
        let mut mgr = SharedQueueManager::new("Test".into());
        mgr.add_to_queue("song-1".into(), "user-1".into(), "e1".into());
        mgr.add_to_queue("song-2".into(), "user-1".into(), "e2".into());
        mgr.add_to_queue("song-3".into(), "user-1".into(), "e3".into());

        mgr.reorder(&["e3".into(), "e1".into(), "e2".into()]);
        assert_eq!(mgr.state().entries[0].song_unit_id, "song-3");
        assert_eq!(mgr.state().entries[1].song_unit_id, "song-1");
        assert_eq!(mgr.state().entries[2].song_unit_id, "song-2");
    }

    #[test]
    fn test_last_write_wins() {
        let mut mgr = SharedQueueManager::new("Test".into());

        let change_old = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Add,
            entries: vec![serde_json::json!({"id": "old", "songUnitId": "s1"})],
            timestamp: "2024-01-01T00:00:00Z".into(),
        };
        mgr.apply_remote_change(&change_old);
        assert_eq!(mgr.state().entries.len(), 1);

        // Set a newer timestamp
        mgr.state.last_timestamp = "2024-06-01T00:00:00Z".into();

        let change_older = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Add,
            entries: vec![serde_json::json!({"id": "ignored", "songUnitId": "s2"})],
            timestamp: "2024-03-01T00:00:00Z".into(),
        };
        mgr.apply_remote_change(&change_older);
        assert_eq!(mgr.state().entries.len(), 1); // Not applied
    }

    #[test]
    fn test_apply_reorder() {
        let mut mgr = SharedQueueManager::new("Test".into());
        mgr.add_to_queue("song-1".into(), "user-1".into(), "e1".into());
        mgr.add_to_queue("song-2".into(), "user-2".into(), "e2".into());

        let change = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Reorder,
            entries: vec![
                serde_json::json!({"id": "e2"}),
                serde_json::json!({"id": "e1"}),
            ],
            timestamp: "2024-01-01T00:00:00Z".into(),
        };
        mgr.apply_remote_change(&change);
        assert_eq!(mgr.state.entries[0].song_unit_id, "song-2");
        assert_eq!(mgr.state.entries[1].song_unit_id, "song-1");
    }

    #[test]
    fn test_repeated_add_payload_is_idempotent() {
        let mut mgr = SharedQueueManager::new("Test".into());
        let change = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Add,
            entries: vec![
                serde_json::json!({"id": "e1", "songUnitId": "song-1", "order": 0}),
                serde_json::json!({"id": "e2", "songUnitId": "song-2", "order": 1}),
            ],
            timestamp: "2024-01-01T00:00:00Z".into(),
        };

        mgr.apply_remote_change(&change);
        mgr.apply_remote_change(&change);

        assert_eq!(mgr.state.entries.len(), 2);
        assert_eq!(mgr.state.entries[0].id, "e1");
        assert_eq!(mgr.state.entries[1].id, "e2");
        assert_eq!(mgr.state.last_timestamp, "2024-01-01T00:00:00Z");
    }

    #[test]
    fn test_duplicate_ids_within_one_add_are_collapsed() {
        let mut mgr = SharedQueueManager::new("Test".into());
        let change = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Add,
            entries: vec![
                serde_json::json!({"id": "e1", "songUnitId": "old"}),
                serde_json::json!({"id": "e1", "songUnitId": "new"}),
            ],
            timestamp: "2024-01-01T00:00:00Z".into(),
        };

        mgr.apply_remote_change(&change);

        assert_eq!(mgr.state.entries.len(), 1);
        assert_eq!(mgr.state.entries[0].song_unit_id, "new");
    }

    #[test]
    fn test_repeated_reorder_payload_is_idempotent() {
        let mut mgr = SharedQueueManager::new("Test".into());
        mgr.add_to_queue("song-1".into(), "user-1".into(), "e1".into());
        mgr.add_to_queue("song-2".into(), "user-2".into(), "e2".into());

        let change = QueueChange {
            queue_id: "default".into(),
            action: QueueChangeAction::Reorder,
            entries: vec![
                serde_json::json!({"id": "e2"}),
                serde_json::json!({"id": "e1"}),
                serde_json::json!({"id": "e2"}),
            ],
            timestamp: "2024-01-01T00:00:00Z".into(),
        };

        mgr.apply_remote_change(&change);
        mgr.apply_remote_change(&change);

        assert_eq!(mgr.state.entries.len(), 2);
        assert_eq!(mgr.state.entries[0].song_unit_id, "song-2");
        assert_eq!(mgr.state.entries[1].song_unit_id, "song-1");
    }
}
