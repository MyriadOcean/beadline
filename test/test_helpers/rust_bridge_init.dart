import 'dart:io';

import 'package:beadline/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:path/path.dart' as p;

/// Initializes the Rust bridge for integration tests.
///
/// The sharing layer (server/client/discovery) and the library repository are
/// Rust-backed: their tests exercise the real Rust implementation over FFI.
///
/// `flutter test` runs the Native Assets build hook (`hook/build.dart`) and
/// leaves the Cargo output under `.dart_tool/hooks_runner`. Plain unit tests do
/// not get that library on the dynamic loader path, so this helper opens it by
/// absolute path. For `dart test` (which does not run build hooks), fall back
/// to a manually built library:
///
///     cargo build -p ffi_beadline
///
/// The path can be overridden with the `BEADLINE_TEST_RUST_LIB` environment
/// variable. Must be called at most once per test process (e.g. from
/// `setUpAll`).
Future<void> initRustBridgeForTests() async {
  final libPath = _resolveRustLibrary();
  await RustLib.init(externalLibrary: ExternalLibrary.open(libPath));
}

String _resolveRustLibrary() {
  final override = Platform.environment['BEADLINE_TEST_RUST_LIB'];
  if (override != null && File(override).existsSync()) {
    return override;
  }

  final projectRoot = _findProjectRoot();
  final fileName = _libraryFileName();

  // Native Assets output, produced by `flutter test` / `flutter run`.
  // Restrict to the host target triple: a preceding `flutter build apk`
  // leaves an Android `.so` under the same tree, and loading it on the host
  // fails with "cannot open shared object file".
  final hookLibrary = _findNewest(
    Directory(p.join(projectRoot.path, '.dart_tool', 'hooks_runner')),
    fileName,
    accept: _isHostTarget,
  );
  if (hookLibrary != null) {
    return hookLibrary.path;
  }

  // Manual `cargo build -p ffi_beadline` fallback.
  for (final relative in [
    p.join('target', 'debug', fileName),
    p.join('target', 'release', fileName),
    p.join('crates', 'ffi_beadline', 'target', 'debug', fileName),
    p.join('crates', 'ffi_beadline', 'target', 'release', fileName),
  ]) {
    final candidate = File(p.join(projectRoot.path, relative));
    if (candidate.existsSync()) {
      return candidate.path;
    }
  }

  throw StateError(
    'libffi_beadline not found. Run `flutter test` (the Native Assets hook '
    'builds it) or `cargo build -p ffi_beadline`, or set '
    'BEADLINE_TEST_RUST_LIB to its path.',
  );
}

/// Walks up from the current directory until the Flutter package root.
Directory _findProjectRoot() {
  var dir = Directory.current;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      return Directory.current;
    }
    dir = parent;
  }
}

String _libraryFileName() {
  if (Platform.isWindows) return 'ffi_beadline.dll';
  if (Platform.isMacOS) return 'libffi_beadline.dylib';
  return 'libffi_beadline.so';
}

/// Newest matching file under [root], skipping Cargo's `deps/` duplicate.
File? _findNewest(
  Directory root,
  String fileName, {
  bool Function(String path)? accept,
}) {
  if (!root.existsSync()) return null;
  File? newest;
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File || p.basename(entity.path) != fileName) continue;
    final segments = p.split(entity.path);
    if (segments.contains('deps')) continue;
    if (accept != null && !accept(entity.path)) continue;
    if (newest == null ||
        entity.statSync().modified.isAfter(newest.statSync().modified)) {
      newest = entity;
    }
  }
  return newest;
}

/// Whether [path] lives under the host's Cargo target triple.
///
/// Native Assets output is laid out as
/// `.../target/<triple>/<profile>/...`. On non-Android hosts, Android
/// triples (e.g. `aarch64-linux-android`) and desktop triples can coexist in
/// the same cache, so pick the one this process can actually load.
bool _isHostTarget(String path) {
  final segments = p.split(path);
  final targetIndex = segments.lastIndexOf('target');
  if (targetIndex < 0 || targetIndex + 1 >= segments.length) return true;
  final triple = segments[targetIndex + 1];
  if (Platform.isLinux) return triple.endsWith('linux-gnu');
  if (Platform.isMacOS) return triple.endsWith('apple-darwin');
  if (Platform.isWindows) {
    return triple.endsWith('windows-msvc') || triple.endsWith('windows-gnu');
  }
  return true;
}
