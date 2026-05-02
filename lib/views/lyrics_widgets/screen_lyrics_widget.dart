import 'package:flutter/material.dart';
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
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final bool enableProgress;

  static const int _countdownThreshold = 10;

  @override
  Widget build(BuildContext context) {
    if (lyrics == null || lyrics!.isEmpty) return const SizedBox.shrink();

    final currentIndex = lyrics!.getLineIndexAt(position);
    final currentLine = lyrics!.getLineAt(position);
    final nextLine = lyrics!.getNextLine(position);

    final currentIsLeft = currentIndex.isOdd;
    final leftLine = currentIsLeft ? currentLine : nextLine;
    final rightLine = currentIsLeft ? nextLine : currentLine;
    final leftIsCurrent = currentIsLeft;

    // Compute progress
    double? leftProgress;
    double? rightProgress;
    final adj = position + (lyrics?.metadata.offset ?? Duration.zero);
    final activeLine = leftIsCurrent ? leftLine : rightLine;
    final hasTiming = activeLine?.duration != null || (activeLine?.words.isNotEmpty ?? false);
    final shouldProgress = hasTiming || enableProgress;
    if (shouldProgress && activeLine != null) {
      final total = activeLine.duration ?? const Duration(seconds: 5);
      if (total > Duration.zero) {
        final p = (adj - activeLine.start).inMicroseconds / total.inMicroseconds;
        if (leftIsCurrent) {
          leftProgress = p.clamp(0.0, 1.0);
        } else {
          rightProgress = p.clamp(0.0, 1.0);
        }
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
    if (nextLine != null) {
      final adjustedPosition = position + lyrics!.metadata.offset;
      final timeUntilNext = nextLine.start - adjustedPosition;
      final totalInterval = nextLine.start - (currentLine?.start ?? Duration.zero);
      if (totalInterval.inSeconds > _countdownThreshold &&
          timeUntilNext.inSeconds <= 5 &&
          timeUntilNext > Duration.zero) {
        countdownWidget = _CountdownIndicator(secondsRemaining: timeUntilNext.inSeconds);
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
          _buildSlot(
            leftLine,
            isCurrent: leftIsCurrent,
            progress: leftProgress,
            alignment: Alignment.centerLeft,
            doneColor: leftIsCurrent ? activeColor : nextPendingCol,
            pendingCol: leftIsCurrent ? currentPendingCol : nextPendingCol,
            fontSize: fontSize,
            countdown: nextLineIsLeft ? countdownWidget : null,
          ),
          const SizedBox(height: 4),
          _buildSlot(
            rightLine,
            isCurrent: !leftIsCurrent,
            progress: rightProgress,
            alignment: Alignment.centerRight,
            doneColor: !leftIsCurrent ? activeColor : nextPendingCol,
            pendingCol: !leftIsCurrent ? currentPendingCol : nextPendingCol,
            fontSize: fontSize,
            countdown: !nextLineIsLeft ? countdownWidget : null,
          ),
        ],
      ),
    );
  }

  Widget _buildSlot(
    LyricLine? line, {
    required bool isCurrent,
    double? progress,
    required Alignment alignment,
    Color? doneColor,
    Color? pendingCol,
    required double fontSize,
    Widget? countdown,
  }) {
    final isLeft = alignment == Alignment.centerLeft;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isLeft ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        if (countdown != null && !isCurrent) ...[
          Padding(
            padding: EdgeInsets.only(left: isLeft ? 0 : 48, right: isLeft ? 48 : 0),
            child: countdown,
          ),
          const SizedBox(height: 4),
        ],
        Padding(
          padding: EdgeInsets.only(left: isLeft ? 0 : 48, right: isLeft ? 48 : 0),
          child: LyricLineWidget(
            text: line?.text ?? '',
            line: line,
            lyrics: lyrics,
            progress: isCurrent ? progress : null,
            doneColor: doneColor,
            pendingCol: pendingCol,
            fontSize: fontSize,
            alignment: alignment,
            maxWidth: 800,
          ),
        ),
      ],
    );
  }
}

/// Countdown indicator for long intervals between lyrics.
/// Shows 3 dots that change color as the next lyric approaches.
class _CountdownIndicator extends StatelessWidget {
  const _CountdownIndicator({required this.secondsRemaining});
  final int secondsRemaining;
  static const int _dotCount = 3;

  @override
  Widget build(BuildContext context) {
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
              width: 10, height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < coloredDots ? Colors.yellow : Colors.white54,
                boxShadow: i < coloredDots
                    ? [BoxShadow(color: Colors.yellow.withValues(alpha: 0.8), blurRadius: 8, spreadRadius: 2)]
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}
