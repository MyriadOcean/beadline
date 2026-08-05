import 'package:flutter/material.dart';
import '../../models/lyrics_extensions.dart';
import 'lyric_line_widget.dart';

/// Rolling/scrolling lyrics display.
/// Shows lyrics scrolling with the current line highlighted and gradient fade.
class RollingLyricsWidget extends StatefulWidget {
  const RollingLyricsWidget({
    super.key,
    required this.lyrics,
    required this.position,
    this.linesAbove = 4,
    this.linesBelow = 4,
    this.lineHeight = 48,
    this.enableProgress = false,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final int linesAbove;
  final int linesBelow;
  final double lineHeight;
  final bool enableProgress;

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
    if (widget.lyrics == null || widget.lyrics!.isEmpty) return;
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

    final doc = widget.lyrics!;
    final currentIndex = doc.getLineIndexAt(widget.position);
    final activeLine = doc.getLineAt(widget.position);
    final nextLine = doc.getNextLine(widget.position);
    final screenHeight = MediaQuery.of(context).size.height;
    final baseFontSize = (screenHeight / 480) * 28;
    final fontSize = baseFontSize.clamp(18.0, 288.0);

    // Compute progress for active line
    double? activeProgress;
    final adj = widget.position + (doc.metadata.offset);
    final hasTiming =
        activeLine?.duration != null ||
        (activeLine?.words.any((w) => w.duration > Duration.zero) ?? false);
    final hasWords = activeLine?.words.isNotEmpty ?? false;
    if ((hasTiming || (widget.enableProgress && hasWords)) &&
        activeLine != null) {
      final total =
          activeLine.duration ??
          (nextLine != null
              ? nextLine.start - activeLine.start
              : const Duration(seconds: 5));
      if (total > Duration.zero) {
        activeProgress =
            ((adj - activeLine.start).inMicroseconds / total.inMicroseconds)
                .clamp(0.0, 1.0);
      }
    }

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
        shaderCallback: (Rect bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.0, 0.15, 0.85, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: ListView.builder(
          controller: _scrollController,
          itemCount: doc.lines.length,
          itemExtent: widget.lineHeight,
          padding: EdgeInsets.symmetric(
            vertical: widget.linesAbove * widget.lineHeight,
          ),
          itemBuilder: (context, index) {
            final line = doc.lines[index];
            final isCurrent = index == currentIndex;
            final distance = (index - currentIndex).abs();
            final opacity = isCurrent
                ? 1.0
                : (1.0 - (distance * 0.15)).clamp(0.3, 0.7);

            final doneColor = line.getActiveColor(doc) ?? Colors.cyan;
            final pendingCol =
                line.getPendingColor(doc) ??
                Colors.white.withValues(alpha: opacity);

            final lyricWidget = LyricLineWidget(
              text: line.text,
              line: line,
              lyrics: doc,
              progress: isCurrent ? activeProgress : null,
              position: isCurrent ? adj : null,
              doneColor: doneColor,
              pendingCol: pendingCol,
              fontSize: fontSize,
              maxWidth: double.infinity,
              simulateProgress: widget.enableProgress,
            );

            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: isCurrent
                  ? lyricWidget
                  : Opacity(opacity: opacity, child: lyricWidget),
            );
          },
        ),
      ),
    );
  }
}
