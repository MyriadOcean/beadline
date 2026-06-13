import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../room/room_provider.dart';
import 'player_view_model.dart';

class PlayerControls extends ConsumerWidget {
  const PlayerControls({
    super.key,
    this.isHorizontal = false,
  });

  final bool isHorizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerViewModelProvider);
    final isPlaying = state.currentState.isPlaying;
    final isLoading = state.isLoading;
    final room = ref.watch(roomProvider);
    final canControl = room.canControlPlayback;
    final canSkip = room.canSkip;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.skip_previous),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: canSkip
              ? () => room.skipPrevious()
              : null,
          tooltip:
              canSkip ? context.t.common.back : context.t.room.skipDisabled,
        ),
        SizedBox(width: isHorizontal ? 8 : 16),
        IconButton.filled(
          icon: isLoading
              ? SizedBox(
                  width: isHorizontal ? 20 : 24,
                  height: isHorizontal ? 20 : 24,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(isPlaying ? Icons.pause : Icons.play_arrow),
          iconSize: isHorizontal ? 36 : 48,
          onPressed: isLoading || !canControl
              ? null
              : () => room.togglePlayPause(),
          tooltip: canControl
              ? (isPlaying ? context.t.player.pause : context.t.player.play)
              : context.t.room.playbackDisabled,
        ),
        SizedBox(width: isHorizontal ? 8 : 16),
        IconButton(
          icon: const Icon(Icons.skip_next),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: canSkip
              ? () => room.skipNext()
              : null,
          tooltip:
              canSkip ? context.t.player.next : context.t.room.skipDisabled,
        ),
      ],
    );
  }
}
