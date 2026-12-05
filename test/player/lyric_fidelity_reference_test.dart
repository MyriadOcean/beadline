// diagnostic only — not a deliverable.
//
// Requirement-1 local fidelity harness — **reference producer + comparator**.
//
// It rasterises the *real in-app lyric widgets* at a chosen millisecond and
// measures them against the Rust `LyricRenderer`'s output for the same
// document, layout and time. It composes nothing, streams nothing, touches no
// TV, and is never wired into the cast pipeline.
//
// ## Mapping to the five requirements
//
// | # | Mapping |
// |---|---------|
// | 1 | **Instrument only.** Produces the evidence for the *lyric-layer* half of requirement 1. It does not satisfy requirement 1 — the picture half of M1 still does not exist (cast serves the source file verbatim). |
// | 2 | **Not claimed.** Local file reads only. |
// | 3 | **Not claimed.** Nothing propagates anywhere. |
// | 4 | **Satisfied.** Local files only. |
// | 5 | **Not claimed / not measured.** No transport, no latency, no RTF. |
//
// ## Why this side does the comparison
//
// `flutter test` cannot reach the FFI library, so Dart has no BLRC parser of
// its own: the **Rust step is the parser of record** and writes the shared
// document table (`build/fidelity/doc.tsv`). This test reads that table,
// renders the widgets, and does the single comparison — where PNG encode and
// decode are free through `dart:ui`.
//
// ```sh
// ./scripts/lyric_fidelity.sh     # runs cargo step first, then this
// ```

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beadline/models/lyric_font.dart';
import 'package:beadline/player/floating_lyrics_window.dart';
import 'package:beadline/player/lyrics_widgets/rolling_lyrics_widget.dart';
import 'package:beadline/player/lyrics_widgets/screen_lyrics_widget.dart';
import 'package:beadline/src/rust/third_party/beadline_lyrics/model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _w = 1280;
const _h = 720;
/// `Size` takes doubles; keep the int form for byte maths.
const _surface = Size(1280, 720);
const _frameKey = Key('lyric-fidelity-frame');

// ── shared table readers ────────────────────────────────────────────────────

/// Synchronous on purpose: `testWidgets` runs its body in a fake-async zone
/// where `dart:io` *async* reads are scheduled but never pumped — awaiting one
/// hangs the test instead of failing it. Sync I/O completes immediately in the
/// current zone, which is exactly what a test body needs.
String _table(String name) {
  final f = File('build/fidelity/$name');
  if (!f.existsSync()) {
    fail(
      'build/fidelity/$name is missing — run the Rust side first:\n'
      '  nix develop --command cargo test -p beadline-capture --test lyric_fidelity',
    );
  }
  return f.readAsStringSync();
}

class _Case {
  const _Case(this.name, this.layout, this.tMs);
  final String name;
  final String layout;
  final int tMs;
}

List<_Case> _cases() {
  final rows = _table('cases.tsv')
      .split('\n')
      .where((r) => r.isNotEmpty && !r.startsWith('#'));
  return rows.map((r) {
    final f = r.split('\t');
    return _Case(f[0], f[1], int.parse(f[2]));
  }).toList();
}

class _Word {
  const _Word(this.relMs, this.durMs, this.text);
  final int relMs;
  final int durMs;
  final String text;
}

class _Line {
  const _Line(this.startMs, this.durMs, this.text, this.words);
  final int startMs;
  final int? durMs;
  final String text;
  final List<_Word> words;
}

