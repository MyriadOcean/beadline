import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/sharing_protocol.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import 'cast_view_model.dart';
import 'player_view_model.dart';

class PlayerControls extends ConsumerWidget {
  const PlayerControls({super.key, this.isHorizontal = false});

  final bool isHorizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerViewModelProvider);
    final isPlaying = state.currentState.isPlaying;
    final isLoading = state.isLoading;
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final canControl = roomVM.canControlPlayback;
    final canSkip = roomVM.canSkip;

    // During an active cast session the TV is the playback surface: the
    // controls drive the receiver (skip is unavailable — no queue support).
    final cast = ref.watch(castViewModelProvider);
    final castActive = cast.isActive;
    final castBusy =
        castActive &&
        (cast.phase == CastPhase.connecting ||
            cast.phase == CastPhase.connected ||
            cast.phase == CastPhase.loading);
    final castIsPlaying =
        castActive &&
        (cast.phase == CastPhase.playing ||
            cast.snapshot?.playerState == CastPlayerState.playing);

    Future<void> sendAction(PlaybackActionType action) async {
      await roomVM.sendPlaybackAction(action);
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!castActive && canSkip) ...[
          IconButton(
            icon: const Icon(Icons.skip_previous),
            iconSize: isHorizontal ? 28 : 32,
            // Guests without the skip grant don't see a dead button.
            onPressed: () => sendAction(PlaybackActionType.previous),
            tooltip: context.t.common.back,
          ),
          SizedBox(width: isHorizontal ? 8 : 16),
        ],
        if (castActive)
          IconButton.filled(
            icon: isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    castIsPlaying ? Icons.pause : Icons.play_arrow,
                  ),
            iconSize: isHorizontal ? 36 : 48,
            onPressed: castBusy
                ? null
                : () => castIsPlaying
                      ? ref.read(castViewModelProvider.notifier).pause()
                      : ref.read(castViewModelProvider.notifier).play(),
            tooltip: castIsPlaying
                ? context.t.player.pause
                : context.t.player.play,
          )
        else if (canControl)
          IconButton.filled(
            icon: isLoading
                ? SizedBox(
                    width: isHorizontal ? 20 : 24,
                    height: isHorizontal ? 20 : 24,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(isPlaying ? Icons.pause : Icons.play_arrow),
            iconSize: isHorizontal ? 36 : 48,
            onPressed: isLoading
                ? null
                : () => sendAction(
                    isPlaying
                        ? PlaybackActionType.pause
                        : PlaybackActionType.play,
                  ),
            tooltip: isPlaying
                ? context.t.player.pause
                : context.t.player.play,
          ),
        if (!castActive && canSkip) ...[
          SizedBox(width: isHorizontal ? 8 : 16),
          IconButton(
            icon: const Icon(Icons.skip_next),
            iconSize: isHorizontal ? 28 : 32,
            onPressed: () => sendAction(PlaybackActionType.next),
            tooltip: context.t.player.next,
          ),
        ],
      ],
    );
  }
}
