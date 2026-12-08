import 'dart:math' as math;

import 'dart:ui';

import '../src/rust/third_party/beadline_lyrics/model.dart';

export '../src/rust/third_party/beadline_lyrics/model.dart';

/// Blend multiple colors by averaging their RGB(A) components.
/// Returns null if colors is empty (caller should provide fallback).
Color? blendColors(List<Color> colors) {
  if (colors.isEmpty) return null;
  if (colors.length == 1) return colors.first;
  var r = 0, g = 0, b = 0, a = 0;
  for (final c in colors) {
    r += (c.r * 255.0).round();
    g += (c.g * 255.0).round();
    b += (c.b * 255.0).round();
    a += (c.a * 255.0).round();
  }
  final n = colors.length;
  return Color.fromARGB(a ~/ n, r ~/ n, g ~/ n, b ~/ n);
}

/// Parse a hex color string (#RGB, #RRGGBB, #AARRGGBB) to a Flutter Color.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final h = hex.replaceFirst('#', '');
  try {
    if (h.length == 6) return Color(int.parse('FF$h', radix: 16));
    if (h.length == 8) return Color(int.parse(h, radix: 16));
    return null;
  } catch (_) {
    return null;
  }
}

extension LyricLineExt on LyricLine {
  Duration get timestamp => start;

  /// Active color: compound channel override, or blend of all channels' colorDone.
  Color? getActiveColor(LyricsDocument? doc) {
    if (doc == null || channels.isEmpty) return null;
    final compoundKey = channels.join(',');
    for (final c in doc.metadata.channels) {
      if (c.id == compoundKey) {
        return parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
      }
    }
    final colors = <Color>[];
    for (final cId in channels) {
      for (final c in doc.metadata.channels) {
        if (c.id == cId) {
          final done =
              parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
          if (done != null) colors.add(done);
          break;
        }
      }
    }
    if (colors.isEmpty) return null;
    return blendColors(colors);
  }

  /// Pending (future) color: compound channel override, or blend of all channels' colorPending.
  Color? getPendingColor(LyricsDocument? doc) {
    if (doc == null || channels.isEmpty) return null;
    final compoundKey = channels.join(',');
    for (final c in doc.metadata.channels) {
      if (c.id == compoundKey) {
        return parseHexColor(c.colorPending);
      }
    }
    final colors = <Color>[];
    for (final cId in channels) {
      for (final c in doc.metadata.channels) {
        if (c.id == cId) {
          final pend = parseHexColor(c.colorPending);
          if (pend != null) colors.add(pend);
          break;
        }
      }
    }
    if (colors.isEmpty) return null;
    return blendColors(colors);
  }
}

extension LyricsDocumentExt on LyricsDocument {
  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  LyricLine? getLineAt(Duration position) {
    final adj = position + metadata.offset;
    LyricLine? current;
    for (final line in lines) {
      if (line.start <= adj) {
        current = line;
      } else {
        break;
      }
    }
    return current;
  }

  int getLineIndexAt(Duration position) {
    final adj = position + metadata.offset;
    var idx = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].start <= adj) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }

  LyricLine? getNextLine(Duration position) {
    final adj = position + metadata.offset;
    for (final line in lines) {
      if (line.start > adj) return line;
    }
    return null;
  }

  /// Returns all lines where `start <= position < start + duration` (active).
  /// Falls back to `start <= position` if no duration is set.
  List<LyricLine> getActiveLines(Duration position) {
    final adj = position + metadata.offset;
    final result = <LyricLine>[];
    for (final line in lines) {
      final lineEnd =
          line.start + (line.duration ?? const Duration(seconds: 5));
      if (line.start <= adj && adj < lineEnd) {
        result.add(line);
      }
    }
    return result;
  }

  /// Returns lines starting within [lookahead] seconds from [position].
  List<LyricLine> getUpcomingLines(
    Duration position, {
    int lookaheadSeconds = 8,
  }) {
    final adj = position + metadata.offset;
    final cutoff = adj + Duration(seconds: lookaheadSeconds);
    final result = <LyricLine>[];
    for (final line in lines) {
      if (line.start > adj && line.start <= cutoff) {
        result.add(line);
      }
    }
    return result;
  }
}

/// The lyric timeline, in one place.
///
/// Mirrors `beadline_lyrics::timeline` (Rust) and `receiver/js/timeline.js`
/// (Cast receiver). Those rules used to be written out three times and had
/// already drifted: the rolling layout swept lines the screen layout rendered
/// solid — sweeping even with progress simulation switched off — and the Rust
/// per-word path had no fallback for a line without an explicit duration, so
/// the cast picture and the in-app picture disagreed. One implementation per
/// question, asked the same way by every surface.
extension LyricLineTiming on LyricLine {
  /// Whether any word carries real karaoke timing.
  bool get hasWordTiming => words.any((w) => w.duration > Duration.zero);

