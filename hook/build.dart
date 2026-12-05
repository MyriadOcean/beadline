import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

/// Native Assets build hook for the Rust core.
///
/// Replaces the CargoKit `rust_builder/` plugin. Flutter runs this hook for
/// every build and `flutter test`, which builds the workspace crate with Cargo
/// and registers the resulting dynamic/static library as a code asset.
///
/// The builder defaults to a release Cargo build. That is deliberate: the cast
/// pipeline's real-time factor must stay > 1, and the previous CargoKit setup
/// already forced release Rust for every Android variant (debug Rust measured
/// ~40x slower). Do not switch this to debug for faster local builds.
void main(List<String> args) async {
  await build(args, (input, output) async {
    // Flutter invokes hooks in separate data-asset and code-asset passes.
    // `input.config.code` throws unless this invocation is building code
    // assets; this hook only produces the Rust code asset.
    if (!input.config.buildCodeAssets) return;

    final code = input.config.code;
    if (code.targetOS == OS.android &&
        code.targetArchitecture == Architecture.arm) {
      // Flutter invokes Android hooks for armv7 as well, even though
      // android/app/build.gradle.kts packages only arm64-v8a and x86_64.
      // Emit no asset for armv7: rav1d cannot build for it, and the APK
      // filters it out anyway.
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'crates/ffi_beadline',
      extraCargoEnvironmentVariables: _cargoEnvironment(),
    ).run(input: input, output: output);
  });
}

/// Flutter's Native Assets hook runner only forwards an allowlist of parent
/// environment variables. `PKG_CONFIG_PATH` is not on that list, but Nix's
/// `NIX_CFLAGS_COMPILE` is. Reconstruct the pkg-config search path from the
/// `-isystem .../include` entries so build scripts (e.g. `glib-sys`) can find
/// their `.pc` files without requiring a non-hermetic environment.
Map<String, String> _cargoEnvironment() {
  final pkgConfigPath =
      Platform.environment['PKG_CONFIG_PATH'] ?? _pkgConfigPathFromNixCflags();
  if (pkgConfigPath == null || pkgConfigPath.isEmpty) {
    return const {};
  }
  return {'PKG_CONFIG_PATH': pkgConfigPath};
}

String? _pkgConfigPathFromNixCflags() {
  final cflags = Platform.environment['NIX_CFLAGS_COMPILE'];
  if (cflags == null) return null;

  final separator = Platform.isWindows ? ';' : ':';
  final directories = <String>{};
  for (final match in RegExp(
    r'(?:-isystem\s+|-I\s*)(\S+)',
  ).allMatches(cflags)) {
    final include = match.group(1)!;
    if (!include.endsWith('/include')) continue;
    final prefix = include.substring(0, include.length - '/include'.length);
    for (final relative in ['lib/pkgconfig', 'share/pkgconfig']) {
      final directory = '$prefix/$relative';
      if (Directory(directory).existsSync()) {
        directories.add(directory);
      }
    }
  }
  return directories.isEmpty ? null : directories.join(separator);
}
