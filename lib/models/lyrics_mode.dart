
part 'lyrics_mode.g.dart';

/// Lyrics display mode
enum LyricsMode {
  /// No lyrics displayed
  off,

  /// Lyrics displayed on main screen
  screen,

  /// Lyrics displayed in floating window
  floating,

  /// Lyrics displayed in rolling style
  rolling;

  /// Convert to JSON
  String toJson() => name;

  /// Create from JSON
  static LyricsMode fromJson(String json) {
    return LyricsMode.values.firstWhere(
      (mode) => mode.name == json,
      orElse: () => LyricsMode.off,
    );
  }
}

const lyricsModeEnumMap = _$LyricsModeEnumMap;
