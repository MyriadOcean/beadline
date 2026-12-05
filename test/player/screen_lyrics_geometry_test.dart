// Ground truth for requirement 1's layout half: where does the in-app widget
// actually put the two lyric lines on a 1280x720 surface?
//
// The Rust renderer has to match these numbers. It is the component that will
// composite the cast picture, so a divergence here is a divergence on the TV.
//
// Structural facts measured here are font-independent — the block's position,
// the 4 px slot gap, the 24 px outer insets and the left-slot-on-top order all
// come from the widget tree. The *line-box height* is font-dependent and is
// therefore taken from the face's own hhea metrics in Rust
// (`LyricRenderer::px_scale`); for LXGW WenKai `line_gap` is 0, so
// `ascent − descent` is exactly Flutter's line height and there is nothing
// left to guess.
//
// Note: loading a real face through `FontLoader` is not usable here — it never
// completes under `flutter test`, whose `FONTCONFIG_FILE` only lists the SDK's
// bundled faces.
//
// Run: flutter test test/player/screen_lyrics_geometry_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beadline/models/lyrics_extensions.dart';
import 'package:beadline/player/lyrics_widgets/screen_lyrics_widget.dart';
import 'package:beadline/src/rust/third_party/beadline_lyrics/model.dart';

LyricsDocument _doc() => LyricsDocument(
      metadata: const LyricsMetadata(
        offset: Duration.zero,
        channels: [],
      ),
      lines: const [
        LyricLine(
          channels: [],
          start: Duration(seconds: 0),
          duration: Duration(seconds: 2),
          text: '致闪耀的你 First line',
          words: [],
        ),
        LyricLine(
          channels: [],
          start: Duration(seconds: 2),
          duration: Duration(seconds: 2),
          text: '第二行歌词 Second line',
          words: [],
        ),
        LyricLine(
          channels: [],
          start: Duration(seconds: 4),
          duration: Duration(seconds: 2),
          text: '第三行歌词 Third line',
          words: [],
        ),
      ],
      breaks: const [],
    );

Future<void> _pump(WidgetTester tester, Duration position) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final doc = _doc();
  await tester.pumpWidget(
    MaterialApp(
      home: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: ScreenLyricsWidget(
                lyrics: doc,
                position: position,
                enableProgress: true,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  await tester.pump();
}

void _dump(WidgetTester tester, String label) {
  // ignore: avoid_print
  print('--- $label ---');
  final screen = tester.getRect(find.byType(ScreenLyricsWidget));
  // ignore: avoid_print
  print('  widget box: $screen');
  final texts = find.byType(Text);
  for (var i = 0; i < texts.evaluate().length; i++) {
    final w = tester.widget<Text>(texts.at(i));
    final r = tester.getRect(texts.at(i));
    // ignore: avoid_print
    print(
      '  slot[$i] "${w.data}" → top=${r.top.toStringAsFixed(1)} '
      'bottom=${r.bottom.toStringAsFixed(1)} '
      'left=${r.left.toStringAsFixed(1)} right=${r.right.toStringAsFixed(1)}',
    );
  }
}

void main() {
  testWidgets('geometry at t=1.5s (line 0 current, even index)', (tester) async {
    await _pump(tester, const Duration(milliseconds: 1500));
    _dump(tester, 't=1.5s');
    expect(find.byType(ScreenLyricsWidget), findsOneWidget);
  });

  testWidgets('geometry at t=2.5s (line 1 current, odd index)', (tester) async {
    await _pump(tester, const Duration(milliseconds: 2500));
    _dump(tester, 't=2.5s');
    expect(find.byType(ScreenLyricsWidget), findsOneWidget);
  });

  testWidgets('left slot is the upper one, right slot the lower one',
      (tester) async {
    await _pump(tester, const Duration(milliseconds: 1500));
    final texts = find.byType(Text);
    expect(texts.evaluate().length, 2);
    final upper = tester.getRect(texts.at(0)); // left slot
    final lower = tester.getRect(texts.at(1)); // right slot
    expect(lower.top, greaterThan(upper.bottom),
        reason: 'Column lays the left slot out first, so for an even index '
            'the current line (right slot) sits BELOW the preview');

    // …and the preview slot holds the *next* line while the current line is
    // the one being sung.
    expect(tester.widget<Text>(texts.at(0)).data, contains('第二行'));
    expect(tester.widget<Text>(texts.at(1)).data, contains('致闪耀'));
  });

  testWidgets('outer insets are 24 px and the gap is 4 px', (tester) async {
    await _pump(tester, const Duration(milliseconds: 1500));
    final texts = find.byType(Text);
    final upper = tester.getRect(texts.at(0));
    final lower = tester.getRect(texts.at(1));
    expect(upper.left, 24, reason: 'Container horizontal padding is 24');
    expect(lower.right, 1280 - 24, reason: 'Container horizontal padding is 24');
    expect(lower.top - upper.bottom, 4, reason: 'SizedBox(height: 4)');
  });

  testWidgets('block hugs the bottom for both index parities', (tester) async {
    for (final pos in const [
      Duration(milliseconds: 1500),
      Duration(milliseconds: 2500),
    ]) {
      await _pump(tester, pos);
      final texts = find.byType(Text);
      final rects = [
        for (var i = 0; i < texts.evaluate().length; i++)
          tester.getRect(texts.at(i)),
      ];
      final lowest = rects.map((r) => r.bottom).reduce((a, b) => a > b ? a : b);
      // ignore: avoid_print
      print('pos=$pos lowest text bottom=${lowest.toStringAsFixed(1)} '
          '(frame height 720, container bottom padding 16)');
      expect(lowest, 720 - 16,
          reason: 'lyrics must be bottom-anchored (the widget is '
              'Positioned bottom: 0 with 16 px container padding), not '
              'vertically centred');
    }
  });
}
