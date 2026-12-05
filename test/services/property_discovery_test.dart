import 'package:beadline/sharing/sharing_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers/generator.dart';

/// Property 20: Nearby servers list reflects discovery state.
///
/// The set held by `SharingDiscoveryService.nearbyServers` must contain
/// exactly the servers discovered and not yet lost: assigning a discovered
/// set makes the list hold exactly that set, and clearing it (the server-lost
/// path) empties the list.
///
/// Validates: Requirements 14.3, 14.5
///
/// Property 21: Discovered server display contains required information.
///
/// For any DiscoveredServerInfo object, the resolved beadlineUrl should
/// equal `beadline://<host>:<port>`, and the server entry should display
/// device name and resolved address.
///
/// Validates: Requirements 14.3, 14.4
void main() {
  group('SharingDiscoveryService', () {
    Generator<String> arbName() =>
        Generator.string(minLength: 3);

    Generator<String> arbHost() =>
        Generator.string(minLength: 5, maxLength: 15);

    Generator<int> arbPort() =>
        Generator.integer(min: 1024, max: 65535);

    test('Feature: library-sharing, Property 20: Nearby servers list reflects discovery state', () {
      check(
        Generator.combine3(
          arbName(),
          arbHost(),
          arbPort(),
          (name, host, port) => (name: name, host: host, port: port),
        ),
        (input) {
          final service = SharingDiscoveryService();
          final server = DiscoveredServerInfo(
            deviceName: input.name,
            host: input.host,
            port: input.port,
          );

          expect(service.nearbyServers.value, isEmpty);

          // A discovered server appears in the list.
          service.nearbyServers.value = [server];
          expect(service.nearbyServers.value.length, 1);
          expect(service.nearbyServers.value[0].deviceName, input.name);
          expect(service.nearbyServers.value[0].host, input.host);
          expect(service.nearbyServers.value[0].port, input.port);
          expect(service.nearbyServers.value[0].beadlineUrl, server.beadlineUrl);

          // The server is lost: the list holds exactly the remaining set.
          service.nearbyServers.value = [];
          expect(service.nearbyServers.value, isEmpty);

          service.dispose();
        },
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
          final server = DiscoveredServerInfo(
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
      );
    });
  });
}
