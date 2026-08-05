import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../models/sharing_protocol.dart';
import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../sharing/room_view_model.dart';
import '../sharing/sharing_layer.dart';
import '../tags/tag_view_model.dart';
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
    final isGuest = roomVM.isGuest;
    final canControl =
        isGuest || activeRoomState.myPermissions.canControlPlayback;
    final canSkip = isGuest || activeRoomState.myPermissions.canSkip;

    Future<void> sendAction(PlaybackActionType action) async {
      if (isGuest) {
        final client = ref.read(sharingClientProvider);
        client.send(PlaybackAction(action: action));
      } else {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        switch (action) {
          case PlaybackActionType.play:
          case PlaybackActionType.pause:
            if (playerVM.isPlaying) {
              playerVM.pause();
            } else {
              playerVM.resume();
            }
          case PlaybackActionType.next:
            final tagVM = ref.read(tagViewModelProvider.notifier);
            await tagVM.next();
            final nextSong = tagVM.currentSongUnit;
            if (nextSong != null) await playerVM.play(nextSong);
          case PlaybackActionType.previous:
            final tagVM = ref.read(tagViewModelProvider.notifier);
            await tagVM.previous();
            final prevSong = tagVM.currentSongUnit;
            if (prevSong != null) await playerVM.play(prevSong);
          default:
            break;
        }
      }
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.skip_previous),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: canSkip
              ? () => sendAction(PlaybackActionType.previous)
              : null,
          tooltip: canSkip
              ? context.t.common.back
              : context.t.room.skipDisabled,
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
              : () => sendAction(
                  isPlaying
                      ? PlaybackActionType.pause
                      : PlaybackActionType.play,
                ),
          tooltip: canControl
              ? (isPlaying ? context.t.player.pause : context.t.player.play)
              : context.t.room.playbackDisabled,
        ),
        SizedBox(width: isHorizontal ? 8 : 16),
        IconButton(
          icon: const Icon(Icons.skip_next),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: canSkip ? () => sendAction(PlaybackActionType.next) : null,
          tooltip: canSkip
              ? context.t.player.next
              : context.t.room.skipDisabled,
        ),
      ],
    );
  }
}