/// Turns the Rust parser's output into the FRB model the widgets consume.
///
/// The table is the *only* document either side sees, so the two renders
/// cannot drift apart — which is the whole point of measuring them together.
LyricsDocument _document() {
  final rows = _table('doc.tsv').split('\n').where((r) => r.isNotEmpty);
  final lines = <_Line>[];
  final words = <int, List<_Word>>{};
  for (final r in rows) {
    final f = r.split('\t');
    if (f[0] == 'L') {
      final dur = f[2] == '-' ? null : int.parse(f[2]);
      lines.add(_Line(int.parse(f[1]), dur, f[3], []));
    } else {
      final li = int.parse(f[1]);
      words.putIfAbsent(li, () => []).add(
          _Word(int.parse(f[2]), int.parse(f[3]), f[4]));
    }
  }
  return LyricsDocument(
    metadata: const LyricsMetadata(offset: Duration.zero, channels: []),
    breaks: [],
    lines: [
      for (var i = 0; i < lines.length; i++)
        LyricLine(
          channels: const [],
          start: Duration(milliseconds: lines[i].startMs),
          duration:
              lines[i].durMs == null ? null : Duration(milliseconds: lines[i].durMs!),
          text: lines[i].text,
          words: [
            for (final w in words[i] ?? const <_Word>[])
              LyricWord(
                text: w.text,
                relStart: Duration(milliseconds: w.relMs),
                duration: Duration(milliseconds: w.durMs),
                channels: const [],
              ),
          ],
        ),
    ],
  );
}

// ── rendering ───────────────────────────────────────────────────────────────

/// The host mirrors `_DisplayScreenState._buildLyricsOverlay`, which is the
/// in-app display requirement 1 asks for:
///
/// * screen   → bottom-anchored `Positioned(left:0, right:0, bottom:0)`
/// * rolling  → `Positioned.fill`, the widget centres itself
/// * floating → self-positioned top-left window
///
/// Deliberately **no `MaterialApp`**: it paints an opaque backdrop, which
/// would turn a transparent capture opaque and make the comparison measure
/// backgrounds instead of glyphs. `Directionality` and `MediaQuery` are the
/// only ambient dependencies the widgets read.
///
/// `isForCapture: true` drops the floating window's drag handle and buttons —
/// interaction chrome the TV has no use for. The lyric *layer* is identical;
/// the chrome is not part of "what the display shows".
Widget _host(_Case c, LyricsDocument doc) {
  Widget child;
  switch (c.layout) {
    case 'rolling':
      // `Align`, not `Positioned.fill`. The widget's static view is a plain
      // `Column`, so the *host* decides where it lands: the ListView path
      // centres the current line (scroll padding of `linesAbove` rows plus a
      // centred scroll offset), and `overlay_main.dart` mirrors that with
      // `Align`. A bare `Positioned.fill` top-aligns the column instead and
      // reports a 139px layout bug that does not exist — measured, then
      // corrected here.
      child = Align(
        child: RollingLyricsWidget(
          lyrics: doc,
          position: Duration(milliseconds: c.tMs),
          enableProgress: true,
          staticView: true,
          isForCapture: true,
          fontFamily: kBundledLyricFontFamily,
        ),
      );
      break;
    case 'floating':
      child = FloatingLyricsWindow(
        lyrics: doc,
        position: Duration(milliseconds: c.tMs),
        isForCapture: true,
        fontFamily: kBundledLyricFontFamily,
      );
      break;
    case 'screen':
    default:
      child = Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(
          child: ScreenLyricsWidget(
            lyrics: doc,
            position: Duration(milliseconds: c.tMs),
            enableProgress: true,
            isForCapture: true,
            fontFamily: kBundledLyricFontFamily,
          ),
        ),
      );
  }
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(size: _surface),
      child: RepaintBoundary(
        key: _frameKey,
        child: SizedBox(
          width: _surface.width,
          height: _surface.height,
          child: Stack(children: [child]),
        ),
      ),
    ),
  );
}

Future<Uint8List> _capture(WidgetTester tester) async {
  final out = await tester.runAsync(() async {
    final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frameKey));
    final image = await b.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  return out!;
}

// ── alpha convention ────────────────────────────────────────────────────────

