import 'package:beadline/models/beadline_url.dart';
import 'package:beadline/models/remote_library_location.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  RemoteLibraryLocation createLocation({
    String id = 'loc-remote-001',
    String name = 'Living Room Server',
    BeadlineUrl? beadlineUrl,
  }) {
    return RemoteLibraryLocation(
      id: id,
      name: name,
      beadlineUrl:
          beadlineUrl ?? const BeadlineUrl(host: '192.168.1.10', port: 61173),
    );
  }

  group('RemoteLibraryLocation', () {
    test('constructor sets all fields', () {
      const url = BeadlineUrl(host: '10.0.0.5', port: 8080);
      const location = RemoteLibraryLocation(
        id: 'abc',
        name: 'My Server',
        beadlineUrl: url,
      );

      expect(location.id, 'abc');
      expect(location.name, 'My Server');
      expect(location.beadlineUrl, url);
    });

    group('JSON serialization', () {
      test('toJson produces expected keys and values', () {
        final location = createLocation();
        final json = location.toJson();

        expect(json['id'], 'loc-remote-001');
        expect(json['name'], 'Living Room Server');
        expect(json['beadlineUrl'], 'beadline://192.168.1.10:61173');
      });

      test('fromJson restores equivalent object', () {
        final original = createLocation();
        final restored = RemoteLibraryLocation.fromJson(original.toJson());

        expect(restored, original);
      });

      test('round-trip preserves all fields', () {
        const url =
            BeadlineUrl(host: 'myserver.local', port: 9999, path: '/lib');
        const location = RemoteLibraryLocation(
          id: 'id-xyz',
          name: 'Remote NAS',
          beadlineUrl: url,
        );
        final roundTripped =
            RemoteLibraryLocation.fromJson(location.toJson());

        expect(roundTripped.id, location.id);
        expect(roundTripped.name, location.name);
        expect(roundTripped.beadlineUrl, location.beadlineUrl);
      });

      test('round-trip with URL containing path', () {
        const url = BeadlineUrl(
          host: '192.168.0.1',
          port: 61173,
          path: '/queue/q-123',
        );
        const location = RemoteLibraryLocation(
          id: 'loc-2',
          name: 'KTV Room',
          beadlineUrl: url,
        );
        final roundTripped =
            RemoteLibraryLocation.fromJson(location.toJson());

        expect(roundTripped, location);
        expect(roundTripped.beadlineUrl.path, '/queue/q-123');
      });

      test('fromJson with raw JSON map', () {
        final json = <String, dynamic>{
          'id': 'loc-raw',
          'name': 'Raw JSON Server',
          'beadlineUrl': 'beadline://10.0.0.1:5000',
        };
        final location = RemoteLibraryLocation.fromJson(json);

        expect(location.id, 'loc-raw');
        expect(location.name, 'Raw JSON Server');
        expect(location.beadlineUrl.host, '10.0.0.1');
        expect(location.beadlineUrl.port, 5000);
        expect(location.beadlineUrl.path, isNull);
      });
    });

    group('equality', () {
      test('equal objects are equal', () {
        final a = createLocation();
        final b = createLocation();
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      });

      test('different id means not equal', () {
        final a = createLocation(id: 'id-a');
        final b = createLocation(id: 'id-b');
        expect(a, isNot(b));
      });

      test('different name means not equal', () {
        final a = createLocation(name: 'Server A');
        final b = createLocation(name: 'Server B');
        expect(a, isNot(b));
      });

      test('different beadlineUrl means not equal', () {
        final a = createLocation(
          beadlineUrl: const BeadlineUrl(host: '10.0.0.1', port: 8080),
        );
        final b = createLocation(
          beadlineUrl: const BeadlineUrl(host: '10.0.0.2', port: 8080),
        );
        expect(a, isNot(b));
      });

      test('different port means not equal', () {
        final a = createLocation(
          beadlineUrl: const BeadlineUrl(host: '10.0.0.1', port: 8080),
        );
        final b = createLocation(
          beadlineUrl: const BeadlineUrl(host: '10.0.0.1', port: 9090),
        );
        expect(a, isNot(b));
      });
    });

    test('toString contains all fields', () {
      final location = createLocation();
      final str = location.toString();
      expect(str, contains('RemoteLibraryLocation'));
      expect(str, contains('loc-remote-001'));
      expect(str, contains('Living Room Server'));
      expect(str, contains('BeadlineUrl'));
    });

    group('copyWith', () {
      test('replaces specified fields', () {
        final location = createLocation();
        final updated = location.copyWith(
          name: 'Updated Name',
          beadlineUrl: const BeadlineUrl(host: '10.0.0.99', port: 1234),
        );

        expect(updated.id, location.id);
        expect(updated.name, 'Updated Name');
        expect(updated.beadlineUrl.host, '10.0.0.99');
        expect(updated.beadlineUrl.port, 1234);
      });

      test('with no arguments returns equal object', () {
        final location = createLocation();
        final copy = location.copyWith();
        expect(copy, location);
      });

      test('replaces only id', () {
        final location = createLocation();
        final updated = location.copyWith(id: 'new-id');

        expect(updated.id, 'new-id');
        expect(updated.name, location.name);
        expect(updated.beadlineUrl, location.beadlineUrl);
      });
    });
  });

  group('BeadlineUrlJsonConverter', () {
    const converter = BeadlineUrlJsonConverter();

    test('toJson produces URL string', () {
      const url = BeadlineUrl(host: '192.168.1.1', port: 61173);
      expect(converter.toJson(url), 'beadline://192.168.1.1:61173');
    });

    test('fromJson parses URL string', () {
      final url = converter.fromJson('beadline://10.0.0.5:8080');
      expect(url.host, '10.0.0.5');
      expect(url.port, 8080);
      expect(url.path, isNull);
    });

    test('round-trip with path', () {
      const original = BeadlineUrl(
        host: 'server.local',
        port: 3000,
        path: '/queue/abc',
      );
      final roundTripped = converter.fromJson(converter.toJson(original));
      expect(roundTripped, original);
    });
  });
}
