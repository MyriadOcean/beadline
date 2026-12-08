//! Generate the third-party notices that must ship inside the app.
//!
//! `cargo metadata` gives the exact crate set, but the obligation follows what
//! is actually *linked into the binary*, not everything in the lockfile. So the
//! reachable set comes from `cargo tree` for the platform being built, and each
//! crate's own `LICENSE` file is embedded verbatim.
//!
//! Run from the repository root:
//!
//!   dart run tool/gen_notices.dart            # all shipped ABIs
//!   dart run tool/gen_notices.dart android    # just Android
//!
//! Output is `assets/licenses/third_party_notices.txt`, registered as a Flutter
//! asset and shown from Settings → About.
//!
//! Flutter's own `NOTICES.Z` only covers Dart/pub packages; it never looks at
//! Rust, so without this the ~300 statically-linked crates (OpenH264 and rav1d
//! under BSD-2-Clause, tiny-skia under BSD-3-Clause, symphonia under MPL-2.0)
//! ship with no notice at all.

import 'dart:convert';
import 'dart:io';

/// Packages built from this workspace; they are covered by `LICENSE`, not here.
const _ownCrates = {
  'beadline',
  'beadline-cache',
  'beadline-capture',
  'beadline-cast',
  'beadline-core',
  'beadline-lyrics',
  'beadline-mux',
  'beadline-picture',
  'beadline-sharing',
  'beadline-tags',
  'ffi_beadline',
};

/// Crate-root filename prefixes that count as a license text.
const _licensePrefixes = ['LICENSE', 'LICENCE', 'COPYING'];

Future<void> main(List<String> args) async {
  final only = args.isEmpty ? null : args.first;
  final targets = <String>[
    'aarch64-linux-android',
    'x86_64-linux-android',
  ].where((t) => only == null || t.contains(only)).toList();

  stdout.writeln('Resolving cargo metadata…');
  final metadata = jsonDecode(
    await _run('cargo', ['metadata', '--format-version', '1']),
  ) as Map<String, dynamic>;

  final packages = <String, Map<String, dynamic>>{
    for (final p in metadata['packages'] as List)
      (p['name'] as String): p as Map<String, dynamic>,
  };

  // Union of every platform's reachable set: the APK ships one .so per ABI, and
  // a user-facing notice list must cover all of them.
  final linked = <String>{};
  for (final target in targets) {
    stdout.writeln('Collecting crates linked for $target…');
    final tree = await _run('cargo', [
      'tree',
      '-p',
      'ffi_beadline',
      '--target',
      target,
      '--edges',
      'normal',
      '--prefix',
      'none',
    ]);
    for (final line in const LineSplitter().convert(tree)) {
      final name = line.trim().split(' ').first.replaceAll(RegExp(r'\s'), '');
      if (name.isEmpty || name == 'warning:' || name.startsWith('package:')) {
        continue;
      }
      if (!packages.containsKey(name)) continue;
      if (_ownCrates.contains(name)) continue;
      linked.add(name);
    }
  }

  // The workspace's own crates are reachable from ffi_beadline's tree too; the
  // `_ownCrates` filter above already removes them.
  final names = linked.toList()..sort();

  final buffer = StringBuffer()
    ..writeln('Beadline — Third-Party Notices (Rust)')
    ..writeln('=' * 78)
    ..writeln()
    ..writeln(
      'Beadline itself is licensed under the GNU Affero General Public '
      'License v3.0. The components below keep the licenses their authors '
      'gave them; those terms govern those components.',
    )
    ..writeln()
    ..writeln(
      'This file is generated at build time from the crates actually linked '
      'into the application binary. Dart and Flutter packages are listed '
      'separately in Flutter\'s own NOTICES asset.',
    )
    ..writeln()
    ..writeln('Total components: ${names.length}')
    ..writeln();

  // Grouping by license makes the list legible and shows the reader which
  // terms apply where.
  final byLicense = <String, List<String>>{};
  for (final name in names) {
    final license = (packages[name]!['license'] as String?) ?? 'UNSPECIFIED';
    byLicense.putIfAbsent(license, () => []).add(name);
  }
  buffer
    ..writeln('Index by license')
    ..writeln('-' * 78);
  final licenses = byLicense.keys.toList()..sort();
  for (final license in licenses) {
    buffer.writeln('$license:');
    buffer.writeln('  ${byLicense[license]!.join(', ')}');
    buffer.writeln();
  }

  var withText = 0;
  var withoutText = 0;
  final missing = <String>[];

  for (final name in names) {
    final pkg = packages[name]!;
    final version = pkg['version'] as String;
    final license = (pkg['license'] as String?) ?? 'UNSPECIFIED';
    final root = File(pkg['manifest_path'] as String).parent.path;

    buffer
      ..writeln('=' * 78)
      ..writeln('$name $version')
      ..writeln('License: $license')
      ..writeln('-' * 78);

    final files = _licenseFiles(root);
    if (files.isEmpty) {
      // A thin wrapper crate (e.g. `openh264` over `openh264-sys2`) often
      // carries no text of its own. Point at the sibling that does instead of
      // claiming nothing exists, so the reader can still find the terms.
      final sibling = _siblingWithLicense(name, packages);
      withoutText++;
      missing.add('$name $version ($license)');
      buffer
        ..writeln(
          'This crate ships no license file; its manifest declares '
          '$license.',
        );
      if (sibling != null) {
        buffer.writeln(
          'The terms are reproduced under "$sibling", which bundles the same '
          'code.',
        );
      }
      buffer.writeln();
      continue;
    }

    withText++;
    for (final file in files) {
      buffer
        ..writeln('[${file.path.split('/').last}]')
        ..writeln(_readLicense(file))
        ..writeln();
    }
  }

  final out = File('assets/licenses/third_party_notices.txt');
  await out.parent.create(recursive: true);
  await out.writeAsString(buffer.toString());

  stdout
    ..writeln()
    ..writeln('Wrote ${out.path} (${await out.length()} bytes)')
    ..writeln('  components: ${names.length}')
    ..writeln('  with embedded license text: $withText')
    ..writeln('  identifier-only: $withoutText');

  if (missing.isNotEmpty) {
    stdout.writeln('Identifier-only crates:');
    for (final entry in missing) {
      stdout.writeln('  $entry');
    }
  }
}

