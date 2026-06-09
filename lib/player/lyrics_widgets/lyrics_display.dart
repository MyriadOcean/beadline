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
    final effectiveMode = ktvMode ? LyricsDisplayMode.screen : mode;
    switch (effectiveMode) {
      case LyricsDisplayMode.off:
        return const SizedBox.shrink();
      case LyricsDisplayMode.screen:
        return ScreenLyricsWidget(lyrics: lyrics, position: position, enableProgress: enableProgress);
      case LyricsDisplayMode.rolling:
        return RollingLyricsWidget(lyrics: lyrics, position: position, enableProgress: enableProgress);
      case LyricsDisplayMode.floating:
        return const SizedBox.shrink(); // handled separately by FloatingLyricsWindow
    }
  }
}
