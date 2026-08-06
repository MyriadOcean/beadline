import 'sharing_session.dart';

/// Compute a hash for a list of JSON maps.
int _hashJsonList(List<Map<String, dynamic>> list) {
  return Object.hashAll(
    list.map(
      (m) => Object.hashAll(m.entries.map((e) => Object.hash(e.key, e.value))),
    ),
  );
}

/// Base class for all sharing protocol messages.
///
/// Every message is a JSON object with a `type` field that identifies the
/// message kind. The [fromJson] factory switches on `type` to construct
/// the appropriate variant. Unrecognized types return `null` so that
/// clients can gracefully ignore unknown messages (Requirement 12.4).
sealed class SharingMessage {
  const SharingMessage();

  /// The message type discriminator included in every JSON payload.
  String get type;

  /// Serialize this message to a JSON-compatible map.
  Map<String, dynamic> toJson();

  /// Deserialize a [SharingMessage] from a JSON map.
  ///
  /// Returns `null` if the `type` field is missing or unrecognized,
  /// allowing callers to ignore unknown message types gracefully.
  static SharingMessage? fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String?;
    if (type == null) return null;
    switch (type) {
      case HandshakeRequest.messageType:
        return HandshakeRequest.fromJson(json);
      case HandshakeAck.messageType:
        return HandshakeAck.fromJson(json);
      case ConnectionDenied.messageType:
        return ConnectionDenied.fromJson(json);
      case CatalogRequest.messageType:
        return CatalogRequest.fromJson(json);
      case QueueRequest.messageType:
        return QueueRequest.fromJson(json);
      case PlaybackRequest.messageType:
        return PlaybackRequest.fromJson(json);
      case CatalogResponse.messageType:
        return CatalogResponse.fromJson(json);
      case CatalogUpdate.messageType:
        return CatalogUpdate.fromJson(json);
      case QueueChange.messageType:
        return QueueChange.fromJson(json);
      case QueueSync.messageType:
        return QueueSync.fromJson(json);
      case PlaybackSync.messageType:
        return PlaybackSync.fromJson(json);
      case CastStatusSync.messageType:
        return CastStatusSync.fromJson(json);
      case PlaybackAction.messageType:
        return PlaybackAction.fromJson(json);
      case Heartbeat.messageType:
        return Heartbeat.fromJson(json);
      case HeartbeatAck.messageType:
        return HeartbeatAck.fromJson(json);
      case SessionModeChange.messageType:
        return SessionModeChange.fromJson(json);
      case RoomSettingsBroadcast.messageType:
        return RoomSettingsBroadcast.fromJson(json);
      case SettingsChange.messageType:
        return SettingsChange.fromJson(json);
      case PermissionsUpdate.messageType:
        return PermissionsUpdate.fromJson(json);
      case PlaybackRoutingUpdate.messageType:
        return PlaybackRoutingUpdate.fromJson(json);
      case ParticipantJoined.messageType:
        return ParticipantJoined.fromJson(json);
      case ParticipantLeft.messageType:
        return ParticipantLeft.fromJson(json);
      case ParticipantList.messageType:
        return ParticipantList.fromJson(json);
      default:
        return null;
    }
  }
}

/// Sent by a client to initiate a sharing session.
///
/// Includes the protocol [version] for compatibility negotiation,
/// plus the connecting device's identity. [accessCode] is the room
/// credential (plaintext on the wire, sent once; the server only ever
/// stores/compares its salted hash).
class HandshakeRequest extends SharingMessage {
  const HandshakeRequest({
    required this.version,
    required this.deviceName,
    required this.deviceId,
    this.accessCode,
  });

  factory HandshakeRequest.fromJson(Map<String, dynamic> json) {
    return HandshakeRequest(
      version: json['version'] as String,
      deviceName: json['deviceName'] as String,
      deviceId: json['deviceId'] as String,
      accessCode: json['accessCode'] as String?,
    );
  }

  static const messageType = 'handshake_request';

  /// Protocol version string (e.g. "1.0").
  final String version;

  /// Human-readable name of the connecting device.
  final String deviceName;

  /// Unique identifier of the connecting device.
  final String deviceId;

  /// Room access code credential, or null when the room is open.
  final String? accessCode;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'version': version,
    'deviceName': deviceName,
    'deviceId': deviceId,
    if (accessCode != null) 'accessCode': accessCode,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HandshakeRequest &&
          runtimeType == other.runtimeType &&
          version == other.version &&
          deviceName == other.deviceName &&
          deviceId == other.deviceId &&
          accessCode == other.accessCode;