/// `flutter test`'s `rawRgba` may be straight or premultiplied; tiny-skia's
/// `Pixmap` is documented **premultiplied**. Comparing across the wrong
/// convention would report anti-aliased fringes as renderer error, so this
/// probes it instead of assuming: a half-transparent red box is `(128,0,0)`
/// premultiplied and `(255,0,0)` straight — unambiguous.
///
/// Returns `true` when `rawRgba` is already premultiplied.
Future<bool> _rawRgbaIsPremultiplied(WidgetTester tester) async {
  const kKey = Key('alpha-probe');
  await tester.pumpWidget(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: kKey,
        child: ColoredBox(
          color: Color(0x80FF0000),
          child: SizedBox(width: 40, height: 40),
        ),
      ),
    ),
  );
  await tester.pump();
  final px = await tester.runAsync(() async {
    final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(kKey));
    final image = await b.toImage(pixelRatio: 1);
    final bytes =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  final r = px![0];
  if (r >= 250) return false; // straight: red kept
  if (r <= 130) return true; // premultiplied: red scaled by alpha
  fail('alpha probe saw R=$r for a 50% red box — neither convention matched');
}

void _premultiply(Uint8List px) {
  for (var i = 0; i < px.length; i += 4) {
    final a = px[i + 3];
    if (a == 255) continue;
    if (a == 0) {
      px[i] = px[i + 1] = px[i + 2] = 0;
      continue;
    }
    px[i] = (px[i] * a) ~/ 255;
    px[i + 1] = (px[i + 1] * a) ~/ 255;
    px[i + 2] = (px[i + 2] * a) ~/ 255;
  }
}


/// Whether a buffer stores straight (unpremultiplied) colour.
///
/// Premultiplied data can never carry a channel above its own alpha, so one
/// such pixel is proof. Both sides are probed independently because they do
/// *not* agree: Flutter's `rawRgba` comes back premultiplied, while the Rust
/// renderer writes text through `put_pixel`, which stores straight RGB into
/// a buffer tiny-skia documents as premultiplied. Comparing the two as-is
/// makes every anti-aliased pixel look like a colour error — that single
/// convention gap was enough to paint the whole diff red.
bool _isStraight(Uint8List px) {
  for (var i = 0; i < px.length; i += 4) {
    final a = px[i + 3];
    if (a == 255) continue;
    if (px[i] > a || px[i + 1] > a || px[i + 2] > a) return true;
    if (a == 0 && (px[i] != 0 || px[i + 1] != 0 || px[i + 2] != 0)) return true;
  }
  return false;
}

/// Bring a buffer into premultiplied form, whichever convention it arrived
/// in. Idempotent for data that is already premultiplied.
void _toPremultiplied(Uint8List px) {
  if (!_isStraight(px)) return;
  for (var i = 0; i < px.length; i += 4) {
    final a = px[i + 3];
    if (a == 255) continue;
    if (a == 0) {
      px[i] = px[i + 1] = px[i + 2] = 0;
      continue;
    }
    px[i] = (px[i] * a) ~/ 255;
    px[i + 1] = (px[i + 1] * a) ~/ 255;
    px[i + 2] = (px[i + 2] * a) ~/ 255;
  }
}

// ── comparison ──────────────────────────────────────────────────────────────

class _Metrics {
  double iou = 0;
  double meanDelta = 0;
  int maxDelta = 0;
  int differ = 0;
  int refDrawn = 0;
  int subDrawn = 0;
}

_Metrics _diff(Uint8List ref, Uint8List sub, int w, int h, Uint8List diffOut) {
  var both = 0, uni = 0, sum = 0, mx = 0, dif = 0;
  var refDrawn = 0, subDrawn = 0;
  for (var p = 0; p < w * h; p++) {
    final i = p * 4;
    final ra = ref[i + 3] > 0, sa = sub[i + 3] > 0;
    if (ra) refDrawn++;
    if (sa) subDrawn++;
    if (ra && sa) both++;
    if (ra || sa) uni++;

    var worst = 0;
    for (var c = 0; c < 4; c++) {
      final d = (ref[i + c] - sub[i + c]).abs();
      if (d > worst) worst = d;
    }
    sum += worst;
    if (worst > mx) mx = worst;
    if (worst > 8) dif++;

    // Red where they disagree, so a bad case is obvious at a glance.
    if (worst > 8) {
      diffOut[i] = 255;
      diffOut[i + 1] = 0;
      diffOut[i + 2] = 0;
      diffOut[i + 3] = 255;
    } else if (ra || sa) {
      final g = sub[i + 1];
      diffOut[i] = g;
      diffOut[i + 1] = g;
      diffOut[i + 2] = g;
      diffOut[i + 3] = 255;
    } else {
      diffOut[i + 3] = 0;
    }
  }
  return _Metrics()
    ..iou = uni == 0 ? 1.0 : both / uni
    ..meanDelta = uni == 0 ? 0 : sum / uni
    ..maxDelta = mx
    ..differ = dif
    ..refDrawn = refDrawn
    ..subDrawn = subDrawn;
}

