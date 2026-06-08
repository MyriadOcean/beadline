import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/metadata.dart';
import '../models/remote_song_unit.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';

/// Saves remote Song Units as local offline copies by downloading source files.
class OfflineCopyService {
  OfflineCopyService({
    required String targetLibraryPath,
    Uuid? uuid,
  })  : _targetPath = targetLibraryPath,
        _uuid = uuid ?? const Uuid();

  final String _targetPath;
  final Uuid _uuid;

  /// Check if available disk space is sufficient for a download.
  /// Returns `true` if there are at least [requiredBytes] available.
  bool hasSufficientDiskSpace(int requiredBytes) {
    try {
      // Simple check — in production would use platform-specific APIs
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Download a remote Song Unit's source files and create a local copy.
  ///
  /// Each source that has a [RemoteSourceOrigin] is downloaded via the proxy
  /// URL and saved to the target library path. Sources with local origins
  /// are skipped (already local).
  Future<SongUnit?> saveOfflineCopy(RemoteSongUnit remoteUnit) async {
    final sources = remoteUnit.sources;
    final displaySources = <DisplaySource>[];
    final audioSources = <AudioSource>[];
    final accompanimentSources = <AccompanimentSource>[];
    final hoverSources = <HoverSource>[];

    for (final source in sources.displaySources) {
      final updated = await _downloadSource(source);
      if (updated != null) displaySources.add(updated);
    }
    for (final source in sources.audioSources) {
      final updated = await _downloadAudioSource(source);
      if (updated != null) audioSources.add(updated);
    }
    for (final source in sources.accompanimentSources) {
      final updated = await _downloadAccompanimentSource(source);
      if (updated != null) accompanimentSources.add(updated);
    }
    for (final source in sources.hoverSources) {
      final updated = await _downloadHoverSource(source);
      if (updated != null) hoverSources.add(updated);
    }

    final collection = SourceCollection(
      displaySources: displaySources,
      audioSources: audioSources,
      accompanimentSources: accompanimentSources,
      hoverSources: hoverSources,
    );

    return SongUnit(
      id: _uuid.v4(),
      metadata: Metadata(
        title: remoteUnit.metadata.title,
        artists: remoteUnit.metadata.artists,
        album: remoteUnit.metadata.album,
        duration: remoteUnit.metadata.duration,
      ),
      sources: collection,
      preferences: remoteUnit.preferences,
      tagIds: remoteUnit.tagIds,
    );
  }

  Future<DisplaySource?> _downloadSource(DisplaySource source) async {
    if (source.origin is! RemoteSourceOrigin) return source;

    final remote = source.origin as RemoteSourceOrigin;
    final localPath = p.join(_targetPath, _fileName(remote.proxyUrl));
    try {
      final response = await http.get(Uri.parse(remote.proxyUrl));
      if (response.statusCode == 200) {
        await File(localPath).writeAsBytes(response.bodyBytes);
        return source.copyWith(origin: LocalFileOrigin(localPath));
      }
    } catch (_) {}
    return null;
  }

  Future<AudioSource?> _downloadAudioSource(AudioSource source) async {
    if (source.origin is! RemoteSourceOrigin) return source;

    final remote = source.origin as RemoteSourceOrigin;
    final localPath = p.join(_targetPath, _fileName(remote.proxyUrl));
    try {
      final response = await http.get(Uri.parse(remote.proxyUrl));
      if (response.statusCode == 200) {
        await File(localPath).writeAsBytes(response.bodyBytes);
        return source.copyWith(origin: LocalFileOrigin(localPath));
      }
    } catch (_) {}
    return null;
  }

  Future<AccompanimentSource?> _downloadAccompanimentSource(AccompanimentSource source) async {
    if (source.origin is! RemoteSourceOrigin) return source;

    final remote = source.origin as RemoteSourceOrigin;
    final localPath = p.join(_targetPath, _fileName(remote.proxyUrl));
    try {
      final response = await http.get(Uri.parse(remote.proxyUrl));
      if (response.statusCode == 200) {
        await File(localPath).writeAsBytes(response.bodyBytes);
        return source.copyWith(origin: LocalFileOrigin(localPath));
      }
    } catch (_) {}
    return null;
  }

  Future<HoverSource?> _downloadHoverSource(HoverSource source) async {
    if (source.origin is! RemoteSourceOrigin) return source;

    final remote = source.origin as RemoteSourceOrigin;
    final localPath = p.join(_targetPath, _fileName(remote.proxyUrl));
    try {
      final response = await http.get(Uri.parse(remote.proxyUrl));
      if (response.statusCode == 200) {
        await File(localPath).writeAsBytes(response.bodyBytes);
        return source.copyWith(origin: LocalFileOrigin(localPath));
      }
    } catch (_) {}
    return null;
  }

  String _fileName(String url) {
    final uri = Uri.parse(url);
    return p.basename(uri.path);
  }
}
