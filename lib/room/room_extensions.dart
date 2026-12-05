import '../models/lyric_font.dart';
import '../src/rust/api/sharing_api.dart';

/// Extension adding computed properties to FRB ActiveRoomState.
extension ActiveRoomStateX on ActiveRoomState {
  bool get isHosting => role == RoomRole.host && room.isShared;
  bool get isGuest => role == RoomRole.participant;
  bool get isLocalRoom => role == RoomRole.host && !room.isShared;
  bool get isRemoteRoom => role == RoomRole.participant;

  ParticipantPermissions get myPermissions {
    if (role == RoomRole.host) {
      return const ParticipantPermissions(
        canAddToQueue: true,
        canViewLibrary: true,
        canViewPlaylists: true,
        canControlPlayback: true,
        canSkip: true,
        canSeek: true,
        canRemoveFromQueue: true,
        canRearrangeQueue: true,
        canShuffleQueue: true,
        canUseRemoveAfterPlay: true,
        canProvideLibrary: false,
      );
    }
    return participants
            .where((p) => p.role == RoomRole.participant)
            .map((p) => p.permissions)
            .firstOrNull ??
        room.settings.defaultParticipantPermissions;
  }
}

/// Extension adding copyWith/toJson to FRB SharedQueueEntry.
extension SharedQueueEntryX on SharedQueueEntry {
  SharedQueueEntry copyWith({
    String? id,
    String? songUnitId,
    String? addedByUserId,
    String? addedByDeviceName,
    String? addedAt,
    int? order,
    String? originServerUrl,
  }) {
    return SharedQueueEntry(
      id: id ?? this.id,
      songUnitId: songUnitId ?? this.songUnitId,
      addedByUserId: addedByUserId ?? this.addedByUserId,
      addedByDeviceName: addedByDeviceName ?? this.addedByDeviceName,
      addedAt: addedAt ?? this.addedAt,
      order: order ?? this.order,
      originServerUrl: originServerUrl ?? this.originServerUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'songUnitId': songUnitId,
    'addedByUserId': addedByUserId,
    'addedByDeviceName': addedByDeviceName,
    'addedAt': addedAt,
    'order': order,
    if (originServerUrl != null) 'originServerUrl': originServerUrl,
  };
}

/// Extension adding copyWith to FRB SharedQueueState.
extension SharedQueueStateX on SharedQueueState {
  SharedQueueState copyWith({
    List<SharedQueueEntry>? entries,
    String? lastTimestamp,
  }) {
    return SharedQueueState(
      entries: entries ?? this.entries,
      lastTimestamp: lastTimestamp ?? this.lastTimestamp,
    );
  }
}

/// Extension adding toJson to FRB RoomSettings (for protocol broadcast).
extension RoomSettingsJson on RoomSettings {
  Map<String, dynamic> toJson() => {
    'lyricsMode': lyricsMode.name,
    'displayMode': displayMode.name,
    'enableLyricsProgress': enableLyricsProgress,
    'playbackDeviceRouting': {
      'mode': playbackDeviceRouting.mode.name,
      'customDeviceIds': playbackDeviceRouting.customDeviceIds,
    },
    'defaultParticipantPermissions': {
      'canAddToQueue': defaultParticipantPermissions.canAddToQueue,
      'canViewLibrary': defaultParticipantPermissions.canViewLibrary,
      'canViewPlaylists': defaultParticipantPermissions.canViewPlaylists,
      'canControlPlayback': defaultParticipantPermissions.canControlPlayback,
      'canSkip': defaultParticipantPermissions.canSkip,
      'canSeek': defaultParticipantPermissions.canSeek,
      'canRemoveFromQueue': defaultParticipantPermissions.canRemoveFromQueue,
      'canRearrangeQueue': defaultParticipantPermissions.canRearrangeQueue,
      'canShuffleQueue': defaultParticipantPermissions.canShuffleQueue,
      'canUseRemoveAfterPlay':
          defaultParticipantPermissions.canUseRemoveAfterPlay,
      'canProvideLibrary':
          defaultParticipantPermissions.canProvideLibrary,
    },
    'guestContentPolicy': guestContentPolicy.name,
    'activeQueueId': activeQueueId,
    'countdownDotSize': countdownDotSize,
    'countdownThreshold': countdownThreshold,
    'countdownDisplaySeconds': countdownDisplaySeconds,
    'nextLyricPreviewThreshold': nextLyricPreviewThreshold,
    'lyricFadeDelay': lyricFadeDelay,
    'skipIntro': skipIntro,
    'skipBridge': skipBridge,
    'skipOutro': skipOutro,
    'breakKeepBeginning': breakKeepBeginning,
    'breakKeepEnd': breakKeepEnd,
    'audioMode': audioMode,
    'playbackMode': playbackMode,
    'sourceSelection': sourceSelection,
    'volume': volume,
    'muted': muted,
  };

