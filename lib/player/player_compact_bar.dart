import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../models/sharing_protocol.dart';
import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import '../sharing/room_view_model.dart';
import '../sharing/sharing_layer.dart';
import '../settings/settings_view_model.dart';
import '../tags/tag_view_model.dart';
import 'playback_mode.dart';
import 'player_seek_bar.dart';
import 'player_song_info.dart';
import 'player_source_selector.dart';
import 'player_view_model.dart';

class PlayerCompactBar extends ConsumerWidget {
  const PlayerCompactBar({super.key, this.onSongInfoTap});

  final VoidCallback? onSongInfoTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerViewModelProvider);
    final isPlaying = playerState.currentState.isPlaying;
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    final canSkip = activeRoomState.myPermissions.canSkip;
    final canControl = activeRoomState.myPermissions.canControlPlayback;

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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PlayerSeekBar(isCompact: true),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.skip_previous),
                onPressed: isGuest || canSkip
                    ? () => sendAction(PlaybackActionType.previous)
                    : null,
                iconSize: 28,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              IconButton(
                icon: Icon(
                  isPlaying
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_filled,
                ),
                onPressed: isGuest || canControl
                    ? () => sendAction(
                        isPlaying
                            ? PlaybackActionType.pause
                            : PlaybackActionType.play,
                      )
                    : null,
                iconSize: 48,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
              ),
              IconButton(
                icon: const Icon(Icons.skip_next),
                onPressed: isGuest || canSkip
                    ? () => sendAction(PlaybackActionType.next)
                    : null,
                iconSize: 28,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PlayerSongInfo(
                  variant: SongInfoVariant.mobile,
                  onTap: onSongInfoTap,
                ),
              ),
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
                    value: 'display',
                    child: ListTile(
                      leading: const Icon(Icons.tv),
                      title: Text(context.t.player.display),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'audio',
                    child: ListTile(
                      leading: const Icon(Icons.music_note),
                      title: Text(context.t.player.audio),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'playback',
                    child: ListTile(
                      leading: const Icon(Icons.repeat),
                      title: Text(context.t.player.playback),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'lyrics',
                    child: ListTile(
                      leading: const Icon(Icons.lyrics),
                      title: Text(context.t.player.lyrics),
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
    final settingsVM = ref.read(settingsViewModelProvider.notifier);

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
      case 'display':
        _showDisplayModeMenu(context, ref, settingsVM);
        break;
      case 'audio':
        _showAudioModeMenu(context, ref);
        break;
      case 'playback':
        _showPlaybackModeMenu(context, ref);
        break;
      case 'lyrics':
        _showLyricsModeMenu(context, ref, settingsVM);
        break;
    }
  }

  void _showDisplayModeMenu(
    BuildContext context,
    WidgetRef ref,
    SettingsNotifier settingsVM,
  ) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final vm = ref.read(playerViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    showDialog<bool?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.displayMode.label),
        children: DisplayMode.values.where((m) => m != DisplayMode.hidden).map((
          mode,
        ) {
          return RadioListTile<DisplayMode>(
            title: Text(_getDisplayModeLabel(context, mode)),
            value: mode,
            groupValue: settingsVM.displayMode,
            onChanged: (value) async {
              if (value != null) {
                await settingsVM.setDisplayMode(value);
                if (isGuest) {
                  final updated = roomVM.effectiveSettings.copyWith(
                    displayMode: value,
                  );
                  _sendSettingsToHost(ref, updated);
                }
                Navigator.pop(context);
              }
            },
          );
        }).toList(),
      ),
    );
  }

  void _showAudioModeMenu(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    showDialog<bool?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.audioMode.label),
        children: [
          ListTile(
            title: Text(context.t.player.audioMode.original),
            onTap: () async {
              vm.switchToOriginal();
              final updated = roomVM.effectiveSettings.copyWith(
                audioMode: 'original',
              );
              if (isGuest) {
                _sendSettingsToHost(ref, updated);
              } else {
                await roomVM.updateRoomSettings(updated);
              }
              Navigator.pop(context);
            },
          ),
          ListTile(
            title: Text(context.t.player.audioMode.accompaniment),
            onTap: () async {
              vm.switchToAccompaniment();
              final updated = roomVM.effectiveSettings.copyWith(
                audioMode: 'accompaniment',
              );
              if (isGuest) {
                _sendSettingsToHost(ref, updated);
              } else {
                await roomVM.updateRoomSettings(updated);
              }
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  void _showPlaybackModeMenu(BuildContext context, WidgetRef ref) {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    showDialog<bool?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.playbackMode.label),
        children: PlaybackMode.values.map((mode) {
          return RadioListTile<PlaybackMode>(
            title: Text(_getPlaybackModeLabel(context, mode)),
            value: mode,
            groupValue: PlaybackMode.values
                .asNameMap()[roomVM.effectiveSettings.playbackMode],
            onChanged: (value) async {
              if (value != null) {
                tagVM.setPlaybackMode(value);
                final updated = roomVM.effectiveSettings.copyWith(
                  playbackMode: value.name,
                );
                if (isGuest) {
                  _sendSettingsToHost(ref, updated);
                } else {
                  await roomVM.updateRoomSettings(updated);
                }
                Navigator.pop(context);
              }
            },
          );
        }).toList(),
      ),
    );
  }

  void _showLyricsModeMenu(
    BuildContext context,
    WidgetRef ref,
    SettingsNotifier settingsVM,
  ) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    showDialog<bool?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.lyricsMode.label),
        children: LyricsMode.values.map((mode) {
          return RadioListTile<LyricsMode>(
            title: Text(_getLyricsModeLabel(context, mode)),
            value: mode,
            groupValue: settingsVM.lyricsMode,
            onChanged: (value) async {
              if (value != null) {
                await settingsVM.setLyricsMode(value);
                if (isGuest) {
                  final updated = roomVM.effectiveSettings.copyWith(
                    lyricsMode: value,
                  );
                  _sendSettingsToHost(ref, updated);
                }
                Navigator.pop(context);
              }
            },
          );
        }).toList(),
      ),
    );
  }

  void _sendSettingsToHost(WidgetRef ref, RoomSettings settings) {
    try {
      final client = ref.read(sharingClientProvider);
      client.send(SettingsChange(settingsJson: settings.toJson()));
    } catch (_) {}
  }

  String _getDisplayModeLabel(BuildContext context, DisplayMode mode) {
    switch (mode) {
      case DisplayMode.enabled:
        return context.t.player.displayMode.enabled;
      case DisplayMode.imageOnly:
        return context.t.player.displayMode.imageOnly;
      case DisplayMode.disabled:
        return context.t.player.displayMode.disabled;
      case DisplayMode.hidden:
        return context.t.player.displayMode.hidden;
    }
  }

  String _getPlaybackModeLabel(BuildContext context, PlaybackMode mode) {
    switch (mode) {
      case PlaybackMode.sequential:
        return context.t.player.playbackMode.sequential;
      case PlaybackMode.repeatOne:
        return context.t.player.playbackMode.repeatOne;
      case PlaybackMode.repeatAll:
        return context.t.player.playbackMode.repeatAll;
      case PlaybackMode.random:
        return context.t.player.playbackMode.random;
    }
  }

  String _getLyricsModeLabel(BuildContext context, LyricsMode mode) {
    switch (mode) {
      case LyricsMode.off:
        return context.t.player.lyricsMode.off;
      case LyricsMode.screen:
        return context.t.player.lyricsMode.screen;
      case LyricsMode.floating:
        return context.t.player.lyricsMode.floating;
      case LyricsMode.rolling:
        return context.t.player.lyricsMode.rolling;
    }
  }
}
