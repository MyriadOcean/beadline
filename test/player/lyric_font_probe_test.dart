// diagnostic only — not a deliverable.
//
// Establishes whether a Flutter widget render can serve as the *reference*
// for the requirement-1 local comparison (harness (b)).
//
// Two facts have to hold, and both were assumed rather than measured:
//
//   1. A family declared under `fonts:` in `pubspec.yaml` resolves under
//      `flutter test`.  It does NOT — Flutter 3.41.9's test binding loads no
//      pubspec fonts, so an unloaded family falls through to the harness's
//      Ahem fallback (solid boxes).  A reference rendered that way would
//      compare the harness's boxes against the Rust renderer's real glyphs.
//
//   2. `FontLoader.load()` never completes under `flutter test` (a claim
//      carried in this repo's notes).  This test checks it directly, because
//      if it does complete — inside `runAsync`, where real async engine work
//      can actually run — then the reference is obtainable after all and the
//      harness is unblocked.
//
// The assertions are written so the output says which of the two is true.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beadline/models/lyric_font.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _frameKey = Key('lyric-font-probe-frame');

Future<Uint8List> _render(WidgetTester tester, String family) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _frameKey,
        child: SizedBox(
          width: 800,
          height: 200,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '星辰大海',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 64, fontFamily: family),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  // `toImage` does real engine work, which the test's fake-async zone will
  // never pump — awaiting it outside `runAsync` hangs instead of failing.
  final pixels = await tester.runAsync(() async {
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(_frameKey));
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return bytes!.buffer.asUint8List();
  });
  return pixels!;
}

void main() {
  testWidgets('bundled font: pubspec vs FontLoader', (tester) async {
    final assetPath = kLyricFontAssets[kBundledLyricFontFamily]!;
    final raw = await rootBundle.load(assetPath);
    final fontBytes = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);

    // Fact 1: does a pubspec-declared family resolve on its own?
    final pubspecOnly = await _render(tester, kBundledLyricFontFamily);
    final fallback = await _render(tester, 'NoSuchFontFamilyExists');
    final pubspecResolves =
        pubspecOnly.length == fallback.length &&
        pubspecOnly.asMap().entries.any((e) => e.value != fallback[e.key]);

    // Fact 2: does FontLoader complete at all, inside runAsync?
    var fontLoaderCompleted = false;
    final loader = FontLoader(kBundledLyricFontFamily)
      ..addFont(Future<ByteData>.value(
          ByteData.view(fontBytes.buffer, fontBytes.offsetInBytes, fontBytes.length)));
    try {
      await tester.runAsync(() => loader.load());
      fontLoaderCompleted = true;
    } catch (_) {
      fontLoaderCompleted = false;
    }

    debugPrint('[font-probe] pubspec family resolves under flutter test: '
        '$pubspecResolves');
    debugPrint('[font-probe] FontLoader.load() completes inside runAsync: '
        '$fontLoaderCompleted');

    // After an explicit load the family MUST resolve — that is the property
    // harness (b) depends on to produce a real reference image.
    final afterLoad = await _render(tester, kBundledLyricFontFamily);
    final differsFromFallback = afterLoad.length == fallback.length &&
        afterLoad.asMap().entries.any((e) => e.value != fallback[e.key]);

    debugPrint('[font-probe] render differs from Ahem after FontLoader: '
        '$differsFromFallback');

    expect(
      differsFromFallback,
      isTrue,
      reason: 'with the font loaded explicitly, the widget render must use '
          'real glyphs — otherwise no Flutter render can serve as the '
          'requirement-1 reference and harness (b) needs a different source',
    );
  });
}