  @override
  int get hashCode => Object.hash(version, deviceName, deviceId, accessCode);

  @override
  String toString() =>
      'HandshakeRequest('
      'version: $version, '
      'deviceName: $deviceName, '
      'deviceId: $deviceId, '
      'accessCode: ${accessCode == null ? 'null' : '***'})';
}

/// Sent by the server to acknowledge a successful handshake.
///
/// Contains the assigned [sessionToken] and the server's protocol [version].
class HandshakeAck extends SharingMessage {
  const HandshakeAck({
    required this.version,
    required this.sessionToken,
    this.hostName = '',
  });

  factory HandshakeAck.fromJson(Map<String, dynamic> json) {
    return HandshakeAck(
      version: json['version'] as String,
      sessionToken: json['sessionToken'] as String,
      hostName: json['hostName'] as String? ?? '',
    );
  }

  static const messageType = 'handshake_ack';

  /// Protocol version string (e.g. "1.0").
  final String version;

  /// Session token assigned by the server for this connection.
  final String sessionToken;

  /// Host's device name.
  final String hostName;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'version': version,
    'sessionToken': sessionToken,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HandshakeAck &&
          runtimeType == other.runtimeType &&
          version == other.version &&
          sessionToken == other.sessionToken;

  @override
  int get hashCode => Object.hash(version, sessionToken);

  @override
  String toString() =>
      'HandshakeAck('
      'version: $version, '
      'sessionToken: $sessionToken)';
}

/// Sent by the server when a connection is denied.
class ConnectionDenied extends SharingMessage {
  const ConnectionDenied({required this.reason});

  factory ConnectionDenied.fromJson(Map<String, dynamic> json) {
    return ConnectionDenied(reason: json['reason'] as String);
  }

  static const messageType = 'connection_denied';

  /// Human-readable reason for the denial (e.g. "access_denied",
  /// "incompatible_version").
  final String reason;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType, 'reason': reason};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionDenied &&
          runtimeType == other.runtimeType &&
          reason == other.reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'ConnectionDenied(reason: $reason)';
}

/// Sent by a client to request the server's shared catalog.
class CatalogRequest extends SharingMessage {
  const CatalogRequest();

  // ignore: avoid_unused_constructor_parameters
  factory CatalogRequest.fromJson(Map<String, dynamic> _) {
    return const CatalogRequest();
  }

  static const messageType = 'catalog_request';

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogRequest && runtimeType == other.runtimeType;

  @override
  int get hashCode => messageType.hashCode;

  @override
  String toString() => 'CatalogRequest()';
}

/// Sent by a client to request the server's current queue snapshot
/// (after the join snapshot, e.g. on reconnect or when the queue panel
/// activates).
class QueueRequest extends SharingMessage {
  const QueueRequest();

  // ignore: avoid_unused_constructor_parameters
  factory QueueRequest.fromJson(Map<String, dynamic> _) {
    return const QueueRequest();
  }

  static const messageType = 'queue_request';

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueueRequest && runtimeType == other.runtimeType;

  @override
  int get hashCode => messageType.hashCode;

  @override
  String toString() => 'QueueRequest()';
}

/// Sent by a client to request the server's current playback snapshot.
/// The server answers from its stored state — or with an explicit empty
/// sync when the host has never pushed playback — so a guest learns the
/// playback state (or that nothing is playing) right after joining.
class PlaybackRequest extends SharingMessage {
  const PlaybackRequest();

  // ignore: avoid_unused_constructor_parameters
  factory PlaybackRequest.fromJson(Map<String, dynamic> _) {
    return const PlaybackRequest();
  }

  static const messageType = 'playback_request';

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackRequest && runtimeType == other.runtimeType;

  @override
  int get hashCode => messageType.hashCode;

  @override
  String toString() => 'PlaybackRequest()';
}

/// Sent by the server in response to a [CatalogRequest].
///
/// Contains the list of shared Song Units as JSON maps.
class CatalogResponse extends SharingMessage {
  const CatalogResponse({required this.songUnits});