/// The `-sys` wrapper that bundles `name`'s upstream source, when one exists.
///
/// License text for a C library normally lives with the vendored upstream code
/// (in the `-sys` crate), not in the ergonomic wrapper the project depends on.
String? _siblingWithLicense(
  String name,
  Map<String, Map<String, dynamic>> packages,
) {
  for (final suffix in ['-sys2', '-sys']) {
    final candidate = '$name$suffix';
    final pkg = packages[candidate];
    if (pkg == null) continue;
    if (_licenseFiles(File(pkg['manifest_path'] as String).parent.path)
        .isNotEmpty) {
      return '$candidate ${pkg['version']}';
    }
  }
  return null;
}

/// License files directly in the crate root, and the two well-known spots that
/// keep a vendored dependency's own license (`upstream/`, `vendor/`).
///
/// Only the crate root is scanned by default: pulling in every `LICENSE` under
/// a bundled dependency tree would bloat the asset with text that does not
/// govern this binary. `openh264-sys2` is the exception that matters, because
/// the BSD-2-Clause text that must travel with the binary lives in
/// `upstream/LICENSE` rather than the crate root.
List<File> _licenseFiles(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return const [];
  final found = <File>[];

  void collect(Directory d) {
    for (final entity in d.listSync()) {
      if (entity is! File) continue;
      final name = entity.path.split('/').last.toUpperCase();
      if (_licensePrefixes.any(name.startsWith)) found.add(entity);
    }
  }

  collect(dir);
  for (final sub in ['upstream', 'vendor']) {
    final d = Directory('$root/$sub');
    if (d.existsSync()) collect(d);
  }
  found.sort((a, b) => a.path.compareTo(b.path));
  return found;
}

/// Read a license file as text, tolerating a BOM and CRLF.
String _readLicense(File file) {
  var text = file.readAsStringSync();
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  return text.replaceAll('\r\n', '\n').trimRight();
}

Future<String> _run(String exe, List<String> args) async {
  final result = await Process.run(exe, args);
  if (result.exitCode != 0) {
    stderr.writeln(result.stderr);
    throw ProcessException(exe, args, 'exit ${result.exitCode}');
  }
  return result.stdout as String;
}
