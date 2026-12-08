import 'package:flutter/material.dart';
import '../../models/lyric_font.dart';
import '../../models/lyrics_extensions.dart'
    show
        LyricLine,
        LyricLineTiming,
        LyricWord,
        LyricsDocument,
        parseHexColor,
        blendColors;

/// Renders a single lyric line with progress fill, channel colors,
/// and per-word timing support.
class LyricLineWidget extends StatelessWidget {
  const LyricLineWidget({
    super.key,
    required this.text,
    this.line,
    this.progress,
    this.position,
    this.doneColor,
    this.pendingCol,
    this.fontSize = 28,
    this.alignment = Alignment.center,
    this.maxWidth = 800,
    this.lyrics,
    this.simulateProgress = false,
    this.forCapture = false,
    this.fontFamily = kBundledLyricFontFamily,
  });


  final String text;
  final LyricLine? line;
  final double? progress;

  /// Absolute playback position for per-word timing.
  final Duration? position;
  final Color? doneColor;
  final Color? pendingCol;
  final double fontSize;
  final Alignment alignment;
  final double maxWidth;
  final LyricsDocument? lyrics;

  /// Whether line-level simulated progress should fill zero-duration words.
  final bool simulateProgress;

  /// Reserved for background control in the lyrics widget tree. Text rendering
  /// is always identical between capture and in-app to ensure pixel-identical
  /// lyric overlay frames.
  final bool forCapture;

  /// Typeface for every glyph this line draws.
  ///
  /// `RichText` does NOT inherit `DefaultTextStyle`, so the family has to be
  /// handed to each `RichText` explicitly (via the root `TextSpan`) and baked
  /// into each standalone [Text]'s style — otherwise the per-word spans fall
  /// back to the platform font while the rest of the line uses the bundled
  /// one, which is precisely the split requirement 1 forbids.
  final String fontFamily;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox(height: 36);

    final doneC = doneColor ?? Colors.yellow;
    final pendC = pendingCol ?? Colors.white70;

    final hasChannelWords =
        line != null &&
        line!.words.isNotEmpty &&
        line!.words.any((w) => w.channels.isNotEmpty);

