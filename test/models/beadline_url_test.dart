import 'package:beadline/models/beadline_url.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BeadlineUrl', () {
    group('parse', () {
      test('parses a basic beadline URL', () {
        final url = BeadlineUrl.parse('beadline://192.168.1.10:61173');
        expect(url.host, '192.168.1.10');
        expect(url.port, 61173);
        expect(url.path, isNull);
      });

      test('parses a beadline URL with path', () {
        final url = BeadlineUrl.parse(
          'beadline://192.168.1.10:61173/queue/abc123',
        );
        expect(url.host, '192.168.1.10');
        expect(url.port, 61173);
        expect(url.path, '/queue/abc123');
      });

      test('parses a hostname-based URL', () {
        final url = BeadlineUrl.parse('beadline://my.server.local:8080');
        expect(url.host, 'my.server.local');
        expect(url.port, 8080);
        expect(url.path, isNull);
      });

      test('parses minimum valid port', () {
        final url = BeadlineUrl.parse('beadline://host:1');
        expect(url.port, 1);
      });

      test('parses maximum valid port', () {
        final url = BeadlineUrl.parse('beadline://host:65535');
        expect(url.port, 65535);
      });

      test('throws on missing scheme', () {
        expect(
          () => BeadlineUrl.parse('http://host:8080'),
          throwsFormatException,
        );
      });

      test('throws on empty host', () {
        expect(
          () => BeadlineUrl.parse('beadline://:8080'),
          throwsFormatException,
        );
      });

      test('throws on missing port', () {
        expect(
          () => BeadlineUrl.parse('beadline://host'),
          throwsFormatException,
        );
      });

      test('throws on non-numeric port', () {
        expect(
          () => BeadlineUrl.parse('beadline://host:abc'),
          throwsFormatException,
        );
      });

      test('throws on port 0', () {
        expect(
          () => BeadlineUrl.parse('beadline://host:0'),
          throwsFormatException,
        );
      });

      test('throws on port above 65535', () {
        expect(
          () => BeadlineUrl.parse('beadline://host:65536'),
          throwsFormatException,
        );
      });

      test('throws on empty string', () {
        expect(() => BeadlineUrl.parse(''), throwsFormatException);
      });

      test('throws on scheme only', () {
        expect(
          () => BeadlineUrl.parse('beadline://'),
          throwsFormatException,
        );
      });
    });

    group('isValid', () {
      test('returns true for valid URL without path', () {
        expect(BeadlineUrl.isValid('beadline://192.168.1.10:61173'), isTrue);
      });

      test('returns true for valid URL with path', () {
        expect(
          BeadlineUrl.isValid('beadline://host:8080/queue/abc'),
          isTrue,
        );
      });

      test('returns false for wrong scheme', () {
        expect(BeadlineUrl.isValid('http://host:8080'), isFalse);
      });

      test('returns false for empty host', () {
        expect(BeadlineUrl.isValid('beadline://:8080'), isFalse);
      });

      test('returns false for missing port', () {
        expect(BeadlineUrl.isValid('beadline://host'), isFalse);
      });

      test('returns false for invalid port', () {
        expect(BeadlineUrl.isValid('beadline://host:0'), isFalse);
      });

      test('returns false for port above range', () {
        expect(BeadlineUrl.isValid('beadline://host:99999'), isFalse);
      });

      test('returns false for empty string', () {
        expect(BeadlineUrl.isValid(''), isFalse);
      });
    });

    group('toUrlString', () {
      test('produces correct string without path', () {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        expect(url.toUrlString(), 'beadline://192.168.1.10:61173');
      });

      test('produces correct string with path', () {
        const url = BeadlineUrl(
          host: '192.168.1.10',
          port: 61173,
          path: '/queue/abc123',
        );
        expect(
          url.toUrlString(),
          'beadline://192.168.1.10:61173/queue/abc123',
        );
      });
    });

    group('equality', () {
      test('equal URLs are equal', () {
        const a = BeadlineUrl(host: 'host', port: 8080);
        const b = BeadlineUrl(host: 'host', port: 8080);
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
      });

      test('different hosts are not equal', () {
        const a = BeadlineUrl(host: 'host1', port: 8080);
        const b = BeadlineUrl(host: 'host2', port: 8080);
        expect(a, isNot(equals(b)));
      });

      test('different ports are not equal', () {
        const a = BeadlineUrl(host: 'host', port: 8080);
        const b = BeadlineUrl(host: 'host', port: 9090);
        expect(a, isNot(equals(b)));
      });

      test('different paths are not equal', () {
        const a = BeadlineUrl(host: 'host', port: 8080, path: '/a');
        const b = BeadlineUrl(host: 'host', port: 8080, path: '/b');
        expect(a, isNot(equals(b)));
      });

      test('null path vs non-null path are not equal', () {
        const a = BeadlineUrl(host: 'host', port: 8080);
        const b = BeadlineUrl(host: 'host', port: 8080, path: '/a');
        expect(a, isNot(equals(b)));
      });
    });

    group('toString', () {
      test('includes all fields', () {
        const url = BeadlineUrl(host: 'host', port: 8080, path: '/test');
        expect(url.toString(), contains('host'));
        expect(url.toString(), contains('8080'));
        expect(url.toString(), contains('/test'));
      });
    });
  });
}
