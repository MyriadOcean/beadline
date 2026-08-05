import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import '../app/providers.dart';
import 'room_view_model.dart';

/// Mixin for room settings management.
/// Updates settings via RoomSettings.copyWith + updateRoomSettings.
mixin RoomSettingsMixin on Notifier<RoomState> {
  RoomSettings get effectiveSettings;
  bool get isHosting;

  Future<void> updateRoomSettings(RoomSettings settings);

  LyricsMode get lyricsMode => effectiveSettings.lyricsMode;
  DisplayMode get displayMode => effectiveSettings.displayMode;
  bool get enableLyricsProgress => effectiveSettings.enableLyricsProgress;

  Future<void> setLyricsMode(LyricsMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(lyricsMode: mode));
  }

  Future<void> setDisplayMode(DisplayMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(displayMode: mode));
  }

  Future<void> setEnableLyricsProgress(bool value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(enableLyricsProgress: value),
    );
  }

  Future<void> setCountdownDotSize(double value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownDotSize: value),
    );
  }

  Future<void> setCountdownThreshold(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownThreshold: value),
    );
  }

  Future<void> setCountdownDisplaySeconds(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownDisplaySeconds: value),
    );
  }

  Future<void> setNextLyricPreviewThreshold(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(nextLyricPreviewThreshold: value),
    );
  }

  Future<void> setLyricFadeDelay(int value) async {
    await updateRoomSettings(effectiveSettings.copyWith(lyricFadeDelay: value));
  }

  Future<void> setSkipIntro(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipIntro: value));
  }

  Future<void> setSkipBridge(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipBridge: value));
  }

  Future<void> setSkipOutro(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipOutro: value));
  }

  Future<void> setBreakKeepBeginning(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(breakKeepBeginning: value),
    );
  }

  Future<void> setBreakKeepEnd(int value) async {
    await updateRoomSettings(effectiveSettings.copyWith(breakKeepEnd: value));
  }
}
