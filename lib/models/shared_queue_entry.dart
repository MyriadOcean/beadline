import 'package:freezed_annotation/freezed_annotation.dart';

part 'shared_queue_entry.freezed.dart';
part 'shared_queue_entry.g.dart';

/// An entry in a shared queue with attribution tracking.
///
/// Each entry records which Song Unit was added, who added it (user and
/// device), when it was added, its position in the queue, and optionally
/// the origin server URL if the Song Unit comes from a remote library.
@freezed
abstract class SharedQueueEntry with _$SharedQueueEntry {
  const factory SharedQueueEntry({
    required String id,
    required String songUnitId,
    required String addedByUserId,
    required String addedByDeviceName,
    required DateTime addedAt,
    required int order,
    String? originServerUrl,
  }) = _SharedQueueEntry;

  factory SharedQueueEntry.fromJson(Map<String, dynamic> json) =>
      _$SharedQueueEntryFromJson(json);
}