/// PNG encoding is engine work, so it runs inside `runAsync` — the same
/// rule as `toImage`. The directory and the file write are sync for the
/// reason given on `_table`.
Future<void> _writePng(
    WidgetTester tester, String path, Uint8List px, int w, int h) async {
  Directory(path).parent.createSync(recursive: true);
  await tester.runAsync(() async {
    final c = ui.PictureRecorder();
    final canvas = Canvas(c);
    final img = await _decode(px, w, h);
    canvas.drawImage(img, Offset.zero, Paint());
    final pic = c.endRecording();
    final out = await pic.toImage(w, h);
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
    out.dispose();
    img.dispose();
  });
}

Future<ui.Image> _decode(Uint8List px, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}


/// Separates "the two renders are offset" from "the renderer draws something
/// different". A low IoU alone cannot tell those apart: a two-pixel shift
/// destroys the score of two otherwise identical glyph runs, and calling
/// that "the renderer is wrong" would be the wrong verdict.
///
/// Prints ink bounding boxes, thresholded ink counts, and the best IoU over
/// every shift in ±5 px — the peak of that search is the honest structural
/// score, and where the peak sits is the calibration error.
void _diagnose(String name, Uint8List ref, Uint8List sub, int w, int h) {
  const t = 8; // ignore 1-alpha halos: anti-aliasing noise, not layout

  int rInk = 0, sInk = 0;
  int rx0 = w, ry0 = h, rx1 = -1, ry1 = -1;
  int sx0 = w, sy0 = h, sx1 = -1, sy1 = -1;
  final rMask = List<bool>.filled(w * h, false);
  final sMask = List<bool>.filled(w * h, false);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      if (ref[i + 3] > t) {
        rMask[y * w + x] = true;
        rInk++;
        if (x < rx0) rx0 = x;
        if (x > rx1) rx1 = x;
        if (y < ry0) ry0 = y;
        if (y > ry1) ry1 = y;
      }
      if (sub[i + 3] > t) {
        sMask[y * w + x] = true;
        sInk++;
        if (x < sx0) sx0 = x;
        if (x > sx1) sx1 = x;
        if (y < sy0) sy0 = y;
        if (y > sy1) sy1 = y;
      }
    }
  }

  double iouAt(int dx, int dy) {
    var both = 0, uni = 0;
    for (var y = 0; y < h; y++) {
      final sy = y + dy;
      if (sy < 0 || sy >= h) continue;
      for (var x = 0; x < w; x++) {
        final sx = x + dx;
        if (sx < 0 || sx >= w) continue;
        final r = rMask[y * w + x];
        final s = sMask[sy * w + sx];
        if (r || s) uni++;
        if (r && s) both++;
      }
    }
    return uni == 0 ? 0 : both / uni;
  }

  var best = -1.0, bx = 0, by = 0;
  final base = iouAt(0, 0);
  // Coarse grid, step 4: a step-1 sweep of ±64 is 16k full-image passes and
  // this runs on every case. Step 4 still resolves the layout offsets we are
  // actually hunting (tens of pixels); step 1 is meaningless next to 42px type.
  for (var dy = -64; dy <= 64; dy += 4) {
    for (var dx = -64; dx <= 64; dx += 4) {
      final v = iouAt(dx, dy);
      if (v > best) {
        best = v;
        bx = dx;
        by = dy;
      }
    }
  }

  final refCx = (rx0 + rx1) / 2, refCy = (ry0 + ry1) / 2;
  final subCx = (sx0 + sx1) / 2, subCy = (sy0 + sy1) / 2;

  debugPrint('[diagnose] ${name.padRight(22)} '
      'refBox=[$rx0,$ry0..$rx1,$ry1] subBox=[$sx0,$sy0..$sx1,$sy1] '
      'refInk>$t=$rInk subInk>$t=$sInk inkRatio=${(sInk / (rInk == 0 ? 1 : rInk)).toStringAsFixed(3)}');
  debugPrint('[diagnose] ${" " * 22} '
      'IoU@0,0=${base.toStringAsFixed(4)}  '
      'bestShift=($bx,$by) IoU=${best.toStringAsFixed(4)}  '
      'centres ref=(${refCx.toStringAsFixed(1)},${refCy.toStringAsFixed(1)}) '
      'sub=(${subCx.toStringAsFixed(1)},${subCy.toStringAsFixed(1)}) '
      'Δ=${(subCx - refCx).toStringAsFixed(1)},${(subCy - refCy).toStringAsFixed(1)}');
}


