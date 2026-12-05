/// The lyric layer's bundled typeface.
///
/// Requirement 1 demands the cast picture be *identical* to the in-app
/// display, and that is only well defined if both sides draw with the same
/// typeface. Falling through to the platform default silently breaks it: the
/// phone shows Noto Sans CJK, the Rust renderer picks whatever `fc-match`
/// answers with, and the two differ by device and host independently.
///
/// So the lyric layer pins one bundled face. See `pubspec.yaml` (`fonts:`) —
/// declaring it there is also what makes it load under `flutter test`.
///
/// LXGW WenKai, SIL OFL 1.1 — `assets/fonts/LICENSE-LXGW-WenKai.txt`.
const String kBundledLyricFontFamily = 'LXGW WenKai';

/// Font families the lyric-font setting may offer.
///
/// The bundled face is always first: it is the only one both the Flutter
/// widgets and the Rust `LyricRenderer` can load byte-for-byte identically on
/// every platform, so it is the only choice that can satisfy requirement 1.
const List<String> kLyricFontFamilies = <String>[kBundledLyricFontFamily];

/// Bundled asset path for each offered family.
///
/// Adding a family here and to [kLyricFontFamilies] is what makes it
/// selectable — and what lets the Rust renderer be handed the very bytes the
/// widgets draw with, instead of probing the host for a font.
const Map<String, String> kLyricFontAssets = <String, String>{
  kBundledLyricFontFamily: 'assets/fonts/LXGWWenKai-Regular.ttf',
};

/// Bundled asset path for [family], or null when nothing is shipped for it.
String? lyricFontAssetFor(String family) =>
    kLyricFontAssets[resolveLyricFontFamily(family)];

/// Falls [family] back to the bundled face if it is not a known family.
///
/// Keeps an unrecognised value from silently reverting the display to the
/// platform font — which would reintroduce exactly the mismatch this pins.
String resolveLyricFontFamily(String? family) {
  if (family == null) return kBundledLyricFontFamily;
  final trimmed = family.trim();
  if (trimmed.isEmpty) return kBundledLyricFontFamily;
  return kLyricFontFamilies.contains(trimmed) ? trimmed : kBundledLyricFontFamily;
}
