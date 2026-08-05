import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/remote_song_unit.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import 'library_repository.dart';

/// Progress of a download operation.
class DownloadProgress {
  const DownloadProgress({
    required this.songUnitId,
    required this.currentSource,
    required this.totalSources,
    required this.bytesDownloaded,
    required this.totalBytes,
    this.error,
  });

  final String songUnitId;
  final int currentSource;
  final int totalSources;
  final int bytesDownloaded;
  final int totalBytes;
  final String? error;

  double get fraction => totalBytes > 0 ? bytesDownloaded / totalBytes : 0;
  bool get isComplete => currentSource >= totalSources && error == null;
}

/// Downloads remote song units from a sharing server and stores them locally.
///
/// When a download is initiated, the target queue ID is recorded.
/// When the download completes, the song unit is added to that queue.
/// If the queue no longer exists, the song unit is added to the library only.
class RemoteSongDownloadService {
  RemoteSongDownloadService({required LibraryRepository libraryRepository})
    : _libraryRepository = libraryRepository;

  final LibraryRepository _libraryRepository;

  final Map<String, StreamController<DownloadProgress>> _downloadControllers =
      {};
  final Map<String, String> _targetQueueIds = {};
  final Map<String, Completer<SongUnit?>> _downloadCompleters = {};

  /// Download a remote song unit.
  ///
  /// [targetQueueId] is the queue to add the song to once downloaded.
  /// Returns a stream of download progress and, on completion, the SongUnit.
  Stream<DownloadProgress> downloadRemoteSong(
    RemoteSongUnit remote, {
    String? targetQueueId,
  }) {
    final controller = StreamController<DownloadProgress>.broadcast();
    _downloadControllers[remote.id] = controller;

    if (targetQueueId != null) {
      _targetQueueIds[remote.id] = targetQueueId;
    }

    _performDownload(remote, controller);

    return controller.stream;
  }

  /// Download multiple remote song units in bulk.
  Stream<DownloadProgress> downloadMultiple(
    List<RemoteSongUnit> remotes, {
    String? targetQueueId,
  }) {
    final controller = StreamController<DownloadProgress>.broadcast();

    _downloadInSequence(remotes, targetQueueId, controller);

    return controller.stream;
  }

  /// Get the target queue ID recorded for a download (if any).
  String? getTargetQueueId(String songUnitId) {
    return _targetQueueIds[songUnitId];
  }

  /// Cancel a download.
  void cancelDownload(String songUnitId) {
    _downloadControllers[songUnitId]?.close();
    _downloadControllers.remove(songUnitId);
    _downloadCompleters[songUnitId]?.complete(null);
    _downloadCompleters.remove(songUnitId);
    _targetQueueIds.remove(songUnitId);
  }

  Future<void> _performDownload(
    RemoteSongUnit remote,
    StreamController<DownloadProgress> controller,
  ) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final libraryDir = Directory(p.join(directory.path, 'library'));
      if (!libraryDir.existsSync()) {
        libraryDir.createSync(recursive: true);
      }

      // Count total sources to download
      final sources = <Source>[];
      sources.addAll(remote.sources.audioSources);
      if (remote.sources.accompanimentSources.isNotEmpty) {
        sources.addAll(remote.sources.accompanimentSources);
      }
      sources.addAll(remote.sources.displaySources);
      sources.addAll(remote.sources.hoverSources);

      final downloadedSources = <Map<String, dynamic>>[];
      var currentIndex = 0;
      final totalSources = sources.length;

      for (final source in sources) {
        currentIndex++;
        if (controller.isClosed) return;

        controller.add(
          DownloadProgress(
            songUnitId: remote.id,
            currentSource: currentIndex,
            totalSources: totalSources,
            bytesDownloaded: 0,
            totalBytes: 1,
          ),
        );

        if (source.origin is RemoteSourceOrigin) {
          // Download via proxy
          final origin = source.origin as RemoteSourceOrigin;
          final downloadedPath = await _downloadSource(origin, libraryDir);
          if (downloadedPath != null) {
            // Convert remote origin to local file origin
            final localOrigin = LocalFileOrigin(downloadedPath);
            // Create a copy of the source with local origin
            downloadedSources.add({
              'source': source,
              'origin': localOrigin,
              'type': source.sourceType,
            });
          }
        } else {
          // Non-remote sources pass through as-is
          downloadedSources.add({
            'source': source,
            'origin': source.origin,
            'type': source.sourceType,
          });
        }
      }

