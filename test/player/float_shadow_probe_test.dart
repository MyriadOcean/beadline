// diagnostic only — not a deliverable
//
// Isolates what paints the opaque 431x131 rectangle in
// `build/fidelity/reference/floating_mid.png`. The fidelity harness reports it
// as ink, but ink alone cannot say which layer produced it, and guessing has
// already cost one wrong model of `FloatingLyricsWindow`'s geometry.
//
// Renders four candidates side by side on a transparent background and prints
// the alpha profile through the middle of each. A hard 0 -> 255 step that stops
// at `panel +/- 16` identifies the source unambiguously.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _surface = Size(1280, 720);
const _k = Key('probe');

/// Wraps one candidate in a repaint boundary of known size.
Widget _wrap(Widget child) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: _surface),
      child: RepaintBoundary(
        key: _k,
        child: SizedBox(
          width: _surface.width,
          height: _surface.height,
          child: Stack(
            children: [
              Positioned(
                left: 100,
                top: 100,
                child: SizedBox(width: 400, height: 100, child: child),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<Uint8List> _grab(WidgetTester tester) async {
  final out = await tester.runAsync(() async {
    final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(_k));
    final img = await b.toImage(pixelRatio: 1);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  return out!;
}

void _profile(String label, Uint8List px, int y) {
  const w = 1280;
  var nz = 0, mx = 0;
  var x0 = 9999, y0 = 9999, x1 = -1, y1 = -1;
  for (var i = 0; i < px.length; i += 4) {
    if (px[i + 3] != 0) {
      nz++;
      if (px[i + 3] > mx) mx = px[i + 3];
      final p = i ~/ 4, x = p % w, y = p ~/ w;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    }
  }
  debugPrint('[probe] $label nz=$nz max=$mx box=[$x0,$y0..$x1,$y1]');
  final row = <int>[];
  for (var x = 0; x < w; x++) row.add(px[(y * w + x) * 4 + 3]);
  // Compress into runs so a hard step is obvious next to a falloff.
  if (label == 'text-shadow-40') {
    // How far does the red shadow reach past the glyph run, and is the
    // falloff smooth or a step? Sample left of the text.
    final raw = <String>[];
    for (var x = 380; x <= 470; x += 6) {
      final j = (y * w + x) * 4;
      raw.add('x=$x:${px[j + 3]}');
    }
    debugPrint('[probe] $label falloff: ${raw.join(' ')}');
  }
  if (label == 'blurred-only-40') {
    final raw = <String>[];
    for (var x = 40; x <= 108; x += 4) {
      raw.add('x=$x:${row[x]}');
    }
    debugPrint('[probe] $label falloff: ${raw.join(' ')}');
  }
  final runs = <String>[];
  var start = 0, cur = row[0];
  for (var i = 1; i < w; i++) {
    if (row[i] != cur) {
      if (i - start >= 2) runs.add('$start..${i - 1}=$cur');
      start = i;
      cur = row[i];
    }
  }
  runs.add('$start..${w - 1}=$cur');
  debugPrint('[probe] $label y=$y: ${runs.take(14).join(' ')}');
}

Future<void> _one(
  WidgetTester tester,
  String label,
  Widget child,
) async {
  await tester.pumpWidget(_wrap(child));
  await tester.pump();
  final px = await _grab(tester);
  _profile(label, px, 150);
}

void main() {
  testWidgets('floating shadow probe', (tester) async {
    await tester.binding.setSurfaceSize(_surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _one(
      tester,
      'container-only',
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color.fromARGB(217, 0, 0, 0),
          border: Border.all(color: const Color(0x8000FFFF), width: 2),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: const Color(0x4D00FFFF),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        child: const SizedBox.expand(),
      ),
    );

    await _one(
      tester,
      'material-elevation-16',
      Material(
        elevation: 16,
        borderRadius: BorderRadius.circular(12),
        color: Colors.transparent,
        child: Container(
          width: 400,
          height: 100,
          decoration: BoxDecoration(
            color: const Color.fromARGB(217, 0, 0, 0),
            border: Border.all(color: const Color(0x8000FFFF), width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );

    // Extreme case: no spread, a very large blur. If blur is being applied at
    // all this must show a long smooth falloff; if it comes back as a hard
    // edge the rasterizer is dropping `MaskFilter` and every Shadow in the
    // reference is a hard silhouette, not a glow.
    await _one(
      tester,
      'blurred-only-40',
      DecoratedBox(
        decoration: const BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Color(0xFFFFFFFF),
              blurRadius: 40,
              spreadRadius: 0,
            ),
          ],
        ),
        child: Container(
          width: 400,
          height: 100,
          decoration: BoxDecoration(
            color: const Color.fromARGB(217, 0, 0, 0),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );

    // Text `Shadow` is a paragraph-layer effect, not a `MaskFilter`, so it
    // can blur even when `BoxShadow` does not. Floating mode's cyan glow and
    // the screen preview's drop shadow both go through THIS path — if it
    // blurs, Rust must blur them too, and only the panel's BoxShadow stays
    // hard.
    await _one(
      tester,
      'text-shadow-40',
      DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF000000)),
        child: Center(
          child: Text(
            'MMMMMMMM',
            style: TextStyle(
              fontSize: 40,
              color: const Color(0xFFFFFFFF),
              shadows: const [
                Shadow(blurRadius: 40, color: Color(0xFFFF0000)),
              ],
            ),
          ),
        ),
      ),
    );

    await _one(
      tester,
      'material+boxshadow',
      Material(
        elevation: 16,
        borderRadius: BorderRadius.circular(12),
        color: Colors.transparent,
        child: Container(
          width: 400,
          height: 100,
          decoration: BoxDecoration(
            color: const Color.fromARGB(217, 0, 0, 0),
            border: Border.all(color: const Color(0x8000FFFF), width: 2),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: const Color(0x4D00FFFF),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  });
}
