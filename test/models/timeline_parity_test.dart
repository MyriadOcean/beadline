// Requirement-1 cross-implementation timeline parity.
//
// | # | Mapping |
// |---|---------|
// | 1 | **Instrument only.** Proves the *semantic* half of requirement 1 — which line is current, how far it has swept — cannot drift between Rust and Dart. It does not satisfy requirement 1; the picture half of M1 still does not exist. |
// | 2 | **Not claimed.** Local file reads only. |
// | 3 | **Not claimed.** Nothing propagates anywhere. |
// | 4 | **Satisfied.** Local files only. |
// | 5 | **Not claimed / not measured.** |
//
// Why this exists: the same timeline rules were written out three times (Rust,
// Dart, and the Cast receiver's JS port) and had drifted — the rolling layout
// swept lines the screen layout rendered solid, and the Rust per-word path had
// no fallback for a line without an explicit duration. A pixel comparison only
// ever exercises the inputs it happens to render, so those disagreements were
// invisible until someone read the code side by side. This sweeps a generated
// input space instead, over inputs the pixel harness never touches: undated
// lines, empty lines, zero-length windows, simulation switched off, times
// before and after the line.
//
// Split matches the pixel harness: Rust is the parser of record and writes the
// table (`crates/beadline-lyrics/tests/timeline_parity.rs`), Dart verifies.
//
// ```sh
// nix develop --command cargo test -p beadline-lyrics
// nix develop --command flutter test test/models/timeline_parity_test.dart
// ```

import 'dart:io';

import 'package:beadline/models/lyrics_extensions.dart';
import 'package:beadline/src/rust/third_party/beadline_lyrics/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Rust and Dart agree on the whole generated timeline space', () {
    final file = File('build/fidelity/timeline_parity.tsv');
    expect(
      file.existsSync(),
      isTrue,
      reason: 'parity table missing — run '
          '`nix develop --command cargo test -p beadline-lyrics` first',
    );

    final rows = file
        .readAsLinesSync()
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
    expect(rows, isNotEmpty, reason: 'parity table has no rows');

    final meta = const LyricsMetadata(
      offset: Duration.zero,
      channels: [],
    );

    // Only the first few failures are worth printing; the rest are noise from
    // the same root cause.
    final failures = <String>[];
    var checked = 0;

    for (final row in rows) {
      final c = row.split('\t');
      expect(c, hasLength(10), reason: 'malformed row: $row');

      final start = int.parse(c[0]);
      final dur = int.parse(c[1]);
      final nextStart = int.parse(c[2]);
      final text = c[3];
      final adj = int.parse(c[5]);
      final enable = c[6] == '1';
      final wantIdx = int.parse(c[7]);
      final wantStop = double.parse(c[8]);
      final wantProgress = c[9].isEmpty ? null : double.parse(c[9]);

      final words = c[4].isEmpty
          ? <LyricWord>[]
          : c[4].split(';').map((w) {
              final p = w.split('/');
              return LyricWord(
                text: p[0],
                relStart: Duration(milliseconds: int.parse(p[1])),
                duration: Duration(milliseconds: int.parse(p[2])),
                channels: const [],
              );
            }).toList();

      final line = LyricLine(
        channels: const [],
        start: Duration(milliseconds: start),
        duration: dur < 0 ? null : Duration(milliseconds: dur),
        text: text,
        words: words,
      );
      final next = nextStart < 0
          ? null
          : LyricLine(
              channels: const [],
              start: Duration(milliseconds: nextStart),
              text: 'next',
              words: const [],
            );

      final doc = LyricsDocument(
        metadata: meta,
        lines: next == null ? [line] : [line, next],
        breaks: const [],
      );

      final at = Duration(milliseconds: adj);

      final gotIdx = doc.getLineIndexAt(at);
      final gotProgress = line.rawLineSweep(at, next);
      // Mirrors `LyricLineWidget`: the widget reaches for the shared stop
      // whenever the line has words, and otherwise falls through to its
      // solid-done branch when no sweep exists.
      checked++;
      void mismatch(String what, num got, num want) {
        if ((got - want).abs() <= 1e-5) return;
        if (failures.length < 10) {
          failures.add(
            'start=$start dur=$dur next=$nextStart text="$text" '
            'words=${c[4]} adj=$adj enable=$enable → '
            '$what got=$got want=$want',
          );
        }
      }

      mismatch('currentLineIndex', gotIdx, wantIdx);
      // `LyricLineWidget.build` returns early on empty text, so no stop is
      // ever painted for such a line and comparing one would be fiction.
      if (text.isNotEmpty) {
        final gotStop = words.isNotEmpty
            ? line.wordStopAt(
                at,
                enableProgress: enable,
                lineProgress: enable
                    ? line.lineSweepAt(at, next, enableProgress: enable)
                    : null,
              )
            : (line.lineSweepAt(at, next, enableProgress: enable) ?? 1.0);
        mismatch('lineStop', gotStop, wantStop);
      }
      if (wantProgress == null) {
        if (gotProgress != null) {
          if (failures.length < 10) {
            failures.add(
              'start=$start dur=$dur adj=$adj → lineProgress got=$gotProgress '
              'want=null',
            );
          }
        }
      } else {
        mismatch('lineProgress', gotProgress ?? double.nan, wantProgress);
      }
    }

    expect(checked, rows.length);
    expect(
      failures,
      isEmpty,
      reason: 'Rust and Dart disagree on ${failures.length} of $checked '
          'timeline inputs:\n  ${failures.join('\n  ')}',
    );
  });
}