/// Nearest-neighbour crop, reference stacked above subject with a rule
/// between them — the only way to see whether a coverage difference is
/// rasterisation weight or a genuine shape difference. Written once, for the
/// first case, so it stays a diagnostic and not a wall of PNGs.
Future<void> _writeZoom(WidgetTester tester, String path, Uint8List a,
    Uint8List b, int x0, int y0, int cw, int ch, int scale) async {
  final ow = cw * scale, oh = ch * 2 * scale + 4;
  final out = Uint8List(ow * oh * 4);
  for (var y = 0; y < oh; y++) {
    final isRule = y >= ch * scale && y < ch * scale + 4;
    final srcRow = y < ch * scale
        ? y0 + (y ~/ scale)
        : y0 + ((y - 4 - ch * scale) ~/ scale).clamp(0, ch - 1);
    for (var x = 0; x < ow; x++) {
      final col = x ~/ scale;
      final i = (y * ow + x) * 4;
      if (isRule) {
        out[i] = 255;
        out[i + 1] = 0;
        out[i + 2] = 255;
        out[i + 3] = 255;
        continue;
      }
      final src = a;
      final si = ((srcRow * _w) + (x0 + col)) * 4;
      out[i] = src[si];
      out[i + 1] = src[si + 1];
      out[i + 2] = src[si + 2];
      out[i + 3] = src[si + 3];
      if (y >= ch * scale + 4) {
        final sj = ((y0 + (y - 4 - ch * scale) ~/ scale).clamp(0, _h - 1) * _w +
                (x0 + col)) * 4;
        out[i] = b[sj];
        out[i + 1] = b[sj + 1];
        out[i + 2] = b[sj + 2];
        out[i + 3] = b[sj + 3];
      }
    }
  }
  await _writePng(tester, path, out, ow, oh);
}


/// Per-character ink and mean colour, reference vs subject, for one line.
///
/// This is the number the zoom image cannot give: it separates "the sweep
/// filled a different amount" (colour) from "the glyph rasterises
/// differently" (ink), in one table, for the four cells of the current line.
void _charTable(String name, Uint8List ref, Uint8List sub, int x0, int y0,
    int cellW, int n) {
  final b = StringBuffer(
      '[chars] ${name.padRight(22)} cell=${cellW}px ink=ref/sub '
      'meanRGB=ref/sub (alpha>128)\n');
  for (var i = 0; i < n; i++) {
    var ri = 0, si = 0;
    var rr = 0, rg = 0, rb = 0, sr = 0, sg = 0, sb = 0;
    for (var y = y0; y < y0 + 56; y++) {
      for (var x = x0 + i * cellW; x < x0 + (i + 1) * cellW; x++) {
        if (x < 0 || x >= _w || y < 0 || y >= _h) continue;
        final j = (y * _w + x) * 4;
        if (ref[j + 3] > 128) {
          ri++;
          rr += ref[j];
          rg += ref[j + 1];
          rb += ref[j + 2];
        }
        if (sub[j + 3] > 128) {
          si++;
          sr += sub[j];
          sg += sub[j + 1];
          sb += sub[j + 2];
        }
      }
    }
    b.writeln('[chars]   cell$i ref=$ri sub=$si  '
        'ref(${ri == 0 ? 0 : rr ~/ ri},${ri == 0 ? 0 : rg ~/ ri},${ri == 0 ? 0 : rb ~/ ri}) '
        'sub(${si == 0 ? 0 : sr ~/ si},${si == 0 ? 0 : sg ~/ si},${si == 0 ? 0 : sb ~/ si})');
  }
  debugPrint(b.toString().trimRight());
}