  static PlaybackRoutingMode _routingModeFromJson(Object? v) =>
      PlaybackRoutingMode.values.asNameMap()[v as String?] ??
      PlaybackRoutingMode.hostOnly;

  static LyricsMode _lyricsModeFromJson(Object? v) =>
      LyricsMode.values.asNameMap()[v as String?] ?? LyricsMode.off;

  static DisplayMode _displayModeFromJson(Object? v) =>
      DisplayMode.values.asNameMap()[v as String?] ?? DisplayMode.enabled;

  static RoomSettings fromJson(Map<String, dynamic> json) {
    final routingJson = json['playbackDeviceRouting'];
    final permsJson = json['defaultParticipantPermissions'];
    return RoomSettings(
      lyricsMode: _lyricsModeFromJson(json['lyricsMode']),
      displayMode: _displayModeFromJson(json['displayMode']),
      enableLyricsProgress: json['enableLyricsProgress'] as bool? ?? false,
      playbackDeviceRouting: routingJson is Map<String, dynamic>
          ? PlaybackDeviceRouting(
              mode: _routingModeFromJson(routingJson['mode']),
              customDeviceIds:
                  (routingJson['customDeviceIds'] as List?)
                          ?.map((e) => e as String)
                          .toList() ??
                      const [],
            )
          : const PlaybackDeviceRouting(
              mode: PlaybackRoutingMode.hostOnly,
              customDeviceIds: [],
            ),
      defaultParticipantPermissions: permsJson is Map<String, dynamic>
          ? _permissionsFromJson(permsJson)
          : const ParticipantPermissions(
              canAddToQueue: true,
              canViewLibrary: true,
              canViewPlaylists: true,
              canControlPlayback: true,
              canSkip: true,
              canSeek: true,
              canRemoveFromQueue: true,
              canRearrangeQueue: true,
              canShuffleQueue: true,
              canUseRemoveAfterPlay: true,
              canProvideLibrary: false,
            ),
      guestContentPolicy:
          GuestContentPolicy.values.asNameMap()[json['guestContentPolicy']
              as String?] ??
          GuestContentPolicy.disabled,
      activeQueueId: json['activeQueueId'] as String?,
      countdownDotSize: (json['countdownDotSize'] as num?)?.toDouble() ?? 20.0,
      countdownThreshold: json['countdownThreshold'] as int? ?? 5,
      countdownDisplaySeconds: json['countdownDisplaySeconds'] as int? ?? 3,
      nextLyricPreviewThreshold:
          json['nextLyricPreviewThreshold'] as int? ?? 10,
      lyricFadeDelay: json['lyricFadeDelay'] as int? ?? 3,
      // Rooms persisted before the field existed — and any unknown family —
      // fall back to the bundled face rather than the platform default, which
      // is what would otherwise split the phone from the cast picture.
      lyricFontFamily:
          resolveLyricFontFamily(json['lyricFontFamily'] as String?),
      skipIntro: json['skipIntro'] as bool? ?? false,
      skipBridge: json['skipBridge'] as bool? ?? false,
      skipOutro: json['skipOutro'] as bool? ?? false,
      breakKeepBeginning: json['breakKeepBeginning'] as int? ?? 1,
      breakKeepEnd: json['breakKeepEnd'] as int? ?? 5,
      audioMode: json['audioMode'] as String? ?? 'original',
      playbackMode: json['playbackMode'] as String? ?? 'sequential',
      sourceSelection:
          (json['sourceSelection'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v as String),
          ) ??
          {},
      volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
      muted: json['muted'] as bool? ?? false,
    );
  }

