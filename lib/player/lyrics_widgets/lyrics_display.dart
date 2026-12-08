import 'package:flutter/material.dart';

import '../../models/lyrics_extensions.dart';
import 'rolling_lyrics_widget.dart';
import 'screen_lyrics_widget.dart';

/// Lyrics display mode enum.
enum LyricsDisplayMode { off, screen, floating, rolling }

/// Switches between lyrics display modes (screen, rolling, off, floating).
class LyricsDisplay extends StatelessWidget {
  const LyricsDisplay({
    super.key,
    required this.lyrics,
    required this.position,
    required this.mode,
    this.enableProgress = false,
    this.countdownDotSize = 20,
    this.countdownThreshold = 10,
    this.countdownDisplaySeconds = 5,
  });

  final LyricsDocument? lyrics;
  final Duration position;
  final LyricsDisplayMode mode;
  final bool enableProgress;
  final double countdownDotSize;
  final int countdownThreshold;
  final int countdownDisplaySeconds;

  @override
  Widget build(BuildContext context) {
    switch (mode) {
      case LyricsDisplayMode.off:
        return const SizedBox.shrink();
      case LyricsDisplayMode.screen:
        return ScreenLyricsWidget(
          lyrics: lyrics,
          position: position,
          enableProgress: enableProgress,
          countdownDotSize: countdownDotSize,
          countdownThreshold: countdownThreshold,
          countdownDisplaySeconds: countdownDisplaySeconds,
        );
      case LyricsDisplayMode.rolling:
        return RollingLyricsWidget(
          lyrics: lyrics,
          position: position,
          enableProgress: enableProgress,
        );
      case LyricsDisplayMode.floating:
        return const SizedBox.shrink(); // handled separately by FloatingLyricsWindow
    }
  }
}
