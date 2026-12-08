import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/tags/tag_view_model.dart';
import 'package:beadline/widgets/collection/collection_list_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

SongUnit _makeSong(String title) => SongUnit(
  id: _uuid.v4(),
  metadata: Metadata(
    title: title,
    artists: const ['Artist'],
    album: 'Album',
    duration: const Duration(seconds: 180),
  ),
  sources: const SourceCollection(),
  preferences: PlaybackPreferences.defaults(),
);

void main() {
  testWidgets(
    'scrollToFlatIndex exactly centers a far-away row regardless of item height',
    (tester) async {
      const songCount = 300;
      final songs = List.generate(songCount, (i) => _makeSong('Song $i'));
      final items = [
        for (var i = 0; i < songCount; i++)
          QueueDisplayItem.song(songUnit: songs[i], flatIndex: i),
      ];
      // Songs-only list: the concrete notifier is only used for group cards,
      // so a bare instance is fine here.
      final notifier = TagNotifier();
      final key = GlobalKey<CollectionListViewState>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 400,
                height: 600,
                child: CollectionListView(
                  key: key,
                  collectionId: 'queue',
                  displayItems: items,
                  tagViewModel: notifier,
                  resolveSongUnit: (_) => null,
                  config: const CollectionListConfig(
                    showIndex: true,
                    showRemoveButton: false,
                    draggableSongs: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Row 138 is far outside the cache extent at scroll offset 0, so it
      // must not be built yet — proving the jump cannot rely on an
      // already-rendered row (the old "index * 60px estimate" bug).
      expect(find.text('Song 138'), findsNothing);

      final future = key.currentState!.scrollToFlatIndex(138);
      await tester.pumpAndSettle();
      await future;

      // The target row must be built and vertically centered in the viewport
      // (alignment: 0.5 centering), regardless of the real tile height.
      expect(find.text('Song 138'), findsOneWidget);
      final rowCenter = tester.getCenter(find.text('Song 138'));
      final listRect = tester.getRect(find.byType(CollectionListView));
      final viewportCenter = listRect.top + listRect.height / 2;
      expect(
        (rowCenter.dy - viewportCenter).abs(),
        lessThan(70),
        reason: 'row 138 should be centered in the queue viewport',
      );
    },
  );
}