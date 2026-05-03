import 'package:flutter/foundation.dart';

/// A discovered Beadline sharing server on the local network.
class DiscoveredServer {
  const DiscoveredServer({
    required this.deviceName,
    required this.host,
    required this.port,
  });

  final String deviceName;
  final String host;
  final int port;

  /// The resolved beadline:// URL for this server.
  String get beadlineUrl => 'beadline://$host:$port';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredServer &&
          runtimeType == other.runtimeType &&
          deviceName == other.deviceName &&
          host == other.host &&
          port == other.port;

  @override
  int get hashCode => Object.hash(deviceName, host, port);

  @override
  String toString() => 'DiscoveredServer($deviceName @ $beadlineUrl)';
}

/// Manages mDNS/DNS-SD discovery of Beadline sharing servers on the local network.
///
/// In the current implementation, mDNS discovery uses a mock/simulated approach.
/// Integration with the `nsd` Flutter package for real mDNS/DNS-SD would be
/// added for production deployment.
class SharingDiscoveryService {
  final Map<String, DiscoveredServer> _servers = {};

  final ValueNotifier<List<DiscoveredServer>> _nearbyServers =
      ValueNotifier(const []);

  /// Stream of discovered nearby servers.
  ValueNotifier<List<DiscoveredServer>> get nearbyServers => _nearbyServers;

  bool _isAdvertising = false;
  bool _isDiscovering = false;

  /// Whether the service is currently advertising.
  bool get isAdvertising => _isAdvertising;

  /// Whether discovery is active.
  bool get isDiscovering => _isDiscovering;

  /// Start advertising this device as a sharing server.
  ///
  /// In production, this would register a `_beadline._tcp` DNS-SD service
  /// via the `nsd` package.
  Future<void> advertise({required int port, required String deviceName}) async {
    _isAdvertising = true;
  }

  /// Stop advertising.
  Future<void> stopAdvertising() async {
    _isAdvertising = false;
  }

  /// Start discovering nearby Beadline sharing servers.
  ///
  /// In production, this would browse for `_beadline._tcp` services
  /// via the `nsd` package.
  Future<void> startDiscovery() async {
    _isDiscovering = true;
  }

  /// Stop discovering nearby servers.
  Future<void> stopDiscovery() async {
    _isDiscovering = false;
  }

  /// Simulate discovery of a server (for testing).
  void simulateServerDiscovered(DiscoveredServer server) {
    _servers[server.beadlineUrl] = server;
    _notifyUpdate();
  }

  /// Simulate a server disappearing (for testing).
  void simulateServerLost(String beadlineUrl) {
    _servers.remove(beadlineUrl);
    _notifyUpdate();
  }

  void _notifyUpdate() {
    _nearbyServers.value = _servers.values.toList();
  }

  void dispose() {
    _nearbyServers.dispose();
  }
}
