import 'dart:io';

import 'package:beadline/services/source_proxy_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SourceProxyServer', () {
    late SourceProxyServer server;
    late Directory tempDir;

    setUp(() async {
      server = SourceProxyServer();
      tempDir = await Directory.systemTemp.createTemp('source_proxy_test_');
    });

    tearDown(() async {
      await server.stop();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    /// Create a temporary file with the given [name] and [content].
    Future<File> createTempFile(String name, List<int> content) async {
      final file = File('${tempDir.path}/$name');
      await file.writeAsBytes(content);
      return file;
    }

    // -----------------------------------------------------------------------
    // Lifecycle
    // -----------------------------------------------------------------------
    group('lifecycle', () {
      test('isRunning is false before start', () {
        expect(server.isRunning, isFalse);
        expect(server.port, isNull);
      });

      test('start binds to the given port', () async {
        await server.start(port: 0); // 0 = OS-assigned
        expect(server.isRunning, isTrue);
        expect(server.port, isNotNull);
        expect(server.port, greaterThan(0));
      });

      test('stop shuts down the server', () async {
        await server.start(port: 0);
        await server.stop();
        expect(server.isRunning, isFalse);
        expect(server.port, isNull);
      });

      test('start is idempotent when already running', () async {
        await server.start(port: 0);
        final firstPort = server.port;
        await server.start(port: 0); // should be a no-op
        expect(server.port, equals(firstPort));
      });

      test('stop is safe when not running', () async {
        await server.stop(); // should not throw
        expect(server.isRunning, isFalse);
      });
    });

    // -----------------------------------------------------------------------
    // Token management
    // -----------------------------------------------------------------------
    group('token management', () {
      test('generateProxyUrl returns a URL with /source/<token>', () async {
        await server.start(port: 0);
        final url = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final uri = Uri.parse(url);

        expect(uri.scheme, equals('http'));
        expect(uri.pathSegments.length, equals(2));
        expect(uri.pathSegments[0], equals('source'));
        expect(uri.pathSegments[1], isNotEmpty);
        expect(uri.port, equals(server.port));
      });

      test('generateProxyUrl reuses token for same session + file', () async {
        await server.start(port: 0);
        final url1 = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final url2 = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        expect(url1, equals(url2));
      });

      test('generateProxyUrl creates different tokens for different files',
          () async {
        await server.start(port: 0);
        final url1 = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final url2 =
            server.generateProxyUrl('/path/to/other.mp3', 'session-1');
        expect(url1, isNot(equals(url2)));
      });

      test(
          'generateProxyUrl creates different tokens for different sessions',
          () async {
        await server.start(port: 0);
        final url1 = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final url2 = server.generateProxyUrl('/path/to/song.mp3', 'session-2');
        expect(url1, isNot(equals(url2)));
      });

      test('validateAccess returns true for matching session', () async {
        await server.start(port: 0);
        final url = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final token = Uri.parse(url).pathSegments[1];
        expect(server.validateAccess('session-1', token), isTrue);
      });

      test('validateAccess returns false for wrong session', () async {
        await server.start(port: 0);
        final url = server.generateProxyUrl('/path/to/song.mp3', 'session-1');
        final token = Uri.parse(url).pathSegments[1];
        expect(server.validateAccess('session-2', token), isFalse);
      });

      test('validateAccess returns false for unknown token', () {
        expect(server.validateAccess('session-1', 'nonexistent'), isFalse);
      });

      test('revokeSession removes all tokens for that session', () async {
        await server.start(port: 0);
        final url1 = server.generateProxyUrl('/a.mp3', 'session-1');
        final url2 = server.generateProxyUrl('/b.mp3', 'session-1');
        server.generateProxyUrl('/c.mp3', 'session-2');

        final token1 = Uri.parse(url1).pathSegments[1];
        final token2 = Uri.parse(url2).pathSegments[1];

        server.revokeSession('session-1');

        expect(server.validateAccess('session-1', token1), isFalse);
        expect(server.validateAccess('session-1', token2), isFalse);
        // session-2 tokens should still be valid
      });

      test('stop clears all tokens', () async {
        await server.start(port: 0);
        final url = server.generateProxyUrl('/a.mp3', 'session-1');
        final token = Uri.parse(url).pathSegments[1];

        await server.stop();

        expect(server.validateAccess('session-1', token), isFalse);
      });
    });

    // -----------------------------------------------------------------------
    // HTTP request handling
    // -----------------------------------------------------------------------
    group('HTTP requests', () {
      late HttpClient client;

      setUp(() {
        client = HttpClient();
      });

      tearDown(() {
        client.close();
      });

      test('returns 404 for unknown path', () async {
        await server.start(port: 0);

        final request =
            await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/'));
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.notFound));
        await response.drain<void>();
      });

      test('returns 404 for unknown token', () async {
        await server.start(port: 0);

        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}/source/bad-token'),
        );
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.notFound));
        await response.drain<void>();
      });

      test('returns 404 for missing file', () async {
        await server.start(port: 0);
        final url = server.generateProxyUrl(
          '${tempDir.path}/nonexistent.mp3',
          'session-1',
        );

        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.notFound));
        await response.drain<void>();
      });

      test('returns 405 for non-GET methods', () async {
        await server.start(port: 0);

        final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:${server.port}/source/some-token'),
        );
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.methodNotAllowed));
        await response.drain<void>();
      });

      test('serves full file with 200 and correct headers', () async {
        final content = List.generate(1024, (i) => i % 256);
        final file = await createTempFile('test.mp3', content);

        await server.start(port: 0);
        final url = server.generateProxyUrl(file.path, 'session-1');

        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.ok));
        expect(response.contentLength, equals(1024));
        expect(
          response.headers.value(HttpHeaders.acceptRangesHeader),
          equals('bytes'),
        );

        final body = <int>[];
        await for (final chunk in response) {
          body.addAll(chunk);
        }
        expect(body, equals(content));
      });

      test('serves correct content type for mp3', () async {
        final file = await createTempFile('song.mp3', [0, 1, 2]);
        await server.start(port: 0);
        final url = server.generateProxyUrl(file.path, 'session-1');

        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();

        expect(response.headers.contentType?.primaryType, equals('audio'));
        expect(response.headers.contentType?.subType, equals('mpeg'));
        await response.drain<void>();
      });

      test('serves correct content type for mp4', () async {
        final file = await createTempFile('video.mp4', [0, 1, 2]);
        await server.start(port: 0);
        final url = server.generateProxyUrl(file.path, 'session-1');

        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();

        expect(response.headers.contentType?.primaryType, equals('video'));
        expect(response.headers.contentType?.subType, equals('mp4'));
        await response.drain<void>();
      });
    });

    // -----------------------------------------------------------------------
    // Range requests
    // -----------------------------------------------------------------------
    group('range requests', () {
      late HttpClient client;
      late File testFile;
      late String proxyUrl;

      /// 256 bytes: [0, 1, 2, ..., 255]
      final fileContent = List.generate(256, (i) => i);

      setUp(() async {
        client = HttpClient();
        testFile = await createTempFile('range_test.bin', fileContent);
        await server.start(port: 0);
        proxyUrl = server.generateProxyUrl(testFile.path, 'session-1');
      });

      tearDown(() {
        client.close();
      });

      test('bytes=0-99 returns first 100 bytes with 206', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-99');
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.partialContent));
        expect(response.contentLength, equals(100));
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          equals('bytes 0-99/256'),
        );

        final body = <int>[];
        await for (final chunk in response) {
          body.addAll(chunk);
        }
        expect(body, equals(fileContent.sublist(0, 100)));
      });

      test('bytes=200- returns from byte 200 to end', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=200-');
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.partialContent));
        expect(response.contentLength, equals(56));
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          equals('bytes 200-255/256'),
        );

        final body = <int>[];
        await for (final chunk in response) {
          body.addAll(chunk);
        }
        expect(body, equals(fileContent.sublist(200)));
      });

      test('bytes=-50 returns last 50 bytes', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=-50');
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.partialContent));
        expect(response.contentLength, equals(50));
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          equals('bytes 206-255/256'),
        );

        final body = <int>[];
        await for (final chunk in response) {
          body.addAll(chunk);
        }
        expect(body, equals(fileContent.sublist(206)));
      });

      test('bytes=0-999 clamps end to file length', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-999');
        final response = await request.close();

        expect(response.statusCode, equals(HttpStatus.partialContent));
        expect(response.contentLength, equals(256));
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          equals('bytes 0-255/256'),
        );

        final body = <int>[];
        await for (final chunk in response) {
          body.addAll(chunk);
        }
        expect(body, equals(fileContent));
      });

      test('invalid range returns 416', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=300-400');
        final response = await request.close();

        expect(
          response.statusCode,
          equals(HttpStatus.requestedRangeNotSatisfiable),
        );
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          equals('bytes */256'),
        );
        await response.drain<void>();
      });

      test('malformed range header returns 416', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'invalid');
        final response = await request.close();

        expect(
          response.statusCode,
          equals(HttpStatus.requestedRangeNotSatisfiable),
        );
        await response.drain<void>();
      });

      test('multi-range is not supported and returns 416', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-10,20-30');
        final response = await request.close();

        expect(
          response.statusCode,
          equals(HttpStatus.requestedRangeNotSatisfiable),
        );
        await response.drain<void>();
      });

      test('Accept-Ranges header is present in range response', () async {
        final request = await client.getUrl(Uri.parse(proxyUrl));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-9');
        final response = await request.close();

        expect(
          response.headers.value(HttpHeaders.acceptRangesHeader),
          equals('bytes'),
        );
        await response.drain<void>();
      });
    });
  });
}
