import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../src/rust/api/cast_api.dart';

/// Owns the cast-discovery lifetime for one picker presentation.
///
/// The Android Wi-Fi multicast lock and the Rust SSDP/mDNS listeners exist
/// only while the cast device sheet is open. [acquire] must run before the
/// first browse; [end] stops the Rust listeners and then releases the lock.
/// Rust keeps its device cache, so reopening the picker is still instant while
/// a fresh scan refreshes it in the background.
class CastDiscoverySession {
  static const _channel = MethodChannel('beadline/cast_discovery');

  /// Acquire the Android multicast lock before discovery starts.
  ///
  /// No-op outside Android; the other platforms either do not need the lock
  /// or do not have a plugin channel for it.
  static Future<void> acquire() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('acquire');
    } catch (e) {
      debugPrint('[CastDiscovery] acquire failed: $e');
    }
  }

  /// Stop the Rust discovery listeners, then release the multicast lock.
  ///
  /// Idempotent: the sheet can be dismissed before [acquire] returns, and the
  /// stale open path calls this again when it notices it is unmounted.
  static Future<void> end() async {
    try {
      await castStopDiscovery();
    } catch (e) {
      debugPrint('[CastDiscovery] stop failed: $e');
    }
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('release');
    } catch (e) {
      debugPrint('[CastDiscovery] release failed: $e');
    }
  }
}
