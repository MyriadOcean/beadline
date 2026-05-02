import 'dart:ui';

import '../src/rust/api/lyrics_api.dart';
import '../src/rust/third_party/beadline_lyrics/model.dart';

export '../src/rust/third_party/beadline_lyrics/model.dart';

/// Blend multiple colors by averaging their RGB(A) components.
/// Returns null if colors is empty (caller should provide fallback).
Color? blendColors(List<Color> colors) {
  if (colors.isEmpty) return null;
  if (colors.length == 1) return colors.first;
  int r = 0, g = 0, b = 0, a = 0;
  for (final c in colors) {
    r += c.red; g += c.green; b += c.blue; a += c.alpha;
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
          final done = parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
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

  static Color? _parseHex(String? hex) {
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
      final lineEnd = line.start + (line.duration ?? const Duration(seconds: 5));
      if (line.start <= adj && adj < lineEnd) {
        result.add(line);
      }
    }
    return result;
  }

  /// Returns lines starting within [lookahead] seconds from [position].
  List<LyricLine> getUpcomingLines(Duration position, {int lookaheadSeconds = 8}) {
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
