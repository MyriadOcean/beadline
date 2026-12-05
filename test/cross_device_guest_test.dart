import 'dart:async';
import 'dart:io';

import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/sharing/sharing_layer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_helpers/rust_bridge_init.dart';

/// Opt-in real cross-device test: this machine is the guest, a phone on the
/// same LAN is the host.
///
/// Orchestration:
///   1. Start the phone host (it binds port 19876 and sets the access code
///      `e2e-secret-1`):
///        nix develop --command flutter test \
///          integration_test/room_sync_integration_test.dart \
///          -d `<phone-device-id>`
///   2. Once it logs `E2E: guest connected`, run this test with the phone's
///      LAN address:
///        BEADLINE_XDEV_HOST=beadline://`<phone-ip>`:19876 \
///        BEADLINE_XDEV_CODE=e2e-secret-1 \
///        nix develop --command flutter test test/cross_device_guest_test.dart
///
/// The guest uses the production [SharingClient] (Rust-backed WebSocket
/// client) over the real network. The host's own loopback guest in the
/// integration test is a separate session; this one proves the room works
/// across processes and devices.
void main() {
  final host = Platform.environment['BEADLINE_XDEV_HOST'];
  final code = Platform.environment['BEADLINE_XDEV_CODE'] ?? '';

  setUpAll(initRustBridgeForTests);

  test(
    'real guest joins a phone host over the LAN and pulls room state',
    () async {
      final client = SharingClient();
      final received = <SharingMessage>[];
      final sub = client.messages.listen(received.add);
      addTearDown(() async {
        await sub.cancel();
        try {
          await client.disconnect();
        } catch (_) {}
        client.dispose();
      });

      await client.connect(host!, accessCode: code);
      expect(client.connectedServerUrl, host);
      debugPrint('[xdev] connected to $host');

      Future<T> waitFor<T extends SharingMessage>({
        bool Function(T)? where,
        int minCount = 1,
        Duration timeout = const Duration(seconds: 10),
      }) async {
        final deadline = DateTime.now().add(timeout);
        while (true) {
          final matches = received
              .whereType<T>()
              .where(where ?? (_) => true)
              .toList();
          if (matches.length >= minCount) return matches.last;
          if (DateTime.now().isAfter(deadline)) {
            throw TimeoutException(
              'Expected $T (where=$where) within $timeout, saw '
              '${received.map((m) => m.runtimeType).toList()}',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      // Join snapshot: catalog + queue + playback. The queue mirror can be
      // pushed by the host shortly after the join snapshot, so wait for a
      // populated sync instead of asserting on the first (possibly empty)
      // snapshot.
      await waitFor<RoomContentMessage>();
      await waitFor<PlaybackSync>();
      final queue = await waitFor<QueueSync>(
        where: (q) => q.entries.isNotEmpty,
      );

      final content = received.whereType<RoomContentMessage>().last.content;
      expect(
        content.songs.map((s) => s.id),
        contains('e2e-queue-song-1'),
        reason: 'host catalog must reach the cross-device guest',
      );
      expect(queue.queueId, isNotEmpty);
      debugPrint(
        '[xdev] join snapshot: songs=${content.songs.length} '
        'queue=${queue.entries.length}',
      );

      // Explicit pulls are answered from the host's stored state.
      final playbacksBefore = received.whereType<PlaybackSync>().length;
      await client.send(const PlaybackRequest());
      await waitFor<PlaybackSync>(minCount: playbacksBefore + 1);

      final queuesBefore = received.whereType<QueueSync>().length;
      await client.send(const QueueRequest());
      await waitFor<QueueSync>(minCount: queuesBefore + 1);

      // The host is a different device: the LAN address, not loopback.
      expect(Uri.parse(host).host, isNot('127.0.0.1'));
      debugPrint('[xdev] pulls answered; cross-device room sync verified');
    },
    skip: host == null
        ? 'Set BEADLINE_XDEV_HOST=beadline://<phone-ip>:19876 and '
              'BEADLINE_XDEV_CODE=<room-code>; start the phone host with '
              'integration_test/room_sync_integration_test.dart.'
        : false,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
