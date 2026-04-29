import 'dart:ui';

import '../src/rust/api/lyrics_api.dart';
import '../src/rust/third_party/beadline_lyrics/model.dart';

export '../src/rust/third_party/beadline_lyrics/model.dart';

extension LyricLineExt on LyricLine {
  Duration get timestamp => start;

  /// Resolve the display color for this line from the document's channel config.
  /// Returns null if no channel or channel not found (use fallback).
  Color? getChannelColor(LyricsDocument? doc) {
    if (channel == null || doc == null) return null;
    final cfg = doc.metadata.channels.cast<ChannelConfig?>().firstWhere(
      (c) => c?.id == channel,
      orElse: () => null,
    );
    if (cfg == null) return null;
    final hex = cfg.color.replaceFirst('#', '');
    if (hex.length == 6) return Color(int.parse('FF$hex', radix: 16));
    if (hex.length == 8) return Color(int.parse(hex, radix: 16));
    return null;
  }

  Color? getChannelColorPending(LyricsDocument? doc) {
    if (channel == null || doc == null) return null;
    final cfg = doc.metadata.channels.cast<ChannelConfig?>().firstWhere(
      (c) => c?.id == channel,
      orElse: () => null,
    );
    if (cfg == null || cfg.colorPending == null) return null;
    final hex = cfg.colorPending!.replaceFirst('#', '');
    if (hex.length == 6) return Color(int.parse('FF$hex', radix: 16));
    if (hex.length == 8) return Color(int.parse(hex, radix: 16));
    return null;
  }

  Color? getChannelColorDone(LyricsDocument? doc) {
    if (channel == null || doc == null) return null;
    final cfg = doc.metadata.channels.cast<ChannelConfig?>().firstWhere(
      (c) => c?.id == channel,
      orElse: () => null,
    );
    if (cfg == null || cfg.colorDone == null) return null;
    final hex = cfg.colorDone!.replaceFirst('#', '');
    if (hex.length == 6) return Color(int.parse('FF$hex', radix: 16));
    if (hex.length == 8) return Color(int.parse(hex, radix: 16));
    return null;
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
}
