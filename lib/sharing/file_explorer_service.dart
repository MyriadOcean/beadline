import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/settings_storage.dart';

/// Opens a directory path in the OS file explorer.
///
/// - Windows: explorer
/// - macOS: open
/// - Linux: xdg-open
Future<void> revealInExplorer(String path) async {
  if (Platform.isWindows) {
    await Process.run('explorer', [path]);
  } else if (Platform.isMacOS) {
    await Process.run('open', [path]);
  } else if (Platform.isLinux) {
    await Process.run('xdg-open', [path]);
  } else {
    debugPrint('revealInExplorer: unsupported platform');
  }
}

/// Returns the configuration directory (where settings.json lives).
Future<String> getConfigDirectory() async {
  if (Platform.isLinux) {
    final home = Platform.environment['HOME'] ?? '/home';
    return '$home/.config/beadline';
  } else if (Platform.isMacOS) {
    final appSupport = await getApplicationSupportDirectory();
    return '${appSupport.path}/beadline';
  } else if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'] ?? r'C:\Users\Public';
    return '$appData\\beadline';
  }
  return (await getApplicationDocumentsDirectory()).path;
}

/// Returns the thumbnail cache directory.
Future<String> getThumbnailCacheDirectory() async {
  final storage = SettingsStorage();
  return p.join(await storage.getSettingsDirectoryPath(), 'thumbnail_cache');
}
