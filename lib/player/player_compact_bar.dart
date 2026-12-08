import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import '../models/sharing_protocol.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import 'cast_button.dart';
import 'cast_view_model.dart';
import 'player_seek_bar.dart';
import 'player_settings_sheet.dart';
import 'player_song_info.dart';
import 'player_source_selector.dart';
import 'export_video_page.dart';
import 'player_view_model.dart';

class PlayerCompactBar extends ConsumerWidget {
  const PlayerCompactBar({super.key, this.onSongInfoTap});

  final VoidCallback? onSongInfoTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerViewModelProvider);
    final isPlaying = playerState.currentState.isPlaying;
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final canSkip = roomVM.canSkip;
    final canControl = roomVM.canControlPlayback;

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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PlayerSeekBar(isCompact: true),
          const SizedBox(height: 4),
          Row(
            children: [
              if (!castActive && canSkip)
                IconButton(
                  icon: const Icon(Icons.skip_previous),
                  onPressed: () => sendAction(PlaybackActionType.previous),
                  iconSize: 28,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                ),
              if (castActive)
                IconButton(
                  icon: Icon(
                    castIsPlaying
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_filled,
                  ),
                  onPressed: castBusy
                      ? null
                      : () => castIsPlaying
                            ? ref
                                  .read(castViewModelProvider.notifier)
                                  .pause()
                            : ref
                                  .read(castViewModelProvider.notifier)
                                  .play(),
                  iconSize: 48,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 56,
                    minHeight: 56,
                  ),
                )
              else if (canControl)
                IconButton(
                  icon: Icon(
                    isPlaying
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_filled,
                  ),
                  onPressed: () => sendAction(
                    isPlaying
                        ? PlaybackActionType.pause
                        : PlaybackActionType.play,
                  ),
                  iconSize: 48,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 56,
                    minHeight: 56,
                  ),
                ),
              if (!castActive && canSkip)
                IconButton(
                  icon: const Icon(Icons.skip_next),
                  onPressed: () => sendAction(PlaybackActionType.next),
                  iconSize: 28,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                ),
              const SizedBox(width: 8),
              Expanded(
                child: PlayerSongInfo(
                  variant: SongInfoVariant.mobile,
                  onTap: onSongInfoTap,
                ),
              ),
              const CastButton(compact: true),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                iconSize: 20,
                padding: EdgeInsets.zero,
                onSelected: (value) =>
                    _handleMobileMenuAction(context, ref, value),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'source',
                    child: ListTile(
                      leading: const Icon(Icons.source),
                      title: Text(context.t.player.source),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'settings',
                    child: ListTile(
                      leading: const Icon(Icons.tune),
                      title: Text(context.t.player.playerSettings),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'export',
                    child: ListTile(
                      leading: const Icon(Icons.movie_creation_outlined),
                      title: Text(context.t.export.title),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _handleMobileMenuAction(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;

    switch (action) {
      case 'source':
        if (songUnit != null) {
          showDialog<bool?>(
            context: context,
            builder: (dialogContext) =>
                SourceSelectionDialog(songUnit: songUnit, playerNotifier: vm),
          );
        }
        break;
      case 'settings':
        showPlayerSettingsSheet(context, ref);
        break;
      case 'export':
        context.push(ExportVideoPage.route);
        break;
    }
  }
}
