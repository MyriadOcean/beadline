import 'package:json_annotation/json_annotation.dart';

/// Lyrics display mode
@JsonEnum()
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
