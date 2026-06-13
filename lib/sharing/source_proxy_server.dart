import 'dart:io';

import 'package:uuid/uuid.dart';

/// Maps a source token to its backing file path and owning session.
class _TokenEntry {
  _TokenEntry({
    required this.sourceFilePath,
    required this.sessionToken,
    required this.sourceToken,
  });

  final String sourceFilePath;
  final String sessionToken;
  final String sourceToken;
}

/// HTTP server that streams local source files to remote Beadline clients.
///
/// The proxy generates unique, opaque tokens for each (session, source file)
/// pair. Clients request files via `GET /source/<token>` and the server
/// validates the token before streaming the file content.
///
/// Range requests (`Range` header) are supported so that clients can seek
/// within audio/video streams.
///
/// Error responses:
/// - **404** — file not found or token unknown.
/// - **500** — unexpected read error.
class SourceProxyServer {
  SourceProxyServer();

  static const _uuid = Uuid();

  HttpServer? _server;

  /// The port the server is currently listening on, or `null` if stopped.
  int? get port => _server?.port;

  /// Whether the server is currently running.
  bool get isRunning => _server != null;

  /// Token → entry lookup.
  final Map<String, _TokenEntry> _tokens = {};

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Start the HTTP proxy server on [port].
  ///
  /// Binds to all IPv4 interfaces (`0.0.0.0`) so that other devices on the
  /// local network can reach the server.
  Future<void> start({required int port}) async {
    if (_server != null) return;
    await _resolveLocalIp();
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen(_handleRequest);
  }

