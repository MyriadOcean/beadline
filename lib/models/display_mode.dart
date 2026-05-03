
part 'display_mode.g.dart';

/// Display mode for video/image sources
enum DisplayMode {
  /// Display video and image sources normally
  enabled,

  /// Only display image sources (convert video to image/placeholder)
  imageOnly,

  /// Disable all display sources (lyrics-only mode)
  disabled,

  /// Hide the display panel completely
  hidden;

  /// Convert to JSON
  String toJson() => name;

  /// Create from JSON
  static DisplayMode fromJson(String json) {
    return DisplayMode.values.firstWhere(
      (mode) => mode.name == json,
      orElse: () => DisplayMode.enabled,
    );
  }
}

const displayModeEnumMap = _$DisplayModeEnumMap;
