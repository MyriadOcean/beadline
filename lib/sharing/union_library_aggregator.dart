import 'package:flutter/foundation.dart';

import '../models/remote_song_unit.dart';

/// Aggregates Song Units from multiple peer catalogs into a unified set.
///
/// Provides a merged view of shared Song Units across all connected peers
/// in a sharing session. Tracks origin user for each Song Unit entry.
class UnionLibraryAggregator {
  final Map<String, _PeerCatalog> _peers = {};

  /// Add a peer's catalog to the union library.
  void addPeerCatalog(String peerId, List<RemoteSongUnit> catalog) {
    _peers[peerId] = _PeerCatalog(peerId: peerId, catalog: catalog);
    _notifyUpdate();
  }

  /// Remove a peer and their Song Units from the union library.
  void removePeer(String peerId) {
    _peers.remove(peerId);
    _notifyUpdate();
  }

  /// Get the deduplicated union of all Song Unit IDs across all peers.
  /// Uses the song unit's [id] for deduplication.
  List<RemoteSongUnit> get unionLibrary {
    final seen = <String>{};
    final result = <RemoteSongUnit>[];
    for (final peer in _peers.values) {
      for (final unit in peer.catalog) {
        if (seen.add(unit.id)) {
          result.add(unit);
        }
      }
    }
    return result;
  }

  /// Get the origin user ID for a given Song Unit.
  String? originUserIdFor(String songUnitId) {
    for (final peer in _peers.values) {
      for (final unit in peer.catalog) {
        if (unit.id == songUnitId) return unit.originUserId;
      }
    }
    return null;
  }

  /// Whether the aggregator has any peer catalogs.
  bool get hasPeers => _peers.isNotEmpty;

  /// Number of connected peers.
  int get peerCount => _peers.length;

  /// Total number of unique Song Units across all peers.
  int get totalUniqueUnits => unionLibrary.length;

  final ValueNotifier<List<RemoteSongUnit>> _unionNotifier = ValueNotifier(
    const [],
  );
  ValueNotifier<List<RemoteSongUnit>> get unionLibraryNotifier =>
      _unionNotifier;

  void _notifyUpdate() {
    _unionNotifier.value = unionLibrary;
  }

  void dispose() {
    _unionNotifier.dispose();
  }
}

class _PeerCatalog {
  const _PeerCatalog({required this.peerId, required this.catalog});
  final String peerId;
  final List<RemoteSongUnit> catalog;
}