  /// Stop the HTTP server and clear all issued tokens.
  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _tokens.clear();
  }

  // ---------------------------------------------------------------------------
  // Token management
  // ---------------------------------------------------------------------------

  /// Generate a proxy URL for [sourceFilePath] scoped to [sessionToken].
  ///
  /// Returns a URL of the form `http://<ip>:<port>/source/<token>`.
  /// If a token already exists for the same session + file pair, it is reused.
  String generateProxyUrl(String sourceFilePath, String sessionToken) {
    // Reuse existing token for the same session + file pair.
    final existing = _tokens.values.cast<_TokenEntry?>().firstWhere(
          (e) =>
              e!.sessionToken == sessionToken &&
              e.sourceFilePath == sourceFilePath,
          orElse: () => null,
        );

    final sourceToken = existing?.sourceToken ?? _uuid.v4();

    if (existing == null) {
      _tokens[sourceToken] = _TokenEntry(
        sourceFilePath: sourceFilePath,
        sessionToken: sessionToken,
        sourceToken: sourceToken,
      );
    }

    final ip = _localIp();
    return 'http://$ip:${_server!.port}/source/$sourceToken';
  }

  /// Validate that [sessionToken] is authorised to access [sourceToken].
  bool validateAccess(String sessionToken, String sourceToken) {
    final entry = _tokens[sourceToken];
    if (entry == null) return false;
    return entry.sessionToken == sessionToken;
  }

  /// Remove all tokens associated with [sessionToken].
  ///
  /// Call this when a session ends to clean up stale tokens.
  void revokeSession(String sessionToken) {
    _tokens.removeWhere((_, entry) => entry.sessionToken == sessionToken);
  }

  // ---------------------------------------------------------------------------
  // Request handling
  // ---------------------------------------------------------------------------

  Future<void> _handleRequest(HttpRequest request) async {
    if (request.method != 'GET') {
      request.response
        ..statusCode = HttpStatus.methodNotAllowed
        ..write('Method not allowed');
      await request.response.close();
      return;
    }

    final segments = request.uri.pathSegments;
    if (segments.length != 2 || segments[0] != 'source') {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not found');
      await request.response.close();
      return;
    }

    final sourceToken = segments[1];
    final entry = _tokens[sourceToken];

    if (entry == null) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not found');
      await request.response.close();
      return;
    }

    final file = File(entry.sourceFilePath);

    if (!file.existsSync()) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('File not found');
      await request.response.close();
      return;
    }

    try {
      final fileLength = await file.length();
      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);

      if (rangeHeader != null) {
        await _handleRangeRequest(request, file, fileLength, rangeHeader);
      } else {
        await _handleFullRequest(request, file, fileLength);
      }
    } catch (e) {
      // Guard against partially-written headers: only set status if the
      // response hasn't started streaming yet.
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write('Read error');
        await request.response.close();
      } catch (_) {
        // Response may already be committed; nothing more we can do.
      }
    }
  }

  Future<void> _handleFullRequest(
    HttpRequest request,
    File file,
    int fileLength,
  ) async {
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = _contentTypeForFile(file.path)
      ..headers.contentLength = fileLength
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

    await request.response.addStream(file.openRead());
    await request.response.close();
  }

  Future<void> _handleRangeRequest(
    HttpRequest request,
    File file,
    int fileLength,
    String rangeHeader,
  ) async {
    final range = _parseRangeHeader(rangeHeader, fileLength);

    if (range == null) {
      request.response
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes */$fileLength',
        );
      await request.response.close();
      return;
    }

    final (start, end) = range;
    final contentLength = end - start + 1;

    request.response
      ..statusCode = HttpStatus.partialContent
      ..headers.contentType = _contentTypeForFile(file.path)
      ..headers.contentLength = contentLength
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$fileLength',
      );

    await request.response.addStream(file.openRead(start, end + 1));
    await request.response.close();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Parse a `Range: bytes=<start>-<end>` header.
  ///
  /// Returns `(start, end)` inclusive, or `null` if the range is invalid.
  /// Supports:
  /// - `bytes=0-499`   → first 500 bytes
  /// - `bytes=500-`    → from byte 500 to end
  /// - `bytes=-500`    → last 500 bytes
  static (int, int)? _parseRangeHeader(String header, int fileLength) {
    if (!header.startsWith('bytes=')) return null;

    final rangeSpec = header.substring('bytes='.length).trim();
    // Only support a single range (no multi-range).
    if (rangeSpec.contains(',')) return null;

    final parts = rangeSpec.split('-');
    if (parts.length != 2) return null;

    final startStr = parts[0].trim();
    final endStr = parts[1].trim();

    int start;
    int end;

    if (startStr.isEmpty) {
      // Suffix range: bytes=-500
      final suffix = int.tryParse(endStr);
      if (suffix == null || suffix <= 0) return null;
      start = fileLength - suffix;
      if (start < 0) start = 0;
      end = fileLength - 1;
    } else if (endStr.isEmpty) {
      // Open-ended range: bytes=500-
      start = int.tryParse(startStr) ?? -1;
      if (start < 0 || start >= fileLength) return null;
      end = fileLength - 1;
    } else {
      // Explicit range: bytes=0-499
      start = int.tryParse(startStr) ?? -1;
      end = int.tryParse(endStr) ?? -1;
      if (start < 0 || end < 0 || start > end) return null;
      if (start >= fileLength) return null;
      // Clamp end to file length.
      if (end >= fileLength) end = fileLength - 1;
    }

    return (start, end);
  }

  /// Determine a reasonable `Content-Type` based on file extension.
  static ContentType _contentTypeForFile(String filePath) {
    final ext = filePath.split('.').last.toLowerCase();
    return switch (ext) {
      'mp3' => ContentType('audio', 'mpeg'),
      'flac' => ContentType('audio', 'flac'),
      'wav' => ContentType('audio', 'wav'),
      'ogg' => ContentType('audio', 'ogg'),
      'aac' => ContentType('audio', 'aac'),
      'm4a' => ContentType('audio', 'mp4'),
      'mp4' => ContentType('video', 'mp4'),
      'mkv' => ContentType('video', 'x-matroska'),
      'webm' => ContentType('video', 'webm'),
      'avi' => ContentType('video', 'x-msvideo'),
      'lrc' => ContentType('text', 'plain', charset: 'utf-8'),
      'txt' => ContentType('text', 'plain', charset: 'utf-8'),
      'jpg' || 'jpeg' => ContentType('image', 'jpeg'),
      'png' => ContentType('image', 'png'),
      _ => ContentType('application', 'octet-stream'),
    };
  }

  /// Best-effort local IPv4 address for URL generation.
  ///
  /// Falls back to `127.0.0.1` if no suitable interface is found.
  static String _localIp() {
    return _cachedLocalIp ?? '127.0.0.1';
  }

  static String? _cachedLocalIp;

  /// Resolve and cache the local IPv4 address.
  ///
  /// Called once during [start] so that [generateProxyUrl] can use it
  /// synchronously.
  static Future<void> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        // Skip virtual/hypervisor adapters
        if (name.contains('vmware') ||
            name.contains('vmnet') ||
            name.contains('hyperv') ||
            name.contains('vethernet') ||
            name.contains('docker') ||
            name.contains('wsl') ||
            name.contains('virtual') ||
            name.contains('vpn') ||
            name.contains('tunnel') ||
            name.contains('hamachi')) continue;

        for (final addr in iface.addresses) {
          if (!addr.isLoopback) {
            _cachedLocalIp = addr.address;
            return;
          }
        }
      }
    } catch (_) {
      // Ignore — keep default.
    }
  }
}
