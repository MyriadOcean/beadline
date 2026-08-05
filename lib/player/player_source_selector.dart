import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../sharing/room_view_model.dart';
import '../sharing/sharing_layer.dart';
import '../src/rust/api/sharing_api.dart';
import '../tags/tag_view_model.dart';
import 'playback_mode.dart';
import 'player_view_model.dart';

class SourceSelectionButton extends ConsumerWidget {
  const SourceSelectionButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerViewModelProvider);
    final vm = ref.read(playerViewModelProvider.notifier);
    final songUnit = state.currentState.currentUnit;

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
      onPressed: () => _showDialog(context, vm, songUnit),
      tooltip: context.t.player.selectSources,
    );
  }

  void _showDialog(BuildContext context, PlayerNotifier vm, SongUnit songUnit) {
    showDialog<bool?>(
      context: context,
      builder: (dialogContext) =>
          SourceSelectionDialog(songUnit: songUnit, playerNotifier: vm),
    );
  }
}

class SourceSelectionDialog extends StatefulWidget {
  const SourceSelectionDialog({
    super.key,
    required this.songUnit,
    required this.playerNotifier,
  });

  final SongUnit songUnit;
  final PlayerNotifier playerNotifier;

  @override
  State<SourceSelectionDialog> createState() => _SourceSelectionDialogState();
}

class _SourceSelectionDialogState extends State<SourceSelectionDialog> {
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
                Text(
                  context.t.player.audioMode.accompaniment,
                  style: theme.textTheme.titleSmall,
                ),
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
                Text(
                  context.t.player.lyrics,
                  style: theme.textTheme.titleSmall,
                ),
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
                Text(
                  context.t.player.display,
                  style: theme.textTheme.titleSmall,
                ),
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
        FilledButton(
          onPressed: _applySelection,
          child: Text(context.t.common.apply),
        ),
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
    // Send source selection to host if guest
    try {
      final container = ProviderScope.containerOf(context);
      final roomVM = container.read(roomViewModelProvider.notifier);
      if (roomVM.isGuest) {
        final currentSettings = roomVM.effectiveSettings;
        final client = container.read(sharingClientProvider);
        client.send(
          SettingsChange(
            settingsJson: currentSettings
                .copyWith(
                  sourceSelection: {
                    'audio': _selectedAudioId ?? '',
                    'accompaniment': _selectedAccompanimentId ?? '',
                    'hover': _selectedLyricsId ?? '',
                    'display': _selectedDisplayId ?? '',
                  },
                )
                .toJson(),
          ),
        );
      }
    } catch (_) {}
    Navigator.of(context).pop();
  }
}

class DisplayModeButton extends ConsumerWidget {
  const DisplayModeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(roomViewModelProvider);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final currentMode = roomVM.effectiveSettings.displayMode;
    final isGuest = roomVM.isGuest;

    return PopupMenuButton<DisplayMode>(
      icon: Icon(_displayModeIcon(currentMode)),
      tooltip:
          '${context.t.player.displayMode.label}: ${_displayModeName(context, currentMode)}',
      onSelected: (mode) {
        roomVM.setDisplayMode(mode);
        if (isGuest) {
          _sendSettingsToHost(
            ref,
            roomVM.effectiveSettings.copyWith(displayMode: mode),
          );
        }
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
      ],
    );
  }

  IconData _displayModeIcon(DisplayMode mode) {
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

  String _displayModeName(BuildContext context, DisplayMode mode) {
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
}

class PlaybackModeButton extends ConsumerWidget {
  const PlaybackModeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tagVM = ref.watch(tagViewModelProvider);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final currentMode = tagVM.playbackMode;

    return PopupMenuButton<PlaybackMode>(
      icon: Icon(_playbackModeIcon(currentMode)),
      tooltip:
          '${context.t.player.playbackMode.label}: ${_playbackModeName(context, currentMode)}',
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

  IconData _playbackModeIcon(PlaybackMode mode) {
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

  String _playbackModeName(BuildContext context, PlaybackMode mode) {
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
}

class LyricsModeButton extends ConsumerWidget {
  const LyricsModeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(roomViewModelProvider);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final currentMode = roomVM.lyricsMode;
    final isGuest = roomVM.isGuest;

    return PopupMenuButton<LyricsMode>(
      icon: Icon(
        _lyricsModeIcon(currentMode),
        color: currentMode != LyricsMode.off
            ? Theme.of(context).colorScheme.primary
            : null,
      ),
      tooltip: '${context.t.player.lyricsMode.label}: ${currentMode.name}',
      onSelected: (mode) {
        roomVM.setLyricsMode(mode);
        if (isGuest) {
          _sendSettingsToHost(
            ref,
            roomVM.effectiveSettings.copyWith(lyricsMode: mode),
          );
        }
      },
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
            leading: const Icon(Icons.view_list),
            title: Text(context.t.player.lyricsMode.screen),
            trailing: currentMode == LyricsMode.screen
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: LyricsMode.floating,
          child: ListTile(
            leading: const Icon(Icons.tv),
            title: Text(context.t.player.lyricsMode.floating),
            trailing: currentMode == LyricsMode.floating
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: LyricsMode.rolling,
          child: ListTile(
            leading: const Icon(Icons.view_list),
            title: Text(context.t.player.lyricsMode.rolling),
            trailing: currentMode == LyricsMode.rolling
                ? const Icon(Icons.check)
                : null,
            dense: true,
          ),
        ),
      ],
    );
  }

  IconData _lyricsModeIcon(LyricsMode mode) {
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
}

void _sendSettingsToHost(WidgetRef ref, RoomSettings settings) {
  try {
    final client = ref.read(sharingClientProvider);
    client.send(SettingsChange(settingsJson: settings.toJson()));
  } catch (_) {}
}
