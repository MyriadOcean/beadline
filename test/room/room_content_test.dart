import 'package:beadline/room/room_content.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _song(String id, {String? location}) => {
  'id': id,
  'metadata': {'title': 'Song $id', 'artists': ['Artist'], 'album': 'Album'},
  'sources': <String, dynamic>{},
  'preferences': <String, dynamic>{},
  'tagIds': <String>[],
  if (location != null) 'libraryLocationId': location,
};

void main() {
  test('parses room content and resolves provider provenance', () {
    final content = RoomContent.fromJson({
      'revision': 5,
      'songs': [
        _song('host-1'),
        _song('provider-1', location: 'provider:dev-1'),
      ],
      'playlists': [
        {
          'id': 'p-1',
          'name': 'Room List',
          'items': [
            {'songUnitId': 'host-1', 'order': 0},
          ],
        },
      ],
      'tags': [
        {'id': 't-1', 'name': 'anime', 'tagType': 'user'},
      ],
      'providers': [
        {
          'deviceId': 'dev-1',
          'deviceName': 'Phone',
          'serverUrl': 'http://10.0.0.2:19000',
          'shareSongs': true,
          'sharePlaylists': false,
        },
      ],
    });

    expect(content.revision, 5);
    expect(content.songById('host-1')?.metadata.title, 'Song host-1');
    expect(content.playlistById('p-1')?.songUnitIds, ['host-1']);
    expect(content.providerForSong('host-1'), isNull);
    expect(content.providerForSong('provider-1')?.deviceId, 'dev-1');
    expect(
      content.providerForSong('provider-1')?.serverUrl,
      'http://10.0.0.2:19000',
    );
    expect(content.isEmpty, isFalse);
  });

  test('round-trips the room content shape', () {
    final original = RoomContent(
      revision: 3,
      songs: [
        RoomContent.fromJson({
          'songs': [_song('s-1')],
        }).songs.single,
      ],
      playlists: const [
        RoomPlaylist(
          id: 'p-1',
          name: 'List',
          items: [RoomPlaylistItem(songUnitId: 's-1', order: 0)],
        ),
      ],
      tags: const [RoomTag(id: 't-1', name: 'tag')],
      providers: const [
        RoomProvider(
          deviceId: 'dev-1',
          deviceName: 'Phone',
          serverUrl: 'http://10.0.0.2:19000',
        ),
      ],
    );

    final restored = RoomContent.fromJson(original.toJson());
    expect(restored.revision, 3);
    expect(restored.songs.single.id, 's-1');
    expect(restored.playlists.single.name, 'List');
    expect(restored.tags.single.id, 't-1');
    expect(restored.providers.single.deviceId, 'dev-1');
  });
}