    // Unified rendering: the same code path runs for both in-app display
    // and offscreen capture. This eliminates visual differences between the
    // two by construction.
    Widget textWidget;
    if (line != null && line!.words.isNotEmpty &&
        position != null && lyrics != null) {
      textWidget = _buildPerWordTimed(
        doneC,
        pendC,
        simulateProgress ? progress : null,
      );
    } else if (hasChannelWords && lyrics != null) {
      textWidget = _buildPerWordChannel(doneC, pendC);
    } else if (progress != null) {
      textWidget = _buildUniformGradientFromProgress(doneC, pendC);
    } else {
      final lineDone =
          position != null && line != null && position! >= line!.start;
      final color = lineDone ? doneC : pendC;
      final weight = lineDone ? FontWeight.bold : FontWeight.w500;
      textWidget = Text(
        text,
        style: TextStyle(
          fontFamily: fontFamily,
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          decoration: TextDecoration.none,
          shadows: const [
            Shadow(blurRadius: 4, color: Colors.black54, offset: Offset(1, 1)),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Align(
      alignment: alignment,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: textWidget,
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Uniform gradient (no per-word timing) — ShaderMask hard cutoff
  // -------------------------------------------------------------------------

  /// Every span in this widget must resolve to [fontFamily].
  ///
  /// `RichText` does not read `DefaultTextStyle` and this Flutter version has
  /// no `RichText.textStyle`, so the family has to be carried on the root
  /// [TextSpan]. Child spans inherit it: `TextSpan` merges its own style onto
  /// the parent's, so they win on the properties they set (colour, size,
  /// weight) while keeping one face across the whole line.
  Widget _rich(List<InlineSpan> spans) => RichText(
        text: TextSpan(
          style: TextStyle(fontFamily: fontFamily),
          children: spans,
        ),
      );

  Widget _buildUniformGradientFromProgress(Color doneC, Color pendC) {
    final p = progress!.clamp(0.0, 1.0);
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [doneC, pendC],
        stops: [p, p],
      ).createShader(bounds),
      blendMode: BlendMode.srcIn,
      child: Text(
        text,
        style: TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Per-word channel colors only (no timing) — fallback for channel words
  // without timing data
  // -------------------------------------------------------------------------

  Widget _buildPerWordChannel(Color doneC, Color pendC) {
    final doneSpans = <InlineSpan>[];
    final pendingSpans = <InlineSpan>[];

    for (final w in line!.words) {
      if (w.text.isEmpty) continue;
      final (wDone, wPend) = _resolveWordColors(w, doneC, pendC);
      doneSpans.add(
        TextSpan(
          text: w.text,
          style: TextStyle(
            color: wDone,
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            decoration: TextDecoration.none,
          ),
        ),
      );
      pendingSpans.add(
        TextSpan(
          text: w.text,
          style: TextStyle(
            color: wPend,
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }

    if (progress != null && progress! > 0) {
      final p = progress!.clamp(0.0, 1.0);
      return Stack(
        children: [
          _rich(pendingSpans),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              colors: const [Colors.white, Colors.transparent],
              stops: [p, p],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: _rich(doneSpans),
          ),
        ],
      );
    }
    return _rich(pendingSpans);
  }

  // -------------------------------------------------------------------------
  // Per-word timed highlight — each word lights up at its timestamp,
  // with smooth intra-character color transition via ShaderMask gradient.
  // -------------------------------------------------------------------------

  Widget _buildPerWordTimed(Color doneC, Color pendC, double? lineProgress) {
    final pos = position!;
    final words = line!.words;
    final pendingSpans = <InlineSpan>[];
    final doneSpans = <InlineSpan>[];

    // Pre-compute total visible characters for line-progress-based zero-dur words
    var totalVisibleChars = 0;
    for (final w in words) {
      if (w.text.isNotEmpty) totalVisibleChars += w.text.length;
    }
    if (totalVisibleChars == 0) totalVisibleChars = 1;

    var charOffset = 0;

    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.text.isEmpty) continue;
      final (wDone, wPend) = _resolveWordColors(w, doneC, pendC);

      pendingSpans.add(
        TextSpan(
          text: w.text,
          style: TextStyle(
            color: wPend,
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            decoration: TextDecoration.none,
          ),
        ),
      );

      final wordStart = line!.start + w.relStart;
      final wordEnd = wordStart + w.duration;

      if (w.duration > Duration.zero) {
        // Word has explicit timing — use per-word position
        if (pos >= wordEnd) {
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
          );
        } else if (pos >= wordStart) {
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
          );
        } else {
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: Colors.transparent,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
          );
        }
      } else {
        // Zero-duration word — use line-level progress if available
        if (lineProgress != null && lineProgress > 0) {
          final charStartFrac = charOffset / totalVisibleChars;
          final charEndFrac = (charOffset + w.text.length) / totalVisibleChars;
          if (lineProgress >= charEndFrac) {
            doneSpans.add(
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: wDone,
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none,
                ),
              ),
            );
          } else if (lineProgress > charStartFrac) {
            doneSpans.add(
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: wDone,
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none,
                ),
              ),
            );
          } else {
            doneSpans.add(
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: Colors.transparent,
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none,
                ),
              ),
            );
          }
        } else {
          // No line progress — zero-duration word is immediately done
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
          );
        }
      }
      charOffset += w.text.length;
    }

    // One implementation of the karaoke stop, shared with the cast renderer
    // (`beadline_lyrics::timeline::word_stop`) and with the parity test. This
    // used to be a third copy of the same accumulators, kept inside build().
    final stop = line!.wordStopAt(
      pos,
      enableProgress: simulateProgress,
      lineProgress: lineProgress,
    );

    return Stack(
      children: [
        _rich(pendingSpans),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: const [Colors.white, Colors.transparent],
            stops: [stop, stop],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: _rich(doneSpans),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Channel color resolution
  // -------------------------------------------------------------------------

  (Color done, Color pending) _resolveWordColors(
    LyricWord w,
    Color doneC,
    Color pendC,
  ) {
    final lCh = line!.channels;
    final doc = lyrics!;
    final chIds = w.channels.isNotEmpty ? w.channels : lCh;
    var wDone = doneC, wPend = pendC;
    if (chIds.isNotEmpty) {
      final compoundKey = chIds.join(',');
      var found = false;
      for (final c in doc.metadata.channels) {
        if (c.id == compoundKey) {
          wDone =
              parseHexColor(c.colorDone) ??
              parseHexColor(c.colorPending) ??
              doneC;
          wPend = parseHexColor(c.colorPending) ?? pendC;
          found = true;
          break;
        }
      }
      if (!found) {
        final doneColors = <Color>[];
        final pendingColors = <Color>[];
        for (final chId in chIds) {
          for (final c in doc.metadata.channels) {
            if (c.id == chId) {
              final d =
                  parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
              if (d != null) doneColors.add(d);
              final p = parseHexColor(c.colorPending);
              if (p != null) pendingColors.add(p);
              break;
            }
          }
        }
        final blendedDone = blendColors(doneColors);
        final blendedPending = blendColors(pendingColors);
        if (blendedDone != null) wDone = blendedDone;
        if (blendedPending != null) wPend = blendedPending;
      }
    }
    return (wDone, wPend);
  }
}
