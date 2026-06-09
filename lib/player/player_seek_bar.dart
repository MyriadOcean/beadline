import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sharing/room_view_model.dart';
import 'player_view_model.dart';

class PlayerSeekBar extends ConsumerStatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.isCompact,
  });

  final bool isCompact;

  @override
  ConsumerState<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends ConsumerState<PlayerSeekBar> {
  double? _dragValue;

  double _progress(PlayerNotifier vm) {
    final d = vm.duration;
    final p = vm.position;
    return d.inMilliseconds > 0
        ? (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Duration _positionFromValue(PlayerNotifier vm, double value) {
    return Duration(
      milliseconds: (value * vm.duration.inMilliseconds).round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerViewModelProvider);
    final vm = ref.read(playerViewModelProvider.notifier);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    final position = state.currentState.position;
    final duration = state.currentState.duration;
    final displayValue = _dragValue ?? _progress(vm);
    final canSeek = roomNotifier.canSeek;
    final trackHeight = widget.isCompact ? 3.0 : 4.0;
    final thumbRadius = widget.isCompact ? 5.0 : 6.0;

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: trackHeight,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
      ),
      child: Slider(
        value: displayValue.clamp(0.0, 1.0),
        activeColor: canSeek ? null : Theme.of(context).disabledColor,
        onChanged: canSeek
            ? (value) {
                setState(() => _dragValue = value);
              }
            : null,
        onChangeEnd: canSeek
            ? (value) {
                setState(() => _dragValue = null);
                vm.seekTo(_positionFromValue(vm, value));
              }
            : null,
      ),
    );

    if (widget.isCompact) {
      final displayPosition =
          _dragValue != null ? _positionFromValue(vm, _dragValue!) : position;
      return Row(
        children: [
          Text(_fmt(displayPosition),
              style: Theme.of(context).textTheme.bodySmall),
          Expanded(child: slider),
          Text(_fmt(duration), style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }

    final displayPosition =
        _dragValue != null ? _positionFromValue(vm, _dragValue!) : position;
    return Column(
      children: [
        slider,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_fmt(displayPosition)),
              Text(_fmt(duration)),
            ],
          ),
        ),
      ],
    );
  }
}
