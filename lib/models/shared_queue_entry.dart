import 'package:json_annotation/json_annotation.dart';

part 'shared_queue_entry.g.dart';

/// An entry in a shared queue with attribution tracking.
///
/// Each entry records which Song Unit was added, who added it (user and
/// device), when it was added, its position in the queue, and optionally
/// the origin server URL if the Song Unit comes from a remote library.
@JsonSerializable()
class SharedQueueEntry {
  const SharedQueueEntry({
    required this.id,
    required this.songUnitId,
    required this.addedByUserId,
    required this.addedByDeviceName,
    required this.addedAt,
    required this.order,
    this.originServerUrl,
  });

  factory SharedQueueEntry.fromJson(Map<String, dynamic> json) =>
      _$SharedQueueEntryFromJson(json);

  /// Unique identifier for this queue entry.
  final String id;

  /// The Song Unit referenced by this entry.
  final String songUnitId;

  /// The user ID of whoever added this entry.
  final String addedByUserId;

  /// The human-readable device name of whoever added this entry.
  final String addedByDeviceName;

  /// When this entry was added to the queue.
  final DateTime addedAt;

  /// The position of this entry in the queue (lower = earlier).
  final int order;

  /// The origin server URL if this Song Unit comes from a remote library.
  /// Null if the Song Unit is from the server's own library.
  final String? originServerUrl;

  Map<String, dynamic> toJson() => _$SharedQueueEntryToJson(this);

  SharedQueueEntry copyWith({
    String? id,
    String? songUnitId,
    String? addedByUserId,
    String? addedByDeviceName,
    DateTime? addedAt,
    int? order,
    String? Function()? originServerUrl,
  }) {
    return SharedQueueEntry(
      id: id ?? this.id,
      songUnitId: songUnitId ?? this.songUnitId,
      addedByUserId: addedByUserId ?? this.addedByUserId,
      addedByDeviceName: addedByDeviceName ?? this.addedByDeviceName,
      addedAt: addedAt ?? this.addedAt,
      order: order ?? this.order,
      originServerUrl: originServerUrl != null
          ? originServerUrl()
          : this.originServerUrl,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedQueueEntry &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          songUnitId == other.songUnitId &&
          addedByUserId == other.addedByUserId &&
          addedByDeviceName == other.addedByDeviceName &&
          addedAt == other.addedAt &&
          order == other.order &&
          originServerUrl == other.originServerUrl;

  @override
  int get hashCode => Object.hash(
        id,
        songUnitId,
        addedByUserId,
        addedByDeviceName,
        addedAt,
        order,
        originServerUrl,
      );

  @override
  String toString() => 'SharedQueueEntry('
      'id: $id, '
      'songUnitId: $songUnitId, '
      'addedByUserId: $addedByUserId, '
      'addedByDeviceName: $addedByDeviceName, '
      'addedAt: $addedAt, '
      'order: $order, '
      'originServerUrl: $originServerUrl)';
}
