import 'package:flutter/material.dart';
import '../../models/lyrics_extensions.dart' show LyricLine, LyricsDocument, parseHexColor, blendColors;

/// Renders a single lyric line with progress fill, channel colors,
/// and per-word channel switching support.
class LyricLineWidget extends StatelessWidget {
  const LyricLineWidget({
    super.key,
    required this.text,
    this.line,
    this.progress,
    this.doneColor,
    this.pendingCol,
    this.fontSize = 28,
    this.alignment = Alignment.center,
    this.maxWidth = 800,
    this.lyrics,
  });

  final String text;
  final LyricLine? line;
  final double? progress;
  final Color? doneColor;
  final Color? pendingCol;
  final double fontSize;
  final Alignment alignment;
  final double maxWidth;
  final LyricsDocument? lyrics;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox(height: 36);

    final doneC = doneColor ?? Colors.yellow;
    final pendC = pendingCol ?? Colors.white70;

    final hasChannelWords = line != null &&
        line!.words.isNotEmpty &&
        line!.words.any((w) => w.channels.isNotEmpty);

    Widget textWidget;
    if (hasChannelWords && lyrics != null) {
      textWidget = _buildPerWord(doneC, pendC);
    } else if (progress != null) {
      final p = progress!.clamp(0.0, 1.0);
      textWidget = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          colors: [doneC, pendC],
          stops: [p, p],
        ).createShader(bounds),
        blendMode: BlendMode.srcIn,
        child: Text(text, style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.bold)),
      );
    } else {
      textWidget = Text(text, style: TextStyle(
        color: pendC, fontSize: fontSize, fontWeight: FontWeight.w500,
        shadows: const [Shadow(blurRadius: 4, color: Colors.black54, offset: Offset(1, 1))]),
        maxLines: 2, overflow: TextOverflow.ellipsis);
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

  Widget _buildPerWord(Color doneC, Color pendC) {
    final doneSpans = <InlineSpan>[];
    final pendSpans = <InlineSpan>[];
    final lCh = line!.channels;
    final doc = lyrics!;

    for (final w in line!.words) {
      if (w.text.isEmpty) continue;
      final chIds = w.channels.isNotEmpty ? w.channels : lCh;
      var wDone = doneC, wPend = pendC;
      if (chIds.isNotEmpty) {
        // 1) Check for a compound channel whose id matches the joined key
        //    e.g. ["s1","s2"] matches a channel with id "s1,s2".
        final compoundKey = chIds.join(',');
        bool found = false;
        for (final c in doc.metadata.channels) {
          if (c.id == compoundKey) {
            wDone = parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending) ?? doneC;
            wPend = parseHexColor(c.colorPending) ?? pendC;
            found = true;
            break;
          }
        }
        // 2) No compound channel — blend the individual channels.
        if (!found) {
          final doneColors = <Color>[];
          final pendingColors = <Color>[];
          for (final chId in chIds) {
            for (final c in doc.metadata.channels) {
              if (c.id == chId) {
                final d = parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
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
      doneSpans.add(TextSpan(text: w.text, style: TextStyle(color: wDone, fontSize: fontSize, fontWeight: FontWeight.bold)));
      pendSpans.add(TextSpan(text: w.text, style: TextStyle(color: wPend, fontSize: fontSize, fontWeight: FontWeight.bold)));
    }

    if (progress != null && progress! > 0) {
      final p = progress!.clamp(0.0, 1.0);
      return Stack(children: [
        RichText(text: TextSpan(children: pendSpans)),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: const [Colors.white, Colors.transparent],
            stops: [p, p],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: RichText(text: TextSpan(children: doneSpans)),
        ),
      ]);
    }
    return RichText(text: TextSpan(children: pendSpans));
  }
}
