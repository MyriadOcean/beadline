import 'package:flutter/material.dart';
import '../../models/lyric_font.dart';
import '../../models/lyrics_extensions.dart';
import 'lyric_line_widget.dart';

/// KTV-style screen lyrics display.
/// Shows two lines alternating left/right with smooth progress fill.
/// Uses BLRC channel colors when available.
class ScreenLyricsWidget extends StatelessWidget {
  const ScreenLyricsWidget({
    super.key,
    required this.lyrics,
    required this.position,
    this.enableProgress = false,
    this.isForCapture = false,
    this.countdownDotSize = 20,
    this.countdownThreshold = 5,
    this.countdownDisplaySeconds = 3,
    this.nextLyricPreviewThreshold = 10,
    this.lyricFadeDelay = 3,
    this.fontFamily = kBundledLyricFontFamily,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final bool enableProgress;

  /// When true, omit the dark gradient background so the rendered PNG has a
  /// fully transparent backdrop — used by the off-screen lyric frame capture.
  final bool isForCapture;

  final double countdownDotSize;
  final int countdownThreshold;
  final int countdownDisplaySeconds;
  final int nextLyricPreviewThreshold;
  final int lyricFadeDelay;

  /// Typeface for every glyph. Must match what the cast renderer draws or
  /// requirement 1 (identical display) fails on the typeface alone.
  final String fontFamily;

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.isEmpty) return const SizedBox.shrink();

    final currentIndex = lyrics!.getLineIndexAt(position);
    final currentLine = lyrics!.getLineAt(position);
    final nextLine = lyrics!.getNextLine(position);

    final currentIsLeft = currentIndex.isOdd;

    final adjustedPosition =
        position + (lyrics?.metadata.offset ?? Duration.zero);
    final timeUntilNext = nextLine != null
        ? nextLine.start - adjustedPosition
        : Duration.zero;
    final totalInterval = nextLine != null
        ? nextLine.start - (currentLine?.start ?? Duration.zero)
        : Duration.zero;

    // Lyric fade delay: hide completed line after it finishes + delay seconds
    final lineEnd = currentLine != null
        ? currentLine.start +
              (currentLine.duration ?? const Duration(seconds: 5))
        : Duration.zero;
    final lineFinished = currentLine != null && adjustedPosition > lineEnd;
    final fadeExpired =
        lineFinished &&
        (adjustedPosition - lineEnd).inSeconds >= lyricFadeDelay;
    final effectiveCurrentLine = fadeExpired ? null : currentLine;

    // Show next lyric as preview when remaining time is within threshold.
    final showNextPreview =
        nextLine != null &&
        timeUntilNext > Duration.zero &&
        timeUntilNext.inSeconds <= nextLyricPreviewThreshold;

    final leftLine = currentIsLeft
        ? effectiveCurrentLine
        : (showNextPreview ? nextLine : null);
    final rightLine = currentIsLeft
        ? (showNextPreview ? nextLine : null)
        : effectiveCurrentLine;
    final leftIsCurrent = currentIsLeft;

    // Compute progress — one rule, in `LyricLineTiming`, shared with the
    // screen, rolling and floating layouts and with the cast renderer.
    double? leftProgress;
    double? rightProgress;
    final adj = position + (lyrics?.metadata.offset ?? Duration.zero);
    final activeLine = leftIsCurrent ? leftLine : rightLine;
    final activeNext = leftIsCurrent ? rightLine : leftLine;
    final activeSweep = activeLine?.lineSweepAt(
      adj,
      activeNext,
      enableProgress: enableProgress,
    );
    if (activeSweep != null) {
      if (leftIsCurrent) {
        leftProgress = activeSweep;
      } else {
        rightProgress = activeSweep;
      }
    }

    // Resolve channel colors
    final activeColor = currentLine?.getActiveColor(lyrics);
    final currentPendingCol = currentLine?.getPendingColor(lyrics);
    final nextPendingCol = nextLine?.getPendingColor(lyrics);

    final screenHeight = MediaQuery.of(context).size.height;
    final baseFontSize = (screenHeight / 480) * 28;
    final fontSize = baseFontSize.clamp(24.0, 96.0);

    Widget? countdownWidget;
    if (totalInterval.inSeconds > countdownThreshold &&
        timeUntilNext.inSeconds <= countdownDisplaySeconds &&
        timeUntilNext > Duration.zero) {
      countdownWidget = _CountdownIndicator(
        timeUntilNext: timeUntilNext,
        totalDots: countdownDisplaySeconds,
        dotSize: countdownDotSize,
      );
    }

    final nextLineIsLeft = !currentIsLeft;

    // When next line is not shown as preview, place dots below the current line
    // aligned to the side where the next line would appear.
    final currentLineSide = currentIsLeft
        ? Alignment.centerLeft
        : Alignment.centerRight;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: isForCapture
          ? null
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.8)],
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSlot(
            leftLine,
            isCurrent: leftIsCurrent,
            progress: leftProgress,
            position: leftIsCurrent ? adj : null,
            alignment: Alignment.centerLeft,
            doneColor: leftIsCurrent ? activeColor : nextPendingCol,
            pendingCol: leftIsCurrent ? currentPendingCol : nextPendingCol,
            fontSize: fontSize,
            countdown: (showNextPreview && nextLineIsLeft)
                ? countdownWidget
                : null,
            simulateProgress: enableProgress,
            forCapture: isForCapture,
          ),
          const SizedBox(height: 4),
          _buildSlot(
            rightLine,
            isCurrent: !leftIsCurrent,
            progress: rightProgress,
            position: !leftIsCurrent ? adj : null,
            alignment: Alignment.centerRight,
            doneColor: !leftIsCurrent ? activeColor : nextPendingCol,
            pendingCol: !leftIsCurrent ? currentPendingCol : nextPendingCol,
            fontSize: fontSize,
            countdown: (showNextPreview && !nextLineIsLeft)
                ? countdownWidget
                : null,
            simulateProgress: enableProgress,
            forCapture: isForCapture,
          ),
          // Dots below when next line preview is not shown
          if (countdownWidget != null && !showNextPreview)
            Padding(
              padding: EdgeInsets.only(
                left: currentIsLeft ? 0 : 48,
                right: currentIsLeft ? 48 : 0,
              ),
              child: Align(
                alignment: currentIsLeft
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: countdownWidget,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlot(
    LyricLine? line, {
    required bool isCurrent,
    double? progress,
    Duration? position,
    required Alignment alignment,
    Color? doneColor,
    Color? pendingCol,
    required double fontSize,
    Widget? countdown,
    bool simulateProgress = false,
    bool forCapture = false,
  }) {
    final isLeft = alignment == Alignment.centerLeft;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isLeft
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        if (countdown != null && !isCurrent) ...[
          Padding(
            padding: EdgeInsets.only(
              left: isLeft ? 0 : 48,
              right: isLeft ? 48 : 0,
            ),
            child: countdown,
          ),
          const SizedBox(height: 4),
        ],
        Padding(
          padding: EdgeInsets.only(
            left: isLeft ? 0 : 48,
            right: isLeft ? 48 : 0,
          ),
          child: LyricLineWidget(
            text: line?.text ?? '',
            line: line,
            lyrics: lyrics,
            progress: isCurrent ? progress : null,
            position: position,
            doneColor: doneColor,
            pendingCol: pendingCol,
            fontSize: fontSize,
            alignment: alignment,
            simulateProgress: simulateProgress,
            forCapture: forCapture,
            fontFamily: fontFamily,
          ),
        ),
      ],
    );
  }
}

