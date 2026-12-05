import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../i18n/translations.g.dart';

/// Owns the Android foreground-service lifetime for a cast session.
///
/// Casting pauses the local player, and `audio_service` (correctly) drops its
/// own foreground state on pause. This service is the separate owner that
/// keeps the process, Rust HLS producer, HTTP server and DLNA poller alive
/// while beadline is backgrounded or the screen is off.
///
/// Deliberately fire-and-forget from the call site: a foreground-service
/// start refusal must not fail the cast itself. The cast can still work while
/// the app is in the foreground, and the refusal is logged for diagnosis.
class CastForegroundService {
  static const _channel = MethodChannel('beadline/cast_foreground');

  /// Start (or refresh) the foreground service for [deviceName].
  ///
  /// Android's `startForegroundService` requires the app to be in the
  /// foreground; the cast start and device picker are both user actions, so
  /// this is called from a foreground context. Subsequent calls while the
  /// service is already running only refresh the notification text.
  ///
  /// The notification's text is built here, from the app's own translations:
  /// Android string resources would be a second copy of every language, and
  /// the notification must follow the language the user actually selected at
  /// runtime. The channel name is refreshed on each start for the same reason
  /// (the platform keeps the channel, but accepts a new name/description).
  Future<void> start(String deviceName) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'deviceName': deviceName,
        'title': '${t.cast.notificationTitle} · $deviceName',
        'text': t.cast.notificationText,
        'channelName': t.cast.notificationChannel,
        'channelDescription': t.cast.notificationChannelDescription,
      });
    } catch (e) {
      debugPrint('[CastForeground] start failed: $e');
    }
  }

  /// Stop the service when the cast session ends.
  Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (e) {
      debugPrint('[CastForeground] stop failed: $e');
    }
  }
}
