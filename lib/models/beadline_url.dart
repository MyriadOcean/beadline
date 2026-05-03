/// Model representing a `beadline://` URL for identifying Sharing Server endpoints.
///
/// The URL format is `beadline://<host>:<port>[/<path>]` where:
/// - `host` is a non-empty hostname or IP address
/// - `port` is an integer in the range 1–65535
/// - `path` is an optional path segment (e.g., `/queue/<queueId>`)
class BeadlineUrl {
  const BeadlineUrl({
    required this.host,
    required this.port,
    this.path,
  });

  /// Parse a `beadline://` URL string into a [BeadlineUrl].
  ///
  /// Throws [FormatException] if the URL is not a valid beadline URL.
  factory BeadlineUrl.parse(String url) {
    if (!url.startsWith(_scheme)) {
      throw FormatException('URL must start with "$_scheme"', url);
    }

    final withoutScheme = url.substring(_scheme.length);
    if (withoutScheme.isEmpty) {
      throw FormatException('Missing host and port', url);
    }

    // Split into host:port and optional path
    final firstSlash = withoutScheme.indexOf('/');
    final String hostPort;
    final String? path;

    if (firstSlash == -1) {
      hostPort = withoutScheme;
      path = null;
    } else {
      hostPort = withoutScheme.substring(0, firstSlash);
      final pathSegment = withoutScheme.substring(firstSlash);
      path = pathSegment.isEmpty ? null : pathSegment;
    }

    // Parse host:port
    final lastColon = hostPort.lastIndexOf(':');
    if (lastColon == -1) {
      throw FormatException('Missing port separator ":"', url);
    }

    final host = hostPort.substring(0, lastColon);
    if (host.isEmpty) {
      throw FormatException('Host must not be empty', url);
    }

    final portStr = hostPort.substring(lastColon + 1);
    final port = int.tryParse(portStr);
    if (port == null) {
      throw FormatException('Invalid port number: "$portStr"', url);
    }
    if (port < 1 || port > 65535) {
      throw FormatException(
        'Port must be between 1 and 65535, got $port',
        url,
      );
    }

    return BeadlineUrl(host: host, port: port, path: path);
  }

  /// The URL scheme prefix.
  static const _scheme = 'beadline://';

  /// The hostname or IP address of the sharing server.
  final String host;

  /// The port number (1–65535).
  final int port;

  /// Optional path segment (e.g., `/queue/<queueId>`).
  final String? path;

  /// Validate whether a string is a valid `beadline://` URL.
  ///
  /// Returns `true` if the string can be successfully parsed as a [BeadlineUrl].
  static bool isValid(String url) {
    try {
      BeadlineUrl.parse(url);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// Convert this [BeadlineUrl] to its string representation.
  ///
  /// Produces `beadline://host:port[/path]`.
  String toUrlString() {
    final buffer = StringBuffer('$_scheme$host:$port');
    if (path != null) {
      buffer.write(path);
    }
    return buffer.toString();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BeadlineUrl &&
          runtimeType == other.runtimeType &&
          host == other.host &&
          port == other.port &&
          path == other.path;

  @override
  int get hashCode => Object.hash(host, port, path);

  @override
  String toString() =>
      'BeadlineUrl(host: $host, port: $port, path: $path)';
}