/// Countdown indicator for long intervals between lyrics.
/// Each dot fills smoothly over its 1-second window.
class _CountdownIndicator extends StatelessWidget {
  const _CountdownIndicator({
    required this.timeUntilNext,
    this.totalDots = 5,
    this.dotSize = 20,
  });
  final Duration timeUntilNext;
  final int totalDots;
  final double dotSize;

  @override
  Widget build(BuildContext context) {
    final remainingMs = timeUntilNext.inMilliseconds.toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(totalDots, (i) {
        // Each dot covers a 1-second window.
        // Dot index 0 = the closest to next line (last second).
        // Dot index (totalDots-1) = furthest from next line (first second).
        final dotStartMs = (totalDots - 1 - i) * 1000.0;
        final dotEndMs = dotStartMs + 1000.0;

        double fillFraction;
        if (remainingMs >= dotEndMs) {
          fillFraction = 0.0; // not yet reached
        } else if (remainingMs <= dotStartMs) {
          fillFraction = 1.0; // fully done
        } else {
          fillFraction = (dotEndMs - remainingMs) / 1000.0;
        }
        fillFraction = fillFraction.clamp(0.0, 1.0);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SizedBox(
            width: dotSize,
            height: dotSize,
            child: Stack(
              children: [
                // Background (pending)
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white54,
                  ),
                ),
                // Filled portion (done) — clips to circle
                ClipOval(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: fillFraction,
                    child: Container(
                      width: dotSize,
                      height: dotSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.yellow,
                        boxShadow: fillFraction > 0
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
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}
