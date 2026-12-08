import 'package:flutter/foundation.dart';

import '../models/sharing_protocol.dart';
import '../src/rust/api/sharing_api.dart';
import '../room/room_extensions.dart';

/// Guest-side mirror of the room queue received from the host.
///
/// The canonical queue lives in Rust (`beadline-sharing`): the host publishes
/// `QueueSync`/`QueueChange` snapshots and the server applies guest changes.
/// This class only keeps the latest snapshot for the guest UI and applies
/// remote changes — it never writes back to Rust. (The old FFI-backed
/// mutators targeted a process-global queue manager that was never
/// initialized, so they were a second, silently diverging source of truth.)
class SharedQueueManager {
  final ValueNotifier<SharedQueueState> _state = ValueNotifier(
    const SharedQueueState(entries: [], lastTimestamp: ''),
  );

  /// The current shared queue state.
  ValueNotifier<SharedQueueState> get state => _state;

  /// Clear all entries from the mirror.
  void clear() {
    _state.value = const SharedQueueState(entries: [], lastTimestamp: '');
  }

  /// Add an entry from JSON (used for QueueSync).
  void addEntryFromJson(Map<String, dynamic> json) {
    final current = _state.value;
    final entry = _entryFromJson(json, fallbackOrder: current.entries.length);
    _state.value = current.copyWith(entries: [...current.entries, entry]);
  }

  /// Add a Song Unit to the shared queue with attribution.
  Future<void> addToQueue(String songUnitId, String addedByUserId) async {
    final current = _state.value;
    final nextOrder = current.entries.isEmpty
        ? 0
        : current.entries.map((e) => e.order).reduce((a, b) => a > b ? a : b) +
              1;
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

    final entry = SharedQueueEntry(
      id: id,
      songUnitId: songUnitId,
      addedByUserId: addedByUserId,
      addedByDeviceName: '',
      addedAt: DateTime.now().toUtc().toIso8601String(),
      order: nextOrder,
    );

    _state.value = current.copyWith(entries: [...current.entries, entry]);
  }

  /// Remove an entry from the shared queue by its [entryId].
  Future<void> removeFromQueue(String entryId) async {
    final current = _state.value;
    final updated = current.entries.where((e) => e.id != entryId).toList();
    if (updated.length != current.entries.length) {
      _state.value = current.copyWith(entries: updated);
    }
  }

  /// Reorder the shared queue to match the given [entryIds] order.
  Future<void> reorder(List<String> entryIds) async {
    final current = _state.value;
    final entryMap = {for (final e in current.entries) e.id: e};

    final reordered = <SharedQueueEntry>[];
    for (var i = 0; i < entryIds.length; i++) {
      final entry = entryMap[entryIds[i]];
      if (entry != null) {
        reordered.add(entry.copyWith(order: i));
      }
    }

    _state.value = current.copyWith(entries: reordered);
  }

  /// Apply a remote queue change broadcast from the server.
  void applyRemoteChange(QueueChange change) {
    final current = _state.value;

    // Last-write-wins
    if (current.lastTimestamp.isNotEmpty &&
        change.timestamp.compareTo(current.lastTimestamp) < 0) {
      return;
    }

    switch (change.action) {
      case QueueChangeAction.add:
        _applyAdd(change);
      case QueueChangeAction.remove:
        _applyRemove(change);
      case QueueChangeAction.reorder:
        _applyReorder(change);
      case QueueChangeAction.clear:
        _applyClear(change);
      // Host-owned operations: the host applies them and pushes the resulting
      // queue snapshot (QueueSync), which fully replaces this mirror.
      case QueueChangeAction.switchQueue:
      case QueueChangeAction.shuffle:
      case QueueChangeAction.deduplicate:
      case QueueChangeAction.toggleRemoveAfterPlay:
        break;
    }
  }

  void _applyClear(QueueChange change) {
    _state.value = SharedQueueState(
      entries: const [],
      lastTimestamp: change.timestamp,
    );
  }

  void _applyAdd(QueueChange change) {
    final current = _state.value;
    final incoming = <String, SharedQueueEntry>{};
    final newIds = <String>[];

    for (final entryJson in change.entries) {
      final entry = _entryFromJson(
        entryJson,
        fallbackOrder: current.entries.length + incoming.length,
      );
      if (!incoming.containsKey(entry.id)) {
        newIds.add(entry.id);
      }
      incoming[entry.id] = entry;
    }

    // Re-applying an add that is already in the mirror replaces the entry
    // with the same ID (last-write-wins per entry) instead of duplicating
    // it; only genuinely new IDs are appended.
    final merged = <SharedQueueEntry>[];
    final applied = <String>{};
    for (final existing in current.entries) {
      final replacement = incoming[existing.id];
      if (replacement != null) {
        if (applied.add(existing.id)) merged.add(replacement);
      } else {
        merged.add(existing);
      }
    }
    for (final id in newIds) {
      if (applied.add(id)) merged.add(incoming[id]!);
    }

    _state.value = SharedQueueState(
      entries: merged,
      lastTimestamp: change.timestamp,
    );
  }

  void _applyRemove(QueueChange change) {
    final current = _state.value;
    final idsToRemove = <String>{};

    for (final entryJson in change.entries) {
      final id = entryJson['id'] as String?;
      if (id != null) {
        idsToRemove.add(id);
      }
    }

    final updated = current.entries
        .where((e) => !idsToRemove.contains(e.id))
        .toList();

    _state.value = SharedQueueState(
      entries: updated,
      lastTimestamp: change.timestamp,
    );
  }

  void _applyReorder(QueueChange change) {
    final current = _state.value;
    final entryMap = {for (final e in current.entries) e.id: e};

    final reordered = <SharedQueueEntry>[];
    for (var i = 0; i < change.entries.length; i++) {
      final id = change.entries[i]['id'] as String?;
      if (id != null) {
        final existing = entryMap[id];
        if (existing != null) {
          reordered.add(existing.copyWith(order: i));
        }
      }
    }

    _state.value = SharedQueueState(
      entries: reordered,
      lastTimestamp: change.timestamp,
    );
  }

  SharedQueueEntry _entryFromJson(
    Map<String, dynamic> json, {
    int fallbackOrder = 0,
  }) {
    return SharedQueueEntry(
      id: json['id'] as String? ?? '',
      songUnitId: json['songUnitId'] as String? ?? '',
      addedByUserId: json['addedByUserId'] as String? ?? 'host',
      addedByDeviceName: json['addedByDeviceName'] as String? ?? 'Host',
      addedAt:
          json['addedAt'] as String? ??
          DateTime.now().toUtc().toIso8601String(),
      order: json['order'] as int? ?? fallbackOrder,
      originServerUrl: json['originServerUrl'] as String?,
    );
  }

  /// Release resources.
  void dispose() {
    _state.dispose();
  }
}
