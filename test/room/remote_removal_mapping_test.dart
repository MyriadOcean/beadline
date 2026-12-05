import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/sharing/room_view_model.dart';
import 'package:beadline/tags/tag_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

SongUnit _song(String id) => SongUnit(
  id: id,
  metadata: Metadata(
    title: id,
    artists: const [],
    album: '',
    duration: Duration.zero,
  ),
  sources: const SourceCollection(),
  preferences: PlaybackPreferences.defaults(),
);

QueueDisplayItem _row(
  SongUnit song, {
  required int flatIndex,
  required String itemId,
}) => QueueDisplayItem.song(
  songUnit: song,
  flatIndex: flatIndex,
  playlistItemId: itemId,
);

void main() {
  final a = _song('song-a');
  final b = _song('song-b');
  final rows = [
    _row(a, flatIndex: 0, itemId: 'entry-a1'),
    _row(b, flatIndex: 1, itemId: 'entry-b'),
    _row(a, flatIndex: 2, itemId: 'entry-a2'),
  ];

  test('entry id removes the exact duplicate occurrence', () {
    expect(
      flatIndexForRemoteRemoval(
        displayItems: rows,
        entryId: 'entry-a2',
        songUnitId: a.id,
      ),
      2,
    );
    expect(
      flatIndexForRemoteRemoval(
        displayItems: rows,
        entryId: 'entry-a1',
        songUnitId: a.id,
      ),
      0,
    );
  });

  test('song id is only a fallback when the occurrence is unambiguous', () {
    expect(
      flatIndexForRemoteRemoval(
        displayItems: rows,
        entryId: 'missing-entry',
        songUnitId: b.id,
      ),
      1,
    );
    expect(
      flatIndexForRemoteRemoval(
        displayItems: rows,
        entryId: 'missing-entry',
        songUnitId: a.id,
      ),
      isNull,
      reason: 'duplicate songs must not be guessed by song id',
    );
  });

  test('unknown ids are a no-op', () {
    expect(flatIndexForRemoteRemoval(displayItems: rows), isNull);
  });
}
