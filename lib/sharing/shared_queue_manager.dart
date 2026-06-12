import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/shared_queue_entry.dart';
import '../models/sharing_protocol.dart';

/// Immutable snapshot of the shared queue state.
///
/// Holds the ordered list of [SharedQueueEntry] items and the server-assigned
/// timestamp of the last applied change (used for last-write-wins conflict
/// resolution).
class SharedQueueState {
  const SharedQueueState({
    this.entries = const [],
    this.lastTimestamp = '',
  });

  /// The ordered list of queue entries.
  final List<SharedQueueEntry> entries;

  /// The server-assigned timestamp (ISO 8601) of the last applied change.
  ///
  /// Empty string when no changes have been applied yet.
  final String lastTimestamp;

  SharedQueueState copyWith({
    List<SharedQueueEntry>? entries,
    String? lastTimestamp,
  }) {
    return SharedQueueState(
      entries: entries ?? this.entries,
      lastTimestamp: lastTimestamp ?? this.lastTimestamp,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedQueueState &&
          runtimeType == other.runtimeType &&
          listEquals(entries, other.entries) &&
          lastTimestamp == other.lastTimestamp;

  @override
  int get hashCode => Object.hash(Object.hashAll(entries), lastTimestamp);

  @override
  String toString() => 'SharedQueueState('
      'entries: [${entries.length} items], '
      'lastTimestamp: $lastTimestamp)';
}

/// Manages the shared queue state with real-time collaboration support.
///
/// Responsibilities:
/// - Add, remove, and reorder entries in the shared queue.
/// - Apply remote changes broadcast from the server.
/// - Resolve conflicts using last-write-wins with server-assigned timestamps.
/// - Track attribution (who added each entry).
///
/// The manager exposes its state via a [ValueNotifier] so that UI layers can
/// listen for changes reactively.
class SharedQueueManager {
  SharedQueueManager({
    String deviceName = 'Unknown Device',
    Uuid? uuid,
  })  : _deviceName = deviceName,
        _uuid = uuid ?? const Uuid();

  final String _deviceName;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  final ValueNotifier<SharedQueueState> _state =
      ValueNotifier(const SharedQueueState());

  /// The current shared queue state.
  ValueNotifier<SharedQueueState> get state => _state;

  // ---------------------------------------------------------------------------
  // Queue operations
  // ---------------------------------------------------------------------------

  /// Safely create a [SharedQueueEntry] from potentially incomplete JSON.
  SharedQueueEntry _entryFromJson(Map<String, dynamic> json, {int fallbackOrder = 0}) {
    return SharedQueueEntry(
      id: json['id'] as String? ?? '',
      songUnitId: json['songUnitId'] as String? ?? '',
      addedByUserId: json['addedByUserId'] as String? ?? 'host',
      addedByDeviceName: json['addedByDeviceName'] as String? ?? 'Host',
      addedAt: json['addedAt'] != null
          ? (DateTime.tryParse(json['addedAt'] as String) ?? DateTime.now())
          : DateTime.now(),
      order: json['order'] as int? ?? fallbackOrder,
      originServerUrl: json['originServerUrl'] as String?,
    );
  }

  /// Clear all entries from the shared queue.
  void clear() {
    _state.value = const SharedQueueState();
  }

  /// Add a single entry from JSON (used for QueueSync).
  void addEntryFromJson(Map<String, dynamic> json) {
    final current = _state.value;
    final entry = _entryFromJson(json, fallbackOrder: current.entries.length);
    _state.value = current.copyWith(
      entries: [...current.entries, entry],
    );
  }

  /// Add a Song Unit to the shared queue with attribution.
  ///
  /// Creates a [SharedQueueEntry] with a generated UUID, the given
  /// [songUnitId] and [addedByUserId], the configured device name, the
  /// current time, and the next order number.
  Future<void> addToQueue(String songUnitId, String addedByUserId) async {
    final current = _state.value;
    final nextOrder = current.entries.isEmpty
        ? 0
        : current.entries
                .map((e) => e.order)
                .reduce((a, b) => a > b ? a : b) +
            1;

    final entry = SharedQueueEntry(
      id: _uuid.v4(),
      songUnitId: songUnitId,
      addedByUserId: addedByUserId,
      addedByDeviceName: _deviceName,
      addedAt: DateTime.now().toUtc(),
      order: nextOrder,
    );

    _state.value = current.copyWith(
      entries: [...current.entries, entry],
    );
  }

  /// Remove an entry from the shared queue by its [entryId].
  ///
  /// No-op if the entry is not found.
  Future<void> removeFromQueue(String entryId) async {
    final current = _state.value;
    final updated = current.entries.where((e) => e.id != entryId).toList();
    if (updated.length != current.entries.length) {
      _state.value = current.copyWith(entries: updated);
    }
  }

  /// Reorder the shared queue to match the given [entryIds] order.
  ///
  /// Entries whose IDs appear in [entryIds] are reordered to match the list
  /// order, with their `order` field reassigned sequentially starting from 0.
  /// Entries not in [entryIds] are dropped from the queue.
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

  // ---------------------------------------------------------------------------
  // Remote change application
  // ---------------------------------------------------------------------------

  /// Apply a remote queue change broadcast from the server.
  ///
  /// Uses last-write-wins conflict resolution: the change is only applied if
  /// its [QueueChange.timestamp] is newer than (or equal to) the current
  /// [SharedQueueState.lastTimestamp]. If the change's timestamp is older,
  /// it is silently ignored.
  void applyRemoteChange(QueueChange change) {
    final current = _state.value;

    // Last-write-wins: ignore changes with timestamps older than the last
    // applied change.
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
    }
  }

  void _applyAdd(QueueChange change) {
    final current = _state.value;
    final newEntries = <SharedQueueEntry>[];

    for (final entryJson in change.entries) {
      newEntries.add(_entryFromJson(entryJson, fallbackOrder: current.entries.length + newEntries.length));
    }

    _state.value = SharedQueueState(
      entries: [...current.entries, ...newEntries],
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

    final updated =
        current.entries.where((e) => !idsToRemove.contains(e.id)).toList();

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

  // ---------------------------------------------------------------------------
  // Disposal
  // ---------------------------------------------------------------------------

  /// Release resources.
  void dispose() {
    _state.dispose();
  }
}