  static ParticipantPermissions _permissionsFromJson(
    Map<String, dynamic> json,
  ) {
    bool b(String key, bool fallback) => json[key] as bool? ?? fallback;
    // Missing fields fall back to true (the room default semantics).
    return ParticipantPermissions(
      canAddToQueue: b('canAddToQueue', true),
      canViewLibrary: b('canViewLibrary', true),
      canViewPlaylists: b('canViewPlaylists', true),
      canControlPlayback: b('canControlPlayback', true),
      canSkip: b('canSkip', true),
      canSeek: b('canSeek', true),
      canRemoveFromQueue: b('canRemoveFromQueue', true),
      canRearrangeQueue: b('canRearrangeQueue', true),
      canShuffleQueue: b('canShuffleQueue', true),
      canUseRemoveAfterPlay: b('canUseRemoveAfterPlay', true),
      canProvideLibrary: b('canProvideLibrary', false),
    );
  }
}

/// Extension adding copyWith to FRB RoomSettings.
extension RoomSettingsCopyWith on RoomSettings {
  RoomSettings copyWith({
    LyricsMode? lyricsMode,
    DisplayMode? displayMode,
    bool? enableLyricsProgress,
    PlaybackDeviceRouting? playbackDeviceRouting,
    ParticipantPermissions? defaultParticipantPermissions,
    String? activeQueueId,
    double? countdownDotSize,
    int? countdownThreshold,
    int? countdownDisplaySeconds,
    int? nextLyricPreviewThreshold,
    int? lyricFadeDelay,
    bool? skipIntro,
    bool? skipBridge,
    bool? skipOutro,
    int? breakKeepBeginning,
    int? breakKeepEnd,
    String? audioMode,
    String? playbackMode,
    Map<String, String>? sourceSelection,
    double? volume,
    bool? muted,
    String? lyricFontFamily,
    GuestContentPolicy? guestContentPolicy,
  }) {
    return RoomSettings(
      lyricsMode: lyricsMode ?? this.lyricsMode,
      displayMode: displayMode ?? this.displayMode,
      enableLyricsProgress: enableLyricsProgress ?? this.enableLyricsProgress,
      playbackDeviceRouting:
          playbackDeviceRouting ?? this.playbackDeviceRouting,
      defaultParticipantPermissions:
          defaultParticipantPermissions ?? this.defaultParticipantPermissions,
      activeQueueId: activeQueueId ?? this.activeQueueId,
      countdownDotSize: countdownDotSize ?? this.countdownDotSize,
      countdownThreshold: countdownThreshold ?? this.countdownThreshold,
      countdownDisplaySeconds:
          countdownDisplaySeconds ?? this.countdownDisplaySeconds,
      nextLyricPreviewThreshold:
          nextLyricPreviewThreshold ?? this.nextLyricPreviewThreshold,
      lyricFadeDelay: lyricFadeDelay ?? this.lyricFadeDelay,
      lyricFontFamily: resolveLyricFontFamily(
        lyricFontFamily ?? this.lyricFontFamily,
      ),
      skipIntro: skipIntro ?? this.skipIntro,
      skipBridge: skipBridge ?? this.skipBridge,
      skipOutro: skipOutro ?? this.skipOutro,
      breakKeepBeginning: breakKeepBeginning ?? this.breakKeepBeginning,
      breakKeepEnd: breakKeepEnd ?? this.breakKeepEnd,
      audioMode: audioMode ?? this.audioMode,
      playbackMode: playbackMode ?? this.playbackMode,
      sourceSelection: sourceSelection ?? this.sourceSelection,
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
      guestContentPolicy: guestContentPolicy ?? this.guestContentPolicy,
    );
  }
}

/// Extension adding copyWith to FRB ParticipantPermissions.
extension ParticipantPermissionsCopyWith on ParticipantPermissions {
  ParticipantPermissions copyWith({
    bool? canAddToQueue,
    bool? canViewLibrary,
    bool? canViewPlaylists,
    bool? canControlPlayback,
    bool? canSkip,
    bool? canSeek,
    bool? canRemoveFromQueue,
    bool? canRearrangeQueue,
    bool? canShuffleQueue,
    bool? canUseRemoveAfterPlay,
    bool? canProvideLibrary,
  }) {
    return ParticipantPermissions(
      canAddToQueue: canAddToQueue ?? this.canAddToQueue,
      canViewLibrary: canViewLibrary ?? this.canViewLibrary,
      canViewPlaylists: canViewPlaylists ?? this.canViewPlaylists,
      canControlPlayback: canControlPlayback ?? this.canControlPlayback,
      canSkip: canSkip ?? this.canSkip,
      canSeek: canSeek ?? this.canSeek,
      canRemoveFromQueue: canRemoveFromQueue ?? this.canRemoveFromQueue,
      canRearrangeQueue: canRearrangeQueue ?? this.canRearrangeQueue,
      canShuffleQueue: canShuffleQueue ?? this.canShuffleQueue,
      canUseRemoveAfterPlay:
          canUseRemoveAfterPlay ?? this.canUseRemoveAfterPlay,
      canProvideLibrary: canProvideLibrary ?? this.canProvideLibrary,
    );
  }
}

/// Extension adding copyWith to FRB PlaybackDeviceRouting.
extension PlaybackDeviceRoutingCopyWith on PlaybackDeviceRouting {
  PlaybackDeviceRouting copyWith({
    PlaybackRoutingMode? mode,
    List<String>? customDeviceIds,
  }) {
    return PlaybackDeviceRouting(
      mode: mode ?? this.mode,
      customDeviceIds: customDeviceIds ?? this.customDeviceIds,
    );
  }
}

/// Extension adding copyWith to FRB RoomParticipant.
extension RoomParticipantCopyWith on RoomParticipant {
  RoomParticipant copyWith({
    String? deviceId,
    String? deviceName,
    RoomRole? role,
    ParticipantPermissions? permissions,
  }) {
    return RoomParticipant(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      role: role ?? this.role,
      permissions: permissions ?? this.permissions,
    );
  }

