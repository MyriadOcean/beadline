import '../models/song_unit.dart';

/// One entry in a room playlist (host or provider owned).
class RoomPlaylistItem {
  const RoomPlaylistItem({required this.songUnitId, required this.order});

  factory RoomPlaylistItem.fromJson(Map<String, dynamic> json) {
    return RoomPlaylistItem(
      songUnitId: json['songUnitId'] as String? ?? '',
      order: (json['order'] as num?)?.toInt() ?? 0,
    );
  }

  final String songUnitId;
  final int order;

  Map<String, dynamic> toJson() => {
    'songUnitId': songUnitId,
    'order': order,
  };
}

/// A room playlist. `providerId` is null for host-owned playlists.
class RoomPlaylist {
  const RoomPlaylist({
    required this.id,
    required this.name,
    this.isQueue = false,
    this.isLocked = false,
    this.items = const [],
    this.providerId,
    this.providerName,
  });

  factory RoomPlaylist.fromJson(Map<String, dynamic> json) {
    return RoomPlaylist(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isQueue: json['isQueue'] as bool? ?? false,
      isLocked: json['isLocked'] as bool? ?? false,
      items: (json['items'] as List<dynamic>? ?? [])
          .map(
            (e) => RoomPlaylistItem.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      providerId: json['providerId'] as String?,
      providerName: json['providerName'] as String?,
    );
  }

  final String id;
  final String name;
  final bool isQueue;
  final bool isLocked;
  final List<RoomPlaylistItem> items;
  final String? providerId;
  final String? providerName;

  List<String> get songUnitIds => items.map((e) => e.songUnitId).toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'isQueue': isQueue,
    'isLocked': isLocked,
    'items': items.map((e) => e.toJson()).toList(),
    if (providerId != null) 'providerId': providerId,
    if (providerName != null) 'providerName': providerName,
  };
}

/// A user/automatic tag in the room (used for room-scoped search).
class RoomTag {
  const RoomTag({
    required this.id,
    required this.name,
    this.key,
    this.parentId,
    this.aliasNames = const [],
    this.includeChildren = false,
    this.tagType = 'user',
  });

  factory RoomTag.fromJson(Map<String, dynamic> json) {
    return RoomTag(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      key: json['key'] as String?,
      parentId: json['parentId'] as String?,
      aliasNames: (json['aliasNames'] as List<dynamic>? ?? [])
          .map((e) => e as String)
          .toList(),
      includeChildren: json['includeChildren'] as bool? ?? false,
      tagType: json['tagType'] as String? ?? 'user',
    );
  }

  final String id;
  final String name;
  final String? key;
  final String? parentId;
  final List<String> aliasNames;
  final bool includeChildren;
  final String tagType;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (key != null) 'key': key,
    if (parentId != null) 'parentId': parentId,
    'aliasNames': aliasNames,
    'includeChildren': includeChildren,
    'tagType': tagType,
  };
}

/// A guest device currently contributing content to the room.
class RoomProvider {
  const RoomProvider({
    required this.deviceId,
    required this.deviceName,
    required this.serverUrl,
    this.shareSongs = false,
    this.sharePlaylists = false,
  });

  factory RoomProvider.fromJson(Map<String, dynamic> json) {
    return RoomProvider(
      deviceId: json['deviceId'] as String? ?? '',
      deviceName: json['deviceName'] as String? ?? '',
      serverUrl: json['serverUrl'] as String? ?? '',
      shareSongs: json['shareSongs'] as bool? ?? false,
      sharePlaylists: json['sharePlaylists'] as bool? ?? false,
    );
  }

  final String deviceId;
  final String deviceName;
  final String serverUrl;
  final bool shareSongs;
  final bool sharePlaylists;

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'serverUrl': serverUrl,
    'shareSongs': shareSongs,
    'sharePlaylists': sharePlaylists,
  };
}

/// Authoritative room content (host + enabled providers), as published by
/// Rust. This is a read-only projection for the UI; no merging happens here.
class RoomContent {
  RoomContent({
    this.revision = 0,
    this.songs = const [],
    this.playlists = const [],
    this.tags = const [],
    this.providers = const [],
  });

  factory RoomContent.fromJson(Map<String, dynamic> json) {
    return RoomContent(
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      songs: (json['songs'] as List<dynamic>? ?? [])
          .map(
            (e) => SongUnit.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      playlists: (json['playlists'] as List<dynamic>? ?? [])
          .map(
            (e) => RoomPlaylist.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      tags: (json['tags'] as List<dynamic>? ?? [])
          .map((e) => RoomTag.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      providers: (json['providers'] as List<dynamic>? ?? [])
          .map(
            (e) => RoomProvider.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
    );
  }

  static final empty = RoomContent();

  final int revision;
  final List<SongUnit> songs;
  final List<RoomPlaylist> playlists;
  final List<RoomTag> tags;
  final List<RoomProvider> providers;

  Map<String, SongUnit>? _songIndex;

  /// O(1) song lookup after the first call.
  SongUnit? songById(String id) =>
      (_songIndex ??= {for (final song in songs) song.id: song})[id];

  RoomPlaylist? playlistById(String id) {
    for (final playlist in playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  /// The provider that contributed [songId], or null for host songs.
  RoomProvider? providerForSong(String songId) {
    final location = songById(songId)?.libraryLocationId;
    if (location == null || !location.startsWith('provider:')) return null;
    final deviceId = location.substring('provider:'.length);
    for (final provider in providers) {
      if (provider.deviceId == deviceId) return provider;
    }
    return null;
  }

  bool get isEmpty => songs.isEmpty && playlists.isEmpty;

  Map<String, dynamic> toJson() => {
    'revision': revision,
    'songs': songs.map((e) => e.toJson()).toList(),
    'playlists': playlists.map((e) => e.toJson()).toList(),
    'tags': tags.map((e) => e.toJson()).toList(),
    'providers': providers.map((e) => e.toJson()).toList(),
  };
}
