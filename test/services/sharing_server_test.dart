import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/beadline_url.dart';
import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/sharing_permissions.dart';
import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/models/sharing_session.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/services/sharing_server.dart';
import 'package:beadline/services/sharing_settings_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stub [SettingsStorage] that uses a temporary directory for persistence.
class _TestSettingsStorage extends SettingsStorage {
  _TestSettingsStorage(this._directory);

  final Directory _directory;

  @override
  Future<AppSettings> loadSettings() async => AppSettings.defaults();

  @override
  Future<void> saveSettings(AppSettings settings) async {}

  @override
  Future<String> getSettingsDirectoryPath() async => _directory.path;
}

/// Wraps a [WebSocket] with a message queue so that multiple reads work.
class _TestClient {
  _TestClient(this._ws) {
    _ws.listen(
      (data) {
        try {
          final json = jsonDecode(data as String) as Map<String, dynamic>;
          final msg = SharingMessage.fromJson(json);
          if (msg != null) _messages.add(msg);
        } catch (_) {
          // Ignore malformed messages in tests.
        }
      },
      onDone: () => _done = true,
    );
  }

  final WebSocket _ws;
  final List<SharingMessage> _messages = [];
  bool _done = false;

  /// Send a [SharingMessage] to the server.
  void send(SharingMessage message) {
    _ws.add(jsonEncode(message.toJson()));
  }

  /// Wait for the next message, with a timeout.
  Future<SharingMessage> nextMessage({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_messages.isEmpty && !_done) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('No message received within $timeout');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (_messages.isEmpty) {
      throw StateError('WebSocket closed without receiving a message');
    }
    return _messages.removeAt(0);
  }

  Future<void> close() async {
    await _ws.close();
  }
}

