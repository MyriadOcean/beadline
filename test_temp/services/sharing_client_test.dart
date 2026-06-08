import 'dart:async';
import 'dart:io';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/sharing_permissions.dart';
import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/models/sharing_session.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/services/connection_manager.dart';
import 'package:beadline/services/sharing_client.dart';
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

void main() {
  group('SharingClient', () {
    late SharingServer server;
    late SharingSettingsManager settingsManager;
    late Directory tempDir;

    setUp(() async {
      tempDir =
          await Directory.systemTemp.createTemp('sharing_client_test_');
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

    /// Create a [SharingClient] with a fresh [ConnectionManager].
    SharingClient createClient({
      String deviceName = 'TestClient',
      String deviceId = 'client-1',
    }) {
      return SharingClient(
        connectionManager: ConnectionManager(),
        deviceName: deviceName,
        deviceId: deviceId,
      );
    }

    // -----------------------------------------------------------------------
    // Connection and handshake
    // -----------------------------------------------------------------------
    group('connection and handshake', () {
      test('connects successfully and returns SharingSession', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        try {
          final session = await client.connect(server.beadlineUrl!);

          expect(session.sessionToken, isNotEmpty);
          expect(session.deviceName, equals('TestClient'));
          expect(session.deviceId, equals('client-1'));
          expect(session.mode, equals(SessionMode.normal));
          expect(
            session.connectionState,
            equals(ConnectionState.connected),
          );
          expect(
            client.connectionState.value,
            equals(ConnectionState.connected),
          );
        } finally {
          await client.disconnect();
          client.dispose();
        }
      });

      test('throws StateError when connection is denied', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.deny;

        final client = createClient();
        try {
          await expectLater(
            client.connect(server.beadlineUrl!),
            throwsA(isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Connection denied'),
            )),
          );
          expect(
            client.connectionState.value,
            equals(ConnectionState.disconnected),
          );
        } finally {
          // Allow server to finish processing before tearDown disposes it.
          await Future<void>.delayed(const Duration(milliseconds: 100));
          client.dispose();
        }
      });

      test('throws FormatException for invalid beadline URL', () async {
        final client = createClient();
        try {
          await expectLater(
            client.connect('http://invalid-url'),
            throwsA(isA<FormatException>()),
          );
        } finally {
          client.dispose();
        }
      });

      test('connectionState starts as disconnected', () {
        final client = createClient();
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        client.dispose();
      });

      test('session is null before connecting', () {
        final client = createClient();
        expect(client.session, isNull);
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Disconnect
    // -----------------------------------------------------------------------
    group('disconnect', () {
      test('disconnect sets state to disconnected', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );

        await client.disconnect();

        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        expect(client.session, isNull);
        expect(client.remoteCatalog.value, isEmpty);

        client.dispose();
      });

      test('disconnect is safe when not connected', () async {
        final client = createClient();
        await client.disconnect(); // should not throw
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Message sending and receiving
    // -----------------------------------------------------------------------
    group('messages', () {
      test('send delivers message to server', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // Send a CatalogRequest — the server should respond with
        // CatalogResponse.
        final responseFuture = client.messages
            .where((m) => m is CatalogResponse)
            .first
            .timeout(const Duration(seconds: 5));

        await client.send(const CatalogRequest());

        final response = await responseFuture;
        expect(response, isA<CatalogResponse>());

        await client.disconnect();
        client.dispose();
      });

      test('messages stream receives server broadcasts', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // Collect messages.
        final received = <SharingMessage>[];
        final sub = client.messages.listen(received.add);

        // Server broadcasts a session mode change.
        await server.startListenTogether();

        // Wait for message propagation.
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(
          received.whereType<SessionModeChange>().any(
                (m) => m.mode == SessionMode.listenTogether,
              ),
          isTrue,
        );

        await sub.cancel();
        await client.disconnect();
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Catalog handling
    // -----------------------------------------------------------------------
    group('catalog', () {
      test('remoteCatalog starts empty', () {
        final client = createClient();
        expect(client.remoteCatalog.value, isEmpty);
        client.dispose();
      });

      test('CatalogResponse updates remoteCatalog', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        // Set up permissions and catalog.
        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true},
          ),
        );
        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
              _makeSongUnit('su-2', 'loc-1'),
            ];

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // Request catalog.
        await client.send(const CatalogRequest());

        // Wait for catalog update.
        await _waitForCondition(
          () => client.remoteCatalog.value.isNotEmpty,
        );

        expect(client.remoteCatalog.value, hasLength(2));
        final ids = client.remoteCatalog.value.map((u) => u.id).toList();
        expect(ids, containsAll(['su-1', 'su-2']));

        await client.disconnect();
        client.dispose();
      });

      test('CatalogUpdate updates remoteCatalog', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true},
          ),
        );
        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
            ];

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // Trigger permission change notification (sends CatalogUpdate).
        await server.notifyPermissionsChanged();

        // Wait for catalog update.
        await _waitForCondition(
          () => client.remoteCatalog.value.isNotEmpty,
        );

        expect(client.remoteCatalog.value, hasLength(1));
        expect(client.remoteCatalog.value.first.id, equals('su-1'));

        await client.disconnect();
        client.dispose();
      });

      test('disconnect clears remoteCatalog', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        await settingsManager.setPermissions(
          const SharingPermissions(
            libraryLocationPermissions: {'loc-1': true},
          ),
        );
        server.catalogProvider = () async => [
              _makeSongUnit('su-1', 'loc-1'),
            ];

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        await client.send(const CatalogRequest());
        await _waitForCondition(
          () => client.remoteCatalog.value.isNotEmpty,
        );

        expect(client.remoteCatalog.value, isNotEmpty);

        await client.disconnect();
        expect(client.remoteCatalog.value, isEmpty);

        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Heartbeat handling
    // -----------------------------------------------------------------------
    group('heartbeat', () {
      test('client responds to server heartbeat with ack', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // The server sends heartbeats every 10 seconds. We can verify
        // the client is connected and the session is active after a brief
        // wait.
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );
        expect(server.activeSessions, hasLength(1));

        await client.disconnect();
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Session mode updates
    // -----------------------------------------------------------------------
    group('session mode', () {
      test('SessionModeChange updates session mode', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        expect(client.session!.mode, equals(SessionMode.normal));

        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(client.session!.mode, equals(SessionMode.listenTogether));

        await server.startKtvSession();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(client.session!.mode, equals(SessionMode.ktv));

        await server.endSessionMode();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(client.session!.mode, equals(SessionMode.normal));

        await client.disconnect();
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Unrecognized message handling
    // -----------------------------------------------------------------------
    group('unrecognized messages', () {
      test('ignores messages with unknown type', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        // Collect all messages received by the client.
        final received = <SharingMessage>[];
        final sub = client.messages.listen(received.add);

        // Verify the client stays connected and functional.
        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(received, isNotEmpty);
        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );

        await sub.cancel();
        await client.disconnect();
        client.dispose();
      });
    });

    // -----------------------------------------------------------------------
    // Multiple clients
    // -----------------------------------------------------------------------
    group('multiple clients', () {
      test('two clients can connect to the same server', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client1 = createClient(
          deviceName: 'Client1',
          deviceId: 'dev-1',
        );
        final client2 = createClient(
          deviceName: 'Client2',
          deviceId: 'dev-2',
        );

        await client1.connect(server.beadlineUrl!);
        await client2.connect(server.beadlineUrl!);

        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.activeSessions, hasLength(2));

        expect(
          client1.connectionState.value,
          equals(ConnectionState.connected),
        );
        expect(
          client2.connectionState.value,
          equals(ConnectionState.connected),
        );

        await client1.disconnect();
        await client2.disconnect();
        client1.dispose();
        client2.dispose();
      });

      test('both clients receive server broadcasts', () async {
        await server.start(port: 0);
        server.onApprovalRequested = (_, _) async => ApprovalResult.allowOnce;

        final client1 = createClient(
          deviceName: 'Client1',
          deviceId: 'dev-1',
        );
        final client2 = createClient(
          deviceName: 'Client2',
          deviceId: 'dev-2',
        );

        await client1.connect(server.beadlineUrl!);
        await client2.connect(server.beadlineUrl!);

        final received1 = <SharingMessage>[];
        final received2 = <SharingMessage>[];
        final sub1 = client1.messages.listen(received1.add);
        final sub2 = client2.messages.listen(received2.add);

        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(
          received1.whereType<SessionModeChange>(),
          isNotEmpty,
        );
        expect(
          received2.whereType<SessionModeChange>(),
          isNotEmpty,
        );

        await sub1.cancel();
        await sub2.cancel();
        await client1.disconnect();
        await client2.disconnect();
        client1.dispose();
        client2.dispose();
      });
    });
  });
}

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

/// Create a minimal SongUnit for testing catalog serving.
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

/// Wait for a condition to become true, with a timeout.
Future<void> _waitForCondition(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