  bool get isHost => role == RoomRole.host;
}

/// Convenience constructor for Room with defaults.
Room createRoom({
  required String id,
  required String name,
  bool isShared = false,
  RoomSettings? settings,
  int? port,
}) {
  return Room(
    id: id,
    name: name,
    isShared: isShared,
    settings:
        settings ??
        const RoomSettings(
          lyricsMode: LyricsMode.off,
          displayMode: DisplayMode.enabled,
          enableLyricsProgress: false,
          playbackDeviceRouting: PlaybackDeviceRouting(
            mode: PlaybackRoutingMode.hostOnly,
            customDeviceIds: [],
          ),
          defaultParticipantPermissions: ParticipantPermissions(
            canAddToQueue: true,
            canViewLibrary: true,
            canViewPlaylists: true,
            canControlPlayback: true,
            canSkip: true,
            canSeek: true,
            canRemoveFromQueue: true,
            canRearrangeQueue: true,
            canShuffleQueue: true,
            canUseRemoveAfterPlay: true,
            canProvideLibrary: false,
          ),
          guestContentPolicy: GuestContentPolicy.disabled,
          countdownDotSize: 20.0,
          countdownThreshold: 5,
          countdownDisplaySeconds: 3,
          nextLyricPreviewThreshold: 10,
          lyricFadeDelay: 3,
          lyricFontFamily: kBundledLyricFontFamily,
          skipIntro: false,
          skipBridge: false,
          skipOutro: false,
          breakKeepBeginning: 1,
          breakKeepEnd: 5,
          audioMode: 'original',
          playbackMode: 'sequential',
          sourceSelection: {},
          volume: 1.0,
          muted: false,
        ),
    port: port,
  );
}
