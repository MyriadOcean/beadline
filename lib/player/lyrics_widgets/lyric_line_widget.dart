import 'package:flutter/material.dart';
import '../../models/lyrics_extensions.dart'
    show LyricLine, LyricWord, LyricsDocument, parseHexColor, blendColors;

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

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox(height: 36);

    final doneC = doneColor ?? Colors.yellow;
    final pendC = pendingCol ?? Colors.white70;

    final hasChannelWords =
        line != null &&
        line!.words.isNotEmpty &&
        line!.words.any((w) => w.channels.isNotEmpty);

    final hasWordTiming =
        line != null &&
        line!.words.isNotEmpty &&
        line!.words.any((w) => w.duration > Duration.zero);

    Widget textWidget;
    if (hasWordTiming && position != null && line != null && lyrics != null) {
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
      // No timing, no progress — render as a single color.
      // If position has passed the line start, it's done; otherwise pending.
      final lineDone =
          position != null && line != null && position! >= line!.start;
      final color = lineDone ? doneC : pendC;
      final weight = lineDone ? FontWeight.bold : FontWeight.w500;
      textWidget = Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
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
  // Uniform gradient (no per-word timing) — old behavior
  // -------------------------------------------------------------------------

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
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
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
          ),
        ),
      );
      pendingSpans.add(
        TextSpan(
          text: w.text,
          style: TextStyle(
            color: wPend,
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }

    if (progress != null && progress! > 0) {
      final p = progress!.clamp(0.0, 1.0);
      return Stack(
        children: [
          RichText(text: TextSpan(children: pendingSpans)),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              colors: const [Colors.white, Colors.transparent],
              stops: [p, p],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: RichText(text: TextSpan(children: doneSpans)),
          ),
        ],
      );
    }
    return RichText(text: TextSpan(children: pendingSpans));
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
    var activeCharPos = -1.0;
    var anyDone = false;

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
            fontWeight: FontWeight.w500,
          ),
        ),
      );

      final wordStart = line!.start + w.relStart;
      final wordEnd = wordStart + w.duration;

      if (w.duration > Duration.zero) {
        // Word has explicit timing — use per-word position
        if (pos >= wordEnd) {
          anyDone = true;
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
              ),
            ),
          );
        } else if (pos >= wordStart) {
          final intraP =
              ((pos - wordStart).inMicroseconds / w.duration.inMicroseconds)
                  .clamp(0.0, 1.0);
          activeCharPos = charOffset + w.text.length * intraP;
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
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
            anyDone = true;
            doneSpans.add(
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: wDone,
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                ),
              ),
            );
          } else if (lineProgress > charStartFrac) {
            final frac =
                (lineProgress - charStartFrac) / (charEndFrac - charStartFrac);
            activeCharPos = charOffset + w.text.length * frac;
            doneSpans.add(
              TextSpan(
                text: w.text,
                style: TextStyle(
                  color: wDone,
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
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
                ),
              ),
            );
          }
        } else {
          // No line progress — zero-duration word is immediately done
          anyDone = true;
          doneSpans.add(
            TextSpan(
              text: w.text,
              style: TextStyle(
                color: wDone,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
              ),
            ),
          );
        }
      }
      charOffset += w.text.length;
    }

    final stop = activeCharPos >= 0
        ? (activeCharPos / totalVisibleChars).clamp(0.0, 1.0)
        : (anyDone ? 1.0 : 0.0);

    return Stack(
      children: [
        RichText(text: TextSpan(children: pendingSpans)),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: const [Colors.white, Colors.transparent],
            stops: [stop, stop],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: RichText(text: TextSpan(children: doneSpans)),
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