  /// Whether this line sweeps at all.
  ///
  /// Real word timing always drives a karaoke sweep — that is the karaoke
  /// feature itself, not the progress *simulation*. A plain line (line-level
  /// timing only, or none) sweeps only when the user enabled progress
  /// simulation; otherwise it renders solid "done".
  bool sweepsWith({required bool enableProgress}) =>
      hasWordTiming || (enableProgress && text.isNotEmpty);

  /// How long the line is meant to run: its own duration, else the gap to
  /// [nextLine], else the 5 s default.
  ///
  /// Callers pass *their* notion of the next line on purpose: the screen
  /// layout uses the preview line (absent whenever no preview is showing)
  /// while rolling uses the real successor, and those genuinely differ.
  Duration sweepTotal(LyricLine? nextLine) =>
      duration ??
      (nextLine != null
          ? nextLine.start - start
          : const Duration(seconds: 5));

  /// Per-word karaoke stop fraction — mirrors
  /// `beadline_lyrics::timeline::word_stop`, the one thing the widget used to
  /// compute for itself inside its build method.
  ///
  /// [adj] is the already-offset position, which is exactly what
  /// `LyricLineWidget` receives as `position`. [lineProgress] is the
  /// line-level sweep the caller already decided on — the widget passes
  /// `simulateProgress ? sweep : null`, so "simulation off" arrives here as
  /// `null` rather than as zero.
  double wordStopAt(
    Duration adj, {
    required bool enableProgress,
    required double? lineProgress,
  }) {
    var totalChars = 0;
    for (final w in words) {
      if (w.text.isNotEmpty) totalChars += w.text.length;
    }
    if (totalChars == 0) totalChars = 1;

    var charOffset = 0;
    var activeCharPos = -1.0;
    var anyDone = false;
    // The widget paints a *separate* done layer and masks it at the stop, but
    // it builds that layer word by word: a word whose turn has not come is
    // drawn fully transparent so the pending colour shows through it. The stop
    // must therefore halt at the first such word, or an earlier zero-duration
    // word could lift it to 1.0 and paint words that have not started as done.
    double? firstTransparent;

    for (final w in words) {
      if (w.text.isEmpty) continue;
      final len = w.text.length;
      final wordStart = start + w.relStart;
      final wordEnd = wordStart + w.duration;
      final startFrac = charOffset / totalChars;
      final endFrac = (charOffset + len) / totalChars;

      if (w.duration > Duration.zero) {
        if (adj >= wordEnd) {
          anyDone = true;
        } else if (adj >= wordStart) {
          final intra =
              ((adj - wordStart).inMicroseconds / w.duration.inMicroseconds)
                  .clamp(0.0, 1.0);
          activeCharPos = charOffset + len * intra;
        } else {
          firstTransparent = firstTransparent == null
              ? startFrac
              : math.min(firstTransparent, startFrac);
        }
      } else if (enableProgress) {
        final p = lineProgress;
        if (p != null && p > 0 && p >= endFrac) {
          anyDone = true;
        } else if (p != null && p > 0 && p > startFrac) {
          final frac = (p - startFrac) / (endFrac - startFrac);
          activeCharPos = charOffset + len * frac;
        } else if (p != null && p > 0) {
          firstTransparent = firstTransparent == null
              ? startFrac
              : math.min(firstTransparent, startFrac);
        } else {
          // Null sweep, or a sweep of exactly zero: the widget treats a
          // zero-duration word with no line progress as immediately done.
          anyDone = true;
        }
      } else {
        anyDone = true;
      }
      charOffset += len;
    }

    final stop = activeCharPos >= 0
        ? (activeCharPos / totalChars).clamp(0.0, 1.0)
        : (anyDone ? 1.0 : 0.0);
    if (firstTransparent != null && stop > firstTransparent) {
      return firstTransparent;
    }
    return stop;
  }

  /// Sweep arithmetic with no opinion about whether this line should sweep —
  /// the mirror of `beadline_lyrics::timeline::line_progress`.
  ///
  /// `null` when the window is empty (explicit zero or negative duration),
  /// which every caller must read as "no sweep exists" rather than as `0`.
  double? rawLineSweep(Duration adj, LyricLine? nextLine) {
    final total = sweepTotal(nextLine);
    if (total <= Duration.zero) return null;
    return ((adj - start).inMicroseconds / total.inMicroseconds)
        .clamp(0.0, 1.0);
  }

  /// Line-level sweep fraction at the already-offset time [adj], or `null`
  /// when the line must not sweep.
  ///
  /// `null` means "render the whole line in the done colour"; it is not the
  /// same as `0`, which means "nothing done yet".
  double? lineSweepAt(
    Duration adj,
    LyricLine? nextLine, {
    required bool enableProgress,
  }) {
    if (!sweepsWith(enableProgress: enableProgress)) return null;
    return rawLineSweep(adj, nextLine);
  }
}
