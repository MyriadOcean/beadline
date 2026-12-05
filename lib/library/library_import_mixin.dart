import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song_unit.dart';
import 'import_export_service.dart';
import 'library_repository.dart';
import 'library_view_model.dart' show LibraryState;

mixin LibraryImportMixin on Notifier<LibraryState> {
  ImportExportService? get importExportService;
  LibraryRepository get libraryRepository;

  void updateProgress(int current, int total, String message);

  /// Import Song Units from a ZIP file
  Future<ImportResult?> importSongUnits(File zipFile) async {
    if (importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final result = await importExportService!.importFromZip(
        zipFile,
        onProgress: updateProgress,
      );
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
      return result;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Export a single Song Unit to a ZIP file
  Future<File?> exportSongUnit(String songUnitId, {String? outputPath}) async {
    if (importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(
          error: 'Song Unit not found',
          isOperationInProgress: false,
        );
        return null;
      }
      final file = await importExportService!.exportSongUnit(
        songUnit,
        onProgress: updateProgress,
        outputPath: outputPath,
      );
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
      return file;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Export multiple Song Units to a batch ZIP file
  Future<File?> exportSongUnits(
    List<String> songUnitIds, {
    String? outputPath,
  }) async {
    if (importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final songUnits = <SongUnit>[];
      for (final id in songUnitIds) {
        final songUnit = await libraryRepository.getSongUnit(id);
        if (songUnit != null) {
          songUnits.add(songUnit);
        }
      }
      if (songUnits.isEmpty) {
        state = state.copyWith(
          error: 'No Song Units found to export',
          isOperationInProgress: false,
        );
        return null;
      }
      final file = await importExportService!.exportSongUnits(
        songUnits,
        onProgress: updateProgress,
        outputPath: outputPath,
      );
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
      return file;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Export all Song Units
  Future<File?> exportAllSongUnits({String? outputPath}) async {
    final allUnits = await libraryRepository.getAllSongUnits();
    return exportSongUnits(
      allUnits.map((u) => u.id).toList(),
      outputPath: outputPath,
    );
  }

  /// Export a single Song Unit to ZIP bytes (no file written).
  Future<Uint8List?> exportSongUnitToBytes(String songUnitId) async {
    if (importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(
          error: 'Song Unit not found',
          isOperationInProgress: false,
        );
        return null;
      }
      final bytes = await importExportService!.exportSongUnitToBytes(
        songUnit,
        onProgress: updateProgress,
      );
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
      return bytes;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Export multiple Song Units to ZIP bytes (no file written).
  Future<Uint8List?> exportSongUnitsToBytes(List<String> songUnitIds) async {
    if (importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final songUnits = <SongUnit>[];
      for (final id in songUnitIds) {
        final songUnit = await libraryRepository.getSongUnit(id);
        if (songUnit != null) {
          songUnits.add(songUnit);
        }
      }
      if (songUnits.isEmpty) {
        state = state.copyWith(
          error: 'No Song Units found to export',
          isOperationInProgress: false,
        );
        return null;
      }
      final bytes = await importExportService!.exportSongUnitsToBytes(
        songUnits,
        onProgress: updateProgress,
      );
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
      return bytes;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }
}
