import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

/// Well-known UDP port for Beadline LAN discovery broadcasts.
const int _discoveryPort = 18521;

/// Interval between broadcast advertisements.
const Duration _advertiseInterval = Duration(seconds: 2);

/// Time after which a discovered server is considered stale.
const Duration _staleTimeout = Duration(seconds: 15);

/// Manages LAN discovery of Beadline sharing servers.
///
/// Uses UDP broadcast packets for advertising and discovery:
/// - Advertiser sends periodic broadcasts containing device name and server port
///   to each network interface's subnet broadcast address.
/// - Discoverer listens for broadcasts and builds a list of nearby servers.
/// Servers that stop broadcasting are automatically removed after [_staleTimeout].
class SharingDiscoveryService {
  final Map<String, _DiscoveredServerEntry> _servers = {};

  final ValueNotifier<List<DiscoveredServer>> _nearbyServers =
      ValueNotifier(const []);

  /// Stream of discovered nearby servers.
  ValueNotifier<List<DiscoveredServer>> get nearbyServers => _nearbyServers;

  bool _isAdvertising = false;
  bool _isDiscovering = false;

  RawDatagramSocket? _advertiseSocket;
  RawDatagramSocket? _discoverySocket;
  Timer? _advertiseTimer;
  Timer? _cleanupTimer;

  int _advertisePort = 18520;
  String _advertiseDeviceName = '';

  /// Whether the service is currently advertising.
  bool get isAdvertising => _isAdvertising;

  /// Whether discovery is active.
  bool get isDiscovering => _isDiscovering;

  // ---------------------------------------------------------------------------
  // Advertising
  // ---------------------------------------------------------------------------

  /// Start advertising this device as a sharing server via UDP broadcast.
  Future<void> advertise({
    required int port,
    required String deviceName,
  }) async {
    if (_isAdvertising) return;
    _advertisePort = port;
    _advertiseDeviceName = deviceName;

    try {
      _advertiseSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
      );
      _advertiseSocket!.broadcastEnabled = true;
      _isAdvertising = true;
      // Send immediate advertisement, then periodically.
      _sendAdvertisement();
      _advertiseTimer = Timer.periodic(_advertiseInterval, (_) {
        _sendAdvertisement();
      });
    } catch (e) {
      debugPrint('SharingDiscovery: Failed to start advertising: $e');
      _advertiseSocket?.close();
      _advertiseSocket = null;
    }
  }

  void _sendAdvertisement() {
    if (_advertiseSocket == null || !_isAdvertising) return;

    final message = utf8.encode(jsonEncode({
      'type': 'beadline_advertise',
      'deviceName': _advertiseDeviceName,
      'port': _advertisePort,
    }));

    // Send to limited broadcast — works on most LANs.
    try {
      _advertiseSocket!.send(
        message,
        InternetAddress('255.255.255.255'),
        _discoveryPort,
      );
    } catch (e) {
      debugPrint('SharingDiscovery: Broadcast send failed: $e');
    }
  }

  /// Stop advertising.
  Future<void> stopAdvertising() async {
    _isAdvertising = false;
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _advertiseSocket?.close();
    _advertiseSocket = null;
  }

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  /// Start discovering nearby Beadline sharing servers.
  Future<void> startDiscovery() async {
    if (_isDiscovering) return;

    try {
      _discoverySocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _discoveryPort,
        reuseAddress: true,
      );
      _discoverySocket!.broadcastEnabled = true;
      _isDiscovering = true;

      _discoverySocket!.listen((event) {
        if (event != RawSocketEvent.read || _discoverySocket == null) return;
        final datagram = _discoverySocket!.receive();
        if (datagram == null) return;
        _processDatagram(datagram);
      });

      _cleanupTimer = Timer.periodic(_staleTimeout, (_) {
        _removeStaleServers();
      });
    } catch (e) {
      debugPrint('SharingDiscovery: Failed to start discovery: $e');
      _discoverySocket?.close();
      _discoverySocket = null;
    }
  }

  void _processDatagram(Datagram datagram) {
    try {
      final data = utf8.decode(datagram.data);
      final json = jsonDecode(data) as Map<String, dynamic>;
      if (json['type'] != 'beadline_advertise') return;

      final deviceName = json['deviceName'] as String;
      final port = json['port'] as int;

      // Ignore our own advertisements.
      if (_isAdvertising &&
          deviceName == _advertiseDeviceName &&
          port == _advertisePort) {
        return;
      }

      // Use the sender's IP address as the host.
      final host = datagram.address.address;
      final key = '$host:$port';
      _servers[key] = _DiscoveredServerEntry(
        server: DiscoveredServer(
          deviceName: deviceName,
          host: host,
          port: port,
        ),
        lastSeen: DateTime.now(),
      );

      _notifyUpdate();
    } catch (_) {
      // Ignore malformed packets.
    }
  }

  void _removeStaleServers() {
    final now = DateTime.now();
    var changed = false;

    _servers.removeWhere((key, entry) {
      if (now.difference(entry.lastSeen) > _staleTimeout) {
        changed = true;
        return true;
      }
      return false;
    });

    if (changed) _notifyUpdate();
  }

  /// Stop discovering nearby servers.
  Future<void> stopDiscovery() async {
    _isDiscovering = false;
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _discoverySocket?.close();
    _discoverySocket = null;
    _servers.clear();
    _notifyUpdate();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void _notifyUpdate() {
    _nearbyServers.value = _servers.values
        .map((e) => e.server)
        .toList();
  }

  void dispose() {
    _nearbyServers.dispose();
  }
}

class _DiscoveredServerEntry {
  const _DiscoveredServerEntry({
    required this.server,
    required this.lastSeen,
  });

  final DiscoveredServer server;
  final DateTime lastSeen;
}
