import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import 'cast_view_model.dart';
import 'player_view_model.dart';

class PlayerSeekBar extends ConsumerStatefulWidget {
  const PlayerSeekBar({super.key, required this.isCompact});

  final bool isCompact;

  @override
  ConsumerState<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends ConsumerState<PlayerSeekBar> {
  double? _dragValue;

  /// Cast-mode position interpolation: the receiver only pushes media status
  /// every ~1-2s, so between pushes we advance the thumb locally.
  DateTime? _lastCastUpdate;
  int _lastCastPositionMs = 0;
  String? _lastCastDeviceName;
  Timer? _ticker;

  /// A seek the user just requested. The TV takes a moment to restart its
  /// stream, so keep the thumb at the requested position instead of snapping
  /// back to the stale status push.
  int? _pendingCastSeekMs;
  DateTime? _pendingCastSeekAt;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// Whether the TV is actually playing. `phase` can still be `playing`
  /// while a fresh snapshot says `paused`, so the player state wins when it
  /// is present; otherwise a paused TV would keep the thumb moving.
  bool _isCastPlaying(CastUiState cast) {
    if (!cast.isActive) return false;
    final state = cast.snapshot?.playerState;
    if (state == CastPlayerState.playing) return true;
    if (state != null) return false;
    return cast.phase == CastPhase.playing;
  }

  /// Keep the cast thumb advancing smoothly while the TV is playing.
  void _scheduleCastTicker(bool active, bool playing) {
    final shouldTick = active && playing;
    if (shouldTick && _ticker == null) {
      _ticker = Timer.periodic(const Duration(milliseconds: 1000), (_) {
        // Rebuild so the interpolated cast position advances.
        if (mounted && _isCastPlaying(ref.read(castViewModelProvider))) {
          setState(() {});
        }
      });
    } else if (!shouldTick && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Duration _positionFromValue(PlayerNotifier vm, double value) {
    return Duration(milliseconds: (value * vm.duration.inMilliseconds).round());
  }

  /// Interpolated cast position: last pushed position + wall-clock elapsed
  /// while the TV reports playing.
  Duration _castPosition(CastUiState cast) {
    final snapshot = cast.snapshot;
    if (snapshot == null) return Duration.zero;
    final base = snapshot.positionMs.toInt();
    if (!_isCastPlaying(cast) || _lastCastUpdate == null) {
      return Duration(milliseconds: base);
    }
    final dt = DateTime.now().difference(_lastCastUpdate!);
    return Duration(milliseconds: base + dt.inMilliseconds);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerViewModelProvider);
    final vm = ref.read(playerViewModelProvider.notifier);
    final cast = ref.watch(castViewModelProvider);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);

    final castActive = cast.isActive;
    final snapshot = cast.snapshot;
    final castPlaying = _isCastPlaying(cast);

    // Remember when a cast position push arrived, for interpolation. A new
    // session/device starts with a new clock; carrying the previous session's
    // timestamp would interpolate from a position that is no longer valid.
    final pushedPosition = snapshot?.positionMs.toInt() ?? 0;
    if (!castActive) {
      _lastCastPositionMs = 0;
      _lastCastUpdate = null;
      _lastCastDeviceName = null;
      _pendingCastSeekMs = null;
      _pendingCastSeekAt = null;
    } else {
      final deviceName = snapshot?.deviceName;
      if (deviceName != _lastCastDeviceName) {
        _lastCastDeviceName = deviceName;
        _lastCastPositionMs = pushedPosition;
        _lastCastUpdate = DateTime.now();
      } else if (_lastCastUpdate == null ||
          pushedPosition != _lastCastPositionMs) {
        _lastCastPositionMs = pushedPosition;
        _lastCastUpdate = DateTime.now();
      }
      // A seek is complete once the receiver reports the requested position
      // (or after a few seconds, so a failed seek cannot pin the thumb).
      final pending = _pendingCastSeekMs;
      if (pending != null) {
        final arrived = (pushedPosition - pending).abs() <= 1500;
        final expired =
            _pendingCastSeekAt != null &&
            DateTime.now().difference(_pendingCastSeekAt!) >
                const Duration(seconds: 7);
        if (arrived || expired) {
          _pendingCastSeekMs = null;
          _pendingCastSeekAt = null;
          _lastCastPositionMs = pushedPosition;
          _lastCastUpdate = DateTime.now();
        }
      }
    }
    _scheduleCastTicker(castActive, castPlaying);

    // The receiver may report duration -1 for live or growing content,
    // so fall back to the local media duration while still driving
    // position/seek from the cast session.
    final castDurationMs = snapshot?.durationMs.toInt() ?? 0;
    final hasCastDuration = castActive && castDurationMs > 0;
    final effectiveDuration = hasCastDuration
        ? Duration(milliseconds: castDurationMs)
        : state.currentState.duration;

    final Duration position;
    final Duration duration;
    if (castActive) {
      final pending = _pendingCastSeekMs;
      final rawPosition = _dragValue != null
          ? _positionAtDrag(_dragValue!, effectiveDuration)
          : pending != null
          ? Duration(milliseconds: pending)
          : _castPosition(cast);
      position = rawPosition > effectiveDuration
          ? effectiveDuration
          : rawPosition;
      duration = effectiveDuration;
    } else {
      position = state.currentState.position;
      duration = effectiveDuration;
    }

    final displayValue =
        _dragValue ??
        (duration.inMilliseconds > 0
            ? (position.inMilliseconds / duration.inMilliseconds).clamp(
                0.0,
                1.0,
              )
            : 0.0);
    final trackHeight = widget.isCompact ? 3.0 : 4.0;
    final thumbRadius = widget.isCompact ? 5.0 : 6.0;

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: trackHeight,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
      ),
      child: Slider(
        value: displayValue.clamp(0.0, 1.0),
        activeColor: castActive
            ? Theme.of(context).colorScheme.primary
            : roomNotifier.canSeek
            ? null
            : Theme.of(context).disabledColor,
        onChanged: (castActive || roomNotifier.canSeek)
            ? (value) {
                setState(() {
                  _dragValue = value;
                  _pendingCastSeekMs = null;
                  _pendingCastSeekAt = null;
                });
              }
            : null,
        onChangeEnd: (castActive || roomNotifier.canSeek)
            ? (value) {
                if (castActive) {
                  final durMs = hasCastDuration
                      ? castDurationMs
                      : state.currentState.duration.inMilliseconds;
                  final posMs = (value * durMs).round();
                  setState(() {
                    _dragValue = null;
                    _pendingCastSeekMs = posMs;
                    _pendingCastSeekAt = DateTime.now();
                  });
                  unawaited(
                    ref.read(castViewModelProvider.notifier).seek(posMs),
                  );
                  return;
                }
                setState(() => _dragValue = null);
                final pos = _positionFromValue(vm, value);
                roomNotifier.seekTo(pos);
              }
            : null,
      ),
    );

    if (widget.isCompact) {
      final displayPosition = _dragValue != null
          ? _positionAtDrag(_dragValue!)
          : position;
      return Row(
        children: [
          Text(
            _fmt(displayPosition),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Expanded(child: slider),
          Text(_fmt(duration), style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }

    final displayPosition = _dragValue != null
        ? _positionAtDrag(_dragValue!)
        : position;
    return Column(
      children: [
        slider,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(_fmt(displayPosition)), Text(_fmt(duration))],
          ),
        ),
      ],
    );
  }

  /// Absolute position for a dragged slider value (cast or local timeline).
  /// [fallback] is the duration to use when the cast snapshot reports -1
  /// (growing HLS playlist).
  Duration _positionAtDrag(double value, [Duration? fallback]) {
    final cast = ref.read(castViewModelProvider);
    final vm = ref.read(playerViewModelProvider.notifier);
    final durMs =
        fallback?.inMilliseconds ??
        (cast.isActive && (cast.snapshot?.durationMs.toInt() ?? 0) > 0
            ? cast.snapshot!.durationMs.toInt()
            : vm.duration.inMilliseconds);
    return Duration(milliseconds: (value * durMs).round());
  }
}
