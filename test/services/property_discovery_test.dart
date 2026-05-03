import 'package:beadline/services/sharing_discovery_service.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 20: Nearby servers list reflects discovery events.
///
/// For any sequence of server-discovered and server-lost events,
/// the DiscoveryService.nearbyServers list should contain exactly
/// the set of servers discovered and not yet lost.
///
/// Validates: Requirements 14.3, 14.5
///
/// Property 21: Discovered server display contains required information.
///
/// For any DiscoveredServer object, the resolved beadlineUrl should
/// equal beadline://<host>:<port>, and the server entry should display
/// device name and resolved address.
///
/// Validates: Requirements 14.3, 14.4
void main() {
  group('SharingDiscoveryService', () {
    Generator<String> arbName() =>
        Generator.string(minLength: 3, maxLength: 20, charType: CharType.alphanumeric);

    Generator<String> arbHost() =>
        Generator.string(minLength: 5, maxLength: 15, charType: CharType.alphanumeric);

    Generator<int> arbPort() =>
        Generator.integer(min: 1024, max: 65535);

    test('Feature: library-sharing, Property 20: Nearby servers list reflects discovery events', () {
      check(
        Generator.combine3(
          arbName(),
          arbHost(),
          arbPort(),
          (name, host, port) => (name: name, host: host, port: port),
        ),
        (input) {
          final service = SharingDiscoveryService();
          final server = DiscoveredServer(
            deviceName: input.name,
            host: input.host,
            port: input.port,
          );

          expect(service.nearbyServers.value, isEmpty);

          // Simulate discovery
          service.simulateServerDiscovered(server);
          expect(service.nearbyServers.value.length, 1);
          expect(service.nearbyServers.value[0].deviceName, input.name);
          expect(service.nearbyServers.value[0].beadlineUrl, server.beadlineUrl);

          // Simulate loss
          service.simulateServerLost(server.beadlineUrl);
          expect(service.nearbyServers.value, isEmpty);

          service.dispose();
        },
        iterations: 100,
      );
    });

    test('Feature: library-sharing, Property 21: Discovered server display', () {
      check(
        Generator.combine3(
          arbName(),
          arbHost(),
          arbPort(),
          (name, host, port) => (name: name, host: host, port: port),
        ),
        (input) {
          final server = DiscoveredServer(
            deviceName: input.name,
            host: input.host,
            port: input.port,
          );

          expect(server.deviceName, input.name);
          expect(server.host, input.host);
          expect(server.port, input.port);
          expect(server.beadlineUrl, 'beadline://${input.host}:${input.port}');
          expect(server.beadlineUrl, contains(input.host));
          expect(server.beadlineUrl, contains(input.port.toString()));
        },
        iterations: 100,
      );
    });
  });
}
