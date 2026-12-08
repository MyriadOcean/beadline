import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import '../room/room_extensions.dart';
import '../settings/settings_view_model.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/sharing_api.dart';
import '../tags/tag_view_model.dart';
import 'export_video_page.dart';
import 'video_cache_service.dart';
import 'playback_mode.dart';
import 'player_engine.dart';
import 'player_view_model.dart';
import 'player_volume_control.dart';

/// Single entry point for player settings: display mode, audio mode
/// (original / accompaniment), playback mode and lyrics mode all live in one
/// sheet (one button + one popup), so the control bar stays uncluttered.
class PlayerSettingsButton extends ConsumerWidget {
  const PlayerSettingsButton({super.key, this.isHorizontal = false});

  /// Horizontal renders as a bare IconButton (for the bottom bar).
  final bool isHorizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isHorizontal) {
      return IconButton(
        icon: const Icon(Icons.tune),
        tooltip: context.t.player.playerSettings,
        onPressed: () => showPlayerSettingsSheet(context, ref),
      );
    }
    return TextButton.icon(
      icon: const Icon(Icons.tune),
      label: Text(context.t.player.playerSettings),
      onPressed: () => showPlayerSettingsSheet(context, ref),
    );
  }
}

/// Opens the player settings bottom sheet.
void showPlayerSettingsSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const PlayerSettingsSheet(),
  );
}

/// Bottom sheet with all playback-related settings as segmented selectors.
class PlayerSettingsSheet extends ConsumerWidget {
  const PlayerSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch room + player state so selections update live when a mode
    // changes (the room notifier bumps on every settings update).
    ref.watch(roomViewModelProvider);
    ref.watch(playerViewModelProvider);

    final vm = ref.read(playerViewModelProvider.notifier);
    final settingsVM = ref.read(settingsViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final settings = roomVM.effectiveSettings;

    // Mode changes are mirrored to the room (guests route through the host).
    Future<void> syncSettings(RoomSettings updated) async {
      await roomVM.syncSettings(updated);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t.player.playerSettings,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            // Volume sits on top — the most-used control should not be
            // buried below the mode selectors.
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t.player.volume,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const PlayerVolumeControl(),
                ],
              ),
            ),
            _ModeSection<AudioMode>(
              title: context.t.player.audioMode.label,
              // Show the user's preference (priority): when the preferred
              // source is unavailable, playback falls back to the other mode
              // but the selection stays visible and changeable.
              selected: {vm.preferredAudioMode},
              segments: [
                ButtonSegment(
                  value: AudioMode.original,
                  label: Text(context.t.player.audioMode.original),
                ),
                ButtonSegment(
                  value: AudioMode.accompaniment,
                  label: Text(context.t.player.audioMode.accompaniment),
                ),
              ],
              onChanged: (modes) async {
                final mode = modes.first;
                if (mode == AudioMode.original) {
                  vm.switchToOriginal();
                } else {
                  vm.switchToAccompaniment();
                }
                await syncSettings(
                  roomVM.effectiveSettings.copyWith(audioMode: mode.name),
                );
              },
            ),
            _ModeSection<DisplayMode>(
              title: context.t.player.displayMode.label,
              // The hidden mode is intentionally not offered here (same as
              // the previous per-mode dialogs); guard the selection too.
              selected: settings.displayMode == DisplayMode.hidden
                  ? const <DisplayMode>{}
                  : {settings.displayMode},
              segments: [
                for (final mode in DisplayMode.values)
                  if (mode != DisplayMode.hidden)
                    ButtonSegment(
                      value: mode,
                      label: Text(_displayModeLabel(context, mode)),
                    ),
              ],
              onChanged: (modes) async {
                final mode = modes.first;
                // setDisplayMode routes through the room (host: persist +
                // broadcast; guest: forward to host) — no separate sync.
                await settingsVM.setDisplayMode(mode);
              },
            ),
            _ModeSection<PlaybackMode>(
              title: context.t.player.playbackMode.label,
              selected: {
                PlaybackMode.values.asNameMap()[settings.playbackMode] ??
                    PlaybackMode.sequential,
              },
              segments: [
                for (final mode in PlaybackMode.values)
                  ButtonSegment(
                    value: mode,
                    label: Text(_playbackModeLabel(context, mode)),
                  ),
              ],
              onChanged: (modes) async {
                final mode = modes.first;
                ref.read(tagViewModelProvider.notifier).setPlaybackMode(mode);
                await syncSettings(
                  roomVM.effectiveSettings.copyWith(playbackMode: mode.name),
                );
              },
            ),
            _ModeSection<LyricsMode>(
              title: context.t.player.lyricsMode.label,
              selected: {settings.lyricsMode},
              segments: [
                for (final mode in LyricsMode.values)
                  ButtonSegment(
                    value: mode,
                    label: Text(_lyricsModeLabel(context, mode)),
                  ),
              ],
              onChanged: (modes) async {
                final mode = modes.first;
                // setLyricsMode routes through the room (host: persist +
                // broadcast; guest: forward to host) — no separate sync.
                await settingsVM.setLyricsMode(mode);
              },
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.movie_creation_outlined),
              title: Text(context.t.export.title),
              subtitle: Text(context.t.export.previewHint),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).pop();
                context.push(ExportVideoPage.route);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.video_library_outlined),
              title: Text(context.t.export.cacheThisSong),
              subtitle: Text(context.t.videoCache.enabledHint),
              onTap: () async {
                final unit = ref.read(playerViewModelProvider).currentSongUnit;
                Navigator.of(context).pop();
                if (unit != null) {
                  await ref
                      .read(videoCacheServiceProvider)
                      .cacheSong(unit);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  String _displayModeLabel(BuildContext context, DisplayMode mode) {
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

  String _playbackModeLabel(BuildContext context, PlaybackMode mode) {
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

  String _lyricsModeLabel(BuildContext context, LyricsMode mode) {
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

/// One labeled mode group rendered as a [SegmentedButton].
class _ModeSection<T extends Object> extends StatelessWidget {
  const _ModeSection({
    required this.title,
    required this.selected,
    required this.segments,
    required this.onChanged,
  });

  final String title;
  final Set<T> selected;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<Set<T>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          // Segmented buttons size to their content; scroll when the sheet
          // is narrower than the combined segments (e.g. phones).
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<T>(
              segments: segments,
              selected: selected,
              onSelectionChanged: onChanged,
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