void main() {
  group('SharingServer', () {
    late SharingServer server;
    late SharingSettingsManager settingsManager;
    late Directory tempDir;

    setUp(() async {
      tempDir =
          await Directory.systemTemp.createTemp('sharing_server_test_');
      settingsManager = SharingSettingsManager(_TestSettingsStorage(tempDir));
      server = SharingServer(settingsManager: settingsManager);
    });

    tearDown(() async {
      await server.stop();
      server.dispose();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    /// Connect to the server and send a handshake, returning a [_TestClient].
    Future<_TestClient> connectClient(
      String deviceName,
      String deviceId,
    ) async {
      final port = BeadlineUrl.parse(server.beadlineUrl!).port;
      final ws = await WebSocket.connect('ws://127.0.0.1:$port');
      final client = _TestClient(ws)
        ..send(HandshakeRequest(
          version: protocolVersion,
          deviceName: deviceName,
          deviceId: deviceId,
        ));
      return client;
    }

    // -----------------------------------------------------------------------
    // Lifecycle
    // -----------------------------------------------------------------------
    group('lifecycle', () {
      test('isRunning is false before start', () {
        expect(server.isRunning, isFalse);
        expect(server.beadlineUrl, isNull);
      });

      test('start binds to the given port', () async {
        await server.start(port: 0);
        expect(server.isRunning, isTrue);
        expect(server.beadlineUrl, isNotNull);
        expect(server.beadlineUrl, startsWith('beadline://'));
      });

      test('stop shuts down the server', () async {
        await server.start(port: 0);
        await server.stop();
        expect(server.isRunning, isFalse);
        expect(server.beadlineUrl, isNull);
      });

      test('start is idempotent when already running', () async {
        await server.start(port: 0);
        final firstUrl = server.beadlineUrl;
        await server.start(port: 0); // should be a no-op
        expect(server.beadlineUrl, equals(firstUrl));
      });

      test('stop is safe when not running', () async {
        await server.stop(); // should not throw
        expect(server.isRunning, isFalse);
      });

      test('activeSessions is empty initially', () async {
        await server.start(port: 0);
        expect(server.activeSessions, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Connection approval �?Deny
    // -----------------------------------------------------------------------
    group('connection approval - deny', () {
      test('denies connection when no approval callback is set', () async {
        await server.start(port: 0);

        final events = <SharingServerEvent>[];
        server.events.listen(events.add);

        final client = await connectClient('TestDevice', 'dev-1');
        final response = await client.nextMessage();

        expect(response, isA<ConnectionDenied>());
        expect((response as ConnectionDenied).reason, equals('access_denied'));

        // Wait for event propagation.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(events.whereType<ConnectionDeniedEvent>(), isNotEmpty);

        await client.close();
      });

      test('denies connection when approval callback returns deny', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.deny;

        final client = await connectClient('TestDevice', 'dev-1');
        final response = await client.nextMessage();

        expect(response, isA<ConnectionDenied>());
        expect(server.activeSessions, isEmpty);

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Connection approval �?Allow Once
    // -----------------------------------------------------------------------
    group('connection approval - allow once', () {
      test('approves connection and sends HandshakeAck', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final events = <SharingServerEvent>[];
        server.events.listen(events.add);

        final client = await connectClient('TestDevice', 'dev-1');
        final response = await client.nextMessage();

        expect(response, isA<HandshakeAck>());
        final ack = response as HandshakeAck;
        expect(ack.version, equals(protocolVersion));
        expect(ack.sessionToken, isNotEmpty);

        // Wait for event propagation.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.activeSessions, hasLength(1));
        expect(server.activeSessions.first.deviceName, equals('TestDevice'));
        expect(events.whereType<ClientConnectedEvent>(), isNotEmpty);

        // Allow Once should NOT persist the device.
        final isAllowed = await settingsManager.isDeviceAllowed('dev-1');
        expect(isAllowed, isFalse);

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Connection approval �?Always Allow
    // -----------------------------------------------------------------------
    group('connection approval - always allow', () {
      test('approves and persists device', () async {
        await server.start(port: 0);
        server.onApprovalRequested =
            (_, _) async => ApprovalResult.alwaysAllow;

        final client = await connectClient('TestDevice', 'dev-1');
        final response = await client.nextMessage();

        expect(response, isA<HandshakeAck>());

        // Always Allow should persist the device.
        final isAllowed = await settingsManager.isDeviceAllowed('dev-1');
        expect(isAllowed, isTrue);

        await client.close();
      });

      test('auto-approves already-allowed device without callback', () async {
        // Pre-add device to allowed list.
        await settingsManager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'TestDevice',
        );

        await server.start(port: 0);
        // No approval callback �?should still approve.

        final client = await connectClient('TestDevice', 'dev-1');
        final response = await client.nextMessage();

        expect(response, isA<HandshakeAck>());

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.activeSessions, hasLength(1));

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Session management
    // -----------------------------------------------------------------------
    group('session management', () {
      test('removes session when client disconnects', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final events = <SharingServerEvent>[];
        server.events.listen(events.add);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.activeSessions, hasLength(1));

        await client.close();
        // Wait for disconnect event.
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(server.activeSessions, isEmpty);
        expect(events.whereType<ClientDisconnectedEvent>(), isNotEmpty);
      });

      test('supports multiple concurrent sessions', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextMessage(); // HandshakeAck

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.activeSessions, hasLength(2));

        await client1.close();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(server.activeSessions, hasLength(1));
        expect(server.activeSessions.first.deviceName, equals('Device2'));

        await client2.close();
      });

      test('stop disconnects all clients', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextMessage();

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextMessage();

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.activeSessions, hasLength(2));

        await server.stop();
        expect(server.activeSessions, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Catalog serving
    // -----------------------------------------------------------------------
    group('catalog serving', () {
      test('responds to CatalogRequest with empty list when no provider',
          () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        // Send CatalogRequest.
        client.send(const CatalogRequest());

        final response = await client.nextMessage();
        expect(response, isA<CatalogResponse>());
        expect((response as CatalogResponse).songUnits, isEmpty);

        await client.close();
      });

      test('responds to CatalogRequest with filtered catalog', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        // Set up permissions: only location 'loc-1' is shared.
        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true, 'loc-2': false},
          ),
        );

        // Provide a catalog with Song Units from different locations.
        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
              _makeSongUnit('su-2', 'loc-2'),
              _makeSongUnit('su-3', 'loc-1'),
            ];

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        client.send(const CatalogRequest());

        final response = await client.nextMessage();
        expect(response, isA<CatalogResponse>());
        final catalog = (response as CatalogResponse).songUnits;
        // Only Song Units from loc-1 should be included.
        expect(catalog, hasLength(2));
        final ids = catalog.map((su) => su['id']).toList();
        expect(ids, containsAll(['su-1', 'su-3']));
        expect(ids, isNot(contains('su-2')));

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Heartbeat wiring
    // -----------------------------------------------------------------------
    group('heartbeat', () {
      test('session is created with connected state', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(server.activeSessions, hasLength(1));
        expect(
          server.activeSessions.first.connectionState,
          equals(ConnectionState.connected),
        );

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Session mode changes
    // -----------------------------------------------------------------------
    group('session mode', () {
      test('startListenTogether broadcasts mode change', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await server.startListenTogether();

        final msg = await client.nextMessage();
        expect(msg, isA<SessionModeChange>());
        expect(
          (msg as SessionModeChange).mode,
          equals(SessionMode.listenTogether),
        );

        await client.close();
      });

      test('startKtvSession broadcasts mode change', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await server.startKtvSession();

        final msg = await client.nextMessage();
        expect(msg, isA<SessionModeChange>());
        expect((msg as SessionModeChange).mode, equals(SessionMode.ktv));

        await client.close();
      });

      test('endSessionMode broadcasts normal mode', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await server.startListenTogether();
        await client.nextMessage(); // listenTogether mode change

        await server.endSessionMode();

        final msg = await client.nextMessage();
        expect(msg, isA<SessionModeChange>());
        expect(
          (msg as SessionModeChange).mode,
          equals(SessionMode.normal),
        );

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Broadcast
    // -----------------------------------------------------------------------
    group('broadcast', () {
      test('broadcast sends message to all connected clients', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextMessage(); // HandshakeAck

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));

        server.broadcast(const CatalogUpdate(songUnits: []));

        final msg1 = await client1.nextMessage();
        final msg2 = await client2.nextMessage();

        expect(msg1, isA<CatalogUpdate>());
        expect(msg2, isA<CatalogUpdate>());

        await client1.close();
        await client2.close();
      });
    });

    // -----------------------------------------------------------------------
    // Permission change notification
    // -----------------------------------------------------------------------
    group('permission change notification', () {
      test('notifyPermissionsChanged broadcasts CatalogUpdate to all clients',
          () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        // Set up permissions: only location 'loc-1' is shared.
        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true, 'loc-2': false},
          ),
        );

        // Provide a catalog with Song Units from different locations.
        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
              _makeSongUnit('su-2', 'loc-2'),
              _makeSongUnit('su-3', 'loc-1'),
            ];

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextMessage(); // HandshakeAck

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Trigger permission change notification.
        await server.notifyPermissionsChanged();

        // Both clients should receive a CatalogUpdate with only permitted
        // Song Units.
        final msg1 = await client1.nextMessage();
        final msg2 = await client2.nextMessage();

        expect(msg1, isA<CatalogUpdate>());
        expect(msg2, isA<CatalogUpdate>());

        final update1 = msg1 as CatalogUpdate;
        final update2 = msg2 as CatalogUpdate;

        // Only Song Units from loc-1 should be included.
        expect(update1.songUnits, hasLength(2));
        expect(update2.songUnits, hasLength(2));

        final ids1 = update1.songUnits.map((su) => su['id']).toList();
        expect(ids1, containsAll(['su-1', 'su-3']));
        expect(ids1, isNot(contains('su-2')));
      });

      test('notifyPermissionsChanged sends empty list when no provider',
          () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));

        await server.notifyPermissionsChanged();

        final msg = await client.nextMessage();
        expect(msg, isA<CatalogUpdate>());
        expect((msg as CatalogUpdate).songUnits, isEmpty);

        await client.close();
      });

      test('notifyPermissionsChanged reflects updated permissions', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
              _makeSongUnit('su-2', 'loc-2'),
            ];

        // Initially share both locations.
        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true, 'loc-2': true},
          ),
        );

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextMessage(); // HandshakeAck

        await Future<void>.delayed(const Duration(milliseconds: 50));

        await server.notifyPermissionsChanged();
        final msg1 = await client.nextMessage();
        expect(msg1, isA<CatalogUpdate>());
        expect((msg1 as CatalogUpdate).songUnits, hasLength(2));

        // Now unshare loc-2.
        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true, 'loc-2': false},
          ),
        );

        await server.notifyPermissionsChanged();
        final msg2 = await client.nextMessage();
        expect(msg2, isA<CatalogUpdate>());
        final update = msg2 as CatalogUpdate;
        expect(update.songUnits, hasLength(1));
        expect(update.songUnits.first['id'], equals('su-1'));

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Invalid handshake
    // -----------------------------------------------------------------------
    group('invalid handshake', () {
      test('rejects connection with invalid first message', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final port = BeadlineUrl.parse(server.beadlineUrl!).port;
        final ws = await WebSocket.connect('ws://127.0.0.1:$port');
        final client = _TestClient(ws)
          ..send(const CatalogRequest());

        final response = await client.nextMessage();
        expect(response, isA<ConnectionDenied>());
        expect(
          (response as ConnectionDenied).reason,
          equals('invalid_handshake'),
        );

        await client.close();
      });

      test('rejects connection with malformed JSON', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final port = BeadlineUrl.parse(server.beadlineUrl!).port;
        final ws = await WebSocket.connect('ws://127.0.0.1:$port');

        ws.add('not json at all');

        // The server should send ConnectionDenied and close.
        // Wait for the server to process the malformed message.
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // The server should have closed the connection.
        // We can't easily read the response since the JSON parse failed
        // on the server side. Just verify no session was created.
        expect(server.activeSessions, isEmpty);

        await ws.close();
      });
    });
  });
}

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

/// Create a minimal SongUnit for testing catalog filtering.
SongUnit _makeSongUnit(String id, String locationId) {
  return SongUnit(
    id: id,
    metadata: const Metadata(
      title: 'Test Song',
      artists: [],
      album: '',
      year: 0,
      duration: Duration(seconds: 180),
    ),
    sources: const SourceCollection(),
    preferences: const PlaybackPreferences(),
    libraryLocationId: locationId,
  );
}