  factory CatalogResponse.fromJson(Map<String, dynamic> json) {
    return CatalogResponse(
      songUnits: (json['songUnits'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }

  static const messageType = 'catalog_response';

  /// The shared Song Units, each as a JSON-compatible map.
  final List<Map<String, dynamic>> songUnits;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'songUnits': songUnits,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogResponse &&
          runtimeType == other.runtimeType &&
          _listOfMapsEquals(songUnits, other.songUnits);

  @override
  int get hashCode => _hashJsonList(songUnits);

  @override
  String toString() =>
      'CatalogResponse(songUnits: [${songUnits.length} items])';

  static bool _listOfMapsEquals(
    List<Map<String, dynamic>> a,
    List<Map<String, dynamic>> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_mapEquals(a[i], b[i])) return false;
    }
    return true;
  }

  static bool _mapEquals(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || a[key] != b[key]) return false;
    }
    return true;
  }
}

/// Sent by the server when the shared catalog changes (e.g. permission update).
class CatalogUpdate extends SharingMessage {
  const CatalogUpdate({required this.songUnits});

  factory CatalogUpdate.fromJson(Map<String, dynamic> json) {
    return CatalogUpdate(
      songUnits: (json['songUnits'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }

  static const messageType = 'catalog_update';

  /// The updated list of shared Song Units.
  final List<Map<String, dynamic>> songUnits;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'songUnits': songUnits,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogUpdate &&
          runtimeType == other.runtimeType &&
          CatalogResponse._listOfMapsEquals(songUnits, other.songUnits);

  @override
  int get hashCode => _hashJsonList(songUnits);

  @override
  String toString() => 'CatalogUpdate(songUnits: [${songUnits.length} items])';
}

/// The kind of queue modification.
enum QueueChangeAction {
  add,
  remove,
  reorder,
  switchQueue,
  shuffle,
  clear,
  deduplicate,
  toggleRemoveAfterPlay,
}

/// Sent when a shared queue is modified (add, remove, reorder).
class QueueChange extends SharingMessage {
  const QueueChange({
    required this.queueId,
    required this.action,
    required this.entries,
    required this.timestamp,
  });

  factory QueueChange.fromJson(Map<String, dynamic> json) {
    return QueueChange(
      queueId: json['queueId'] as String,
      action: QueueChangeAction.values.byName(json['action'] as String),
      entries: (json['entries'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      timestamp: json['timestamp'] as String,
    );
  }

  static const messageType = 'queue_change';

  /// The ID of the shared queue being modified.
  final String queueId;

  /// The kind of modification.
  final QueueChangeAction action;

  /// The affected queue entries as JSON maps.
  final List<Map<String, dynamic>> entries;

  /// Server-assigned timestamp for conflict resolution (ISO 8601).
  final String timestamp;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'queueId': queueId,
    'action': action.name,
    'entries': entries,
    'timestamp': timestamp,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueueChange &&
          runtimeType == other.runtimeType &&
          queueId == other.queueId &&
          action == other.action &&
          CatalogResponse._listOfMapsEquals(entries, other.entries) &&
          timestamp == other.timestamp;

  @override
  int get hashCode =>
      Object.hash(queueId, action, _hashJsonList(entries), timestamp);

  @override
  String toString() =>
      'QueueChange('
      'queueId: $queueId, '
      'action: $action, '
      'entries: [${entries.length} items], '
      'timestamp: $timestamp)';
}

/// Sent by the server to synchronize the full queue state.
class QueueSync extends SharingMessage {
  const QueueSync({
    required this.queueId,
    required this.entries,
    this.queues = const [],
    this.removeAfterPlay,
  });

  factory QueueSync.fromJson(Map<String, dynamic> json) {
    return QueueSync(
      queueId: json['queueId'] as String,
      entries: (json['entries'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      queues: (json['queueList'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      removeAfterPlay: json['removeAfterPlay'] as bool?,
    );
  }

  static const messageType = 'queue_sync';

  /// The ID of the shared queue.
  final String queueId;

  /// The complete ordered list of queue entries.
  final List<Map<String, dynamic>> entries;

  /// The host's queues as `{id, name, itemCount, isActive}` maps (guests use
  /// this to list and switch queues). Empty when the host did not attach it.
  final List<Map<String, dynamic>> queues;

  /// The host's remove-after-play setting for the active queue, so guests
  /// mirror the toggle. Null when the host did not attach it.
  final bool? removeAfterPlay;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'queueId': queueId,
    'entries': entries,
    if (queues.isNotEmpty) 'queueList': queues,
    if (removeAfterPlay != null) 'removeAfterPlay': removeAfterPlay,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueueSync &&
          runtimeType == other.runtimeType &&
          queueId == other.queueId &&
          CatalogResponse._listOfMapsEquals(entries, other.entries) &&
          removeAfterPlay == other.removeAfterPlay;

  @override
  int get hashCode =>
      Object.hash(queueId, _hashJsonList(entries), removeAfterPlay);

  @override
  String toString() =>
      'QueueSync(queueId: $queueId, entries: [${entries.length} items])';
}

/// Sent by the server to synchronize playback state across participants.
class PlaybackSync extends SharingMessage {
  const PlaybackSync({
    required this.songUnitId,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.queueIndex,
    required this.timestamp,
  });

  factory PlaybackSync.fromJson(Map<String, dynamic> json) {
    return PlaybackSync(
      songUnitId: json['songUnitId'] as String,
      positionMs: json['positionMs'] as int,
      durationMs: json['durationMs'] as int? ?? 0,
      isPlaying: json['isPlaying'] as bool,
      queueIndex: json['queueIndex'] as int? ?? -1,
      timestamp: json['timestamp'] as String,
    );
  }

  static const messageType = 'playback_sync';

  /// The Song Unit currently being played.
  final String songUnitId;

  /// Current playback position in milliseconds.
  final int positionMs;

  /// Total duration of the current song in milliseconds.
  final int durationMs;

  /// Whether playback is active.
  final bool isPlaying;

  /// The index of the current song in the host's queue.
  final int queueIndex;

  /// Server timestamp for this sync state (ISO 8601).
  final String timestamp;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'songUnitId': songUnitId,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'isPlaying': isPlaying,
    'queueIndex': queueIndex,
    'timestamp': timestamp,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackSync &&
          runtimeType == other.runtimeType &&
          songUnitId == other.songUnitId &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          isPlaying == other.isPlaying &&
          queueIndex == other.queueIndex &&
          timestamp == other.timestamp;

  @override
  int get hashCode => Object.hash(songUnitId, positionMs, isPlaying, timestamp);

  @override
  String toString() =>
      'PlaybackSync('
      'songUnitId: $songUnitId, '
      'positionMs: $positionMs, '
      'isPlaying: $isPlaying, '
      'timestamp: $timestamp)';
}

/// Broadcast from host to guests mirroring the host's cast session
/// (`CastStatusSnapshot` in `beadline-cast`), so a guest's UI can show
/// "host is casting" with the same phase/position the host sees. `phase`
/// carries the `CastPhase` variant name (camelCase, e.g. `"playing"`),
/// `playerState` the `CastPlayerState` variant name (SCREAMING_SNAKE_CASE,
/// e.g. `"PLAYING"`), both as opaque strings — guests only display them.
class CastStatusSync extends SharingMessage {
  const CastStatusSync({
    required this.active,
    this.deviceName,
    required this.phase,
    this.playerState,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.timestamp,
  });

  factory CastStatusSync.fromJson(Map<String, dynamic> json) {
    return CastStatusSync(
      active: json['active'] as bool,
      deviceName: json['deviceName'] as String?,
      phase: json['phase'] as String? ?? 'idle',
      playerState: json['playerState'] as String?,
      positionMs: json['positionMs'] as int? ?? 0,
      durationMs: json['durationMs'] as int? ?? 0,
      isPlaying: json['isPlaying'] as bool? ?? false,
      timestamp: json['timestamp'] as String? ?? '',
    );
  }

  static const messageType = 'cast_status_sync';

  /// Whether the host currently has an active cast session.
  final bool active;

  /// Friendly name of the cast device (null while idle).
  final String? deviceName;

  /// `CastPhase` variant name (camelCase, e.g. `"playing"`, `"buffering"`).
  final String phase;

  /// `CastPlayerState` variant name (SCREAMING_SNAKE_CASE), null while idle.
  final String? playerState;

  /// Cast session position in milliseconds.
  final int positionMs;

  /// Cast media duration in milliseconds.
  final int durationMs;

  /// Whether the TV is playing.
  final bool isPlaying;

  /// Server timestamp (ISO 8601).
  final String timestamp;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'active': active,
    if (deviceName != null) 'deviceName': deviceName,
    'phase': phase,
    if (playerState != null) 'playerState': playerState,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'isPlaying': isPlaying,
    'timestamp': timestamp,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CastStatusSync &&
          runtimeType == other.runtimeType &&
          active == other.active &&
          deviceName == other.deviceName &&
          phase == other.phase &&
          playerState == other.playerState &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          isPlaying == other.isPlaying &&
          timestamp == other.timestamp;

  @override
  int get hashCode => Object.hash(
    active,
    deviceName,
    phase,
    playerState,
    positionMs,
    durationMs,
    isPlaying,
    timestamp,
  );

  @override
  String toString() =>
      'CastStatusSync('
      'active: $active, '
      'deviceName: $deviceName, '
      'phase: $phase, '
      'positionMs: $positionMs, '
      'isPlaying: $isPlaying)';
}

/// The kind of playback action a participant can trigger.
enum PlaybackActionType { play, pause, seek, next, previous }

/// Sent by a participant to trigger a playback action.
class PlaybackAction extends SharingMessage {
  const PlaybackAction({
    required this.action,
    this.positionMs,
    this.songUnitId,
    this.queueIndex,
  });

  factory PlaybackAction.fromJson(Map<String, dynamic> json) {
    return PlaybackAction(
      action: PlaybackActionType.values.byName(json['action'] as String),
      positionMs: json['positionMs'] as int?,
      songUnitId: json['songUnitId'] as String?,
      queueIndex: json['queueIndex'] as int?,
    );
  }

  static const messageType = 'playback_action';

  /// The playback action to perform.
  final PlaybackActionType action;

  /// Target position in milliseconds (used for [PlaybackActionType.seek]).
  final int? positionMs;

  /// Song unit ID (used for [PlaybackActionType.play] to identify which song).
  final String? songUnitId;

  /// Exact queue index (used for [PlaybackActionType.play] to resolve duplicate songs).
  final int? queueIndex;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'action': action.name,
    if (positionMs != null) 'positionMs': positionMs,
    if (songUnitId != null) 'songUnitId': songUnitId,
    if (queueIndex != null) 'queueIndex': queueIndex,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackAction &&
          runtimeType == other.runtimeType &&
          action == other.action &&
          positionMs == other.positionMs &&
          songUnitId == other.songUnitId;

  @override
  int get hashCode => Object.hash(action, positionMs, songUnitId);

  @override
  String toString() =>
      'PlaybackAction('
      'action: $action, '
      'positionMs: $positionMs, '
      'songUnitId: $songUnitId)';
}

/// Sent periodically by the server to detect stale connections.
class Heartbeat extends SharingMessage {
  const Heartbeat({required this.timestamp});

  factory Heartbeat.fromJson(Map<String, dynamic> json) {
    return Heartbeat(timestamp: json['timestamp'] as String);
  }

  static const messageType = 'heartbeat';

  /// Server timestamp (ISO 8601).
  final String timestamp;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'timestamp': timestamp,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Heartbeat &&
          runtimeType == other.runtimeType &&
          timestamp == other.timestamp;

  @override
  int get hashCode => timestamp.hashCode;

  @override
  String toString() => 'Heartbeat(timestamp: $timestamp)';
}

/// Sent by a client in response to a [Heartbeat].
class HeartbeatAck extends SharingMessage {
  const HeartbeatAck({required this.timestamp});

  factory HeartbeatAck.fromJson(Map<String, dynamic> json) {
    return HeartbeatAck(timestamp: json['timestamp'] as String);
  }

  static const messageType = 'heartbeat_ack';

  /// The timestamp from the original [Heartbeat] being acknowledged.
  final String timestamp;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'timestamp': timestamp,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeartbeatAck &&
          runtimeType == other.runtimeType &&
          timestamp == other.timestamp;

  @override
  int get hashCode => timestamp.hashCode;

  @override
  String toString() => 'HeartbeatAck(timestamp: $timestamp)';
}

/// Sent by the server when the session mode changes.
class SessionModeChange extends SharingMessage {
  const SessionModeChange({required this.mode});

  factory SessionModeChange.fromJson(Map<String, dynamic> json) {
    return SessionModeChange(
      mode: SessionMode.values.byName(json['mode'] as String),
    );
  }

  static const messageType = 'session_mode_change';

  /// The new session mode.
  final SessionMode mode;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType, 'mode': mode.name};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SessionModeChange &&
          runtimeType == other.runtimeType &&
          mode == other.mode;

  @override
  int get hashCode => mode.hashCode;

  @override
  String toString() => 'SessionModeChange(mode: $mode)';
}

// =============================================================================
// Room-related messages
// =============================================================================

/// Sent by the host to all participants when room settings change.
class RoomSettingsBroadcast extends SharingMessage {
  const RoomSettingsBroadcast({required this.settingsJson});

  factory RoomSettingsBroadcast.fromJson(Map<String, dynamic> json) {
    return RoomSettingsBroadcast(
      settingsJson: json['settings'] as Map<String, dynamic>,
    );
  }

  static const messageType = 'room_settings';

  final Map<String, dynamic> settingsJson;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'settings': settingsJson,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoomSettingsBroadcast && runtimeType == other.runtimeType;

  @override
  int get hashCode => type.hashCode;

  @override
  String toString() => 'RoomSettingsBroadcast()';
}

/// Sent by the host to update a participant's permissions.
class SettingsChange extends SharingMessage {
  const SettingsChange({required this.settingsJson});

  factory SettingsChange.fromJson(Map<String, dynamic> json) {
    return SettingsChange(
      settingsJson: json['settings'] as Map<String, dynamic>,
    );
  }

  static const messageType = 'settings_change';

  final Map<String, dynamic> settingsJson;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'settings': settingsJson,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SettingsChange;

  @override
  int get hashCode => type.hashCode;

  @override
  String toString() => 'SettingsChange()';
}

/// Sent by the host to update a participant's permissions.
class PermissionsUpdate extends SharingMessage {
  const PermissionsUpdate({
    required this.deviceId,
    required this.permissionsJson,
  });

  factory PermissionsUpdate.fromJson(Map<String, dynamic> json) {
    return PermissionsUpdate(
      deviceId: json['deviceId'] as String,
      permissionsJson: json['permissions'] as Map<String, dynamic>,
    );
  }

  static const messageType = 'permissions_update';

  final String deviceId;
  final Map<String, dynamic> permissionsJson;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'deviceId': deviceId,
    'permissions': permissionsJson,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PermissionsUpdate &&
          runtimeType == other.runtimeType &&
          deviceId == other.deviceId;

  @override
  int get hashCode => deviceId.hashCode;

  @override
  String toString() => 'PermissionsUpdate(deviceId: $deviceId)';
}

/// Sent by the host when playback device routing changes.
class PlaybackRoutingUpdate extends SharingMessage {
  const PlaybackRoutingUpdate({required this.routingJson});

  factory PlaybackRoutingUpdate.fromJson(Map<String, dynamic> json) {
    return PlaybackRoutingUpdate(
      routingJson: json['routing'] as Map<String, dynamic>,
    );
  }

  static const messageType = 'playback_routing_update';

  final Map<String, dynamic> routingJson;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'routing': routingJson,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackRoutingUpdate && runtimeType == other.runtimeType;

  @override
  int get hashCode => type.hashCode;

  @override
  String toString() => 'PlaybackRoutingUpdate()';
}

/// Sent to all participants when someone joins.
class ParticipantJoined extends SharingMessage {
  const ParticipantJoined({required this.deviceId, required this.deviceName});

  factory ParticipantJoined.fromJson(Map<String, dynamic> json) {
    return ParticipantJoined(
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
    );
  }

  static const messageType = 'participant_joined';

  final String deviceId;
  final String deviceName;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'deviceId': deviceId,
    'deviceName': deviceName,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParticipantJoined &&
          runtimeType == other.runtimeType &&
          deviceId == other.deviceId;

  @override
  int get hashCode => deviceId.hashCode;

  @override
  String toString() =>
      'ParticipantJoined(deviceId: $deviceId, deviceName: $deviceName)';
}

/// Sent to all participants when someone leaves.
class ParticipantLeft extends SharingMessage {
  const ParticipantLeft({required this.deviceId});

  factory ParticipantLeft.fromJson(Map<String, dynamic> json) {
    return ParticipantLeft(deviceId: json['deviceId'] as String);
  }

  static const messageType = 'participant_left';

  final String deviceId;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {'type': messageType, 'deviceId': deviceId};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParticipantLeft &&
          runtimeType == other.runtimeType &&
          deviceId == other.deviceId;

  @override
  int get hashCode => deviceId.hashCode;

  @override
  String toString() => 'ParticipantLeft(deviceId: $deviceId)';
}

/// Full participant list sent to a newly joined participant.
class ParticipantList extends SharingMessage {
  const ParticipantList({required this.participantsJson});

  factory ParticipantList.fromJson(Map<String, dynamic> json) {
    return ParticipantList(
      participantsJson: (json['participants'] as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }

  static const messageType = 'participant_list';

  final List<Map<String, dynamic>> participantsJson;

  @override
  String get type => messageType;

  @override
  Map<String, dynamic> toJson() => {
    'type': messageType,
    'participants': participantsJson,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParticipantList && runtimeType == other.runtimeType;

  @override
  int get hashCode => type.hashCode;

  @override
  String toString() =>
      'ParticipantList(participants: [${participantsJson.length}])';
}
