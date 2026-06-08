import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';

import '../models/display_mode.dart';
import '../models/lyrics_mode.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../services/platform_media_player.dart';
import '../services/player_engine.dart';
import '../viewmodels/player_view_model.dart';
import '../viewmodels/room_view_model.dart';
import '../viewmodels/settings_view_model.dart';
import '../viewmodels/tag_view_model.dart';
import 'home_page.dart';
import 'widgets/cached_thumbnail.dart';

/// Player control panel widget
/// Requirements: 12.2, 13.1
class PlayerControlPanel extends ConsumerWidget {
  const PlayerControlPanel({
    super.key,
    this.isHorizontal = false,
    this.onSongInfoTap,
  });
  final bool isHorizontal;
  /// Called when the user taps the song info area (title/artist/thumbnail).
  final VoidCallback? onSongInfoTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isHorizontal) {
      return _buildHorizontalLayout(context, ref);
    }
    return _buildVerticalLayout(context, ref);
  }

  /// Horizontal layout for bottom bar
  Widget _buildHorizontalLayout(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final isMobile = MediaQuery.of(context).size.width < 600;

    if (isMobile) {
      return _buildMobileLayout(context, ref);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(flex: 2, child: _TappableSongInfo(
            enabled: vm.currentSongUnit != null,
            onTap: onSongInfoTap,
            child: _buildCompactSongInfo(context, ref),
          )),
          Expanded(
            flex: 3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildMainControls(context, ref),
                _buildCompactProgressBar(context, ref),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _buildSourceSelectionButton(context, ref),
                _buildDisplayModeButton(context, ref),
                _buildAudioModeButton(context, ref),
                _buildPlaybackModeButton(context, ref),
                _buildLyricsModeButton(context, ref),
                _buildFullscreenButton(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Mobile-optimized layout
  Widget _buildMobileLayout(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final tagViewModel = ref.read(tagViewModelProvider.notifier);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCompactProgressBar(context, ref),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.skip_previous),
                onPressed: tagViewModel.hasPrevious
                    ? () async {
                        await tagViewModel.previous();
                        final songUnit = tagViewModel.currentSongUnit;
                        if (songUnit != null) {
                          await vm.play(songUnit);
                        }
                      }
                    : null,
                iconSize: 28,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              IconButton(
                icon: Icon(
                  vm.status == PlaybackStatus.playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_filled,
                ),
                onPressed: () => vm.togglePlayPause(
                  songUnit: tagViewModel.currentSongUnit,
                ),
                iconSize: 48,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
              ),
              IconButton(
                icon: const Icon(Icons.skip_next),
                onPressed: tagViewModel.hasNext
                    ? () async {
                        await tagViewModel.next();
                        final songUnit = tagViewModel.currentSongUnit;
                        if (songUnit != null) {
                          await vm.play(songUnit);
                        }
                      }
                    : null,
                iconSize: 28,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              const SizedBox(width: 8),
              Expanded(child: _TappableSongInfo(
                enabled: vm.currentSongUnit != null,
                onTap: onSongInfoTap,
                child: _buildMobileSongInfo(context, ref),
              )),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                iconSize: 20,
                padding: EdgeInsets.zero,
                onSelected: (value) => _handleMobileMenuAction(context, ref, value),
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

  Widget _buildMobileSongInfo(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;
    final theme = Theme.of(context);

    if (songUnit == null) {
      return Text(
        context.t.library.noSong,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          songUnit.metadata.title,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          songUnit.metadata.artistDisplay,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _handleMobileMenuAction(BuildContext context, WidgetRef ref, String action) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;
    final settingsVM = ref.read(settingsViewModelProvider.notifier);

    switch (action) {
      case 'source':
        if (songUnit != null) {
          _showSourceSelectionDialog(context, vm, songUnit);
        }
        break;
      case 'display':
        _showDisplayModeMenu(context, settingsVM);
        break;
      case 'audio':
        _showAudioModeMenu(context, ref);
        break;
      case 'playback':
        _showPlaybackModeMenu(context, ref);
        break;
      case 'lyrics':
        _showLyricsModeMenu(context, settingsVM);
        break;
    }
  }

  void _showDisplayModeMenu(
    BuildContext context,
    SettingsNotifier settingsVM,
  ) {
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.displayMode.label),
        children: DisplayMode.values.map((mode) {
          return RadioListTile<DisplayMode>(
            title: Text(_getDisplayModeLabel(context, mode)),
            value: mode,
            groupValue: settingsVM.displayMode,
            onChanged: (value) {
              if (value != null) {
                settingsVM.setDisplayMode(value);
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
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.audioMode.label),
        children: [
          ListTile(
            title: Text(context.t.player.audioMode.original),
            onTap: () {
              vm.switchToOriginal();
              Navigator.pop(context);
            },
          ),
          ListTile(
            title: Text(context.t.player.audioMode.accompaniment),
            onTap: () {
              vm.switchToAccompaniment();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  void _showPlaybackModeMenu(BuildContext context, WidgetRef ref) {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.playbackMode.label),
        children: PlaybackMode.values.map((mode) {
          return RadioListTile<PlaybackMode>(
            title: Text(_getPlaybackModeLabel(context, mode)),
            value: mode,
            groupValue: tagVM.playbackMode,
            onChanged: (value) {
              if (value != null) {
                tagVM.setPlaybackMode(value);
                Navigator.pop(context);
              }
            },
          );
        }).toList(),
      ),
    );
  }

  void _showLyricsModeMenu(BuildContext context, SettingsNotifier settingsVM) {
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t.player.lyricsMode.label),
        children: LyricsMode.values.map((mode) {
          if (settingsVM.ktvMode && mode == LyricsMode.floating) {
            return const SizedBox.shrink();
          }
          return RadioListTile<LyricsMode>(
            title: Text(_getLyricsModeLabel(context, mode)),
            value: mode,
            groupValue: settingsVM.lyricsMode,
            onChanged: (value) {
              if (value != null) {
                settingsVM.setLyricsMode(value);
                Navigator.pop(context);
              }
            },
          );
        }).toList(),
      ),
    );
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

  /// Vertical layout for side panel
  Widget _buildVerticalLayout(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildSongInfo(context, ref),
            const SizedBox(height: 16),
            _buildProgressBar(context, ref),
            const SizedBox(height: 16),
            _buildMainControls(context, ref),
            const SizedBox(height: 8),
            _buildSecondaryControls(context, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactSongInfo(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;
    final theme = Theme.of(context);
    final error = vm.error;
    final hasError = vm.status == PlaybackStatus.error;

    if (songUnit == null) {
      return Text(
        context.t.player.noSongPlaying,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Row(
      children: [
        CachedThumbnail(
          metadata: songUnit.metadata,
          width: 48,
          height: 48,
          borderRadius: BorderRadius.circular(4),
          placeholderIcon: hasError ? Icons.error_outline : Icons.music_note,
          placeholderColor: hasError
              ? theme.colorScheme.onErrorContainer
              : theme.colorScheme.onPrimaryContainer,
          placeholderBackgroundColor: hasError
              ? theme.colorScheme.errorContainer
              : theme.colorScheme.primaryContainer,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                songUnit.metadata.title,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (hasError && error != null)
                Text(
                  error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else
                Text(
                  songUnit.metadata.artistDisplay,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSongInfo(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;
    final theme = Theme.of(context);

    if (songUnit == null) {
      return Text(
        context.t.player.noSongPlaying,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Column(
      children: [
        Text(
          songUnit.metadata.title,
          style: theme.textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          songUnit.metadata.artistDisplay,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildCompactProgressBar(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    return _SeekSlider(
      notifier: vm,
      trackHeight: 3,
      thumbRadius: 5,
      compact: true,
      canSeek: roomNotifier.canSeek,
    );
  }

  Widget _buildProgressBar(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    return _SeekSlider(
      notifier: vm,
      trackHeight: 4,
      thumbRadius: 6,
      compact: false,
      canSeek: roomNotifier.canSeek,
    );
  }

  Widget _buildMainControls(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final isPlaying = vm.isPlaying;
    final isLoading = vm.isLoading;
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final roomNotifier = ref.read(roomViewModelProvider.notifier);
    final canControl = roomNotifier.canControlPlayback;
    final canSkip = roomNotifier.canSkip;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.skip_previous),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: (canSkip && tagViewModel.hasPrevious)
              ? () async {
                  await tagViewModel.previous();
                  final songUnit = tagViewModel.currentSongUnit;
                  if (songUnit != null) {
                    await vm.play(songUnit);
                  }
                }
              : null,
          tooltip: canSkip ? context.t.common.back : context.t.room.skipDisabled,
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
              : () => vm.togglePlayPause(
                  songUnit: tagViewModel.currentSongUnit,
                ),
          tooltip: canControl
              ? (isPlaying ? context.t.player.pause : context.t.player.play)
              : context.t.room.playbackDisabled,
        ),
        SizedBox(width: isHorizontal ? 8 : 16),
        IconButton(
          icon: const Icon(Icons.skip_next),
          iconSize: isHorizontal ? 28 : 32,
          onPressed: (canSkip && tagViewModel.hasNext)
              ? () async {
                  await tagViewModel.next();
                  final songUnit = tagViewModel.currentSongUnit;
                  if (songUnit != null) {
                    await vm.play(songUnit);
                  }
                }
              : null,
          tooltip: canSkip ? context.t.player.next : context.t.room.skipDisabled,
        ),
      ],
    );
  }

  Widget _buildSecondaryControls(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _buildSourceSelectionButton(context, ref),
        _buildDisplayModeButton(context, ref),
        _buildAudioModeButton(context, ref),
        _buildPlaybackModeButton(context, ref),
        _buildLyricsModeButton(context, ref),
        _buildFullscreenButton(context),
      ],
    );
  }

  Widget _buildSourceSelectionButton(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = vm.currentSongUnit;
    if (songUnit == null) {
      return const SizedBox.shrink();
    }

    final hasMultipleAudio = songUnit.sources.audioSources.length > 1;
    final hasMultipleAccompaniment =
        songUnit.sources.accompanimentSources.length > 1;
    final hasMultipleLyrics = songUnit.sources.hoverSources.length > 1;
    final hasMultipleDisplay = songUnit.sources.displaySources.length > 1;

    final hasMultipleSources =
        hasMultipleAudio ||
        hasMultipleAccompaniment ||
        hasMultipleLyrics ||
        hasMultipleDisplay;

    if (!hasMultipleSources) {
      return const SizedBox.shrink();
    }

    return IconButton(
      icon: const Icon(Icons.tune),
      onPressed: () => _showSourceSelectionDialog(context, vm, songUnit),
      tooltip: context.t.player.selectSources,
    );
  }

  Widget _buildDisplayModeButton(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final settingsNotifier = ref.read(settingsViewModelProvider.notifier);
    final currentMode = settingsNotifier.displayMode;

    return PopupMenuButton<DisplayMode>(
      icon: Icon(_getDisplayModeIcon(currentMode)),
      tooltip: '${context.t.player.displayMode.label}: ${_getDisplayModeName(context, currentMode)}',
      onSelected: (mode) {
        settingsNotifier.setDisplayMode(mode);
        vm.setDisplayMode(mode);
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: DisplayMode.enabled,
          child: ListTile(
            leading: const Icon(Icons.tv),
            title: Text(context.t.player.displayMode.enabled),
            trailing: currentMode == DisplayMode.enabled
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: DisplayMode.imageOnly,
          child: ListTile(
            leading: const Icon(Icons.image),
            title: Text(context.t.player.displayMode.imageOnly),
            trailing: currentMode == DisplayMode.imageOnly
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: DisplayMode.disabled,
          child: ListTile(
            leading: const Icon(Icons.lyrics),
            title: Text(context.t.player.displayMode.disabled),
            trailing: currentMode == DisplayMode.disabled
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: DisplayMode.hidden,
          child: ListTile(
            leading: const Icon(Icons.visibility_off),
            title: Text(context.t.player.displayMode.hidden),
            trailing: currentMode == DisplayMode.hidden
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
      ],
    );
  }

  IconData _getDisplayModeIcon(DisplayMode mode) {
    switch (mode) {
      case DisplayMode.enabled:
        return Icons.tv;
      case DisplayMode.imageOnly:
        return Icons.image;
      case DisplayMode.disabled:
        return Icons.lyrics;
      case DisplayMode.hidden:
        return Icons.visibility_off;
    }
  }

  String _getDisplayModeName(BuildContext context, DisplayMode mode) {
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

  void _showSourceSelectionDialog(BuildContext context, PlayerNotifier vm, dynamic songUnit) {
    showDialog(
      context: context,
      builder: (dialogContext) => _SourceSelectionDialog(
        songUnit: songUnit,
        playerNotifier: vm,
      ),
    );
  }

  Widget _buildAudioModeButton(BuildContext context, WidgetRef ref) {
    final vm = ref.read(playerViewModelProvider.notifier);
    final audioMode = vm.audioMode;
    final isOriginal = audioMode == AudioMode.original;

    if (isHorizontal) {
      return IconButton(
        icon: Icon(isOriginal ? Icons.music_note : Icons.mic),
        onPressed: vm.toggleAudioMode,
        tooltip: isOriginal ? context.t.player.audioMode.original : context.t.player.audioMode.accompaniment,
        color: isOriginal
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary,
      );
    }

    return TextButton.icon(
      icon: Icon(isOriginal ? Icons.music_note : Icons.mic),
      label: Text(isOriginal ? context.t.player.audioMode.original : context.t.player.audioMode.accompaniment),
      onPressed: vm.toggleAudioMode,
      style: TextButton.styleFrom(
        foregroundColor: isOriginal
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary,
      ),
    );
  }

  Widget _buildPlaybackModeButton(BuildContext context, WidgetRef ref) {
    final tagVM = ref.watch(tagViewModelProvider);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final currentMode = tagVM.playbackMode;

    return PopupMenuButton<PlaybackMode>(
      icon: Icon(_getPlaybackModeIcon(currentMode)),
      tooltip: '${context.t.player.playbackMode.label}: ${_getPlaybackModeName(context, currentMode)}',
      onSelected: tagNotifier.setPlaybackMode,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: PlaybackMode.sequential,
          child: ListTile(
            leading: const Icon(Icons.arrow_forward),
            title: Text(context.t.player.playbackMode.sequential),
            trailing: currentMode == PlaybackMode.sequential
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: PlaybackMode.repeatAll,
          enabled: !tagNotifier.removeAfterPlay,
          child: ListTile(
            leading: Icon(
              Icons.repeat,
              color: tagNotifier.removeAfterPlay ? Colors.grey : null,
            ),
            title: Text(
              context.t.player.playbackMode.repeatAll,
              style: tagNotifier.removeAfterPlay
                  ? const TextStyle(color: Colors.grey)
                  : null,
            ),
            trailing: currentMode == PlaybackMode.repeatAll
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: PlaybackMode.repeatOne,
          enabled: !tagNotifier.removeAfterPlay,
          child: ListTile(
            leading: Icon(
              Icons.repeat_one,
              color: tagNotifier.removeAfterPlay ? Colors.grey : null,
            ),
            title: Text(
              context.t.player.playbackMode.repeatOne,
              style: tagNotifier.removeAfterPlay
                  ? const TextStyle(color: Colors.grey)
                  : null,
            ),
            trailing: currentMode == PlaybackMode.repeatOne
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: PlaybackMode.random,
          child: ListTile(
            leading: const Icon(Icons.shuffle),
            title: Text(context.t.player.playbackMode.random),
            trailing: currentMode == PlaybackMode.random
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
      ],
    );
  }

  IconData _getPlaybackModeIcon(PlaybackMode mode) {
    switch (mode) {
      case PlaybackMode.sequential:
        return Icons.arrow_forward;
      case PlaybackMode.repeatAll:
        return Icons.repeat;
      case PlaybackMode.repeatOne:
        return Icons.repeat_one;
      case PlaybackMode.random:
        return Icons.shuffle;
    }
  }

  String _getPlaybackModeName(BuildContext context, PlaybackMode mode) {
    switch (mode) {
      case PlaybackMode.sequential:
        return context.t.player.playbackMode.sequential;
      case PlaybackMode.repeatAll:
        return context.t.player.playbackMode.repeatAll;
      case PlaybackMode.repeatOne:
        return context.t.player.playbackMode.repeatOne;
      case PlaybackMode.random:
        return context.t.player.playbackMode.random;
    }
  }

  Widget _buildLyricsModeButton(BuildContext context, WidgetRef ref) {
    final settingsNotifier = ref.read(settingsViewModelProvider.notifier);
    final currentMode = settingsNotifier.lyricsMode;
    final isKtvMode = settingsNotifier.ktvMode;

    return PopupMenuButton<LyricsMode>(
      icon: Icon(
        _getLyricsModeIcon(currentMode),
        color: currentMode != LyricsMode.off
            ? Theme.of(context).colorScheme.primary
            : null,
      ),
      tooltip: '${context.t.player.lyricsMode.label}: ${currentMode.name}',
      onSelected: settingsNotifier.setLyricsMode,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: LyricsMode.off,
          child: ListTile(
            leading: const Icon(Icons.lyrics_outlined),
            title: Text(context.t.player.lyricsMode.off),
            trailing: currentMode == LyricsMode.off
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: LyricsMode.screen,
          child: ListTile(
            leading: const Icon(Icons.tv),
            title: Text(context.t.player.lyricsMode.screen),
            trailing: currentMode == LyricsMode.screen
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: LyricsMode.floating,
          enabled: !isKtvMode,
          child: ListTile(
            leading: Icon(
              Icons.picture_in_picture,
              color: isKtvMode ? Colors.grey : null,
            ),
            title: Text(
              context.t.player.lyricsMode.floating,
              style: isKtvMode ? const TextStyle(color: Colors.grey) : null,
            ),
            trailing: currentMode == LyricsMode.floating
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: LyricsMode.rolling,
          enabled: !isKtvMode,
          child: ListTile(
            leading: Icon(
              Icons.view_list,
              color: isKtvMode ? Colors.grey : null,
            ),
            title: Text(
              context.t.player.lyricsMode.rolling,
              style: isKtvMode ? const TextStyle(color: Colors.grey) : null,
            ),
            trailing: currentMode == LyricsMode.rolling
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
      ],
    );
  }

  IconData _getLyricsModeIcon(LyricsMode mode) {
    switch (mode) {
      case LyricsMode.off:
        return Icons.lyrics_outlined;
      case LyricsMode.screen:
        return Icons.tv;
      case LyricsMode.floating:
        return Icons.picture_in_picture;
      case LyricsMode.rolling:
        return Icons.view_list;
    }
  }

  Widget _buildFullscreenButton(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.fullscreen),
      onPressed: () {
        final homePageState = context.findAncestorStateOfType<HomePageState>();
        homePageState?.toggleFullscreen();
      },
      tooltip: context.t.player.fullscreen,
    );
  }

}

/// A seek slider that only commits the seek when the user releases the thumb.
/// While dragging, it shows the dragged position locally without calling seekTo.
class _SeekSlider extends StatefulWidget {
  const _SeekSlider({
    required this.notifier,
    required this.trackHeight,
    required this.thumbRadius,
    required this.compact,
    this.canSeek = true,
  });

  final PlayerNotifier notifier;
  final double trackHeight;
  final double thumbRadius;
  final bool compact;
  final bool canSeek;

  @override
  State<_SeekSlider> createState() => _SeekSliderState();
}

class _SeekSliderState extends State<_SeekSlider> {
  double? _dragValue;

  double _progress() {
    final d = widget.notifier.duration;
    final p = widget.notifier.position;
    return d.inMilliseconds > 0
        ? (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Duration _positionFromValue(double value) {
    return Duration(
      milliseconds:
          (value * widget.notifier.duration.inMilliseconds).round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final position = widget.notifier.position;
    final duration = widget.notifier.duration;
    final displayValue = _dragValue ?? _progress();
    final canSeek = widget.canSeek;

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: widget.trackHeight,
        thumbShape:
            RoundSliderThumbShape(enabledThumbRadius: widget.thumbRadius),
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
                widget.notifier.seekTo(_positionFromValue(value));
              }
            : null,
      ),
    );

    if (widget.compact) {
      final displayPosition =
          _dragValue != null ? _positionFromValue(_dragValue!) : position;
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
        _dragValue != null ? _positionFromValue(_dragValue!) : position;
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

/// Tappable song info area with opacity feedback and pointer cursor.
class _TappableSongInfo extends StatefulWidget {
  const _TappableSongInfo({
    required this.child,
    required this.enabled,
    this.onTap,
  });
  final Widget child;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  State<_TappableSongInfo> createState() => _TappableSongInfoState();
}

class _TappableSongInfoState extends State<_TappableSongInfo> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: widget.enabled ? (_) {
          setState(() => _pressed = false);
          widget.onTap?.call();
        } : null,
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: _pressed
                ? theme.colorScheme.onSurface.withValues(alpha: 0.08)
                : _hovered && widget.enabled
                    ? theme.colorScheme.onSurface.withValues(alpha: 0.04)
                    : Colors.transparent,
          ),
          transform: _pressed ? (Matrix4.identity()..scale(0.97)) : Matrix4.identity(),
          transformAlignment: Alignment.center,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Playback mode enum
enum PlaybackMode { sequential, repeatAll, repeatOne, random }

/// Dialog for selecting active sources when multiple are available
class _SourceSelectionDialog extends StatefulWidget {
  const _SourceSelectionDialog({
    required this.songUnit,
    required this.playerNotifier,
  });
  final SongUnit songUnit;
  final PlayerNotifier playerNotifier;

  @override
  State<_SourceSelectionDialog> createState() => _SourceSelectionDialogState();
}

class _SourceSelectionDialogState extends State<_SourceSelectionDialog> {
  late String? _selectedAudioId;
  late String? _selectedAccompanimentId;
  late String? _selectedLyricsId;
  late String? _selectedDisplayId;

  @override
  void initState() {
    super.initState();
    final prefs = widget.songUnit.preferences;
    _selectedAudioId =
        prefs.preferredAudioSourceId ??
        widget.songUnit.sources.audioSources.firstOrNull?.id;
    _selectedAccompanimentId =
        prefs.preferredAccompanimentSourceId ??
        widget.songUnit.sources.accompanimentSources.firstOrNull?.id;
    _selectedLyricsId =
        prefs.preferredHoverSourceId ??
        widget.songUnit.sources.hoverSources.firstOrNull?.id;
    _selectedDisplayId =
        prefs.preferredDisplaySourceId ??
        widget.songUnit.sources.displaySources.firstOrNull?.id;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sources = widget.songUnit.sources;

    return AlertDialog(
      title: Text(context.t.player.selectSources),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sources.audioSources.length > 1) ...[
                Text(context.t.player.audio, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                ...sources.audioSources.map(
                  (source) => _buildSourceTile(
                    source: source,
                    isSelected: _selectedAudioId == source.id,
                    onTap: () => setState(() => _selectedAudioId = source.id),
                    icon: Icons.audiotrack,
                  ),
                ),
                const Divider(),
              ],

              if (sources.accompanimentSources.length > 1) ...[
                Text(context.t.player.audioMode.accompaniment, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                ...sources.accompanimentSources.map(
                  (source) => _buildSourceTile(
                    source: source,
                    isSelected: _selectedAccompanimentId == source.id,
                    onTap: () =>
                        setState(() => _selectedAccompanimentId = source.id),
                    icon: Icons.mic,
                    showOffset: true,
                  ),
                ),
                const Divider(),
              ],

              if (sources.hoverSources.length > 1) ...[
                Text(context.t.player.lyrics, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                ...sources.hoverSources.map(
                  (source) => _buildSourceTile(
                    source: source,
                    isSelected: _selectedLyricsId == source.id,
                    onTap: () => setState(() => _selectedLyricsId = source.id),
                    icon: Icons.lyrics,
                    showOffset: true,
                  ),
                ),
                const Divider(),
              ],

              if (sources.displaySources.length > 1) ...[
                Text(context.t.player.display, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                ...sources.displaySources.map(
                  (source) => _buildSourceTile(
                    source: source,
                    isSelected: _selectedDisplayId == source.id,
                    onTap: () => setState(() => _selectedDisplayId = source.id),
                    icon: source.displayType == DisplayType.video
                        ? Icons.videocam
                        : Icons.image,
                    showOffset: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.common.cancel),
        ),
        FilledButton(onPressed: _applySelection, child: Text(context.t.common.apply)),
      ],
    );
  }

  Widget _buildSourceTile({
    required Source source,
    required bool isSelected,
    required VoidCallback onTap,
    required IconData icon,
    bool showOffset = false,
  }) {
    final theme = Theme.of(context);
    final origin = source.origin;
    var originPath = '';

    if (origin is LocalFileOrigin) {
      originPath = origin.path.split('/').last.split('\\').last;
    } else if (origin is UrlOrigin) {
      originPath = origin.url;
    } else if (origin is ApiOrigin) {
      originPath = '${origin.provider}: ${origin.resourceId}';
    }

    final displayName = source.displayName ?? originPath;

    Duration? offset;
    if (showOffset) {
      if (source is DisplaySource) {
        offset = source.offset;
      } else if (source is AccompanimentSource) {
        offset = source.offset;
      } else if (source is HoverSource) {
        offset = source.offset;
      }
    }

    return ListTile(
      leading: Icon(icon, color: isSelected ? theme.colorScheme.primary : null),
      title: Text(
        displayName,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? theme.colorScheme.primary : null,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (source.displayName != null)
            Text(
              originPath,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (offset != null && offset != Duration.zero)
            Text(
              'Offset: ${_formatOffset(offset)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
        ],
      ),
      trailing: isSelected ? const Icon(Icons.check) : null,
      selected: isSelected,
      onTap: onTap,
      dense: true,
    );
  }

  String _formatOffset(Duration offset) {
    final ms = offset.inMilliseconds;
    if (ms >= 0) {
      return '+${ms}ms';
    } else {
      return '${ms}ms';
    }
  }

  void _applySelection() {
    widget.playerNotifier.updateSourceSelection(
      audioSourceId: _selectedAudioId,
      accompanimentSourceId: _selectedAccompanimentId,
      hoverSourceId: _selectedLyricsId,
      displaySourceId: _selectedDisplayId,
    );
    Navigator.of(context).pop();
  }
}
