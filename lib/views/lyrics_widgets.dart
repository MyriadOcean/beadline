import 'package:flutter/material.dart';
import '../models/lyrics_extensions.dart';

/// Screen lyrics widget for KTV-style display.
/// Supports BLRC channel colors and per-word progress rendering.
class ScreenLyricsWidget extends StatelessWidget {
  const ScreenLyricsWidget({
    super.key,
    required this.lyrics,
    required this.position,
    this.ktvStyle = true,
    this.enableProgress = false,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final bool ktvStyle;
  final bool enableProgress;

  static const int _countdownThreshold = 10;

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.isEmpty) {
      return const SizedBox.shrink();
    }

    final currentIndex = lyrics!.getLineIndexAt(position);
    final currentLine = lyrics!.getLineAt(position);
    final nextLine = lyrics!.getNextLine(position);

    final currentIsLeft = currentIndex.isOdd;

    final leftLine = currentIsLeft ? currentLine : nextLine;
    final rightLine = currentIsLeft ? nextLine : currentLine;

    final leftText = leftLine?.text ?? '';
    final rightText = rightLine?.text ?? '';
    final leftIsCurrent = currentIsLeft;

    // Compute progress — always when timing data exists, simulated when enabled
    double? leftProgress;
    double? rightProgress;
    final adj = position + (lyrics?.metadata.offset ?? Duration.zero);
    final activeLine = leftIsCurrent ? leftLine : rightLine;
    final hasTiming = activeLine?.duration != null || (activeLine?.words.isNotEmpty ?? false);
    final shouldProgress = hasTiming || enableProgress;
    if (shouldProgress && activeLine != null) {
      final afterLine = lyrics?.lineAfter(activeLine);
      final p = _computeProgress(activeLine, afterLine, adj);
      if (leftIsCurrent) {
        leftProgress = p;
      } else {
        rightProgress = p;
      }
    }

    // Resolve channel colors per BLRC spec
    final activeColor = currentLine?.getActiveColor(lyrics);
    final nextPendingColor = nextLine?.getPendingColor(lyrics);

    Widget? countdownWidget;
    if (ktvStyle && nextLine != null) {
      final adjustedPosition = position + lyrics!.metadata.offset;
      final timeUntilNext = nextLine.timestamp - adjustedPosition;
      final totalInterval =
          nextLine.timestamp - (currentLine?.timestamp ?? Duration.zero);
      if (totalInterval.inSeconds > _countdownThreshold &&
          timeUntilNext.inSeconds <= 5 &&
          timeUntilNext.inSeconds > 0) {
        countdownWidget = _CountdownIndicator(
          secondsRemaining: timeUntilNext.inSeconds,
        );
      }
    }

    final nextLineIsLeft = !currentIsLeft;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.8)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildKtvLineWithCountdown(
            context,
            leftText,
            line: leftLine,
            isCurrentLine: leftIsCurrent,
            progress: leftProgress,
            alignment: Alignment.centerLeft,
            currentColor: leftIsCurrent ? activeColor : nextPendingColor,
            pendingColor: leftIsCurrent ? null : nextPendingColor,
            countdownWidget: nextLineIsLeft ? countdownWidget : null,
          ),
          const SizedBox(height: 4),
          _buildKtvLineWithCountdown(
            context,
            rightText,
            line: rightLine,
            isCurrentLine: !leftIsCurrent,
            progress: rightProgress,
            alignment: Alignment.centerRight,
            currentColor: !leftIsCurrent ? activeColor : nextPendingColor,
            pendingColor: !leftIsCurrent ? null : nextPendingColor,
            countdownWidget: !nextLineIsLeft ? countdownWidget : null,
          ),
        ],
      ),
    );
  }

  static double _computeProgress(LyricLine? line, LyricLine? nextLine, Duration adjustedPos) {
    if (line == null) return 0;
    final elapsed = adjustedPos - line.start;
    if (elapsed <= Duration.zero) return 0;

    // Per-word timing: each word fills individually
    if (line.words.isNotEmpty) {
      final totalUs = line.words.fold<int>(0, (s, w) => s + w.duration.inMicroseconds);
      if (totalUs > 0) {
        var filledUs = 0;
        for (final w in line.words) {
          final wordEnd = w.relStart.inMicroseconds + w.duration.inMicroseconds;
          final eUs = elapsed.inMicroseconds;
          if (eUs >= wordEnd) {
            filledUs += w.duration.inMicroseconds;
          } else if (eUs > w.relStart.inMicroseconds) {
            filledUs += eUs - w.relStart.inMicroseconds;
            break;
          } else {
            break;
          }
        }
        return (filledUs / totalUs).clamp(0.0, 1.0);
      }
      // Fall through to linear progress if all word durations are zero
    }

    // Linear progress from line duration or gap to next line
    final total = line.duration ?? (nextLine != null ? nextLine.start - line.start : Duration(seconds: 1));
    if (total <= Duration.zero) return 0;
    if (elapsed >= total) return 1;
    return elapsed.inMicroseconds / total.inMicroseconds;
  }

  Widget _buildKtvLineWithCountdown(
    BuildContext context,
    String text, {
    LyricLine? line,
    required bool isCurrentLine,
    double? progress,
    required Alignment alignment,
    Color? currentColor,
    Color? pendingColor,
    Widget? countdownWidget,
  }) {
    final isLeft = alignment == Alignment.centerLeft;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isLeft
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        if (countdownWidget != null && !isCurrentLine) ...[
          Padding(
            padding: EdgeInsets.only(
              left: isLeft ? 0 : 48,
              right: isLeft ? 48 : 0,
            ),
            child: countdownWidget,
          ),
          const SizedBox(height: 4),
        ],
        _buildKtvLine(
          context,
          text,
          line: line,
          isCurrentLine: isCurrentLine,
          progress: progress,
          alignment: alignment,
          currentColor: currentColor,
          pendingColor: pendingColor,
        ),
      ],
    );
  }

  Widget _buildKtvLine(
    BuildContext context,
    String text, {
    LyricLine? line,
    required bool isCurrentLine,
    double? progress,
    required Alignment alignment,
    Color? currentColor,
    Color? pendingColor,
  }) {
    if (text.isEmpty) return const SizedBox(height: 36);

    final isLeft = alignment == Alignment.centerLeft;
    final screenHeight = MediaQuery.of(context).size.height;
    final baseFontSize = (screenHeight / 480) * 28;
    final fontSize = baseFontSize.clamp(24.0, 96.0);

    final doneColor = currentColor ?? Colors.yellow;
    final pendingCol = currentColor?.withValues(alpha: 0.35) ?? Colors.white38;

    Widget textWidget;
    final hasChWords = line != null && line.words.isNotEmpty &&
        line.words.any((w) => w.channels.isNotEmpty);

    if (hasChWords) {
      final doneSpans = <InlineSpan>[];
      final pendSpans = <InlineSpan>[];
      final lCh = line!.channels;
      final doc = lyrics;
      for (final w in line.words) {
        final chIds = w.channels.isNotEmpty ? w.channels : lCh;
        final doneColors = <Color>[];
        final pendColors = <Color>[];
        if (doc != null && chIds.isNotEmpty) {
          // First check for compound channel override (e.g., "s1,s2" as a single key)
          final compoundKey = chIds.join(',');
          for (final c in doc.metadata.channels) {
            if (c.id == compoundKey) {
              final d = parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
              if (d != null) doneColors.add(d);
              final p = parseHexColor(c.colorPending);
              if (p != null) pendColors.add(p);
              break;
            }
          }
          // Fallback: blend individual channels
          if (doneColors.isEmpty) {
            for (final cId in chIds) {
              for (final c in doc.metadata.channels) {
                if (c.id == cId) {
                  final d = parseHexColor(c.colorDone) ?? parseHexColor(c.colorPending);
                  if (d != null) doneColors.add(d);
                  final p = parseHexColor(c.colorPending);
                  if (p != null) pendColors.add(p);
                  break;
                }
              }
            }
          }
        }
        final doneC = blendColors(doneColors) ?? Colors.yellow;
        final pendC = blendColors(pendColors) ?? Colors.white38;
        doneSpans.add(TextSpan(text: w.text, style: TextStyle(color: doneC, fontSize: fontSize, fontWeight: FontWeight.bold)));
        pendSpans.add(TextSpan(text: w.text, style: TextStyle(color: pendC, fontSize: fontSize, fontWeight: FontWeight.bold)));
      }
      final p = progress?.clamp(0.0, 1.0) ?? 0.0;
      if (isCurrentLine && p > 0 && p < 1) {
        textWidget = Stack(children: [
          RichText(text: TextSpan(children: pendSpans), textAlign: TextAlign.start),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              colors: [Colors.white, Colors.transparent],
              stops: [p, p],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: RichText(text: TextSpan(children: doneSpans), textAlign: TextAlign.start),
          ),
        ]);
      } else {
        textWidget = RichText(text: TextSpan(children: isCurrentLine ? doneSpans : pendSpans), textAlign: TextAlign.start);
      }
    } else if (isCurrentLine && progress != null && progress > 0) {
      final p = progress.clamp(0.0, 1.0);
      if (p >= 1.0) {
        textWidget = Text(text, style: TextStyle(color: doneColor, fontSize: fontSize, fontWeight: FontWeight.bold, shadows: [
          Shadow(blurRadius: 8, color: doneColor.withValues(alpha: 0.7)),
          const Shadow(blurRadius: 16, offset: Offset(2, 2)),
        ]));
      } else {
        textWidget = ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: [doneColor, pendingCol],
            stops: [p, p],
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: Text(text, style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.bold)),
        );
      }
    } else {
      final style = isCurrentLine
          ? TextStyle(color: doneColor, fontSize: fontSize, fontWeight: FontWeight.bold, shadows: [
              Shadow(blurRadius: 8, color: doneColor.withValues(alpha: 0.7)),
              const Shadow(blurRadius: 16, offset: Offset(2, 2)),
            ])
          : TextStyle(color: pendingColor?.withValues(alpha: 0.7) ?? Colors.white70, fontSize: fontSize, fontWeight: FontWeight.w500,
              shadows: const [Shadow(blurRadius: 4, color: Colors.black54, offset: Offset(1, 1))]);
      textWidget = Text(text, style: style, maxLines: 2, overflow: TextOverflow.ellipsis);
    }

    return Align(
      alignment: alignment,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 800),
        padding: EdgeInsets.only(left: isLeft ? 0 : 48, right: isLeft ? 48 : 0),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
          child: textWidget,
        ),
      ),
    );
  }
}