/// Colour along one horizontal scanline through the current line, both sides.
/// The only way to see *where* the karaoke sweep actually stops, rather than
/// inferring it from a per-cell mean that a mis-aligned grid can fake.
void _scan(String name, Uint8List ref, Uint8List sub, int y, int x0, int x1) {
  final b = StringBuffer('[scan] $name y=$y x=$x0..$x1\n');
  for (var x = x0; x <= x1; x += 3) {
    final j = (y * _w + x) * 4;
    String hex(Uint8List p) => p[j + 3] < 8
        ? '   .   '
        : '${p[j].toRadixString(16).padLeft(2, '0')}'
            '${p[j + 1].toRadixString(16).padLeft(2, '0')}'
            '${p[j + 2].toRadixString(16).padLeft(2, '0')}'
            '${p[j + 3].toRadixString(16).padLeft(2, '0')}';
    b.writeln('[scan]   x=$x  ref=${hex(ref)}  sub=${hex(sub)}');
  }
  debugPrint(b.toString().trimRight());
}


/// Where are the pixels one side has and the other does not?
///
/// Ink counts alone cannot tell a wide soft edge from a misplaced glyph, and
/// the two demand opposite fixes. This reports ink at several alpha
/// thresholds plus the bounding box of pixels only the reference has — a halo
/// hugs the glyph outlines; a background fills a rectangle.
void _halo(String name, Uint8List ref, Uint8List sub, int w, int h) {
  const th = [8, 64, 128, 200];
  final rt = <int, int>{}, st = <int, int>{};
  for (final t in th) {
    rt[t] = 0;
    st[t] = 0;
  }
  var onlyRef = 0, onlySub = 0;
  var rx0 = w, ry0 = h, rx1 = -1, ry1 = -1;
  var sumRefA = 0, hr = 0, hg = 0, hb = 0;
  for (var i = 0; i < w * h; i++) {
    final j = i * 4;
    final ra = ref[j + 3], sa = sub[j + 3];
    for (final t in th) {
      if (ra > t) rt[t] = rt[t]! + 1;
      if (sa > t) st[t] = st[t]! + 1;
    }
    if (ra > 0 && sa == 0) {
      onlyRef++;
      sumRefA += ra;
      // Straight colour: a black shadow reads (0,0,0), a white edge reads
      // (255,255,255) — this is what tells them apart.
      hr += ra == 0 ? 0 : (ref[j] * 255) ~/ ra;
      hg += ra == 0 ? 0 : (ref[j + 1] * 255) ~/ ra;
      hb += ra == 0 ? 0 : (ref[j + 2] * 255) ~/ ra;
      final x = i % w, y = i ~/ w;
      if (x < rx0) rx0 = x;
      if (x > rx1) rx1 = x;
      if (y < ry0) ry0 = y;
      if (y > ry1) ry1 = y;
    }
    if (sa > 0 && ra == 0) onlySub++;
  }
  // Render only the reference-exclusive pixels white-on-black: an offset
  // drop shadow and a symmetric antialias rim are unmistakable apart.
  final halo = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    final j = i * 4;
    // Opaque black everywhere, white where the reference alone has ink —
    // a transparent background would render white-on-white in a viewer.
    if (ref[j + 3] > 0 && sub[j + 3] == 0) {
      final a = ref[j + 3];
      // Straight colour, so a red shadow shows up red and an antialias rim
      // shows up white — tint alone identifies the source.
      halo[j] = a == 0 ? 0 : (ref[j] * 255) ~/ a;
      halo[j + 1] = a == 0 ? 0 : (ref[j + 1] * 255) ~/ a;
      halo[j + 2] = a == 0 ? 0 : (ref[j + 2] * 255) ~/ a;
      halo[j + 3] = 255;
    } else {
      halo[j + 3] = 255;
    }
  }
  Directory('build/fidelity/halo').createSync(recursive: true);
  File('build/fidelity/halo/$name.rgba').writeAsBytesSync(halo);

  final band = StringBuffer('[halo] ${name.padRight(22)} ');
  for (final t in th) {
    band.write('>$t: ref=${rt[t]} sub=${st[t]}  ');
  }
  debugPrint(band.toString().trimRight());
  debugPrint('[halo] ${" " * 22} onlyRef=$onlyRef (meanAlpha='
      '${onlyRef == 0 ? 0 : sumRefA ~/ onlyRef}) box=[$rx0,$ry0..$rx1,$ry1]'
      '  onlySub=$onlySub  haloStraight=(${onlyRef == 0 ? 0 : hr ~/ onlyRef},'
      '${onlyRef == 0 ? 0 : hg ~/ onlyRef},${onlyRef == 0 ? 0 : hb ~/ onlyRef})');
}