      // Build final SourceCollection with local origins
      final newSources = _buildSourcesCollection(downloadedSources);

      // Create SongUnit
      final songUnit = SongUnit(
        id: remote.id,
        metadata: remote.metadata,
        sources: newSources,
        preferences: remote.preferences,
        tagIds: remote.tagIds,
        libraryLocationId: 'remote:${remote.originServerUrl}',
      );

      // Insert into library
      await _libraryRepository.addSongUnit(songUnit);

      if (!controller.isClosed) {
        controller.add(
          DownloadProgress(
            songUnitId: remote.id,
            currentSource: totalSources,
            totalSources: totalSources,
            bytesDownloaded: 1,
            totalBytes: 1,
          ),
        );
        controller.close();
      }
    } catch (e) {
      if (!controller.isClosed) {
        controller.add(
          DownloadProgress(
            songUnitId: remote.id,
            currentSource: 0,
            totalSources: 0,
            bytesDownloaded: 0,
            totalBytes: 0,
            error: e.toString(),
          ),
        );
        controller.close();
      }
    } finally {
      _downloadControllers.remove(remote.id);
    }
  }

  Future<String?> _downloadSource(
    RemoteSourceOrigin origin,
    Directory targetDir,
  ) async {
    try {
      final uri = Uri.parse(origin.proxyUrl);
      final client = HttpClient();
      final request = await client.getUrl(uri);
      final response = await request.close();

      if (response.statusCode != 200) {
        return null;
      }

      final fileName = p.basename(uri.path);
      final targetPath = p.join(targetDir.path, fileName);
      final file = File(targetPath);

      await response.pipe(file.openWrite());
      client.close();

      return targetPath;
    } catch (e) {
      debugPrint('RemoteSongDownloadService: Failed to download source: $e');
      return null;
    }
  }

  SourceCollection _buildSourcesCollection(
    List<Map<String, dynamic>> downloaded,
  ) {
    final audioSources = <AudioSource>[];
    final accompanimentSources = <AccompanimentSource>[];
    final displaySources = <DisplaySource>[];
    final hoverSources = <HoverSource>[];

    for (final entry in downloaded) {
      final source = entry['source'] as Source;
      final origin = entry['origin'] as SourceOrigin;

      if (source is AudioSource) {
        audioSources.add(
          AudioSource(
            id: source.id,
            origin: origin,
            priority: source.priority,
            displayName: source.displayName,
            format: source.format,
            duration: source.duration,
            offset: source.offset,
            linkedVideoSourceId: source.linkedVideoSourceId,
          ),
        );
      } else if (source is AccompanimentSource) {
        accompanimentSources.add(
          AccompanimentSource(
            id: source.id,
            origin: origin,
            priority: source.priority,
            displayName: source.displayName,
            format: source.format,
            duration: source.duration,
            offset: source.offset,
          ),
        );
      } else if (source is DisplaySource) {
        displaySources.add(
          DisplaySource(
            id: source.id,
            origin: origin,
            priority: source.priority,
            displayName: source.displayName,
            displayType: source.displayType,
            duration: source.duration,
            offset: source.offset,
          ),
        );
      } else if (source is HoverSource) {
        hoverSources.add(
          HoverSource(
            id: source.id,
            origin: origin,
            priority: source.priority,
            displayName: source.displayName,
            format: source.format,
            offset: source.offset,
          ),
        );
      }
    }

    return SourceCollection(
      audioSources: audioSources,
      accompanimentSources: accompanimentSources,
      displaySources: displaySources,
      hoverSources: hoverSources,
    );
  }

  Future<void> _downloadInSequence(
    List<RemoteSongUnit> remotes,
    String? targetQueueId,
    StreamController<DownloadProgress> controller,
  ) async {
    for (final remote in remotes) {
      if (controller.isClosed) return;

      final subController = StreamController<DownloadProgress>();
      final sub = subController.stream.listen((progress) {
        controller.add(progress);
      });

      _performDownload(remote, subController);

      await subController.stream.lastWhere(
        (p) => p.isComplete || p.error != null,
      );

      await sub.cancel();
    }

    if (!controller.isClosed) {
      controller.close();
    }
  }

  void dispose() {
    for (final c in _downloadControllers.values) {
      c.close();
    }
    _downloadControllers.clear();
    _targetQueueIds.clear();
  }
}