class _ProgressClipper extends CustomClipper<Rect> {
  final double progress;
  _ProgressClipper(this.progress);
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * progress, size.height);
  @override
  bool shouldReclip(_ProgressClipper old) => old.progress != progress;
}

Widget _buildKtvLine(
  BuildContext context,
  String text, {
  required bool isCurrentLine,
  required Alignment alignment,
  Color? currentColor,
  Color? pendingColor,
}) {
  if (text.isEmpty) return const SizedBox(height: 36);

  final isLeft = alignment == Alignment.centerLeft;
  final screenHeight = MediaQuery.of(context).size.height;
  final baseFontSize = (screenHeight / 480) * 28;
  final fontSize = baseFontSize.clamp(24.0, 96.0);

  final textStyle = isCurrentLine
      ? TextStyle(
          color: currentColor ?? Colors.yellow,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              blurRadius: 8,
              color: (currentColor ?? Colors.orange).withValues(alpha: 0.7),
            ),
            Shadow(blurRadius: 16, offset: const Offset(2, 2)),
          ],
        )
      : TextStyle(
          color: pendingColor?.withValues(alpha: 0.7) ?? Colors.white70,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          shadows: const [
            Shadow(blurRadius: 4, color: Colors.black54, offset: Offset(1, 1)),
          ],
        );

  return Align(
    alignment: alignment,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 800),
      padding: EdgeInsets.only(left: isLeft ? 0 : 48, right: isLeft ? 48 : 0),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: Text(
          text,
          style: textStyle,
          textAlign: isLeft ? TextAlign.left : TextAlign.right,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

/// Countdown indicator widget for long intervals between lyrics (KTV mode)
/// Shows 3 dots above the next lyric line
/// - Displayed for last 5 seconds when interval > 10 seconds
/// - Color changes start at 3 seconds: dot 1 at 3s, dot 2 at 2s, dot 3 at 1s
/// - All dots colored at 1 second, then disappear
class _CountdownIndicator extends StatelessWidget {
  const _CountdownIndicator({required this.secondsRemaining});

  final int secondsRemaining;

  static const int _dotCount = 3;

  @override
  Widget build(BuildContext context) {
    // Dots change color from left to right as time decreases
    // 5s, 4s: no dots colored (all white)
    // 3s: first dot colored
    // 2s: first two dots colored
    // 1s: all three dots colored
    // 0s: indicator disappears (handled by parent)
    final coloredDots = secondsRemaining <= 3 ? (4 - secondsRemaining) : 0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < _dotCount; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < coloredDots ? Colors.yellow : Colors.white54,
                boxShadow: i < coloredDots
                    ? [
                        BoxShadow(
                          color: Colors.yellow.withValues(alpha: 0.8),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

/// Rolling lyrics widget for scrolling display
/// Shows lyrics scrolling from top to bottom with current line highlighted
/// Displays full screen with smooth scrolling animation
/// Requirements: 13.4
class RollingLyricsWidget extends StatefulWidget {
  const RollingLyricsWidget({
    super.key,
    required this.lyrics,
    required this.position,
    this.linesAbove = 4,
    this.linesBelow = 4,
    this.currentLineStyle,
    this.otherLineStyle,
    this.lineHeight = 48,
  });

  /// Parsed lyrics data
  final LyricsDocument? lyrics;

  /// Current playback position
  final Duration position;

  /// Number of lines to show above current line
  final int linesAbove;

  /// Number of lines to show below current line
  final int linesBelow;

  /// Text style for current line
  final TextStyle? currentLineStyle;

  /// Text style for other lines
  final TextStyle? otherLineStyle;

  /// Height of each line
  final double lineHeight;

  @override
  State<RollingLyricsWidget> createState() => _RollingLyricsWidgetState();
}

class _RollingLyricsWidgetState extends State<RollingLyricsWidget> {
  final ScrollController _scrollController = ScrollController();
  int _lastIndex = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(RollingLyricsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scrollToCurrentLine();
  }

  void _scrollToCurrentLine() {
    if (widget.lyrics == null || widget.lyrics!.isEmpty) {
      return;
    }

    final currentIndex = widget.lyrics!.getLineIndexAt(widget.position);
    if (currentIndex != _lastIndex && currentIndex >= 0) {
      _lastIndex = currentIndex;
      final targetOffset = currentIndex * widget.lineHeight;

      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lyrics == null || widget.lyrics!.isEmpty) {
      return const SizedBox.shrink();
    }

    final currentIndex = widget.lyrics!.getLineIndexAt(widget.position);
    final screenHeight = MediaQuery.of(context).size.height;

    // Scale font size based on screen height
    // Base size: 20px for ~480px height, scale proportionally
    final baseFontSize = (screenHeight / 480) * 28;
    final fontSize = baseFontSize.clamp(18.0, 288.0);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.8),
            Colors.black.withValues(alpha: 0.5),
            Colors.black.withValues(alpha: 0.5),
            Colors.black.withValues(alpha: 0.8),
          ],
          stops: const [0.0, 0.15, 0.85, 1.0],
        ),
      ),
      child: ShaderMask(
        shaderCallback: (Rect bounds) {
          return const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0.0, 0.15, 0.85, 1.0],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: ListView.builder(
          controller: _scrollController,
          itemCount: widget.lyrics!.lines.length,
          itemExtent: widget.lineHeight,
          padding: EdgeInsets.symmetric(
            vertical: widget.linesAbove * widget.lineHeight,
          ),
          itemBuilder: (context, index) {
            final line = widget.lyrics!.lines[index];
            final isCurrent = index == currentIndex;
            final distance = (index - currentIndex).abs();

            // Calculate opacity based on distance from current line
            final opacity = isCurrent
                ? 1.0
                : (1.0 - (distance * 0.15)).clamp(0.3, 0.7);

            // Scale font size based on screen height
            final textStyle = TextStyle(
              color: isCurrent
                  ? Colors.cyan
                  : Colors.white.withValues(alpha: opacity),
              fontSize: fontSize,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
              shadows: isCurrent
                  ? const [Shadow(blurRadius: 12, color: Colors.cyan)]
                  : null,
            );

            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  line.text,
                  style: textStyle,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Lyrics display container that switches between modes
/// Requirements: 13.1, 13.2, 13.4
class LyricsDisplay extends StatelessWidget {
  const LyricsDisplay({
    super.key,
    required this.lyrics,
    required this.position,
    required this.mode,
    this.ktvMode = false,
    this.enableProgress = false,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final LyricsDisplayMode mode;
  final bool ktvMode;
  final bool enableProgress;

  @override
  Widget build(BuildContext context) {
    // In KTV mode, always use screen mode
    final effectiveMode = ktvMode ? LyricsDisplayMode.screen : mode;

    switch (effectiveMode) {
      case LyricsDisplayMode.off:
        return const SizedBox.shrink();
      case LyricsDisplayMode.screen:
        return ScreenLyricsWidget(
          lyrics: lyrics,
          position: position,
          ktvStyle: ktvMode,
          enableProgress: enableProgress,
        );
      case LyricsDisplayMode.rolling:
        return RollingLyricsWidget(lyrics: lyrics, position: position);
      case LyricsDisplayMode.floating:
        // Floating mode is handled separately by FloatingLyricsWindow
        // This widget doesn't render anything for floating mode
        return const SizedBox.shrink();
    }
  }
}

/// Lyrics display mode enum
enum LyricsDisplayMode {
  /// No lyrics displayed
  off,

  /// Lyrics on main screen (KTV style)
  screen,

  /// Floating window overlay
  floating,

  /// Rolling/scrolling lyrics
  rolling,
}
