import 'package:flutter/material.dart';
import '../../models/lyric_font.dart';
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
    this.staticView = false,
    this.isForCapture = false,
    this.fontFamily = kBundledLyricFontFamily,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final int linesAbove;
  final int linesBelow;
  final double lineHeight;
  final bool enableProgress;

  /// Typeface for every glyph. Must match what the cast renderer draws or
  /// requirement 1 (identical display) fails on the typeface alone.
  final String fontFamily;

  /// Deterministic offscreen variant: renders the settled centered window
  /// (current line + `linesAbove`/`linesBelow` neighbors) as a plain column
  /// instead of an animated ListView, so a frame can be rasterized at any
  /// position without waiting for the scroll animation to reach its target.
  /// On-screen scrolling behavior is unchanged when this is false.
  final bool staticView;

  /// When true, omit the dark gradient backgrounds so the rendered PNG has a
  /// fully transparent backdrop — used by the off-screen lyric frame capture.
  final bool isForCapture;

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

  /// One row of the static (offscreen) variant — pixel-equivalent to the
  /// ListView's itemBuilder output, minus the AnimatedContainer (implicit
  /// animations cannot advance without a pumping scheduler, so a plain
  /// Container keeps rasterized frames deterministic).
  Widget _buildStaticRow({
    required int index,
    required LyricsDocument doc,
    required int currentIndex,
    required double? activeProgress,
    required double fontSize,
  }) {
    if (index < 0 || index >= doc.lines.length) {
      return SizedBox(height: widget.lineHeight);
    }
    final line = doc.lines[index];
    final isCurrent = index == currentIndex;
    final distance = (index - currentIndex).abs();
    final opacity = isCurrent
        ? 1.0
        : (1.0 - (distance * 0.15)).clamp(0.3, 0.7);

    final doneColor = line.getActiveColor(doc) ?? Colors.cyan;
    final pendingCol =
        line.getPendingColor(doc) ?? Colors.white.withValues(alpha: opacity);

    final lyricWidget = LyricLineWidget(
      text: line.text,
      line: line,
      lyrics: doc,
      progress: isCurrent ? activeProgress : null,
      position: isCurrent ? widget.position + doc.metadata.offset : null,
      doneColor: doneColor,
      pendingCol: pendingCol,
      fontSize: fontSize,
      maxWidth: double.infinity,
      simulateProgress: widget.enableProgress,
      forCapture: widget.isForCapture,
      fontFamily: widget.fontFamily,
    );

    return Container(
      height: widget.lineHeight,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: isCurrent
          ? lyricWidget
          : Opacity(opacity: opacity, child: lyricWidget),
    );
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

    // Compute progress for the active line — one rule, in `LyricLineTiming`,
    // shared with the screen and floating layouts and with the cast renderer.
    //
    // This used to accept a bare `line.duration` as "real timing", which made
    // rolling lines sweep even with progress simulation switched off, while
    // the screen layout (and the cast side) rendered them solid "done".
    final adj = widget.position + (doc.metadata.offset);
    final activeProgress = activeLine?.lineSweepAt(
      adj,
      nextLine,
      enableProgress: widget.enableProgress,
    );

    // Static (offscreen) variant: settled centered window as a plain column,
    // deterministic at every position — no controller, no animation, no
    // viewport attachment. Mirrors the ListView's visible content exactly:
    // `linesAbove` empty rows on top (the ListView's scroll padding), then
    // lines [currentIndex - linesAbove .. currentIndex + linesBelow], missing
    // indices replaced with empty rows so the layout extent never changes.
    if (widget.staticView) {
      final start = currentIndex >= 0 ? currentIndex - widget.linesAbove : -widget.linesAbove;
      final end = currentIndex >= 0 ? currentIndex + widget.linesBelow : widget.linesBelow;
      final column = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = start; i <= end; i++)
            _buildStaticRow(
              index: i,
              doc: doc,
              currentIndex: currentIndex,
              activeProgress: activeProgress,
              fontSize: fontSize,
            ),
        ],
      );
      // Capture mode: transparent background, no fade mask.
      if (widget.isForCapture) {
        return column;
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
          child: column,
        ),
      );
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
              fontFamily: widget.fontFamily,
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