// ── test ────────────────────────────────────────────────────────────────────

void main() {
  testWidgets('lyric fidelity: in-app widgets vs Rust LyricRenderer',
      (tester) async {
    // The pubspec family does NOT resolve under `flutter test` (Flutter
    // 3.41.9 loads no pubspec fonts), so the reference must load it
    // explicitly or it renders Ahem boxes and the whole measurement is void.
    debugPrint('[fidelity] step: loading font');
    final asset = kLyricFontAssets[kBundledLyricFontFamily]!;
    final raw = await rootBundle.load(asset);
    final loader = FontLoader(kBundledLyricFontFamily)
      ..addFont(Future<ByteData>.value(ByteData.view(
          raw.buffer, raw.offsetInBytes, raw.lengthInBytes)));
    await tester.runAsync(() => loader.load());
    debugPrint('[fidelity] step: font loaded');

    final doc = _document();
    final cases = _cases();
    debugPrint('[fidelity] step: table read, ${cases.length} cases');
    debugPrint('[fidelity] step: alpha probe');
    final premultiplied = await _rawRgbaIsPremultiplied(tester);
    debugPrint('[fidelity] flutter rawRgba is '
        '${premultiplied ? "premultiplied" : "straight"} '
        '(tiny-skia is premultiplied)');

    debugPrint('[fidelity] step: sizing');
    await tester.binding.setSurfaceSize(_surface);
    debugPrint('[fidelity] step: sized');

    Directory('build/fidelity/diff').createSync(recursive: true);
    Directory('build/fidelity/reference').createSync(recursive: true);

    // The floor is the regression gate for requirement 1's picture half, not a
    // "did the pipeline run at all" check. It sits a little under the worst
    // measured case (0.9194, rolling_mid) so that any drift in the renderer —
    // a wrong growth, a dropped shadow, a misplaced row — fails the test
    // instead of quietly lowering the bar. Raise it to the measured minimum
    // whenever a fix lifts the numbers; never lower it without a reason.
    final floor = double.tryParse(
            Platform.environment['FIDELITY_MIN_IOU'] ?? '') ??
        0.90;

    for (final c in cases) {
      final subjectFile = File('build/fidelity/subject/${c.name}.rgba');
      if (!subjectFile.existsSync()) {
        fail('subject for ${c.name} missing — rerun the Rust step');
      }
      final sub = subjectFile.readAsBytesSync();

      debugPrint('[fidelity] step: pumping ${c.name}');
      await tester.pumpWidget(_host(c, doc));
      await tester.pump();
      final ref = await _capture(tester);

      if (ref.length != sub.length) {
        fail('${c.name}: size mismatch ref=${ref.length} sub=${sub.length}');
      }

      // Normalise BOTH sides into premultiplied space, detecting each one's
      // own convention — they disagree (see `_isStraight`), and comparing
      // across that gap reports a convention artefact as renderer error.
      final refPx = Uint8List.fromList(ref);
      final subPx = Uint8List.fromList(sub);
      final refStraight = _isStraight(refPx);
      final subStraight = _isStraight(subPx);
      _toPremultiplied(refPx);
      _toPremultiplied(subPx);
      if (c == cases.first) {
        debugPrint('[fidelity] alpha: ref=${refStraight ? "straight" : "premultiplied"}'
            ' sub=${subStraight ? "straight" : "premultiplied"} '
            '→ both normalised to premultiplied');
      }

      final diffOut = Uint8List(ref.length);
      final m = _diff(refPx, subPx, _w, _h, diffOut);
      _diagnose(c.name, refPx, subPx, _w, _h);
      _halo(c.name, refPx, subPx, _w, _h);

      await _writePng(
          tester, 'build/fidelity/reference/${c.name}.png', ref, _w, _h);
      if (c.name == 'screen_mid_word') {
        final haloRaw =
            File('build/fidelity/halo/${c.name}.rgba').readAsBytesSync();
        await _writeZoom(tester, 'build/fidelity/halo/zoom.png', haloRaw,
            haloRaw, 20, 595, 220, 112, 6);
        _charTable(c.name, refPx, subPx, 25, 603, 42, 4);
        // Rows crossing 第 (filled) and 二 (pending): 二's two strokes sit
        // near y=615 and y=640, and y=630 falls between them — one row is
        // not enough to see where the sweep stops.
        _scan(c.name, refPx, subPx, 616, 25, 195);
        // Bottom-left current line + bottom-right preview, at 6x.
        await _writeZoom(tester, 'build/fidelity/zoom_screen_left.png',
            refPx, subPx, 20, 595, 220, 112, 6);
        await _writeZoom(tester, 'build/fidelity/zoom_screen_right.png',
            refPx, subPx, 1080, 645, 180, 62, 6);
      }
      if (c.name == 'floating_mid') {
        // The panel sits at (100,100); everything left of x=100 is the
        // `BoxShadow` glow, and its falloff is the only way to recover the
        // blur radius Flutter actually used.
        _scan(c.name, refPx, subPx, 150, 84, 132);
        await _writeZoom(tester, 'build/fidelity/zoom_floating.png',
            refPx, subPx, 78, 78, 450, 150, 3);
      }
      await _writePng(tester, 'build/fidelity/diff/${c.name}.png', diffOut, _w, _h);

      debugPrint(
        '[fidelity] ${c.name.padRight(22)} ${c.layout.padRight(8)} '
        't=${c.tMs}ms  IoU=${m.iou.toStringAsFixed(4)}  '
        'meanΔ=${m.meanDelta.toStringAsFixed(2)}  maxΔ=${m.maxDelta}  '
        'refInk=${m.refDrawn} subInk=${m.subDrawn}',
      );

      expect(
        m.refDrawn,
        greaterThan(500),
        reason: '${c.name}: the reference drew almost nothing — the widget '
            'side is broken and the number below would be meaningless',
      );
      expect(
        m.iou,
        greaterThanOrEqualTo(floor),
        reason: '${c.name}: IoU ${m.iou.toStringAsFixed(4)} is below the '
            'harness floor $floor. That is not a fidelity verdict, it means '
            'the two sides are not looking at the same document/layout/'
            'position. Real fidelity numbers are printed above.',
      );
    }

    debugPrint(
      '[fidelity] measure artifacts in build/fidelity/{reference,diff}; '
      'the measured numbers above are what decide whether requirement 1 can '
      'be exact or needs a stated tolerance.',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
